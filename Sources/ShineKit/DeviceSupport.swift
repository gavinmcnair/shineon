import Foundation

/// What may safely be done to a tracker. Only the original Shine has been tried on
/// hardware; others (a Shine 2's serial starts "S2") may record in formats we can't
/// read, and their settings and erase behaviour are unverified.
public enum DeviceSupport {
    public static func isTested(serial: String) -> Bool { serial.hasPrefix("SH") }

    public static let untestedNote =
        "Untested model: its clock is set and recordings are copied; nothing else is changed or erased."
}
