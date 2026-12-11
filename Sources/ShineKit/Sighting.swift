import Foundation

/// One advertisement from a Shine.
public struct Sighting: Equatable, Identifiable, Sendable {
    public let id: UUID
    /// Read from the advertisement, so a tracker is recognised without connecting.
    public let serial: String?
    public let rssi: Int

    public init(id: UUID, serial: String?, rssi: Int) {
        self.id = id
        self.serial = serial
        self.rssi = rssi
    }

    /// Serials of the original (`SH…`) and the Shine 2 (`S2…`), the only ones known.
    public static func looksLikeShine(_ serial: String) -> Bool {
        serial.hasPrefix("SH") || serial.hasPrefix("S2")
    }

    /// Manufacturer data: two bytes that differ between trackers (`DF 00` on one,
    /// `BE 00` on another, so not a fixed company id), then the 10-byte ASCII serial
    /// number (bytes 2-11). Only called for adverts already known to be a Shine's.
    public static func serial(fromManufacturerData data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else { return nil }
        let serial = bytes[2..<12]
        guard serial.allSatisfy({ $0 > 0x20 && $0 < 0x7f }) else { return nil }
        return String(decoding: serial, as: UTF8.self)
    }
}
