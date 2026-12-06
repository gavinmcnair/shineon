import ShineKit
import SwiftUI

/// Distance, calories, activities and sleep for the day on show. Draws nothing when
/// there is nothing to say.
struct DayDetails: View {
    let report: DayReport
    let distance: DistanceUnit

    var body: some View {
        if let km = report.distanceKm, let calories = report.calories {
            HStack(spacing: 10) {
                tile("Distance", distance.format(km: km), "figure.walk", Theme.teal)
                tile("Calories", "\(Int(calories).formatted()) kcal", "flame.fill", Theme.coral)
            }
        }
        if !report.activities.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(report.activities) { session in
                    InfoRow(
                        "\(time(session.start))  \(session.tag?.rawValue ?? "Activity")",
                        "\(Int(session.duration / 60)) min · \(session.steps.formatted()) steps")
                }
            }
            .card(tint: Theme.amber)
        }
        ForEach(report.sleep) { night in
            VStack(alignment: .leading, spacing: 5) {
                InfoRow("Sleep  \(time(night.start)) – \(time(night.end))",
                        duration(night.asleepMinutes))
                InfoRow("Quality", "\(night.quality) / 100")
                InfoRow("Deep / light",
                        "\(duration(night.deepMinutes)) / \(duration(night.lightMinutes))")
            }
            .card(tint: Theme.violet)
        }
    }

    private func tile(_ title: String, _ value: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(tint)
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold))
        }
        .card(tint: tint)
    }

    private func time(_ value: Date) -> String { value.formatted(date: .omitted, time: .shortened) }

    private func duration(_ minutes: Int) -> String { "\(minutes / 60)h \(minutes % 60)m" }
}
