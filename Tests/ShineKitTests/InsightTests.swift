import XCTest
@testable import ShineKit

final class InsightTests: XCTestCase {
    private var folder: URL!
    private let noon = Calendar.current.date(
        from: DateComponents(year: 2026, month: 6, day: 3, hour: 12))!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func database() throws -> ShineDatabase {
        try ShineDatabase(url: folder.appendingPathComponent("i.sqlite"))
    }

    func testOnlyTheOriginalShineIsTrustedWithErase() {
        XCTAssertTrue(DeviceSupport.isTested(serial: "SH00000TST"))
        XCTAssertFalse(DeviceSupport.isTested(serial: "S200000TST"))
        XCTAssertFalse(DeviceSupport.isTested(serial: "F000000TST"))
    }

    func testIntensityBands() {
        XCTAssertEqual([249, 250, 749, 750].map { Intensity(points: $0, goal: 2500) },
                       [.light, .moderate, .moderate, .intense])
        XCTAssertEqual([400, 401, 1199, 1200].map { Intensity(points: $0, goal: 4000) },
                       [.light, .moderate, .moderate, .intense])
    }

    func testRemaining() {
        let goal = DailyGoal(unit: .points, value: 2500) // 1000 shown
        XCTAssertEqual(Remaining(goal: goal, steps: 0, points: 1000),
                       .points(walk: 60, run: 27, swim: 20))
        XCTAssertNil(Remaining(goal: goal, steps: 0, points: 2500))
        XCTAssertEqual(Remaining(goal: DailyGoal(unit: .steps, value: 8000), steps: 5000, points: 0),
                       .steps(3000, walkMinutes: 30))
    }

    func testBatteryForecast() {
        func reading(_ day: Double, _ percent: Int) -> BatteryReading {
            BatteryReading(at: noon + day * 86400, percent: percent)
        }
        XCTAssertNil(BatteryForecast.daysLeft([reading(0, 80), reading(3, 70)]))
        XCTAssertEqual(BatteryForecast.daysLeft([reading(0, 80), reading(10, 70)]), 70)
        // A new cell starts the trend afresh.
        XCTAssertNil(BatteryForecast.daysLeft(
            [reading(0, 40), reading(10, 20), reading(11, 100), reading(12, 99)]))
    }

    func testBatteryKeepsOneReadingADay() throws {
        let db = try database()
        try db.noteBattery(70, serial: "A", at: noon)
        try db.noteBattery(69, serial: "A", at: noon + 60)
        XCTAssertEqual(try db.batteryReadings(serial: "A").map(\.percent), [69])
    }

    func testWeightFollowsTheDayAndTheProfile() throws {
        let db = try database()
        try db.save(Profile(sex: .female, birthYear: 1990, heightCm: 170, weightKg: 70))
        try db.merge([ActivityMinute(start: noon, steps: 100, points: 20)], serial: "A")
        let before = try DayReport.make(database: db, serial: "A", day: noon, now: noon + 864000)
        let first = WeighIn(at: noon - 3600, kg: 60)
        try db.save(first)
        try db.save(WeighIn(at: noon + 5 * 86400, kg: 90))
        // The log never overwrites the measurements it is added to.
        XCTAssertEqual(try db.profile()?.weightKg, 70)
        XCTAssertEqual(try db.weight(asOf: noon - 86400), 70)
        let after = try DayReport.make(database: db, serial: "A", day: noon, now: noon + 864000)
        XCTAssertLessThan(try XCTUnwrap(after.calories), try XCTUnwrap(before.calories))
        XCTAssertEqual(try db.weight(asOf: noon + 86400), 60)
        try db.deleteWeighIn(first.id)
        XCTAssertEqual(try db.weighIns().count, 1)
        // A weight typed into the measurements joins the log.
        try db.update(Profile(sex: .female, birthYear: 1990, heightCm: 171, weightKg: 80),
                      at: noon + 6 * 86400)
        XCTAssertEqual(try db.weighIns().map(\.kg), [90, 80])
        XCTAssertEqual(try db.profile()?.heightCm, 171)
    }

    func testTimelineTellsTheDayInOrder() throws {
        let db = try database()
        try db.save(DeviceRecord(serial: "A"))
        try db.setStepGoal(1000, serial: "A")
        for day in 0..<3 {
            let start = noon - Double(2 - day) * 86400
            try db.merge((0..<20).map {
                ActivityMinute(start: start + Double($0 * 60), steps: 100, points: 30)
            }, serial: "A")
        }
        try db.save(Meal(at: noon - 3600, name: "Toast"))
        let report = try DayReport.make(database: db, serial: "A", day: noon)
        let events = try Timeline.events(database: db, serial: "A", day: noon, report: report)
        XCTAssertEqual(events.map { event -> String in
            switch event.kind {
            case .ate: return "ate"
            case .activity: return "activity"
            case .goalReached: return "goal"
            case .streak(let n): return "streak \(n)"
            default: return "other"
            }
        }, ["ate", "activity", "goal", "streak 3"])
        XCTAssertEqual(events[2].at, noon + 9 * 60)
    }

