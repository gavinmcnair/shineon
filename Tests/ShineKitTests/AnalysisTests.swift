import XCTest
@testable import ShineKit

/// Vectors derived by hand from the official app's code.
final class AnalysisTests: XCTestCase {
    func testCaloriesForAFullDay() {
        let profile = Profile(sex: .male, birthYear: 1996, heightCm: 175, weightKg: 70)
        XCTAssertEqual(profile.restingEnergy(age: 30), 1648.75, accuracy: 0.001)
        XCTAssertEqual(profile.calories(rawPoints: 2500, hours: 24, age: 30), 2500.34, accuracy: 0.1)
    }

    func testDistance() {
        let profile = Profile(sex: .male, birthYear: 1996, heightCm: 70 * 2.54, weightKg: 70)
        XCTAssertEqual(profile.distanceKm(stepsPerMinute: Array(repeating: 100, count: 10)),
                       0.40878 * 1.609344, accuracy: 0.0001)
        XCTAssertEqual(profile.distanceKm(stepsPerMinute: [160]),
                       0.10960 * 1.609344, accuracy: 0.0001)
    }

    private func walk(minutes: Int, tapAt: Int? = nil) -> [Minute] {
        let points = [0] + Array(repeating: 20, count: minutes) + [0]
        return points.enumerated().map { i, p in
            Minute(start: Date(timeIntervalSince1970: Double(i * 60)), steps: p > 0 ? 80 : 0,
                   points: p, tripleTap: i == tapAt)
        }
    }

    func testActivityDetectionAndTagging() throws {
        let auto = ActivityDetector.sessions(walk(minutes: 7), tapMeans: .cycle)
        XCTAssertEqual(auto.map(\.points), [140])
        XCTAssertEqual(auto.map(\.steps), [560])
        XCTAssertEqual(auto.first?.duration, 420)
        XCTAssertNil(auto.first?.tag)
        XCTAssertFalse(try XCTUnwrap(auto.first).isShortWalk)
        // Below a full activity, but a short walk.
        let short = ActivityDetector.sessions(walk(minutes: 6), tapMeans: .run)
        XCTAssertEqual(short.map(\.points), [120])
        XCTAssertEqual(short.first?.isShortWalk, true)
        XCTAssertEqual(ActivityDetector.sessions(walk(minutes: 4), tapMeans: .run).count, 1)
        // Too few points to count at all.
        XCTAssertEqual(ActivityDetector.sessions(walk(minutes: 3), tapMeans: .run), [])

        let cycled = ActivityDetector.sessions(walk(minutes: 7, tapAt: 3), tapMeans: .cycle)
        XCTAssertEqual(cycled.map(\.points), [210])
        XCTAssertEqual(cycled.first?.tag, .cycle)
    }

