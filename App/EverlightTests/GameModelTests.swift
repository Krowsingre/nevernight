import EverlightCore
import XCTest
@testable import Everlight

/// A clock that only tests can move. It steps by local calendar days, so
/// daylight-saving transitions behave as they do on a device.
final class FakeClock: AppClock {
    var now: Date
    let timeZone: TimeZone
    private var calendar: Calendar

    init(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0,
         timeZone: TimeZone = TimeZone(identifier: "America/Chicago")!) {
        self.timeZone = timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
        now = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func set(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) {
        now = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Moves to the same local time on a later calendar day.
    func advance(days: Int) {
        now = calendar.date(byAdding: .day, value: days, to: now)!
    }

    func advance(seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
final class GameModelTests: XCTestCase {
    private var store: LocalStore!

    override func setUp() async throws {
        store = LocalStore.temporary()
        UserDefaults.standard.removeObject(forKey: GameModel.retiredOffsetKey)
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: GameModel.retiredOffsetKey)
        try? FileManager.default.removeItem(at: store.directory)
    }

    private func model(_ clock: FakeClock) -> GameModel {
        let game = GameModel(store: store, pack: PlaceholderContent.make(), clock: clock)
        game.load()
        return game
    }

    private func started(_ clock: FakeClock) -> GameModel {
        let game = model(clock)
        game.startJourney()
        return game
    }

    // MARK: Journal basics

    func testStartFinishAndReload() {
        let clock = FakeClock(2027, 1, 3, 20)
        let game = model(clock)
        XCTAssertEqual(game.phase, .notStarted)
        game.startJourney()
        XCTAssertEqual(game.phase, .playing)
        XCTAssertEqual(game.present?.gameDayNow, 1)
        XCTAssertFalse(game.offer(forGameDay: 1).items.isEmpty)

        XCTAssertTrue(game.finish(day: 1, blocks: [.text("First night")], base: nil))
        XCTAssertEqual(game.state.completedDays, [1])

        let reloaded = model(clock)
        XCTAssertEqual(reloaded.state.completedDays, [1])
        let entry = reloaded.entryID(forDay: 1)!
        XCTAssertEqual(reloaded.shownRevision(for: entry).revision?.plainText, "First night")
        XCTAssertNotNil(reloaded.shownRevision(for: entry).revision?.card, "the card is pasted next to the entry")
    }

    func testDraftsPersistAndClearOnFinish() {
        let clock = FakeClock(2027, 1, 3, 20)
        let game = started(clock)
        let entry = game.entryID(forDay: 1)!
        game.saveDraft(Draft(blocks: [.text("half")], baseRevisionID: nil, updatedAtUTC: clock.now), for: entry)
        XCTAssertEqual(model(clock).draft(for: entry)?.blocks, [.text("half")])
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("whole")], base: nil))
        XCTAssertNil(model(clock).draft(for: entry))
    }

