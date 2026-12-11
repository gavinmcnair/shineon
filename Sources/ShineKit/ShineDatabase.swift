import CryptoKit
import Foundation
import SQLite3

public struct DatabaseError: Error, CustomStringConvertible {
    public let description: String
}

/// Everything stored for one tracker.
public struct HistorySummary: Equatable, Sendable {
    public let first: Date
    public let last: Date
    public let days: Int
    public let steps: Int
}

/// All local storage: registered trackers, minute-by-minute activity, and every
/// downloaded file exactly as received.
public final class ShineDatabase: @unchecked Sendable {
    /// `SHINE_DATA` points development runs at a copy, away from the real history.
    public static var dataDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["SHINE_DATA"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("shineon", isDirectory: true)
    }

    enum Value {
        case int(Int64), real(Double), text(String), blob(Data), null
    }

    let lock = NSRecursiveLock()
    private(set) var handle: OpaquePointer?
    /// Time zone changes, kept until another file arrives.
    var zoneCache: [String: (files: Int64, changes: [(at: Date, minutes: Int)])] = [:]

    public init(url: URL = ShineDatabase.dataDirectory.appendingPathComponent("shineon.sqlite"))
        throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open(url.path, &handle) == SQLITE_OK else { throw lastError() }
        sqlite3_busy_timeout(handle, 5000)
        try run("""
            CREATE TABLE IF NOT EXISTS devices (
                serial TEXT PRIMARY KEY, nickname TEXT NOT NULL, model TEXT, firmware TEXT,
                hardware TEXT, last_seen REAL, clock_set REAL, clock_zone TEXT,
                battery INTEGER, goal_points INTEGER,
                current_points INTEGER, files_on_device INTEGER, data_through REAL,
                problem TEXT)
            """)
        try run("""
            CREATE TABLE IF NOT EXISTS raw_files (
                serial TEXT NOT NULL, sha256 TEXT NOT NULL, downloaded REAL NOT NULL,
                data BLOB NOT NULL, PRIMARY KEY (serial, sha256))
            """)
        try run("CREATE TABLE IF NOT EXISTS preferences (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
        try run("""
            CREATE TABLE IF NOT EXISTS watch_settings (
                serial TEXT PRIMARY KEY, goal INTEGER, tap_display INTEGER,
                triple_tap INTEGER, pending INTEGER NOT NULL DEFAULT 0)
            """)
        try run("""
            CREATE TABLE IF NOT EXISTS corrections (
                id TEXT PRIMARY KEY, serial TEXT NOT NULL, subject TEXT NOT NULL,
                start REAL NOT NULL, end REAL NOT NULL, kind TEXT, removed INTEGER NOT NULL)
            """)
        try run("""
            CREATE TABLE IF NOT EXISTS goal_history (
                serial TEXT NOT NULL, day TEXT NOT NULL, unit TEXT NOT NULL,
                value INTEGER NOT NULL, PRIMARY KEY (serial, day))
            """)
        try run("""
            CREATE TABLE IF NOT EXISTS file_offsets (
                serial TEXT NOT NULL, sha256 TEXT NOT NULL, seconds REAL NOT NULL,
                PRIMARY KEY (serial, sha256))
            """)
        try run("CREATE TABLE IF NOT EXISTS deleted (id TEXT PRIMARY KEY)")
        try run("""
            CREATE TABLE IF NOT EXISTS journal (
                id TEXT PRIMARY KEY, kind TEXT NOT NULL, at REAL NOT NULL, value TEXT NOT NULL)
            """)
        try run("""
            CREATE TABLE IF NOT EXISTS battery_log (
                serial TEXT NOT NULL, at REAL NOT NULL, percent INTEGER NOT NULL,
                PRIMARY KEY (serial, at))
            """)
        try createAsleepTable()
        try migrate()
    }

    deinit { sqlite3_close(handle) }

    /// Raise this when what is derived from raw files changes.
    static let schema = 3

    /// The activity table is derived entirely from `raw_files`, so a new schema
    /// rebuilds it from them.
    func migrate() throws {
        try transaction {
            let version = try run("PRAGMA user_version").first
            if case .int(let v)? = version?.first, v == Self.schema { return }
            try run("DROP TABLE IF EXISTS activity")
            try createActivityTable()
            try replayRawFiles()
            try run("PRAGMA user_version = \(Self.schema)")
        }
    }