    private func night(restlessEvery: Int) -> [Minute] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let start = calendar.date(
            from: DateComponents(year: 2026, month: 6, day: 1, hour: 22))!
        return (0..<600).map { i in
            let up = i < 60 || i >= 480
            let stirring = !up && i % restlessEvery == 99 % restlessEvery && i >= 99
            return Minute(start: start + Double(i * 60), steps: up ? 30 : 0, points: up ? 10 : 0,
                          variance: up || stirring ? 10000 : 10)
        }
    }

    /// A trip to the toilet in the night, with few steps, is time awake within the
    /// night, not the end of it.
    func testShortWalkInTheNightDoesNotEndTheSleep() throws {
        var minutes = night(restlessEvery: 45)
        let plain = try XCTUnwrap(SleepDetector.sessions(minutes).first)
        for i in 250..<290 {
            minutes[i].variance = 10000
            minutes[i].steps = i < 252 ? 20 : 1
        }
        let found = SleepDetector.sessions(minutes)
        XCTAssertEqual(found.count, 1)
        let night = try XCTUnwrap(found.first)
        XCTAssertEqual(night.end, plain.end)
        XCTAssertLessThan(night.asleepMinutes, plain.asleepMinutes - 30)
        // A long walk ends it, as before.
        for i in 250..<290 { minutes[i].steps = 12 }
        XCTAssertNotEqual(SleepDetector.sessions(minutes).first?.end, plain.end)
    }

    /// Lying in bed before sleep is rest, but only half of it counts, and never as deep.
    func testShortRestfulStretchCountsForHalf() throws {
        var minutes = night(restlessEvery: 45)
        // Two spells awake, 50 minutes apart.
        for i in Array(300..<320) + Array(370..<390) {
            minutes[i].variance = 10000
            minutes[i].steps = 1
        }
        let night = try XCTUnwrap(SleepDetector.sessions(minutes).first)
        let first = Int(minutes[322].start.timeIntervalSince(night.start) / 60)
        XCTAssertFalse(night.stages[first..<(first + 46)].contains(.deep))
        let counted = night.stages.filter { $0 != .awake }.count
        XCTAssertLessThan(night.asleepMinutes, counted - 20)
    }

    func testClickingABarOpensItsDayOrMonth() throws {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12))!
        let afternoon = now - 86400 + 3600
        let day = try XCTUnwrap(Period.week.drillDown(afternoon, now: now))
        XCTAssertEqual(day.period, .day)
        XCTAssertEqual(day.start, calendar.startOfDay(for: afternoon))
        XCTAssertEqual(Period.year.drillDown(afternoon, now: now)?.period, .month)
        XCTAssertNil(Period.month.drillDown(now + 86400 * 2, now: now))
        XCTAssertNil(Period.day.drillDown(afternoon, now: now))
    }

    /// Quiet time in the evening is not sleep when getting into bed follows it.
    func testNightStartsWhenTheWearerSettles() throws {
        var minutes = night(restlessEvery: 45)
        for i in 100..<130 { minutes[i].variance = 400 } // 23:40, into bed
        let found = try XCTUnwrap(SleepDetector.sessions(minutes).first)
        XCTAssertGreaterThanOrEqual(found.start, minutes[130].start)
        XCTAssertLessThan(found.start, minutes[145].start)
    }

    func testMorningWalkEndsTheNight() throws {
        var minutes = night(restlessEvery: 45)
        // Up at 06:00, then still again.
        for i in 480..<495 { minutes[i].steps = 12 }
        for i in 495..<600 {
            minutes[i] = Minute(start: minutes[i].start, steps: 0, points: 0, variance: 15)
        }
        let found = try XCTUnwrap(SleepDetector.sessions(minutes).first)
        XCTAssertLessThanOrEqual(found.end, minutes[480].start)
    }

    func testTrackerLyingOnItsOwnIsNotWorn() {
        var minutes = night(restlessEvery: 45)
        for i in 100..<200 { minutes[i].variance = i % 30 == 0 ? 3 : 2 }
        let off = Wear.unworn(minutes)
        XCTAssertEqual(off, [DateInterval(start: minutes[100].start, end: minutes[200].start)])
        // A still sleeper reads mostly 3, and a short flat spell proves nothing.
        for i in 100..<200 { minutes[i].variance = i % 3 == 0 ? 2 : 3 }
        for i in 250..<280 { minutes[i].variance = 2 }
        XCTAssertEqual(Wear.unworn(minutes), [])
    }

    /// With triple taps meaning sleep, a tap in the evening is bedtime and one in the
    /// morning is waking.
    func testTripleTapsMarkBedtimeAndWaking() throws {
        var minutes = night(restlessEvery: 45)
        let plain = try XCTUnwrap(SleepDetector.sessions(minutes).first)
        minutes[100].tripleTap = true // 23:40
        minutes[440].tripleTap = true // 05:20
        let found = TapSleep.apply(
            to: SleepDetector.sessions(minutes), minutes: minutes)
        let night = try XCTUnwrap(found.first)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(night.start, minutes[100].start)
        XCTAssertEqual(night.end, minutes[440].start)
        XCTAssertFalse(night.manual)
        XCTAssertLessThan(night.start, plain.end)
    }

    func testMorningTapEndsADetectedNightAndNoTapsChangeNothing() throws {
        var minutes = night(restlessEvery: 45)
        let plain = SleepDetector.sessions(minutes)
        XCTAssertEqual(TapSleep.apply(to: plain, minutes: minutes), plain)
        minutes[430].tripleTap = true // 05:10, before the detected end
        let found = TapSleep.apply(to: plain, minutes: minutes)
        XCTAssertEqual(found.first?.start, plain.first?.start)
        XCTAssertEqual(found.first?.end, minutes[430].start)
    }

    func testBedtimeTapWithoutAWakeTapKeepsTheDetectedEnd() throws {
        var minutes = night(restlessEvery: 45)
        let plain = try XCTUnwrap(SleepDetector.sessions(minutes).first)
        minutes[120].tripleTap = true
        let found = try XCTUnwrap(
            TapSleep.apply(to: SleepDetector.sessions(minutes), minutes: minutes).first)
        XCTAssertEqual(found.start, minutes[120].start)
        XCTAssertEqual(found.end, plain.end)
    }

    /// A tap among over 200 steps in 20 minutes tags exercise; it is not a bedtime.
    func testTapBeforeExerciseIsNotAboutSleep() throws {
        var minutes = night(restlessEvery: 45)
        // Hard exercise from 22:05 to 22:45, in the evening, with a tap just before.
        for i in 5..<45 { minutes[i].steps = 160; minutes[i].points = 50 }
        minutes[2].tripleTap = true
        let found = TapSleep.resolve(SleepDetector.sessions(minutes), minutes: minutes)
        XCTAssertTrue(found.used.isEmpty)
    }

    func testDayReportCombinesStoredMinutes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = try ShineDatabase(url: folder.appendingPathComponent("report.sqlite"))
        let noon = Calendar.current.startOfDay(for: Date()) - 86400 + 12 * 3600
        let minutes = walk(minutes: 7).enumerated().map { i, m in
            ActivityMinute(start: noon + Double(i * 60), steps: m.steps, points: m.points)
        }
        try db.merge(minutes, serial: "A")
        XCTAssertNil(try DayReport.make(database: db, serial: "A", day: noon).calories)

        try db.save(Profile(sex: .male, birthYear: 1990, heightCm: 175, weightKg: 70))
        let report = try DayReport.make(database: db, serial: "A", day: noon)
        XCTAssertEqual(report.activities.map(\.steps), [560])
        XCTAssertGreaterThan(report.distanceKm ?? 0, 0.3)
        XCTAssertGreaterThan(report.calories ?? 0, 1600)
        XCTAssertEqual(report.sleep, [])
    }

    func testUnits() throws {
        let height = Convert.feetAndInches(cm: 182.88)
        XCTAssertEqual(height.feet, 6)
        XCTAssertEqual(height.inches, 0)
        // Rounding must carry into feet, never show twelve inches.
        XCTAssertEqual(Convert.feetAndInches(cm: 182.87).feet, 6)
        XCTAssertEqual(Convert.cm(feet: 5, inches: 10), 177.8, accuracy: 0.0001)
        XCTAssertEqual(Convert.pounds(kg: Convert.kg(pounds: 165)), 165, accuracy: 0.0001)
        XCTAssertEqual(DistanceUnit.miles.format(km: 1.609344), "1.00 mi")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = try ShineDatabase(url: folder.appendingPathComponent("units.sqlite"))
        XCTAssertEqual(try db.bodyUnits(region: Locale(identifier: "en_US")), .imperial)
        XCTAssertEqual(try db.distanceUnit(region: Locale(identifier: "fr_FR")), .kilometres)
        // The two settings are independent.
        try db.setDistanceUnit(.miles)
        XCTAssertEqual(try db.bodyUnits(region: Locale(identifier: "fr_FR")), .metric)
        XCTAssertEqual(try db.distanceUnit(region: Locale(identifier: "fr_FR")), .miles)
    }

    func testQuietHours() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func at(_ hour: Int) -> Bool {
            QuietHours().contains(Date(timeIntervalSince1970: Double(hour * 3600)), calendar: calendar)
        }
        XCTAssertEqual([21, 22, 0, 6, 7].map(at), [false, true, true, true, false])
        let day = QuietHours(from: 1, until: 3)
        let two = Date(timeIntervalSince1970: 7200)
        XCTAssertTrue(day.contains(two, calendar: calendar))
        XCTAssertFalse(day.contains(two + 7200, calendar: calendar))
        XCTAssertFalse(QuietHours(from: 5, until: 5).contains(two + 3 * 3600, calendar: calendar))
    }

    /// A night that starts after midnight, reported on the day it ends.
    func testNightStartingAfterMidnightIsReported() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = try ShineDatabase(url: folder.appendingPathComponent("night.sqlite"))
        let bed = Calendar.current.date(
            from: DateComponents(year: 2026, month: 6, day: 2, hour: 0, minute: 30))!
        let minutes = night(restlessEvery: 40).enumerated().map { i, m in
            ActivityMinute(start: bed + Double((i - 60) * 60), steps: m.steps, points: m.points,
                           variance: m.variance)
        }
        try db.merge(minutes, serial: "A")
        let report = try DayReport.make(database: db, serial: "A", day: bed)
        XCTAssertEqual(report.sleep.map(\.asleepMinutes), [420])
    }

    /// Motionless but worn: readings a little above the noise floor, hardly stirring.
    private func stillSleeper(variance: (Int) -> Int) -> [Minute] {
        night(restlessEvery: 10_000).enumerated().map { i, m in
            var m = m
            if m.steps == 0 { m.variance = variance(i) }
            return m
        }
    }

    /// A still sleeper who stirs now and then. One who hardly stirs at all is still
    /// missed, by the official app's rule that a night must have some restlessness.
    func testStillSleeperWhoStirsKeepsTheNight() throws {
        let found = SleepDetector.sessions(stillSleeper { i in
            i % 45 < 2 ? 120 : (i % 3 == 0 ? 2 : 6 + i % 9)
        })
        XCTAssertEqual(found.count, 1)
        XCTAssertGreaterThan(try XCTUnwrap(found.first).asleepMinutes, 360)
    }

    func testMotionlessSleeperIsOfferedTheNight() throws {
        let minutes = stillSleeper { i in i % 3 == 0 ? 2 : 6 + i % 9 }
        XCTAssertTrue(SleepDetector.sessions(minutes).isEmpty)
        let day = minutes.last!.start
        let span = try XCTUnwrap(SleepSuggestion.night(minutes, endingOn: day))
        XCTAssertEqual(span.start, minutes[60].start)
        XCTAssertEqual(span.duration, 420 * 60, accuracy: 600)
        // Nothing is offered for a tracker lying on its own.
        XCTAssertNil(SleepSuggestion.night(stillSleeper { _ in 2 }, endingOn: day))
    }

    func testNoNightIsOfferedWhileStillBeingSleptOrForAnEvening() {
        let minutes = stillSleeper { i in i % 3 == 0 ? 2 : 6 + i % 9 }
        // Downloaded only part way through the night.
        let partial = Array(minutes.prefix(300))
        XCTAssertNil(SleepSuggestion.night(partial, endingOn: partial.last!.start))
        // Quiet from 23:00 but up again before the night could be over.
        let evening = minutes.enumerated().map { i, m in
            i < 270 ? m : Minute(start: m.start, steps: 30, points: 10, variance: 400)
        }
        XCTAssertNil(SleepSuggestion.night(evening, endingOn: evening.last!.start))
    }

    func testBumpsOnATableDoNotMakeItSleep() {
        let found = SleepDetector.sessions(stillSleeper { i in i % 100 == 50 ? 20 : 2 })
        XCTAssertTrue(found.isEmpty)
    }

    func testTrackerLeftOnATableIsNotSleep() {
        XCTAssertTrue(SleepDetector.sessions(stillSleeper { i in i % 97 == 0 ? 3 : 2 }).isEmpty)
    }

    func testEnteredNightCountsStillnessAsSleep() {
        let minutes = stillSleeper { _ in 2 }
        let start = minutes[120].start
        let night = SleepDetector.session(from: start, to: start + 300 * 60, minutes: minutes)
        XCTAssertGreaterThan(night.asleepMinutes, 290)
    }

    func testSleepNight() {
        let found = SleepDetector.sessions(night(restlessEvery: 40))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.asleepMinutes, 420)
        XCTAssertEqual(found.first?.lightMinutes, 12)
        XCTAssertEqual(found.first?.deepMinutes, 408)
        XCTAssertEqual(found.first?.quality, 100)
    }
}
