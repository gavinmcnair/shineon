import ShineKit
import SwiftUI

/// Adds or changes a weighing, with the goal beside it.
struct WeightEditor: View {
    @ObservedObject var daemon: SyncDaemon
    let existing: WeighIn?
    @State var when: Date
    @State private var text = ""
    @State private var goal = ""
    let done: () -> Void

    private var imperial: Bool { daemon.bodyUnits == .imperial }
    private var unit: String { imperial ? "lb" : "kg" }

    private func kg(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let kg = imperial ? Convert.kg(pounds: value) : value
        return (20...300).contains(kg) ? kg : nil
    }

    private func shown(_ kg: Double) -> String {
        String(format: "%g", ((imperial ? Convert.pounds(kg: kg) : kg) * 10).rounded() / 10)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(existing == nil ? "Log weight" : "Correct weight").font(.callout.weight(.semibold))
            HStack {
                Text("Weight (\(unit))")
                Spacer()
                field($text)
            }
            DatePicker("When", selection: $when, in: ...Date())
            HStack {
                Text("Goal (\(unit))")
                Spacer()
                field($goal)
            }
            if let target = kg(goal), let now = kg(text) {
                let difference = (imperial ? Convert.pounds(kg: now - target) : now - target)
                Text(abs(difference) < 0.5 ? "At your goal"
                     : "\(difference > 0 ? "Lose" : "Gain") \(String(format: "%.1f", abs(difference))) \(unit)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if let existing {
                    ConfirmDelete {
                        daemon.deleteWeighIn(existing.id)
                        done()
                    }
                }
                Spacer()
                Button("Cancel", action: done)
                Button("Save") {
                    if let value = kg(text) {
                        daemon.save(WeighIn(id: existing?.id ?? UUID(), at: when, kg: value))
                    }
                    daemon.setWeightGoalKg(kg(goal))
                    done()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(kg(text) == nil || (!goal.isEmpty && kg(goal) == nil))
            }
            .controlSize(.small)
        }
        .font(.callout)
        .card(tint: Theme.teal)
        .onAppear {
            if let value = existing?.kg ?? daemon.latestWeighIn?.kg ?? daemon.profile?.weightKg {
                text = shown(value)
            }
            if let target = daemon.weightGoalKg { goal = shown(target) }
        }
    }

    private func field(_ value: Binding<String>) -> some View {
        TextField("", text: value)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 80)
    }
}

/// Adds or changes a note of something eaten.
struct MealEditor: View {
    @ObservedObject var daemon: SyncDaemon
    let existing: Meal?
    @State var when: Date
    @State private var name = ""
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(existing == nil ? "Log food" : "Correct food").font(.callout.weight(.semibold))
            TextField("What did you eat?", text: $name)
                .textFieldStyle(.roundedBorder)
            DatePicker("When", selection: $when, in: ...Date())
            HStack {
                if let existing {
                    ConfirmDelete {
                        daemon.deleteMeal(existing.id)
                        done()
                    }
                }
                Spacer()
                Button("Cancel", action: done)
                Button("Save") {
                    daemon.save(Meal(id: existing?.id ?? UUID(), at: when, name: trimmed))
                    done()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty)
            }
            .controlSize(.small)
        }
        .font(.callout)
        .card(tint: Theme.amber)
        .onAppear { name = existing?.name ?? "" }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}
