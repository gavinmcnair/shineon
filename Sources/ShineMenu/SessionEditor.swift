import ShineKit
import SwiftUI

/// What is being added or corrected.
struct SessionDraft: Equatable {
    var subject: Correction.Subject
    var start: Date
    var end: Date
    var kind: ActivityKind?
    /// The span as it is now; nil for a new entry.
    var original: DateInterval?

    var valid: Bool {
        let length = end.timeIntervalSince(start)
        return length >= 60 && length <= 20 * 3600 && end <= Date().addingTimeInterval(60)
    }
}

/// Edits one night or activity in place. Nothing recorded by the tracker changes;
/// a correction is kept beside it and can be undone.
struct SessionEditor: View {
    @ObservedObject var daemon: SyncDaemon
    let serial: String
    @State var draft: SessionDraft
    let opened: DateInterval
    let done: () -> Void

    init(daemon: SyncDaemon, serial: String, draft: SessionDraft, done: @escaping () -> Void) {
        self.daemon = daemon
        self.serial = serial
        _draft = State(initialValue: draft)
        opened = DateInterval(start: draft.start, end: max(draft.end, draft.start))
        self.done = done
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.callout.weight(.semibold))
            if draft.subject == .activity {
                Picker("Activity", selection: $draft.kind) {
                    Text("Not tagged").tag(ActivityKind?.none)
                    ForEach(ActivityKind.manualChoices) {
                        Text($0.rawValue).tag(ActivityKind?.some($0))
                    }
                }
                if let kind = draft.kind {
                    Text("Best worn: \(kind.wearOn)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if draft.subject == .sleep {
                // Fixed from where editing began, so it holds still while times change.
                let window = DateInterval(start: opened.start - 7200, end: opened.end + 7200)
                MovementStrip(
                    minutes: daemon.minutes(serial, in: window), window: window,
                    chosen: (draft.start, draft.end))
            }
            DatePicker(draft.subject == .sleep ? "Fell asleep" : "Started", selection: $draft.start)
            DatePicker(draft.subject == .sleep ? "Woke up" : "Finished", selection: $draft.end)
            let clash = daemon.overlapsAnother(serial, draft)
            if !draft.valid {
                warning("It must end after it starts, within 20 hours, and not in the future.")
            } else if clash {
                warning("That overlaps another \(draft.subject.rawValue) entry.")
            }
            HStack {
                if let original = draft.original {
                    ConfirmDelete {
                        daemon.correct(
                            Correction(subject: draft.subject, start: original.start,
                                       end: original.end, removed: true),
                            serial: serial, replacing: original)
                        done()
                    }
                }
                Spacer()
                Button("Cancel", action: done)
                Button("Save") {
                    daemon.correct(
                        Correction(subject: draft.subject, start: draft.start, end: draft.end,
                                   kind: draft.kind),
                        serial: serial, replacing: draft.original)
                    done()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.valid || clash)
            }
            .controlSize(.small)
        }
        .card(tint: draft.subject == .sleep ? Theme.violet : Theme.amber)
    }

    private func warning(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(Theme.coral)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        let what = draft.subject == .sleep ? "sleep" : "activity"
        return draft.original == nil ? "Add \(what)" : "Correct \(what)"
    }
}
