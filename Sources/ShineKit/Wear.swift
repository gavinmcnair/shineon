import Foundation

/// When the tracker was not on anyone. Lying on its own it reads the sensor's noise
/// floor, 2 or less in 99% of minutes (measured over a month in storage), whereas
/// even a still sleeper mostly reads 3 or more.
public enum Wear {
    private static let floor = 2
    /// The odd 3 turns up on a table too, and joins a stretch at its edges.
    private static let nearFloor = 3
    /// Shorter stretches could be a very still wearer.
    private static let shortest = 45

    /// One flag per minute; `minutes` must be consecutive. Minutes without a record
    /// or a reading are never counted as unworn.
    static func flags(_ minutes: [Minute]) -> [Bool] {
        let n = minutes.count
        let flat = minutes.map { $0.steps == 0 && (0...nearFloor).contains($0.variance) }
        let core = (0..<n).map { i -> Bool in
            let window = max(0, i - 7)...min(n - 1, i + 7)
            let low = window.filter { (0...floor).contains(minutes[$0].variance) }.count
            return flat[i] && low * 5 >= window.count * 4
        }
        var out = [Bool](repeating: false, count: n)
        var i = 0
        while i < n {
            guard core[i] else { i += 1; continue }
            var end = i
            while end < n, core[end] { end += 1 }
            if end - i >= shortest {
                // The window rounds off the ends of a stretch; give them back.
                var from = i, to = end
                while from > 0, i - from < 7, flat[from - 1] { from -= 1 }
                while to < n, to - end < 7, flat[to] { to += 1 }
                for j in from..<to { out[j] = true }
            }
            i = end
        }
        return out
    }

    /// The stretches the tracker was off. `minutes` must be in time order.
    public static func unworn(_ minutes: [Minute]) -> [DateInterval] {
        let minutes = DayReport.filled(minutes)
        let off = flags(minutes)
        var found: [DateInterval] = []
        var start: Date?
        for (m, isOff) in zip(minutes, off) {
            if isOff {
                start = start ?? m.start
            } else if let from = start {
                found.append(DateInterval(start: from, end: m.start))
                start = nil
            }
        }
        if let start, let last = minutes.last {
            found.append(DateInterval(start: start, end: last.start + 60))
        }
        return found
    }
}
