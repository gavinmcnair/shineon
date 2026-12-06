import ShineKit
import SwiftUI

/// The gestures and habits that make the tracker useful, folded away until wanted.
struct TipsCard: View {
    @ObservedObject var daemon: SyncDaemon
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open.toggle() } label: {
                HStack {
                    Label("How your Shine works", systemImage: "questionmark.circle.fill")
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                tip("hand.tap", "Tap",
                    "Tap it firmly, twice, to see your progress and the time.")
                tip(daemon.tapMeans == .sleep ? "moon.zzz" : "figure.run", "Triple tap",
                    daemon.tapMeans == .sleep
                    ? "When you go to bed, and again when you wake up, to mark your night."
                    : "At the start of an exercise, or during it, to tag it as "
                    + "\(daemon.tapMeans.rawValue.lowercased()).")
                tip("applewatch", "Wearing it",
                    "On the wrist for most things. Clipped to a shoe it counts cycling "
                    + "better, and can suit running and football.")
                tip("moon.zzz", "Sleep",
                    "Just wear it to bed. Sync soon after getting up, while still "
                    + "wearing it, for the truest waking time.")
                tip("arrow.triangle.2.circlepath", "Syncing",
                    "Press Sync and keep it near the Mac. A tap often helps it be found.")
                tip("battery.100percent", "Battery",
                    "A CR2032 lasts months. After changing it, sync straight away.")
            }
        }
        .font(.callout)
        .card(tint: Theme.teal)
    }

    private func tip(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(Theme.teal).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold))
                Text(text).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
