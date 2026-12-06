import ShineKit
import SwiftUI

/// The week containing the chosen day as seven small faces, with the current streak.
struct WeekCard: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    @Binding var anchor: Date
    /// Opens a day on the graph.
    let open: () -> Void

    var body: some View {
        let calendar = Calendar.current
        let week = calendar.dateInterval(of: .weekOfYear, for: anchor)
            ?? DateInterval(start: anchor, duration: 7 * 86400)
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
        let found = Dictionary(
            daemon.progress(serial, in: week).map { (calendar.startOfDay(for: $0.day), $0) },
            uniquingKeysWith: { a, _ in a })
        let records = daemon.records(serial)

        VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    Button {
                        anchor = day
                        open()
                    } label: {
                        VStack(spacing: 4) {
                            MiniRing(progress: found[day]?.progress ?? 0)
                            Text(day.formatted(.dateTime.weekday(.narrow)))
                                .font(.caption2.weight(
                                    calendar.isDate(day, inSameDayAs: anchor) ? .bold : .regular))
                                .foregroundStyle(
                                    calendar.isDate(day, inSameDayAs: anchor) ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(day > Date())
                    .opacity(day > Date() ? 0.35 : 1)
                    .help(help(day, found[day]))
                }
            }
            HStack {
                Label(streak(records.streak), systemImage: "flame.fill")
                    .foregroundStyle(records.streak > 0 ? Theme.coral : .secondary)
                Spacer()
                Text("\(days.filter { found[$0]?.met == true }.count) of 7 goals")
                    .foregroundStyle(.secondary)
            }
            .font(.caption.weight(.semibold))
        }
        .card(tint: Theme.coral)
    }

    private func streak(_ days: Int) -> String {
        switch days {
        case 0: return "No streak yet"
        case 1: return "1 day streak"
        default: return "\(days) day streak"
        }
    }

    private func help(_ day: Date, _ progress: DayProgress?) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day().month())
        guard let progress else { return "\(date): no data" }
        return "\(date): \(progress.steps.formatted()) steps"
    }
}

/// The goal ring in miniature; a full one is solid in the middle.
struct MiniRing: View {
    let progress: Double

    var body: some View {
        let lit = Int((progress * 12).rounded(.down))
        ZStack {
            ForEach(0..<12, id: \.self) { hour in
                Circle()
                    .fill(hour < lit ? AnyShapeStyle(Theme.accent)
                          : AnyShapeStyle(Color.primary.opacity(0.14)))
                    .frame(width: 3.6, height: 3.6)
                    .offset(y: -13)
                    .rotationEffect(.degrees(Double(hour) * 30))
            }
            if progress >= 1 {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .frame(width: 31, height: 31)
        .accessibilityLabel("\(Int(progress * 100)) percent of goal")
    }
}

/// All-time achievements, shown with the forever graph.
struct RecordsCard: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    @State private var distance: String?
    @State private var sleep: String?
    @State private var habits: [(String, String)] = []
    @State private var counted = false

    var body: some View {
        let records = daemon.records(serial)
        VStack(alignment: .leading, spacing: 5) {
            Label("Personal bests", systemImage: "trophy.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.amber)
            if let best = records.bestDay {
                InfoRow("Best day", "\(best.steps.formatted()) · "
                    + best.day.formatted(.dateTime.day().month(.abbreviated).year()))
            }
            if let week = records.bestWeek {
                InfoRow("Best week", "\(week.steps.formatted()) · "
                    + week.start.formatted(.dateTime.day().month(.abbreviated).year()))
            }
            InfoRow("Typical day", "\(records.averageSteps.formatted()) steps")
            InfoRow("Longest streak", plural(records.longestStreak))
            InfoRow("Goals reached", plural(records.daysMet))
            if let distance { InfoRow("Distance walked", distance) }
            if let sleep { InfoRow("Typical night", sleep) }
            ForEach(habits, id: \.0) { InfoRow($0.0, $0.1) }
            if !counted {
                Text("Adding up distance and sleep…").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .card(tint: Theme.amber)
        .task(id: "\(serial) \(daemon.revision)") {
            let all = await daemon.lifetime(serial)
            if Task.isCancelled { return }
            distance = all.km.map { daemon.distanceUnit.format(km: $0) }
            sleep = all.averageSleep.map(Duration.text)
            var found: [(String, String)] = []
            if let busiest = Patterns.busiestWeekday(daemon.progress(serial)) {
                found.append(("Busiest day", Calendar.current.weekdaySymbols[busiest.weekday - 1]
                              + "s · " + busiest.steps.formatted()))
            }
            if let usual = Patterns.bedtimes(all.nights) {
                found.append(("Usual sleep", clock(usual.bed) + " – " + clock(usual.wake)))
                found.append(("Bedtime varies by", "\(usual.spread) min"))
            }
            habits = found
            counted = true
        }
    }

    private func clock(_ minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    private func plural(_ days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }
}
