import Foundation

/// Minutes spent asleep, whose movement is rolling over, not walking. Step and point
/// totals leave them out; the minutes themselves stay as recorded, for sleep and
/// calories. Rebuilt from the recordings and corrections, so it is only a cache.
extension ShineDatabase {
    /// Steps within a few minutes of each other that count as being up and about,
    /// as on a trip to the bathroom.
    static let walkSteps = 20
    static let walkGap = 3

    func createAsleepTable() throws {
        try run("""
            CREATE TABLE IF NOT EXISTS asleep (
                serial TEXT NOT NULL, minute INTEGER NOT NULL, PRIMARY KEY (serial, minute))
            WITHOUT ROWID
            """)
    }

    /// Minutes of `session` whose steps are only movement in bed.
    static func movementInBed(_ session: SleepSession, in minutes: [Minute]) -> [Date] {
        // Time awake within the night is up and about; its steps are steps.
        let inside = minutes.filter { m in
            guard m.start >= session.start, m.start < session.end,
                  m.steps > 0 || m.points > 0 else { return false }
            let offset = Int(m.start.timeIntervalSince(session.start) / 60)
            return !(session.stages.indices.contains(offset) && session.stages[offset] == .awake)
        }
        var walks: [[Minute]] = []
        for m in inside where m.steps > 0 {
            if let last = walks.last?.last, m.start.timeIntervalSince(last.start) <= Double(walkGap) * 60 {
                walks[walks.count - 1].append(m)
            } else {
                walks.append([m])
            }
        }
        let up = Set(walks.filter { $0.reduce(0) { $0 + $1.steps } >= walkSteps }
            .flatMap { $0 }.map(\.start))
        return inside.map(\.start).filter { !up.contains($0) }
    }

    /// Works out the asleep minutes of the days from `since` on (all of them, by
    /// default) for every tracker with data.
    public func refreshAsleep(
        since: Date = .distantPast, calendar: Calendar = .current
    ) throws {
        let serials = try run("SELECT DISTINCT serial FROM activity").compactMap { row -> String? in
            guard case .text(let s) = row[0] else { return nil }
            return s
        }
        for serial in serials {
            let lowest = since == .distantPast ? nil
                : Int64(since.timeIntervalSince1970) / 60
            let days = try run("""
                SELECT DISTINCT date(minute * 60, 'unixepoch', 'localtime') FROM activity
                WHERE serial = ? AND minute >= ?
                """, [.text(serial), .int(lowest ?? 0)])
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            let corrections = try self.corrections(serial: serial)
            let tapMeans = try self.tapMeans()
            var found: [Int64] = []
            var from = Int64.max, until = Int64.min
            for row in days {
                guard case .text(let text) = row[0], let day = formatter.date(from: text),
                      let interval = calendar.dateInterval(of: .day, for: day) else { continue }
                from = min(from, Int64(interval.start.timeIntervalSince1970) / 60 - 1440)
                until = max(until, Int64(interval.end.timeIntervalSince1970) / 60)
                let around = DateInterval(start: interval.start - 86400, end: interval.end)
                let nights = DayReport.filled(try minutes(serial: serial, in: around))
                let sessions = DayReport.nightSessions(
                    nights, corrections: corrections, tapMeans: tapMeans, calendar: calendar)
                for s in sessions where s.end > interval.start && s.end <= interval.end {
                    found += Self.movementInBed(s, in: nights)
                        .map { Int64($0.timeIntervalSince1970) / 60 }
                }
            }
            guard from <= until else { continue }
            try transaction {
                try run("DELETE FROM asleep WHERE serial = ? AND minute >= ? AND minute < ?",
                        [.text(serial), .int(from), .int(until)])
                for minute in Set(found) {
                    try run("INSERT OR IGNORE INTO asleep VALUES (?, ?)",
                            [.text(serial), .int(minute)])
                }
            }
        }
    }
}
