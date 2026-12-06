import Foundation
import ShineKit
import UserNotifications

/// Changing goals, units and other choices.
extension SyncDaemon {
    func stepGoal(_ serial: String) -> Int? {
        (try? database?.stepGoal(serial: serial)) ?? nil
    }

    func hasCorrections(_ serial: String, _ subject: Correction.Subject, on day: Date) -> Bool {
        guard let interval = Calendar.current.dateInterval(of: .day, for: day) else { return false }
        return read {
            try !$0.corrections(serial: serial, subject: subject, belongingTo: interval).isEmpty
        } ?? false
    }

    func setStepGoal(_ goal: Int?, serial: String) {
        store { try $0.setStepGoal(goal, serial: serial) }
        objectWillChange.send()
    }


    var bodyUnits: BodyUnits { (try? database?.bodyUnits()) ?? .metric }

    func setBodyUnits(_ units: BodyUnits) {
        store { try $0.setBodyUnits(units) }
        objectWillChange.send()
    }

    var distanceUnit: DistanceUnit { (try? database?.distanceUnit()) ?? .kilometres }

    func setDistanceUnit(_ unit: DistanceUnit) {
        store { try $0.setDistanceUnit(unit) }
        objectWillChange.send()
    }

    var alertsEnabled: Bool { (try? database?.alertsEnabled()) ?? false }

    func setAlertsEnabled(_ on: Bool) {
        alertsRefused = false
        store { try $0.setAlertsEnabled(on) }
        objectWillChange.send()
        guard on else { return }
        Notifier.askPermission { [weak self] granted in
            guard let self, !granted else { return }
            self.store { try $0.setAlertsEnabled(false) }
            self.alertsRefused = true
        }
    }

    var quietHours: QuietHours { (try? database?.quietHours()) ?? QuietHours() }

    func setQuietHours(_ hours: QuietHours) { write { try $0.setQuietHours(hours) } }

    var quietOvernight: Bool { (try? database?.quietOvernight()) ?? true }

    func setQuietOvernight(_ on: Bool) {
        store { try $0.setQuietOvernight(on) }
        objectWillChange.send()
    }
}
