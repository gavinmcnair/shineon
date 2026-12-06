import SwiftUI

/// Animation state for the menu bar icon. Kept apart from the daemon so that each
/// frame redraws only the icon.
@MainActor
final class IconSpinner: ObservableObject {
    @Published private(set) var frame: Int?
    /// What to show when not spinning, and any text beside it.
    @Published var face = ShineIcon.menuBar
    @Published var caption: String?
    private var task: Task<Void, Never>?
    private var wanted = false

    func start() {
        wanted = true
        guard task == nil else { return }
        task = Task {
            var tick = 0
            // A sync can be over in a second; always show at least two turns.
            while wanted || tick < 24 {
                frame = tick % 12
                tick += 1
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            frame = nil
            task = nil
        }
    }

    func stop() { wanted = false }
}

struct MenuBarIcon: View {
    @ObservedObject var spinner: IconSpinner

    var body: some View {
        Image(nsImage: spinner.frame.map { ShineIcon.spinning[$0] } ?? spinner.face)
        if let caption = spinner.caption { Text(caption) }
    }
}
