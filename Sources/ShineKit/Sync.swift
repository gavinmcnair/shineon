import CoreBluetooth
import Foundation

/// Files are left to build up, then erased together. One stays behind as the
/// reference for where stored data ends and new data begins.
public enum FileBatch {
    public static let eraseAt = 10
    public static let keep = 1
}

public extension ShineBLEManager {
    /// One full sync of a connected tracker: clock first, then readings and activity.
    /// Once a batch of files has built up, those safely stored are erased. Optional readings that fail are noted in
    /// `record.problem`; a failure to set the clock throws.
    func sync(
        _ peripheral: CBPeripheral, record: inout DeviceRecord, database: ShineDatabase,
        animate: Bool = false
    ) async throws {
        try await readDeviceInfo(of: peripheral, into: &record)
        let session = try await ShineSession.open(self, peripheral)
        // On a model we haven't tried, set the clock and copy data, and nothing more.
        let tested = DeviceSupport.isTested(serial: record.serial)
        guard animate, tested else {
            return try await sync(session, record: &record, database: database)
        }
        do {
            try await session.playAnimation()
        } catch {
            log("Animation rejected: \(error.localizedDescription)") // cosmetic only
        }
        // Long enough to spot the tracker, even when the sync itself is quick.
        let shown = Date().addingTimeInterval(6)
        // The Shine 2 keeps the animation going until told to stop, so it shows for
        // exactly as long as the sync. The original stops by itself and ignores this.
        do {
            try await sync(session, record: &record, database: database)
        } catch {
            try? await session.stopAnimation()
            throw error
        }
        let left = shown.timeIntervalSinceNow
        // The original stops by itself, so only a Shine 2 needs holding.
        if left > 0, DeviceSupport.hasAlarm(serial: record.serial) {
            try? await Task.sleep(nanoseconds: UInt64(left * 1e9))
        }
        try? await session.stopAnimation()
    }

    private func sync(
        _ session: ShineSession, record: inout DeviceRecord, database: ShineDatabase
    ) async throws {
        let tested = DeviceSupport.isTested(serial: record.serial)
        let zone = TimeZone.current
        // Note a reset clock before setting it, in case the link drops afterwards.
        let before = try await session.time().date.timeIntervalSinceNow
        if ClockRepair.isReset(drift: before) {
            try database.setPendingClockDrift(before, serial: record.serial)
        }
        try await session.setClock(timeZone: zone)
        record.clockSet = Date()
        record.clockZone = zone.identifier

        var problems: [String] = []
        func attempt<T>(_ what: String, _ body: () async throws -> T) async -> T? {
            do {
                return try await body()
            } catch {
                log("\(what) failed: \(error)")
                problems.append(what)
                return nil
            }
        }
        let serial = record.serial
        if tested {
            _ = await attempt("watch settings") {
                let wanted = try database.settings(serial: serial)
                let held = try await session.apply(wanted)
                try database.confirm(wanted, held: held, serial: serial)
            }
        }
        if DeviceSupport.hasAlarm(serial: serial) {
            _ = await attempt("alarm and move reminder") {
                let wanted = try database.shine2Settings(serial: serial)
                let now = Date()
                try await session.apply(wanted, at: now)
                try database.confirmShine2(wanted, at: now, serial: serial)
            }
        }
        record.battery = await attempt("battery") { try await session.battery() }
        if let percent = record.battery {
            _ = await attempt("battery history") {
                try database.noteBattery(percent, serial: serial)
            }
        }
        record.goalPoints = await attempt("goal") { try await session.goalPoints() }
        record.currentPoints = await attempt("points") { try await session.currentPoints() }
        record.filesOnDevice = await attempt("file list") { try await session.fileCount() }
        if let count = record.filesOnDevice {
            let through: Date?? = await attempt("activity download") {
                try await downloadNewFiles(session, count: count, serial: serial, database: database)
            }
            if case let newest?? = through { record.dataThrough = newest }
            if through != nil {
                _ = await attempt("clock repair") {
                    try database.setPendingClockDrift(nil, serial: serial)
                }
            }
            // Never erase the tracker's copy of a file kept only as raw bytes.
            let readable = (try? database.allFilesReadable(serial: serial)) ?? false
            if tested, readable, through != nil, count >= FileBatch.eraseAt {
                let left: Int? = await attempt("freeing memory") {
                    try await trim(
                        session, count: count, keeping: FileBatch.keep,
                        serial: serial, database: database)
                }
                record.filesOnDevice = left ?? record.filesOnDevice
            }
        }
        record.problem = problems.isEmpty ? (tested ? nil : DeviceSupport.untestedNote)
            : "Could not read: " + problems.joined(separator: ", ")
        record.lastSeen = Date()
    }
}

extension ShineBLEManager {
    /// Reads from the newest file backwards until reaching one already stored, so
    /// the radio is only used for what is new. Nothing is stored unless the whole
    /// pass succeeds, which means the stored files never have gaps. Returns the
    /// time of the latest new minute.
    func downloadNewFiles(
        _ session: ShineSession, count: Int, serial: String, database: ShineDatabase
    ) async throws -> Date? {
        var fresh: [(data: Data, file: ActivityFile?)] = []
        var unreadable: Error?
        for index in stride(from: count - 1, through: 0, by: -1) {
            let data = try await session.activityFile(index)
            if try database.hasRawFile(data, serial: serial) { break }
            do {
                fresh.append((data, try ActivityFile(data: data)))
            } catch let failure as ActivityFile.Failure {
                // A second read tells a damaged transfer from a file that really is
                // like this. Only the latter may count as stored.
                guard try await session.activityFile(index) == data else {
                    throw ProtocolError.unexpectedReply("file \(index + 1) read differently twice")
                }
                unreadable = failure
                fresh.append((data, nil))
            }
        }
        log("\(fresh.count) new of \(count) files on the tracker")
        var newest: Date?
        for item in fresh.reversed() { // oldest first, so later data wins
            // A database failure here must stop before the file counts as stored.
            // Unreadable files are kept too.
            let stored = try database.ingest(item.data, file: item.file, serial: serial)
            newest = stored?.minutes.last?.start ?? newest
        }
        if let unreadable { throw unreadable }
        return newest
    }
}

extension ShineBLEManager {
    /// Erases until `keeping` files remain and returns the number left. Erase
    /// removes the newest file (observed on firmware SH0.1.3x), so the ones that
    /// stay are the oldest. Before every erase the newest file is read and
    /// confirmed stored byte for byte, downloading anything new.
    @discardableResult
    func trim(
        _ session: ShineSession, count: Int, keeping: Int, serial: String,
        database: ShineDatabase, afterErase: ((Int) async throws -> Void)? = nil
    ) async throws -> Int {
        var count = count
        // Bounded, in case files appear as fast as they are erased.
        for _ in 0..<500 {
            // Erase takes whatever is newest at that moment, so look again each time.
            count = try await session.fileCount()
            guard count > keeping else { return count }
            _ = try await downloadNewFiles(
                session, count: count, serial: serial, database: database)
            guard try await session.fileCount() == count else { continue }
            try await session.eraseActivity()
            let after = try await session.fileCount()
            log("Erased: \(count) files -> \(after)")
            guard after == count - 1 else {
                throw ProtocolError.unexpectedReply("erase took \(count) files to \(after)")
            }
            try await afterErase?(after)
        }
        throw ProtocolError.unexpectedReply("files kept appearing while erasing")
    }
}
