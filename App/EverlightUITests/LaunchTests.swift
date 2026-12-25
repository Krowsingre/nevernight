import XCTest

/// UI smoke tests: launch, Diagnostics, and a first night's entry.
final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launchFresh() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-EverlightUITestFreshStore"]
        app.launch()
        return app
    }

    func testLaunchShowsTitleAndDiagnostics() {
        let app = launchFresh()

        XCTAssertTrue(app.staticTexts["app_title"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["beta_badge"].exists, "Debug builds show the Beta badge")

        app.buttons["open_diagnostics"].tap()
        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 10))

        let preview = app.buttons["preview_report"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        let enabled = NSPredicate(format: "isEnabled == true")
        expectation(for: enabled, evaluatedWith: preview)
        waitForExpectations(timeout: 10)
        preview.tap()
        sleep(5)
        let debug = XCTAttachment(screenshot: app.screenshot())
        debug.name = (UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") + "-zz-diagnostics-after-preview"
        debug.lifetime = .keepAlways
        add(debug)
        XCTAssertTrue(app.navigationBars["Report preview"].waitForExistence(timeout: 60))
    }

    func testFirstNightEntry() {
        let app = launchFresh()

        let begin = app.buttons["begin_journey"]
        XCTAssertTrue(begin.waitForExistence(timeout: 10))
        begin.tap()

        XCTAssertTrue(app.staticTexts["today_day_label"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["today_card"].exists, "tonight's card is shown")

        app.buttons["write_tonight"].tap()
        let editor = app.descendants(matching: .any)["entry_text"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("The road began at dusk.")
        app.buttons["finish_entry"].tap()
        sleep(2)
        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = (UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") + "-zz-after-finish"
        after.lifetime = .keepAlways
        add(after)

        XCTAssertTrue(app.buttons["read_tonight"].waitForExistence(timeout: 10), "Today shows the finished entry")

        app.buttons["Journal"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["journal_row_1"].waitForExistence(timeout: 10))
    }
}
