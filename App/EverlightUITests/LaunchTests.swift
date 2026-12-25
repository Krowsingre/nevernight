import XCTest

/// Phase 0 UI smoke test: the app launches, shows its title, and opens
/// Diagnostics with a previewable report.
final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testLaunchShowsTitleAndDiagnostics() {
        let app = XCUIApplication()
        app.launch()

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
}