    /// Rebuilds minutes from the stored files, oldest download first.
    func replayRawFiles() throws {
        let rows = try run("""
            SELECT f.serial, f.data, o.seconds FROM raw_files f
            LEFT JOIN file_offsets o ON o.serial = f.serial AND o.sha256 = f.sha256
            ORDER BY f.downloaded, f.rowid
            """)
        for row in rows {
            guard case .text(let serial) = row[0], case .blob(let data) = row[1],
                  let file = try? ActivityFile(data: data) else { continue }
            var offset = 0.0
            if case .real(let seconds) = row[2] { offset = seconds }
            try insert(file.repaired(by: offset).minutes, serial: serial)
        }
    }

    /// The clock error found after a reset, held until everything recorded under it
    /// has been downloaded: setting the clock erases the evidence.
    public func pendingClockDrift(serial: String) throws -> TimeInterval? {
        try preference("clockDrift:\(serial)").flatMap(Double.init)
    }

    public func setPendingClockDrift(_ drift: TimeInterval?, serial: String) throws {
        if let drift {
            try setPreference("clockDrift:\(serial)", String(drift))
        } else {
            try removePreference("clockDrift:\(serial)")
        }
    }

    /// Stores a file from a tracker and the minutes in it.
    @discardableResult
    func ingest(_ data: Data, file: ActivityFile?, serial: String) throws -> ActivityFile? {
        var repaired = file
        if let file, let drift = try pendingClockDrift(serial: serial),
           let offset = ClockRepair.offset(fileStart: file.start, drift: drift) {
            log("A file dated \(file.start) was written after a clock reset; moving it")
            try setClockOffset(offset, for: data, serial: serial)
            repaired = file.repaired(by: offset)
        }
        if let repaired { try merge(repaired.minutes, serial: serial) }
        try saveRawFile(data, serial: serial) // last, as it marks the file as stored
        return repaired
    }

    /// Whether every file stored from this tracker could be read. One that couldn't is
    /// kept only as raw bytes, so the tracker's copy must not be erased.
    public func allFilesReadable(serial: String) throws -> Bool {
        try run("SELECT data FROM raw_files WHERE serial = ?", [.text(serial)]).allSatisfy { row in
            guard case .blob(let data) = row[0] else { return false }
            return (try? ActivityFile(data: data)) != nil
        }
    }

    /// Records that a file was written while the tracker's clock was wrong by a
    /// known amount, as after a battery change.
    public func setClockOffset(_ seconds: TimeInterval, for data: Data, serial: String) throws {
        try run("INSERT OR REPLACE INTO file_offsets VALUES (?,?,?)",
                [.text(serial), .text(Self.digest(data)), .real(seconds)])
    }

    /// `start` is the record's own time in milliseconds. When a file is closed part
    /// way through a minute, both files hold a record for that minute, with different
    /// starts; totals add them together.
    func createActivityTable() throws {
        try run("""
            CREATE TABLE activity (
                serial TEXT NOT NULL, start INTEGER NOT NULL, minute INTEGER NOT NULL,
                steps INTEGER NOT NULL, points INTEGER NOT NULL,
                variance INTEGER NOT NULL, triple_tap INTEGER NOT NULL,
                PRIMARY KEY (serial, start))
            """)
        try run("CREATE INDEX activity_minute ON activity (serial, minute)")
    }

    func insert(_ minutes: [ActivityMinute], serial: String) throws {
        for m in minutes {
            let seconds = m.start.timeIntervalSince1970
            try run("INSERT OR REPLACE INTO activity VALUES (?,?,?,?,?,?,?)", [
                .text(serial), .int(Int64((seconds * 1000).rounded())), .int(Int64(seconds) / 60),
                .int(Int64(m.steps)), .int(Int64(m.points)), .int(Int64(m.variance)),
                .int(m.tripleTap ? 1 : 0),
            ])
        }
    }

    func transaction(_ body: () throws -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        try run("BEGIN IMMEDIATE")
        do {
            try body()
            try run("COMMIT")
        } catch {
            _ = try? run("ROLLBACK")
            throw error
        }
    }

    // MARK: - Devices

