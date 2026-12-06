import Foundation

/// A change the user made to what was detected: a session added, moved, retagged or
/// removed. Detected sessions that overlap a correction give way to it.
public struct Correction: Equatable, Identifiable, Sendable {
    public enum Subject: String, Sendable { case sleep, activity }

    public var id: UUID
    public var subject: Subject
    public var start: Date
    public var end: Date
    /// For activities; nil keeps it untagged.
    public var kind: ActivityKind?
    /// True when it only says "there was nothing here".
    public var removed: Bool

    public init(
        id: UUID = UUID(), subject: Subject, start: Date, end: Date, kind: ActivityKind? = nil,
        removed: Bool = false
    ) {
        self.id = id
        self.subject = subject
        self.start = start
        self.end = end
        self.kind = kind
        self.removed = removed
    }

    public func overlaps(_ otherStart: Date, _ otherEnd: Date) -> Bool {
        start < otherEnd && otherStart < end
    }
}

public extension SleepDetector {
    /// Detected nights with the user's corrections applied. `minutes` must be
    /// consecutive and cover the corrected spans where there is data.
    static func applying(
        _ corrections: [Correction], to detected: [SleepSession], minutes: [Minute]
    ) -> [SleepSession] {
        let mine = corrections.filter { $0.subject == .sleep }
        var out = detected.filter { night in
            !mine.contains { $0.overlaps(night.start, night.end) }
        }
        out += mine.filter { !$0.removed }.map { session(from: $0.start, to: $0.end, minutes: minutes) }
        return out.sorted { $0.start < $1.start }
    }
}

public extension ActivityDetector {
    static func applying(
        _ corrections: [Correction], to detected: [ActivitySession], minutes: [Minute]
    ) -> [ActivitySession] {
        let mine = corrections.filter { $0.subject == .activity }
        var out = detected.filter { found in !mine.contains { $0.overlaps(found.start, found.end) } }
        out += mine.filter { !$0.removed }.map { c in
            let slice = minutes.filter { $0.start >= c.start && $0.start < c.end }
            var session = ActivitySession(
                start: c.start, end: c.end, steps: slice.reduce(0) { $0 + $1.steps },
                points: slice.reduce(0) { $0 + $1.points }, tag: c.kind)
            session.adjustForTag()
            session.manual = true
            return session
        }
        return out.sorted { $0.start < $1.start }
    }
}
