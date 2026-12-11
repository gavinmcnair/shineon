import CoreBluetooth
import Foundation

public extension ShineBLEManager {
    /// Reads the standard Device Information service (0x180A) of a connected tracker.
    func readDeviceInfo(of peripheral: CBPeripheral, into record: inout DeviceRecord) async throws {
        let services = try await discoverServices(peripheral)
        guard let info = services.first(where: { $0.uuid == CBUUID(string: "180A") }) else { return }
        for c in try await discoverCharacteristics(info, on: peripheral) {
            let value = try await read(c, on: peripheral)
            let text = String(decoding: value.prefix { $0 != 0 }, as: UTF8.self)
            switch c.uuid.uuidString {
            case "2A24": record.model = text
            case "2A25": guard text == record.serial else { throw ShineError.disconnected("serial mismatch: \(text)") }
            case "2A26": record.firmware = text
            case "2A27": record.hardware = text
            default: break
            }
        }
    }

    /// Shines that macOS itself holds connected. A Shine 2 has to be paired, and once
    /// paired it stays connected to the Mac and stops advertising, so a scan never
    /// finds it. Each is briefly connected to read its serial. `skipping` lists
    /// identifiers already known.
    func connectedShines(skipping: Set<UUID> = []) async -> [Sighting] {
        var found: [Sighting] = []
        for peripheral in systemConnected() where !skipping.contains(peripheral.identifier) {
            do {
                try await connect(peripheral)
                let serial = try await readSerial(peripheral)
                await disconnect(peripheral)
                if let serial, Sighting.looksLikeShine(serial) {
                    found.append(Sighting(id: peripheral.identifier, serial: serial, rssi: 0))
                }
            } catch {
                await disconnect(peripheral)
                log("Could not read the serial of \(peripheral.identifier): \(error)")
            }
        }
        return found
    }

    private func readSerial(_ peripheral: CBPeripheral) async throws -> String? {
        let services = try await discoverServices(peripheral)
        guard let info = services.first(where: { $0.uuid == CBUUID(string: "180A") }),
              let c = try await discoverCharacteristics(info, on: peripheral)
                .first(where: { $0.uuid == CBUUID(string: "2A25") })
        else { return nil }
        let value = try await read(c, on: peripheral)
        return String(decoding: value.prefix { $0 != 0 }, as: UTF8.self)
    }
}
