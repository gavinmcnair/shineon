#if DEBUG
import AppKit
import ShineKit
import SwiftUI

/// Development aid: `SHINE_PREVIEW=<folder> swift run ShineMenu` draws each panel
/// page, light and dark, to PNG files from the local database. Bluetooth stays off.
enum Preview {
    static func renderAndExit(into folder: URL) {
        // A task, not a queued block, so that screens loading in the background can
        // finish while we wait for them.
        DispatchQueue.main.async {
            Task { @MainActor in
                _ = NSApplication.shared
                let daemon = SyncDaemon(live: false)
                var pages: [(String, Page)] = [("home", .home), ("settings", .settings)]
                if let serial = daemon.devices.first?.serial {
                    pages.append(("about", .about(serial)))
                }
                for (name, page) in pages {
                    for (suffix, appearance) in
                        [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                        await draw(PanelView(daemon: daemon, page: page), appearance,
                             to: folder.appendingPathComponent("\(name)-\(suffix).png"))
                    }
                }
                for period in Period.allCases {
                    await draw(PanelView(daemon: daemon, period: period), .aqua,
                         to: folder.appendingPathComponent("graph-\(period.rawValue).png"))
                }
                var alarm = ShineAlarm(), move = MoveReminder()
                alarm.enabled = true
                alarm.window = 20
                move.enabled = true
                for (suffix, sample) in [("off", nil), ("on", (alarm, move))] {
                    await draw(Shine2Card(daemon: daemon, serial: "S2PREVIEW", sample: sample)
                        .padding(14).frame(width: 330), .darkAqua,
                        to: folder.appendingPathComponent("shine2-\(suffix).png"))
                }
                await draw(PanelView(daemon: daemon, editingGoal: true), .darkAqua,
                     to: folder.appendingPathComponent("goal.png"))
                for (index, icon) in [ShineIcon.menuBar, ShineIcon.spinning[3]].enumerated() {
                    await draw(Image(nsImage: icon).resizable().frame(width: 72, height: 72).padding(8),
                         .aqua, to: folder.appendingPathComponent("icon-\(index).png"))
                }
                // Whole pages at full height, for the most recent complete day.
                let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())
                for period in Period.allCases {
                    await draw(PanelView(daemon: daemon, period: period, day: yesterday, height: 1000),
                         .darkAqua, to: folder.appendingPathComponent("full-\(period.rawValue).png"))
                }
                await draw(PanelView(daemon: daemon, page: .settings, height: 1100), .aqua,
                     to: folder.appendingPathComponent("full-settings.png"))
                if let serial = daemon.devices.first?.serial {
                    let night = Calendar.current.startOfDay(for: Date()) - 3600
                    let draft = SessionDraft(
                        subject: .sleep, start: night, end: night + 8 * 3600,
                        original: DateInterval(start: night, duration: 8 * 3600))
                    await draw(VStack {
                        SessionEditor(daemon: daemon, serial: serial, draft: draft) {}
                        SessionEditor(daemon: daemon, serial: serial, draft: SessionDraft(
                            subject: .activity, start: Date() - 3600, end: Date() - 1800,
                            kind: .walk)) {}
                        WeightEditor(daemon: daemon, existing: nil, when: Date()) {}
                        MealEditor(daemon: daemon, existing: nil, when: Date()) {}
                    }.padding(14).frame(width: 330),
                         .darkAqua, to: folder.appendingPathComponent("editor.png"))
                    if let day = yesterday {
                        await draw(daemon.shareCard(serial, day: day), .darkAqua,
                             to: folder.appendingPathComponent("share.png"))
                    }
                    for (index, fraction) in [0.3, 0.75].enumerated() {
                        await draw(Image(nsImage: ShineIcon.progress(fraction)).resizable()
                                .frame(width: 72, height: 72).padding(8),
                             .aqua, to: folder.appendingPathComponent("progress-\(index).png"))
                    }
                    await draw(PanelView(daemon: daemon, page: .about(serial), height: 900), .darkAqua,
                         to: folder.appendingPathComponent("full-about.png"))
                }
                exit(0)
            }
        }
    }

    @MainActor private static func draw(
        _ view: some View, _ appearance: NSAppearance.Name, to url: URL
    ) async {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Long enough for the figures worked out in the background.
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
