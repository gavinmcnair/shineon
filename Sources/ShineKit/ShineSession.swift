import CoreBluetooth
import Foundation

public enum ProtocolError: Error, CustomStringConvertible {
    case missingCharacteristic
    case unexpectedReply(String)
    case clockNotSet(String)
    case notApplied(String)

    public var description: String {
        switch self {
        case .missingCharacteristic: return "Shine service or characteristics not found"
        case .unexpectedReply(let hex): return "Unexpected reply: \(hex)"
        case .clockNotSet(let why): return "Clock not set: \(why)"
        case .notApplied(let what): return "The tracker did not accept the \(what) setting"
        }
    }
}

/// Protocol operations on one connected Shine.
public struct ShineSession {
    private let manager: ShineBLEManager
    private let peripheral: CBPeripheral
    let command: CBCharacteristic
    private let control: CBCharacteristic

    public static func open(
        _ manager: ShineBLEManager, _ peripheral: CBPeripheral
    ) async throws -> ShineSession {
        let services = try await manager.discoverServices(peripheral)
        guard let service = services.first(where: { $0.uuid == ShineUUID.service }) else {
            throw ProtocolError.missingCharacteristic
        }
        let all = try await manager.discoverCharacteristics(service, on: peripheral)
        func find(_ uuid: CBUUID) throws -> CBCharacteristic {
            guard let c = all.first(where: { $0.uuid == uuid }) else {
                throw ProtocolError.missingCharacteristic
            }
            return c
        }
        let command = try find(ShineUUID.command)
        let control = try find(ShineUUID.fileControl)
        for c in [command, control, try find(ShineUUID.fileData)] {
            try await manager.subscribe(c, on: peripheral)
        }
        return ShineSession(
            manager: manager, peripheral: peripheral, command: command, control: control)
    }

    func send(_ data: Data, to c: CBCharacteristic) async throws {
        try await manager.write(
            data, to: c, on: peripheral,
            type: c.properties.contains(.write) ? .withResponse : .withoutResponse)
    }

    /// Writes one command to the command characteristic, then returns every
    /// notification that arrives within `listen` seconds. For hardware tests.
    public func exchange(_ request: Data, listen: TimeInterval) async throws -> [(CBUUID, Data)] {
        manager.clearNotifications()
        try await send(request, to: command)
        var heard: [(CBUUID, Data)] = []
        let until = Date().addingTimeInterval(listen)
        while case let left = until.timeIntervalSinceNow, left > 0 {
            do {
                heard.append(try await manager.nextNotification(timeout: left))
            } catch ShineError.timeout {
                break
            }
        }
        return heard
    }

    /// Opens the live event stream (file handle 0x8E00), logs what arrives for
    /// `seconds`, then aborts it with `07 00 8e`.
    public func streamEvents(for seconds: TimeInterval) async throws -> [(CBUUID, Data)] {
        manager.clearNotifications()
        try await send(ShineCommand.getFile(0x8e00), to: control)
        var heard: [(CBUUID, Data)] = []
        let until = Date().addingTimeInterval(seconds)
        while case let left = until.timeIntervalSinceNow, left > 0 {
            do {
                heard.append(try await manager.nextNotification(timeout: left))
            } catch ShineError.timeout {
                break
            }
        }
        try await send(Data([0x07, 0x00, 0x8e]), to: control)
        return heard
    }

    /// Sends a get command and returns the matching `03 <id>` reply.
    public func get(_ request: Data) async throws -> Data {
        manager.clearNotifications()
        try await send(request, to: command)
        while true {
            let (uuid, value) = try await manager.nextNotification(timeout: 5)
            let b = [UInt8](value)
            if uuid == ShineUUID.command, b.count >= 3, b[0] == 0x03, b[1] == [UInt8](request)[1] {
                return value
            }
        }
    }

    public func time() async throws -> WatchTime {
        let reply = try await get(ShineCommand.getTime)
        guard let time = WatchTime(reply: reply) else {
            throw ProtocolError.unexpectedReply(reply.hex)
        }
        return time
    }

