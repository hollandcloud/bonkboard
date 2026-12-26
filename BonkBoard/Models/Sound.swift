import Foundation

/// One button on the board.
struct Sound: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    /// Button color as "#RRGGBB".
    var colorHex: String
    /// File name inside the Sounds folder.
    var fileName: String
    /// Length of the whole file, in seconds.
    var duration: Double
    var trimStart: Double = 0
    /// nil plays to the end of the file.
    var trimEnd: Double?
    /// Where it came from, for sounds that early test builds imported from the web. Kept so their libraries and backups still round-trip.
    var sourceURL: String?
    /// The folder it is filed in; nil means it is only under All.
    var folderID: UUID?

    var effectiveEnd: Double { min(trimEnd ?? duration, duration) }
    var effectiveStart: Double { max(0, min(trimStart, effectiveEnd)) }
    var playLength: Double { max(0, effectiveEnd - effectiveStart) }
    /// True when `fileName` is a plain audio file name. A library or backup comes from a file
    /// anyone can edit, and the name is joined onto the Sounds folder to copy and delete files,
    /// so one like "../library.json" must never get that far.
    var hasSafeFileName: Bool {
        let name = fileName
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\\"), !name.contains("\0"),
              (name as NSString).lastPathComponent == name else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        return Sound.audioExtensions.contains(ext)
    }

    static let audioExtensions: Set<String> = ["m4a", "mp3", "wav", "aif", "aiff", "caf", "aac", "mp4"]

    var isTrimmed: Bool { effectiveStart > 0.001 || effectiveEnd < duration - 0.001 }
}

struct Folder: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    var name: String
}

struct Library: Codable, Equatable {
    var version = 1
    var sounds: [Sound] = []
    var folders: [Folder] = []

    init(sounds: [Sound] = [], folders: [Folder] = []) {
        self.sounds = sounds
        self.folders = folders
    }

    /// Libraries and backups written before folders existed have no `folders` key.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        // Entries whose file name could point outside the Sounds folder are dropped on the way in.
        sounds = (try c.decodeIfPresent([Sound].self, forKey: .sounds) ?? []).filter(\.hasSafeFileName)
        folders = try c.decodeIfPresent([Folder].self, forKey: .folders) ?? []
    }
}

enum Palette {
    /// Arcade button colors, in the order new buttons cycle through them.
    static let colors: [(name: String, hex: String)] = [
        ("Red", "#FF2D2D"), ("Orange", "#FF8A00"), ("Yellow", "#FFD60A"), ("Green", "#2ECC40"),
        ("Teal", "#00C2B8"), ("Blue", "#1E90FF"), ("Purple", "#9B4DFF"), ("Pink", "#FF4FA3"),
        ("White", "#F2F2F2"), ("Black", "#2B2B2B"),
    ]

    static func next(after count: Int) -> String { colors[count % 8].hex }

    /// "#RGB", "#RRGGBB" or "#RRGGBBAA" to "#RRGGBB"; nil if it isn't a color.
    static func normalize(_ hex: String?) -> String? {
        guard var h = hex?.trimmingCharacters(in: .whitespaces).uppercased(), h.hasPrefix("#") else { return nil }
        h.removeFirst()
        guard h.allSatisfy({ $0.isHexDigit }) else { return nil }
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        if h.count == 8 { h = String(h.prefix(6)) }
        return h.count == 6 ? "#" + h : nil
    }
}
