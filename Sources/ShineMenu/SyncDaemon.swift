import AppKit
import CoreBluetooth
import ShineKit

/// Waits for any registered tracker, syncs it, then leaves that one alone for a
/// while to spare its coin cell.
@MainActor
final class SyncDaemon: ObservableObject {
    @Published private(set) var activity = "Starting"
    @Published private(set) var lastError: String?
    @Published var devices: [DeviceRecord] = []
    /// Unregistered Shines seen while adding a device.
    @Published private(set) var candidates: [Sighting] = []
    @Published private(set) var adding = false
    @Published private(set) var syncing = false
    /// A clicked sync that hasn't happened yet.
    @Published private(set) var syncRequested = false
    /// The outcome of the last export or import.
    @Published var dataNotice: String?
    /// Set when macOS has refused notifications.
    @Published var alertsRefused = false
    /// Not able to sync at all: no database, or no Bluetooth.
    var stalled: Bool { database == nil || activity == "Waiting for Bluetooth" }
    @Published private(set) var timeZone = TimeZone.current

    /// Turns the menu bar icon while a sync is under way.
    let spinner = IconSpinner()
    /// Created on first use, so that previews never touch Bluetooth.
    lazy var manager = ShineBLEManager()
    var database: ShineDatabase?
    private let restInterval: TimeInterval = 15 * 60
    private let retryInterval: TimeInterval = 30
    /// Connection attempts that have failed in a row, per tracker.
    var misses: [String: Int] = [:]
    var turn = 0
    /// Moves whenever stored data changes.
    @Published private(set) var revision = 0
    /// Analysis is redone only when something behind it changes.
    var reportCache: [String: DayReport] = [:]
    var progressCache: [String: [DayProgress]] = [:]
    var summaryCache: [String: HistorySummary] = [:]
    /// Each tracker gets one sync after launch, whatever the hour.
    var owedSync: Set<String> = []
    /// Scans restart this often, so devices whose rest has ended are picked up again.
    private let scanWindow: TimeInterval = 20
    var notBefore: [String: Date] = [:]
    /// Counts requests to sync early, so one made during a sync isn't lost.
    var requests = 0
    /// Trackers whose next sync was asked for by a click, so should light up. A
    /// request lapses if the tracker doesn't turn up soon.
    var animateUntil: [String: Date] = [:]
    var observers: [NSObjectProtocol] = []
    /// Paired trackers already asked for their serial while adding.
    var checkedConnected: Set<UUID> = []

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
        rebuildSleepMask()
        refreshFace()
        // Midnight resets the goal even if nothing else happens.
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.newMinute() }
        }
        Task { await run() }
    }

    /// Once at the start, for every night so far; later syncs only redo the last few.
    func rebuildSleepMask() {
        guard let database else { return }
        Task { @MainActor [weak self] in
            await Task.detached { try? database.refreshAsleep() }.value
            self?.forgetAnalysis()
        }
    }

    // MARK: - Registration

    func setAdding(_ value: Bool) {
        adding = value
        candidates = []
        checkedConnected = []
        manager.cancelScan()
    }

    func register(_ sighting: Sighting) {
        guard let serial = sighting.serial, !devices.contains(where: { $0.serial == serial })
        else { return }
        let record = DeviceRecord(serial: serial)
        devices.append(record)
        persist(record)
        // A paired Shine 2 never advertises, so it can only be reached this way.
        store { try $0.setPeripheralID(sighting.id, serial: serial) }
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
    func resync() {
        requests += 1
        notBefore = [:]
        manager.cancelScan()
    }

    // MARK: - Sync loop

    func clockChanged() {
        forgetAnalysis()
        NSTimeZone.resetSystemTimeZone()
        timeZone = .current
        log("Clock or timezone changed: \(timeZone.identifier)")
        resync()
    }

    /// Publishing an unchanged value would still redraw the panel.
    func show(_ state: String) {
        if activity != state { activity = state }
    }

    func run() async {
        while true {
            do {
                // Said only if it takes a moment, so an idle app doesn't redraw twice a second.
                let waiting = Task { [weak self] in
                    try await Task.sleep(nanoseconds: 500_000_000)
                    self?.show("Waiting for Bluetooth")
                }
                defer { waiting.cancel() }
                try await manager.waitUntilPoweredOn()
                waiting.cancel()

                let now = Date()
                let quiet = quietOvernight && quietHours.contains(now)
                let due = devices.map(\.serial).filter { serial in
                    guard (notBefore[serial] ?? .distantPast) <= now else { return false }
                    // Overnight, only what was asked for.
                    return !quiet || owedSync.contains(serial)
                        || (animateUntil[serial] ?? .distantPast) > now
                        || (needsWrite(serial))
                }
                if adding {
                    activity = "Looking for new Shines"
                    try await lookForNew()
                    continue
                }
                guard !due.isEmpty else {
                    // With nothing to look for, the radio stays idle.
                    show(devices.isEmpty ? "No devices registered"
                        : quiet ? "Paused overnight until \(quietHours.until):00"
                        : "Resting to save battery")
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

    func lookForNew() async throws {
        let registered = Set(devices.map(\.serial))
        // Paired trackers stay connected to the Mac and don't advertise.
        let known = Set(devices.compactMap { (try? database?.peripheralID(serial: $0.serial)) ?? nil })
        let paired = await manager.connectedShines(skipping: known.union(checkedConnected))
        checkedConnected.formUnion(manager.systemConnected().map(\.identifier))
        for sighting in paired where !registered.contains(sighting.serial ?? "") {
            found(sighting)
        }
        _ = try await manager.scanForShine(timeout: scanWindow) { [weak self] sighting in
            if let serial = sighting.serial, !registered.contains(serial) {
                Task { @MainActor [weak self] in self?.found(sighting) }
            }
            return false
        }
    }

    func found(_ sighting: Sighting) {
        guard adding else { return }
        candidates.removeAll { $0.serial == sighting.serial }
        candidates.append(sighting)
    }

    func sync(_ peripheral: CBPeripheral, serial: String) async {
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
                store { try $0.seedGoalHistory(serial: serial) }
                devices[index] = record
                persist(record)
                store { try $0.noteGoal(serial: serial) }
                store { database in
                    try Alerts.due(database: database, record: record).forEach(Notifier.post)
                }
            }
            store { try $0.setPeripheralID(peripheral.identifier, serial: serial) }
            owedSync.remove(serial)
            Task.detached(priority: .utility) {
                do {
                    if let copy = try AutoBackup.run(database) {
                        log("Saved \(copy.lastPathComponent)")
                    }
                } catch {
                    log("Daily backup failed: \(error)")
                }
            }
            lastError = nil
            if animate || generation == requests {
                animateUntil[serial] = nil
                syncRequested = false
            }
            if generation == requests {
                // A setting changed during this sync is still waiting, so don't rest long.
                notBefore[serial] = Date().addingTimeInterval(
                    needsWrite(serial)
                        ? retryInterval : restInterval)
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
            forgetAnalysis()
            log("Sync of \(serial) failed: \(error)")
            lastError = "\(name(serial)): \(error)"
            notBefore[serial] = Date().addingTimeInterval(5)
        }
    }

    /// Reads all of history, so it is kept until something changes.
    func summary(_ serial: String) -> HistorySummary? {
        if let known = summaryCache[serial] { return known }
        let summary = (try? database?.history(serial: serial)) ?? nil
        summaryCache[serial] = summary
        return summary
    }

    func hasData(_ serial: String) -> Bool {
        ((try? database?.dataTime(serial: serial, before: .distantFuture)) ?? nil) != nil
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
        let calendar = Calendar.current
        // Today's calories grow with the clock, so today's is only good for a minute.
        var key = "\(serial) \(calendar.startOfDay(for: day).timeIntervalSince1970)"
        if calendar.isDateInToday(day) { key += " \(Int(Date().timeIntervalSince1970 / 60))" }
        if let known = reportCache[key] { return known }
        let report = (try? DayReport.make(database: database, serial: serial, day: day))
            ?? DayReport()
        reportCache[key] = report
        return report
    }

    func forgetAnalysis() {
        reportCache = [:]
        progressCache = [:]
        summaryCache = [:]
        revision += 1
        // Once the change that caused this has been made.
        Task { @MainActor [weak self] in self?.refreshFace() }
    }

    var faceDay = Date()

    func newMinute() {
        if !Calendar.current.isDateInToday(faceDay) { forgetAnalysis() }
    }

    /// Redraws the menu bar item for the first Shine's progress today.
    func refreshFace() {
        faceDay = Date()
        let style = (try? database?.menuBarStyle()) ?? .icon
        guard style != .icon, let serial = devices.first?.serial,
              let today = Calendar.current.dateInterval(of: .day, for: Date()) else {
            spinner.face = ShineIcon.menuBar
            spinner.caption = nil
            return
        }
        let totals = progress(serial, in: today).first
        spinner.face = ShineIcon.progress(totals?.progress ?? 0)
        spinner.caption = style == .steps ? (totals?.steps ?? 0).formatted() : nil
    }

    var menuBarStyle: MenuBarStyle { (try? database?.menuBarStyle()) ?? .icon }

    func setMenuBarStyle(_ style: MenuBarStyle) { write { try $0.setMenuBarStyle(style) } }

    func usualSteps(_ serial: String) -> Int? {
        read { try Patterns.usualSteps(database: $0, serial: serial, by: Date()) } ?? nil
    }

    /// The measurements, with the weight as it is now.
    var profile: Profile? {
        guard var profile = (try? database?.profile()) ?? nil else { return nil }
        if let latest = latestWeighIn { profile.weightKg = latest.kg }
        return profile
    }

    func save(_ profile: Profile) {
        store { try $0.update(profile) }
        objectWillChange.send()
    }

    var tapMeans: ActivityKind { (try? database?.tapMeans()) ?? .run }

    func setTapMeans(_ kind: ActivityKind) {
        store { database in
            try database.setTapMeans(kind)
            // A Shine 2 is told too, which changes its triple-tap light.
            for serial in devices.map(\.serial) where DeviceSupport.hasAlarm(serial: serial) {
                try database.markShine2Pending(serial: serial)
                notBefore[serial] = nil
            }
        }
        objectWillChange.send()
    }

    /// The current name, which may have changed since a sync began.
    func name(_ serial: String) -> String {
        devices.first { $0.serial == serial }?.nickname ?? serial
    }

    func persist(_ record: DeviceRecord) {
        store { try $0.save(record) }
    }

    func store(_ change: (ShineDatabase) throws -> Void) {
        guard let database else { return }
        forgetAnalysis()
        do {
            try change(database)
            // Movement in bed is not walking, in whatever way the nights just changed.
            try? database.refreshAsleep(since: Date().addingTimeInterval(-8 * 86400))
        } catch {
            log("Database write failed: \(error)")
            lastError = "Cannot save: \(error)"
        }
    }
}
