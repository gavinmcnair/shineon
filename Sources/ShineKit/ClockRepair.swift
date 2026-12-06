import Foundation

/// A new battery restarts the tracker's clock years in the past. Anything recorded
/// before the next sync carries those dates, and the error measured at that sync
/// says how far to move it.
public enum ClockRepair {
    /// No tracker recorded anything real before this (1 January 2015).
    static let earliestReal = Date(timeIntervalSince1970: 1_420_070_400)

    /// Whether a tracker this far from the Mac has been counting from a reset.
    public static func isReset(drift: TimeInterval, now: Date = Date()) -> Bool {
        now + drift < earliestReal
    }

    /// `drift` is how far the tracker's clock was ahead of the Mac before being set.
    public static func offset(
        fileStart: Date, drift: TimeInterval, now: Date = Date()
    ) -> TimeInterval? {
        guard fileStart < earliestReal, now + drift < earliestReal else { return nil }
        let moved = fileStart - drift
        // A file from before an earlier reset would land in the future.
        guard moved <= now, moved >= earliestReal else { return nil }
        return -drift
    }
}
