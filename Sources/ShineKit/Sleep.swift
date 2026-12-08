import Foundation

public enum SleepStage: Int, Equatable, Sendable { case awake, light, deep }

public struct SleepSession: Equatable, Identifiable, Sendable {
    public let start: Date
    public let end: Date
    public let lightMinutes: Int
    public let deepMinutes: Int
    public let quality: Int
    /// One entry per minute from `start`.
    public var stages: [SleepStage] = []
    /// Added or adjusted by the user.
    public var manual = false
    public var id: Date { start }
    public var asleepMinutes: Int { lightMinutes + deepMinutes }
}

/// Sleep detection from movement variance. A reimplementation of the official
/// app's native algorithm as read from decompiler output; the constants are
/// reliable, the trimming of a night's edges less so, and none of it has been
/// compared with the original on a real night.
public enum SleepDetector {
    private typealias State = SleepStage

    private struct Run { let range: Range<Int>; let value: Bool }

    private static func runs(_ flags: [Bool]) -> [Run] {
        var out: [Run] = []
        var start = 0
        for i in flags.indices where i + 1 == flags.count || flags[i + 1] != flags[i] {
            out.append(Run(range: start..<(i + 1), value: flags[i]))
            start = i + 1
        }
        return out
    }

    /// A tracker lying on a table reads the sensor's noise floor, this or less, in
    /// all but a few minutes in a thousand (measured over a month unworn). One worn
    /// by a motionless sleeper mostly reads higher.
    private static let tableVariance = 3

    /// Minutes of unbroken rest below which sleep counts for half.
    private static let shortestRestfulStretch = 75

    /// Getting into bed shows as this many restless minutes out of twenty.
    private static let settlingMinutes = 10
    /// A night still has this long to run after the wearer settles.
    private static let nightAfterSettling = 240
    /// Walking this much within twenty minutes of a morning is getting up.
    private static let gettingUpSteps = 100

    /// Minutes whose surroundings look like a tracker lying on its own.
    private static func onTable(_ minutes: [Minute]) -> [Bool] {
        let flat = minutes.map { $0.variance >= 0 && $0.variance <= tableVariance }
        return flat.indices.map { i in
            // Judged on the quarter hour around, so a lone bump on the table is nothing.
            let window = max(0, i - 7)...min(flat.count - 1, i + 7)
            return window.filter { flat[$0] }.count * 10 >= window.count * 9
        }
    }

    /// Which minutes were still, and what stage each looks like. `minutes` must be
    /// consecutive. `worn` says the tracker is known to have been on someone.
    private static func classify(
        _ minutes: [Minute], worn: Bool = false
    ) -> (quiet: [Bool], state: [SleepStage]) {
        let n = minutes.count
        guard n > 0 else { return ([], []) }

        var quiet = minutes.map { $0.variance >= 0 && $0.variance <= 50 }
        // Two hours or more lying on its own means not worn. The official app counted
        // any stillness that long, which discards the nights of still sleepers; this
        // departs from it by also requiring the readings of a tracker on a table.
        if !worn {
            let table = onTable(minutes)
            let alone = minutes.indices.map { quiet[$0] && table[$0] }
            for run in runs(alone) where run.value && run.range.count >= 121 {
                for i in run.range { quiet[i] = false }
            }
        }
        var resting = (0..<n).map { i in
            (max(0, i - 4)...min(n - 1, i + 4)).filter { quiet[$0] }.count > 4
        }
        for run in runs(resting) where run.value && run.range.count < 5 {
            for i in run.range { resting[i] = false }
        }
        var state: [State] = (0..<n).map { i in
            guard resting[i] else { return .awake }
            var disturbance = 0.0
            for j in max(0, i - 9)...min(n - 1, i + 9) where !quiet[j] {
                disturbance += pow(0.980199, Double((i - j) * (i - j)))
            }
            return disturbance < 1.00265 ? .deep : .light
        }
        for run in runs(state.map { $0 == .deep }) where run.value && run.range.count < 5 {
            for i in run.range { state[i] = .light }
        }
        for run in runs(state.map { $0 == .awake }) where run.value && run.range.count < 5 {
            for i in run.range { state[i] = .light }
        }

        return (quiet, state)
    }

