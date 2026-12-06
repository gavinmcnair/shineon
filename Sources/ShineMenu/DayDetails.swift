import ShineKit
import SwiftUI

/// The one thing being added or corrected on the day view.
enum DayEdit: Equatable {
    case session(SessionDraft)
    case weight(WeighIn?, Date)
    case meal(Meal?, Date)
}

/// Distance, calories, sleep and the day's story, with ways to add to and correct it.
struct DayDetails: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    let day: Date
    @Binding var anchor: Date
    @State var editing: DayEdit?
    @State private var copied = false

    var body: some View {
        let report = daemon.report(serial, day: day)
        // While adding or correcting, show only that, so it can't open out of sight.
        if editing != nil {
            editor
        } else {
            summary(report)
        }
    }

    @ViewBuilder private func summary(_ report: DayReport) -> some View {
        // In the morning, last night is the news.
        let morning = Calendar.current.isDateInToday(day)
            && Calendar.current.component(.hour, from: Date()) < 12
        VStack(spacing: 10) {
            if morning { nights(report) }
            if Calendar.current.isDateInToday(day) {
                pace
                remaining
            }
            if let km = report.distanceKm, let calories = report.calories {
                HStack(spacing: 10) {
                    StatTile("Distance", daemon.distanceUnit.format(km: km), "figure.walk",
                             Theme.teal)
                    StatTile("Calories", "\(Int(calories).formatted()) kcal", "flame.fill",
                             Theme.coral)
                        .help(food ?? "")
                }
            }
            WeekCard(daemon: daemon, serial: serial, anchor: $anchor) {}
            if !morning { nights(report) }
            let events = daemon.timeline(serial, day: day)
            if !events.isEmpty {
                timeline(events)
            }
            additions(report)
            if report.distanceKm != nil || !report.sleep.isEmpty { share }
        }
    }

    @ViewBuilder private func nights(_ report: DayReport) -> some View {
        if let span = report.suggestedSleep { suggestion(span) }
        ForEach(report.sleep) { night in
            SleepCard(night: night, goalMinutes: daemon.sleepGoalMinutes) {
                editing = .session(SessionDraft(
                    subject: .sleep, start: night.start, end: night.end,
                    original: DateInterval(start: night.start, end: night.end)))
            }
        }
    }

    private func suggestion(_ span: DateInterval) -> some View {
        let from = span.start.formatted(date: .omitted, time: .shortened)
        let to = span.end.formatted(date: .omitted, time: .shortened)
        return VStack(alignment: .leading, spacing: 6) {
            Label("Were you asleep?", systemImage: "moon.zzz.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.violet)
            Text("No night was detected, but you were quiet from \(from) to \(to).")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Yes, add it") {
                    daemon.correct(
                        Correction(subject: .sleep, start: span.start, end: span.end),
                        serial: serial)
                }
                Button("Adjust…") {
                    editing = .session(SessionDraft(subject: .sleep, start: span.start,
                                                    end: span.end))
                }
                Spacer()
                Button("No") {
                    daemon.correct(
                        Correction(subject: .sleep, start: span.start, end: span.end,
                                   removed: true),
                        serial: serial)
                }
                .buttonStyle(.borderless)
            }
            .controlSize(.small)
        }
        .card(tint: Theme.violet)
    }

    @ViewBuilder private var editor: some View {
        switch editing {
        case .session(let draft):
            SessionEditor(daemon: daemon, serial: serial, draft: draft) { editing = nil }
                .id(draft.original?.start ?? draft.start)
        case .weight(let entry, let when):
            WeightEditor(daemon: daemon, existing: entry, when: when) { editing = nil }
                .id(entry?.id)
        case .meal(let entry, let when):
            MealEditor(daemon: daemon, existing: entry, when: when) { editing = nil }
                .id(entry?.id)
        case nil:
            EmptyView()
        }
    }

    /// Today against the same time on recent days.
    @ViewBuilder private var pace: some View {
        if let usual = daemon.usualSteps(serial), usual >= 200 {
            let today = Calendar.current.dateInterval(of: .day, for: day)
                .flatMap { daemon.progress(serial, in: $0).first?.steps } ?? 0
            let difference = today - usual
            Label(abs(difference) < 100 ? "About your usual pace"
                  : "\(abs(difference).formatted()) steps "
                    + (difference > 0 ? "ahead of" : "behind") + " your usual by now",
                  systemImage: difference >= 0 ? "arrow.up.right" : "arrow.down.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(difference >= 0 ? Theme.teal : Theme.amber)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// What would finish off today's goal.
    @ViewBuilder private var remaining: some View {
        let today = Calendar.current.dateInterval(of: .day, for: day)
            .flatMap { daemon.progress(serial, in: $0).first }
        if let goal = daemon.goal(serial, on: day),
           let left = Remaining(goal: goal, steps: today?.steps ?? 0, points: today?.points ?? 0) {
            VStack(alignment: .leading, spacing: 6) {
                Label("To reach today's goal", systemImage: "target")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.teal)
                switch left {
                case .points(let walk, let run, let swim):
                    HStack {
                        way("figure.walk", walk, "walking")
                        way("figure.run", run, "running")
                        way("figure.pool.swim", swim, "swimming")
                    }
                case .steps(let steps, let minutes):
                    InfoRow("\(steps.formatted()) steps to go", "about \(minutes) min walking")
                }
            }
            .card(tint: Theme.teal)
        }
    }

    private func way(_ symbol: String, _ minutes: Int, _ name: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).foregroundStyle(Theme.teal)
            Text(minutes >= 60 ? Duration.text(minutes) : "\(minutes) min")
                .font(.system(.callout, design: .rounded).weight(.semibold))
            Text(name).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var food: String? {
        guard let profile = daemon.profile else { return nil }
        let calendar = Calendar.current
        let food = profile.restingFood(
            age: calendar.component(.year, from: day) - profile.birthYear,
            day: calendar.ordinality(of: .day, in: .era, for: day) ?? 0)
        return "Just resting, you burn about \(food.count) \(food.name) a day"
    }

    private func timeline(_ events: [TimelineEvent]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("Your day", systemImage: "list.bullet")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.amber)
            ForEach(events) { TimelineRow(daemon: daemon, event: $0) { editing = $0 } }
        }
        .card(tint: Theme.amber)
    }

    private func additions(_ report: DayReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Add").font(.caption).foregroundStyle(.secondary)
                add("Sleep", "moon") { newSleep(nap: !report.sleep.isEmpty) }
                add("Activity", "figure.run") { newActivity() }
                add("Weight", "scalemass") { editing = .weight(nil, moment) }
                add("Food", "fork.knife") { editing = .meal(nil, moment) }
            }
            ForEach([Correction.Subject.sleep, .activity], id: \.self) { subject in
                if daemon.hasCorrections(serial, subject, on: day) {
                    Button { undo(subject) } label: {
                        Label("Undo \(subject.rawValue) corrections",
                              systemImage: "arrow.uturn.backward").font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var share: some View {
        Button {
            copied = daemon.shareCard(serial, day: day).copyToPasteboard()
        } label: {
            Label(copied ? "Copied: paste it anywhere" : "Copy this day as a picture",
                  systemImage: copied ? "checkmark" : "square.on.square")
                .font(.caption)
        }
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func add(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).font(.caption) }
            .buttonStyle(.bordered)
            .controlSize(.small)
    }

    /// Now if the day shown is today, otherwise its noon.
    private var moment: Date {
        Calendar.current.isDateInToday(day)
            ? Date() : Calendar.current.startOfDay(for: day) + 43200
    }

    /// Last night (23:00 to 07:00), or an early afternoon nap if there is one already;
    /// never ending in the future.
    private func newSleep(nap: Bool) {
        let midnight = Calendar.current.startOfDay(for: day)
        let end = min(midnight + (nap ? 14.5 : 7) * 3600, Date())
        let start = nap ? end - 1800 : min(midnight - 3600, end - 3600)
        editing = .session(SessionDraft(subject: .sleep, start: start, end: end))
    }

    private func newActivity() {
        let midnight = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.isDateInToday(day) ? Date() : midnight + 12.5 * 3600
        editing = .session(SessionDraft(
            subject: .activity, start: end - 1800, end: end, kind: .walk))
    }

    private func undo(_ subject: Correction.Subject) {
        daemon.undoCorrections(serial, subject, on: day)
        editing = nil
    }
}

struct StatTile: View {
    let title: String, value: String, symbol: String
    let tint: Color

    init(_ title: String, _ value: String, _ symbol: String, _ tint: Color) {
        (self.title, self.value, self.symbol, self.tint) = (title, value, symbol, tint)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(tint)
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .card(tint: tint)
    }
}
