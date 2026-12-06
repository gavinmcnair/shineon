import Charts
import ShineKit
import SwiftUI

/// Totals and sleep for a week, month or year.
struct PeriodSummary: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    let period: Period
    let anchor: Date
    @State private var loaded: (key: String, reports: [(day: Date, report: DayReport)])?

    private var key: String {
        "\(serial) \(period.rawValue) \(period.interval(containing: anchor).start)"
    }
    /// Empty until this period's own figures arrive; a refresh keeps them meanwhile.
    private var reports: [(day: Date, report: DayReport)] {
        loaded?.key == key ? loaded?.reports ?? [] : []
    }

    var body: some View {
        content
            .task(id: "\(key) \(daemon.revision)") {
                let wanted = key
                let found = await daemon.reports(serial, in: period.interval(containing: anchor))
                if !Task.isCancelled { loaded = (wanted, found) }
            }
    }

    @ViewBuilder private var content: some View {
        let km = reports.compactMap(\.report.distanceKm).reduce(0, +)
        let calories = reports.compactMap(\.report.calories).reduce(0, +)
        let active = reports.flatMap(\.report.activities).reduce(0) { $0 + $1.duration } / 60
        let days = daemon.progress(serial, in: period.interval(containing: anchor))
        let walked = days.filter { $0.steps > 0 }
        let nights = reports.compactMap { day, report -> (day: Date, minutes: Int)? in
            let total = report.sleep.reduce(0) { $0 + $1.asleepMinutes }
            return total > 0 ? (day, total) : nil
        }

        VStack(spacing: 10) {
            HStack(spacing: 10) {
                StatTile("Daily average",
                         (walked.isEmpty ? 0 : walked.reduce(0) { $0 + $1.steps } / walked.count)
                             .formatted(), "shoeprints.fill", Theme.violet)
                StatTile("Goals reached", "\(days.filter(\.met).count) days", "target", Theme.amber)
            }
            if reports.contains(where: { $0.report.distanceKm != nil }) {
                HStack(spacing: 10) {
                    StatTile("Distance", daemon.distanceUnit.format(km: km), "figure.walk",
                             Theme.teal)
                    StatTile("Calories", "\(Int(calories).formatted()) kcal", "flame.fill",
                             Theme.coral)
                }
            }
            HStack(spacing: 10) {
                StatTile("Points",
                         Points.shown(days.reduce(0) { $0 + $1.points }).formatted(),
                         "sparkles", Theme.violet)
                if active >= 1 {
                    StatTile("Time active", Duration.text(Int(active)), "figure.run", Theme.amber)
                }
            }
            if !nights.isEmpty { sleep(nights) }
            if loaded?.key != key {
                ProgressView("Adding up…").controlSize(.small).font(.caption)
            }
            weight
        }
    }

    private func sleep(_ nights: [(day: Date, minutes: Int)]) -> some View {
        let goal = daemon.sleepGoalMinutes
        let average = nights.reduce(0) { $0 + $1.minutes } / nights.count
        let reached = nights.filter { $0.minutes >= goal }.count
        return VStack(alignment: .leading, spacing: 6) {
            Label("Sleep", systemImage: "moon.stars.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.violet)
            InfoRow("Average night", Duration.text(average))
            InfoRow("Goal reached", "\(reached) of \(nights.count) nights")
            if nights.count > 1 {
                InfoRow("Shortest, longest",
                        "\(Duration.text(nights.map(\.minutes).min() ?? 0)) · "
                            + Duration.text(nights.map(\.minutes).max() ?? 0))
            }
            Chart {
                ForEach(nights, id: \.day) { night in
                    BarMark(
                        x: .value("Night", night.day, unit: .day),
                        y: .value("Hours", Double(night.minutes) / 60))
                        .foregroundStyle(Theme.violet.opacity(night.minutes >= goal ? 1 : 0.5))
                        .cornerRadius(2)
                }
                RuleMark(y: .value("Goal", Double(goal) / 60))
                    .foregroundStyle(Theme.amber)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .chartXScale(domain: domain)
            .chartXAxis(.hidden)
            .frame(height: 70)
        }
        .card(tint: Theme.violet)
    }

    @ViewBuilder private var weight: some View {
        let entries = daemon.weighIns(in: period.interval(containing: anchor))
        if !entries.isEmpty {
            let imperial = daemon.bodyUnits == .imperial
            let value = { (kg: Double) in imperial ? Convert.pounds(kg: kg) : kg }
            let all = entries.map { value($0.kg) }
            let unit = imperial ? "lb" : "kg"
            let goal = daemon.weightGoalKg.map(value)
            let low = min(all.min() ?? 0, goal ?? .infinity)
            let high = max(all.max() ?? 0, goal ?? 0)
            VStack(alignment: .leading, spacing: 6) {
                Label("Weight", systemImage: "scalemass.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.teal)
                InfoRow("Low, average, high", String(
                    format: "%.1f · %.1f · %.1f %@", all.min() ?? 0,
                    all.reduce(0, +) / Double(all.count), all.max() ?? 0, unit))
                Chart {
                    ForEach(entries) { entry in
                        LineMark(x: .value("When", entry.at), y: .value(unit, value(entry.kg)))
                            .foregroundStyle(Theme.teal)
                        PointMark(x: .value("When", entry.at), y: .value(unit, value(entry.kg)))
                            .foregroundStyle(Theme.teal)
                    }
                    if let goal {
                        RuleMark(y: .value("Goal", goal))
                            .foregroundStyle(Theme.amber)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartXScale(domain: domain)
                .chartYScale(domain: (low - 1)...(high + 1))
                .chartXAxis(.hidden)
                .frame(height: 70)
            }
            .card(tint: Theme.teal)
        }
    }

    private var domain: ClosedRange<Date> {
        let interval = period.interval(containing: anchor)
        return interval.start...interval.end
    }
}
