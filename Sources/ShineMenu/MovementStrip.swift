import ShineKit
import SwiftUI

/// How much the tracker moved around a stretch of sleep, to set its ends by eye.
/// The chosen span is shaded, grey where the tracker was off; tall bars are restless
/// minutes.
struct MovementStrip: View {
    let minutes: [Minute]
    let window: DateInterval
    let chosen: (start: Date, end: Date)

    var body: some View {
        VStack(spacing: 2) {
            Canvas { context, size in
                func x(_ date: Date) -> CGFloat {
                    size.width * CGFloat(date.timeIntervalSince(window.start) / window.duration)
                }
                let left = max(0, x(chosen.start)), right = min(size.width, x(chosen.end))
                if right > left {
                    context.fill(
                        Path(CGRect(x: left, y: 0, width: right - left, height: size.height)),
                        with: .color(Theme.violet.opacity(0.22)))
                }
                for off in Wear.unworn(minutes) {
                    context.fill(
                        Path(CGRect(x: x(off.start), y: 0, width: x(off.end) - x(off.start),
                                    height: size.height)),
                        with: .color(Theme.unworn))
                }
                let width = max(0.7, size.width / CGFloat(window.duration / 60))
                for minute in minutes {
                    let spread = minute.variance >= 10000
                        ? (minute.steps > 0 ? 1 : 0.5) : min(1, Double(minute.variance) / 400)
                    let height = max(1, CGFloat(spread) * size.height)
                    context.fill(
                        Path(CGRect(x: x(minute.start), y: size.height - height,
                                    width: width, height: height)),
                        with: .color(spread < 0.13 ? Theme.teal : Theme.amber))
                }
            }
            .frame(height: 34)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
            HStack {
                Text(time(window.start))
                Spacer()
                Text(minutes.isEmpty ? "Nothing recorded here" : "movement")
                Spacer()
                Text(time(window.end))
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement()
        .accessibilityLabel("Movement recorded around this time")
    }

    private func time(_ value: Date) -> String { value.formatted(date: .omitted, time: .shortened) }
}
