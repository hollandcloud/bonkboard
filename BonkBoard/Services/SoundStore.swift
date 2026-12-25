import AVFoundation
import Foundation

/// The library: library.json plus the audio files in Sounds/, both under one root folder.
@MainActor
final class SoundStore: ObservableObject {
    static let audioExtensions = Sound.audioExtensions

    @Published private(set) var sounds: [Sound] = []
    @Published private(set) var folders: [Folder] = []
    let root: URL

    var soundsDir: URL { root.appendingPathComponent("Sounds", isDirectory: true) }
    var libraryURL: URL { root.appendingPathComponent("library.json") }

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: soundsDir, withIntermediateDirectories: true)
        load()
    }

    func url(for sound: Sound) -> URL { soundsDir.appendingPathComponent(sound.fileName) }

    func load() {
        guard let data = try? Data(contentsOf: libraryURL),
              let library = try? JSONDecoder().decode(Library.self, from: data) else { return }
        sounds = library.sounds
        folders = library.folders
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Library(sounds: sounds, folders: folders)) else { return }
        try? data.write(to: libraryURL, options: .atomic)
    }

    /// Copies an audio file into the library and adds a button for it.
    @discardableResult
    func importFile(at source: URL, name: String? = nil, colorHex: String? = nil, sourceURL: String? = nil, folderID: UUID? = nil) throws -> Sound {
        let ext = source.pathExtension.lowercased()
        guard Self.audioExtensions.contains(ext) else { throw ImportError.unsupported(ext) }
        let id = UUID()
        let fileName = "\(id.uuidString).\(ext)"
        let dest = soundsDir.appendingPathComponent(fileName)
        try FileManager.default.copyItem(at: source, to: dest)
        guard let duration = Self.duration(of: dest), duration > 0 else {
            try? FileManager.default.removeItem(at: dest)
            throw ImportError.unreadable(source.lastPathComponent)
        }
        let title = name ?? source.deletingPathExtension().lastPathComponent
        let sound = Sound(id: id, name: title, colorHex: Palette.normalize(colorHex) ?? Palette.next(after: sounds.count),
                          fileName: fileName, duration: duration, sourceURL: sourceURL,
                          folderID: folders.contains { $0.id == folderID } ? folderID : nil)
        sounds.append(sound)
        save()
        return sound
    }

    func update(_ sound: Sound) {
        guard let i = sounds.firstIndex(where: { $0.id == sound.id }) else { return }
        sounds[i] = sound
        save()
    }

    func delete(_ sound: Sound) {
        sounds.removeAll { $0.id == sound.id }
        if sound.hasSafeFileName { try? FileManager.default.removeItem(at: url(for: sound)) }
        save()
    }

    /// Moves `id` to the position `targetID` holds now.
    func move(_ id: UUID, before targetID: UUID) {
        guard id != targetID, let from = sounds.firstIndex(where: { $0.id == id }),
              let to = sounds.firstIndex(where: { $0.id == targetID }) else { return }
        let item = sounds.remove(at: from)
        sounds.insert(item, at: to)
        save()
    }

    /// Replaces the whole library with what a backup holds. The backup's files must already be in Sounds/.
    func replaceAll(with library: Library) {
        sounds = library.sounds.filter(\.hasSafeFileName)
        folders = library.folders
        save()
    }

    // MARK: Folders

    func sounds(in folderID: UUID?) -> [Sound] {
        guard let folderID else { return sounds }
        return sounds.filter { $0.folderID == folderID }
    }

    @discardableResult
    func addFolder(named name: String) -> Folder? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let existing = folders.first(where: { $0.name.caseInsensitiveCompare(clean) == .orderedSame }) { return existing }
        let folder = Folder(name: clean)
        folders.append(folder)
        save()
        return folder
    }

    func renameFolder(_ id: UUID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[i].name = clean
        save()
    }

    /// Removes the folder. Its buttons stay on the board, under All.
    func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        for i in sounds.indices where sounds[i].folderID == id { sounds[i].folderID = nil }
        save()
    }

    /// Moves the folder `id` to the position `targetID` holds now.
    func moveFolder(_ id: UUID, before targetID: UUID) {
        guard id != targetID, let from = folders.firstIndex(where: { $0.id == id }),
              let to = folders.firstIndex(where: { $0.id == targetID }) else { return }
        let item = folders.remove(at: from)
        folders.insert(item, at: to)
        save()
    }

    func setFolder(_ folderID: UUID?, for soundID: UUID) {
        guard let i = sounds.firstIndex(where: { $0.id == soundID }) else { return }
        sounds[i].folderID = folders.contains { $0.id == folderID } ? folderID : nil
        save()
    }

    func setFolder(_ folderID: UUID?, for soundIDs: Set<UUID>) {
        let target = folders.contains { $0.id == folderID } ? folderID : nil
        for i in sounds.indices where soundIDs.contains(sounds[i].id) { sounds[i].folderID = target }
        save()
    }

    func delete(_ soundIDs: Set<UUID>) {
        for sound in sounds where soundIDs.contains(sound.id) && sound.hasSafeFileName { try? FileManager.default.removeItem(at: url(for: sound)) }
        sounds.removeAll { soundIDs.contains($0.id) }
        save()
    }

    func contains(sourceURL: String) -> Bool { sounds.contains { $0.sourceURL == sourceURL } }

    static func duration(of url: URL) -> Double? {
        (try? AVAudioPlayer(contentsOf: url))?.duration
    }

    enum ImportError: LocalizedError {
        case unsupported(String), unreadable(String)
        var errorDescription: String? {
            switch self {
            case .unsupported(let ext): return "“.\(ext)” files aren’t supported. Use m4a, mp3 or wav."
            case .unreadable(let name): return "“\(name)” couldn’t be read as audio."
            }
        }
    }
}
