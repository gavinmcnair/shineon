import Foundation
import SQLite3

/// Daily goals and totals.
extension ShineDatabase {
    // MARK: - Goals

    public func currentGoal(serial: String) throws -> DailyGoal? {
        if let steps = try stepGoal(serial: serial) {
            return DailyGoal(unit: .steps, value: steps)
        }
        if let points = try devices().first(where: { $0.serial == serial })?.goalPoints,
           points > 0 {
            return DailyGoal(unit: .points, value: points)
        }
        return nil
    }

    /// Before a goal first changes, records the one past days were lived under.
    public func seedGoalHistory(serial: String) throws {
        guard try goals(serial: serial).entries.isEmpty,
              let goal = try currentGoal(serial: serial) else { return }
        try run("INSERT OR REPLACE INTO goal_history VALUES (?,?,?,?)", [
            .text(serial), .text("0000-01-01"), .text(goal.unit.rawValue), .int(Int64(goal.value)),
        ])
    }

    /// Notes the goal in force today, so past days are judged against their own goal.
    public func noteGoal(serial: String, on date: Date = Date()) throws {
        // A goal not yet known is noted as none, so an earlier one doesn't carry on.
        let goal = try currentGoal(serial: serial) ?? DailyGoal(unit: .points, value: 0)
        try run("INSERT OR REPLACE INTO goal_history VALUES (?,?,?,?)", [
            .text(serial), .text(Self.dayKey(date)),
            .text(goal.unit.rawValue), .int(Int64(goal.value)),
        ])
    }

    public func goals(serial: String) throws -> GoalHistory {
        GoalHistory(entries: try run(
            "SELECT day, unit, value FROM goal_history WHERE serial = ? ORDER BY day",
            [.text(serial)]).compactMap { row in
            guard case .text(let day) = row[0], case .text(let unit) = row[1],
                  let unit = DailyGoal.Unit(rawValue: unit), case .int(let value) = row[2]
            else { return nil }
            return (day, DailyGoal(unit: unit, value: Int(value)))
        })
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Steps and raw points for each local day that has data, oldest first.
    public func dailyTotals(
        serial: String, in interval: DateInterval = DateInterval(start: .distantPast, end: .distantFuture)
    ) throws -> [(day: Date, steps: Int, points: Int)] {
        let rows = try run("""
            SELECT date(quarter * 900, 'unixepoch', 'localtime') AS day, SUM(s), SUM(p)
            FROM (\(Self.byQuarterHour)) GROUP BY day ORDER BY day
            """, [
            .text(serial), .int(Int64(interval.start.timeIntervalSince1970) / 60),
            .int(Int64(interval.end.timeIntervalSince1970) / 60),
        ])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return rows.compactMap { row in
            guard case .text(let text) = row[0], case .int(let steps) = row[1],
                  case .int(let points) = row[2], let day = formatter.date(from: text)
            else { return nil }
            return (day, Int(steps), Int(points))
        }
    }

    /// Notifications are off until asked for.
    public func alertsEnabled() throws -> Bool { try preference("alerts") == "1" }

    public func setAlertsEnabled(_ on: Bool) throws {
        try setPreference("alerts", on ? "1" : "0")
    }

    /// True the first time a kind of alert is claimed for a tracker on a day.
    func claimAlert(_ kind: ShineAlert.Kind, serial: String, on date: Date) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let key = "alert:\(kind.rawValue):\(serial)", day = Self.dayKey(date)
        guard try preference(key) != day else { return false }
        try setPreference(key, day)
        return true
    }

    /// What the menu bar shows.
    public func menuBarStyle() throws -> MenuBarStyle {
        try preference("menuBar").flatMap(MenuBarStyle.init(rawValue:)) ?? .icon
    }

    public func setMenuBarStyle(_ style: MenuBarStyle) throws {
        try setPreference("menuBar", style.rawValue)
    }

    /// How long a night's sleep to aim for.
    public func sleepGoalMinutes() throws -> Int {
        try preference("sleepGoal").flatMap(Int.init) ?? 8 * 60
    }

    public func setSleepGoalMinutes(_ minutes: Int) throws {
        try setPreference("sleepGoal", String(minutes))
    }
}