    public func devices() throws -> [DeviceRecord] {
        try run("""
            SELECT serial, nickname, model, firmware, hardware, last_seen, clock_set,
                clock_zone, battery, goal_points, current_points,
                files_on_device, data_through, problem
            FROM devices ORDER BY rowid
            """).map { row in
            func text(_ i: Int) -> String? { if case .text(let v) = row[i] { return v }; return nil }
            func int(_ i: Int) -> Int? { if case .int(let v) = row[i] { return Int(v) }; return nil }
            func date(_ i: Int) -> Date? {
                if case .real(let v) = row[i] { return Date(timeIntervalSince1970: v) }
                return nil
            }
            var d = DeviceRecord(serial: text(0) ?? "")
            d.nickname = text(1) ?? d.nickname
            d.model = text(2); d.firmware = text(3); d.hardware = text(4)
            d.lastSeen = date(5); d.clockSet = date(6); d.clockZone = text(7)
            d.battery = int(8); d.goalPoints = int(9); d.currentPoints = int(10)
            d.filesOnDevice = int(11); d.dataThrough = date(12); d.problem = text(13)
            return d
        }
    }

    public func save(_ d: DeviceRecord) throws {
        func text(_ v: String?) -> Value { v.map(Value.text) ?? .null }
        func int(_ v: Int?) -> Value { v.map { .int(Int64($0)) } ?? .null }
        func date(_ v: Date?) -> Value { v.map { .real($0.timeIntervalSince1970) } ?? .null }
        // Upsert, so a device keeps its place in the list.
        try run("""
            INSERT INTO devices (serial, nickname, model, firmware, hardware, last_seen,
                clock_set, clock_zone, battery, goal_points, current_points,
                files_on_device, data_through, problem)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(serial) DO UPDATE SET nickname=excluded.nickname,
                model=excluded.model, firmware=excluded.firmware, hardware=excluded.hardware,
                last_seen=excluded.last_seen, clock_set=excluded.clock_set,
                clock_zone=excluded.clock_zone, battery=excluded.battery,
                goal_points=excluded.goal_points,
                current_points=excluded.current_points,
                files_on_device=excluded.files_on_device,
                data_through=excluded.data_through, problem=excluded.problem
            """, [
            .text(d.serial), .text(d.nickname), text(d.model), text(d.firmware), text(d.hardware),
            date(d.lastSeen), date(d.clockSet), text(d.clockZone), int(d.battery),
            int(d.goalPoints), int(d.currentPoints),
            int(d.filesOnDevice), date(d.dataThrough), text(d.problem),
        ])
    }

    /// Unregisters a tracker. Its downloaded activity is kept.
    public func forget(serial: String) throws {
        try run("DELETE FROM devices WHERE serial = ?", [.text(serial)])
    }

    // MARK: - Activity

    public func saveRawFile(_ data: Data, serial: String) throws {
        try run("INSERT OR IGNORE INTO raw_files VALUES (?,?,?,?)", [
            .text(serial), .text(Self.digest(data)), .real(Date().timeIntervalSince1970),
            .blob(data),
        ])
    }

    public func hasRawFile(_ data: Data, serial: String) throws -> Bool {
        try !run("SELECT 1 FROM raw_files WHERE serial = ? AND sha256 = ?",
                 [.text(serial), .text(Self.digest(data))]).isEmpty
    }

    /// Not CRC-32: each file ends in its own CRC, so the CRC of any whole valid
    /// file is the same constant.
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Keyed by record time, so downloading the same file again changes nothing.
    public func merge(_ minutes: [ActivityMinute], serial: String) throws {
        try transaction { try insert(minutes, serial: serial) }
    }

    public func history(serial: String) throws -> HistorySummary? {
        let row = try run("""
            SELECT MIN(minute), MAX(minute),
                COUNT(DISTINCT date(minute * 60, 'unixepoch', 'localtime')),
                SUM(CASE WHEN minute IN (SELECT minute FROM asleep WHERE serial = activity.serial) THEN 0 ELSE steps END)
            FROM activity WHERE serial = ?
            """, [.text(serial)]).first
        guard let row, case .int(let first) = row[0], case .int(let last) = row[1],
              case .int(let days) = row[2], case .int(let steps) = row[3] else { return nil }
        return HistorySummary(
            first: Date(timeIntervalSince1970: Double(first * 60)),
            last: Date(timeIntervalSince1970: Double(last * 60)),
            days: Int(days), steps: Int(steps))
    }

    /// Totals by quarter hour, which every time zone's days and hours are made of.
    /// Converting to local time is slow, so it is done once per quarter, not minute.
    /// Binds the serial, then the first minute and the one past the last.
    static let byQuarterHour = """
        SELECT minute / 15 AS quarter, SUM(steps) AS s, SUM(points) AS p
        FROM activity WHERE serial = ? AND minute >= ? AND minute < ?
            AND minute NOT IN (SELECT minute FROM asleep WHERE serial = activity.serial)
        GROUP BY quarter
        """

