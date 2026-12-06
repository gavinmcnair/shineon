import ShineKit
import SwiftUI

/// Recent weeks as a field of small lights, one a day. Clicking one opens that day.
struct CalendarCard: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    /// The last day to show.
    let end: Date
    let open: (Date) -> Void

    private static let size: CGFloat = 12
    private static let gap: CGFloat = 2
    private static let weeks = 20

    var body: some View {
        let calendar = HeatCalendar(daemon.progress(serial), ending: end, count: Self.weeks)
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "calendar")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.violet)
            months(calendar)
            HStack(spacing: Self.gap) {
                ForEach(calendar.weeks.indices, id: \.self) { index in
                    VStack(spacing: Self.gap) {
                        ForEach(calendar.weeks[index]) { square($0) }
                    }
                }
            }
            HStack(spacing: 3) {
                Text("Less")
                ForEach(0..<5) { swatch($0) }
                Text("More · bright means goal met").lineLimit(1)
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .card(tint: Theme.violet)
    }

    private var title: String {
        Calendar.current.isDateInToday(end) ? "Last \(Self.weeks) weeks"
            : "\(Self.weeks) weeks to "
                + end.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// A month's name over the first week that starts in it.
    private func months(_ calendar: HeatCalendar) -> some View {
        let starts = calendar.weeks.compactMap(\.first?.day)
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(height: 12)
            ForEach(starts.indices, id: \.self) { i in
                if i > 0, !Calendar.current.isDate(starts[i], equalTo: starts[i - 1],
                                                   toGranularity: .month) {
                    Text(starts[i].formatted(.dateTime.month(.abbreviated)))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize()
                        .offset(x: CGFloat(i) * (Self.size + Self.gap))
                }
            }
        }
    }

    @ViewBuilder private func square(_ cell: HeatCalendar.Cell) -> some View {
        if cell.isFuture {
            Color.clear.frame(width: Self.size, height: Self.size)
        } else {
            let label = cell.day.formatted(.dateTime.weekday().day().month()) + ": "
                + (cell.level == 0 ? "nothing recorded" : "\(cell.steps.formatted()) steps")
            Button { open(cell.day) } label: { swatch(cell.level) }
                .buttonStyle(.plain)
                .help(label)
                .accessibilityLabel(label)
        }
    }

    /// One hue, fainter to stronger.
    private func swatch(_ level: Int) -> some View {
        let strength = [0, 0.25, 0.48, 0.75, 1.0][level]
        return RoundedRectangle(cornerRadius: 3)
            .fill(level == 0 ? Color.primary.opacity(0.08) : Theme.violet.opacity(strength))
            .frame(width: Self.size, height: Self.size)
    }
}
