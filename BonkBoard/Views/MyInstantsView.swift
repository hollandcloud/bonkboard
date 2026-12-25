import AVFoundation
import SwiftUI

struct MyInstantsView: View {
    @EnvironmentObject private var store: SoundStore
    @Environment(\.dismiss) private var dismiss

    /// The folder new buttons are filed in: the one the board is showing.
    var folderID: UUID?

    @State private var query = ""
    @State private var results: [Instant] = []
    @State private var loading = false
    @State private var status: String?
    @State private var adding: Set<String> = []
    @State private var preview: AVPlayer?
    @State private var previewing: String?
    @State private var searchTask: Task<Void, Never>?

    private let client = MyInstantsClient()
    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if loading { ProgressView().padding(.top, 40) }
                if let status, !loading { Text(status).foregroundStyle(.secondary).padding(.top, 40).padding(.horizontal) }
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(results) { instant in
                        cell(instant)
                    }
                }
                .padding(16)
            }
            .navigationTitle("MyInstants")
            .inlineTitle()
            .keepsNavigationBar()
            .searchable(text: $query, prompt: "Search, or paste a myinstants.com link")
            .onSubmit(of: .search) { run() }
            .onChange(of: query) { _, new in if new.isEmpty { run() } }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { preview?.pause(); dismiss() } }
            }
            .task { run() }
        }
        .preferredColorScheme(.dark)
    }

    private func cell(_ instant: Instant) -> some View {
        let added = store.contains(sourceURL: instant.audioURL.absoluteString)
        return VStack(spacing: 6) {
            ArcadeButton(color: Color(hex: Palette.normalize(instant.colorHex) ?? Palette.colors[0].hex), lit: previewing == instant.id) {
                togglePreview(instant)
            }
            Text(instant.title)
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
            Button {
                add(instant)
            } label: {
                if adding.contains(instant.id) {
                    ProgressView()
                } else {
                    Label(added ? "Added" : "Add", systemImage: added ? "checkmark" : "plus")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(added || adding.contains(instant.id))
        }
    }

    private func run() {
        searchTask?.cancel()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        loading = true
        status = nil
        searchTask = Task {
            do {
                let found = text.isEmpty ? try await client.trending() : try await client.find(text)
                if Task.isCancelled { return }
                results = found
                status = found.isEmpty ? "No sounds found." : nil
            } catch {
                if Task.isCancelled { return }
                results = []
                status = "MyInstants couldn’t be reached. \(error.localizedDescription)"
            }
            loading = false
        }
    }

    private func togglePreview(_ instant: Instant) {
        preview?.pause()
        if previewing == instant.id { previewing = nil; return }
        let p = AVPlayer(url: instant.audioURL)
        preview = p
        previewing = instant.id
        p.play()
    }

    private func add(_ instant: Instant) {
        adding.insert(instant.id)
        Task {
            defer { adding.remove(instant.id) }
            do {
                let file = try await client.download(instant)
                defer { try? FileManager.default.removeItem(at: file) }
                try store.importFile(at: file, name: instant.title, colorHex: instant.colorHex, sourceURL: instant.audioURL.absoluteString, folderID: folderID)
            } catch {
                status = "“\(instant.title)” couldn’t be added. \(error.localizedDescription)"
            }
        }
    }
}
