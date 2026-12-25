import XCTest

/// The App Store's screenshots. Run by `make store-shots` against a library seeded with
/// `seed-simulator.py --store`; skipped in the ordinary UI test run.
final class StoreScreenshots: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STORE_SHOTS"] == "1", "only for make store-shots")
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

    func testShots() {
        XCTAssertTrue(app.buttons["Airhorn"].waitForExistence(timeout: 10))
        app.buttons["Drum Roll"].tap()
        usleep(600_000)
        shot("1-board")
        sleep(3)
        app.buttons["Party"].tap()
        usleep(500_000)
        shot("3-folder")
        app.buttons["All"].tap()
        app.buttons["Edit"].tap()
        app.buttons["Boing"].tap()
        app.buttons["Ding"].tap()
        app.buttons["Bonk"].tap()
        usleep(400_000)
        shot("4-select")
        app.buttons["Ding"].tap()
        app.buttons["Bonk"].tap()
        app.buttons["Edit Button"].tap()
        XCTAssertTrue(app.staticTexts["Edit Button"].waitForExistence(timeout: 5))
        usleep(800_000)
        shot("2-editor")
        app.buttons["Cancel"].tap()
        app.buttons["Done"].tap()
        app.buttons["Add"].tap()
        app.buttons["Record a Sound"].tap()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 5))
        usleep(600_000)
        shot("5-record")
    }
}
