import ShineKit
import SwiftUI

/// A tracker's name with a pencil beside it; editing happens in place.
struct EditableName: View {
    @ObservedObject var daemon: SyncDaemon
    let device: DeviceRecord
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if editing {
                TextField("Name", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                    .focused($focused)
                    .onSubmit(save)
                    .onExitCommand { editing = false }
                button("checkmark.circle.fill", "Save name", action: save)
                button("xmark.circle", "Cancel") { editing = false }
            } else {
                Text(device.nickname).font(.headline).lineLimit(1)
                button("pencil", "Rename") {
                    draft = device.nickname
                    editing = true
                    focused = true
                }
            }
        }
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .help(help)
            .accessibilityLabel(help)
    }

    private func save() {
        daemon.rename(device.serial, to: draft.trimmingCharacters(in: .whitespacesAndNewlines))
        editing = false
    }
}