    /// Sets the clock to now in `timeZone`, then reads it back to confirm. Returns
    /// how many seconds the watch had been ahead of (+) or behind (-) the Mac.
    /// A non-zero `shift` deliberately sets the wrong time, to test the display.
    @discardableResult
    public func setClock(timeZone: TimeZone, shift: TimeInterval = 0) async throws -> TimeInterval {
        // Reading first proves the reply layout matches before anything is written.
        let before = try await time()
        let drift = before.date.timeIntervalSinceNow
        log("Watch clock was \(before.date) offset \(before.offsetMinutes) min "
            + "(\(Int(drift))s from this Mac)")
        // Leave a clock that is already right alone.
        if shift == 0, abs(drift) < 2, before.offsetMinutes == timeZone.secondsFromGMT() / 60 {
            return drift
        }
        try await send(ShineCommand.setTime(Date() + shift, timeZone: timeZone), to: command)
        let after = try await time()
        let expected = timeZone.secondsFromGMT() / 60
        guard abs(after.date.timeIntervalSinceNow - shift) < 5, after.offsetMinutes == expected else {
            throw ProtocolError.clockNotSet(
                "watch reports \(after.date), offset \(after.offsetMinutes)")
        }
        log("Watch clock set and confirmed, offset \(expected) min")
        return drift
    }

    public func battery() async throws -> Int {
        Int([UInt8](try await get(ShineCommand.getBattery))[2]) // 03 08 <percent>
    }

    /// Lights up the face so you can see that a sync is happening.
    public func stopAnimation() async throws {
        try await send(ShineCommand.stopAnimation, to: command)
    }

    public func playAnimation() async throws {
        try await send(ShineCommand.playAnimation, to: command)
    }

    /// Goal and current points share a layout: [2..5]=u32, value in the upper 24 bits.
    private func points(_ request: Data) async throws -> Int {
        let b = [UInt8](try await get(request))
        guard b.count >= 6 else { throw ProtocolError.unexpectedReply(Data(b).hex) }
        return Int(b.u32(2) >> 8)
    }

    public func goalPoints() async throws -> Int { try await points(ShineCommand.getGoal) }
    public func currentPoints() async throws -> Int { try await points(ShineCommand.getPoints) }

    /// Runs one file request and reassembles its data packets. Each packet is
    /// [0]=header (bit 7 last, bits 0-5 sequence), then payload. The transfer ends
    /// when both the last packet and an `08` status have arrived.
    private func transfer(
        _ request: Data, replyOpcode: UInt8, statusAt: Int, handle: UInt16? = nil
    ) async throws -> Data {
        manager.clearNotifications()
        try await send(request, to: control)
        var payload = Data()
        var sequence: UInt8 = 0
        var accepted = false, lastPacket = false, complete = false
        while !(accepted && lastPacket && complete) {
            let (uuid, value) = try await manager.nextNotification(timeout: 10)
            let b = [UInt8](value)
            guard let first = b.first else { continue }
            if uuid == ShineUUID.fileData {
                guard first & 0x3f == sequence else {
                    throw ProtocolError.unexpectedReply("a file packet went missing")
                }
                sequence = (sequence + 1) & 0x3f
                payload.append(contentsOf: b.dropFirst())
                lastPacket = first & 0x80 != 0
            } else if uuid == ShineUUID.fileControl {
                if !accepted, first == replyOpcode, b.count > statusAt, b[statusAt] == 0,
                   handle == nil || b.u16(1) == handle {
                    accepted = true
                } else if accepted, first == 0x08 {
                    complete = true
                } else {
                    throw ProtocolError.unexpectedReply(value.hex)
                }
            }
        }
        return payload
    }

    /// Number of files waiting. Reply `06 <status>`; data [0]=count, [1..4]=size.
    public func fileCount() async throws -> Int {
        let list = try await transfer(ShineCommand.listFiles, replyOpcode: 0x06, statusAt: 1)
        guard let count = list.first else { throw ProtocolError.unexpectedReply("empty list") }
        return Int(count)
    }

    /// Downloads one activity file without erasing it. `index` counts from 0.
    /// Reply `02 <u16 handle> <status>`.
    public func activityFile(_ index: Int) async throws -> Data {
        let handle = UInt16(0x0101 + index)
        return try await transfer(
            ShineCommand.getFile(handle), replyOpcode: 0x02, statusAt: 3, handle: handle)
    }

    public func hardwareLog() async throws -> Data {
        try await transfer(
            ShineCommand.getHardwareLog, replyOpcode: 0x02, statusAt: 3, handle: 0x0010)
    }

    /// Permanently removes activity from the tracker. Callers must have stored
    /// every waiting file first.
    public func eraseActivity() async throws {
        manager.clearNotifications()
        try await send(ShineCommand.eraseActivity, to: control)
        while true {
            let (uuid, value) = try await manager.nextNotification(timeout: 10)
            let b = [UInt8](value)
            guard uuid == ShineUUID.fileControl, b.first == 0x04 else { continue }
            guard b.count >= 4, b.u16(1) == 0x0100, b[3] == 0 else {
                throw ProtocolError.unexpectedReply(value.hex)
            }
            return
        }
    }
}
