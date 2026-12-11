import Foundation

/// The single alarm the official app offered on a Shine 2. Times are the tracker's
/// local time.
public struct ShineAlarm: Codable, Equatable, Sendable {
    public var enabled = false
    public var hour = 7
    public var minute = 0
    public var daily = true
    /// "Wake me up to this many minutes early" when moving; 0 is off.
    public var window = 0
    /// For a one-off alarm: when it goes off, so that once past it is cleared.
    public var fires: Date?

    public init() {}

    /// The official app's choices for the early window.
    public static let windows = [0, 10, 20, 30]

    /// The next time `hour:minute` comes round after `now`.
    public func next(after now: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute),
                          matchingPolicy: .nextTime)
    }

    /// The alarm as it should be on the tracker at `now`: a one-off alarm that has
    /// gone off is over.
    public func current(at now: Date) -> ShineAlarm {
        var alarm = self
        if alarm.enabled, !alarm.daily, let fires, fires <= now { alarm.enabled = false }
        return alarm
    }

    /// [0..3]=02 07 0e 02, [4]=80, [5]=01 (both constant in the app), [6]=02 daily or
    /// 01 once, [7]=hour, [8]=minute. Then [0..3]=02 07 0e 05, [4]=window minutes,
    /// [5]=light 00, [6]=vibration 03, [7]=01, [8]=00, [9]=01, as the app sent.
    /// Off: 02 07 0e 01 (clears all alarms).
    var commands: [Data] {
        guard enabled else { return [Data([0x02, 0x07, 0x0e, 0x01])] }
        return [
            Data([0x02, 0x07, 0x0e, 0x02, 0x80, 0x01, daily ? 0x02 : 0x01,
                  UInt8(hour), UInt8(minute)]),
            Data([0x02, 0x07, 0x0e, 0x05, UInt8(window), 0x00, 0x03, 0x01, 0x00, 0x01]),
        ]
    }
}

/// The Shine 2's nudge after sitting still.
public struct MoveReminder: Codable, Equatable, Sendable {
    public var enabled = false
    public var startHour = 9
    public var startMinute = 0
    public var endHour = 17
    public var endMinute = 0
    /// Minutes still before a nudge.
    public var interval = 60

    public init() {}

    /// The official app's choices.
    public static let intervals = [20, 40, 60, 80, 100, 120]

    /// [0..3]=02 03 03 01, [4]=on, [5]=light 00, [6]=vibration 03, [7]=01,
    /// [8..9]=start hour, minute, [10..11]=end hour, minute, [12]=minutes still.
    var command: Data {
        enabled
            ? Data([0x02, 0x03, 0x03, 0x01, 0x01, 0x00, 0x03, 0x01, UInt8(startHour),
                    UInt8(startMinute), UInt8(endHour), UInt8(endMinute), UInt8(interval)])
            : Data([0x02, 0x03, 0x03, 0x01, 0x00, 0x00, 0x03, 0x01, 0, 0, 0, 0, 0])
    }
}

public extension ActivityKind {
    /// The tracker's number for a triple-tap activity: [0..2]=02 03 06, [3]=this.
    var trackerType: UInt8? {
        switch self {
        case .run: return 1
        case .cycle: return 2
        case .swim: return 3
        case .walk: return 4
        case .tennis: return 5
        case .basketball: return 6
        case .soccer: return 7
        default: return nil
        }
    }
}

/// The Shine 2 settings that live only in this app: the tracker has no command to
/// read them back, so they are sent in full at every sync, as the official app did.
public struct Shine2Settings: Equatable, Sendable {
    public var alarm = ShineAlarm()
    public var move = MoveReminder()
    public var tapMeans: ActivityKind = .run

    public init() {}

    func commands(at now: Date) -> [Data] {
        var out = alarm.current(at: now).commands + [move.command]
        if let type = tapMeans.trackerType { out.append(Data([0x02, 0x03, 0x06, type])) }
        return out
    }
}

public extension ShineSession {
    /// Writes the alarm, move reminder and triple-tap activity. No reply comes back,
    /// so a write acknowledged by the tracker is taken as done.
    func apply(_ settings: Shine2Settings, at now: Date = Date()) async throws {
        for request in settings.commands(at: now) {
            try await send(request, to: command)
        }
    }
}

extension ShineDatabase {
    public func alarm(serial: String) throws -> ShineAlarm {
        try decoded("alarm:\(serial)") ?? ShineAlarm()
    }

    public func setAlarm(_ alarm: ShineAlarm, serial: String) throws {
        var alarm = alarm
        alarm.fires = alarm.enabled && !alarm.daily ? alarm.next(after: Date()) : nil
        try encode(alarm, "alarm:\(serial)")
        try setPreference("shine2Pending:\(serial)", "1")
    }

    public func moveReminder(serial: String) throws -> MoveReminder {
        try decoded("move:\(serial)") ?? MoveReminder()
    }

    public func setMoveReminder(_ move: MoveReminder, serial: String) throws {
        try encode(move, "move:\(serial)")
        try setPreference("shine2Pending:\(serial)", "1")
    }

    public func shine2Settings(serial: String) throws -> Shine2Settings {
        var settings = Shine2Settings()
        settings.alarm = try alarm(serial: serial)
        settings.move = try moveReminder(serial: serial)
        settings.tapMeans = try tapMeans()
        return settings
    }

    public func markShine2Pending(serial: String) throws {
        try setPreference("shine2Pending:\(serial)", "1")
    }

    /// Changed here and not yet sent.
    public func shine2Pending(serial: String) throws -> Bool {
        try preference("shine2Pending:\(serial)") == "1"
    }

    /// After a sync that sent `sent`: clears the pending mark unless something
    /// changed meanwhile, and turns off a one-off alarm that has gone off.
    public func confirmShine2(_ sent: Shine2Settings, at now: Date, serial: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard try shine2Settings(serial: serial) == sent else { return }
        let current = sent.alarm.current(at: now)
        if current != sent.alarm { try encode(current, "alarm:\(serial)") }
        try removePreference("shine2Pending:\(serial)")
    }

    private func decoded<T: Decodable>(_ key: String) throws -> T? {
        try preference(key).flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
    }

    private func encode<T: Encodable>(_ value: T, _ key: String) throws {
        try setPreference(key, String(decoding: try JSONEncoder().encode(value), as: UTF8.self))
    }
}
