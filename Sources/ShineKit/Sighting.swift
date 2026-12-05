import Foundation

/// One advertisement from a Shine.
public struct Sighting: Equatable, Identifiable, Sendable {
    public let id: UUID
    /// Read from the advertisement, so a tracker is recognised without connecting.
    public let serial: String?
    public let rssi: Int

    /// Manufacturer data as seen on firmware SH0.1.3x: company id 0x00DF (bytes 0-1,
    /// little-endian), then the 10-byte ASCII serial number (bytes 2-11).
    public static func serial(fromManufacturerData data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12, bytes[0] == 0xdf, bytes[1] == 0x00 else { return nil }
        let serial = bytes[2..<12]
        guard serial.allSatisfy({ $0 > 0x20 && $0 < 0x7f }) else { return nil }
        return String(decoding: serial, as: UTF8.self)
    }
}
