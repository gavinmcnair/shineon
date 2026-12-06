import Foundation
import ShineKit

/// The day's story and the things the user enters by hand.
extension SyncDaemon {
    func timeline(_ serial: String, day: Date) -> [TimelineEvent] {
        let report = report(serial, day: day)
        let history = progress(serial)
        return read {
            try Timeline.events(
                database: $0, serial: serial, day: day, report: report, history: history)
        } ?? []
    }

    func quarterHours(_ serial: String, day: Date) -> [StepsBucket] {
        guard let interval = Calendar.current.dateInterval(of: .day, for: day) else { return [] }
        return read { try $0.quarterHours(serial: serial, in: interval) } ?? []
    }

    func minutes(_ serial: String, in interval: DateInterval) -> [Minute] {
        read { try $0.minutes(serial: serial, in: interval) } ?? []
    }

    func weighIns(in interval: DateInterval) -> [WeighIn] {
        read { try $0.weighIns(in: interval) } ?? []
    }

    var latestWeighIn: WeighIn? { read { try $0.weighIns().last } ?? nil }

    var weightGoalKg: Double? { read { try $0.weightGoalKg() } ?? nil }

    func setWeightGoalKg(_ kg: Double?) { write { try $0.setWeightGoalKg(kg) } }

    func save(_ entry: WeighIn) { write { try $0.save(entry) } }

    func deleteWeighIn(_ id: UUID) { write { try $0.deleteWeighIn(id) } }

    func save(_ meal: Meal) { write { try $0.save(meal) } }

    func deleteMeal(_ id: UUID) { write { try $0.deleteMeal(id) } }

    /// Whether a new or moved session would lie on top of another one.
    func overlapsAnother(_ serial: String, _ draft: SessionDraft) -> Bool {
        let calendar = Calendar.current
        // A night belongs to the day it ends and an activity to the day it starts, so
        // the neighbouring days matter too.
        let days = Set([draft.start - 86400, draft.start, draft.end, draft.end + 86400].map {
            calendar.startOfDay(for: $0)
        })
        let spans: [(Date, Date)] = days.flatMap { day -> [(Date, Date)] in
            let report = report(serial, day: day)
            return draft.subject == .sleep
                ? report.sleep.map { ($0.start, $0.end) }
                : report.activities.map { ($0.start, $0.end) }
        }
        return spans.contains { start, end in
            if let original = draft.original, original.start < end, start < original.end {
                return false // the one being edited
            }
            return draft.start < end && start < draft.end
        }
    }

    func batteryDaysLeft(_ serial: String) -> Int? {
        read { BatteryForecast.daysLeft(try $0.batteryReadings(serial: serial)) } ?? nil
    }

    /// Distance and sleep over everything recorded. Worked out away from the main
    /// thread, since it reads every day.
    func lifetime(
        _ serial: String
    ) async -> (km: Double?, averageSleep: Int?, nights: [SleepSession]) {
        guard let database = sharedDatabase else { return (nil, nil, []) }
        let days = progress(serial).map(\.day)
        return await Task.detached(priority: .utility) {
            var km: Double?
            var nights: [Int] = []
            var sessions: [SleepSession] = []
            for day in days {
                guard let report = try? DayReport.make(
                    database: database, serial: serial, day: day) else { continue }
                if let d = report.distanceKm { km = (km ?? 0) + d }
                let asleep = report.sleep.reduce(0) { $0 + $1.asleepMinutes }
                if asleep > 0 { nights.append(asleep) }
                sessions += report.sleep
            }
            return (km, nights.isEmpty ? nil : nights.reduce(0, +) / nights.count, sessions)
        }.value
    }
}
