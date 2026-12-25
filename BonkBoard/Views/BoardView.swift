import SwiftUI
import UniformTypeIdentifiers

struct BoardView: View {
    @EnvironmentObject private var store: SoundStore
    @EnvironmentObject private var player: AudioPlayerService

    @State private var editing = false
    @State private var selection: Set<UUID> = []
    @State private var editTarget: Sound?
    @State private var pendingEdit: Sound?
    @State private var showFiles = false
    @State private var showMyInstants = false
    @State private var showRecord = false
    @State private var showBackup = false
    @State private var confirmDelete = false
    @State private var errorText: String?
    /// nil shows every button.
    @State private var folderID: UUID?
    @State private var folderPrompt: FolderPrompt?
    @State private var folderName = ""
    /// What a drag in progress is carrying, and the chip it is over.
    @State private var drag = DragState()

    private enum FolderPrompt: Identifiable {
        case new, rename(Folder), newFor(Set<UUID>)
        var id: String {
            switch self {
            case .new: return "new"
            case .rename(let f): return "rename-" + f.id.uuidString
            case .newFor: return "for-sounds"
            }
        }
    }

    private var visible: [Sound] { store.sounds(in: folderID) }

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 150), spacing: 14)]

    var body: some View {
        NavigationStack {
            Group {
                if store.sounds.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 0) {
                        folderBar
                        grid
                    }
                }
            }
            .background(Color(white: 0.11).ignoresSafeArea())
            .navigationTitle(editing && !selection.isEmpty ? "\(selection.count) Selected" : "Bonk Board")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(editing ? "Done" : "Edit") {
                        editing.toggle()
                        selection = []
                    }
                    .disabled(store.sounds.isEmpty && !editing)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if !player.playing.isEmpty {
                        Button { player.stopAll() } label: { Label("Stop all", systemImage: "stop.fill") }
                    }
                    Menu {
                        Button { player.stopAll(); showRecord = true } label: { Label("Record a Sound", systemImage: "mic") }
                        Button { showFiles = true } label: { Label("Import Files", systemImage: "folder") }
                        Button { showMyInstants = true } label: { Label("Import from MyInstants", systemImage: "globe") }
                        Button { folderName = ""; folderPrompt = .new } label: { Label("New Folder", systemImage: "folder.badge.plus") }
                        Divider()
                        Button { showBackup = true } label: { Label("Backup & Restore", systemImage: "icloud.and.arrow.up") }
                    } label: { Label("Add", systemImage: "plus") }
                }
            }
            .safeAreaInset(edge: .bottom) { if editing { selectionBar } }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
                importFiles(result)
            }
            .sheet(isPresented: $showMyInstants) { MyInstantsView(folderID: folderID) }
            .sheet(isPresented: $showBackup) { BackupView() }
            .sheet(isPresented: $showRecord, onDismiss: {
                // A fresh recording nearly always wants trimming: open it in the editor.
                editTarget = pendingEdit
                pendingEdit = nil
            }) { RecordView(folderID: folderID) { pendingEdit = $0 } }
            .sheet(item: $editTarget) { sound in EditSoundView(sound: sound) }
            .alert(folderPromptTitle, isPresented: Binding(get: { folderPrompt != nil }, set: { if !$0 { folderPrompt = nil } })) {
                TextField("Folder name", text: $folderName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { commitFolderPrompt() }
            }
            .confirmationDialog("Delete \(selection.count) button\(selection.count == 1 ? "" : "s")?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    for id in selection { player.stop(id) }
                    store.delete(selection)
                    selection = []
                }
            }
            .onChange(of: store.folders) { _, folders in
                if let folderID, !folders.contains(where: { $0.id == folderID }) { self.folderID = nil }
            }
            .alert("Import", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorText ?? "") }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Grid

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(visible) { sound in
                    cell(sound)
                }
            }
            .padding(16)
            if visible.isEmpty {
                Text("Nothing in this folder yet. Drag a button onto the folder’s name, or tap Edit to pick several.")
                    .font(.callout).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center).padding(32)
            }
        }
        // A drop on the gaps between buttons still ends the drag cleanly.
        .onDrop(of: [.plainText], delegate: EndDragDelegate(drag: $drag))
    }

    private func cell(_ sound: Sound) -> some View {
        let selected = selection.contains(sound.id)
        return VStack(spacing: 6) {
            ArcadeButton(color: Color(hex: sound.colorHex), playback: player.playback[sound.id]) {
                if editing {
                    if selected { selection.remove(sound.id) } else { selection.insert(sound.id) }
                } else {
                    player.play(sound, url: store.url(for: sound))
                }
            }
            .overlay(alignment: .topTrailing) {
                if editing {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, selected ? Color.blue : Color.black.opacity(0.35))
                        .allowsHitTesting(false)
                }
            }
            Text(sound.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
        }
        .opacity(drag.sound == sound.id ? 0.25 : 1)
        .contextMenu {
            // No menu while arranging, so a long press lifts the button straight away.
            if !editing {
                Button { editTarget = sound } label: { Label("Edit", systemImage: "pencil") }
                folderMenu(for: [sound.id], current: sound.folderID)
                Button(role: .destructive) { player.stop(sound.id); store.delete(sound) } label: { Label("Delete", systemImage: "trash") }
            }
        }
        .onDrag {
            drag = DragState(sound: sound.id)
            return NSItemProvider(object: sound.id.uuidString as NSString)
        }
        .onDrop(of: [.plainText], delegate: ReorderDelegate(target: sound.id, drag: $drag, store: store))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sound.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func folderMenu(for ids: Set<UUID>, current: UUID?? = nil) -> some View {
        Menu {
            Button { store.setFolder(nil, for: ids); selection = [] } label: {
                Label("None", systemImage: current == .some(nil) ? "checkmark" : "tray")
            }
            ForEach(store.folders) { folder in
                Button { store.setFolder(folder.id, for: ids); selection = [] } label: {
                    Label(folder.name, systemImage: current == .some(folder.id) ? "checkmark" : "folder")
                }
            }
            Divider()
            Button { folderName = ""; folderPrompt = .newFor(ids) } label: { Label("New Folder…", systemImage: "folder.badge.plus") }
        } label: { Label("Move to Folder", systemImage: "folder") }
    }

    /// Shown while editing: what to do with the ticked buttons.
    private var selectionBar: some View {
        HStack(spacing: 0) {
            folderMenu(for: selection).frame(maxWidth: .infinity).disabled(selection.isEmpty)
            Button {
                if let id = selection.first { editTarget = store.sounds.first { $0.id == id } }
            } label: { Label("Edit Button", systemImage: "pencil") }
            .frame(maxWidth: .infinity)
            .disabled(selection.count != 1)
            Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                .frame(maxWidth: .infinity)
                .disabled(selection.isEmpty)
        }
        .labelStyle(.titleAndIcon)
        .font(.footnote.weight(.semibold))
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) {
            Text(selection.isEmpty ? "Tap buttons to select them. Hold and drag to rearrange." : "")
                .font(.caption2).foregroundStyle(.secondary).offset(y: -16).allowsHitTesting(false)
        }
    }

    // MARK: - Folders

    /// Folder chips. Clipped, because a sideways scroller otherwise draws on under the
    /// strip the system keeps down the trailing edge of an iPhone Duo's cover display.
    private var folderBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", key: "all", selected: folderID == nil) { folderID = nil }
                    .onDrop(of: [.plainText], delegate: ChipDelegate(key: "all", drag: $drag) { id in store.setFolder(nil, for: [id]) })
                ForEach(store.folders) { folder in
                    chip(folder.name, key: folder.id.uuidString, selected: folderID == folder.id) { folderID = folder.id }
                        .opacity(drag.folder == folder.id ? 0.3 : 1)
                        .contextMenu {
                            Button { folderName = folder.name; folderPrompt = .rename(folder) } label: { Label("Rename", systemImage: "pencil") }
                            Button(role: .destructive) { store.deleteFolder(folder.id) } label: { Label("Delete Folder", systemImage: "trash") }
                        }
                        .onDrag {
                            drag = DragState(folder: folder.id)
                            return NSItemProvider(object: ("folder:" + folder.id.uuidString) as NSString)
                        }
                        .onDrop(of: [.plainText], delegate: ChipDelegate(key: folder.id.uuidString, drag: $drag, folderEntered: { moving in
                            withAnimation(.snappy(duration: 0.2)) { store.moveFolder(moving, before: folder.id) }
                        }) { id in store.setFolder(folder.id, for: [id]) })
                }
                chip("+ Folder", key: "new", selected: false, dashed: true) { folderName = ""; folderPrompt = .new }
                    .accessibilityLabel("New Folder")
                    .onDrop(of: [.plainText], delegate: ChipDelegate(key: "new", drag: $drag) { id in
                        folderName = ""
                        folderPrompt = .newFor([id])
                    })
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .clipped()
    }

    private func chip(_ title: String, key: String, selected: Bool, dashed: Bool = false, action: @escaping () -> Void) -> some View {
        let targeted = drag.overChip == key && drag.sound != nil
        return Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selected || targeted ? Color.black : Color.white.opacity(dashed ? 0.7 : 1))
                .background(Capsule().fill(targeted ? Color.yellow : (selected ? Color.white : Color.white.opacity(dashed ? 0 : 0.14))))
                .overlay(Capsule().strokeBorder(Color.white.opacity(dashed && !targeted ? 0.35 : 0), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .scaleEffect(targeted ? 1.12 : 1)
                .animation(.snappy(duration: 0.15), value: targeted)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var folderPromptTitle: String {
        if case .rename = folderPrompt { return "Rename Folder" }
        return "New Folder"
    }

    private func commitFolderPrompt() {
        switch folderPrompt {
        case .new:
            if let made = store.addFolder(named: folderName) { folderID = made.id }
        case .rename(let folder):
            store.renameFolder(folder.id, to: folderName)
        case .newFor(let ids):
            if let made = store.addFolder(named: folderName) {
                store.setFolder(made.id, for: ids)
                selection = []
            }
        case nil:
            break
        }
        folderPrompt = nil
    }

    // MARK: - Empty state and import

    private var emptyState: some View {
        VStack(spacing: 18) {
            ArcadeDome(color: Color(hex: Palette.colors[0].hex)).frame(width: 130, height: 130)
            Text("No sounds yet").font(.title2.bold()).foregroundStyle(.white)
            Text("Record one, add m4a, mp3 or wav files, or pull buttons straight from MyInstants.")
                .font(.callout).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
            Button("Record a Sound") { showRecord = true }.buttonStyle(.borderedProminent)
            Button("Import Files") { showFiles = true }.buttonStyle(.bordered)
            Button("Import from MyInstants") { showMyInstants = true }.buttonStyle(.bordered)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorText = error.localizedDescription
        case .success(let urls):
            var problems: [String] = []
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do { try store.importFile(at: url, folderID: folderID) } catch { problems.append(error.localizedDescription) }
            }
            if !problems.isEmpty { errorText = problems.joined(separator: "\n") }
        }
    }
}

