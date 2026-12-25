import XCTest

/// Walks every major screen on a sample mid-year journey and keeps a
/// screenshot of each for design review (Design III, item 11). CI exports them.
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    private func launch(extra: [String] = [], reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-EverlightUITestScenario", "midyear"] + (reset ? ["-EverlightUITestReset"] : []) + extra
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "\(device)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func testMajorScreens() {
        let app = launch()
        XCTAssertTrue(element(app, "today_day_label").waitForExistence(timeout: 15))
        shot(app, "01-today")

        element(app, "open_progress").tap()
        XCTAssertTrue(element(app, "progress_stats").waitForExistence(timeout: 10))
        shot(app, "02-progress")
        app.buttons["Done"].firstMatch.tap()

        element(app, "write_tonight").tap()
        XCTAssertTrue(element(app, "entry_text").waitForExistence(timeout: 10))
        element(app, "entry_text").tap()
        element(app, "entry_text").typeText("A lantern in the window, and someone I hoped to see.")
        element(app, "add_drawing_block").tap()
        shot(app, "03-editor")
        element(app, "focus_mode").tap()
        shot(app, "04-editor-focus")
        element(app, "save_and_close").tap()

        app.buttons["Journal"].firstMatch.tap()
        XCTAssertTrue(element(app, "journal_filter").waitForExistence(timeout: 10))
        shot(app, "05-journal")
        element(app, "journal_row_42").tap()
        XCTAssertTrue(element(app, "conflict_banner").waitForExistence(timeout: 10))
        shot(app, "06-entry-conflict")

        app.buttons["Calendar"].firstMatch.tap()
        XCTAssertTrue(element(app, "calendar_month").waitForExistence(timeout: 10))
        shot(app, "07-calendar")
        element(app, "open_rewind").tap()
        XCTAssertTrue(element(app, "confirm_rewind").waitForExistence(timeout: 10))
        shot(app, "08-rewind")
        app.buttons["Cancel"].firstMatch.tap()

        app.buttons["Restoration"].firstMatch.tap()
        XCTAssertTrue(element(app, "restoration_grid").waitForExistence(timeout: 10))
        shot(app, "09-restoration")

        element(app, "open_settings").tap()
        XCTAssertTrue(element(app, "sync_status").waitForExistence(timeout: 10))
        shot(app, "10-settings")
    }

    func testLargestTextAndLandscape() {
        let app = launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        XCTAssertTrue(element(app, "today_day_label").waitForExistence(timeout: 15))
        shot(app, "11-today-largest-text")
        element(app, "write_tonight").tap()
        XCTAssertTrue(element(app, "entry_text").waitForExistence(timeout: 10))
        shot(app, "12-editor-largest-text")
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            shot(app, "13-editor-landscape")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
            shot(app, "14-today-landscape")
            XCUIDevice.shared.orientation = .portrait
        }
    }

    /// Every hittable button the app draws on the main screens is at least
    /// 44 × 44 points. System bars (navigation, tab and sidebar controls) are
    /// excluded: UIKit gives their items a 44-point touch area beyond the
    /// frame it reports.
    func testTargetsAreAtLeast44Points() {
        let app = launch()
        XCTAssertTrue(element(app, "today_day_label").waitForExistence(timeout: 15))
        var small: [String] = []
        var systemCount = 0
        for tab in ["Today", "Journal", "Calendar", "Restoration"] {
            app.buttons[tab].firstMatch.tap()
            sleep(1)
            let bars = (app.navigationBars.allElementsBoundByIndex + app.tabBars.allElementsBoundByIndex).map(\.frame)
            for button in app.buttons.allElementsBoundByIndex where button.isHittable {
                let frame = button.frame
                if bars.contains(where: { $0.intersects(frame) }) {
                    systemCount += 1
                    continue
                }
                if frame.width < 43.5 || frame.height < 43.5 {
                    small.append("\(tab): \(button.label.isEmpty ? button.identifier : button.label) \(Int(frame.width))×\(Int(frame.height))")
                }
            }
        }
        let report = XCTAttachment(string: "System bar items skipped: \(systemCount)\nTargets under 44 points: \(small.count)\n"
                                   + small.joined(separator: "\n"))
        report.name = "\(device)-zz-target-sizes"
        report.lifetime = .keepAlways
        add(report)
        XCTAssertTrue(small.count <= 0, "Targets under 44 points:\n" + small.joined(separator: "\n"))
    }

    /// A draft survives leaving the editor and reopening it, and a conflict can
    /// be resolved from the Journal.
    func testDraftRecoveryAndConflictResolution() {
        let app = launch()
        XCTAssertTrue(element(app, "write_tonight").waitForExistence(timeout: 15))
        element(app, "write_tonight").tap()
        let text = element(app, "entry_text")
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap()
        text.typeText("Draft to recover")
        sleep(2)
        element(app, "save_and_close").tap()
        app.terminate()

        let again = launch(reset: false)
        XCTAssertTrue(element(again, "write_tonight").waitForExistence(timeout: 15))
        XCTAssertEqual(element(again, "write_tonight").label, "Continue draft")
        element(again, "write_tonight").tap()
        XCTAssertTrue(element(again, "entry_text").waitForExistence(timeout: 10))
        XCTAssertTrue((element(again, "entry_text").value as? String ?? "").contains("Draft to recover"))
        shot(again, "15-draft-recovered")
        again.navigationBars.buttons.element(boundBy: 0).tap()

        again.buttons["Journal"].firstMatch.tap()
        element(again, "journal_row_42").tap()
        XCTAssertTrue(element(again, "conflict_banner").waitForExistence(timeout: 10))
        again.buttons["Show this version first"].firstMatch.tap()
        XCTAssertTrue(element(again, "version_count").waitForExistence(timeout: 10))
        XCTAssertFalse(element(again, "conflict_banner").exists)
        shot(again, "16-conflict-resolved")
    }

    /// Long prompts and long entries keep their full text and stay readable.
    func testLongPromptsAndEntries() {
        let app = launch(extra: ["-EverlightUITestLongText"])
        XCTAssertTrue(element(app, "today_card").waitForExistence(timeout: 15))
        shot(app, "17-today-long-prompt")
        app.buttons["Journal"].firstMatch.tap()
        element(app, "journal_row_45").tap()
        XCTAssertTrue(element(app, "entry_reader").waitForExistence(timeout: 10))
        shot(app, "18-long-entry")
    }

    /// Apple's automated accessibility audit (VoiceOver labels, contrast,
    /// Dynamic Type, clipping, hit regions) on each main screen and the editor.
    /// Any finding fails the test unless it matches a justification below
    /// (audit NN-14). Every finding, justified or not, is kept in the log.
    func testAccessibilityAudit() throws {
        let app = launch()
        XCTAssertTrue(element(app, "today_day_label").waitForExistence(timeout: 15))
        var report: [String] = []
        var unjustified: [String] = []

        func audit(_ screen: String) {
            let bars = (app.navigationBars.allElementsBoundByIndex + app.tabBars.allElementsBoundByIndex).map(\.frame)
            for attempt in 1...2 {
                do {
                    try app.performAccessibilityAudit { issue in
                        let label = issue.element?.label ?? ""
                        let identifier = issue.element?.identifier ?? ""
                        let frame = issue.element?.frame ?? .zero
                        let line = "\(screen): \(issue.compactDescription) · \(identifier.isEmpty ? String(label.prefix(60)) : identifier)"
                        // Justifications:
                        // 1. Contrast where the element sits under the system's translucent
                        //    navigation or tab bar: the content scrolls clear of it.
                        let underBar = issue.auditType == .contrast && bars.contains { $0.intersects(frame) }
                        // 2. Two-line journal previews are cut short on purpose; the reader shows all.
                        let preview = issue.auditType == .textClipped && identifier == "row_subtitle"
                        // 3. The system search field's placeholder.
                        let search = issue.element?.elementType == .searchField
                        let justified = underBar || preview || search
                        report.append((justified ? "justified  " : "UNJUSTIFIED ") + line)
                        if !justified { unjustified.append(line) }
                        return true
                    }
                    break
                } catch {
                    if attempt == 2 {
                        report.append("UNJUSTIFIED \(screen): audit did not complete (\(error.localizedDescription))")
                        unjustified.append("\(screen): audit did not complete")
                    }
                }
            }
        }

        for tab in ["Today", "Journal", "Calendar", "Restoration"] {
            app.buttons[tab].firstMatch.tap()
            sleep(1)
            audit(tab)
        }
        app.buttons["Today"].firstMatch.tap()
        element(app, "write_tonight").tap()
        XCTAssertTrue(element(app, "entry_text").waitForExistence(timeout: 10))
        audit("Editor")

        let attachment = XCTAttachment(string: "Accessibility audit findings: \(report.count), unjustified: \(unjustified.count)\n"
                                       + report.joined(separator: "\n"))
        attachment.name = "\(device)-zz-accessibility-audit"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(unjustified.isEmpty, "Unjustified accessibility findings:\n" + unjustified.joined(separator: "\n"))
    }

    /// iPad in landscape: every main destination and the editor.
    func testLandscapeDestinations() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPhone is portrait only") }
        let app = launch()
        XCTAssertTrue(element(app, "today_day_label").waitForExistence(timeout: 15))
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        for (index, tab) in ["Today", "Journal", "Calendar", "Restoration"].enumerated() {
            app.buttons[tab].firstMatch.tap()
            sleep(1)
            shot(app, "2\(index)-landscape-\(tab.lowercased())")
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// Target sizes in the editor, the rewind sheet and Progress, beyond the
    /// four main screens (audit NN-16).
    func testSecondaryTargetsAreAtLeast44Points() {
        let app = launch()
        XCTAssertTrue(element(app, "today_day_label").waitForExistence(timeout: 15))
        var small: [String] = []
        func check(_ screen: String) {
            sleep(1)
            let bars = (app.navigationBars.allElementsBoundByIndex + app.tabBars.allElementsBoundByIndex).map(\.frame)
            for button in app.buttons.allElementsBoundByIndex where button.isHittable {
                let frame = button.frame
                if bars.contains(where: { $0.intersects(frame) }) || app.keyboards.firstMatch.frame.intersects(frame) { continue }
                if frame.width < 43.5 || frame.height < 43.5 {
                    small.append("\(screen): \(button.label.isEmpty ? button.identifier : button.label) \(Int(frame.width))×\(Int(frame.height))")
                }
            }
        }
        element(app, "write_tonight").tap()
        XCTAssertTrue(element(app, "entry_text").waitForExistence(timeout: 10))
        check("Editor")
        element(app, "save_and_close").tap()
        element(app, "open_progress").tap()
        check("Progress")
        app.buttons["Done"].firstMatch.tap()
        app.buttons["Calendar"].firstMatch.tap()
        element(app, "open_rewind").tap()
        check("Rewind")
        let attachment = XCTAttachment(string: "Secondary targets under 44 points: \(small.count)\n" + small.joined(separator: "\n"))
        attachment.name = "\(device)-zz-secondary-targets"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(small.isEmpty, small.joined(separator: "\n"))
    }
}
