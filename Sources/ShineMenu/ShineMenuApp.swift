import ServiceManagement
import ShineKit
import SwiftUI

@main
struct ShineMenuApp: App {
    @StateObject private var daemon: SyncDaemon

    init() {
        var live = true
        #if DEBUG
        if let folder = ProcessInfo.processInfo.environment["SHINE_PREVIEW"] {
            live = false // previews must never touch Bluetooth
            Preview.renderAndExit(into: URL(fileURLWithPath: folder))
        }
        #endif
        _daemon = StateObject(wrappedValue: SyncDaemon(live: live))
        if CommandLine.arguments.contains("--open-at-login") {
            LoginItem.enable()
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(daemon: daemon)
        } label: {
            MenuBarIcon(spinner: daemon.spinner)
        }
        .menuBarExtraStyle(.window)
    }
}

enum LoginItem {
    /// Registers after launch has finished, and records what macOS made of it.
    static func enable() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            do {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
                log("Open at login: status \(SMAppService.mainApp.status.rawValue) (1 is enabled)")
            } catch {
                log("Open at login failed: \(error)")
            }
        }
    }
}
