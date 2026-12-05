import CoreBluetooth
import Foundation

public extension CBCharacteristicProperties {
    var names: String {
        let all: [(CBCharacteristicProperties, String)] = [
            (.read, "read"), (.write, "write"), (.writeWithoutResponse, "writeNoRsp"),
            (.notify, "notify"), (.indicate, "indicate"), (.broadcast, "broadcast"),
        ]
        return all.filter { contains($0.0) }.map(\.1).joined(separator: ",")
    }
}

public extension ShineBLEManager {
    /// Maps the GATT table of a connected tracker. Sends no proprietary commands;
    /// the only writes are the standard notification-enable descriptors.
    func dumpGATT(of peripheral: CBPeripheral) async throws {
        var notifiable: [CBCharacteristic] = []
        for service in try await discoverServices(peripheral) {
            log("SERVICE \(service.uuid.uuidString)")
            for c in try await discoverCharacteristics(service, on: peripheral) {
                log("  CHAR \(c.uuid.uuidString) [\(c.properties.names)]")
                if let descriptors = try? await discoverDescriptors(c, on: peripheral) {
                    for d in descriptors { log("    DESC \(d.uuid.uuidString)") }
                }
                if c.properties.contains(.read) {
                    do {
                        _ = try await read(c, on: peripheral) // value is logged as RX
                    } catch {
                        log("    read failed: \(error)")
                    }
                }
                if !c.properties.isDisjoint(with: [.notify, .indicate]) { notifiable.append(c) }
            }
        }
        for c in notifiable {
            do {
                try await subscribe(c, on: peripheral)
                log("SUBSCRIBED \(c.uuid.uuidString)")
            } catch {
                log("subscribe \(c.uuid.uuidString) failed: \(error)")
            }
        }
        log("Listening 5s for unsolicited notifications")
        try await Task.sleep(nanoseconds: 5_000_000_000)
    }
}
