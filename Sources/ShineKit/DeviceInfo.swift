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
}
