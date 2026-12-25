import Foundation

/// A backup is a plain folder: library.json plus Sounds/. It can sit anywhere, including iCloud Drive.
enum Backup {
    static let prefix = "Bonk Board Backup "

    struct Entry: Identifiable, Hashable {
        var id: URL { url }
        let url: URL
        let date: Date?
        let count: Int
    }

    /// Writes a new dated backup folder into `folder` and returns it.
    static func write(from root: URL, to folder: URL, date: Date = Date()) throws -> URL {
        let fm = FileManager.default
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HHmmss"
        let dest = folder.appendingPathComponent(prefix + stamp.string(from: date), isDirectory: true)
        let library = try readLibrary(at: root.appendingPathComponent("library.json"))
        var failure: Error?
        var coordError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: dest, options: .forMerging, error: &coordError) { target in
            do {
                try fm.createDirectory(at: target.appendingPathComponent("Sounds"), withIntermediateDirectories: true)
                for sound in library.sounds where sound.hasSafeFileName {
                    let to = target.appendingPathComponent("Sounds").appendingPathComponent(sound.fileName)
                    if !fm.fileExists(atPath: to.path) {
                        try fm.copyItem(at: root.appendingPathComponent("Sounds").appendingPathComponent(sound.fileName), to: to)
                    }
                }
                // library.json goes last: a folder without it is an unfinished backup.
                try fm.copyItem(at: root.appendingPathComponent("library.json"), to: target.appendingPathComponent("library.json"))
            } catch { failure = error }
        }
        if let error = failure ?? coordError { throw error }
        return dest
    }

    /// Finished backups in `folder`, newest first.
    static func list(in folder: URL) -> [Entry] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return items.filter { $0.lastPathComponent.hasPrefix(prefix) }.compactMap { url -> Entry? in
            guard let library = try? readLibrary(at: url.appendingPathComponent("library.json")) else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return Entry(url: url, date: date, count: library.sounds.count)
        }.sorted { $0.url.lastPathComponent > $1.url.lastPathComponent }
    }

    /// Copies a backup's audio into `root`/Sounds and returns its library. The caller swaps the library in.
    static func restoreFiles(from backup: URL, to root: URL) throws -> Library {
        let fm = FileManager.default
        let library = try readLibrary(at: backup.appendingPathComponent("library.json"))
        let sounds = root.appendingPathComponent("Sounds", isDirectory: true)
        try fm.createDirectory(at: sounds, withIntermediateDirectories: true)
        for sound in library.sounds where sound.hasSafeFileName {
            let from = backup.appendingPathComponent("Sounds").appendingPathComponent(sound.fileName)
            let to = sounds.appendingPathComponent(sound.fileName)
            var failure: Error?
            var coordError: NSError?
            // A coordinated read makes iCloud download the file first if it is only in the cloud.
            NSFileCoordinator().coordinate(readingItemAt: from, options: [], error: &coordError) { readable in
                do {
                    if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
                    try fm.copyItem(at: readable, to: to)
                } catch { failure = error }
            }
            if let error = failure ?? coordError { throw error }
        }
        return library
    }

    /// Audio files in `root`/Sounds that no button uses any more.
    static func removeOrphans(in root: URL, keeping library: Library) {
        let fm = FileManager.default
        let keep = Set(library.sounds.map(\.fileName))
        let dir = root.appendingPathComponent("Sounds")
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where !keep.contains(name) {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    static func readLibrary(at url: URL) throws -> Library {
        var result: Result<Library, Error> = .failure(CocoaError(.fileReadNoSuchFile))
        var coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readable in
            result = Result { try JSONDecoder().decode(Library.self, from: Data(contentsOf: readable)) }
        }
        if let coordError { throw coordError }
        return try result.get()
    }
}

/// Remembers the backup folder the user picked (an iCloud Drive folder, normally) and runs backups into it.
@MainActor
final class BackupManager: ObservableObject {
    @Published private(set) var folderName: String?
    @Published private(set) var entries: [Backup.Entry] = []
    @Published private(set) var lastBackup: Date?
    @Published var busy = false
    @Published var message: String?

    private let bookmarkKey = "backupFolderBookmark"
    private let lastKey = "lastBackupDate"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lastBackup = defaults.object(forKey: lastKey) as? Date
        refresh()
    }

    var hasFolder: Bool { defaults.data(forKey: bookmarkKey) != nil }

    func setFolder(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            message = "That folder can’t be remembered. Pick a folder in iCloud Drive."
            return
        }
        defaults.set(data, forKey: bookmarkKey)
        refresh()
    }

    func refresh() {
        guard let folder = resolveFolder() else { folderName = nil; entries = []; return }
        folderName = folder.lastPathComponent
        Task {
            let found = try? await Self.inScope(folder) { Backup.list(in: folder) }
            self.entries = found ?? []
        }
    }

    func backUp(store: SoundStore) async {
        guard let folder = resolveFolder() else { message = "Choose a backup folder first."; return }
        store.save()
        let root = store.root
        busy = true
        defer { busy = false }
        do {
            let made = try await Self.inScope(folder) { try Backup.write(from: root, to: folder) }
            lastBackup = Date()
            defaults.set(lastBackup, forKey: lastKey)
            message = "Backed up \(store.sounds.count) sounds to “\(made.lastPathComponent)”."
            refresh()
        } catch {
            message = "Backup failed: \(error.localizedDescription)"
        }
    }

    /// Replaces the library with a backup's contents.
    func restore(_ backup: URL, into store: SoundStore, scopeURL: URL? = nil) async {
        let root = store.root
        let scope = scopeURL ?? resolveFolder() ?? backup
        busy = true
        defer { busy = false }
        do {
            let library = try await Self.inScope(scope) { try Backup.restoreFiles(from: backup, to: root) }
            store.replaceAll(with: library)
            Backup.removeOrphans(in: root, keeping: library)
            message = "Restored \(library.sounds.count) sounds."
        } catch {
            message = "Restore failed: \(error.localizedDescription)"
        }
    }

    private func resolveFolder() -> URL? {
        guard let data = defaults.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale { setFolder(url) }
        return url
    }

    /// Runs file work off the main thread, inside the folder's security scope.
    private static func inScope<T: Sendable>(_ url: URL, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try work()
        }.value
    }
}
