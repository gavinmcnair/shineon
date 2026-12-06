import ShineKit
import SwiftUI

/// One night: how long against the goal, and its shape from bedtime to waking.
struct SleepCard: View {
    let night: SleepSession
    let goalMinutes: Int
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("Sleep", systemImage: "moon.stars.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.violet)
                if night.manual {
                    Text("edited").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: edit) { Image(systemName: "pencil") }
                    .buttonStyle(.borderless)
                    .help("Correct this night")
            }
            HStack(alignment: .firstTextBaseline) {
                Text(Duration.text(night.asleepMinutes))
                    .font(.system(.title2, design: .rounded).weight(.bold))
                Text("of \(Duration.text(goalMinutes))").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("Quality \(night.quality)").font(.caption.weight(.semibold))
            }
            GeometryReader { space in
                let share = min(1, Double(night.asleepMinutes) / Double(max(1, goalMinutes)))
                Capsule().fill(Color.primary.opacity(0.12))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Theme.accent).frame(width: space.size.width * share)
                    }
            }
            .frame(height: 5)
            Hypnogram(stages: night.stages)
                .frame(height: 30)
            let awake = night.stages.filter { $0 == .awake }.count
            if awake > 0 {
                Text("Awake \(Duration.text(awake)) during the night")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            HStack {
                Text(time(night.start))
                Spacer()
                legend(Theme.violet, "Deep \(Duration.text(night.deepMinutes))")
                legend(Theme.teal, "Light \(Duration.text(night.lightMinutes))")
                Spacer()
                Text(time(night.end))
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .card(tint: Theme.violet)
    }

    private func legend(_ colour: Color, _ text: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(colour).frame(width: 6, height: 6)
            Text(text)
        }
    }

    private func time(_ value: Date) -> String { value.formatted(date: .omitted, time: .shortened) }
}

/// Deep sleep drawn tallest, light shorter, wakefulness as a low amber mark.
struct Hypnogram: View {
    let stages: [SleepStage]

    var body: some View {
        Canvas { context, size in
            guard !stages.isEmpty else { return }
            let width = size.width / CGFloat(stages.count)
            var start = 0
            for i in 1...stages.count where i == stages.count || stages[i] != stages[start] {
                let (height, colour): (CGFloat, Color)
                switch stages[start] {
                case .deep: (height, colour) = (1, Theme.violet)
                case .light: (height, colour) = (0.62, Theme.teal)
                case .awake: (height, colour) = (0.22, Theme.amber)
                }
                context.fill(
                    Path(CGRect(
                        x: CGFloat(start) * width, y: size.height * (1 - height),
                        width: CGFloat(i - start) * width + 0.5, height: size.height * height)),
                    with: .color(colour))
                start = i
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityLabel("Sleep stages through the night")
    }
}

enum Duration {
    static func text(_ minutes: Int) -> String { "\(minutes / 60)h \(minutes % 60)m" }
}
