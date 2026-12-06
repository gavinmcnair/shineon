import Foundation

/// Overnight the tracker is left alone: it keeps its own record, and every sync
/// closes a file on it and may erase others, which is better not done mid-sleep.
public enum QuietHours {
    public static let from = 22, until = 7

    public static func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= from || hour < until
    }
}
