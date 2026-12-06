import ShineKit
import SwiftUI

/// Measurements for calories and distance. They stay in the local database.
struct ProfileCard: View {
    @ObservedObject var daemon: SyncDaemon
    @State private var sex = Sex.female
    @State private var year = ""
    @State private var cm = ""
    @State private var feet = ""
    @State private var inches = ""
    @State private var weight = ""
    /// Set once a measurement is typed, so that merely changing units never
    /// rewrites what is stored with a rounded value.
    @State private var touched = false

    private var units: BodyUnits { daemon.bodyUnits }

    private var edited: Profile? {
        let thisYear = Calendar.current.component(.year, from: Date())
        guard let y = Int(year), (1900...thisYear).contains(y),
              let w = number(weight) else { return nil }
        let height: Double
        switch units {
        case .metric:
            guard let value = number(cm) else { return nil }
            height = value
        case .imperial:
            guard let f = Int(feet), let i = number(inches.isEmpty ? "0" : inches),
                  (0..<12).contains(i) else { return nil }
            height = Convert.cm(feet: f, inches: i)
        }
        let kg = units == .metric ? w : Convert.kg(pounds: w)
        guard (80...250).contains(height), (20...300).contains(kg) else { return nil }
        return Profile(sex: sex, birthYear: y, heightCm: height, weightKg: kg)
    }

    private var changed: Bool {
        guard let saved = daemon.profile else { return true }
        return touched || sex != saved.sex || Int(year) != saved.birthYear
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Units", selection: Binding(
                get: { units },
                set: { daemon.setBodyUnits($0); load() })
            ) {
                ForEach(BodyUnits.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Sex", selection: $sex) {
                ForEach(Sex.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            row("Birth year") { field($year) }
            if units == .metric {
                row("Height (cm)") { field(measured($cm)) }
                row("Weight (kg)") { field(measured($weight)) }
            } else {
                row("Height") {
                    field(measured($feet), width: 44)
                    Text("ft").font(.caption)
                    field(measured($inches), width: 44)
                    Text("in").font(.caption)
                }
                row("Weight (lb)") { field(measured($weight)) }
            }
            Picker("Distance in", selection: Binding(
                get: { daemon.distanceUnit }, set: { daemon.setDistanceUnit($0) })
            ) {
                ForEach(DistanceUnit.allCases) { Text($0.rawValue).tag($0) }
            }
            .font(.callout)
            HStack {
                Text("Used for calories and distance; kept on this Mac.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Save") {
                    if let edited { daemon.save(edited) }
                    touched = false
                }
                .controlSize(.small)
                .disabled(edited == nil || !changed)
            }
        }
        .card(tint: Theme.amber)
        .onAppear(perform: load)
    }

    private func load() {
        touched = false
        guard let p = daemon.profile else { return }
        sex = p.sex
        year = String(p.birthYear)
        cm = tidy(p.heightCm)
        let height = Convert.feetAndInches(cm: p.heightCm)
        feet = String(height.feet)
        inches = tidy(height.inches)
        weight = tidy(units == .metric ? p.weightKg : Convert.pounds(kg: p.weightKg))
    }

    private func tidy(_ value: Double) -> String { String(format: "%g", (value * 10).rounded() / 10) }

    /// Accepts a decimal comma as well as a point.
    private func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "."))
    }

    private func measured(_ text: Binding<String>) -> Binding<String> {
        Binding(get: { text.wrappedValue },
                set: { if $0 != text.wrappedValue { touched = true }; text.wrappedValue = $0 })
    }

    private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.callout)
            Spacer()
            content()
        }
    }

    private func field(_ text: Binding<String>, width: CGFloat = 80) -> some View {
        TextField("", text: text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: width)
    }
}
