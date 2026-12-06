#if DEBUG
import AppKit
import ShineKit
import SwiftUI

/// Development aid: `SHINE_PREVIEW=<folder> swift run ShineMenu` draws each panel
/// page, light and dark, to PNG files from the local database. Bluetooth stays off.
enum Preview {
    static func renderAndExit(into folder: URL) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                _ = NSApplication.shared
                let daemon = SyncDaemon(live: false)
                var pages: [(String, Page)] = [("home", .home), ("settings", .settings)]
                if let serial = daemon.devices.first?.serial {
                    pages.append(("about", .about(serial)))
                }
                for (name, page) in pages {
                    for (suffix, appearance) in
                        [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                        draw(PanelView(daemon: daemon, page: page), appearance,
                             to: folder.appendingPathComponent("\(name)-\(suffix).png"))
                    }
                }
                for period in Period.allCases {
                    draw(PanelView(daemon: daemon, period: period), .aqua,
                         to: folder.appendingPathComponent("graph-\(period.rawValue).png"))
                }
                draw(PanelView(daemon: daemon, editingGoal: true), .darkAqua,
                     to: folder.appendingPathComponent("goal.png"))
                for (index, icon) in [ShineIcon.menuBar, ShineIcon.spinning[3]].enumerated() {
                    draw(Image(nsImage: icon).resizable().frame(width: 72, height: 72).padding(8),
                         .aqua, to: folder.appendingPathComponent("icon-\(index).png"))
                }
                exit(0)
            }
        }
    }

    @MainActor private static func draw(
        _ view: some View, _ appearance: NSAppearance.Name, to url: URL
    ) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
