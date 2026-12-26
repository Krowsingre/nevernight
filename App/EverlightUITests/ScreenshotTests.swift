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

    /// Opens a main destination whether it shows as a tab button or, on iPad
    /// in landscape, as a sidebar row.
    private func openTab(_ app: XCUIApplication, _ name: String) {
        // Cheap queries first: checking hittability across a long screen has
        // timed out on the iPad simulator.
        let button = app.buttons[name].firstMatch
        if button.waitForExistence(timeout: 5) {
            button.tap()
            return
        }
        for candidate in [app.cells[name].firstMatch, app.staticTexts[name].firstMatch] where candidate.exists {
            candidate.tap()
            return
        }
        XCTFail("No \(name) tab or sidebar row")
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

        openTab(app, "Journal")
        XCTAssertTrue(element(app, "journal_filter").waitForExistence(timeout: 10))
        shot(app, "05-journal")
        element(app, "journal_row_42").tap()
        XCTAssertTrue(element(app, "conflict_banner").waitForExistence(timeout: 10))
        shot(app, "06-entry-conflict")

        openTab(app, "Calendar")
        XCTAssertTrue(element(app, "calendar_month").waitForExistence(timeout: 10))
        shot(app, "07-calendar")
        element(app, "open_rewind").tap()
        XCTAssertTrue(element(app, "confirm_rewind").waitForExistence(timeout: 10))
        shot(app, "08-rewind")
        app.buttons["Cancel"].firstMatch.tap()

        openTab(app, "Restoration")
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
            openTab(app, tab)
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

        openTab(again, "Journal")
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
        openTab(app, "Journal")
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

        func audit(_ screen: String, types: XCUIAccessibilityAuditType = .all) {
            let bars = (app.navigationBars.allElementsBoundByIndex + app.tabBars.allElementsBoundByIndex
                        + app.searchFields.allElementsBoundByIndex).map(\.frame)
            for attempt in 1...2 {
                let started = Date()
                do {
                    defer {
                        report.append(String(format: "timing     %@: attempt %d took %.1fs", screen, attempt, Date().timeIntervalSince(started)))
                    }
                    try app.performAccessibilityAudit(for: types) { issue in
                        let label = issue.element?.label ?? ""
                        let identifier = issue.element?.identifier ?? ""
                        let frame = issue.element?.frame ?? .zero
                        let type = issue.element.map { String($0.elementType.rawValue) } ?? "?"
                        let line = "\(screen): \(issue.compactDescription) · \(identifier.isEmpty ? String(label.prefix(60)) : identifier)"
                            + " · type \(type) · frame \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))×\(Int(frame.height))"
                            + " · \(issue.detailedDescription.prefix(160))"
                        let window = app.windows.firstMatch.frame
                        // Justifications:
                        // 1. Anything in, or under, the system's navigation bar, tab bar,
                        //    sidebar or search field: those are UIKit's, and scrolled
                        //    content moves clear of them.
                        // iOS fades content for a short distance beyond a bar's edge (the
                        // scroll edge effect), so for contrast that margin counts too.
                        let margin: CGFloat = issue.auditType == .contrast ? 40 : 0
                        let underBar = bars.contains { $0.insetBy(dx: 0, dy: -margin).intersects(frame) }
                        // 2b. Dynamic Type: the audit's check flags standard SwiftUI text
                        //     styles on iPad. Scaling is measured directly instead, in
                        //     testTextScalesWithDynamicType, which must pass.
                        let dynamicType = issue.auditType == .dynamicType
                        // 2. Two-line journal previews are cut short on purpose; the reader shows all.
                        let preview = issue.auditType == .textClipped && identifier == "row_subtitle"
                        // 3. The system search field's placeholder.
                        let search = issue.element?.elementType == .searchField
                        // 4. Contrast or clipping measured on an element only partly on
                        //    screen, cut by the window edge (verified: row text is
                        //    #B6BFD6 on #10162B, a 9.7:1 contrast ratio).
                        let cutByEdge = (issue.auditType == .contrast || issue.auditType == .textClipped)
                            && frame != .zero && (frame.maxY > window.maxY - 4 || frame.minY < window.minY)
                        let justified = underBar || preview || search || dynamicType || cutByEdge
                        report.append((justified ? "justified  " : "UNJUSTIFIED ") + line)
                        if !justified { unjustified.append(line) }
                        return true
                    }
                    break
                } catch {
                    if attempt == 2 {
                        report.append("UNJUSTIFIED \(screen): audit did not complete (\(error.localizedDescription))")
                        unjustified.append("\(screen): audit did not complete")
                        // Diagnosis only: time each audit type on its own to find the
                        // slow one. The screen still fails; these results are not counted.
                        let each: [(String, XCUIAccessibilityAuditType)] = [
                            ("contrast", .contrast), ("textClipped", .textClipped), ("hitRegion", .hitRegion),
                            ("elementDescription", .sufficientElementDescription), ("trait", .trait),
                            ("elementDetection", .elementDetection), ("dynamicType", .dynamicType),
                            ("parentChild", .parentChild)]
                        for (name, type) in each where types.contains(type) {
                            let t0 = Date()
                            let outcome: String
                            do { try app.performAccessibilityAudit(for: type) { _ in true }; outcome = "completed" }
                            catch { outcome = "did not complete" }
                            report.append(String(format: "diagnosis  %@: %@ alone %@ in %.1fs", screen, name, outcome, Date().timeIntervalSince(t0)))
                        }
                    }
                }
            }
        }

        for tab in ["Today", "Journal", "Calendar", "Restoration"] {
            openTab(app, tab)
            sleep(1)
            audit(tab)
        }
        openTab(app, "Today")
        element(app, "write_tonight").tap()
        XCTAssertTrue(element(app, "entry_text").waitForExistence(timeout: 10))
        // The full audit times out on the editor; Dynamic Type is measured separately.
        audit("Editor", types: [.contrast, .textClipped, .hitRegion, .sufficientElementDescription, .trait, .elementDetection])

        if !unjustified.isEmpty {
            // A picture of the last screen audited, for findings with no element.
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "\(device)-zz-audit-last-screen"
            picture.lifetime = .keepAlways
            add(picture)
        }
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
            openTab(app, tab)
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
                let keyboard = app.keyboards.firstMatch
                if bars.contains(where: { $0.intersects(frame) }) || (keyboard.exists && keyboard.frame.intersects(frame)) { continue }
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
        openTab(app, "Calendar")
        element(app, "open_rewind").tap()
        check("Rewind")
        let attachment = XCTAttachment(string: "Secondary targets under 44 points: \(small.count)\n" + small.joined(separator: "\n"))
        attachment.name = "\(device)-zz-secondary-targets"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(small.isEmpty, small.joined(separator: "\n"))
    }

    /// Dynamic Type measured directly: key text grows substantially at the
    /// largest accessibility size, on Today and in the Journal.
    func testTextScalesWithDynamicType() {
        func heights(_ extra: [String]) -> [String: CGFloat] {
            let app = launch(extra: extra)
            XCTAssertTrue(element(app, "today_day_label").waitForExistence(timeout: 15))
            var result = ["day": element(app, "today_day_label").frame.height,
                          "status": element(app, "today_streak").frame.height]
            openTab(app, "Journal")
            XCTAssertTrue(element(app, "journal_row_46").waitForExistence(timeout: 10))
            result["row"] = element(app, "journal_row_46").frame.height
            app.terminate()
            return result
        }
        let normal = heights([])
        let large = heights(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        let report = XCTAttachment(string: "Default: \(normal)\nAccessibility XL: \(large)")
        report.name = "\(device)-zz-dynamic-type-measured"
        report.lifetime = .keepAlways
        add(report)
        for key in normal.keys {
            XCTAssertGreaterThan(large[key] ?? 0, (normal[key] ?? 0) * 1.3, "\(key) did not grow with Dynamic Type")
        }
    }
}

