import ShineKit
import SwiftUI

/// The Shine 2's alarm, move reminder and "show my Shine". A paired Shine 2 stays
/// connected to the Mac, so a change is sent within seconds.
extension SyncDaemon {
    func alarm(_ serial: String) -> ShineAlarm {
        (try? database?.alarm(serial: serial)) ?? ShineAlarm()
    }

    func setAlarm(_ serial: String, _ alarm: ShineAlarm) {
        store { try $0.setAlarm(alarm, serial: serial) }
        sendSoon(serial)
    }

    func moveReminder(_ serial: String) -> MoveReminder {
        (try? database?.moveReminder(serial: serial)) ?? MoveReminder()
    }

    func setMoveReminder(_ serial: String, _ move: MoveReminder) {
        store { try $0.setMoveReminder(move, serial: serial) }
        sendSoon(serial)
    }

    func shine2Pending(_ serial: String) -> Bool {
        (try? database?.shine2Pending(serial: serial)) ?? false
    }

    /// A setting chosen here that the tracker doesn't have yet.
    func needsWrite(_ serial: String) -> Bool {
        DeviceSupport.isTested(serial: serial)
            && (settings(serial).pending || shine2Pending(serial))
    }

    /// Lights up one tracker: the next sync of it plays the "show my Shine" chase.
    func show(serial: String) {
        animateUntil[serial] = Date().addingTimeInterval(5 * 60)
        sendSoon(serial)
    }

    private func sendSoon(_ serial: String) {
        objectWillChange.send()
        notBefore[serial] = nil
        manager.cancelScan()
    }
}
