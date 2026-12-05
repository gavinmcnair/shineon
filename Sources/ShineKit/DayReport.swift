import Foundation

/// What one local day adds up to.
public struct DayReport: Equatable, Sendable {
    public var distanceKm: Double?
    public var calories: Double?
    public var activities: [ActivitySession] = []
    /// Nights ending on this day.
    public var sleep: [SleepSession] = []

    public init() {}

    public static func make(
        database: ShineDatabase, serial: String, day: Date, now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> DayReport {
        var report = DayReport()
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return report }
        let minutes = try database.minutes(serial: serial, in: interval)

        report.activities = ActivityDetector.sessions(minutes, tapMeans: try database.tapMeans())

        let around = DateInterval(start: interval.start - 86400, end: interval.end)
        report.sleep = SleepDetector.sessions(
            filled(try database.minutes(serial: serial, in: around)), calendar: calendar
        ).filter { interval.contains($0.end) }

        if !minutes.isEmpty, let profile = try database.profile() {
            report.distanceKm = profile.distanceKm(stepsPerMinute: minutes.map(\.steps))
            // Tagging changes what a session's points are worth.
            let adjustment = report.activities.reduce(0) { total, session in
                total + session.points - minutes
                    .filter { $0.start >= session.start && $0.start < session.end }
                    .reduce(0) { $0 + $1.points }
            }
            let isToday = calendar.isDate(day, inSameDayAs: now)
            report.calories = profile.calories(
                rawPoints: minutes.reduce(0) { $0 + $1.points } + adjustment,
                hours: isToday ? now.timeIntervalSince(interval.start) / 3600 : 24,
                age: calendar.component(.year, from: day) - profile.birthYear)
        }
        return report
    }

    /// One entry for every minute from the first to the last; missing ones count as
    /// not still, with no movement.
    static func filled(_ minutes: [Minute]) -> [Minute] {
        var out: [Minute] = []
        for m in minutes {
            if var next = out.last?.start.addingTimeInterval(60) {
                while next < m.start {
                    out.append(Minute(start: next, steps: 0, points: 0))
                    next += 60
                }
            }
            out.append(m)
        }
        return out
    }
}
