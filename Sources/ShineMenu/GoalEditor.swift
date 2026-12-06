import ShineKit
import SwiftUI

/// Chooses what the ring measures: a step goal kept here, or the points goal the
/// tracker itself understands.
struct GoalEditor: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String

    var body: some View {
        let steps = daemon.stepGoal(serial)
        let settings = daemon.settings(serial)
        VStack(alignment: .leading, spacing: 8) {
            Picker("Goal in", selection: Binding(
                get: { steps != nil },
                set: { daemon.setStepGoal($0 ? 10000 : nil, serial: serial) })
            ) {
                Text("Steps").tag(true)
                Text("Points").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let steps {
                stepper("\(steps.formatted()) steps a day", value: steps,
                        range: 500...50000, by: 500) { daemon.setStepGoal($0, serial: serial) }
                presets([5000, 8000, 10000, 12000], selected: steps) {
                    daemon.setStepGoal($0, serial: serial)
                }
                note("Your typical day: \(daemon.records(serial).averageSteps.formatted()) steps. "
                     + "The lights on the watch still follow its points goal.")
            } else if let points = settings.goal {
                stepper("\(points.formatted()) points a day", value: points,
                        range: 100...10000, by: 100) { value in
                    daemon.change(serial) { $0.goal = value }
                }
                presets([600, 1000, 1600], selected: points) { value in
                    daemon.change(serial) { $0.goal = value }
                }
                note(settings.pending ? "Goes to the watch at the next sync."
                     : "Shared with the lights on the watch.")
            } else {
                note("Sync once to read the watch's points goal.")
            }
            Divider()
            let sleep = daemon.sleepGoalMinutes
            Stepper(value: Binding(get: { sleep }, set: { daemon.setSleepGoalMinutes($0) }),
                    in: 240...720, step: 15) {
                Text("\(Duration.text(sleep)) of sleep a night")
                    .font(.callout.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .card(tint: Theme.coral)
    }

    private func stepper(
        _ title: String, value: Int, range: ClosedRange<Int>, by step: Int,
        set: @escaping (Int) -> Void
    ) -> some View {
        Stepper(value: Binding(get: { value }, set: set), in: range, step: step) {
            Text(title).font(.callout.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func presets(_ values: [Int], selected: Int, set: @escaping (Int) -> Void) -> some View {
        HStack {
            ForEach(values, id: \.self) { value in
                Button(value.formatted()) { set(value) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(selected == value ? Theme.violet : nil)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
