import Foundation
import SQLite3

/// Taking in another copy of the database.
extension ShineDatabase {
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
                    // Set directly: the backup's own goal history follows.
                    try setPreference("stepGoal:\(device.serial)", String(goal))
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
            let newOffsets = try merge(extrasFrom: other)
            // Activity is derived from raw files; replay them all in download order,
            // so an older imported file never overrides a newer one. A new clock
            // offset moves minutes, so then the old ones must go first.
            if newOffsets { try run("DELETE FROM activity") }
            if newFiles > 0 || newOffsets { try replayRawFiles() }
            if try profile() == nil, let theirProfile { try save(theirProfile) }
            for key in Self.carried where try preference(key) == nil {
                if let value = try other.preference(key) { try setPreference(key, value) }
            }
        }
        return ImportSummary(newDevices: newDevices, newFiles: newFiles)
    }

    /// What the other database has that this one lacks, apart from files. Anything
    /// deleted here stays deleted, and where both corrected the same time, this one's
    /// choice stands. Returns whether new clock offsets arrived.
    func merge(extrasFrom other: ShineDatabase) throws -> Bool {
        func ids(_ db: ShineDatabase, _ sql: String) throws -> Set<String> {
            Set(try db.run(sql).compactMap { if case .text(let id) = $0[0] { return id }; return nil })
        }
        let gone = try ids(self, "SELECT id FROM deleted")
        let held = try ids(self, "SELECT id FROM corrections")
            .union(ids(self, "SELECT id FROM journal"))

        for serial in try ids(other, "SELECT DISTINCT serial FROM corrections") {
            let mine = try corrections(serial: serial)
            for c in try other.corrections(serial: serial)
            where !gone.contains(c.id.uuidString) && !held.contains(c.id.uuidString) {
                let clash = mine.contains {
                    $0.subject == c.subject && !c.removed && $0.overlaps(c.start, c.end)
                }
                if !clash { try insert(c, serial: serial) }
            }
        }
        for row in try other.run("SELECT * FROM journal") {
            guard case .text(let id) = row[0], !gone.contains(id) else { continue }
            try run("INSERT OR IGNORE INTO journal VALUES (?,?,?,?)", row)
        }
        // Remember the other's deletions too, without applying them here.
        for id in try ids(other, "SELECT id FROM deleted") where !held.contains(id) {
            try run("INSERT OR IGNORE INTO deleted VALUES (?)", [.text(id)])
        }
        for row in try other.run("SELECT * FROM goal_history") {
            try run("INSERT OR IGNORE INTO goal_history VALUES (?,?,?,?)", row)
        }
        for row in try other.run("SELECT * FROM battery_log") {
            try run("INSERT OR IGNORE INTO battery_log VALUES (?,?,?)", row)
        }
        let before = try run("SELECT COUNT(*) FROM file_offsets").first?.first
        for row in try other.run("SELECT * FROM file_offsets") {
            try run("INSERT OR IGNORE INTO file_offsets VALUES (?,?,?)", row)
        }
        let after = try run("SELECT COUNT(*) FROM file_offsets").first?.first
        if case .int(let a)? = before, case .int(let b)? = after { return b > a }
        return false
    }

    /// Choices worth carrying to a new Mac.
    static let carried = [
        "tapMeans", "sleepGoal", "weightGoal", "menuBar", "bodyUnits", "distanceUnit",
        "quietOvernight", "quietHours",
    ]
}
