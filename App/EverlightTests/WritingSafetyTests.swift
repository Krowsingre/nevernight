import EverlightCore
import XCTest
@testable import Everlight

/// A store that fails on purpose, for the audit's failure scenarios.
final class FaultyStore: JournalStorage, @unchecked Sendable {
    let base: LocalStore
    var failJournal = false
    var failDrafts = false

    init(_ base: LocalStore) { self.base = base }

    struct Full: Error {}

    var directory: URL { base.directory }
    func loadJournal() -> JournalLoad { base.loadJournal() }
    func saveJournal(_ journal: JournalSnapshot) throws {
        if failJournal { throw Full() }
        try base.saveJournal(journal)
    }
    func loadBackup() -> JournalSnapshot? { base.loadBackup() }
    func preserveDamagedJournal() -> URL? { base.preserveDamagedJournal() }
    func loadDevice() -> DeviceRecord? { base.loadDevice() }
    func saveDevice(_ record: DeviceRecord) throws { try base.saveDevice(record) }
    func loadDrafts() -> (drafts: [EntryID: Draft], damaged: Bool) { base.loadDrafts() }
    func saveDrafts(_ drafts: [EntryID: Draft]) throws {
        if failDrafts { throw Full() }
        try base.saveDrafts(drafts)
    }
    func loadSyncState(account: String) -> Data? { base.loadSyncState(account: account) }
    func saveSyncState(_ data: Data, account: String) throws { try base.saveSyncState(data, account: account) }
    func removeSyncState(account: String) { base.removeSyncState(account: account) }
    func loadValue<T: Decodable>(_ type: T.Type, named name: String) -> T? { base.loadValue(type, named: name) }
    func saveValue<T: Encodable>(_ value: T, named name: String) throws { try base.saveValue(value, named: name) }
}

/// The regression tests the round-four audit requires (audit section 7).
@MainActor
final class WritingSafetyTests: XCTestCase {
    private var local: LocalStore!
    private var faulty: FaultyStore!
    private let clock = FakeClock(2027, 1, 3, 20)

