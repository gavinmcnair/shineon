import AppKit
import ShineKit
import SwiftUI

/// A tidy picture of one day, to paste wherever the user likes.
struct ShareCard: View {
    let day: Date
    let steps: Int
    let progress: Double?
    let details: [(String, String)]

    var body: some View {
        VStack(spacing: 12) {
            Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.headline)
            GoalRing(progress: progress).scaleEffect(1.5).frame(height: 120)
            Text(steps.formatted())
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.accent)
            Text("steps").font(.caption).foregroundStyle(.secondary)
            VStack(spacing: 5) {
                ForEach(details, id: \.0) { InfoRow($0.0, $0.1) }
            }
        }
        .padding(24)
        .frame(width: 300)
        .background(Color(red: 0.11, green: 0.10, blue: 0.15))
        .environment(\.colorScheme, .dark)
    }

    @MainActor func copyToPasteboard() -> Bool {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 2
        guard let image = renderer.nsImage else { return false }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.writeObjects([image])
    }
}

extension SyncDaemon {
    func shareCard(_ serial: String, day: Date) -> ShareCard {
        let report = report(serial, day: day)
        let totals = Calendar.current.dateInterval(of: .day, for: day)
            .flatMap { progress(serial, in: $0).first }
        var details: [(String, String)] = []
        if let km = report.distanceKm { details.append(("Distance", distanceUnit.format(km: km))) }
        if let kcal = report.calories {
            details.append(("Calories", "\(Int(kcal).formatted()) kcal"))
        }
        let asleep = report.sleep.reduce(0) { $0 + $1.asleepMinutes }
        if asleep > 0 { details.append(("Sleep", Duration.text(asleep))) }
        return ShareCard(day: day, steps: totals?.steps ?? 0, progress: totals?.progress,
                         details: details)
    }
}