    /// A night over a span the user chose. Minutes without a record count as light
    /// sleep, so a night can be entered even if the tracker wasn't worn.
    static func session(
        from start: Date, to end: Date, minutes: [Minute], creditShortRests: Bool = false
    ) -> SleepSession {
        let length = max(0, Int(end.timeIntervalSince(start) / 60))
        var stages = [SleepStage](repeating: .light, count: length)
        // The user says this was sleep, so stillness here cannot mean "not worn".
        let state = classify(minutes, worn: true).state
        // Gaps carry no movement at all; a record without variance still has counts.
        for (i, m) in minutes.enumerated() where m.variance < 10000 || m.steps > 0 || m.points > 0 {
            let offset = Int((m.start.timeIntervalSince(start) / 60).rounded(.down))
            if stages.indices.contains(offset) { stages[offset] = state[i] }
        }
        var wake = 0, penalty = 0.0
        for stage in stages + [.light] {
            if stage == .awake {
                wake += 1
            } else {
                penalty += pow(Double(wake) / 60, 2)
                wake = 0
            }
        }
        var deep = stages.filter { $0 == .deep }.count
        var asleep = stages.filter { $0 != .awake }.count
        if creditShortRests { (asleep, deep) = credit(&stages) }
        return SleepSession(
            start: start, end: end, lightMinutes: asleep - deep, deepMinutes: deep,
            quality: score(asleep: asleep, deep: deep, length: length, penalty: penalty),
            stages: stages, manual: !creditShortRests)
    }

    /// What a night's stages add up to. A stretch of rest under 75 minutes cannot have
    /// been deep, so it becomes light and counts for half: getting to sleep and
    /// waking take time. Returns the minutes credited as asleep and as deep.
    static func credit(_ stages: inout [SleepStage]) -> (asleep: Int, deep: Int) {
        var asleep = 0, deep = 0
        for run in runs(stages.map { $0 != .awake }) where run.value {
            if run.range.count < shortestRestfulStretch {
                for i in run.range { stages[i] = .light }
                asleep += run.range.count / 2
            } else {
                asleep += run.range.count
                deep += run.range.filter { stages[$0] == .deep }.count
            }
        }
        return (asleep, deep)
    }

    private static func score(asleep: Int, deep: Int, length: Int, penalty: Double) -> Int {
        guard length > 1 else { return 0 }
        let s = Double(asleep) / 60, d = Double(deep) / 60, t = Double(length - 1) / 60
        return max(0, min(100, Int(((s + s / t + d + d / t - penalty.squareRoot()) * 7.407407)
            .rounded(.up))))
    }

