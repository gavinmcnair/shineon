import Foundation
import ShineKit

/// Backups, imports and exports.
extension SyncDaemon {
    // MARK: - Export and import

    func exportBackup(to url: URL) {
        transfer { database in
            try database.export(to: url)
            return "Backup saved as \(url.lastPathComponent)"
        }
    }

    /// The daily summary reads every day of history, so this works in the background.
    func exportCSV(to folder: URL) {
        guard let database = sharedDatabase else { return }
        let serials = devices.map(\.serial)
        dataNotice = "Exporting…"
        Task {
            dataNotice = await Task.detached(priority: .userInitiated) {
                do {
                    for serial in serials {
                        try database.csv(serial: serial).write(
                            to: folder.appendingPathComponent("\(serial)-minutes.csv"),
                            atomically: true, encoding: .utf8)
                        try database.summaryCSV(serial: serial).write(
                            to: folder.appendingPathComponent("\(serial)-days.csv"),
                            atomically: true, encoding: .utf8)
                    }
                    return "Saved \(serials.count * 2) CSV files in \(folder.lastPathComponent)"
                } catch {
                    log("CSV export failed: \(error)")
                    return "Failed: \(error)"
                }
            }.value
        }
    }

    func importBackup(from url: URL) {
        transfer { database in
            let summary = try database.importBackup(from: url)
            return "Imported \(summary.newFiles) new file(s) and "
                + "\(summary.newDevices) new Shine(s)"
        }
        devices = (try? database?.devices()) ?? devices
        manager.cancelScan()
    }

    func transfer(_ work: (ShineDatabase) throws -> String) {
        guard let database else { return }
        defer { forgetAnalysis() }
        do {
            dataNotice = try work(database)
            try? database.refreshAsleep()
        } catch {
            log("Export or import failed: \(error)")
            dataNotice = "Failed: \(error)"
        }
    }
}
