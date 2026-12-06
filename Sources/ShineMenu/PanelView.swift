import AppKit
import ShineKit
import SwiftUI

enum Page: Equatable {
    case home, settings
    case about(String)

    var key: String {
        switch self {
        case .home: return "home"
        case .settings: return "settings"
        case .about(let serial): return "about " + serial
        }
    }
}

struct PanelView: View {
    @ObservedObject var daemon: SyncDaemon
    @State var page = Page.home
    /// The graph the main page opens on.
    var period = Period.day
    var editingGoal = false
    /// The day the main page opens on, and a taller panel; both for previews.
    var day: Date?
    var height: CGFloat?
    @State private var selected: String?

    private var current: DeviceRecord? {
        daemon.devices.first { $0.serial == selected } ?? daemon.devices.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let error = daemon.lastError {
                Text(error).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // One height for every page. A panel that changes height drifts away from
            // the menu bar, so longer pages scroll instead.
            ScrollView {
                VStack(alignment: .leading, spacing: 10) { content }
            }
            .scrollIndicators(.automatic)
            .id(page.key) // each page opens at its top
        }
        .padding(14)
        .frame(width: 330, height: height ?? Self.height)
    }

    /// Most of the screen below the menu bar, so that less has to scroll.
    private static var height: CGFloat {
        max(480, ((NSScreen.main?.visibleFrame.height ?? 800) * 0.85).rounded())
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .home:
            if let device = current {
                HomeView(daemon: daemon, device: device, period: period, pinned: day,
                         editingGoal: editingGoal, openSettings: { page = .settings })
                    .id(device.serial)
            } else {
                welcome
            }
        case .settings:
            SettingsView(daemon: daemon) { page = .about($0) }
        case .about(let serial):
            if let device = daemon.devices.first(where: { $0.serial == serial }) {
                AboutView(daemon: daemon, device: device) { page = .settings }.id(serial)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if page != .home {
                Button { back() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
                    .keyboardShortcut("[")
            }
            VStack(alignment: .leading, spacing: 2) {
                title
                HStack(spacing: 5) {
                    Circle().fill(statusColour).frame(width: 7, height: 7)
                    Text(status).font(.caption).foregroundStyle(.secondary)
                    if page == .home, let low = current?.battery, low < 20 {
                        Label("Battery \(low)%", systemImage: "battery.25percent")
                            .font(.caption).foregroundStyle(Theme.coral)
                    }
                }
            }
            Spacer()
            if page == .home, current != nil {
                Button { daemon.syncNow() } label: {
                    Label("Sync", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.accent, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("r")
                .help("Sync now (⌘R)")
            }
            if page == .home {
                Button { page = .settings } label: {
                    Image(systemName: "gearshape.fill").font(.title3)
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(",")
                .help("Settings (⌘,)")
            }
        }
    }

    @ViewBuilder private var title: some View {
        switch page {
        case .home:
            if let device = current {
                HStack(spacing: 4) {
                    if daemon.devices.count > 1 { switcher }
                    EditableName(daemon: daemon, device: device).id(device.serial)
                }
            } else {
                Text("Shine").font(.headline)
            }
        case .settings: Text("Settings").font(.headline)
        case .about(let serial):
            if let device = daemon.devices.first(where: { $0.serial == serial }) {
                EditableName(daemon: daemon, device: device).id(serial)
            }
        }
    }

    private var switcher: some View {
        Menu {
            ForEach(daemon.devices) { device in
                Button(device.nickname) { selected = device.serial }
            }
        } label: {
            Image(systemName: "chevron.up.chevron.down")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Switch Shine")
    }

    /// Everyday wording on the main page; the daemon's own state elsewhere.
    private var status: String {
        if daemon.syncing { return "Syncing…" }
        if daemon.syncRequested { return "Looking for your Shine…" }
        guard page == .home, !daemon.stalled, let seen = current?.lastSeen else {
            return daemon.activity
        }
        return "Synced \(seen.formatted(.relative(presentation: .named)))"
    }

    private var welcome: some View {
        VStack(spacing: 10) {
            GoalRing(progress: 1)
            Text("Add your first Shine").font(.callout.weight(.semibold))
            Button("Add a Shine") {
                page = .settings
                daemon.setAdding(true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    private var statusColour: Color {
        if daemon.lastError != nil { return .orange }
        if daemon.syncing { return Theme.violet }
        return Theme.teal
    }

    private func back() {
        if daemon.adding { daemon.setAdding(false) }
        if case .about = page { page = .settings } else { page = .home }
    }
}
