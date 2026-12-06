import SwiftUI

@main
struct ShineMenuApp: App {
    @StateObject private var daemon: SyncDaemon

    init() {
        #if DEBUG
        if let folder = ProcessInfo.processInfo.environment["SHINE_PREVIEW"] {
            Preview.renderAndExit(into: URL(fileURLWithPath: folder))
        }
        #endif
        _daemon = StateObject(wrappedValue: SyncDaemon())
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
