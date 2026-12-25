import EverlightCore
import Foundation
import Observation

/// The app's view of the journey: loads the store, derives state with the
/// engine and turns player actions into events (STATE_MODEL §3).
@MainActor
@Observable
final class GameModel {
    enum Phase: Equatable {
        case loading
        case contentMissing
        case notStarted
        case playing
    }

    private(set) var phase: Phase = .loading
    private(set) var pack: ContentPack?
    private(set) var schedule: Schedule?
    private(set) var dealer: Dealer?
    private(set) var journal = JournalSnapshot()
    private(set) var drafts: [EntryID: Draft] = [:]
    private(set) var state = DerivedState()
    private(set) var present: PresentState?
    var lastError: String?

    /// Increases whenever the journal changes, so sync can push new records.
    private(set) var journalGeneration = 0

    let store: LocalStore
    private var device: DeviceRecord
    private var factory: EventFactory?
    private let rules = RulesConfig.v1

    /// Days added to the clock by the tester tools. Always 0 in Production.
    private(set) var testDayOffset = 0

    init(store: LocalStore, pack: ContentPack?) {
        self.store = store
        self.pack = pack
        if let saved = store.loadDevice() {
            device = saved
        } else {
            device = DeviceRecord(deviceID: DeviceID(UUID()), clockWall: 0, clockCounter: 0, sequence: 0)
        }
    }

    // MARK: Time

    var now: Date { Date().addingTimeInterval(TimeInterval(testDayOffset) * 86_400) }
    var timeZone: TimeZone { .current }
    var today: LocalDate { LocalDate(date: now, timeZone: timeZone) }

    #if !PRODUCTION
    func advanceTestClock(days: Int) {
        testDayOffset += days
        UserDefaults.standard.set(testDayOffset, forKey: "EverlightTestDayOffset")
        Log.info(.calendar, "test_clock_advanced", [("offset_days", .int(testDayOffset))])
        refresh()
    }
    #endif

    // MARK: Loading

    func load() {
        #if !PRODUCTION
        testDayOffset = UserDefaults.standard.integer(forKey: "EverlightTestDayOffset")
        #endif
        guard let pack else {
            phase = .contentMissing
            Log.error(.content, "content_pack_missing")
            return
        }
        schedule = Schedule(pack: pack)
        journal = store.loadJournal()
        drafts = store.loadDrafts()
        let clock = HLCClock.recovering(deviceID: device.deviceID, savedWall: device.clockWall,
                                        savedCounter: device.clockCounter,
                                        storedStamps: journal.events.map(\.hlc) + journal.revisions.map(\.hlc))
        device.clockWall = clock.highWaterWall
        device.clockCounter = clock.highWaterCounter
        device.sequence = max(device.sequence, journal.events.filter { $0.deviceID == device.deviceID }
            .map(\.deviceSequence).max() ?? 0)
        refresh()
        Log.info(.journal, "journal_loaded", [("events", .int(journal.events.count)),
                                              ("revisions", .int(journal.revisions.count))])
    }

    /// Re-derives state; call at launch, at midnight, on foreground and after sync.
    func refresh() {
        guard let schedule else { return }
        state = Engine.derive(events: journal.events, schedule: schedule, rules: rules)
        if let parameters = state.parameters, let pack {
            if dealer?.seed != parameters.seed { dealer = Dealer(pack: pack, seed: parameters.seed) }
            if factory == nil, let id = state.playthroughID {
                factory = makeFactory(id)
            }
            present = Engine.present(state, today: today, schedule: schedule, rules: rules)
            phase = .playing
        } else {
            present = nil
            phase = .notStarted
        }
        if !state.integrityErrors.isEmpty {
            Log.error(.journal, "integrity_errors", [("count", .int(state.integrityErrors.count))])
        }
    }

    private func makeFactory(_ id: PlaythroughID) -> EventFactory {
        EventFactory(playthroughID: id, deviceID: device.deviceID,
                     clock: HLCClock(deviceID: device.deviceID, highWaterWall: device.clockWall,
                                     highWaterCounter: device.clockCounter),
                     sequence: device.sequence, rules: rules)
    }

    // MARK: Reading

    func offer(forGameDay day: Int) -> (kind: AssignmentKind, items: [ContentItem]) {
        dealer?.offer(forGameDay: day) ?? (.daily, [])
    }

    func lead(onGameDay day: Int) -> Lead? {
        guard let number = schedule?.leadNumberByDay[day] else { return nil }
        return pack?.leads.first { $0.number == number }
    }

    func dayType(_ day: Int) -> DayType { schedule?.type(of: day) ?? .ordinary }

