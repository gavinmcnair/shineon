import ShineKit
import SwiftUI

/// Measurements for calories and distance. They stay in the local database.
struct ProfileCard: View {
    @ObservedObject var daemon: SyncDaemon
    @State private var sex = Sex.female
    @State private var year = ""
    @State private var height = ""
    @State private var weight = ""

    private var edited: Profile? {
        let thisYear = Calendar.current.component(.year, from: Date())
        guard let y = Int(year), (1900...thisYear).contains(y),
              let h = Double(height), (80...250).contains(h),
              let w = Double(weight), (20...300).contains(w) else { return nil }
        return Profile(sex: sex, birthYear: y, heightCm: h, weightKg: w)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Sex", selection: $sex) {
                ForEach(Sex.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            field("Birth year", $year)
            field("Height (cm)", $height)
            field("Weight (kg)", $weight)
            HStack {
                Text("Used for calories and distance; kept on this Mac.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Save") { if let edited { daemon.save(edited) } }
                    .controlSize(.small)
                    .disabled(edited == nil || edited == daemon.profile)
            }
        }
        .card(tint: Theme.amber)
        .onAppear {
            guard let p = daemon.profile else { return }
            sex = p.sex
            year = String(p.birthYear)
            height = String(format: "%g", p.heightCm)
            weight = String(format: "%g", p.weightKg)
        }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(title).font(.callout)
            Spacer()
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
        }
    }
}
