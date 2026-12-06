import Foundation

public enum MenuBarStyle: String, CaseIterable, Identifiable, Sendable {
    case icon = "Icon", progress = "Goal progress", steps = "Progress and steps"
    public var id: Self { self }
}

public struct DailyGoal: Equatable, Sendable {
    public enum Unit: String, Sendable { case steps, points }
    public var unit: Unit
    /// Steps, or the tracker's raw points.
    public var value: Int

    public init(unit: Unit, value: Int) {
        self.unit = unit
        self.value = value
    }

    public func progress(steps: Int, points: Int) -> Double {
        value > 0 ? Double(unit == .steps ? steps : points) / Double(value) : 0
    }
}

/// The goal in force on each day.
public struct GoalHistory {
    let entries: [(day: String, goal: DailyGoal)]

    /// Days before the first note are judged against it.
    public func goal(on date: Date, calendar: Calendar = .current) -> DailyGoal? {
        let key = ShineDatabase.dayKey(date, calendar: calendar)
        let found = (entries.last { $0.day <= key } ?? entries.first)?.goal
        return found.flatMap { $0.value > 0 ? $0 : nil }
    }
}

public struct DayProgress: Equatable, Identifiable, Sendable {
    public let day: Date
    public let steps: Int
    public let points: Int
    /// Fraction of that day's goal; nil when no goal is known.
    public let progress: Double?
    public var id: Date { day }
    public var met: Bool { (progress ?? 0) >= 1 }
}

/// Streaks and personal bests over everything recorded.
public struct Records: Equatable, Sendable {
    /// Consecutive days meeting the goal, up to today. Today still counts as open.
    public var streak = 0
    public var longestStreak = 0
    public var daysMet = 0
    public var bestDay: DayProgress?
    public var bestWeek: (start: Date, steps: Int)?
    /// Average steps over days that recorded any.
    public var averageSteps = 0

    public static func == (a: Records, b: Records) -> Bool {
        a.streak == b.streak && a.longestStreak == b.longestStreak && a.daysMet == b.daysMet
            && a.bestDay == b.bestDay && a.bestWeek?.start == b.bestWeek?.start
            && a.bestWeek?.steps == b.bestWeek?.steps && a.averageSteps == b.averageSteps
    }

    /// `days` in time order; days with no data may be missing and break a streak.
    public init(_ days: [DayProgress], today: Date = Date(), calendar: Calendar = .current) {
        var run = 0
        var previous: Date?
        var weeks: [Date: Int] = [:]
        for d in days {
            let follows = previous.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
                .map { calendar.isDate($0, inSameDayAs: d.day) } ?? false
            if d.met {
                run = follows ? run + 1 : 1
                daysMet += 1
                longestStreak = max(longestStreak, run)
            } else {
                run = 0
            }
            previous = d.day
            if d.steps > (bestDay?.steps ?? 0) { bestDay = d }
            if let week = calendar.dateInterval(of: .weekOfYear, for: d.day)?.start {
                weeks[week, default: 0] += d.steps
            }
        }
        bestWeek = weeks.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }
            .flatMap { $0.value > 0 ? ($0.key, $0.value) : nil }
        let walked = days.filter { $0.steps > 0 }
        averageSteps = walked.isEmpty ? 0 : walked.reduce(0) { $0 + $1.steps } / walked.count

        let met = Set(days.filter(\.met).map { calendar.startOfDay(for: $0.day) })
        var day = calendar.startOfDay(for: today)
        if !met.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        while met.contains(day) {
            streak += 1
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? .distantPast
        }
    }
}

public extension ShineDatabase {
    /// The goal that applies to `date`: the one noted for it, else the present one.
    func goal(serial: String, on date: Date, calendar: Calendar = .current) throws -> DailyGoal? {
        if let noted = try goals(serial: serial).goal(on: date, calendar: calendar) { return noted }
        return try currentGoal(serial: serial)
    }

    func progress(
        serial: String, in interval: DateInterval = DateInterval(start: .distantPast, end: .distantFuture),
        calendar: Calendar = .current
    ) throws -> [DayProgress] {
        let history = try goals(serial: serial)
        let current = try currentGoal(serial: serial)
        return try dailyTotals(serial: serial, in: interval).map { total in
            DayProgress(
                day: total.day, steps: total.steps, points: total.points,
                progress: (history.goal(on: total.day, calendar: calendar) ?? current)?
                    .progress(steps: total.steps, points: total.points))
        }
    }
}
