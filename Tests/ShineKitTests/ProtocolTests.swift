import XCTest
@testable import ShineKit

final class ProtocolTests: XCTestCase {
    func testCRC32CheckValue() {
        XCTAssertEqual(crc32(Array("123456789".utf8)), 0xcbf4_3926)
    }

    func testSetTimeLayout() {
        let data = ShineCommand.setTime(
            Date(timeIntervalSince1970: 0x0102_0304 + 0.5),
            timeZone: TimeZone(secondsFromGMT: -3600)!)
        XCTAssertEqual([UInt8](data), [0x02, 0x04, 0x04, 0x03, 0x02, 0x01, 0xf4, 0x01, 0xc4, 0xff])
    }

    func testGetFileLayout() {
        XCTAssertEqual([UInt8](ShineCommand.getFile(0x0102)),
                       [0x01, 0x02, 0x01, 0, 0, 0, 0, 0xff, 0xff, 0, 0])
    }

    func testSettingLayouts() {
        // The tracker answered `03 05 00 c4 09 00` for its default goal of 2500.
        XCTAssertEqual([UInt8](ShineCommand.setGoal(WatchSettings.rawGoal(1000))),
                       [0x02, 0x05, 0x00, 0xc4, 0x09, 0x00])
        XCTAssertEqual([UInt8](ShineCommand.setTripleTap(true)), [0x02, 0x07, 0x03, 0x01])
    }

    func testTimeReply() {
        let time = WatchTime(reply: Data([0x03, 0x04, 0x04, 0x03, 0x02, 0x01, 0xf4, 0x01, 0x3c, 0x00]))
        XCTAssertEqual(time?.date.timeIntervalSince1970, 0x0102_0304 + 0.5)
        XCTAssertEqual(time?.offsetMinutes, 60)
        XCTAssertNil(WatchTime(reply: Data([0x03, 0x04])))
    }

    private func file(records: [UInt8]) -> Data {
        var data = Data([0x00, 0x01, 0x12, 0x00])
        data.append(littleEndian: UInt32(16 + records.count + 4))
        data.append(littleEndian: UInt32(1_000_000))
        data.append(contentsOf: [0, 0, 0, 0] + records)
        data.append(littleEndian: crc32(data))
        return data
    }

    func testActivityRecords() throws {
        let parsed = try ActivityFile(data: file(records: [
            10, 3,                  // minute: 10 steps, 3 points
            200, 2,                 // two-minute gap
            0x05, 0x02,             // odd first byte in format 0x12
            220, 0, 0x2c, 0x01, 40, 0,  // wide minute: 300 steps, 40 points
        ]))
        XCTAssertEqual(parsed.minutes.map(\.steps), [10, 4, 300])
        XCTAssertEqual(parsed.minutes.map(\.points), [3, 2, 40])
        XCTAssertEqual(parsed.minutes.map(\.variance), [10000, 0, 10000])

        let tapped = try ActivityFile(data: file(records: [215, 1, 0x03, 0x2a, 0x15, 0xc9]))
        XCTAssertEqual(tapped.minutes.map(\.variance), [10, 114])
        XCTAssertEqual(tapped.minutes.map(\.tripleTap), [true, false])
        XCTAssertEqual(parsed.minutes.map { Int($0.start.timeIntervalSince1970) },
                       [1_000_000, 1_000_180, 1_000_240])
    }

    func testRejectsCorruptFile() {
        var data = file(records: [10, 3])
        data[16] = 11
        XCTAssertThrowsError(try ActivityFile(data: data)) {
            XCTAssertEqual($0 as? ActivityFile.Failure, .badCRC)
        }
    }

    func testSerialFromAdvertisement() {
        let data = Data([0xdf, 0x00] + Array("SH00000TST".utf8))
        XCTAssertEqual(Sighting.serial(fromManufacturerData: data), "SH00000TST")
        XCTAssertTrue(Sighting.looksLikeShine("S21AZ00000"))
        XCTAssertFalse(Sighting.looksLikeShine("AB12345678"))
        // A second Shine 1 starts with other bytes.
        let other = Data([0xbe, 0x00] + Array("SH00000TST".utf8))
        XCTAssertEqual(Sighting.serial(fromManufacturerData: other), "SH00000TST")
    }
}
