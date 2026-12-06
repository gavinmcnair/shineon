import Foundation

/// A triple tap, when it is set to mean sleep, is a sign from the wearer: tapped in the
/// evening it says "going to bed", and tapped again in the morning, "awake". That is
/// better evidence than stillness, which cannot tell lying awake from sleeping.
public enum TapSleep {
    /// A night between a tap and the next one is at least this long, and at most that.
    static let shortest: TimeInterval = 3 * 3600
    static let longest: TimeInterval = 14 * 3600
    /// A morning tap this long after the detected end still ends the night.
    static let lateWake: TimeInterval = 120 * 60

    /// `sessions` as detected; `minutes` must be consecutive and carry the taps.
    public static func apply(
        to sessions: [SleepSession], minutes: [Minute], calendar: Calendar = .current
    ) -> [SleepSession] {
        let taps = minutes.filter(\.tripleTap).map(\.start)
        guard !taps.isEmpty else { return sessions }
        var out = sessions
        var used = Set<Date>()
        var built = Set<Date>()

        // Going to bed.
        for tap in taps where !used.contains(tap) && isEvening(tap, calendar) {
            let wake = taps.first {
                !used.contains($0) && $0.timeIntervalSince(tap) >= shortest
                    && $0.timeIntervalSince(tap) <= longest
            }
            // With no morning tap, the detected end will do.
            let detected = out.first {
                $0.end.timeIntervalSince(tap) >= shortest && $0.start <= tap + 5400
                    && !built.contains($0.start)
            }
            guard let end = wake ?? detected?.end, end.timeIntervalSince(tap) >= shortest,
                  end.timeIntervalSince(tap) <= longest else { continue }
            used.insert(tap)
            if let wake { used.insert(wake) }
            out.removeAll { $0.start < end && tap < $0.end }
            out.append(SleepDetector.session(
                from: tap, to: end, minutes: minutes, creditShortRests: true))
            built.insert(tap)
        }

        // Waking up, when the evening had no tap.
        out = out.map { night in
            guard !built.contains(night.start),
                  let wake = taps.first(where: {
                      !used.contains($0) && $0.timeIntervalSince(night.start) >= shortest
                          && $0 <= night.end + lateWake && isMorning($0, calendar)
                  }) else { return night }
            used.insert(wake)
            return SleepDetector.session(
                from: night.start, to: wake, minutes: minutes, creditShortRests: true)
        }
        return out.sorted { $0.start < $1.start }
    }

    private static func isEvening(_ date: Date, _ calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 19 || hour < 5
    }

    private static func isMorning(_ date: Date, _ calendar: Calendar) -> Bool {
        (3..<13).contains(calendar.component(.hour, from: date))
    }
}
