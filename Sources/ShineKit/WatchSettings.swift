import Foundation

/// What the tap shows. Raw values are the tracker's clock display modes.
public enum TapDisplay: Int, CaseIterable, Identifiable, Sendable {
    case progressOnly = 0, progressFirst = 1, timeFirst = 2
    public var id: Int { rawValue }
}

/// Settings wanted on a tracker. Nil means no choice made yet: the first sync
/// fills it in from the tracker.
public struct WatchSettings: Equatable, Sendable {
    /// The daily goal in points as shown to people; the tracker holds 2.5x this.
    public var goal: Int?
    public var tapDisplay: TapDisplay?
    public var tripleTap: Bool?
    /// Changed here and not yet confirmed on the tracker.
    public var pending = false

    public init() {}

    public static func rawGoal(_ shown: Int) -> Int { shown * 5 / 2 }
    public static func shownGoal(_ raw: Int) -> Int { raw * 2 / 5 }
}

public extension ShineSession {
    /// Writes each chosen setting that differs from the tracker's, confirming by
    /// reading it back, and returns what the tracker now holds. With no choice of
    /// tap display, a switched-off clock is turned on so that a tap shows the time.
    func apply(_ wanted: WatchSettings) async throws -> WatchSettings {
        var held = WatchSettings()

        var mode = try await flag(ShineCommand.getClockDisplay)
        let display = wanted.tapDisplay?.rawValue ?? (mode == 0 ? 2 : mode)
        if display != mode {
            try await send(ShineCommand.setClockDisplay(UInt8(display)), to: command)
            mode = try await flag(ShineCommand.getClockDisplay)
            guard mode == display else { throw ProtocolError.notApplied("tap display") }
        }
        held.tapDisplay = TapDisplay(rawValue: mode)

        var triple = try await flag(ShineCommand.getTripleTap) != 0
        if let want = wanted.tripleTap, want != triple {
            try await send(ShineCommand.setTripleTap(want), to: command)
            triple = try await flag(ShineCommand.getTripleTap) != 0
            guard triple == want else { throw ProtocolError.notApplied("triple tap") }
        }
        held.tripleTap = triple

        var goal = try await goalPoints()
        if let want = wanted.goal.map(WatchSettings.rawGoal), want != goal {
            try await send(ShineCommand.setGoal(want), to: command)
            goal = try await goalPoints()
            guard goal == want else { throw ProtocolError.notApplied("goal") }
        }
        held.goal = WatchSettings.shownGoal(goal)
        return held
    }

    /// Reply `03 07 <value>`.
    private func flag(_ request: Data) async throws -> Int {
        Int([UInt8](try await get(request))[2])
    }
}