    override func setUp() async throws {
        local = LocalStore.temporary()
        faulty = FaultyStore(local)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: local.directory)
    }

    private func model(_ store: any JournalStorage) -> GameModel {
        let game = GameModel(store: store, pack: PlaceholderContent.make(), clock: clock)
        game.load()
        return game
    }

    private func draft(_ text: String, base: RevisionID? = nil) -> Draft {
        Draft(blocks: [.text(text)], baseRevisionID: base, updatedAtUTC: clock.now)
    }

    // MARK: Writing preservation (NN-01, NN-02, NN-03)

    func testStorageFillsWhileFinishing() {
        let game = model(faulty)
        XCTAssertTrue(game.startJourney())
        let entry = game.entryID(forDay: 1)!
        XCTAssertTrue(game.saveDraft(draft("an hour of writing"), for: entry))
        faulty.failJournal = true
        XCTAssertFalse(game.finish(day: 1, blocks: [.text("an hour of writing")], base: nil))
        XCTAssertEqual(game.state.completedDays, [], "nothing was recorded")
        XCTAssertEqual(game.draft(for: entry)?.blocks, [.text("an hour of writing")], "the draft is still in memory")
        XCTAssertEqual(model(local).draft(for: entry)?.blocks, [.text("an hour of writing")], "and still on disk")
    }

    func testTerminationBetweenJournalSaveAndDraftRemoval() {
        let game = model(faulty)
        XCTAssertTrue(game.startJourney())
        let entry = game.entryID(forDay: 1)!
        XCTAssertTrue(game.saveDraft(draft("finished"), for: entry))
        faulty.failDrafts = true          // the draft cleanup never reaches disk
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("finished")], base: nil))
        let relaunched = model(local)
        XCTAssertEqual(relaunched.state.completedDays, [1], "the entry was saved first")
        XCTAssertNil(relaunched.draft(for: entry), "the leftover draft is removed at launch")
    }

    func testDamagedJournalIsNeverReplaced() throws {
        let game = model(local)
        XCTAssertTrue(game.startJourney())
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("one")], base: nil))
        let journalURL = local.directory.appendingPathComponent("journal.json")
        let damaged = Data("{ not a journal".utf8)
        try damaged.write(to: journalURL)

        let reopened = model(local)
        guard case .storageProblem(.corrupted(let copy, let backup)) = reopened.phase else {
            return XCTFail("expected recovery mode, got \(reopened.phase)")
        }
        XCTAssertNotNil(copy)
        XCTAssertTrue(backup)
        XCTAssertFalse(reopened.startJourney(), "no new journey over an existing journal")
        XCTAssertEqual(try Data(contentsOf: journalURL), damaged, "the damaged file is untouched")

        XCTAssertTrue(reopened.restoreBackup())
        XCTAssertEqual(reopened.phase, .playing)
    }

    func testJournalFromANewerVersionAsksForAnUpdate() throws {
        try FileManager.default.createDirectory(at: local.directory, withIntermediateDirectories: true)
        try Data(#"{"formatVersion": 99, "events": [], "revisions": []}"#.utf8)
            .write(to: local.directory.appendingPathComponent("journal.json"))
        XCTAssertEqual(model(local).phase, .storageProblem(.unsupported(version: 99)))
    }

    func testDraftFileCannotBeWritten() {
        let game = model(faulty)
        XCTAssertTrue(game.startJourney())
        let entry = game.entryID(forDay: 1)!
        faulty.failDrafts = true
        XCTAssertFalse(game.saveDraft(draft("unsaved"), for: entry))
        XCTAssertNil(game.draft(for: entry), "the model never claims a draft it couldn't write")
    }

    // MARK: Revision parentage (NN-04)

    func testRemoteRevisionArrivesWhileEditing() {
        let phone = model(local)
        XCTAssertTrue(phone.startJourney())
        XCTAssertTrue(phone.finish(day: 1, blocks: [.text("A")], base: nil))
        let entry = phone.entryID(forDay: 1)!
        let base = phone.shownRevision(for: entry).revision!.id      // the phone opens A

        // The iPad's edit of A arrives while the phone is still writing.
        let ipad = StoredRevision(id: RevisionID(UUID()), entryID: entry, gameDay: 1, parentIDs: [base],
                                  hlc: HLC(wallMillis: Int64(clock.now.timeIntervalSince1970 * 1000) + 5, counter: 0, deviceID: DeviceID(UUID())),
                                  deviceID: DeviceID(UUID()), blocks: [.text("B from iPad")], card: nil, createdAtUTC: clock.now)
        XCTAssertTrue(phone.merge(events: [], revisions: [ipad]))

        XCTAssertTrue(phone.saveEdit(entry: entry, day: 1, blocks: [.text("C from phone")], card: nil, base: base))
        let newest = phone.versions(for: entry).last!
        XCTAssertEqual(newest.parentIDs, [base], "the parent is the version the player was editing")
        XCTAssertEqual(phone.shownRevision(for: entry).conflictHeads.count, 2, "two independent edits are a conflict")
    }

    func testEditingDuringAConflictLeavesTheChoiceToThePlayer() {
        let game = model(local)
        XCTAssertTrue(game.startJourney())
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("A")], base: nil))
        let entry = game.entryID(forDay: 1)!
        let other = StoredRevision(id: RevisionID(UUID()), entryID: entry, gameDay: 1, parentIDs: [],
                                   hlc: HLC(wallMillis: 1, counter: 0, deviceID: DeviceID(UUID())), deviceID: DeviceID(UUID()),
                                   blocks: [.text("other device")], card: nil, createdAtUTC: clock.now)
        XCTAssertTrue(game.merge(events: [], revisions: [other]))
        let shown = game.shownRevision(for: entry)
        XCTAssertEqual(shown.conflictHeads.count, 2)
        XCTAssertTrue(game.saveEdit(entry: entry, day: 1, blocks: [.text("edited")], card: nil, base: shown.revision?.id))
        XCTAssertEqual(game.shownRevision(for: entry).conflictHeads.count, 2, "editing one version doesn't resolve the conflict")
    }

    // MARK: Sync durability and availability (NN-05, NN-06, NN-08, NN-09)

    func testDownloadedRecordsThatCannotBeSavedAreNotAccepted() {
        let game = model(faulty)
        XCTAssertTrue(game.startJourney())
        let before = game.journal.revisions.count
        faulty.failJournal = true
        let incoming = StoredRevision(id: RevisionID(UUID()), entryID: game.entryID(forDay: 1)!, gameDay: 1, parentIDs: [],
                                      hlc: HLC(wallMillis: 1, counter: 0, deviceID: DeviceID(UUID())), deviceID: DeviceID(UUID()),
                                      blocks: [.text("remote")], card: nil, createdAtUTC: clock.now)
        XCTAssertFalse(game.merge(events: [], revisions: [incoming]), "sync must not acknowledge these records")
        XCTAssertEqual(game.journal.revisions.count, before)
    }

    /// Completion from another device whose writing hasn't arrived.
    private func remoteCompletionWithoutWriting(into game: GameModel) -> RevisionID {
        let other = GameModel(store: LocalStore.temporary(), pack: PlaceholderContent.make(), clock: clock)
        other.load()
        XCTAssertTrue(other.merge(events: game.journal.events, revisions: game.journal.revisions))
        XCTAssertTrue(other.finish(day: 1, blocks: [.text("written on the iPad")], base: nil))
        let completion = other.journal.events.first { $0.kind == .entryCompleted }!
        XCTAssertTrue(game.merge(events: [completion], revisions: []))
        return completion.completion!.revisionID
    }

    func testNewMissingRevisionAfterManyHistoricalSyncs() {
        let game = model(local)
        XCTAssertTrue(game.startJourney())
        for index in 0..<100 { game.noteFullFetchCompleted(launchID: "earlier-\(index)") }
        _ = remoteCompletionWithoutWriting(into: game)
        XCTAssertEqual(game.availability(ofDay: 1), .waiting, "earlier syncs don't count against new writing")
        game.noteFullFetchCompleted(launchID: "a")
        game.noteFullFetchCompleted(launchID: "a")
        game.noteFullFetchCompleted(launchID: "b")
        XCTAssertEqual(game.availability(ofDay: 1), .waiting, "two launches so far")
        game.noteFullFetchCompleted(launchID: "c")
        XCTAssertEqual(game.availability(ofDay: 1), .missing)
    }

    func testUnreadableRevisionBecomesReadableOnRetry() {
        let game = model(local)
        XCTAssertTrue(game.startJourney())
        XCTAssertTrue(game.finish(day: 1, blocks: [.text("older, readable")], base: nil))
        let entry = game.entryID(forDay: 1)!
        let damagedID = RevisionID(UUID())
        game.markUnreadable([(damagedID, entry)])
        XCTAssertEqual(game.availability(ofDay: 1), .unreadable, "an older readable version doesn't hide it")
        XCTAssertEqual(model(local).availability(ofDay: 1), .unreadable, "and it is remembered across launches")
        let readable = StoredRevision(id: damagedID, entryID: entry, gameDay: 1, parentIDs: [],
                                      hlc: HLC(wallMillis: 2, counter: 0, deviceID: DeviceID(UUID())), deviceID: DeviceID(UUID()),
                                      blocks: [.text("newer, now readable")], card: nil, createdAtUTC: clock.now)
        XCTAssertTrue(game.merge(events: [], revisions: [readable]))
        XCTAssertEqual(game.availability(ofDay: 1), .available)
    }

    func testServerCopyWithDifferentWritingIsNotAccepted() {
        XCTAssertEqual(ServerCopyCheck.compare(localHash: "abc", serverHash: "abc"), .sameRecord)
        XCTAssertEqual(ServerCopyCheck.compare(localHash: "abc", serverHash: "xyz"), .differs)
        XCTAssertEqual(ServerCopyCheck.compare(localHash: "abc", serverHash: nil), .differs)
    }

    // MARK: Accounts and journeys (NN-10)

    func testAccountChangedAndRestored() {
        XCTAssertEqual(AccountGate.decide(owner: nil, current: "alice"), .proceed(adoptOwner: true))
        XCTAssertEqual(AccountGate.decide(owner: "alice", current: "bob"), .paused, "never uploads into another account")
        XCTAssertEqual(AccountGate.decide(owner: "alice", current: "alice"), .proceed(adoptOwner: false), "resumes when restored")
        XCTAssertEqual(AccountGate.decide(owner: "alice", current: nil), .noAccount)
    }

    func testTwoDevicesBeginDifferentJourneys() {
        let phone = model(local)
        XCTAssertTrue(phone.startJourney())
        let active = phone.state.playthroughID
        let laterClock = FakeClock(2027, 1, 3, 21)
        let ipad = GameModel(store: LocalStore.temporary(), pack: PlaceholderContent.make(), clock: laterClock)
        ipad.load()
        XCTAssertTrue(ipad.startJourney())
        XCTAssertTrue(phone.merge(events: ipad.journal.events, revisions: []))
        XCTAssertEqual(phone.state.playthroughID, active, "the earliest journey stays active")
        XCTAssertEqual(phone.otherJourneys.count, 1, "the other is kept and listed")
    }

    func testActiveJourneyChangesDuringSync() {
        let phone = model(local)
        XCTAssertTrue(phone.startJourney())
        let earlierClock = FakeClock(2027, 1, 3, 9)
        let ipad = GameModel(store: LocalStore.temporary(), pack: PlaceholderContent.make(), clock: earlierClock)
        ipad.load()
        XCTAssertTrue(ipad.startJourney())
        let ipadJourney = ipad.state.playthroughID
        XCTAssertTrue(phone.merge(events: ipad.journal.events, revisions: []))
        XCTAssertEqual(phone.state.playthroughID, ipadJourney, "the earlier-started journey becomes active")
        XCTAssertTrue(phone.finish(day: 1, blocks: [.text("on the active journey")], base: nil))
        let completion = phone.journal.events.last { $0.kind == .entryCompleted }
        XCTAssertEqual(completion?.playthroughID, ipadJourney, "new events follow the active journey")
    }

    // MARK: Restoration and search (NN-11, NN-12)

    func testRestorationWritingStaysReadableAfterTheEnding() {
        let game = model(local)
        XCTAssertTrue(game.startJourney())
        clock.advance(days: 366)
        game.refresh()
        XCTAssertTrue(game.present!.yearConcluded)
        XCTAssertTrue(game.saveRestoration(blocks: [.text("the picture, restored")], base: nil))
        XCTAssertTrue(game.revealEnding())
        let reopened = model(local)
        let entry = reopened.restorationEntryID!
        XCTAssertNotNil(reopened.state.revealedEnding)
        XCTAssertEqual(reopened.shownRevision(for: entry).revision?.plainText, "the picture, restored")
        let base = reopened.shownRevision(for: entry).revision?.id
        XCTAssertTrue(reopened.saveRestoration(blocks: [.text("revised after the ending")], base: base))
        XCTAssertEqual(reopened.versions(for: entry).count, 2, "its history is kept")
    }

    func testDraftSearchFindsUnfinishedWriting() {
        let game = model(local)
        XCTAssertTrue(game.startJourney())
        XCTAssertTrue(game.saveDraft(draft("a heron by the mill"), for: game.entryID(forDay: 1)!))
        XCTAssertTrue(game.searchableText(forDay: 1).contains("heron"))
    }
}
