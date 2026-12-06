import XCTest
@testable import ShineKit

final class HistoryTests: XCTestCase {
    private var folder: URL!
    private let calendar = Calendar.current

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func database(_ name: String = "h") throws -> ShineDatabase {
        try ShineDatabase(url: folder.appendingPathComponent("\(name).sqlite"))
    }

    private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(
            year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func day(_ d: Int, _ steps: Int, met: Bool) -> DayProgress {
        DayProgress(day: date(d, 0), steps: steps, points: 0, progress: met ? 1.2 : 0.5)
    }

    func testStreaksAndBests() {
        let days = [day(1, 100, met: true), day(2, 900, met: true), day(3, 200, met: true),
                    day(4, 50, met: false), day(6, 300, met: true), day(7, 400, met: true),
                    day(8, 10, met: false)]
        // Today is the 8th and not yet met: the streak up to yesterday still stands.
        let records = Records(days, today: date(8))
        XCTAssertEqual(records.streak, 2)
        XCTAssertEqual(records.longestStreak, 3)
        XCTAssertEqual(records.daysMet, 5)
        XCTAssertEqual(records.bestDay?.steps, 900)
        // A whole day later with nothing, it is over.
        XCTAssertEqual(Records(days, today: date(10)).streak, 0)
        XCTAssertEqual(Records([], today: date(1)).streak, 0)
    }

    func testPastDaysKeepTheirOwnGoal() throws {
        let db = try database()
        try db.merge([ActivityMinute(start: date(1), steps: 6000, points: 0),
                      ActivityMinute(start: date(5), steps: 6000, points: 0)], serial: "A")
        try db.setStepGoal(5000, serial: "A")
        try db.noteGoal(serial: "A", on: date(1))
        try db.setStepGoal(10000, serial: "A")
        try db.noteGoal(serial: "A", on: date(4))
        // setStepGoal also noted today (the real date), after both.
        XCTAssertEqual(try db.progress(serial: "A").map(\.met), [true, false])
    }

    func testSleepCanBeAddedMovedAndRemoved() throws {
        let db = try database()
        let start = date(1, 23), end = date(2, 7)
        try db.correct(Correction(subject: .sleep, start: start, end: end), serial: "A")
        var report = try DayReport.make(database: db, serial: "A", day: date(2))
        XCTAssertEqual(report.sleep.map(\.asleepMinutes), [480])
        XCTAssertEqual(report.sleep.first?.manual, true)
        XCTAssertTrue(try DayReport.make(database: db, serial: "A", day: date(1)).sleep.isEmpty)

        // Moving it leaves only the new span.
        try db.correct(Correction(subject: .sleep, start: date(2, 0), end: date(2, 6)),
                       serial: "A", replacing: DateInterval(start: start, end: end))
        report = try DayReport.make(database: db, serial: "A", day: date(2))
        XCTAssertEqual(report.sleep.map(\.asleepMinutes), [360])

        try db.correct(Correction(subject: .sleep, start: date(2, 0), end: date(2, 6),
                                  removed: true), serial: "A")
        XCTAssertTrue(try DayReport.make(database: db, serial: "A", day: date(2)).sleep.isEmpty)
        try db.undoCorrections(
            serial: "A", subject: .sleep,
            belongingTo: try XCTUnwrap(calendar.dateInterval(of: .day, for: date(2))))
        XCTAssertTrue(try db.corrections(serial: "A").isEmpty)
    }

    /// Moving a correction again, or off the old span, must not revive what it replaced.
    func testReplacedSessionStaysHidden() throws {
        let db = try database()
        let detected = DateInterval(start: date(1, 23), end: date(2, 7))
        try db.merge((0..<30).map {
            ActivityMinute(start: date(3, 9, $0), steps: 100, points: 30)
        }, serial: "A")
        let walk = try XCTUnwrap(
            try DayReport.make(database: db, serial: "A", day: date(3)).activities.first)
        var span = DateInterval(start: walk.start, end: walk.end)
        for next in [DateInterval(start: date(3, 9, 20), end: date(3, 10)),
                     DateInterval(start: date(3, 9, 45), end: date(3, 10))] {
            try db.correct(Correction(subject: .activity, start: next.start, end: next.end),
                           serial: "A", replacing: span)
            span = next
        }
        XCTAssertEqual(try DayReport.make(database: db, serial: "A", day: date(3)).activities
            .map(\.start), [date(3, 9, 45)])

        // Undo on one day leaves the night that belongs to the next.
        try db.correct(Correction(subject: .sleep, start: detected.start, end: detected.end),
                       serial: "A")
        let first = try XCTUnwrap(calendar.dateInterval(of: .day, for: date(1)))
        try db.undoCorrections(serial: "A", subject: .sleep, belongingTo: first)
        XCTAssertEqual(try DayReport.make(database: db, serial: "A", day: date(2)).sleep.count, 1)
    }

    func testActivityAcrossMidnightKeepsAllItsSteps() throws {
        let db = try database()
        try db.merge((0..<60).map {
            ActivityMinute(start: date(3, 23, 30) + Double($0 * 60), steps: 100, points: 20)
        }, serial: "A")
        try db.correct(Correction(subject: .activity, start: date(3, 23, 30), end: date(4, 0, 30),
                                  kind: .walk), serial: "A")
        XCTAssertEqual(try DayReport.make(database: db, serial: "A", day: date(3)).activities
            .map(\.steps), [6000])
        XCTAssertTrue(try DayReport.make(database: db, serial: "A", day: date(4)).activities.isEmpty)
    }

    /// An older backup must not bring back what was since deleted or replaced.
    func testOldBackupDoesNotUndoLaterEdits() throws {
        let db = try database()
        try db.save(DeviceRecord(serial: "A"))
        let meal = Meal(at: date(2), name: "Toast")
        try db.save(meal)
        let night = DateInterval(start: date(1, 23), end: date(2, 7))
        try db.correct(Correction(subject: .sleep, start: night.start, end: night.end), serial: "A")
        let old = folder.appendingPathComponent("old.shinebackup")
        try db.export(to: old)

        try db.deleteMeal(meal.id)
        try db.correct(Correction(subject: .sleep, start: date(2, 0), end: date(2, 6)),
                       serial: "A", replacing: night)
        try db.importBackup(from: old)
        XCTAssertTrue(try db.meals().isEmpty)
        XCTAssertEqual(try DayReport.make(database: db, serial: "A", day: date(2)).sleep
            .map(\.asleepMinutes), [360])
    }

    func testFirstGoalChangeLeavesThePastAlone() throws {
        let db = try database()
        try db.merge([ActivityMinute(start: date(1), steps: 6000, points: 0)], serial: "A")
        // A goal set before any history was kept.
        try db.setPreference("stepGoal:A", "5000")
        try db.setStepGoal(10000, serial: "A")
        XCTAssertEqual(try db.progress(serial: "A").map(\.met), [true])
    }

    func testRestoreKeepsGoalHistory() throws {
        let source = try database("source")
        var record = DeviceRecord(serial: "A")
        record.goalPoints = 2500
        try source.save(record)
        try source.merge([ActivityMinute(start: date(1), steps: 10, points: 0)], serial: "A")
        try source.setPreference("stepGoal:A", "5")
        try source.noteGoal(serial: "A", on: date(1))
        let backup = folder.appendingPathComponent("g.shinebackup")
        try source.export(to: backup)
        let target = try database("target")
        try target.importBackup(from: backup)
        XCTAssertEqual(try target.goals(serial: "A").goal(on: date(1)),
                       DailyGoal(unit: .steps, value: 5))
    }

    func testUnknownPointsGoalEndsTheStepGoal() throws {
        let db = try database()
        try db.setStepGoal(5000, serial: "A")
        try db.setStepGoal(nil, serial: "A")
        XCTAssertNil(try db.goal(serial: "A", on: Date()))
    }

    func testDeletingAHandMadeEntryLeavesNothingBehind() throws {
        let db = try database()
        let first = DateInterval(start: date(1, 23), end: date(2, 7))
        let moved = DateInterval(start: date(2, 13), end: date(2, 14))
        try db.correct(Correction(subject: .sleep, start: first.start, end: first.end), serial: "A")
        try db.correct(Correction(subject: .sleep, start: moved.start, end: moved.end),
                       serial: "A", replacing: first)
        XCTAssertEqual(try db.corrections(serial: "A").map(\.removed), [false])
        try db.correct(Correction(subject: .sleep, start: moved.start, end: moved.end,
                                  removed: true), serial: "A", replacing: moved)
        XCTAssertTrue(try db.corrections(serial: "A").isEmpty)
    }

    func testRepairLeavesTimesAfterAClockChangeAlone() throws {
        var file = Data([0x01, 0x01, 0x12, 0x00])
        file.append(littleEndian: UInt32(34))
        file.append(littleEndian: UInt32(1_357_000_000))
        file.append(contentsOf: [0, 0, 0, 0, 10, 3])
        file.append(contentsOf: [204, 0])
        file.append(littleEndian: UInt32(1_780_000_000))
        file.append(contentsOf: [0, 0, 0, 0, 10, 3])
        file.append(littleEndian: crc32(file))
        let parsed = try ActivityFile(data: file).repaired(by: 400_000_000)
        XCTAssertEqual(parsed.minutes.map { Int($0.start.timeIntervalSince1970) },
                       [1_757_000_000, 1_780_000_000])
    }

    /// A link that drops after the clock is set must not lose the correction.
    func testPendingDriftRepairsFilesDownloadedLater() throws {
        var file = Data([0x01, 0x01, 0x12, 0x00])
        file.append(littleEndian: UInt32(22))
        file.append(littleEndian: UInt32(1_357_000_000))
        file.append(contentsOf: [0, 0, 0, 0, 10, 3])
        file.append(littleEndian: crc32(file))
        let db = try database()
        try db.setPendingClockDrift(1_357_000_060 - Date().timeIntervalSince1970, serial: "A")
        try db.ingest(file, file: try ActivityFile(data: file), serial: "A")
        let stored = try XCTUnwrap(try db.history(serial: "A")?.first)
        XCTAssertLessThan(abs(stored.timeIntervalSinceNow), 300)
    }

    func testActivityCanBeRetaggedAndRemoved() throws {
        let db = try database()
        try db.merge((0..<30).map {
            ActivityMinute(start: date(3, 9, $0), steps: 100, points: 30)
        }, serial: "A")
        var found = try DayReport.make(database: db, serial: "A", day: date(3)).activities
        XCTAssertEqual(found.count, 1)
        let session = try XCTUnwrap(found.first)

        try db.correct(Correction(subject: .activity, start: session.start, end: session.end,
                                  kind: .cycle), serial: "A")
        found = try DayReport.make(database: db, serial: "A", day: date(3)).activities
        XCTAssertEqual(found.map(\.tag), [.cycle])
        XCTAssertEqual(found.first?.points, Int(0.375 * Double(session.steps)))

        try db.correct(Correction(subject: .activity, start: session.start, end: session.end,
                                  removed: true), serial: "A")
        XCTAssertTrue(try DayReport.make(database: db, serial: "A", day: date(3)).activities.isEmpty)
    }

    func testClockRepairOnlyAppliesAfterAReset() {
        let now = date(10)
        let resetTime = Date(timeIntervalSince1970: 1_357_000_000) // early 2013
        let drift = resetTime.addingTimeInterval(7200).timeIntervalSince(now)
        let offset = ClockRepair.offset(fileStart: resetTime, drift: drift, now: now)
        XCTAssertEqual(offset.map { resetTime + $0 }, now - 7200)
        XCTAssertNil(ClockRepair.offset(fileStart: now - 3600, drift: drift, now: now))
        XCTAssertNil(ClockRepair.offset(fileStart: resetTime, drift: 3, now: now))
        // Older than the reset the tracker is now counting from: would land in the future.
        XCTAssertNil(ClockRepair.offset(fileStart: resetTime + 86400, drift: drift, now: now))
    }

    func testRepairedTimesSurviveRebuildAndImport() throws {
        var file = Data([0x01, 0x01, 0x12, 0x00])
        file.append(littleEndian: UInt32(22))
        file.append(littleEndian: UInt32(1_357_000_000))
        file.append(contentsOf: [0, 0, 0, 0, 10, 3])
        file.append(littleEndian: crc32(file))
        let source = try database("source")
        try source.save(DeviceRecord(serial: "A"))
        try source.saveRawFile(file, serial: "A")
        try source.setClockOffset(400_000_000, for: file, serial: "A")
        try source.correct(Correction(subject: .sleep, start: date(1, 23), end: date(2, 7)),
                           serial: "A")
        let backup = folder.appendingPathComponent("b.shinebackup")
        try source.export(to: backup)

        let target = try database("target")
        try target.importBackup(from: backup)
        XCTAssertEqual(try target.history(serial: "A")?.first.timeIntervalSince1970,
                       Double((1_757_000_000 / 60) * 60))
        XCTAssertEqual(try target.corrections(serial: "A").count, 1)
    }
}

final class AlertTests: XCTestCase {
    func testEachAlertOnceADayAndOnlyWhenAsked() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = try ShineDatabase(url: folder.appendingPathComponent("a.sqlite"))
        let noon = Calendar.current.date(
            from: DateComponents(year: 2026, month: 6, day: 3, hour: 12))!
        var record = DeviceRecord(serial: "A")
        record.battery = 9
        try db.save(record)
        try db.setStepGoal(500, serial: "A")
        try db.merge([ActivityMinute(start: noon - 600, steps: 600, points: 0)], serial: "A")

        XCTAssertTrue(try Alerts.due(database: db, record: record, now: noon).isEmpty)
        try db.setAlertsEnabled(true)
        XCTAssertEqual(try Alerts.due(database: db, record: record, now: noon).map(\.kind),
                       [.goal, .battery])
        XCTAssertTrue(try Alerts.due(database: db, record: record, now: noon + 60).isEmpty)
        XCTAssertEqual(try Alerts.due(database: db, record: record, now: noon + 86400).map(\.kind),
                       [.battery])
    }
}
