import Foundation

/// Something worth telling the user after a sync.
public struct ShineAlert: Equatable, Sendable {
    public enum Kind: String, Sendable, CaseIterable { case goal, sleep, battery }
    public let kind: Kind
    public let title: String
    public let body: String
}

public enum Alerts {
    static let lowBattery = 15

    /// What is new today for this tracker. Each kind is raised at most once a day.
    public static func due(
        database: ShineDatabase, record: DeviceRecord, now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [ShineAlert] {
        guard try database.alertsEnabled() else { return [] }
        let serial = record.serial
        var found: [ShineAlert] = []
        func raise(_ kind: ShineAlert.Kind, _ title: String, _ body: String) throws {
            guard try database.claimAlert(kind, serial: serial, on: now) else { return }
            found.append(ShineAlert(kind: kind, title: title, body: body))
        }

        if let today = calendar.dateInterval(of: .day, for: now) {
            let days = try database.progress(serial: serial, calendar: calendar)
            if let day = days.last(where: { today.contains($0.day) }), day.met {
                let streak = Records(days, today: now, calendar: calendar).streak
                try raise(.goal, "Goal reached",
                          "\(day.steps.formatted()) steps today"
                          + (streak > 1 ? ", \(streak) days in a row." : "."))
            }
        }
        // Only in the morning, once the night is over.
        if calendar.component(.hour, from: now) < 14 {
            let nights = try DayReport.make(
                database: database, serial: serial, day: now, now: now, calendar: calendar).sleep
            let asleep = nights.reduce(0) { $0 + $1.asleepMinutes }
            if let night = nights.last, asleep > 0, now.timeIntervalSince(night.end) > 1800 {
                try raise(.sleep, "Last night",
                          "You slept \(asleep / 60)h \(asleep % 60)m. Quality \(night.quality).")
            }
        }
        if let battery = record.battery, battery <= lowBattery {
            try raise(.battery, "\(record.nickname) battery is low",
                      "\(battery)% left. Sync soon after changing the CR2032.")
        }
        return found
    }
}
