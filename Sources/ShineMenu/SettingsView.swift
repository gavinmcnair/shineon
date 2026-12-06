import ServiceManagement
import ShineKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var daemon: SyncDaemon
    let about: (String) -> Void
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("My Shines")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(daemon.devices) { device in
                    Button { about(device.serial) } label: {
                        HStack {
                            Image(nsImage: ShineIcon.menuBar)
                            Text(device.nickname)
                            Spacer()
                            Text("About").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if daemon.devices.isEmpty {
                    Text("None registered yet").foregroundStyle(.secondary)
                }
                Divider()
                adding
            }
            .card(tint: Theme.violet)

            section("About you")
            ProfileCard(daemon: daemon)

            section("General")
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, enabled in setOpenAtLogin(enabled) }
                Toggle("No automatic syncs \(QuietHours.from):00–\(QuietHours.until):00", isOn: Binding(
                    get: { daemon.quietOvernight }, set: { daemon.setQuietOvernight($0) }))
                Picker("A triple tap tags", selection: Binding(
                    get: { daemon.tapMeans }, set: { daemon.setTapMeans($0) })
                ) {
                    ForEach(ActivityKind.allCases.filter { $0 != .sleep }) {
                        Text($0.rawValue).tag($0)
                    }
                }
                InfoRow("Watch timezone", daemon.timeZone.identifier)
            }
            .card(tint: Theme.teal)

            section("Your data")
            DataCard(daemon: daemon)

            HStack {
                Spacer()
                Button("Quit Shine") { NSApplication.shared.terminate(nil) }
            }
        }
    }

    @ViewBuilder private var adding: some View {
        if daemon.adding {
            HStack {
                ProgressView().controlSize(.small)
                Text(daemon.candidates.isEmpty ? "Tap the new Shine near this Mac" : "Found:")
                    .font(.callout)
                Spacer()
                Button("Cancel") { daemon.setAdding(false) }.controlSize(.small)
            }
            ForEach(daemon.candidates) { sighting in
                HStack {
                    Text("\(sighting.serial ?? "?")  (\(sighting.rssi) dBm)").font(.callout)
                    Spacer()
                    Button("Register") { daemon.register(sighting) }.controlSize(.small)
                }
            }
        } else {
            Button { daemon.setAdding(true) } label: {
                Label("Add a Shine", systemImage: "plus.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.violet)
        }
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            log("Open at login change failed: \(error)")
            openAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

struct AboutView: View {
    @ObservedObject var daemon: SyncDaemon
    let device: DeviceRecord
    let forgotten: () -> Void
    @State private var confirmingForget = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WatchSettingsCard(daemon: daemon, serial: device.serial)

            VStack(spacing: 6) {
                InfoRow("Serial", device.serial)
                InfoRow("Model", device.model ?? "—")
                InfoRow("Firmware", device.firmware ?? "—")
                InfoRow("Hardware", device.hardware ?? "—")
                InfoRow("Battery", device.battery.map { "\($0)%" } ?? "—")
            }
            .card(tint: Theme.violet)

            VStack(spacing: 6) {
                InfoRow("Last seen", time(device.lastSeen))
                InfoRow("Clock set", time(device.clockSet))
                InfoRow("Data through", time(device.dataThrough))
                if let all = daemon.summary(device.serial) {
                    InfoRow("History from", date(all.first))
                    InfoRow("Days with data", all.days.formatted())
                    InfoRow("Steps ∞", all.steps.formatted())
                }
            }
            .card(tint: Theme.teal)

            forgetControl
        }
    }

    /// Confirmed in place: a separate alert would close the menu bar panel.
    @ViewBuilder private var forgetControl: some View {
        if confirmingForget {
            VStack(alignment: .leading, spacing: 6) {
                Text("Forget \(device.nickname)? It will stop syncing until you register it "
                    + "again. Its downloaded history is kept.")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel") { confirmingForget = false }
                    Button("Forget", role: .destructive) {
                        daemon.forget(device.serial)
                        forgotten()
                    }
                    .foregroundStyle(.red)
                }
                .controlSize(.small)
            }
            .card(tint: .red)
        } else {
            Button("Forget this Shine…") { confirmingForget = true }
                .buttonStyle(.link)
                .font(.caption)
        }
    }

    private func time(_ value: Date?) -> String {
        value?.formatted(date: .abbreviated, time: .shortened) ?? "—"
    }

    private func date(_ value: Date) -> String {
        value.formatted(.dateTime.day().month(.abbreviated).year())
    }
}
