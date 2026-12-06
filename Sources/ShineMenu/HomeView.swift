import ShineKit
import SwiftUI

struct HomeView: View {
    @ObservedObject var daemon: SyncDaemon
    let device: DeviceRecord
    @State var period = Period.day
    /// Nil while showing the present, so the panel follows the calendar past midnight.
    @State private var pinned: Date?
    private var anchor: Date { pinned ?? Date() }
    private var anchorBinding: Binding<Date> {
        Binding(get: { anchor },
                set: { pinned = Calendar.current.isDateInToday($0) ? nil : $0 })
    }
    @State var editingGoal = false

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

            if period == .day {
                DayDetails(report: daemon.report(device.serial, day: anchor),
                           distance: daemon.distanceUnit)
            }

            if let problem = device.problem {
                Text(problem).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    /// Raw points in today's downloaded minutes. Not the tracker's own counter,
    /// which a sync around midnight can catch before it has reset.
    private var pointsToday: Int { daemon.pointsToday(device.serial) }

    private var progress: Double? {
        if let goal = daemon.stepGoal(device.serial) {
            return Double(daemon.stepsToday(device.serial)) / Double(goal)
        }
        guard let goal = device.goalPoints, goal > 0 else { return nil }
        return Double(pointsToday) / Double(goal)
    }

    private var goalText: String {
        if let goal = daemon.stepGoal(device.serial) {
            return "\(daemon.stepsToday(device.serial).formatted()) of "
                + "\(goal.formatted()) steps today"
        }
        guard let goal = device.goalPoints else { return "Set a goal" }
        return "\(Points.shown(pointsToday).formatted()) of "
            + "\(Points.shown(goal).formatted()) points today"
    }

    /// Follows the graph's selection; "today" only while today is what's shown.
    private var stepsTitle: String {
        switch period {
        case .forever: return "Steps ∞"
        case .day: return Calendar.current.isDateInToday(anchor) ? "Steps today" : "Steps day"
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
