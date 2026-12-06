import Foundation

/// Habits that show up across days. These go beyond what the official app offered.
public enum Patterns {
    /// Steps usually taken by this time of day: the average over the last fortnight's
    /// days with data, given at least five.
    public static func usualSteps(
        database: ShineDatabase, serial: String, by now: Date, calendar: Calendar = .current
    ) throws -> Int? {
        let today = calendar.startOfDay(for: now)
        let elapsed = now.timeIntervalSince(today)
        var totals: [Int] = []
        for back in 1...14 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            let all = try database.minutes(
                serial: serial, in: DateInterval(start: day, duration: 86400))
            guard all.contains(where: { $0.steps > 0 }) else { continue }
            totals.append(all.filter { $0.start < day + elapsed }.reduce(0) { $0 + $1.steps })
        }
        return totals.count >= 5 ? totals.reduce(0, +) / totals.count : nil
    }

    /// The weekday (1 is Sunday) with the most steps on average, given two weeks of data.
    public static func busiestWeekday(
        _ days: [DayProgress], calendar: Calendar = .current
    ) -> (weekday: Int, steps: Int)? {
        let walked = days.filter { $0.steps > 0 }
        guard walked.count >= 14 else { return nil }
        let grouped = Dictionary(grouping: walked) { calendar.component(.weekday, from: $0.day) }
        return grouped.map { ($0.key, $0.value.reduce(0) { $0 + $1.steps } / $0.value.count) }
            .max { $0.1 < $1.1 || ($0.1 == $1.1 && $0.0 > $1.0) }
    }

    /// Typical bedtime and waking, as minutes after midnight, and how far bedtimes
    /// scatter, given at least three nights.
    public static func bedtimes(
        _ nights: [SleepSession], calendar: Calendar = .current
    ) -> (bed: Int, wake: Int, spread: Int)? {
        let nights = nights.filter { $0.end.timeIntervalSince($0.start) >= 3 * 3600 } // not naps
        guard nights.count >= 3 else { return nil }
        func minutes(_ date: Date) -> Int {
            calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }
        // Counted from noon, so that 23:50 and 00:10 are neighbours.
        let beds = nights.map { (minutes($0.start) + 720) % 1440 }
        let wakes = nights.map { (minutes($0.end) + 720) % 1440 }
        let bed = beds.reduce(0, +) / beds.count
        let wake = wakes.reduce(0, +) / wakes.count
        let spread = beds.reduce(0) { $0 + abs($1 - bed) } / beds.count
        return ((bed + 720) % 1440, (wake + 720) % 1440, spread)
    }
}
