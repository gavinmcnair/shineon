import Foundation

/// A dated copy of everything once a day. The tracker is erased as data is saved, so
/// this database is the only record; the last fortnight of copies is kept.
public enum AutoBackup {
    static let keep = 14
    private static let prefix = "daily-", suffix = ".shinebackup"

    public static var folder: URL {
        ShineDatabase.dataDirectory.appendingPathComponent("backups", isDirectory: true)
    }

    /// Writes today's copy unless there is one. Returns it if it was written.
    @discardableResult
    public static func run(
        _ database: ShineDatabase, in folder: URL = AutoBackup.folder, now: Date = Date()
    ) throws -> URL? {
        let url = folder.appendingPathComponent(prefix + ShineDatabase.dayKey(now) + suffix)
        guard !FileManager.default.fileExists(atPath: url.path) else { return nil }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try database.export(to: url)
        // Only files this made are ever removed.
        let old = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix(prefix) && $0.hasSuffix(suffix) }
            .sorted().dropLast(keep)
        for name in old {
            try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        return url
    }
}
