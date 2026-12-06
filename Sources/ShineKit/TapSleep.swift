import Foundation

/// A triple tap is a sign from the wearer, and what it means depends on their state.
/// Tapped in the evening before a night, it says "going to bed"; tapped again in the
/// morning, "awake". That is better evidence than stillness, which cannot tell lying
/// awake from sleeping. A tap while active still tags an exercise.
public enum TapSleep {
    /// A night between a tap and the next one is at least this long, and at most that.
    static let shortest: TimeInterval = 3 * 3600
    static let longest: TimeInterval = 14 * 3600
    /// More steps than this within 10 minutes of a tap means the wearer is active.
    static let activeSteps = 200

    /// A morning tap this long after the detected end still ends the night.
    static let lateWake: TimeInterval = 120 * 60

    /// `sessions` as detected; `minutes` must be consecutive and carry the taps.
    public static func apply(
        to sessions: [SleepSession], minutes: [Minute], calendar: Calendar = .current
    ) -> [SleepSession] {
        resolve(sessions, minutes: minutes, calendar: calendar).sessions
    }

    /// The nights after the taps, and the taps that were about sleep, which then mean
    /// nothing as exercise tags.
    public static func resolve(
        _ sessions: [SleepSession], minutes: [Minute], calendar: Calendar = .current
    ) -> (sessions: [SleepSession], used: Set<Date>) {
        // A person who took over 200 steps in the 10 minutes either side is active, so
        // the tap tags an exercise. Idle, it is about sleep.
        let taps = minutes.filter(\.tripleTap).filter { tap in
            minutes.reduce(0) { total, m in
                abs(m.start.timeIntervalSince(tap.start)) <= 600 ? total + m.steps : total
            } <= activeSteps
        }.map(\.start)
        guard !taps.isEmpty else { return (sessions, []) }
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
        return (out.sorted { $0.start < $1.start }, used)
    }

    private static func isEvening(_ date: Date, _ calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 19 || hour < 5
    }

    private static func isMorning(_ date: Date, _ calendar: Calendar) -> Bool {
        (3..<13).contains(calendar.component(.hour, from: date))
    }
}
