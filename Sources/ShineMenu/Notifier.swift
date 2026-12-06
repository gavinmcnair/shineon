import ShineKit
import UserNotifications

/// Local Mac notifications. Nothing leaves this computer.
enum Notifier {
    /// Notifications need an app bundle, which a bare development build lacks.
    private static var available: Bool { Bundle.main.bundleIdentifier != nil }

    static func askPermission(_ answer: @escaping @MainActor (Bool) -> Void) {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
            granted, error in
            if let error { log("Notification permission: \(error)") }
            Task { @MainActor in answer(granted) }
        }
    }

    static func post(_ alert: ShineAlert) {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "\(alert.kind.rawValue)-\(alert.body)", content: content, trigger: nil))
    }
}
