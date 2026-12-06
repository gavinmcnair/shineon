import Foundation
import ShineKit

/// Reading the history and changing settings, for the screens.
extension SyncDaemon {
    // MARK: - History

    func progress(_ serial: String, in interval: DateInterval? = nil) -> [DayProgress] {
        guard let database else { return [] }
        let all: [DayProgress]
        if let known = progressCache[serial] {
            all = known
        } else {
            all = (try? database.progress(serial: serial)) ?? []
            progressCache[serial] = all
        }
        guard let interval else { return all }
        return all.filter { $0.day >= interval.start && $0.day < interval.end }
    }

    var sharedDatabase: ShineDatabase? { database }

    func read<T>(_ body: (ShineDatabase) throws -> T) -> T? {
        guard let database else { return nil }
        do {
            return try body(database)
        } catch {
            log("Database read failed: \(error)")
            return nil
        }
    }

    func write(_ change: (ShineDatabase) throws -> Void) {
        store(change)
        objectWillChange.send()
    }

    func goal(_ serial: String, on day: Date) -> DailyGoal? {
        (try? database?.goal(serial: serial, on: day)) ?? nil
    }

    func records(_ serial: String) -> Records { Records(progress(serial)) }

    var sleepGoalMinutes: Int { (try? database?.sleepGoalMinutes()) ?? 480 }

    func setSleepGoalMinutes(_ minutes: Int) {
        store { try $0.setSleepGoalMinutes(minutes) }
        objectWillChange.send()
    }

    func correct(_ correction: Correction, serial: String, replacing: DateInterval? = nil) {
        store { try $0.correct(correction, serial: serial, replacing: replacing) }
        objectWillChange.send()
    }

    func undoCorrections(_ serial: String, _ subject: Correction.Subject, on day: Date) {
        guard let interval = Calendar.current.dateInterval(of: .day, for: day) else { return }
        store { try $0.undoCorrections(serial: serial, subject: subject, belongingTo: interval) }
        objectWillChange.send()
    }

    /// One report per day of `interval` that has data or a correction. A year is a
    /// lot of reading, so it happens away from the main thread.
    func reports(
        _ serial: String, in interval: DateInterval
    ) async -> [(day: Date, report: DayReport)] {
        guard let database = sharedDatabase else { return [] }
        let calendar = Calendar.current
        var days = Set(progress(serial, in: interval).map { calendar.startOfDay(for: $0.day) })
        for c in (try? database.corrections(serial: serial)) ?? [] where interval.contains(c.end) {
            days.insert(calendar.startOfDay(for: c.end))
        }
        let ordered = days.sorted()
        return await Task.detached(priority: .userInitiated) {
            ordered.map { day in
                (day, (try? DayReport.make(database: database, serial: serial, day: day))
                    ?? DayReport())
            }
        }.value
    }

    /// A date in the nearest earlier (or later) period that has data.
    func neighbour(_ serial: String, _ period: Period, of date: Date, earlier: Bool) -> Date? {
        let interval = period.interval(containing: date)
        if earlier {
            return (try? database?.dataTime(serial: serial, before: interval.start)) ?? nil
        }
        return (try? database?.dataTime(serial: serial, from: interval.end)) ?? nil
    }
}
