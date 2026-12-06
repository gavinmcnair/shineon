import AppKit
import CoreBluetooth
import ShineKit

/// Waits for any registered tracker, syncs it, then leaves that one alone for a
/// while to spare its coin cell.
@MainActor
final class SyncDaemon: ObservableObject {
    @Published private(set) var activity = "Starting"
    @Published private(set) var lastError: String?
    @Published private(set) var devices: [DeviceRecord] = []
    /// Unregistered Shines seen while adding a device.
    @Published private(set) var candidates: [Sighting] = []
    @Published private(set) var adding = false
    @Published private(set) var syncing = false
    /// A clicked sync that hasn't happened yet.
    @Published private(set) var syncRequested = false
    /// The outcome of the last export or import.
    @Published private(set) var dataNotice: String?
    /// Not able to sync at all: no database, or no Bluetooth.
    var stalled: Bool { database == nil || activity == "Waiting for Bluetooth" }
    @Published private(set) var timeZone = TimeZone.current

    /// Turns the menu bar icon while a sync is under way.
    let spinner = IconSpinner()
    /// Created on first use, so that previews never touch Bluetooth.
    private lazy var manager = ShineBLEManager()
    private var database: ShineDatabase?
    private let restInterval: TimeInterval = 15 * 60
    private let retryInterval: TimeInterval = 30
    /// Connection attempts that have failed in a row, per tracker.
    private var misses: [String: Int] = [:]
    private var turn = 0
    /// Each tracker gets one sync after launch, whatever the hour.
    private var owedSync: Set<String> = []
    /// Scans restart this often, so devices whose rest has ended are picked up again.
    private let scanWindow: TimeInterval = 20
    private var notBefore: [String: Date] = [:]
    /// Counts requests to sync early, so one made during a sync isn't lost.
    private var requests = 0
    /// Trackers whose next sync was asked for by a click, so should light up. A
    /// request lapses if the tracker doesn't turn up soon.
    private var animateUntil: [String: Date] = [:]
    private var observers: [NSObjectProtocol] = []

