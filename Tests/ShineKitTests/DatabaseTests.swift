import XCTest
@testable import ShineKit

final class DatabaseTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    func testDeviceRoundTripAndForgetKeepsActivity() throws {
        let url = folder.appendingPathComponent("test.sqlite")
        var device = DeviceRecord(serial: "SERIAL0001")
        device.battery = 61
        device.lastSeen = Date(timeIntervalSince1970: 1_000_000)

        let db = try ShineDatabase(url: url)
        try db.save(device)
        device.nickname = "Renamed"
        try db.save(device)
        XCTAssertEqual(try ShineDatabase(url: url).devices(), [device])

        let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let minute = ActivityMinute(start: noon, steps: 10, points: 1)
        // Two files that each end in their own CRC must still be told apart.
        func withCRC(_ body: [UInt8]) -> Data {
            var data = Data(body)
            data.append(littleEndian: crc32(body))
            return data
        }
        let raw = withCRC([1, 2, 3])
        let other = withCRC([4, 5, 6])
        XCTAssertFalse(try db.hasRawFile(raw, serial: device.serial))
        try db.saveRawFile(raw, serial: device.serial)
        XCTAssertTrue(try db.hasRawFile(raw, serial: device.serial))
        XCTAssertFalse(try db.hasRawFile(other, serial: device.serial))
        try db.merge([minute], serial: device.serial)
        try db.merge([minute], serial: device.serial)
        for period in Period.allCases {
            let interval = period.interval(containing: noon)
            let buckets = try db.steps(serial: device.serial, in: interval, by: period.bucket)
            XCTAssertEqual(buckets.map(\.steps), [10], period.rawValue)
            XCTAssertEqual(
                buckets.first?.start,
                Calendar.current.dateInterval(of: period.bucket, for: noon)?.start, period.rawValue)
        }
        XCTAssertEqual(try db.dataTime(serial: device.serial, before: noon + 60), noon)
        XCTAssertNil(try db.dataTime(serial: device.serial, before: noon))
        XCTAssertEqual(try db.dataTime(serial: device.serial, from: noon), noon)
        XCTAssertNil(try db.dataTime(serial: device.serial, from: noon + 60))
        XCTAssertEqual(try db.history(serial: device.serial),
                       HistorySummary(first: noon, last: noon, days: 1, steps: 10))
        XCTAssertNil(try db.history(serial: "NOBODY"))
        try db.forget(serial: device.serial)
        XCTAssertEqual(try db.devices(), [])
    }

    func testSettingChangedDuringSyncStaysPending() throws {
        let db = try ShineDatabase(url: folder.appendingPathComponent("settings.sqlite"))
        let before = try db.settings(serial: "A")
        var choice = before
        choice.goal = 1600
        try db.choose(choice, serial: "A")

        // A sync that began before the choice must not overwrite it.
        var old = WatchSettings()
        old.goal = 1000
        try db.confirm(before, held: old, serial: "A")
        XCTAssertEqual(try db.settings(serial: "A").goal, 1600)
        XCTAssertTrue(try db.settings(serial: "A").pending)

        let wanted = try db.settings(serial: "A")
        try db.confirm(wanted, held: choice, serial: "A")
        XCTAssertFalse(try db.settings(serial: "A").pending)
    }
}
