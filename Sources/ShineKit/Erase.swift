import CoreBluetooth
import Foundation

public extension ShineBLEManager {
    /// Frees the tracker's memory, removing nothing that isn't stored byte for byte:
    /// first every waiting file is re-read and checked against the database, and
    /// before each further erase anything new is downloaded. Sends at most
    /// `limit` erase commands.
    func drain(
        _ peripheral: CBPeripheral, serial: String, database: ShineDatabase, limit: Int
    ) async throws {
        guard DeviceSupport.isTested(serial: serial) else {
            throw DatabaseError(description: "erasing is only allowed on a tested model")
        }
        guard try database.allFilesReadable(serial: serial) else {
            throw DatabaseError(description: "a stored file from this tracker can't be read yet")
        }
        let session = try await ShineSession.open(self, peripheral)

        let hardwareLog = try await session.hardwareLog()
        let logURL = ShineDatabase.dataDirectory.appendingPathComponent(
            "backups/hardware-log-\(serial)-\(Int(Date().timeIntervalSince1970)).bin")
        try FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try hardwareLog.write(to: logURL, options: .atomic)
        log("Saved hardware log, \(hardwareLog.count) bytes")

        let drift = try await session.time().date.timeIntervalSinceNow
        if ClockRepair.isReset(drift: drift) {
            try database.setPendingClockDrift(drift, serial: serial)
        }

        var count = try await session.fileCount()
        for index in 0..<count {
            let data = try await session.activityFile(index)
            if try !database.hasRawFile(data, serial: serial) {
                try database.ingest(data, file: try ActivityFile(data: data), serial: serial)
            }
            guard try database.hasRawFile(data, serial: serial) else {
                throw DatabaseError(description: "file \(index + 1) was not stored")
            }
        }
        log("Verified: all \(count) files on the tracker are stored")
        try database.backup(to: ShineDatabase.dataDirectory.appendingPathComponent(
            "backups/before-erase-\(Int(Date().timeIntervalSince1970)).sqlite"))

        count = try await trim(
            session, count: count, keeping: max(0, count - limit),
            serial: serial, database: database)
        _ = try await downloadNewFiles(session, count: count, serial: serial, database: database)
        log("\(count) files remain on the tracker")
    }
}