// MARK: - Drag and drop

/// What the drag in progress is carrying. Drags never leave the app, so this is kept in
/// view state instead of being decoded from the item provider.
struct DragState: Equatable {
    var sound: UUID?
    var folder: UUID?
    /// The chip the drag is over, for its highlight.
    var overChip: String?
}

/// On a button: the dragged button takes this one's place as soon as it arrives, so the
/// others move out of the way while the finger is still down.
private struct ReorderDelegate: DropDelegate {
    let target: UUID
    @Binding var drag: DragState
    let store: SoundStore

    func dropEntered(info: DropInfo) {
        guard let moving = drag.sound, moving != target else { return }
        withAnimation(.snappy(duration: 0.22)) { store.move(moving, before: target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        drag = DragState()
        return true
    }
}

/// On a folder chip: a button dropped here is filed; another chip passing over reorders.
private struct ChipDelegate: DropDelegate {
    let key: String
    @Binding var drag: DragState
    var folderEntered: ((UUID) -> Void)?
    let soundDropped: (UUID) -> Void

    func dropEntered(info: DropInfo) {
        drag.overChip = key
        if let moving = drag.folder, moving.uuidString != key { folderEntered?(moving) }
    }

    func dropExited(info: DropInfo) {
        if drag.overChip == key { drag.overChip = nil }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        if let sound = drag.sound { soundDropped(sound) }
        drag = DragState()
        return true
    }
}

/// Anywhere else on the board: nothing moves, the drag just ends.
private struct EndDragDelegate: DropDelegate {
    @Binding var drag: DragState

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        drag = DragState()
        return true
    }
}
