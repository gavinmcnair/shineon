import Foundation

public struct ImportSummary: Equatable, Sendable {
    public let newDevices: Int
    public let newFiles: Int
}

public extension ShineDatabase {
    /// Writes a backup that can be imported here or on another Mac, replacing any
    /// file already at `url`. It holds the files exactly as the trackers sent them,
    /// not the per-minute table made from them, and not the identifiers macOS gave
    /// the trackers, which mean nothing elsewhere.
    func export(to url: URL) throws {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("shineon-export-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let copy = scratch.appendingPathComponent("backup.sqlite")
        try backup(to: copy)
        do {
            let trimmed = try ShineDatabase(url: copy)
            try trimmed.forgetPeripheralIDs()
            try trimmed.dropDerivedData()
        } // closed before the file is read
        let data = try Data(contentsOf: copy)
        try data.write(to: url, options: .atomic)
    }

    /// Adds what a backup has that this database lacks. Nothing here is removed or
    /// overwritten, so importing twice, or an old backup, is harmless.
    @discardableResult
    func importBackup(from url: URL) throws -> ImportSummary {
        // Work on a copy: opening a database may upgrade it.
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("shineon-import-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let copy = scratch.appendingPathComponent("backup.sqlite")
        try FileManager.default.copyItem(at: url, to: copy)
        guard Self.looksLikeBackup(copy) else {
            throw DatabaseError(description: "That file isn't a Shine backup")
        }
        return try merge(from: ShineDatabase(url: copy))
    }
}
