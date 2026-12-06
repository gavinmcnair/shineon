import ServiceManagement
import ShineKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var daemon: SyncDaemon
    let about: (String) -> Void
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var editingProfile = false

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
            if editingProfile || daemon.profile == nil {
                ProfileCard(daemon: daemon)
                if daemon.profile != nil {
                    Button("Done") { editingProfile = false }.controlSize(.small)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                profileSummary
            }

            section("Syncing")
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, enabled in setOpenAtLogin(enabled) }
                Toggle("No automatic syncs overnight", isOn: Binding(
                    get: { daemon.quietOvernight }, set: { daemon.setQuietOvernight($0) }))
                if daemon.quietOvernight {
                    HStack {
                        hour("From", \.from)
                        hour("until", \.until)
                    }
                    .font(.caption)
                }
                InfoRow("Watch timezone", daemon.timeZone.identifier)
            }
            .card(tint: Theme.teal)

            section("Display and alerts")
            VStack(alignment: .leading, spacing: 8) {
                Picker("Menu bar shows", selection: Binding(
                    get: { daemon.menuBarStyle }, set: { daemon.setMenuBarStyle($0) })
                ) {
                    ForEach(MenuBarStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("A triple tap means", selection: Binding(
                    get: { daemon.tapMeans }, set: { daemon.setTapMeans($0) })
                ) {
                    ForEach(ActivityKind.tapChoices) {
                        Text($0 == .sleep ? "Bedtime and waking" : $0.rawValue).tag($0)
                    }
                }
                if daemon.tapMeans == .sleep {
                    Text("Triple tap when you go to bed, and again when you wake. Your "
                         + "night then runs from the first tap to the second.")
                        .font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Notify me: goal, last night, low battery", isOn: Binding(
                    get: { daemon.alertsEnabled }, set: { daemon.setAlertsEnabled($0) }))
                if daemon.alertsRefused {
                    Text("Allow notifications for Shine in System Settings, then try again.")
                        .font(.caption2).foregroundStyle(Theme.coral)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .card(tint: Theme.amber)

            section("Your data")
            DataCard(daemon: daemon)

            HStack {
                Spacer()
                Button("Quit Shine") { NSApplication.shared.terminate(nil) }
            }
        }
    }

    /// The measurements in a line, until they need changing.
    @ViewBuilder private var profileSummary: some View {
        if let p = daemon.profile {
            Button { editingProfile = true } label: {
                HStack {
                    Image(systemName: "person.crop.circle.fill").foregroundStyle(Theme.amber)
                    Text(summary(p)).font(.callout)
                    Spacer()
                    Text("Edit").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .card(tint: Theme.amber)
        }
    }

    private func summary(_ p: Profile) -> String {
        guard daemon.bodyUnits == .imperial else {
            return String(format: "%.0f cm · %.1f kg", p.heightCm, p.weightKg)
        }
        let height = Convert.feetAndInches(cm: p.heightCm)
        return String(format: "%d′ %.0f″ · %.0f lb", height.feet, height.inches,
                      Convert.pounds(kg: p.weightKg))
    }

    private func hour(_ title: String, _ key: WritableKeyPath<QuietHours, Int>) -> some View {
        let hours = daemon.quietHours
        return Picker(title, selection: Binding(
            get: { hours[keyPath: key] },
            set: { value in
                var changed = hours
                changed[keyPath: key] = value
                daemon.setQuietHours(changed)
            })
        ) {
            ForEach(0..<24, id: \.self) { Text("\($0):00").tag($0) }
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
                InfoRow("Battery", device.battery.map {
                    "\($0)% · \(BatteryLevel(percent: $0).rawValue)"
                } ?? "—")
                if let days = daemon.batteryDaysLeft(device.serial) {
                    InfoRow("Cell lasts about", days >= 14 ? "\(days / 7) weeks" : "\(days) days")
                }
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

            TipsCard(daemon: daemon)

            Button { daemon.syncNow() } label: {
                Label("Make it light up", systemImage: "lightbulb.fill")
            }
            .controlSize(.small)
            .help("Finds this Shine, plays its sync animation and syncs")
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
