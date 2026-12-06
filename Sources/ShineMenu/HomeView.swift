import ShineKit
import SwiftUI

struct HomeView: View {
    @ObservedObject var daemon: SyncDaemon
    let device: DeviceRecord
    @State var period = Period.day
    /// Nil while showing the present, so the panel follows the calendar past midnight.
    @State var pinned: Date?
    private var anchor: Date { pinned ?? Date() }
    private var anchorBinding: Binding<Date> {
        Binding(get: { anchor },
                set: { pinned = Calendar.current.isDateInToday($0) ? nil : $0 })
    }
    @State var editingGoal = false
    var openSettings: () -> Void = {}

    var body: some View {
        let buckets = daemon.steps(device.serial, period, containing: anchor)
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                Button { editingGoal.toggle() } label: { GoalRing(progress: progress) }
                    .buttonStyle(.plain)
                    .help("Change your goal")
                VStack(alignment: .leading, spacing: 2) {
                    Text(stepsTitle).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(buckets.reduce(0) { $0 + $1.steps }.formatted())
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.accent)
                    Button { editingGoal.toggle() } label: {
                        HStack(spacing: 4) {
                            Text(goalText)
                            Image(systemName: editingGoal ? "chevron.up" : "slider.horizontal.3")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .card(tint: Theme.violet)

            if editingGoal {
                GoalEditor(daemon: daemon, serial: device.serial)
            }

            StepsChart(daemon: daemon, serial: device.serial, buckets: buckets,
                       period: $period, anchor: anchorBinding)

            if period == .week {
                WeekCard(daemon: daemon, serial: device.serial, anchor: anchorBinding) {
                    period = .day
                }
            }

            switch period {
            case .day:
                DayDetails(daemon: daemon, serial: device.serial, day: anchor,
                           anchor: anchorBinding)
                    .id(Calendar.current.startOfDay(for: anchor))
            case .week, .month:
                PeriodSummary(daemon: daemon, serial: device.serial, period: period, anchor: anchor)
            case .year:
                calendar
                PeriodSummary(daemon: daemon, serial: device.serial, period: period, anchor: anchor)
            case .forever:
                calendar
                RecordsCard(daemon: daemon, serial: device.serial)
            }

            if !daemon.hasData(device.serial) {
                hint("No activity yet. Press Sync and tap your Shine.", "applewatch.radiowaves.left.and.right")
            } else if daemon.profile == nil {
                Button { openSettings() } label: {
                    hint("Add your height and weight to see distance and calories", "ruler")
                }
                .buttonStyle(.plain)
            }

            if let problem = device.problem {
                Text(problem).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    /// The weeks leading up to the end of what's on show, or to today.
    private var calendar: some View {
        let end = period == .year
            ? min(Date(), period.interval(containing: anchor).end - 1) : Date()
        return CalendarCard(daemon: daemon, serial: device.serial, end: end) { day in
            anchorBinding.wrappedValue = day
            period = .day
        }
    }

    private func hint(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .card(tint: Theme.teal)
            .contentShape(Rectangle())
    }

    /// The day the ring describes: the one on show, otherwise today.
    private var ringDay: Date { period == .day ? anchor : Date() }

    /// Totals from downloaded minutes. Not the tracker's own counter, which a sync
    /// around midnight can catch before it has reset.
    private var ringTotals: DayProgress? {
        Calendar.current.dateInterval(of: .day, for: ringDay)
            .flatMap { daemon.progress(device.serial, in: $0).first }
    }

    private var ringGoal: DailyGoal? { daemon.goal(device.serial, on: ringDay) }

    private var progress: Double? {
        ringGoal?.progress(steps: ringTotals?.steps ?? 0, points: ringTotals?.points ?? 0)
    }

    private var goalText: String {
        guard let goal = ringGoal else { return "Set a goal" }
        let when = Calendar.current.isDateInToday(ringDay) ? " today" : ""
        switch goal.unit {
        case .steps:
            return "\((ringTotals?.steps ?? 0).formatted()) of "
                + "\(goal.value.formatted()) steps\(when)"
        case .points:
            return "\(Points.shown(ringTotals?.points ?? 0).formatted()) of "
                + "\(Points.shown(goal.value).formatted()) points\(when)"
        }
    }

    /// Follows the graph's selection.
    private var stepsTitle: String {
        let calendar = Calendar.current
        switch period {
        case .forever: return "Steps ∞"
        case .day:
            if calendar.isDateInToday(anchor) { return "Steps today" }
            if calendar.isDateInYesterday(anchor) { return "Steps yesterday" }
            return "Steps " + anchor.formatted(.dateTime.weekday(.wide))
        default: return "Steps \(period.rawValue.lowercased())"
        }
    }

}

/// The Shine's face: twelve lights that fill as the day's goal is approached.
struct GoalRing: View {
    let progress: Double?

    var body: some View {
        let lit = Int(((progress ?? 0) * 12).rounded(.down))
        ZStack {
            ForEach(0..<12, id: \.self) { hour in
                Circle()
                    .fill(hour < lit ? AnyShapeStyle(Theme.accent)
                          : AnyShapeStyle(Color.primary.opacity(0.14)))
                    .frame(width: 8, height: 8)
                    .offset(y: -32)
                    .rotationEffect(.degrees(Double(hour) * 30))
            }
            Text(progress.map { "\(Int(($0 * 100).rounded(.down)))%" } ?? "–")
                .font(.system(.callout, design: .rounded).weight(.semibold))
        }
        .frame(width: 76, height: 76)
        .accessibilityElement()
        .accessibilityLabel("Goal progress")
    }
}
