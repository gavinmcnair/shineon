import SwiftUI

/// Delete that asks again in place; a separate alert would close the panel.
struct ConfirmDelete: View {
    let delete: () -> Void
    @State private var asking = false

    var body: some View {
        if asking {
            Button("Really delete", role: .destructive, action: delete).foregroundStyle(.red)
            Button("Keep") { asking = false }
        } else {
            Button("Delete…", role: .destructive) { asking = true }
        }
    }
}
