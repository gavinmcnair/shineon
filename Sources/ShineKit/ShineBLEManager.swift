import CoreBluetooth
import Foundation

public enum ShineError: Error, CustomStringConvertible {
    case bluetoothUnavailable(String)
    case timeout(String)
    case disconnected(String)
    case busy(String)
    case cancelled

    public var description: String {
        switch self {
        case .bluetoothUnavailable(let why): return "Bluetooth unavailable: \(why)"
        case .timeout(let what): return "Timed out: \(what)"
        case .disconnected(let why): return "Disconnected: \(why)"
        case .busy(let what): return "Operation already in progress: \(what)"
        case .cancelled: return "Cancelled"
        }
    }
}

/// Owns all CoreBluetooth state. Every mutable property is confined to `queue`;
/// callers use the async methods.
public final class ShineBLEManager: NSObject, @unchecked Sendable {
    private let queue = DispatchQueue(label: "shineon.ble")
    private var central: CBCentralManager!
    private var pending: [String: (id: UUID, continuation: CheckedContinuation<Data, Error>)] = [:]
    private var found: (CBPeripheral, Sighting)?
    private var accepts: ((Sighting) -> Bool)?
    private var seen: Set<UUID> = []
    private var inbox: [(CBUUID, Data)] = []
    /// The tracker being talked to; callbacks about any other are stale.
    private var target: UUID?
    private var linkDown = false

    /// Diagnostic: report every Shine advertisement, repeats included.
    public var onAdvertisement: ((Sighting) -> Void)?

