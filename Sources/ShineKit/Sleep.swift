import Foundation

public struct SleepSession: Equatable, Identifiable, Sendable {
    public let start: Date
    public let end: Date
    public let lightMinutes: Int
    public let deepMinutes: Int
    public let quality: Int
    public var id: Date { start }
    public var asleepMinutes: Int { lightMinutes + deepMinutes }
}

/// Sleep detection from movement variance. A reimplementation of the official
/// app's native algorithm as read from decompiler output; the constants are
/// reliable, the trimming of a night's edges less so, and none of it has been
/// compared with the original on a real night.
public enum SleepDetector {
    private enum State { case awake, light, deep }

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

    /// `minutes` must be consecutive, one per minute. Only nights starting between
    /// 19:00 and 05:00 are kept.
    public static func sessions(
        _ minutes: [Minute], calendar: Calendar = .current
    ) -> [SleepSession] {
        let n = minutes.count
        guard n >= 150 else { return [] }

        // Quiet minutes; two hours or more of unbroken stillness means not worn.
        var quiet = minutes.map { $0.variance >= 0 && $0.variance <= 50 }
        for run in runs(quiet) where run.value && run.range.count >= 121 {
            for i in run.range { quiet[i] = false }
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

        let strongWakes = wakes.filter { ($0.count >= 20 && meanSteps($0) > 1) || $0.count >= 60 }
        let lastLight = state.lastIndex(of: .light) ?? n - 1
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
            guard start < end else { continue }

            let span = start...end
            let length = span.count
            guard let first = span.first(where: { quiet[$0] }),
                  let last = span.last(where: { quiet[$0] }),
                  (first...last).filter({ !quiet[$0] }).count > length / 60 + 1 else { continue }
            let deep = span.filter { state[$0] == .deep }.count
            let asleep = span.filter { state[$0] != .awake }.count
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
            let s = Double(asleep) / 60, d = Double(deep) / 60, t = Double(end - start) / 60
            let quality = min(100, Int(((s + s / t + d + d / t - penalty.squareRoot()) * 7.407407)
                .rounded(.up)))
            found.append(SleepSession(
                start: minutes[start].start, end: minutes[start].start + Double(length) * 60,
                lightMinutes: asleep - deep, deepMinutes: deep, quality: quality))
        }
        return found
    }
}
