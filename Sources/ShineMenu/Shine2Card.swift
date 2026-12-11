import ShineKit
import SwiftUI

/// The Shine 2's own features, as in the official app: show my Shine, one alarm with
/// an early-wake window, and the move reminder.
struct Shine2Card: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    /// Shown instead of the stored settings, for previews.
    var sample: (ShineAlarm, MoveReminder)?

    var body: some View {
        let alarm = sample?.0 ?? daemon.alarm(serial)
        let move = sample?.1 ?? daemon.moveReminder(serial)
        VStack(alignment: .leading, spacing: 10) {
            Button {
                daemon.show(serial: serial)
            } label: {
                Label("Show my Shine", systemImage: "sparkles")
            }
            .help("Lights up this tracker, to find it or tell it apart")

            Divider()
            Toggle(isOn: Binding(
                get: { alarm.enabled },
                set: { on in update { $0.enabled = on } })
            ) {
                Label("Alarm", systemImage: "alarm")
            }
            if alarm.enabled {
                HStack {
                    Text("Time").font(.callout)
                    Spacer()
                    TimeField(hour: alarm.hour, minute: alarm.minute) { h, m in
                        update { $0.hour = h; $0.minute = m }
                    }
                }
                Picker("Repeat", selection: Binding(
                    get: { alarm.daily }, set: { daily in update { $0.daily = daily } })
                ) {
                    Text("Every day").tag(true)
                    Text("Once").tag(false)
                }
                .font(.callout)
                Picker("Wake me up early", selection: Binding(
                    get: { alarm.window }, set: { w in update { $0.window = w } })
                ) {
                    ForEach(ShineAlarm.windows, id: \.self) { minutes in
                        Text(minutes == 0 ? "Off" : "Up to \(minutes) min").tag(minutes)
                    }
                }
                .font(.callout)
                .help("Goes off up to this much earlier if you're stirring, so you wake "
                    + "in light sleep")
                if !alarm.daily, let fires = alarm.fires {
                    Text("Goes off \(fires.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Divider()
            Toggle(isOn: Binding(
                get: { move.enabled },
                set: { on in updateMove { $0.enabled = on } })
            ) {
                Label("Move reminder", systemImage: "figure.walk")
            }
            if move.enabled {
                HStack {
                    Text("From").font(.callout)
                    Spacer()
                    TimeField(hour: move.startHour, minute: move.startMinute) { h, m in
                        updateMove { $0.startHour = h; $0.startMinute = m }
                    }
                    Text("to").font(.callout)
                    TimeField(hour: move.endHour, minute: move.endMinute) { h, m in
                        updateMove { $0.endHour = h; $0.endMinute = m }
                    }
                }
                Picker("After sitting still for", selection: Binding(
                    get: { move.interval }, set: { n in updateMove { $0.interval = n } })
                ) {
                    ForEach(MoveReminder.intervals, id: \.self) { Text("\($0) min").tag($0) }
                }
                .font(.callout)
            }
            Text("A triple tap means \u{201C}\(daemon.tapMeans.rawValue)\u{201D} (change it "
                + "under Display and alerts); the tracker's triple-tap light follows it.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if daemon.shine2Pending(serial) {
                Label("Sending to the tracker", systemImage: "clock.arrow.circlepath")
                    .font(.caption).foregroundStyle(Theme.coral)
            }
        }
        .card(tint: Theme.violet)
    }

    private func update(_ edit: (inout ShineAlarm) -> Void) {
        var alarm = daemon.alarm(serial)
        edit(&alarm)
        daemon.setAlarm(serial, alarm)
    }

    private func updateMove(_ edit: (inout MoveReminder) -> Void) {
        var move = daemon.moveReminder(serial)
        edit(&move)
        daemon.setMoveReminder(serial, move)
    }
}

/// An hour and minute, edited with the system's time field.
struct TimeField: View {
    let hour: Int
    let minute: Int
    let changed: (Int, Int) -> Void

    var body: some View {
        DatePicker("", selection: Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                changed(parts.hour ?? hour, parts.minute ?? minute)
            }),
            displayedComponents: .hourAndMinute)
        .labelsHidden()
        .datePickerStyle(.field)
        .fixedSize()
    }
}