    /// Steps in each hour, day or month of `interval` that has data, in local time.
    public func steps(
        serial: String, in interval: DateInterval, by bucket: Calendar.Component
    ) throws -> [StepsBucket] {
        let pattern: String
        switch bucket {
        case .hour: pattern = "%Y-%m-%d %H"
        case .month: pattern = "%Y-%m-01 00"
        default: pattern = "%Y-%m-%d 00"
        }
        let rows = try run("""
            SELECT strftime(?, quarter * 900, 'unixepoch', 'localtime') AS slot, SUM(s)
            FROM (\(Self.byQuarterHour)) GROUP BY slot ORDER BY slot
            """, [
            .text(pattern), .text(serial),
            .int(Int64(interval.start.timeIntervalSince1970) / 60),
            .int(Int64(interval.end.timeIntervalSince1970) / 60),
        ])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH"
        return rows.compactMap { row in
            guard case .text(let text) = row[0], case .int(let steps) = row[1],
                  let start = formatter.date(from: text) else { return nil }
            return StepsBucket(start: start, steps: Int(steps))
        }
    }

    /// The closest time with data before `date`, or at or after it.
    public func dataTime(serial: String, before date: Date) throws -> Date? {
        try edge("SELECT MAX(minute) FROM activity WHERE serial = ? AND minute < ?", serial, date)
    }

    public func dataTime(serial: String, from date: Date) throws -> Date? {
        try edge("SELECT MIN(minute) FROM activity WHERE serial = ? AND minute >= ?", serial, date)
    }

    func edge(_ sql: String, _ serial: String, _ date: Date) throws -> Date? {
        let rows = try run(sql, [.text(serial), .int(Int64(date.timeIntervalSince1970) / 60)])
        guard case .int(let minute)? = rows.first?.first else { return nil }
        return Date(timeIntervalSince1970: Double(minute * 60))
    }

    /// A tracker's minutes as CSV, times in ISO 8601 with the local offset. Minutes
    /// with nothing in them are left out; a missing minute means all zeros.
    public func csv(serial: String) throws -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let lines = try minutes(serial: serial, in: everything)
            .filter { $0.steps != 0 || $0.points != 0 || $0.tripleTap }
            .map { m in
            "\(formatter.string(from: m.start)),\(m.steps),\(m.points),\(m.tripleTap ? 1 : 0)"
        }
        return (["time,steps,raw_points,triple_tap"] + lines).joined(separator: "\n") + "\n"
    }

    /// Writes a consistent copy of the whole database to a new file.
    public func backup(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try run("VACUUM INTO ?", [.text(url.path)])
    }

    // MARK: - SQLite

    func lastError() -> DatabaseError {
        DatabaseError(description: "SQLite: " + String(cString: sqlite3_errmsg(handle)))
    }

    @discardableResult
    func run(_ sql: String, _ bindings: [Value] = []) throws -> [[Value]] {
        lock.lock()
        defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw lastError()
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in bindings.enumerated() {
            let i = Int32(offset + 1)
            let status: Int32
            switch value {
            case .int(let v): status = sqlite3_bind_int64(statement, i, v)
            case .real(let v): status = sqlite3_bind_double(statement, i, v)
            case .text(let v): status = sqlite3_bind_text(statement, i, v, -1, transient)
            case .blob(let v):
                status = v.withUnsafeBytes {
                    sqlite3_bind_blob(statement, i, $0.baseAddress, Int32(v.count), transient)
                }
            case .null: status = sqlite3_bind_null(statement, i)
            }
            guard status == SQLITE_OK else { throw lastError() }
        }
        var rows: [[Value]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return rows
            case SQLITE_ROW:
                rows.append((0..<sqlite3_column_count(statement)).map { column in
                    switch sqlite3_column_type(statement, column) {
                    case SQLITE_INTEGER: return .int(sqlite3_column_int64(statement, column))
                    case SQLITE_FLOAT: return .real(sqlite3_column_double(statement, column))
                    case SQLITE_TEXT:
                        return .text(String(cString: sqlite3_column_text(statement, column)))
                    case SQLITE_BLOB:
                        let count = Int(sqlite3_column_bytes(statement, column))
                        guard let bytes = sqlite3_column_blob(statement, column) else {
                            return .blob(Data())
                        }
                        return .blob(Data(bytes: bytes, count: count))
                    default: return .null
                    }
                })
            default: throw lastError()
            }
        }
    }
}
