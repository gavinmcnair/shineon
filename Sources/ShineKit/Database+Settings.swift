import Foundation
import SQLite3

/// Settings and preferences kept beside the history.
extension ShineDatabase {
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

    func store(_ s: WatchSettings, pending: Bool, serial: String) throws {
        func int(_ v: Int?) -> Value { v.map { .int(Int64($0)) } ?? .null }
        try run("INSERT OR REPLACE INTO watch_settings VALUES (?,?,?,?,?)", [
            .text(serial), int(s.goal), int(s.tapDisplay?.rawValue),
            int(s.tripleTap.map { $0 ? 1 : 0 }), .int(pending ? 1 : 0),
        ])
    }

    // MARK: - Preferences

    func removePreference(_ key: String) throws {
        try run("DELETE FROM preferences WHERE key = ?", [.text(key)])
    }

    func preference(_ key: String) throws -> String? {
        if case .text(let value)? = try run(
            "SELECT value FROM preferences WHERE key = ?", [.text(key)]).first?.first {
            return value
        }
        return nil
    }

    func setPreference(_ key: String, _ value: String) throws {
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

    public func quietHours() throws -> QuietHours {
        let parts = try preference("quietHours")?.split(separator: ",").compactMap { Int($0) }
        guard let parts, parts.count == 2 else { return QuietHours() }
        return QuietHours(from: parts[0], until: parts[1])
    }

    public func setQuietHours(_ hours: QuietHours) throws {
        try setPreference("quietHours", "\(hours.from),\(hours.until)")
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
        try seedGoalHistory(serial: serial)
        if let goal {
            try setPreference("stepGoal:\(serial)", String(goal))
        } else {
            try run("DELETE FROM preferences WHERE key = ?", [.text("stepGoal:\(serial)")])
        }
        try noteGoal(serial: serial)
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
}