    func fictionalDateText(_ day: Int) -> String {
        guard let pack, let date = pack.calendar.date(forGameDay: day) else { return "Day \(day)" }
        return "\(date.day) \(pack.calendar.months[date.monthIndex].name)"
    }

    func season(_ day: Int) -> String? { pack?.calendar.season(forGameDay: day) }

    func entryID(forDay day: Int) -> EntryID? {
        state.playthroughID.map { EntryID.derived(playthrough: $0, key: .day(day)) }
    }

    var restorationEntryID: EntryID? {
        state.playthroughID.map { EntryID.derived(playthrough: $0, key: .restoration) }
    }

    func revisions(for entry: EntryID) -> [StoredRevision] {
        journal.revisions.filter { $0.entryID == entry }
    }

    func displayed(for entry: EntryID) -> DisplayedRevision {
        RevisionRules.displayed(revisions: revisions(for: entry).map(\.node),
                                resolutions: state.resolutionsByEntry[entry] ?? [])
    }

    /// The writing to show for an entry, and whether two versions conflict.
    func shownRevision(for entry: EntryID) -> (revision: StoredRevision?, conflictHeads: [StoredRevision]) {
        let all = revisions(for: entry)
        func find(_ id: RevisionID) -> StoredRevision? { all.first { $0.id == id } }
        switch displayed(for: entry) {
        case .none: return (nil, [])
        case .single(let id): return (find(id), [])
        case .conflict(let shown, let heads): return (find(shown), heads.compactMap(find))
        }
    }

    func draft(for entry: EntryID) -> Draft? { drafts[entry] }

    var completionPercent: Int {
        Int((Double(state.completedDays.count) / Double(rules.yearLength) * 100).rounded(.down))
    }

    /// Restoration pieces earned: one per completed lead.
    var earnedLeadNumbers: [Int] {
        guard let schedule else { return [] }
        return state.completedDays.compactMap { schedule.leadNumberByDay[$0] }.sorted()
    }

    // MARK: Actions

    func saveDraft(_ draft: Draft, for entry: EntryID) {
        if draft.isEmpty { drafts[entry] = nil } else { drafts[entry] = draft }
        persistDrafts()
    }

    func startJourney() {
        guard let pack, state.parameters == nil else { return }
        var newFactory = makeFactory(PlaythroughID(UUID()))
        let event = newFactory.start(now: now, timeZone: timeZone, seed: .random(), contentPackID: pack.id,
                                     contentPackVersion: pack.version, calendarVersion: pack.calendar.version)
        factory = newFactory
        append(events: [event], revisions: [])
        Log.info(.journal, "journey_started")
    }

    /// Finish a day's entry: saves an immutable revision, then the completion.
    func finish(day: Int, text: String, drawing: Data?) {
        guard var factory, let entry = entryID(forDay: day) else { return }
        let card = offer(forGameDay: day).items.first?.ref
        let revision = makeRevision(entry: entry, day: day, text: text, drawing: drawing, card: card, factory: &factory)
        do {
            let event = try factory.complete(day: day, revisionID: revision.id,
                                             assignmentID: state.playthroughID.map {
                                                 AssignmentID.derived(playthrough: $0, gameDay: day, kind: offer(forGameDay: day).kind)
                                             },
                                             state: state, now: now, timeZone: timeZone)
            self.factory = factory
            drafts[entry] = nil
            persistDrafts()
            append(events: [event], revisions: [revision])
            Log.info(.journal, "entry_completed", [("game_day", .int(day)),
                                                   ("origin", .identifier(event.completion?.recordedOrigin.rawValue ?? "unknown"))])
        } catch {
            report(error, "complete_failed")
        }
    }

    /// Save a new version of an entry already finished (no new completion).
    func saveEdit(entry: EntryID, day: Int?, text: String, drawing: Data?, card: ContentRef?) {
        guard var factory else { return }
        let revision = makeRevision(entry: entry, day: day, text: text, drawing: drawing, card: card, factory: &factory)
        self.factory = factory
        drafts[entry] = nil
        persistDrafts()
        append(events: [], revisions: [revision])
        Log.info(.journal, "entry_edited")
    }

    func resolveReplay(day: Int, keep: Bool, text: String?, drawing: Data?) {
        guard var factory, let present, let entry = entryID(forDay: day) else { return }
        var revisions: [StoredRevision] = []
        if !keep {
            let card = shownRevision(for: entry).revision?.card
            revisions.append(makeRevision(entry: entry, day: day, text: text ?? "", drawing: drawing, card: card, factory: &factory))
        }
        do {
            let event = try factory.resolveReplay(day: day, choice: keep ? .keep : .rewrite, revisionID: revisions.first?.id,
                                                  present: present, state: state, now: now, timeZone: timeZone)
            self.factory = factory
            append(events: [event], revisions: revisions)
            Log.info(.rewind, "replay_resolved", [("choice", .identifier(keep ? "keep" : "rewrite"))])
        } catch {
            report(error, "replay_failed")
        }
    }

