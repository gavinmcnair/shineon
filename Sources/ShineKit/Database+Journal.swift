import Foundation
import SQLite3

/// Hand-made entries, battery readings and time zones.
extension ShineDatabase {
    // MARK: - Journal

    func journal(_ kind: String, in interval: DateInterval) throws -> [(UUID, Date, String)] {
        try run("SELECT id, at, value FROM journal WHERE kind = ? AND at >= ? AND at <= ? ORDER BY at", [
            .text(kind), .real(interval.start.timeIntervalSince1970),
            .real(interval.end.timeIntervalSince1970),
        ]).compactMap { row in
            guard case .text(let id) = row[0], let id = UUID(uuidString: id),
                  case .real(let at) = row[1], case .text(let value) = row[2] else { return nil }
            return (id, Date(timeIntervalSince1970: at), value)
        }
    }

    func saveJournal(_ kind: String, _ id: UUID, _ at: Date, _ value: String) throws {
        try run("INSERT OR REPLACE INTO journal VALUES (?,?,?,?)",
                [.text(id.uuidString), .text(kind), .real(at.timeIntervalSince1970), .text(value)])
    }

    func deleteJournal(_ id: UUID) throws {
        try run("DELETE FROM journal WHERE id = ?", [.text(id.uuidString)])
        try run("INSERT OR IGNORE INTO deleted VALUES (?)", [.text(id.uuidString)])
    }

    // MARK: - Battery

    /// Keeps one reading a day, enough to see the trend.
    public func noteBattery(_ percent: Int, serial: String, at date: Date = Date()) throws {
        try run("""
            DELETE FROM battery_log WHERE serial = ?
            AND date(at, 'unixepoch', 'localtime') = date(?, 'unixepoch', 'localtime')
            """, [.text(serial), .real(date.timeIntervalSince1970)])
        try run("INSERT INTO battery_log VALUES (?,?,?)",
                [.text(serial), .real(date.timeIntervalSince1970), .int(Int64(percent))])
    }

    public func batteryReadings(serial: String) throws -> [BatteryReading] {
        try run("SELECT at, percent FROM battery_log WHERE serial = ? ORDER BY at",
                [.text(serial)]).compactMap { row in
            guard case .real(let at) = row[0], case .int(let percent) = row[1] else { return nil }
            return BatteryReading(at: Date(timeIntervalSince1970: at), percent: Int(percent))
        }
    }

    // MARK: - Time zones

    /// Moments the tracker's clock changed its offset from UTC, read from the files.
    public func zoneChanges(serial: String) throws -> [(at: Date, minutes: Int)] {
        lock.lock()
        defer { lock.unlock() }
        var stored: Int64 = 0
        if case .int(let n)? = try run(
            "SELECT COUNT(*) FROM raw_files WHERE serial = ?", [.text(serial)]).first?.first {
            stored = n
        }
        if let known = zoneCache[serial], known.files == stored { return known.changes }
        let files = try run("SELECT data FROM raw_files WHERE serial = ?", [.text(serial)])
            .compactMap { row -> ActivityFile? in
                guard case .blob(let data) = row[0] else { return nil }
                return try? ActivityFile(data: data)
            }
            .filter { $0.start >= ClockRepair.earliestReal }
            .sorted { $0.start < $1.start }
        let changes: [(at: Date, minutes: Int)] = zip(files, files.dropFirst()).compactMap {
            before, after in
            let ended = before.minutes.last?.start ?? before.start
            // After a long silence, a different offset says nothing about when it changed.
            guard after.offsetMinutes != before.offsetMinutes,
                  after.start.timeIntervalSince(ended) < 3 * 86400 else { return nil }
            return (after.start, after.offsetMinutes - before.offsetMinutes)
        }
        zoneCache[serial] = (stored, changes)
        return changes
    }
}
