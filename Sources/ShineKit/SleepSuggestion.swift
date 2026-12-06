import Foundation

/// A fallback for nights the detector misses, such as a sleeper who hardly stirs:
/// a long stretch without walking, on someone, offered for the user to accept. It is
/// never recorded by itself.
public enum SleepSuggestion {
    static let shortest = 180
    static let longest = 14 * 60
    /// Minutes that must follow, so a night still being slept, or only partly
    /// downloaded, is not offered and then answered for.
    static let afterwards = 10
    /// Steps in one minute that mean someone is up.
    static let upSteps = 8

    /// `minutes` must be consecutive. Looks for the night ending on `day`: starting
    /// after 19:00 the evening before or before 05:00, and still going at 03:00.
    public static func night(
        _ minutes: [Minute], endingOn day: Date, calendar: Calendar = .current
    ) -> DateInterval? {
        let midnight = calendar.startOfDay(for: day)
        let earliest = midnight - 5 * 3600, latestStart = midnight + 5 * 3600
        let earliestEnd = midnight + 3 * 3600
        // Up means walking, or moving hard for several of the surrounding minutes.
        let busy = minutes.map { $0.steps >= upSteps || $0.variance > 50 }
        let up = minutes.indices.map { i in
            minutes[i].steps >= upSteps
                || (max(0, i - 4)...min(minutes.count - 1, i + 4)).filter { busy[$0] }.count >= 5
        }
        var best: Range<Int>?
        var start = 0
        for i in 0...minutes.count {
            guard i == minutes.count || up[i] else { continue }
            let run = start..<i
            start = i + 1
            guard run.count >= shortest, run.count <= longest, run.count > (best?.count ?? 0),
                  minutes.count - run.upperBound >= afterwards,
                  minutes[run.upperBound - 1].start >= earliestEnd,
                  minutes[run.lowerBound].start >= earliest,
                  minutes[run.lowerBound].start <= latestStart,
                  // A tracker on a table reads the noise floor almost throughout.
                  run.filter({ minutes[$0].variance > 3 && minutes[$0].variance < 10000 }).count * 5
                      >= run.count
            else { continue }
            best = run
        }
        return best.map {
            DateInterval(start: minutes[$0.lowerBound].start,
                         end: minutes[$0.upperBound - 1].start + 60)
        }
    }
}