    func testEditCreatesANewRevisionNotACompletion() {
        let clock = FakeClock(2027, 1, 3, 20)
        let game = started(clock)
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("one")], base: nil))
        let entry = game.entryID(forDay: 1)!
        XCTAssertTrue(game.saveEdit(entry: entry, day: 1, blocks: [.text("two"), .drawing(Data([1, 2, 3]))], card: nil,
                                    base: game.shownRevision(for: entry).revision?.id))
        XCTAssertEqual(game.revisions(for: entry).count, 2)
        XCTAssertEqual(game.versions(for: entry).map(\.plainText), ["one", "two"])
        XCTAssertEqual(game.journal.events.filter { $0.kind == .entryCompleted }.count, 1)
    }

    func testMergeIsIdempotent() {
        let clock = FakeClock(2027, 1, 3, 20)
        let game = started(clock)
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("one")], base: nil))
        let other = GameModel(store: LocalStore.temporary(), pack: PlaceholderContent.make(), clock: clock)
        other.load()
        XCTAssertTrue(other.merge(events: game.journal.events, revisions: game.journal.revisions))
        XCTAssertTrue(other.merge(events: game.journal.events, revisions: game.journal.revisions))
        XCTAssertEqual(other.journal.events.count, game.journal.events.count)
        XCTAssertEqual(other.state.completedDays, [1])
    }

    // MARK: Time, end to end

    func testMidnightRollover() {
        let clock = FakeClock(2027, 1, 3, 21)
        let game = started(clock)
        clock.set(2027, 1, 3, 23, 59)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 1, "still Day 1 a minute before midnight")
        clock.advance(seconds: 90)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 2, "midnight advances the day once")
        XCTAssertEqual(game.present?.missedDays, [1])
        clock.advance(seconds: 3_600)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 2, "it does not advance again that night")
    }

    func testReopeningBeforeMidnightKeepsTheDay() {
        let clock = FakeClock(2027, 1, 3, 20)
        let game = started(clock)
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("one")], base: nil))
        clock.set(2027, 1, 3, 23, 50)
        let reopened = model(clock)
        XCTAssertEqual(reopened.present?.gameDayNow, 1)
        XCTAssertEqual(reopened.state.completedDays, [1])
        clock.set(2027, 1, 4, 0, 5)
        let afterMidnight = model(clock)
        XCTAssertEqual(afterMidnight.present?.gameDayNow, 2)
        XCTAssertEqual(afterMidnight.present?.missedDays, [])
    }

    func testSpringForward() {
        // US clocks spring forward at 2 a.m. on 14 March 2027: that day has 23 hours.
        let clock = FakeClock(2027, 3, 13, 23, 30)
        let game = started(clock)
        clock.set(2027, 3, 14, 0, 30)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 2)
        clock.set(2027, 3, 14, 23, 30)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 2)
        clock.set(2027, 3, 15, 0, 10)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 3)
        // A fixed 24-hour step from 23:30 on the 13th lands at 00:30 on the 15th, skipping a day.
        let fixed = FakeClock(2027, 3, 13, 23, 30)
        fixed.advance(seconds: 86_400)
        XCTAssertEqual(LocalDate(date: fixed.now, timeZone: fixed.timeZone).description, "2027-03-15")
    }

    func testFallBack() {
        // US clocks fall back at 2 a.m. on 7 November 2027: that day has 25 hours.
        let clock = FakeClock(2027, 11, 6, 23, 0)
        let game = started(clock)
        clock.set(2027, 11, 7, 1, 30)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 2)
        clock.set(2027, 11, 7, 23, 59)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 2)
        clock.set(2027, 11, 8, 0, 1)
        game.refresh()
        XCTAssertEqual(game.present?.gameDayNow, 3)
    }

    func testSuspendedForSeveralDays() {
        let clock = FakeClock(2027, 1, 3, 20)
        let game = started(clock)
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("one")], base: nil))
        clock.advance(days: 5)
        let resumed = model(clock)          // a relaunch after the app was suspended and closed
        XCTAssertEqual(resumed.present?.gameDayNow, 6)
        XCTAssertEqual(resumed.present?.missedDays, [2, 3, 4, 5])
        game.refresh()                      // the same model, brought back to the foreground
        XCTAssertEqual(game.present?.gameDayNow, 6)
    }

    func testMakeUpDoesNotAdvanceTheDay() {
        let clock = FakeClock(2027, 1, 3, 20)
        let game = started(clock)
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("one")], base: nil))
        clock.advance(days: 2)
        game.refresh()
        XCTAssertEqual(game.present?.missedDays, [2])
        XCTAssertTrue(game.finish(day: 2, blocks: [.text("made up")], base: nil))
        XCTAssertEqual(game.present?.gameDayNow, 3)
        XCTAssertEqual(game.present?.missedDays, [])
        XCTAssertEqual(game.present?.streak, 0, "a make-up does not add to the streak")
        XCTAssertEqual(game.present?.playCounter, 2)
    }

    func testRewindSurvivesReopeningAndExtendsTheYear() {
        let clock = FakeClock(2027, 1, 3, 20)
        let game = started(clock)
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("one")], base: nil))
        clock.advance(days: 2)
        game.refresh()
        let yearEndBefore = game.present!.projectedYearEnd
        XCTAssertTrue(game.present!.rewindPreview.available)
        game.confirmRewind()
        XCTAssertEqual(game.present?.gameDayNow, 2)
        XCTAssertEqual(game.present!.projectedYearEnd, yearEndBefore.adding(days: 1))
        XCTAssertTrue(game.finish(day: 2, blocks: [.text("two")], base: nil))
        clock.set(2027, 1, 5, 23, 0)
        let reopened = model(clock)
        XCTAssertEqual(reopened.present?.gameDayNow, 2)
        XCTAssertEqual(reopened.state.rewindUses, 1)
        XCTAssertEqual(reopened.rewindHistory.map(\.to), [2])
    }

    func testRetiredOffsetHasNoEffect() {
        UserDefaults.standard.set(30, forKey: GameModel.retiredOffsetKey)
        let clock = FakeClock(2027, 1, 3, 20)
        let game = started(clock)
        XCTAssertEqual(game.present?.gameDayNow, 1)
        XCTAssertNil(UserDefaults.standard.object(forKey: GameModel.retiredOffsetKey))
    }
}