    init(live: Bool = true) {
        try? Log.shared.open(ShineDatabase.dataDirectory.appendingPathComponent("logs/menu.log"))
        do {
            let database = try ShineDatabase()
            devices = try database.devices()
            self.database = database
        } catch {
            log("Cannot open the database: \(error)")
            lastError = "Cannot open the database: \(error)"
            activity = "Stopped"
            return
        }
        for name in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.clockChanged() }
            })
        }
        guard live else {
            activity = "Looking for your Shine"
            return
        }
        owedSync = Set(devices.map(\.serial))
        Task { await run() }
    }

    // MARK: - Registration

    func setAdding(_ value: Bool) {
        adding = value
        candidates = []
        manager.cancelScan()
    }

    func register(_ sighting: Sighting) {
        guard let serial = sighting.serial, !devices.contains(where: { $0.serial == serial })
        else { return }
        let record = DeviceRecord(serial: serial)
        devices.append(record)
        persist(record)
        setAdding(false)
    }

    func rename(_ serial: String, to nickname: String) {
        guard let index = devices.firstIndex(where: { $0.serial == serial }),
              !nickname.isEmpty else { return }
        devices[index].nickname = nickname
        persist(devices[index])
    }

    func forget(_ serial: String) {
        devices.removeAll { $0.serial == serial }
        notBefore[serial] = nil
        store { try $0.forget(serial: serial) }
        manager.cancelScan()
    }

    func syncNow() {
        let deadline = Date().addingTimeInterval(5 * 60)
        animateUntil = Dictionary(uniqueKeysWithValues: devices.map { ($0.serial, deadline) })
        syncRequested = true
        Task {
            try? await Task.sleep(nanoseconds: 5 * 60 * 1_000_000_000)
            if (animateUntil.values.max() ?? .distantPast) <= Date() { syncRequested = false }
        }
        resync()
    }

    /// Ends every tracker's rest.
    private func resync() {
        requests += 1
        notBefore = [:]
        manager.cancelScan()
    }

    // MARK: - Sync loop

    private func clockChanged() {
        NSTimeZone.resetSystemTimeZone()
        timeZone = .current
        log("Clock or timezone changed: \(timeZone.identifier)")
        resync()
    }

    private func run() async {
        while true {
            do {
                activity = "Waiting for Bluetooth"
                try await manager.waitUntilPoweredOn()

                let now = Date()
                let quiet = quietOvernight && QuietHours.contains(now)
                let due = devices.map(\.serial).filter { serial in
                    guard (notBefore[serial] ?? .distantPast) <= now else { return false }
                    // Overnight, only what was asked for.
                    return !quiet || owedSync.contains(serial)
                        || (animateUntil[serial] ?? .distantPast) > now
                        || settings(serial).pending
                }
                if adding {
                    activity = "Looking for new Shines"
                    try await lookForNew()
                    continue
                }
                guard !due.isEmpty else {
                    // With nothing to look for, the radio stays idle.
                    activity = devices.isEmpty ? "No devices registered"
                        : quiet ? "Paused overnight until \(QuietHours.until):00"
                        : "Resting to save battery"
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }
                turn += 1
                let serial = due[turn % due.count]
                activity = "Looking for \(name(serial))"

                // Ask for a tracker we know directly. Now and then scan instead, in
                // case macOS has given it a new identifier.
                if misses[serial, default: 0] % 6 != 5,
                   let id = (try? database?.peripheralID(serial: serial)) ?? nil,
                   let peripheral = manager.knownPeripheral(id) {
                    await sync(peripheral, serial: serial)
                } else {
                    do {
                        let (peripheral, sighting) = try await manager.scanForShine(
                            timeout: scanWindow
                        ) { $0.serial.map(due.contains) ?? false }
                        if let serial = sighting.serial { await sync(peripheral, serial: serial) }
                    } catch ShineError.timeout {
                        misses[serial, default: 0] += 1 // go back to asking directly
                    }
                }
            } catch ShineError.cancelled, ShineError.timeout {
                continue
            } catch {
                log("Scan failed: \(error)")
                lastError = "\(error)"
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func lookForNew() async throws {
        let registered = Set(devices.map(\.serial))
        _ = try await manager.scanForShine(timeout: scanWindow) { [weak self] sighting in
            if let serial = sighting.serial, !registered.contains(serial) {
                Task { @MainActor [weak self] in self?.found(sighting) }
            }
            return false
        }
    }

    private func found(_ sighting: Sighting) {
        guard adding else { return }
        candidates.removeAll { $0.serial == sighting.serial }
        candidates.append(sighting)
    }

    private func sync(_ peripheral: CBPeripheral, serial: String) async {
        guard var record = devices.first(where: { $0.serial == serial }), let database
        else { return }
        let generation = requests
        let animate = (animateUntil[serial] ?? .distantPast) > Date()
        do {
            try await manager.connect(peripheral)
            // Only now is anything being synced.
            activity = "Syncing \(record.nickname)"
            syncing = true
            spinner.start()
            defer {
                syncing = false
                spinner.stop()
            }
            misses[serial] = 0
            do {
                try await manager.sync(
                    peripheral, record: &record, database: database,
                    animate: animate)
            } catch {
                await manager.disconnect(peripheral)
                throw error
            }
            await manager.disconnect(peripheral)
            // The user may have renamed or forgotten it while we were connected.
            if let index = devices.firstIndex(where: { $0.serial == serial }) {
                record.nickname = devices[index].nickname
                devices[index] = record
                persist(record)
            }
            store { try $0.setPeripheralID(peripheral.identifier, serial: serial) }
            owedSync.remove(serial)
            lastError = nil
            if animate || generation == requests {
                animateUntil[serial] = nil
                syncRequested = false
            }
            if generation == requests {
                // A setting changed during this sync is still waiting, so don't rest long.
                notBefore[serial] = Date().addingTimeInterval(
                    settings(serial).pending ? retryInterval : restInterval)
            } else {
                notBefore[serial] = nil // asked for again while this one ran
            }
        } catch ShineError.timeout("connect") {
            // Routine: try again at once, so there is no gap in listening. Only
            // mention it after a minute of asking, or an hour without a sync.
            misses[serial, default: 0] += 1
            let stale = (record.lastSeen ?? .distantPast).timeIntervalSinceNow < -3600
            if misses[serial, default: 0] >= 8, syncRequested || stale {
                lastError = "Can't reach \(name(serial)) yet. Bring it closer to this Mac."
            }
        } catch {
            log("Sync of \(serial) failed: \(error)")
            lastError = "\(name(serial)): \(error)"
            notBefore[serial] = Date().addingTimeInterval(5)
        }
    }

    func summary(_ serial: String) -> HistorySummary? {
        (try? database?.history(serial: serial)) ?? nil
    }

    func steps(_ serial: String, _ period: Period, containing date: Date) -> [StepsBucket] {
        (try? database?.steps(
            serial: serial, in: period.interval(containing: date), by: period.bucket)) ?? []
    }

    func settings(_ serial: String) -> WatchSettings {
        (try? database?.settings(serial: serial)) ?? WatchSettings()
    }

    /// Saves a changed setting and syncs that tracker as soon as it turns up.
    func change(_ serial: String, _ edit: (inout WatchSettings) -> Void) {
        var settings = settings(serial)
        edit(&settings)
        store { try $0.choose(settings, serial: serial) }
        objectWillChange.send()
        notBefore[serial] = nil
        manager.cancelScan()
    }

    func report(_ serial: String, day: Date) -> DayReport {
        guard let database else { return DayReport() }
        return (try? DayReport.make(database: database, serial: serial, day: day)) ?? DayReport()
    }

    var profile: Profile? { (try? database?.profile()) ?? nil }

    func save(_ profile: Profile) {
        store { try $0.save(profile) }
        objectWillChange.send()
    }

    var tapMeans: ActivityKind { (try? database?.tapMeans()) ?? .run }

    func setTapMeans(_ kind: ActivityKind) {
        store { try $0.setTapMeans(kind) }
        objectWillChange.send()
    }

    // MARK: - Export and import

    func exportBackup(to url: URL) {
        transfer { database in
            try database.export(to: url)
            return "Backup saved as \(url.lastPathComponent)"
        }
    }

    func exportCSV(to folder: URL) {
        let registered = devices
        transfer { database in
            for device in registered {
                try database.csv(serial: device.serial).write(
                    to: folder.appendingPathComponent("\(device.serial).csv"),
                    atomically: true, encoding: .utf8)
            }
            return "Saved \(registered.count) CSV file(s) in \(folder.lastPathComponent)"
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

    private func transfer(_ work: (ShineDatabase) throws -> String) {
        guard let database else { return }
        do {
            dataNotice = try work(database)
        } catch {
            log("Export or import failed: \(error)")
            dataNotice = "Failed: \(error)"
        }
    }

    func stepGoal(_ serial: String) -> Int? {
        (try? database?.stepGoal(serial: serial)) ?? nil
    }

    func setStepGoal(_ goal: Int?, serial: String) {
        store { try $0.setStepGoal(goal, serial: serial) }
        objectWillChange.send()
    }

    func stepsToday(_ serial: String) -> Int {
        steps(serial, .day, containing: Date()).reduce(0) { $0 + $1.steps }
    }

    var bodyUnits: BodyUnits { (try? database?.bodyUnits()) ?? .metric }

    func setBodyUnits(_ units: BodyUnits) {
        store { try $0.setBodyUnits(units) }
        objectWillChange.send()
    }

    var distanceUnit: DistanceUnit { (try? database?.distanceUnit()) ?? .kilometres }

    func setDistanceUnit(_ unit: DistanceUnit) {
        store { try $0.setDistanceUnit(unit) }
        objectWillChange.send()
    }

    var quietOvernight: Bool { (try? database?.quietOvernight()) ?? true }

    func setQuietOvernight(_ on: Bool) {
        store { try $0.setQuietOvernight(on) }
        objectWillChange.send()
    }

    func pointsToday(_ serial: String) -> Int {
        guard let day = Calendar.current.dateInterval(of: .day, for: Date()) else { return 0 }
        let minutes = (try? database?.minutes(serial: serial, in: day)) ?? []
        return minutes.reduce(0) { $0 + $1.points }
    }

    /// A date in the nearest earlier (or later) period that has data.
    func neighbour(_ serial: String, _ period: Period, of date: Date, earlier: Bool) -> Date? {
        let interval = period.interval(containing: date)
        if earlier {
            return (try? database?.dataTime(serial: serial, before: interval.start)) ?? nil
        }
        return (try? database?.dataTime(serial: serial, from: interval.end)) ?? nil
    }

    /// The current name, which may have changed since a sync began.
    private func name(_ serial: String) -> String {
        devices.first { $0.serial == serial }?.nickname ?? serial
    }

    private func persist(_ record: DeviceRecord) {
        store { try $0.save(record) }
    }

    private func store(_ change: (ShineDatabase) throws -> Void) {
        guard let database else { return }
        do {
            try change(database)
        } catch {
            log("Database write failed: \(error)")
            lastError = "Cannot save: \(error)"
        }
    }
}
