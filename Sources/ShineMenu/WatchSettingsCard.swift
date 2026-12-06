import ShineKit
import SwiftUI

struct WatchSettingsCard: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String

    var body: some View {
        let settings = daemon.settings(serial)
        VStack(alignment: .leading, spacing: 8) {
            if let goal = settings.goal {
                Stepper(value: Binding(
                    get: { goal }, set: { value in daemon.change(serial) { $0.goal = value } }),
                    in: 100...10000, step: 100
                ) {
                    InfoRow("Daily goal", "\(goal.formatted()) points")
                }
                HStack {
                    // The official app's three levels.
                    ForEach([("Light", 600), ("Moderate", 1000), ("Active", 1600)], id: \.1) {
                        name, value in
                        Button(name) { daemon.change(serial) { $0.goal = value } }
                            .controlSize(.small)
                            .tint(goal == value ? Theme.violet : nil)
                            .buttonStyle(.bordered)
                    }
                }
            }
            if let display = settings.tapDisplay {
                Picker("A tap shows", selection: Binding(
                    get: { display },
                    set: { value in daemon.change(serial) { $0.tapDisplay = value } })
                ) {
                    Text("Time, then progress").tag(TapDisplay.timeFirst)
                    Text("Progress, then time").tag(TapDisplay.progressFirst)
                    Text("Progress only").tag(TapDisplay.progressOnly)
                }
                .font(.callout)
            }
            if let triple = settings.tripleTap {
                Toggle("Triple tap to tag activity", isOn: Binding(
                    get: { triple },
                    set: { value in daemon.change(serial) { $0.tripleTap = value } }))
                    .font(.callout)
            }
            if settings.goal == nil {
                Text("Sync once to read the watch's settings")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if settings.pending {
                Label("Applies at the next sync", systemImage: "clock.arrow.circlepath")
                    .font(.caption).foregroundStyle(Theme.coral)
            }
        }
        .card(tint: Theme.coral)
    }
}
