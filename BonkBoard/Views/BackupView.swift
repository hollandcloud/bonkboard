import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @EnvironmentObject private var store: SoundStore
    @EnvironmentObject private var backups: BackupManager
    @EnvironmentObject private var player: AudioPlayerService
    @Environment(\.dismiss) private var dismiss

    private enum Picking { case folder, restore }
    @State private var picking: Picking?
    @State private var restoreTarget: Backup.Entry?
    @State private var externalRestore: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Folder", value: backups.folderName ?? "Not chosen")
                    Button(backups.hasFolder ? "Change Folder" : "Choose iCloud Drive Folder") { picking = .folder }
                } header: {
                    Text("Where backups go")
                } footer: {
                    Text("Pick or create a folder in iCloud Drive. Each backup is a dated folder holding your audio files and button settings.")
                }
                Section {
                    Button {
                        Task { await backups.backUp(store: store) }
                    } label: {
                        Label("Back Up Now", systemImage: "icloud.and.arrow.up")
                    }
                    .disabled(!backups.hasFolder || backups.busy || store.sounds.isEmpty)
                    if let last = backups.lastBackup {
                        LabeledContent("Last backup", value: last.formatted(date: .abbreviated, time: .shortened))
                    }
                    if backups.busy { ProgressView() }
                    if let message = backups.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Restore") {
                    ForEach(backups.entries) { entry in
                        Button {
                            restoreTarget = entry
                        } label: {
                            VStack(alignment: .leading) {
                                Text(entry.url.lastPathComponent.replacingOccurrences(of: Backup.prefix, with: ""))
                                Text("\(entry.count) sounds").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(backups.busy)
                    }
                    Button("Restore From Another Folder…") { picking = .restore }.disabled(backups.busy)
                }
            }
            .navigationTitle("Backup & Restore")
            .inlineTitle()
            .keepsNavigationBar()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
                          allowedContentTypes: [.folder]) { result in
                let mode = picking
                picking = nil
                guard case .success(let url) = result else { return }
                if mode == .folder { backups.setFolder(url) } else { externalRestore = url }
            }
            .confirmationDialog("Replace all \(store.sounds.count) buttons with this backup?",
                                isPresented: Binding(get: { restoreTarget != nil || externalRestore != nil },
                                                     set: { if !$0 { restoreTarget = nil; externalRestore = nil } }),
                                titleVisibility: .visible) {
                Button("Replace Everything", role: .destructive) {
                    let entry = restoreTarget, external = externalRestore
                    restoreTarget = nil
                    externalRestore = nil
                    player.stopAll()
                    Task {
                        if let entry { await backups.restore(entry.url, into: store) }
                        else if let external { await backups.restore(external, into: store, scopeURL: external) }
                    }
                }
            } message: {
                Text("Buttons that aren’t in the backup are removed.")
            }
            .onAppear { backups.refresh() }
        }
    }
}
