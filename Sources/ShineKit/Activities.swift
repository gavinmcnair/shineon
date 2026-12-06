import Foundation

/// One minute as the analysis needs it.
public struct Minute: Equatable, Sendable {
    public var start: Date
    public var steps: Int
    public var points: Int
    /// Spread of movement; low means still. 10000 where the tracker gives none.
    public var variance: Int
    public var tripleTap: Bool

    public init(start: Date, steps: Int, points: Int, variance: Int = 10000,
                tripleTap: Bool = false) {
        self.start = start
        self.steps = steps
        self.points = points
        self.variance = variance
        self.tripleTap = tripleTap
    }
}

public enum ActivityKind: String, CaseIterable, Identifiable, Sendable {
    case run = "Run", cycle = "Cycle", swim = "Swim", walk = "Walk", tennis = "Tennis",
         basketball = "Basketball", soccer = "Soccer", sleep = "Sleep",
         yoga = "Yoga", dancing = "Dancing"
    public var id: Self { self }

    /// What a triple tap can be set to mean.
    public static let tapChoices: [ActivityKind] =
        [.run, .cycle, .swim, .walk, .tennis, .basketball, .soccer]
    /// What a session can be labelled as by hand.
    public static let manualChoices: [ActivityKind] =
        [.walk, .run, .cycle, .swim, .soccer, .tennis, .basketball, .yoga, .dancing]

    /// Where the official app suggested wearing the tracker for it.
    public var wearOn: String {
        switch self {
        case .run, .walk, .soccer: return "wrist or shoe"
        case .cycle: return "shoe"
        default: return "wrist"
        }
    }

    /// Tagged points per step; nil leaves the tracker's points alone.
    var pointsPerStep: Double? {
        switch self {
        case .swim, .basketball: return 1.0
        case .cycle: return 0.375
        case .tennis: return 1.25
        case .soccer: return 0.875
        case .run, .walk, .sleep, .yoga, .dancing: return nil
        }
    }

    /// Fewest raw points for a tagged session to count.
    var minimumPoints: Int {
        switch self {
        case .run: return 84
        case .cycle, .swim, .tennis: return 32
        case .walk, .yoga, .dancing: return 25
        case .basketball: return 36
        case .soccer, .sleep: return 125
        }
    }
}

public struct ActivitySession: Equatable, Identifiable, Sendable {
    public var start: Date
    public var end: Date
    public var steps: Int
    public var points: Int
    /// Set when a triple tap tagged it; nil for automatically detected activity.
    public var tag: ActivityKind?
    /// Added or changed by the user.
    public var manual = false
    public var id: Date { start }
    public var duration: TimeInterval { end.timeIntervalSince(start) }
    /// Untagged movement too short or gentle to be a full activity: a walk to the shops.
    public var isShortWalk: Bool {
        tag == nil && !manual && points < ActivityDetector.autoMinimumPoints
    }

    /// Some activities are worth other points than the tracker counted.
    mutating func adjustForTag() {
        guard let factor = tag?.pointsPerStep else { return }
        points = min(Int(duration) * 162 / 60, Int(factor * Double(steps)))
    }
}

/// Activity detection and triple-tap tagging, following the official app.
public enum ActivityDetector {
    /// A full activity needs this many raw points (about 500 steps of walking).
    static let autoMinimumPoints = 125
    /// A short walk, kept as a lighter tier, needs this many (about 300 steps) over
    /// at least three minutes, which the segmenting already requires.
    static let shortWalkMinimumPoints = 75

    /// `minutes` must be one local day, in time order. A triple tap from up to 15
    /// minutes before a detected session until its end tags it as `tapMeans`.
    public static func sessions(_ minutes: [Minute], tapMeans: ActivityKind) -> [ActivitySession] {
        let ranges = filterShort(segments(minutes), minutes)
        var found: [ActivitySession] = []
        var tapsUsed = -1
        for range in ranges {
            var tagged = false
            var i = range.upperBound
            while i > max(tapsUsed, range.lowerBound - 16, -1) {
                if minutes[i].tripleTap {
                    tagged = minutes[range.lowerBound].start <= minutes[i].start + 899
                    tapsUsed = i
                    break
                }
                i -= 1
            }
            let slice = minutes[range]
            var session = ActivitySession(
                start: slice.first!.start, end: slice.last!.start + 60,
                steps: slice.reduce(0) { $0 + $1.steps },
                points: slice.reduce(0) { $0 + $1.points },
                tag: tagged && tapMeans != .sleep ? tapMeans : nil)
            let minimum = session.tag?.minimumPoints ?? shortWalkMinimumPoints
            session.adjustForTag()
            if session.points >= minimum { found.append(session) }
        }
        return merge(found)
    }

    /// Runs of sustained effort, judged on points.
    private static func segments(_ m: [Minute]) -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        var score = -1.0, previous = -1.0
        var active = false
        var begin = 0
        for i in m.indices {
            let p = Double(m[i].points)
            if i > 0, active, m[i].start.timeIntervalSince(m[i - 1].start + 59) > 120 {
                out.append(begin...(i - 1))
                score = max(p - 2, -1)
                active = false
            } else {
                score = score > 0 ? p - 0.3 * score : score + p - 1
                if score <= -1 {
                    if active { out.append(begin...(i - 1)) }
                    score = -1
                    active = false
                    previous = p
                    continue
                }
                if active {
                    if score < 0 || (p > 0 && p < 10 && previous > 0 && p < 0.2 * previous) {
                        out.append(begin...(i - 1))
                        active = false
                        score = -1
                    } else if i == m.count - 1 {
                        out.append(begin...i)
                    }
                    previous = p
                    continue
                }
            }
            if p > 10 {
                active = true
                begin = i
                score = p
                if i == m.count - 1 { out.append(begin...i) }
            } else {
                active = false
            }
            previous = p
        }
        return out
    }

    private static func filterShort(_ ranges: [ClosedRange<Int>], _ m: [Minute]) -> [ClosedRange<Int>] {
        ranges.filter { m[$0.upperBound].start.timeIntervalSince(m[$0.lowerBound].start) + 60 >= 180 }
    }

    /// Joins sessions of the same kind separated by three minutes or less.
    private static func merge(_ sessions: [ActivitySession]) -> [ActivitySession] {
        var out: [ActivitySession] = []
        for s in sessions {
            if let last = out.last, last.tag == s.tag, last.end + 180 >= s.start {
                out[out.count - 1].end = s.end
                out[out.count - 1].steps += s.steps
                out[out.count - 1].points += s.points
            } else {
                out.append(s)
            }
        }
        return out
    }
}
