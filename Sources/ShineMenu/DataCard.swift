import AppKit
import ShineKit
import SwiftUI
import UniformTypeIdentifiers

/// Backups and exports. The user picks every destination; nothing is sent anywhere.
struct DataCard: View {
    @ObservedObject var daemon: SyncDaemon

    private static let backupType = UTType(filenameExtension: "shinebackup") ?? .data

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { saveBackup() } label: {
                    Label("Export…", systemImage: "square.and.arrow.up")
                }
                Button { openBackup() } label: {
                    Label("Import…", systemImage: "square.and.arrow.down")
                }
                Spacer()
                Button("CSV…") { saveCSV() }
            }
            .controlSize(.small)
            Text("A backup holds your history, Shines and measurements. Importing only "
                + "adds what's missing.")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Show daily backups") {
                try? FileManager.default.createDirectory(
                    at: AutoBackup.folder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(AutoBackup.folder)
            }
            .buttonStyle(.link)
            .font(.caption)
            if let notice = daemon.dataNotice {
                Text(notice).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(tint: Theme.violet)
    }

    private func saveBackup() {
        let panel = NSSavePanel()
        let day = Date().formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = "Shine backup \(day).shinebackup"
        panel.allowedContentTypes = [Self.backupType]
        show(panel) { daemon.exportBackup(to: $0) }
    }

    private func openBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.backupType]
        show(panel) { daemon.importBackup(from: $0) }
    }

    private func saveCSV() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export here"
        show(panel) { daemon.exportCSV(to: $0) }
    }

    /// A menu bar app is not active by default, so bring the dialog to the front.
    private func show(_ panel: NSSavePanel, then use: @escaping @MainActor (URL) -> Void) {
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.level = .modalPanel
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in use(url) }
        }
    }
}
