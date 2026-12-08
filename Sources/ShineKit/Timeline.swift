import Foundation

/// One thing that happened during a day.
public struct TimelineEvent: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case woke(SleepSession)
        case activity(ActivitySession, Intensity)
        case goalReached
        case streak(Int)
        case weighed(WeighIn)
        case ate(Meal)
        /// The tracker's clock moved by this many minutes, as after travel.
        case zoneChanged(Int)
        /// The tracker was off, so nothing here was recorded about the wearer.
        case notWorn(DateInterval)
    }

    public let at: Date
    public let kind: Kind
    /// How far an activity on foot went, once measurements are known.
    public let distanceKm: Double?
    public var id: String { "\(at.timeIntervalSince1970) \(kind)" }

    public init(at: Date, kind: Kind, distanceKm: Double? = nil) {
        self.at = at
        self.kind = kind
        self.distanceKm = distanceKm
    }
}

public enum Timeline {
    /// The day in time order, built from its report and the user's entries.
    public static func events(
        database: ShineDatabase, serial: String, day: Date, report: DayReport,
        history: [DayProgress]? = nil, calendar: Calendar = .current
    ) throws -> [TimelineEvent] {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
        var events = report.sleep.map { TimelineEvent(at: $0.end, kind: .woke($0)) }
        events += report.unworn.map { TimelineEvent(at: $0.start, kind: .notWorn($0)) }

        let goal = try database.goal(serial: serial, on: day, calendar: calendar)
        let pointsGoal = try database.devices().first { $0.serial == serial }?.goalPoints ?? 2500
        let profile = try database.profile()
        events += try report.activities.map { session in
            // Steps say nothing about the distance of a ride or a swim.
            var km: Double?
            if let profile, session.steps > 0, session.tag != .cycle, session.tag != .swim {
                km = profile.distanceKm(stepsPerMinute: try database.minutes(
                    serial: serial, in: DateInterval(start: session.start, end: session.end))
                    .filter { $0.start < session.end }.map(\.steps))
            }
            return TimelineEvent(
                at: session.start,
                kind: .activity(session, Intensity(points: session.points, goal: pointsGoal)),
                distanceKm: km)
        }

        if let goal {
            var steps = 0, points = 0
            for minute in try database.minutes(serial: serial, in: interval) {
                steps += minute.steps
                points += minute.points
                guard goal.progress(steps: steps, points: points) >= 1 else { continue }
                events.append(TimelineEvent(at: minute.start, kind: .goalReached))
                let all = try history ?? database.progress(serial: serial, calendar: calendar)
                let run = Records(
                    all.filter { $0.day < interval.end }, today: day, calendar: calendar).streak
                if run >= 3 {
                    events.append(TimelineEvent(at: minute.start + 1, kind: .streak(run)))
                }
                break
            }
        }

        events += try database.weighIns(in: interval)
            .filter { $0.at < interval.end }.map { TimelineEvent(at: $0.at, kind: .weighed($0)) }
        events += try database.meals(in: interval)
            .filter { $0.at < interval.end }.map { TimelineEvent(at: $0.at, kind: .ate($0)) }
        events += try database.zoneChanges(serial: serial)
            .filter { $0.at >= interval.start && $0.at < interval.end }
            .map { TimelineEvent(at: $0.at, kind: .zoneChanged($0.minutes)) }
        return events.sorted { $0.at < $1.at }
    }
}

public extension ShineDatabase {
    /// Points in each quarter hour of a day that has any, as the official graph showed.
    func quarterHours(serial: String, in interval: DateInterval) throws -> [StepsBucket] {
        var totals: [Date: Int] = [:]
        for m in try minutes(serial: serial, in: interval) {
            let slot = Date(timeIntervalSince1970:
                (m.start.timeIntervalSince1970 / 900).rounded(.down) * 900)
            totals[slot, default: 0] += m.points
        }
        return totals.sorted { $0.key < $1.key }
            .map { StepsBucket(start: $0.key, steps: $0.value * 2 / 5) }
    }

    /// One row per day with data, and one per night and activity, corrections included.
    func summaryCSV(serial: String, calendar: Calendar = .current) throws -> String {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"
        let time = ISO8601DateFormatter()
        time.timeZone = calendar.timeZone
        var lines = ["date,steps,points,distance_km,calories_kcal,sleep_minutes,activities"]
        for total in try dailyTotals(serial: serial) {
            let r = try DayReport.make(
                database: self, serial: serial, day: total.day, calendar: calendar)
            let sessions = r.activities.map {
                "\($0.tag?.rawValue ?? "Activity") \(time.string(from: $0.start))"
                    + " \(Int($0.duration / 60))min"
            }.joined(separator: "; ")
            lines.append([
                date.string(from: total.day), String(total.steps), String(total.points * 2 / 5),
                r.distanceKm.map { String(format: "%.3f", $0) } ?? "",
                r.calories.map { String(Int($0)) } ?? "",
                String(r.sleep.reduce(0) { $0 + $1.asleepMinutes }),
                "\"\(sessions)\"",
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
