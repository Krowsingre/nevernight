import EverlightCore
import XCTest
@testable import Everlight

@MainActor
final class GameModelTests: XCTestCase {
    private var store: LocalStore!

    override func setUp() async throws {
        store = LocalStore.temporary()
        UserDefaults.standard.removeObject(forKey: "EverlightTestDayOffset")
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: "EverlightTestDayOffset")
        try? FileManager.default.removeItem(at: store.directory)
    }

    private func model() -> GameModel {
        let game = GameModel(store: store, pack: PlaceholderContent.make())
        game.load()
        return game
    }

    func testStartFinishAndReload() {
        let game = model()
        XCTAssertEqual(game.phase, .notStarted)
        game.startJourney()
        XCTAssertEqual(game.phase, .playing)
        XCTAssertEqual(game.present?.gameDayNow, 1)
        XCTAssertFalse(game.offer(forGameDay: 1).items.isEmpty)

        game.finish(day: 1, text: "First night", drawing: nil)
        XCTAssertEqual(game.state.completedDays, [1])

        let reloaded = model()
        XCTAssertEqual(reloaded.state.completedDays, [1])
        let entry = reloaded.entryID(forDay: 1)!
        XCTAssertEqual(reloaded.shownRevision(for: entry).revision?.text, "First night")
        XCTAssertNotNil(reloaded.shownRevision(for: entry).revision?.card, "the card is pasted next to the entry")
    }

    func testDraftsPersistAndClearOnFinish() {
        let game = model()
        game.startJourney()
        let entry = game.entryID(forDay: 1)!
        game.saveDraft(Draft(text: "half", drawing: nil, baseRevisionID: nil, updatedAtUTC: Date()), for: entry)
        XCTAssertEqual(model().draft(for: entry)?.text, "half")
        game.finish(day: 1, text: "whole", drawing: nil)
        XCTAssertNil(model().draft(for: entry))
    }

    func testEditCreatesANewRevisionNotACompletion() {
        let game = model()
        game.startJourney()
        game.finish(day: 1, text: "one", drawing: nil)
        let entry = game.entryID(forDay: 1)!
        game.saveEdit(entry: entry, day: 1, text: "two", drawing: nil, card: nil)
        XCTAssertEqual(game.revisions(for: entry).count, 2)
        XCTAssertEqual(game.shownRevision(for: entry).revision?.text, "two")
        XCTAssertEqual(game.journal.events.filter { $0.kind == .entryCompleted }.count, 1)
    }

    func testMissedDayMakeUpAndRewind() {
        let game = model()
        game.startJourney()
        game.finish(day: 1, text: "one", drawing: nil)
        game.advanceTestClock(days: 2)
        XCTAssertEqual(game.present?.gameDayNow, 3)
        XCTAssertEqual(game.present?.missedDays, [2])
        XCTAssertTrue(game.present?.rewindPreview.available ?? false)
        game.confirmRewind()
        XCTAssertEqual(game.present?.gameDayNow, 2)
        XCTAssertEqual(game.state.rewindUses, 1)
        game.finish(day: 2, text: "two", drawing: nil)
        XCTAssertEqual(game.present?.missedDays, [])
    }

    func testMergeIsIdempotent() {
        let game = model()
        game.startJourney()
        game.finish(day: 1, text: "one", drawing: nil)
        let other = GameModel(store: LocalStore.temporary(), pack: PlaceholderContent.make())
        other.load()
        other.merge(events: game.journal.events, revisions: game.journal.revisions)
        other.merge(events: game.journal.events, revisions: game.journal.revisions)
        XCTAssertEqual(other.journal.events.count, game.journal.events.count)
        XCTAssertEqual(other.state.completedDays, [1])
    }
}
