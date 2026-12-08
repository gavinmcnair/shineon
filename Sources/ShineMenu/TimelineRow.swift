import ShineKit
import SwiftUI

/// One line of the day's story. Entries the user can change open their editor.
struct TimelineRow: View {
    @ObservedObject var daemon: SyncDaemon
    let event: TimelineEvent
    let edit: (DayEdit) -> Void

    var body: some View {
        if let change {
            Button { edit(change) } label: { row.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help("Click to correct")
        } else {
            row
        }
    }

    private var row: some View {
        let (symbol, colour, title, detail) = content
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(event.at.formatted(date: .omitted, time: .shortened))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
            Image(systemName: symbol).foregroundStyle(colour).frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout)
                if let detail {
                    Text(detail).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var content: (String, Color, String, String?) {
        switch event.kind {
        case .woke(let night):
            return ("sun.horizon.fill", Theme.violet, "Woke up",
                    "after \(Duration.text(night.asleepMinutes)) asleep")
        case .activity(let session, let intensity):
            let title = session.tag?.rawValue
                ?? (session.isShortWalk ? "Short walk" : "\(intensity.rawValue) activity")
            let parts = [
                "\(Int(session.duration / 60)) min",
                event.distanceKm.map { daemon.distanceUnit.format(km: $0) },
                "\(session.steps.formatted()) steps",
                "\(Points.shown(session.points).formatted()) pts",
                session.manual ? "edited" : nil,
            ]
            return (symbol(session.tag), Theme.amber, title,
                    parts.compactMap { $0 }.joined(separator: " · "))
        case .goalReached:
            return ("target", Theme.coral, "Goal reached!", nil)
        case .streak(let days):
            return ("flame.fill", Theme.coral, "\(days) day streak", "Keep it going")
        case .weighed(let entry):
            let value = daemon.bodyUnits == .imperial
                ? String(format: "%.1f lb", Convert.pounds(kg: entry.kg))
                : String(format: "%.1f kg", entry.kg)
            return ("scalemass.fill", Theme.teal, "Weighed \(value)", nil)
        case .ate(let meal):
            return ("fork.knife", Theme.amber, meal.name, nil)
        case .notWorn(let off):
            let until = off.end.formatted(date: .omitted, time: .shortened)
            return ("circle.slash", .secondary, "Not worn",
                    "until \(until) · \(Duration.text(Int(off.duration / 60)))")
        case .zoneChanged(let minutes):
            let hours = String(format: "%g", Double(abs(minutes)) / 60)
            return ("globe", Theme.teal,
                    "Clocks went \(minutes > 0 ? "forward" : "back") \(hours) h", nil)
        }
    }

    private var change: DayEdit? {
        switch event.kind {
        case .activity(let s, _):
            return .session(SessionDraft(
                subject: .activity, start: s.start, end: s.end, kind: s.tag,
                original: DateInterval(start: s.start, end: s.end)))
        case .weighed(let entry): return .weight(entry, entry.at)
        case .ate(let meal): return .meal(meal, meal.at)
        default: return nil
        }
    }

    private func symbol(_ kind: ActivityKind?) -> String {
        switch kind {
        case .run: return "figure.run"
        case .cycle: return "figure.outdoor.cycle"
        case .swim: return "figure.pool.swim"
        case .walk: return "figure.walk"
        case .tennis: return "figure.tennis"
        case .basketball: return "figure.basketball"
        case .soccer: return "figure.soccer"
        case .yoga: return "figure.yoga"
        case .dancing: return "figure.dance"
        case .sleep: return "moon.fill"
        case nil: return "figure.mixed.cardio"
        }
    }
}
