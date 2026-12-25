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
        XCTAssertTrue(app.descendants(matching: .any)["startup_diagnostics_header"].waitForExistence(timeout: 10))

        let preview = app.buttons["preview_report"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        let enabled = NSPredicate(format: "isEnabled == true")
        expectation(for: enabled, evaluatedWith: preview)
        waitForExpectations(timeout: 10)
        preview.tap()
        XCTAssertTrue(app.navigationBars["Report preview"].waitForExistence(timeout: 10))
    }

    func testFirstNightEntry() {
        let app = launchFresh()

        let begin = app.buttons["begin_journey"]
        XCTAssertTrue(begin.waitForExistence(timeout: 10))
        begin.tap()

        XCTAssertTrue(app.staticTexts["today_day_label"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["today_card"].exists, "tonight's card is shown")

        app.buttons["write_tonight"].tap()
        let editor = app.textViews["entry_text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("The road began at dusk.")
        app.buttons["finish_entry"].tap()

        XCTAssertTrue(app.buttons["edit_tonight"].waitForExistence(timeout: 10), "Tonight shows the finished entry")

        app.buttons["Journal"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["journal_row_1"].waitForExistence(timeout: 10))
    }
}