    func confirmRewind() {
        guard var factory, let present else { return }
        do {
            let event = try factory.rewind(preview: present, state: state, now: now, timeZone: timeZone)
            self.factory = factory
            append(events: [event], revisions: [])
            Log.info(.rewind, "rewind_confirmed", [("missed", .int(present.rewindPreview.missedCount)),
                                                   ("days_rewound", .int(present.rewindPreview.daysRewound))])
        } catch {
            report(error, "rewind_failed")
        }
    }

    func resolveConflict(entry: EntryID, heads: [StoredRevision], keep selected: RevisionID) {
        guard var factory else { return }
        do {
            let event = try factory.resolveConflict(entryID: entry, resolvedHeads: heads.map(\.id), selected: selected,
                                                    state: state, now: now, timeZone: timeZone)
            self.factory = factory
            append(events: [event], revisions: [])
            Log.info(.sync, "conflict_resolved")
        } catch {
            report(error, "conflict_resolution_failed")
        }
    }

    func completeRestoration(text: String, drawing: Data?) {
        guard var factory, let entry = restorationEntryID else { return }
        let revision = makeRevision(entry: entry, day: nil, text: text, drawing: drawing,
                                    card: pack?.restorationPrompt.ref, factory: &factory)
        do {
            let event = try factory.completeRestoration(revisionID: revision.id, state: state, now: now, timeZone: timeZone)
            self.factory = factory
            drafts[entry] = nil
            persistDrafts()
            append(events: [event], revisions: [revision])
            Log.info(.endings, "restoration_completed", [("pieces", .int(earnedLeadNumbers.count))])
        } catch {
            report(error, "restoration_failed")
        }
    }

    func revealEnding() {
        guard var factory, let present, state.revealedEnding == nil else { return }
        do {
            let event = try factory.revealEnding(present: present, state: state, now: now, timeZone: timeZone)
            self.factory = factory
            append(events: [event], revisions: [])
            Log.info(.endings, "ending_revealed", [("ending", .identifier(present.ending?.rawValue ?? "unknown"))])
        } catch {
            report(error, "ending_reveal_failed")
        }
    }

    /// Adds records from another device. Duplicates are ignored.
    func merge(events: [Event], revisions: [StoredRevision]) {
        let knownEvents = Set(journal.events.map(\.id))
        let knownRevisions = Set(journal.revisions.map(\.id))
        let newEvents = events.filter { !knownEvents.contains($0.id) }
        let newRevisions = revisions.filter { !knownRevisions.contains($0.id) }
        guard !newEvents.isEmpty || !newRevisions.isEmpty else { return }
        factory?.receive(newEvents)
        factory?.receive(stamps: newRevisions.map(\.hlc))
        journal.events += newEvents
        journal.revisions += newRevisions
        persistJournal(bumpGeneration: false)
        refresh()
        Log.info(.sync, "records_merged", [("events", .int(newEvents.count)), ("revisions", .int(newRevisions.count))])
    }

    // MARK: Helpers

    private func makeRevision(entry: EntryID, day: Int?, text: String, drawing: Data?, card: ContentRef?,
                              factory: inout EventFactory) -> StoredRevision {
        let parent = shownRevision(for: entry)
        let parents = parent.conflictHeads.isEmpty ? (parent.revision.map { [$0.id] } ?? []) : parent.conflictHeads.map(\.id)
        let stamp = factory.stamp(now: now)
        return StoredRevision(id: RevisionID(UUID()), entryID: entry, gameDay: day, parentIDs: parents, hlc: stamp,
                              deviceID: device.deviceID, text: text, drawing: drawing, card: card, createdAtUTC: now)
    }

    private func append(events: [Event], revisions: [StoredRevision]) {
        journal.events += events
        journal.revisions += revisions
        persistJournal(bumpGeneration: true)
        refresh()
    }

    private func persistJournal(bumpGeneration: Bool) {
        if let factory {
            device.clockWall = factory.clock.highWaterWall
            device.clockCounter = factory.clock.highWaterCounter
            device.sequence = factory.sequence
        }
        do {
            try store.saveJournal(journal)
            try store.saveDevice(device)
            if bumpGeneration { journalGeneration += 1 }
        } catch {
            report(error, "journal_save_failed")
        }
    }

    private func persistDrafts() {
        do { try store.saveDrafts(drafts) } catch { report(error, "draft_save_failed") }
    }

    private func report(_ error: Error, _ event: StaticString) {
        Log.error(.journal, event)
        lastError = "Something went wrong. Your writing is saved as a draft."
    }
}
