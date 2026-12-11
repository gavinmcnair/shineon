import CoreBluetooth
import Foundation

/// Byte layouts for the original Shine, taken from disassembly of Misfit's Android
/// SDK (https://github.com/codlab/misfit-sdk). All integers are little-endian.
public enum ShineUUID {
    public static let service = CBUUID(string: "3DDA0001-957F-7D4A-34A6-74696673696D")
    /// Get/set commands and their replies.
    public static let command = CBUUID(string: "3DDA0002-957F-7D4A-34A6-74696673696D")
    /// File list/get/erase requests and transfer status.
    public static let fileControl = CBUUID(string: "3DDA0003-957F-7D4A-34A6-74696673696D")
    /// File data packets.
    public static let fileData = CBUUID(string: "3DDA0004-957F-7D4A-34A6-74696673696D")
}

/// Byte 0: 01 = get, 02 = set, 03 = reply. Byte 1: parameter id.
public enum ShineCommand {
    public static let getTime = Data([0x01, 0x04])
    public static let getGoal = Data([0x01, 0x05])
    public static let getPoints = Data([0x01, 0x06])
    public static let getBattery = Data([0x01, 0x08])
    /// Called the pairing animation in the SDK. Sends no reply.
    public static let playAnimation = Data([0x02, 0xf1, 0x05])
    /// Ends `playAnimation`. A Shine 2 plays it until told to stop.
    public static let stopAnimation = Data([0x02, 0xf1, 0x07])
    public static let getTripleTap = Data([0x01, 0x07, 0x03])
    public static let getTaggingState = Data([0x01, 0x07, 0x09])
    public static let getClockDisplay = Data([0x01, 0x07, 0x02])
    /// Mode: 0 off, 1 on, 2 clock shown first.
    public static func setClockDisplay(_ mode: UInt8) -> Data { Data([0x02, 0x07, 0x02, mode]) }

    /// [0..2]=02 07 03, [3]=0 off / 1 on.
    public static func setTripleTap(_ on: Bool) -> Data { Data([0x02, 0x07, 0x03, on ? 1 : 0]) }

    /// [0..1]=02 05, [2..5]=u32 with the goal in the upper 24 bits.
    public static func setGoal(_ rawPoints: Int) -> Data {
        var data = Data([0x02, 0x05])
        data.append(littleEndian: UInt32(rawPoints) << 8)
        return data
    }

    public static let listFiles = Data([0x05])
    /// [0]=01 get, [1..2]=handle, [3..6]=offset 0, [7..10]=length 0xFFFF.
    /// Waiting activity files are handles 0x0101 ... 0x0100 + count, and reading
    /// them erases nothing (layout from the official Misfit app 2.20.1).
    public static func getFile(_ handle: UInt16) -> Data {
        var data = Data([0x01])
        data.append(littleEndian: handle)
        data.append(littleEndian: UInt32(0))
        data.append(littleEndian: UInt32(0xffff))
        return data
    }

    /// [0]=03 erase, [1..2]=handle 0x0100. Reply `04 <u16 handle> <status>`.
    public static let eraseActivity = Data([0x03, 0x00, 0x01])
    /// Diagnostic log: get handle 0x0010, offset 0, length 2048.
    public static let getHardwareLog = Data(
        [0x01, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00])

    /// [0..1]=02 04, [2..5]=u32 UTC epoch seconds, [6..7]=u16 milliseconds,
    /// [8..9]=i16 offset from UTC in minutes, including daylight saving.
    public static func setTime(_ date: Date, timeZone: TimeZone) -> Data {
        let interval = date.timeIntervalSince1970
        let seconds = UInt32(interval)
        let millis = UInt16((interval - Double(seconds)) * 1000)
        var data = Data([0x02, 0x04])
        data.append(littleEndian: seconds)
        data.append(littleEndian: millis)
        data.append(littleEndian: Int16(timeZone.secondsFromGMT(for: date) / 60))
        return data
    }
}

public struct WatchTime: Equatable, Sendable {
    public let date: Date
    public let offsetMinutes: Int

    /// Reply: [0..1]=03 04, [2..5]=u32 seconds, [6..7]=u16 ms, [8..9]=i16 tz minutes.
    public init?(reply: Data) {
        let b = [UInt8](reply)
        guard b.count >= 10, b[0] == 0x03, b[1] == 0x04 else { return nil }
        date = Date(timeIntervalSince1970: Double(b.u32(2)) + Double(b.u16(6)) / 1000)
        offsetMinutes = Int(Int16(bitPattern: b.u16(8)))
    }
}

public extension Array where Element == UInt8 {
    func u16(_ at: Int) -> UInt16 { UInt16(self[at]) | UInt16(self[at + 1]) << 8 }
    func u32(_ at: Int) -> UInt32 { UInt32(u16(at)) | UInt32(u16(at + 2)) << 16 }
}

extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

/// Standard CRC-32 (as in zlib).
public func crc32<S: Sequence>(_ bytes: S) -> UInt32 where S.Element == UInt8 {
    var crc: UInt32 = 0xffff_ffff
    for byte in bytes {
        crc ^= UInt32(byte)
        for _ in 0..<8 { crc = (crc >> 1) ^ (0xedb8_8320 & (0 &- (crc & 1))) }
    }
    return ~crc
}
