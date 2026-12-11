import Foundation

public struct ActivityMinute: Equatable, Sendable {
    public var start: Date
    public var steps: Int
    public var points: Int
    /// Spread of movement; 10000 where the record carries none.
    public var variance = 10000
    public var tripleTap = false

    public init(start: Date, steps: Int, points: Int, variance: Int = 10000,
                tripleTap: Bool = false) {
        self.start = start
        self.steps = steps
        self.points = points
        self.variance = variance
        self.tripleTap = tripleTap
    }
}

/// Header: [0]=u16 handle, [2]=u16 format, [4]=u32 length, [8]=u32 start seconds,
/// [12]=u16 ms, [14]=i16 tz minutes. Records follow; the last 4 bytes are a CRC-32
/// of everything before them.
public struct ActivityFile: Equatable, Sendable {
    public let start: Date
    public let offsetMinutes: Int
    public let minutes: [ActivityMinute]

    public enum Failure: Error, Equatable {
        case tooShort, badLength, badCRC
        case unknownFormat(Int)
        case badRecord(offset: Int)
    }

    /// The file with everything dated before the tracker could have recorded it moved
    /// by `seconds`. Times already right, as after a clock change inside the file,
    /// stay put.
    public func repaired(by seconds: TimeInterval) -> ActivityFile {
        guard seconds != 0 else { return self }
        func fix(_ date: Date) -> Date {
            date < ClockRepair.earliestReal ? date + seconds : date
        }
        return ActivityFile(
            start: fix(start), offsetMinutes: offsetMinutes,
            minutes: minutes.map { m in
                var moved = m
                moved.start = fix(m.start)
                return moved
            })
    }

    private init(start: Date, offsetMinutes: Int, minutes: [ActivityMinute]) {
        self.start = start
        self.offsetMinutes = offsetMinutes
        self.minutes = minutes
    }

    public init(data: Data) throws {
        let b = [UInt8](data)
        guard b.count >= 20 else { throw Failure.tooShort }
        guard Int(b.u32(4)) == b.count else { throw Failure.badLength }
        let end = b.count - 4
        guard crc32(b[0..<end]) == b.u32(end) else { throw Failure.badCRC }
        let format = Int(b.u16(2))
        guard [0x11, 0x12, 0x13].contains(format) else { throw Failure.unknownFormat(format) }

        start = Date(timeIntervalSince1970: Double(b.u32(8)) + Double(b.u16(12)) / 1000)
        offsetMinutes = Int(Int16(bitPattern: b.u16(14)))
        if format == 0x13 {
            self.minutes = try Self.format13(b, start: start, end: end)
            return
        }

        var minutes: [ActivityMinute] = []
        var time = start
        var i = 16
        var tapped = false // a triple tap waiting for its minute
        func minute(steps: Int, points: Int, variance: Int = 10000) {
            minutes.append(ActivityMinute(
                start: time, steps: steps, points: points, variance: variance, tripleTap: tapped))
            tapped = false
            time += 60
        }
        while i < end {
            let marker = b[i]
            let length: Int
            switch marker {
            case 204: length = 10
            case 205, 209, 220: length = 6
            case 206, 208: length = 4
            default: length = 2
            }
            guard i + length <= end, marker != 208, marker != 209 else {
                throw Failure.badRecord(offset: i)
            }
            switch marker {
            case 0..<200: // one minute
                if format == 0x12, marker & 1 == 1 {
                    minute(steps: Int(marker & 0x0e), points: Int(b[i + 1] & 0x03),
                           variance: Int(b[i + 1] >> 2) + (Int(marker >> 4) << 6))
                } else {
                    minute(steps: Int(marker), points: Int(b[i + 1]))
                }
            case 200, 201: // gap of b[i+1] minutes
                guard (1...253).contains(b[i + 1]) else { throw Failure.badRecord(offset: i) }
                time += 60 * Double(b[i + 1])
            case 204: // clock was changed: [2..5]=new time
                time = Date(timeIntervalSince1970: Double(b.u32(i + 2)))
            case 220: // minute with wide counters
                minute(steps: Int(b.u16(i + 2)), points: Int(b.u16(i + 4)))
            case 215: // triple tap summary
                tapped = true
            default:
                break // other taps, sessions and unknown markers
            }
            i += length
        }
        self.minutes = minutes
    }

    /// Format 0x13, written by the Shine 2. After the common header:
    /// [16]=u16 and [18]=u8 (unused), [19]=N, then N pairs (record type, payload
    /// length) for the types 200 and above that this file uses. Records follow from
    /// 20 + 2N. A type below 200 is a two-byte minute, read as in 0x12; any other
    /// record is its type byte plus the listed payload (none if unlisted). A record
    /// followed by type 253 was withdrawn, and both are skipped. Only minutes move
    /// the clock: there are no gap or clock-change records here.
    static func format13(_ b: [UInt8], start: Date, end: Int) throws -> [ActivityMinute] {
        guard end >= 20 else { throw Failure.tooShort }
        let pairs = Int(b[19])
        var payload = [Int](repeating: 0, count: 256)
        guard 20 + 2 * pairs <= end else { throw Failure.badRecord(offset: 19) }
        for p in 0..<pairs {
            payload[Int(b[20 + 2 * p])] = Int(b[21 + 2 * p])
        }
        func length(at i: Int) -> Int { b[i] < 200 ? 2 : 1 + payload[Int(b[i])] }

        var minutes: [ActivityMinute] = []
        var time = start
        var tapped = false
        var i = 20 + 2 * pairs
        while i < end {
            let type = b[i], size = length(at: i)
            guard i + size <= end else { throw Failure.badRecord(offset: i) }
            if i + size < end, b[i + size] == 253, type != 253 {
                i += size + length(at: i + size) // withdrawn
                continue
            }
            switch type {
            case 0..<200: // one minute
                let b1 = b[i + 1]
                if type & 1 == 1 {
                    minutes.append(ActivityMinute(
                        start: time, steps: Int(type & 0x0e), points: Int(b1 & 0x03),
                        variance: Int(b1 >> 2) + (Int(type >> 4) << 6), tripleTap: tapped))
                } else {
                    minutes.append(ActivityMinute(
                        start: time, steps: Int(type), points: Int(b1), tripleTap: tapped))
                }
                tapped = false
                time += 60
            case 215: // triple tap
                tapped = true
            case 220 where size >= 5: // minute with wide counters: steps, points
                minutes.append(ActivityMinute(
                    start: time, steps: Int(b.u16(i + size - 4)),
                    points: Int(b.u16(i + size - 2)), tripleTap: tapped))
                tapped = false
                time += 60
            default:
                break // taps, markers, swim laps and events
            }
            i += size
        }
        return minutes
    }
}