    func testJournalTravelsWithBackups() throws {
        let source = try database()
        try source.save(DeviceRecord(serial: "A"))
        try source.save(WeighIn(at: noon, kg: 60))
        try source.save(Meal(at: noon, name: "Toast"))
        try source.noteBattery(50, serial: "A", at: noon)
        let backup = folder.appendingPathComponent("b.shinebackup")
        try source.export(to: backup)
        let target = try ShineDatabase(url: folder.appendingPathComponent("t.sqlite"))
        try target.importBackup(from: backup)
        try target.importBackup(from: backup)
        XCTAssertEqual(try target.weighIns().count, 1)
        XCTAssertEqual(try target.meals().map(\.name), ["Toast"])
        XCTAssertEqual(try target.batteryReadings(serial: "A").count, 1)
    }
}

final class PatternTests: XCTestCase {
    private var folder: URL!
    private let calendar = Calendar.current
    private let noon = Calendar.current.date(
        from: DateComponents(year: 2026, month: 6, day: 20, hour: 12))!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testUsualStepsByThisTime() throws {
        let db = try ShineDatabase(url: folder.appendingPathComponent("p.sqlite"))
        for back in 1...4 {
            try db.merge([ActivityMinute(start: noon - Double(back) * 86400 - 3600,
                                         steps: 1000, points: 0)], serial: "A")
        }
        XCTAssertNil(try Patterns.usualSteps(database: db, serial: "A", by: noon))
        try db.merge([ActivityMinute(start: noon - 5 * 86400 - 3600, steps: 2000, points: 0),
                      ActivityMinute(start: noon - 5 * 86400 + 3600, steps: 9000, points: 0)],
                     serial: "A")
        XCTAssertEqual(try Patterns.usualSteps(database: db, serial: "A", by: noon), 1200)
    }

    func testBedtimesStraddlingMidnight() {
        func night(_ day: Int, _ hour: Int, _ minute: Int) -> SleepSession {
            let start = calendar.date(
                from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
            return SleepSession(start: start, end: start + 8 * 3600, lightMinutes: 480,
                                deepMinutes: 0, quality: 50)
        }
        let usual = Patterns.bedtimes([night(1, 23, 40), night(3, 0, 20), night(3, 23, 59)])
        XCTAssertEqual(usual?.bed, 23 * 60 + 59)
        XCTAssertEqual(usual?.wake, 7 * 60 + 59)
    }

    func testDailyBackupIsOncePerDayAndPruned() throws {
        let db = try ShineDatabase(url: folder.appendingPathComponent("b.sqlite"))
        let backups = folder.appendingPathComponent("backups")
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        try Data().write(to: backups.appendingPathComponent("mine.shinebackup"))
        for day in 0..<17 {
            XCTAssertNotNil(try AutoBackup.run(db, in: backups, now: noon + Double(day) * 86400))
        }
        XCTAssertNil(try AutoBackup.run(db, in: backups, now: noon + 16 * 86400 + 60))
        let names = try FileManager.default.contentsOfDirectory(atPath: backups.path)
        XCTAssertEqual(names.count, 15)
        XCTAssertTrue(names.contains("mine.shinebackup"))
    }
}

final class HeatCalendarTests: XCTestCase {
    func testWeeksAreShadedByGoal() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        func date(_ day: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: 12))!
        }
        let days = [(1, 100, 0.2), (2, 900, 0.9), (3, 1000, 1.0), (4, 2000, 2.0)].map {
            DayProgress(day: date($0.0), steps: $0.1, points: 0, progress: $0.2)
        }
        let grid = HeatCalendar(days, ending: date(4), count: 3, today: date(4), calendar: calendar)
        XCTAssertEqual(grid.weeks.count, 3)
        XCTAssertTrue(grid.weeks.allSatisfy { $0.count == 7 })
        XCTAssertEqual(grid.weeks[2].map(\.level), [1, 2, 3, 4, 0, 0, 0])
        XCTAssertEqual(grid.weeks[2].map(\.isFuture), [false, false, false, false, true, true, true])
        let ungoaled = DayProgress(day: date(1), steps: 500, points: 0, progress: nil)
        XCTAssertEqual(HeatCalendar.level(ungoaled, best: 500), 4)
    }
}
