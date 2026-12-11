import Foundation

/// What may safely be done to a tracker. The original Shine (`SH…`) and the Shine 2
/// (`S2…`, firmware S21.1.15r, file format 0x13) have been tried on hardware. Any
/// other model may record in formats we can't read, so it only has its clock set and
/// its files copied. Erasing additionally needs every stored file to be readable
/// (`ShineDatabase.allFilesReadable`).
public enum DeviceSupport {
    public static func isTested(serial: String) -> Bool {
        serial.hasPrefix("SH") || serial.hasPrefix("S2")
    }

    /// Alarm, move reminder and triple-tap activity type (official app's capability
    /// list: ALARM, MOVE for the Shine 2 only).
    public static func hasAlarm(serial: String) -> Bool { serial.hasPrefix("S2") }

    public static let untestedNote =
        "Untested model: its clock is set and recordings are copied; nothing else is changed or erased."
}
