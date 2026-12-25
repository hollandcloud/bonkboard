import XCTest
@testable import BonkBoard

final class MyInstantsParserTests: XCTestCase {
    private func fixture(_ name: String) throws -> String {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "html", subdirectory: "Fixtures")
            ?? Bundle(for: Self.self).url(forResource: name, withExtension: "html"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testListPage() throws {
        let found = MyInstantsParser.parseList(html: try fixture("search"))
        XCTAssertEqual(found.count, 4)
        XCTAssertEqual(found[0].title, "DJ Airhorn")
        XCTAssertEqual(found[0].audioURL.absoluteString, "https://www.myinstants.com/media/sounds/dj-airhorn-sound-effect-kingbeatz_1.mp3")
        XCTAssertEqual(Palette.normalize(found[0].colorHex), "#FF0000")
        XCTAssertEqual(found[0].pageURL?.absoluteString, "https://www.myinstants.com/en/instant/dj-airhorn/")
    }

    func testDetailPage() throws {
        let page = URL(string: "https://www.myinstants.com/en/instant/dj-airhorn/")
        let one = try XCTUnwrap(MyInstantsParser.parseDetail(html: try fixture("detail"), pageURL: page))
        XCTAssertEqual(one.title, "DJ Airhorn")
        XCTAssertEqual(one.audioURL.lastPathComponent, "dj-airhorn-sound-effect-kingbeatz_1.mp3")
    }

    func testLinkDetectionAndEntities() {
        XCTAssertNotNil(MyInstantsParser.pageURL(from: "https://www.myinstants.com/en/instant/dj-airhorn/"))
        XCTAssertNotNil(MyInstantsParser.pageURL(from: "myinstants.com/en/instant/dj-airhorn/"))
        XCTAssertNil(MyInstantsParser.pageURL(from: "air horn"))
        XCTAssertNil(MyInstantsParser.pageURL(from: "https://evil.example/myinstants.com/x"))
        XCTAssertEqual(MyInstantsParser.decodeEntities("prank&#x27;d bark&amp;fart &#233;"), "prank'd bark&fart é")
    }
}

final class SoundModelTests: XCTestCase {
    func testTrimMaths() {
        var s = Sound(name: "a", colorHex: "#FF0000", fileName: "a.m4a", duration: 4)
        XCTAssertFalse(s.isTrimmed)
        XCTAssertEqual(s.playLength, 4, accuracy: 0.0001)
        s.trimStart = 1
        s.trimEnd = 2.5
        XCTAssertTrue(s.isTrimmed)
        XCTAssertEqual(s.playLength, 1.5, accuracy: 0.0001)
        s.trimEnd = 99
        XCTAssertEqual(s.effectiveEnd, 4, accuracy: 0.0001)
    }

    func testCountdownRunsFromFullToEmpty() {
        let start = Date(timeIntervalSince1970: 1000)
        let p = Playback(started: start, length: 4)
        XCTAssertEqual(p.remaining(at: start), 1, accuracy: 0.0001)
        XCTAssertEqual(p.remaining(at: start.addingTimeInterval(1)), 0.75, accuracy: 0.0001)
        XCTAssertEqual(p.remaining(at: start.addingTimeInterval(9)), 0, accuracy: 0.0001)
        XCTAssertEqual(Playback(started: start, length: 0).remaining(at: start), 0)
    }

    func testPalette() {
        XCTAssertEqual(Palette.normalize("#f00"), "#FF0000")
        XCTAssertEqual(Palette.normalize("#cac31a"), "#CAC31A")
        XCTAssertNil(Palette.normalize("red"))
    }
}

@MainActor
final class FolderTests: XCTestCase {
    func testFoldersFilterAndSurviveReloadAndDelete() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Sounds"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = Sound(name: "a", colorHex: "#FF0000", fileName: "a.m4a", duration: 1)
        let b = Sound(name: "b", colorHex: "#FF0000", fileName: "b.m4a", duration: 1)
        let store = SoundStore(root: root)
        store.replaceAll(with: Library(sounds: [a, b]))
        let kids = try XCTUnwrap(store.addFolder(named: " Kids "))
        XCTAssertEqual(kids.name, "Kids")
        XCTAssertEqual(store.addFolder(named: "kids")?.id, kids.id, "same name is the same folder")
        XCTAssertNil(store.addFolder(named: "  "))
        store.setFolder(kids.id, for: a.id)
        XCTAssertEqual(store.sounds(in: kids.id).map(\.name), ["a"])
        XCTAssertEqual(store.sounds(in: nil).count, 2)
        store.setFolder(UUID(), for: b.id)
        XCTAssertNil(store.sounds[1].folderID, "an unknown folder is no folder")

        let reloaded = SoundStore(root: root)
        XCTAssertEqual(reloaded.folders, [kids])
        XCTAssertEqual(reloaded.sounds(in: kids.id).map(\.name), ["a"])

        let work = try XCTUnwrap(store.addFolder(named: "Work"))
        store.moveFolder(work.id, before: kids.id)
        XCTAssertEqual(store.folders.map(\.name), ["Work", "Kids"])
        store.move(b.id, before: a.id)
        XCTAssertEqual(store.sounds.map(\.name), ["b", "a"])
        store.deleteFolder(work.id)
        store.renameFolder(kids.id, to: "Family")
        XCTAssertEqual(store.folders.first?.name, "Family")
        store.deleteFolder(kids.id)
        XCTAssertTrue(store.folders.isEmpty)
        XCTAssertEqual(store.sounds.count, 2)
        XCTAssertTrue(store.sounds.allSatisfy { $0.folderID == nil })
    }

    func testUnsafeFileNamesAreDroppedFromALibrary() throws {
        func entry(_ file: String) -> String {
            "{\"id\":\"\(UUID().uuidString)\",\"name\":\"x\",\"colorHex\":\"#FF0000\",\"fileName\":\"\(file)\",\"duration\":1,\"trimStart\":0}"
        }
        let names = ["good.m4a", "../library.json", "../../Library/Preferences/x.plist", "sub/dir.mp3", "..", "", "notes.txt", "ok.WAV"]
        let json = "{\"version\":1,\"sounds\":[" + names.map(entry).joined(separator: ",") + "]}"
        let library = try JSONDecoder().decode(Library.self, from: Data(json.utf8))
        XCTAssertEqual(library.sounds.map(\.fileName), ["good.m4a", "ok.WAV"])
    }

    func testLibraryWithoutFoldersStillLoads() throws {
        let old = ##"{"version":1,"sounds":[{"id":"7F1B0E0C-5A0B-4E57-9C0F-0C1B8E3D2A11","name":"x","colorHex":"#FF0000","fileName":"x.m4a","duration":2,"trimStart":0}]}"##
        let library = try JSONDecoder().decode(Library.self, from: Data(old.utf8))
        XCTAssertEqual(library.sounds.count, 1)
        XCTAssertTrue(library.folders.isEmpty)
        XCTAssertNil(library.sounds[0].folderID)
    }
}
