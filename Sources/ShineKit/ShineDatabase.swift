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
    public static var dataDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("shineon", isDirectory: true)
    }

    private enum Value {
        case int(Int64), real(Double), text(String), blob(Data), null
    }

    private let lock = NSRecursiveLock()
    private var handle: OpaquePointer?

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
        try migrate()
    }

    deinit { sqlite3_close(handle) }

    /// Raise this when what is derived from raw files changes.
    private static let schema = 3

    /// The activity table is derived entirely from `raw_files`, so a new schema
    /// rebuilds it from them.
    private func migrate() throws {
        try transaction {
            let version = try run("PRAGMA user_version").first
            if case .int(let v)? = version?.first, v == Self.schema { return }
            try run("DROP TABLE IF EXISTS activity")
            try createActivityTable()
            let rows = try run("SELECT serial, data FROM raw_files ORDER BY downloaded, rowid")
            for row in rows {
                guard case .text(let serial) = row[0], case .blob(let data) = row[1],
                      let file = try? ActivityFile(data: data) else { continue }
                try insert(file.minutes, serial: serial)
            }
            try run("PRAGMA user_version = \(Self.schema)")
        }
    }

    /// `start` is the record's own time in milliseconds. When a file is closed part
    /// way through a minute, both files hold a record for that minute, with different
    /// starts; totals add them together.
    private func createActivityTable() throws {
        try run("""
            CREATE TABLE activity (
                serial TEXT NOT NULL, start INTEGER NOT NULL, minute INTEGER NOT NULL,
                steps INTEGER NOT NULL, points INTEGER NOT NULL,
                variance INTEGER NOT NULL, triple_tap INTEGER NOT NULL,
                PRIMARY KEY (serial, start))
            """)
        try run("CREATE INDEX activity_minute ON activity (serial, minute)")
    }

    private func insert(_ minutes: [ActivityMinute], serial: String) throws {
        for m in minutes {
            let seconds = m.start.timeIntervalSince1970
            try run("INSERT OR REPLACE INTO activity VALUES (?,?,?,?,?,?,?)", [
                .text(serial), .int(Int64((seconds * 1000).rounded())), .int(Int64(seconds) / 60),
                .int(Int64(m.steps)), .int(Int64(m.points)), .int(Int64(m.variance)),
                .int(m.tripleTap ? 1 : 0),
            ])
        }
    }

    private func transaction(_ body: () throws -> Void) throws {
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

    // MARK: - Watch settings

    public func settings(serial: String) throws -> WatchSettings {
        var settings = WatchSettings()
        guard let row = try run(
            "SELECT goal, tap_display, triple_tap, pending FROM watch_settings WHERE serial = ?",
            [.text(serial)]).first else { return settings }
        func int(_ i: Int) -> Int? { if case .int(let v) = row[i] { return Int(v) }; return nil }
        settings.goal = int(0)
        settings.tapDisplay = int(1).flatMap(TapDisplay.init(rawValue:))
        settings.tripleTap = int(2).map { $0 != 0 }
        settings.pending = int(3) == 1
        return settings
    }

    /// Records a choice made here, to be written at the next sync.
    public func choose(_ settings: WatchSettings, serial: String) throws {
        try store(settings, pending: true, serial: serial)
    }

    /// Records what the tracker holds after a sync that started from `wanted`. A
    /// choice changed in the meantime is left pending.
    public func confirm(_ wanted: WatchSettings, held: WatchSettings, serial: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard try settings(serial: serial) == wanted else { return }
        try store(held, pending: false, serial: serial)
    }

    private func store(_ s: WatchSettings, pending: Bool, serial: String) throws {
        func int(_ v: Int?) -> Value { v.map { .int(Int64($0)) } ?? .null }
        try run("INSERT OR REPLACE INTO watch_settings VALUES (?,?,?,?,?)", [
            .text(serial), int(s.goal), int(s.tapDisplay?.rawValue),
            int(s.tripleTap.map { $0 ? 1 : 0 }), .int(pending ? 1 : 0),
        ])
    }

    // MARK: - Preferences

    private func preference(_ key: String) throws -> String? {
        if case .text(let value)? = try run(
            "SELECT value FROM preferences WHERE key = ?", [.text(key)]).first?.first {
            return value
        }
        return nil
    }

    private func setPreference(_ key: String, _ value: String) throws {
        try run("INSERT OR REPLACE INTO preferences VALUES (?,?)", [.text(key), .text(value)])
    }

    /// Stored as "sex,birthYear,heightCm,weightKg".
    public func profile() throws -> Profile? {
        guard let parts = try preference("profile")?.split(separator: ",").map(String.init),
              parts.count == 4, let sex = Sex(rawValue: parts[0]), let year = Int(parts[1]),
              let height = Double(parts[2]), let weight = Double(parts[3]) else { return nil }
        return Profile(sex: sex, birthYear: year, heightCm: height, weightKg: weight)
    }

    public func save(_ p: Profile) throws {
        try setPreference("profile", "\(p.sex.rawValue),\(p.birthYear),\(p.heightCm),\(p.weightKg)")
    }

    /// Units start from the Mac's region (imperial and miles in the US) until chosen.
    public func bodyUnits(region: Locale = .current) throws -> BodyUnits {
        try preference("bodyUnits").flatMap(BodyUnits.init(rawValue:))
            ?? (region.measurementSystem == .us ? .imperial : .metric)
    }

    public func setBodyUnits(_ units: BodyUnits) throws {
        try setPreference("bodyUnits", units.rawValue)
    }

    public func distanceUnit(region: Locale = .current) throws -> DistanceUnit {
        try preference("distanceUnit").flatMap(DistanceUnit.init(rawValue:))
            ?? (region.measurementSystem == .us ? .miles : .kilometres)
    }

    public func setDistanceUnit(_ unit: DistanceUnit) throws {
        try setPreference("distanceUnit", unit.rawValue)
    }

    /// Whether automatic syncs pause overnight. On unless turned off.
    public func quietOvernight() throws -> Bool { try preference("quietOvernight") != "0" }

    public func setQuietOvernight(_ on: Bool) throws {
        try setPreference("quietOvernight", on ? "1" : "0")
    }

    /// What a triple tap tags an activity as.
    public func tapMeans() throws -> ActivityKind {
        try preference("tapMeans").flatMap(ActivityKind.init(rawValue:)) ?? .run
    }

    public func setTapMeans(_ kind: ActivityKind) throws {
        try setPreference("tapMeans", kind.rawValue)
    }

    /// The identifier macOS gives a tracker; specific to this Mac.
    public func peripheralID(serial: String) throws -> UUID? {
        try preference("peripheral:\(serial)").flatMap(UUID.init(uuidString:))
    }

    public func setPeripheralID(_ id: UUID, serial: String) throws {
        try setPreference("peripheral:\(serial)", id.uuidString)
    }

    /// A daily goal in steps, kept on the Mac: the tracker itself only knows points.
    /// Nil means progress is measured against the tracker's points goal.
    public func stepGoal(serial: String) throws -> Int? {
        try preference("stepGoal:\(serial)").flatMap(Int.init)
    }

    public func setStepGoal(_ goal: Int?, serial: String) throws {
        if let goal {
            try setPreference("stepGoal:\(serial)", String(goal))
        } else {
            try run("DELETE FROM preferences WHERE key = ?", [.text("stepGoal:\(serial)")])
        }
    }

    /// One entry per minute of `interval` that has data, split minutes combined.
    public func minutes(serial: String, in interval: DateInterval) throws -> [Minute] {
        try run("""
            SELECT minute, SUM(steps), SUM(points), MAX(variance), MAX(triple_tap)
            FROM activity WHERE serial = ? AND minute >= ? AND minute < ?
            GROUP BY minute ORDER BY minute
            """, [
            .text(serial), .int(Int64(interval.start.timeIntervalSince1970) / 60),
            .int(Int64(interval.end.timeIntervalSince1970) / 60),
        ]).compactMap { row in
            guard case .int(let minute) = row[0], case .int(let steps) = row[1],
                  case .int(let points) = row[2], case .int(let variance) = row[3],
                  case .int(let tap) = row[4] else { return nil }
            return Minute(
                start: Date(timeIntervalSince1970: Double(minute * 60)), steps: Int(steps),
                points: Int(points), variance: Int(variance), tripleTap: tap != 0)
        }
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
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Keyed by record time, so downloading the same file again changes nothing.
    public func merge(_ minutes: [ActivityMinute], serial: String) throws {
        try transaction { try insert(minutes, serial: serial) }
    }

    public func history(serial: String) throws -> HistorySummary? {
        let row = try run("""
            SELECT MIN(minute), MAX(minute),
                COUNT(DISTINCT date(minute * 60, 'unixepoch', 'localtime')), SUM(steps)
            FROM activity WHERE serial = ?
            """, [.text(serial)]).first
        guard let row, case .int(let first) = row[0], case .int(let last) = row[1],
              case .int(let days) = row[2], case .int(let steps) = row[3] else { return nil }
        return HistorySummary(
            first: Date(timeIntervalSince1970: Double(first * 60)),
            last: Date(timeIntervalSince1970: Double(last * 60)),
            days: Int(days), steps: Int(steps))
    }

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
            SELECT strftime(?, minute * 60, 'unixepoch', 'localtime') AS slot, SUM(steps)
            FROM activity WHERE serial = ? AND minute >= ? AND minute < ?
            GROUP BY slot ORDER BY slot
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

    private func edge(_ sql: String, _ serial: String, _ date: Date) throws -> Date? {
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

    // MARK: - Backup support

    /// Empties the activity table, which an import rebuilds from the raw files.
    func dropDerivedData() throws {
        try run("DELETE FROM activity")
        try run("VACUUM")
    }

    func forgetPeripheralIDs() throws {
        try run("DELETE FROM preferences WHERE key LIKE 'peripheral:%'")
    }

    /// Checked without writing, so an unrelated file is never altered or accepted.
    static func looksLikeBackup(_ url: URL) -> Bool {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return false
        }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' "
            + "AND name IN ('devices', 'raw_files')"
        return sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK
            && sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_int(statement, 0) == 2
    }

    func merge(from other: ShineDatabase) throws -> ImportSummary {
        let theirDevices = try other.devices()
        let theirFiles = try other.run(
            "SELECT serial, downloaded, data FROM raw_files ORDER BY downloaded, rowid")
        let theirProfile = try other.profile()
        let theirTapMeans = try other.preference("tapMeans")
        var newDevices = 0, newFiles = 0
        try transaction {
            let known = Set(try devices().map(\.serial))
            for device in theirDevices where !known.contains(device.serial) {
                try save(device)
                var settings = try other.settings(serial: device.serial)
                settings.pending = false // an old choice must not be written to a tracker
                if settings != WatchSettings() {
                    try store(settings, pending: false, serial: device.serial)
                }
                if let goal = try other.stepGoal(serial: device.serial),
                   try stepGoal(serial: device.serial) == nil {
                    try setStepGoal(goal, serial: device.serial)
                }
                newDevices += 1
            }
            for row in theirFiles {
                guard case .text(let serial) = row[0], case .real(let downloaded) = row[1],
                      case .blob(let data) = row[2],
                      try !hasRawFile(data, serial: serial) else { continue }
                try run("INSERT INTO raw_files VALUES (?,?,?,?)", [
                    .text(serial), .text(Self.digest(data)), .real(downloaded), .blob(data),
                ])
                newFiles += 1
            }
            // Activity is derived from raw files; replay them all in download order,
            // so an older imported file never overrides a newer one.
            if newFiles > 0 {
                for row in try run(
                    "SELECT serial, data FROM raw_files ORDER BY downloaded, rowid") {
                    guard case .text(let serial) = row[0], case .blob(let data) = row[1],
                          let file = try? ActivityFile(data: data) else { continue }
                    try insert(file.minutes, serial: serial)
                }
            }
            if try profile() == nil, let theirProfile { try save(theirProfile) }
            if try preference("tapMeans") == nil, let theirTapMeans {
                try setPreference("tapMeans", theirTapMeans)
            }
        }
        return ImportSummary(newDevices: newDevices, newFiles: newFiles)
    }

    // MARK: - SQLite

    private func lastError() -> DatabaseError {
        DatabaseError(description: "SQLite: " + String(cString: sqlite3_errmsg(handle)))
    }

    @discardableResult
    private func run(_ sql: String, _ bindings: [Value] = []) throws -> [[Value]] {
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
