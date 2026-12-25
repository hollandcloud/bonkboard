import SwiftUI

struct EditSoundView: View {
    @EnvironmentObject private var store: SoundStore
    @EnvironmentObject private var player: AudioPlayerService
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Sound
    @State private var start: Double
    @State private var end: Double
    @State private var peaks: [Float] = []
    @State private var confirmDelete = false

    init(sound: Sound) {
        _draft = State(initialValue: sound)
        _start = State(initialValue: sound.effectiveStart)
        _end = State(initialValue: sound.effectiveEnd)
    }

    private var trimmed: Sound {
        var s = draft
        s.trimStart = start
        s.trimEnd = end >= draft.duration - 0.01 ? nil : end
        return s
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        ArcadeButton(color: Color(hex: draft.colorHex), playback: player.playback[draft.id]) {
                            player.play(trimmed, url: store.url(for: draft))
                        }
                            .frame(width: 120, height: 120)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Name") {
                    TextField("Name", text: $draft.name)
                }
                Section("Colour") {
                    ColorPalettePicker(selection: $draft.colorHex)
                }
                if !store.folders.isEmpty {
                    Section {
                        Picker("Folder", selection: $draft.folderID) {
                            Text("None").tag(UUID?.none)
                            ForEach(store.folders) { folder in Text(folder.name).tag(UUID?.some(folder.id)) }
                        }
                    }
                }
                Section {
                    TrimView(peaks: peaks, duration: draft.duration, start: $start, end: $end, tint: Color(hex: draft.colorHex))
                        .listRowInsets(EdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8))
                    HStack {
                        Text("Start \(time(start))")
                        Spacer()
                        Text("Plays \(time(end - start))").foregroundStyle(.secondary)
                        Spacer()
                        Text("End \(time(end))")
                    }
                    .font(.footnote.monospacedDigit())
                    HStack {
                        Button { player.play(trimmed, url: store.url(for: draft)) } label: { Label("Preview", systemImage: "play.fill") }
                        Spacer()
                        Button("Reset") { start = 0; end = draft.duration }
                            .disabled(start < 0.001 && end > draft.duration - 0.001)
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text("Trim")
                } footer: {
                    Text("Drag the handles. The file itself isn’t changed, so you can always reset.")
                }
                Section {
                    Button("Delete Sound", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("Edit Button")
            .inlineTitle()
            .keepsNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { player.stop(draft.id); dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var s = trimmed
                        s.name = s.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : s.name
                        player.stop(s.id)
                        store.update(s)
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Delete “\(draft.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { player.stop(draft.id); store.delete(draft); dismiss() }
            }
            .task { peaks = await Waveform.peaks(of: store.url(for: draft)) }
        }
    }

    private func time(_ t: Double) -> String { String(format: "%.2fs", max(0, t)) }
}
