import Charts
import ShineKit
import SwiftUI

struct StepsChart: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    let buckets: [StepsBucket]
    @Binding var period: Period
    @Binding var anchor: Date

    var body: some View {
        let interval = period == .forever
            ? extent : period.interval(containing: anchor)
        let earlier = daemon.neighbour(serial, period, of: anchor, earlier: true)
        let later = daemon.neighbour(serial, period, of: anchor, earlier: false)

        VStack(spacing: 8) {
            Picker("Period", selection: $period) {
                ForEach(Period.allCases) { Text($0 == .forever ? "∞" : $0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack {
                arrow("chevron.left", to: earlier)
                Spacer()
                Text(title(interval)).font(.caption.weight(.semibold))
                Spacer()
                arrow("chevron.right", to: later)
            }
            Chart(buckets) { entry in
                BarMark(
                    x: .value("Time", entry.start, unit: period.bucket),
                    y: .value("Steps", entry.steps))
                    .foregroundStyle(Theme.bars)
                    .cornerRadius(3)
            }
            // The whole period is shown, so the position of a bar says when it was.
            .chartXScale(domain: interval.start...interval.end)
            .chartXAxis { axis }
            .chartYScale(domain: 0...max(10, buckets.map(\.steps).max() ?? 0))
            .frame(height: 110)
            .overlay {
                if buckets.allSatisfy({ $0.steps == 0 }) {
                    Text(buckets.isEmpty ? "No data" : "No steps")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .card()
    }

    /// The months from the first bar to the last.
    private var extent: DateInterval {
        let first = buckets.first?.start ?? anchor
        let end = Calendar.current.dateInterval(of: .month, for: buckets.last?.start ?? anchor)?.end
        return DateInterval(start: first, end: max(end ?? first, first))
    }

    private func arrow(_ symbol: String, to date: Date?) -> some View {
        Button { if let date { anchor = date } } label: { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .disabled(date == nil)
    }

    private func title(_ interval: DateInterval) -> String {
        let start = interval.start
        let last = interval.end.addingTimeInterval(-1)
        switch period {
        case .day:
            return start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        case .week:
            return start.formatted(.dateTime.day().month(.abbreviated)) + " – "
                + last.formatted(.dateTime.day().month(.abbreviated).year())
        case .month: return start.formatted(.dateTime.month(.wide).year())
        case .year: return start.formatted(.dateTime.year())
        case .forever:
            return start.formatted(.dateTime.month(.abbreviated).year()) + " – "
                + last.formatted(.dateTime.month(.abbreviated).year())
        }
    }

    /// A mark per bar, so that each label can be centred under its own column; only
    /// every `every`th one is labelled.
    private var axis: some AxisContent {
        let every: Int
        let format: Date.FormatStyle
        switch period {
        case .day: (every, format) = (6, .dateTime.hour())
        case .week: (every, format) = (1, .dateTime.weekday(.abbreviated))
        case .month: (every, format) = (7, .dateTime.day())
        case .year: (every, format) = (1, .dateTime.month(.narrow))
        case .forever: (every, format) = (4, .dateTime.month(.abbreviated).year(.twoDigits))
        }
        return AxisMarks(values: .stride(by: period.bucket)) { value in
            if value.index % every == 0 {
                AxisGridLine()
                AxisValueLabel(format: format, centered: true, collisionResolution: .disabled)
            }
        }
    }
}
