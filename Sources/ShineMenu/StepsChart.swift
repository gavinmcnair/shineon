import Charts
import ShineKit
import SwiftUI

struct StepsChart: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    let buckets: [StepsBucket]
    @Binding var period: Period
    @Binding var anchor: Date
    /// The day graph can show points by quarter hour, as the official app did.
    @AppStorage("dayGraphPoints") private var showPoints = false

    var body: some View {
        let interval = period == .forever
            ? extent : period.interval(containing: anchor)
        let earlier = daemon.neighbour(serial, period, of: anchor, earlier: true)
        let later = daemon.neighbour(serial, period, of: anchor, earlier: false)

        let points = period == .day && showPoints
        let shown = points ? daemon.quarterHours(serial, day: anchor) : buckets
        let unworn = period == .day ? daemon.report(serial, day: anchor).unworn : []

        // Bars are days only in these two, so only there can a daily goal be drawn.
        let goal: Int? = period == .week || period == .month
            ? daemon.goal(serial, on: min(Date(), interval.end - 1))
                .flatMap { $0.unit == .steps ? $0.value : nil }
            : nil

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
            Chart {
                // Behind the bars: when the tracker was off.
                ForEach(unworn, id: \.start) { off in
                    RectangleMark(
                        xStart: .value("Off", off.start), xEnd: .value("On", off.end))
                        .foregroundStyle(Theme.unworn)
                        .accessibilityLabel("Not worn")
                }
                ForEach(shown) { entry in
                    if points {
                        BarMark(
                            x: .value("Time", entry.start.addingTimeInterval(450)),
                            y: .value("Points", entry.steps), width: .fixed(2.2))
                            .foregroundStyle(Theme.bars)
                    } else {
                        BarMark(
                            x: .value("Time", entry.start, unit: period.bucket),
                            y: .value("Steps", entry.steps))
                            .foregroundStyle(Theme.bars)
                            .cornerRadius(3)
                    }
                }
                if let goal {
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .leading, spacing: 1) {
                            Text("goal").font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                }
            }
            // The whole period is shown, so the position of a bar says when it was.
            .chartXScale(domain: interval.start...interval.end)
            .chartXAxis { axis }
            .chartYScale(domain: 0...max(10, shown.map(\.steps).max() ?? 0, (goal ?? 0) * 11 / 10))
            // The whole column opens, so that a short bar is as easy to hit as a tall one.
            .chartOverlay { chart in
                GeometryReader { space in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { point in open(point, chart, space, within: interval) }
                }
            }
            .frame(height: 110)
            .padding(.leading, period == .forever ? 10 : 0)
            .overlay {
                if shown.allSatisfy({ $0.steps == 0 }) {
                    Text(shown.isEmpty ? "No data" : points ? "No points" : "No steps")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !unworn.isEmpty {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.unworn).frame(width: 9, height: 9)
                    Text("Not worn").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if period == .day {
                Button { showPoints.toggle() } label: {
                    Text(showPoints ? "Points per 15 minutes · show steps"
                         : "Steps per hour · show points")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    /// Switches to the day (or, from a year, the month) whose bar was clicked.
    private func open(
        _ point: CGPoint, _ chart: ChartProxy, _ space: GeometryProxy, within shown: DateInterval
    ) {
        guard let plot = chart.plotFrame,
              let date: Date = chart.value(atX: point.x - space[plot].origin.x),
              date >= shown.start, date < shown.end,
              let next = period.drillDown(date) else { return }
        anchor = next.start
        period = next.period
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
            .keyboardShortcut(symbol == "chevron.left" ? .leftArrow : .rightArrow, modifiers: [.command, .option])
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