    /// Log every advertising device, not only ones that look like a Shine.
    public var logAllAdvertisements = false

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: queue)
    }

    // MARK: - Public operations

    /// Waits for the radio. A powered-off radio is waited out; missing permission or
    /// hardware is fatal.
    public func waitUntilPoweredOn() async throws {
        _ = try await perform("power", timeout: nil) {
            self.resolvePowerState()
        }
    }

    /// Scans without a service filter until a Shine that `accepting` approves
    /// advertises, then stops scanning. `accepting` sees every Shine once per scan
    /// and runs on the Bluetooth queue.
    public func scanForShine(
        timeout: TimeInterval?, accepting: @escaping (Sighting) -> Bool = { _ in true }
    ) async throws -> (CBPeripheral, Sighting) {
        defer { queue.async { self.central.stopScan() } }
        _ = try await perform("scan", timeout: timeout) {
            self.found = nil
            self.seen = []
            self.accepts = accepting
            self.central.scanForPeripherals(
                withServices: nil,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: self.onAdvertisement != nil])
        }
        return queue.sync { found! }
    }

    /// Ends a scan in progress; it throws `ShineError.cancelled`.
    public func cancelScan() {
        queue.async {
            self.central.stopScan()
            self.finish("scan", .failure(ShineError.cancelled))
        }
    }

    /// A tracker this Mac has connected to before, so no scan is needed first.
    public func knownPeripheral(_ id: UUID) -> CBPeripheral? {
        queue.sync { central.retrievePeripherals(withIdentifiers: [id]).first }
    }

    /// Trackers offering the Misfit service that macOS holds connected (paired ones).
    public func systemConnected() -> [CBPeripheral] {
        queue.sync { central.retrieveConnectedPeripherals(withServices: [ShineUUID.service]) }
    }

    /// macOS listens hard for only about six seconds after a connect request, then
    /// drops to a slow background mode. Several short requests therefore connect far
    /// sooner than one long one. The default timeout is one such request.
    public func connect(
        _ peripheral: CBPeripheral, timeout: TimeInterval = 8, attempts: Int = 1
    ) async throws {
        for attempt in 1...max(1, attempts) {
            let began = Date()
            do {
                _ = try await perform("connect", timeout: timeout) {
                    peripheral.delegate = self
                    self.target = peripheral.identifier
                    self.linkDown = false
                    self.central.connect(peripheral)
                }
                log(String(format: "Connected in %.1fs", Date().timeIntervalSince(began)))
                return
            } catch {
                // Wait for the cancellation, so its callback can't hit the next try.
                await disconnect(peripheral)
                if attempt >= attempts { throw error }
            }
        }
    }

    public func disconnect(_ peripheral: CBPeripheral) async {
        _ = try? await perform("disconnect", timeout: 5) {
            if peripheral.state == .disconnected {
                self.finish("disconnect", .success(Data()))
            } else {
                self.central.cancelPeripheralConnection(peripheral)
            }
        }
    }

    public func discoverServices(_ peripheral: CBPeripheral) async throws -> [CBService] {
        _ = try await perform("services", timeout: 15) { peripheral.discoverServices(nil) }
        return peripheral.services ?? []
    }

    public func discoverCharacteristics(
        _ service: CBService, on peripheral: CBPeripheral
    ) async throws -> [CBCharacteristic] {
        _ = try await perform("chars:\(service.uuid)", timeout: 15) {
            peripheral.discoverCharacteristics(nil, for: service)
        }
        return service.characteristics ?? []
    }

    public func discoverDescriptors(
        _ characteristic: CBCharacteristic, on peripheral: CBPeripheral
    ) async throws -> [CBDescriptor] {
        _ = try await perform("descs:\(key(characteristic))", timeout: 10) {
            peripheral.discoverDescriptors(for: characteristic)
        }
        return characteristic.descriptors ?? []
    }

    public func read(
        _ characteristic: CBCharacteristic, on peripheral: CBPeripheral
    ) async throws -> Data {
        try await perform("read:\(key(characteristic))", timeout: 10) {
            peripheral.readValue(for: characteristic)
        }
    }

    public func subscribe(
        _ characteristic: CBCharacteristic, on peripheral: CBPeripheral
    ) async throws {
        _ = try await perform("notify:\(key(characteristic))", timeout: 10) {
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    public func write(
        _ data: Data, to characteristic: CBCharacteristic, on peripheral: CBPeripheral,
        type: CBCharacteristicWriteType
    ) async throws {
        log("TX \(characteristic.uuid): \(data.hex)")
        if type == .withoutResponse {
            queue.sync { peripheral.writeValue(data, for: characteristic, type: type) }
            return
        }
        _ = try await perform("write:\(key(characteristic))", timeout: 10) {
            peripheral.writeValue(data, for: characteristic, type: type)
        }
    }

    public func clearNotifications() {
        queue.sync { inbox = [] }
    }

    /// The next unread notification, in arrival order.
    public func nextNotification(timeout: TimeInterval) async throws -> (CBUUID, Data) {
        _ = try await perform("inbox", timeout: timeout) {
            if !self.inbox.isEmpty { self.finish("inbox", .success(Data())) }
        }
        return queue.sync { inbox.removeFirst() }
    }

    // MARK: - Continuation plumbing (queue-confined)

    private func key(_ c: CBCharacteristic) -> String {
        "\(c.service?.uuid.uuidString ?? "?")/\(c.uuid.uuidString)"
    }

    private func perform(
        _ name: String, timeout: TimeInterval?, _ start: @escaping () -> Void
    ) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.pending[name] == nil else {
                    continuation.resume(throwing: ShineError.busy(name))
                    return
                }
                if self.linkDown, !["power", "scan", "connect", "disconnect"].contains(name) {
                    continuation.resume(throwing: ShineError.disconnected("link already closed"))
                    return
                }
                let id = UUID()
                self.pending[name] = (id, continuation)
                if let timeout {
                    self.queue.asyncAfter(deadline: .now() + timeout) {
                        guard self.pending[name]?.id == id else { return }
                        self.finish(name, .failure(ShineError.timeout(name)))
                    }
                }
                start()
            }
        }
    }

    private func finish(_ name: String, _ result: Result<Data, Error>) {
        pending.removeValue(forKey: name)?.continuation.resume(with: result)
    }

    private func finish(_ name: String, error: Error?) {
        finish(name, error.map { .failure($0) } ?? .success(Data()))
    }

    private func failAll(_ error: Error, sparing: Set<String> = []) {
        for name in Array(pending.keys) where name != "power" && !sparing.contains(name) {
            finish(name, .failure(error))
        }
    }

    private func resolvePowerState() {
        switch central.state {
        case .poweredOn:
            finish("power", .success(Data()))
        case .unauthorized:
            finish("power", .failure(ShineError.bluetoothUnavailable(
                "not authorised. Allow it in System Settings > Privacy & Security > Bluetooth.")))
        case .unsupported:
            finish("power", .failure(ShineError.bluetoothUnavailable("unsupported on this Mac")))
        case .poweredOff:
            log("Bluetooth is off; waiting for it to be turned on")
        default:
            break // .unknown / .resetting: another state update follows
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension ShineBLEManager: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        resolvePowerState()
        if central.state != .poweredOn {
            failAll(ShineError.bluetoothUnavailable("state changed to \(central.state.rawValue)"))
        }
    }

    public func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        guard pending["scan"] != nil else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
            ?? peripheral.name ?? ""
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        // A Shine 2 advertises neither a name nor the service, only its serial.
        let isShine = ["shine", "misfit", "mfl"].contains { name.lowercased().contains($0) }
            || services.contains { $0.uuidString.hasPrefix("3DDA0001") }
            || data.flatMap(Sighting.serial(fromManufacturerData:))
                .map(Sighting.looksLikeShine) == true

        if isShine, let report = onAdvertisement {
            report(Sighting(
                id: peripheral.identifier,
                serial: data.flatMap(Sighting.serial(fromManufacturerData:)), rssi: RSSI.intValue))
        }
        guard isShine || logAllAdvertisements,
              seen.insert(peripheral.identifier).inserted else { return }
        let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        log("ADV \(peripheral.identifier) name=\"\(name)\" rssi=\(RSSI) "
            + "services=\(services.map(\.uuidString)) mfg=\(manufacturer?.hex ?? "-")")
        guard isShine else { return }
        let sighting = Sighting(
            id: peripheral.identifier,
            serial: manufacturer.flatMap(Sighting.serial(fromManufacturerData:)),
            rssi: RSSI.intValue)
        guard accepts?(sighting) == true else { return }
        central.stopScan()
        found = (peripheral, sighting)
        finish("scan", .success(Data()))
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral.identifier == target else { return }
        finish("connect", .success(Data()))
    }

    public func centralManager(
        _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
    ) {
        guard peripheral.identifier == target else { return }
        finish("connect", .failure(
            ShineError.disconnected(error?.localizedDescription ?? "connection failed")))
    }

    public func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        log("Disconnected\(error.map { ": \($0.localizedDescription)" } ?? "")")
        guard peripheral.identifier == target else { return }
        linkDown = true
        finish("disconnect", .success(Data()))
        // A late disconnect from an abandoned connection must not end the next scan.
        failAll(ShineError.disconnected(error?.localizedDescription ?? "link closed"),
                sparing: ["scan"])
    }
}

// MARK: - CBPeripheralDelegate

extension ShineBLEManager: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        finish("services", error: error)
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
    ) {
        finish("chars:\(service.uuid)", error: error)
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverDescriptorsFor characteristic: CBCharacteristic, error: Error?
    ) {
        finish("descs:\(key(characteristic))", error: error)
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic, error: Error?
    ) {
        let value = characteristic.value ?? Data()
        if error == nil { log("RX \(characteristic.uuid): \(value.described)") }
        let name = "read:\(key(characteristic))"
        if pending[name] != nil {
            finish(name, error.map { .failure($0) } ?? .success(value))
        } else if error == nil {
            inbox.append((characteristic.uuid, value))
            finish("inbox", .success(Data()))
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?
    ) {
        finish("notify:\(key(characteristic))", error: error)
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic, error: Error?
    ) {
        finish("write:\(key(characteristic))", error: error)
    }
}
