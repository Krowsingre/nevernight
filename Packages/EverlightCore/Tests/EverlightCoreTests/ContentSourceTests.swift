import XCTest
@testable import EverlightCore

final class ContentSourceTests: XCTestCase {
    func testCSVHandlesSpreadsheetQuirks() throws {
        let text = "\u{FEFF}id,text\r\na,\"Hello, \"\"friend\"\"\"\r\nb,\"two\nlines\"\r\n\r\n"
        XCTAssertEqual(try CSV.parse(text, file: "x.csv"), [["id", "text"], ["a", "Hello, \"friend\""], ["b", "two\nlines"]])
        XCTAssertThrowsError(try CSV.parse("id\n\"open", file: "x.csv"))
        XCTAssertEqual(CSV.escape("a,b"), "\"a,b\"")
    }

    func testPlaceholderPackRoundTripsThroughSheets() throws {
        let sheets = ContentSource.sheets(for: PlaceholderContent.make())
        let built = try ContentSource.build(sheets: sheets)
        XCTAssertEqual(ContentSource.sheets(for: built), sheets)
        XCTAssertEqual(ContentValidator().problems(in: built), [])
        XCTAssertEqual(built.dailyCards.count, PlaceholderContent.make().dailyCards.count)
    }

    func testProblemsNameTheRowNotTheText() {
        var sheets = ContentSource.sheets(for: PlaceholderContent.make())
        sheets["events"] = "id,day,text,art\nevent.1,fourteen,SECRET STORY TEXT,\n"
        sheets["writing"] = "id,kind,text,art\nx,restoration,,\n"
        XCTAssertThrowsError(try ContentSource.build(sheets: sheets)) { error in
            let text = String(describing: error)
            XCTAssertTrue(text.contains("events.csv row 2: day is not a whole number"))
            XCTAssertTrue(text.contains("writing.csv row 2: text is empty"))
            XCTAssertTrue(text.contains("writing.csv: no ending_true row"))
            XCTAssertFalse(text.contains("SECRET"))
        }
        sheets["pack"] = nil
        XCTAssertThrowsError(try ContentSource.build(sheets: sheets))
    }
}
