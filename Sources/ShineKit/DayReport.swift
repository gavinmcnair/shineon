import Foundation

/// What one local day adds up to.
public struct DayReport: Equatable, Sendable {
    public var distanceKm: Double?
    public var calories: Double?
    public var activities: [ActivitySession] = []
    /// Nights ending on this day.
    public var sleep: [SleepSession] = []
    /// A likely night, offered when none was found.
    public var suggestedSleep: DateInterval?
    /// When the tracker was off, within this day.
    public var unworn: [DateInterval] = []

    public init() {}

    public static func make(
        database: ShineDatabase, serial: String, day: Date, now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> DayReport {
        var report = DayReport()
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return report }
        let minutes = try database.minutes(serial: serial, in: interval)

        // Only corrections near this day matter, and each costs work to apply.
        let near = DateInterval(start: interval.start - 86400, end: interval.end + 86400)
        let corrections = try database.corrections(serial: serial)
            .filter { $0.start < near.end && $0.end > near.start }
        // A corrected session may run past midnight, so it needs the next day too.
        var wide = corrections.contains { $0.subject == .activity }
            ? try database.minutes(serial: serial, in: near) : minutes
        var today = minutes
        if minutes.contains(where: \.tripleTap) {
            // Triple taps about going to bed or waking are not exercise tags, and a
            // bedtime tap belongs to a night that ends tomorrow.
            let span = DateInterval(start: near.start, end: near.end)
            let nights = filled(try database.minutes(serial: serial, in: span))
            let used = TapSleep.resolve(
                SleepDetector.sessions(nights, calendar: calendar), minutes: nights,
                calendar: calendar).used
            func without(_ list: [Minute]) -> [Minute] {
                list.map { m in
                    var m = m
                    if used.contains(m.start) { m.tripleTap = false }
                    return m
                }
            }
            today = without(minutes)
            wide = without(wide)
        }
        report.activities = ActivityDetector.applying(
            corrections,
            to: ActivityDetector.sessions(today, tapMeans: try database.tapMeans()),
            minutes: wide
        ).filter { $0.start >= interval.start && $0.start < interval.end }

        let around = DateInterval(start: interval.start - 86400, end: interval.end)
        let nights = filled(try database.minutes(serial: serial, in: around))
        let known = nightSessions(nights, corrections: corrections, calendar: calendar)
        report.sleep = known.filter { $0.end > interval.start && $0.end <= interval.end }
        // A night the user vouches for was worn, whatever the readings say.
        report.unworn = Wear.unworn(nights).compactMap { $0.intersection(with: interval) }
            .filter { off in
                off.duration > 0 && !known.contains { $0.start < off.end && off.start < $0.end }
            }
        if report.sleep.isEmpty,
           let span = SleepSuggestion.night(nights, endingOn: day, calendar: calendar) {
            // Not over sleep already recorded, nor once the user has had their say.
            let taken = known.contains { $0.start < span.end && span.start < $0.end }
                || corrections.contains {
                    $0.subject == .sleep && ($0.overlaps(span.start, span.end)
                        || ($0.end > interval.start && $0.end <= interval.end))
                }
            if !taken { report.suggestedSleep = span }
        }

        if !minutes.isEmpty, var profile = try database.profile() {
            // Past days keep the weight they were lived at.
            if let then = try database.weight(asOf: interval.end) { profile.weightKg = then }
            report.distanceKm = profile.distanceKm(stepsPerMinute: minutes.map(\.steps))
            // Tagging changes what a session's points are worth.
            let adjustment = report.activities.reduce(0) { total, session in
                total + session.points - wide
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

    /// Nights found in `nights`: detected, then anchored by triple taps about sleep,
    /// then changed by the user's corrections.
    static func nightSessions(
        _ nights: [Minute], corrections: [Correction], calendar: Calendar
    ) -> [SleepSession] {
        let found = TapSleep.apply(
            to: SleepDetector.sessions(nights, calendar: calendar), minutes: nights,
            calendar: calendar)
        return SleepDetector.applying(corrections, to: found, minutes: nights)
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
