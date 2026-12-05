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

    func testActivityDetectionAndTagging() {
        let auto = ActivityDetector.sessions(walk(minutes: 7), tapMeans: .cycle)
        XCTAssertEqual(auto.map(\.points), [140])
        XCTAssertEqual(auto.map(\.steps), [560])
        XCTAssertEqual(auto.first?.duration, 420)
        XCTAssertNil(auto.first?.tag)
        // Too few points to count by itself.
        XCTAssertEqual(ActivityDetector.sessions(walk(minutes: 6), tapMeans: .run), [])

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

    func testSleepNight() {
        let found = SleepDetector.sessions(night(restlessEvery: 40))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.asleepMinutes, 420)
        XCTAssertEqual(found.first?.lightMinutes, 12)
        XCTAssertEqual(found.first?.deepMinutes, 408)
        XCTAssertEqual(found.first?.quality, 100)
    }
}