    /// `minutes` must be consecutive, one per minute. Only nights starting between
    /// 19:00 and 05:00 are kept.
    public static func sessions(
        _ minutes: [Minute], calendar: Calendar = .current
    ) -> [SleepSession] {
        let n = minutes.count
        guard n >= 150 else { return [] }
        let (quiet, state) = classify(minutes)

        let wakes = runs(state.map { $0 == .awake }).filter(\.value).map(\.range)
        func meanSteps(_ r: Range<Int>) -> Double {
            Double(r.reduce(0) { $0 + minutes[$1].steps }) / Double(max(1, r.count))
        }
        var marks: [Int] = []
        if (wakes.first?.lowerBound ?? 1) > 0 { marks.append(0) }
        marks += wakes.filter { $0.count >= 5 }.map { $0.upperBound - 1 }
        var i = 0
        while i + 1 < marks.count {
            let span = marks[i]..<marks[i + 1]
            let awake = Double(span.filter { state[$0] == .awake }.count) / Double(max(1, span.count))
            if span.count <= 180, awake >= 0.4 || (awake >= 0.2 && meanSteps(span) >= 2.9) {
                marks.remove(at: i)
                i = max(0, i - 1)
            } else {
                i += 1
            }
        }

        /// Time awake in the night, with little walking, between two good stretches of
        /// sleep: a trip to the toilet, not the end of the night. It still counts
        /// against the sleep and the steps still count as steps.
        func interruption(_ wake: Range<Int>) -> Bool {
            guard wake.count <= 90, wake.reduce(0, { $0 + minutes[$1].steps }) < 100 else {
                return false
            }
            let hour = calendar.component(.hour, from: minutes[wake.lowerBound].start)
            guard hour < 6 || hour >= 19 else { return false }
            var before = 0, after = 0
            var i = wake.lowerBound - 1
            while i >= 0, state[i] != .awake { before += 1; i -= 1 }
            i = wake.upperBound
            while i < n, state[i] != .awake { after += 1; i += 1 }
            return before >= 30 && after >= 60
        }
        let strongWakes = wakes.filter {
            (($0.count >= 20 && meanSteps($0) > 1) || $0.count >= 60) && !interruption($0)
        }
        let lastLight = state.lastIndex(of: .light) ?? n - 1
        /// The minute the wearer last settled down: the end of a bout of movement
        /// between 19:00 and 02:00 with most of a night still to come. Stillness before
        /// it was resting, reading or the tracker lying about, not sleep.
        func settled(_ range: ClosedRange<Int>) -> Int? {
            let restless = { (i: Int) in minutes[i].variance > 50 }
            return range.reversed().first { i in
                guard restless(i), range.upperBound - i >= nightAfterSettling else { return false }
                let hour = calendar.component(.hour, from: minutes[i].start)
                guard hour >= 19 || hour < 2 else { return false }
                return (max(0, i - 19)...i).filter(restless).count >= settlingMinutes
            }
        }
        /// The first minute of getting up for the day: a real walk in the morning, after
        /// most of a night, with less than an hour of the night said to follow it.
        func gotUp(_ range: ClosedRange<Int>) -> Int? {
            range.first { i in
                guard minutes[i].steps > 0, i - range.lowerBound >= nightAfterSettling,
                      range.upperBound - i < 80,
                      (5..<12).contains(calendar.component(.hour, from: minutes[i].start))
                else { return false }
                return (i..<min(n, i + 20)).reduce(0) { $0 + minutes[$1].steps } >= gettingUpSteps
            }
        }
        let off = Wear.flags(minutes)
        var found: [SleepSession] = []
        var accepted = -1
        for mark in marks where mark > accepted {
            var start = (mark..<n).first { state[$0] != .awake } ?? mark
            var end = lastLight
            var skip = false
            for wake in strongWakes {
                if mark < wake.lowerBound {
                    end = wake.lowerBound - 1
                    break
                } else if mark < wake.upperBound, wake.upperBound - 1 - mark >= 60 {
                    skip = true
                    break
                }
            }
            end = min(max(end, 0), n - 1)
            guard !skip, start < end else { continue }

            // Trim a short, restful-looking head or tail that wakefulness cuts off.
            let chunks = runs((start...end).map { state[$0] != .awake })
                .map { Run(range: ($0.range.lowerBound + start)..<($0.range.upperBound + start),
                           value: $0.value) }
            func restless(_ r: Range<Int>) -> Int {
                guard let a = r.first(where: { quiet[$0] }),
                      let b = r.last(where: { quiet[$0] }) else { return 0 }
                return (a...b).filter { !quiet[$0] }.count
            }
            if let c = chunks.first(where: \.value), let w = chunks.first(where: { !$0.value }),
               Double(c.range.upperBound - start) <= 0.25 * Double(end - start + 1),
               restless(c.range) <= c.range.count / 60 + 1 {
                start = w.range.upperBound
            }
            if let c = chunks.last(where: \.value), let w = chunks.last(where: { !$0.value }),
               Double(end - w.range.lowerBound + 1) <= 0.25 * Double(end - start + 1),
               restless(c.range) <= c.range.count / 60 + 1 {
                end = w.range.lowerBound - 1
            }
            if start < end, let bed = settled(start...end) {
                start = (bed + 1...end).first { state[$0] != .awake } ?? end
            }
            if start < end, let up = gotUp(start...end) { end = up - 1 }
            // A tracker that was off says nothing about sleep.
            while start < end, off[start] || state[start] == .awake { start += 1 }
            while start < end, off[end] || state[end] == .awake { end -= 1 }
            guard start < end else { continue }

            let span = start...end
            let length = span.count
            guard let first = span.first(where: { quiet[$0] }),
                  let last = span.last(where: { quiet[$0] }),
                  (first...last).filter({ !quiet[$0] }).count > length / 60 + 1 else { continue }
            let worn = { (i: Int) in off[i] ? SleepStage.awake : state[i] }
            let deep = span.filter { worn($0) == .deep }.count
            let asleep = span.filter { worn($0) != .awake }.count
            guard (150...1200).contains(asleep), Double(asleep) / Double(length) >= 0.6 else {
                continue
            }
            accepted = end
            let hour = calendar.component(.hour, from: minutes[start].start)
            let early = hour < 5 || (hour == 5 && calendar.component(.minute, from: minutes[start].start) == 0)
            guard hour >= 19 || early else { continue }

            var penalty = 0.0
            for wake in wakes where wake.lowerBound >= start && wake.upperBound - 1 < end {
                penalty += pow(Double(wake.count) / 60, 2)
            }
            // Getting to sleep and waking take time: a stretch of less than 75 minutes
            // cannot have been deep, and counts for half.
            var stages = span.map(worn)
            let (credited, creditedDeep) = credit(&stages)
            let quality = score(
                asleep: credited, deep: creditedDeep, length: length, penalty: penalty)
            found.append(SleepSession(
                start: minutes[start].start, end: minutes[start].start + Double(length) * 60,
                lightMinutes: credited - creditedDeep, deepMinutes: creditedDeep,
                quality: quality, stages: stages))
        }
        return found
    }
}
