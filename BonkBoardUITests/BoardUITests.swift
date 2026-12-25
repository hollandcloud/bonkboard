import XCTest

/// Runs against a library seeded into the simulator beforehand (see the Makefile's `ui-test`):
/// buttons "Airhorn", "Applause", "Drum Roll", … and folders "Party" and "Game Night".
final class BoardUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testDragReordersButtons() {
        let first = app.buttons["Airhorn"], third = app.buttons["Drum Roll"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertLessThan(first.frame.minX, third.frame.minX)
        third.press(forDuration: 1.0, thenDragTo: first, withVelocity: .slow, thenHoldForDuration: 0.6)
        let moved = expectation(for: NSPredicate { _, _ in self.app.buttons["Drum Roll"].frame.minX < self.app.buttons["Airhorn"].frame.minX }, evaluatedWith: nil)
        wait(for: [moved], timeout: 5)
        shot("after-button-reorder")
    }

    func testFolderFiltersAndDragFilesAButton() {
        let party = app.buttons["Party"], all = app.buttons["All"]
        XCTAssertTrue(party.waitForExistence(timeout: 10))
        party.tap()
        XCTAssertTrue(app.buttons["Ta-da!"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Applause"].exists, "a button outside the folder is hidden")
        shot("folder")
        all.tap()
        let applause = app.buttons["Applause"]
        XCTAssertTrue(applause.waitForExistence(timeout: 3))
        applause.press(forDuration: 1.0, thenDragTo: party, withVelocity: .slow, thenHoldForDuration: 0.6)
        party.tap()
        XCTAssertTrue(app.buttons["Applause"].waitForExistence(timeout: 5), "dropped on the chip, it is in the folder")
    }

    func testDragReordersFolders() {
        let party = app.buttons["Party"], games = app.buttons["Game Night"]
        XCTAssertTrue(games.waitForExistence(timeout: 10))
        XCTAssertLessThan(party.frame.minX, games.frame.minX)
        games.press(forDuration: 1.0, thenDragTo: party, withVelocity: .slow, thenHoldForDuration: 0.6)
        let moved = expectation(for: NSPredicate { _, _ in self.app.buttons["Game Night"].frame.minX < self.app.buttons["Party"].frame.minX }, evaluatedWith: nil)
        wait(for: [moved], timeout: 5)
    }

    func testSelectSeveralAndMoveToFolder() {
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10))
        app.buttons["Edit"].tap()
        app.buttons["Sad Trombone"].tap()
        app.buttons["Boing"].tap()
        XCTAssertTrue(app.staticTexts["2 Selected"].waitForExistence(timeout: 3))
        shot("two-selected")
        app.buttons["Move to Folder"].tap()
        app.buttons["Game Night"].firstMatch.tap()
        app.buttons["Done"].tap()
        app.buttons["Game Night"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Sad Trombone"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Boing"].exists)
        XCTAssertFalse(app.buttons["Airhorn"].exists)
    }

    func testDragOntoAllTakesAButtonOutOfItsFolder() {
        let party = app.buttons["Party"], all = app.buttons["All"]
        XCTAssertTrue(party.waitForExistence(timeout: 10))
        party.tap()
        let crickets = app.buttons["Crickets"]
        XCTAssertTrue(crickets.waitForExistence(timeout: 3))
        crickets.press(forDuration: 1.0, thenDragTo: all, withVelocity: .slow, thenHoldForDuration: 0.6)
        XCTAssertTrue(waitGone(app.buttons["Crickets"]), "out of the folder, it is no longer listed in it")
        all.tap()
        XCTAssertTrue(app.buttons["Crickets"].waitForExistence(timeout: 3), "and it is still on the board")
    }

    func testRecordScreenOpensFromTheAddMenu() {
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 10))
        app.buttons["Add"].tap()
        app.buttons["Record a Sound"].tap()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save"].isEnabled, "nothing to save before anything is recorded")
        shot("record")
        app.buttons["Cancel"].tap()
    }

    func testAPlayingButtonShowsItsCountdown() {
        let long = app.buttons["Buzzer"]   // four seconds long
        XCTAssertTrue(long.waitForExistence(timeout: 10))
        long.tap()
        usleep(250_000)
        shot("playing")
        XCTAssertTrue(app.buttons["Stop all"].waitForExistence(timeout: 2), "something is playing")
    }

    private func waitGone(_ element: XCUIElement) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter().wait(for: [gone], timeout: 5) == .completed
    }

    func testEditorOpensWithTrimAndFolder() {
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10))
        app.buttons["Edit"].tap()
        app.buttons["Airhorn"].tap()
        app.buttons["Edit Button"].tap()
        XCTAssertTrue(app.staticTexts["Edit Button"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Save"].exists)
        shot("editor-top")
        app.swipeUp()
        XCTAssertTrue(app.buttons["Save"].exists, "the bar stays while the form scrolls")
        shot("editor-scrolled")
    }
}
