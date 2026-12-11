import SQLite3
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

    /// A file kept only as bytes means the tracker's copy is the only readable one.
    func testUnreadableFileBlocksErasing() throws {
        let db = try ShineDatabase(url: folder.appendingPathComponent("test.sqlite"))
        var good = Data([0x01, 0x01, 0x12, 0x00])
        good.append(littleEndian: UInt32(22))
        good.append(littleEndian: UInt32(1_500_000_000))
        good.append(contentsOf: [0, 0, 0, 0, 10, 3])
        good.append(littleEndian: crc32(good))
        try db.ingest(good, file: try ActivityFile(data: good), serial: "S2")
        XCTAssertTrue(try db.allFilesReadable(serial: "S2"))

        var odd = Data([0x01, 0x01, 0x14, 0x00])
        odd.append(littleEndian: UInt32(22))
        odd.append(contentsOf: [UInt8](repeating: 0, count: 10))
        odd.append(littleEndian: crc32(odd))
        try db.ingest(odd, file: nil, serial: "S2")
        XCTAssertFalse(try db.allFilesReadable(serial: "S2"))
        XCTAssertTrue(try db.allFilesReadable(serial: "SH"))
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

    func testSplitMinuteAddsUpAndRedownloadDoesNot() throws {
        let db = try ShineDatabase(url: folder.appendingPathComponent("split.sqlite"))
        let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let first = ActivityMinute(start: noon + 55.9, steps: 3, points: 1)
        let rest = ActivityMinute(start: noon + 55.7, steps: 4, points: 1)
        try db.merge([first], serial: "A")
        try db.merge([rest], serial: "A")
        try db.merge([first], serial: "A")
        XCTAssertEqual(try db.history(serial: "A")?.steps, 7)
    }

    func testBackupExportAndImport() throws {
        var file = Data([0x01, 0x01, 0x12, 0x00])
        file.append(littleEndian: UInt32(22))
        file.append(littleEndian: UInt32(1_000_000))
        file.append(contentsOf: [0, 0, 0, 0, 10, 3])
        file.append(littleEndian: crc32(file))

        let source = try ShineDatabase(url: folder.appendingPathComponent("source.sqlite"))
        try source.save(DeviceRecord(serial: "A"))
        try source.saveRawFile(file, serial: "A")
        try source.setPeripheralID(UUID(), serial: "A")
        try source.save(Profile(sex: .male, birthYear: 1990, heightCm: 175, weightKg: 70))
        let backup = folder.appendingPathComponent("backup.shine")
        try source.export(to: backup)
        try source.export(to: backup) // replacing is allowed

        let target = try ShineDatabase(url: folder.appendingPathComponent("target.sqlite"))
        XCTAssertEqual(try target.importBackup(from: backup),
                       ImportSummary(newDevices: 1, newFiles: 1))
        XCTAssertEqual(try target.history(serial: "A")?.steps, 10)
        XCTAssertNotNil(try target.profile())
        XCTAssertNil(try target.peripheralID(serial: "A"))
        XCTAssertEqual(try target.importBackup(from: backup),
                       ImportSummary(newDevices: 0, newFiles: 0))
        XCTAssertEqual(try target.history(serial: "A")?.steps, 10)

        // An import never renames what is already here.
        var renamed = try XCTUnwrap(try target.devices().first)
        renamed.nickname = "Mine"
        try target.save(renamed)
        try target.importBackup(from: backup)
        XCTAssertEqual(try target.devices().map(\.nickname), ["Mine"])

        let junk = folder.appendingPathComponent("junk.shine")
        try Data("not a database".utf8).write(to: junk)
        XCTAssertThrowsError(try target.importBackup(from: junk))
    }

    func testMovementInBedIsNotCountedAsSteps() throws {
        let db = try ShineDatabase(url: folder.appendingPathComponent("bed.sqlite"))
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -3, to: calendar.startOfDay(for: Date()))!
            + 22 * 3600
        // An hour up, seven hours' sleep, then up again.
        var minutes: [ActivityMinute] = (0..<600).map { i in
            let up = i < 60 || i >= 540
            return ActivityMinute(
                start: start + Double(i * 60), steps: up ? 20 : 0, points: up ? 5 : 0,
                variance: up ? 10000 : (i % 45 < 2 ? 120 : 6 + i % 9))
        }
        // Rolling over, then a trip to the bathroom.
        minutes[240].steps = 4
        for i in 300..<303 { minutes[i].steps = 12 }
        try db.merge(minutes, serial: "A")
        try db.refreshAsleep()
        let expected = 120 * 20 + 36
        XCTAssertEqual(try db.dailyTotals(serial: "A").reduce(0) { $0 + $1.steps }, expected)
        XCTAssertEqual(try db.history(serial: "A")?.steps, expected)
        // The recording itself is untouched.
        let raw = try db.minutes(
            serial: "A", in: DateInterval(start: start - 3600, end: start + 86400))
        XCTAssertEqual(raw.reduce(0) { $0 + $1.steps }, expected + 4)
    }

    func testStepGoal() throws {
        let db = try ShineDatabase(url: folder.appendingPathComponent("goal.sqlite"))
        XCTAssertNil(try db.stepGoal(serial: "A"))
        try db.setStepGoal(8000, serial: "A")
        XCTAssertEqual(try db.stepGoal(serial: "A"), 8000)
        try db.setStepGoal(nil, serial: "A")
        XCTAssertNil(try db.stepGoal(serial: "A"))
    }

    func testCSVExport() throws {
        let db = try ShineDatabase(url: folder.appendingPathComponent("csv.sqlite"))
        try db.merge([
            ActivityMinute(start: Date(timeIntervalSince1970: 600), steps: 5, points: 2,
                           tripleTap: true),
            ActivityMinute(start: Date(timeIntervalSince1970: 660), steps: 0, points: 0),
        ], serial: "A")
        let lines = try db.csv(serial: "A").split(separator: "\n")
        XCTAssertEqual(lines.first, "time,steps,raw_points,triple_tap")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines.last?.hasSuffix(",5,2,1") == true)
    }

    func testRebuildsActivityFromRawFiles() throws {
        let url = folder.appendingPathComponent("migrate.sqlite")
        var file = Data([0x01, 0x01, 0x12, 0x00])
        file.append(littleEndian: UInt32(22))
        file.append(littleEndian: UInt32(1_000_000))
        file.append(contentsOf: [0, 0, 0, 0, 10, 3])
        file.append(littleEndian: crc32(file))
        try ShineDatabase(url: url).saveRawFile(file, serial: "A")

        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(handle, "PRAGMA user_version = 1", nil, nil, nil), SQLITE_OK)
        sqlite3_close(handle)

        XCTAssertEqual(try ShineDatabase(url: url).history(serial: "A")?.steps, 10)
    }
}
