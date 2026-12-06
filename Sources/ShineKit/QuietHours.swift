import Foundation

/// Overnight the tracker is left alone: it keeps its own record, and every sync
/// closes a file on it and may erase others, which is better not done mid-sleep.
public struct QuietHours: Equatable, Sendable {
    /// Hours of the day, 0 to 23. Equal values mean no pause at all.
    public var from: Int
    public var until: Int

    public init(from: Int = 22, until: Int = 7) {
        self.from = from
        self.until = until
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        if from <= until { return hour >= from && hour < until }
        return hour >= from || hour < until
    }
}
