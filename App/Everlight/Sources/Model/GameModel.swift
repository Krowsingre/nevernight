import EverlightCore
import Foundation
import Observation

/// Where the model reads the time. The app uses the system clock; automated
/// tests inject their own. There is no way to move the clock in any build.
protocol AppClock: AnyObject {
    var now: Date { get }
    var timeZone: TimeZone { get }
}

final class SystemClock: AppClock {
    var now: Date { Date() }
    var timeZone: TimeZone { .current }
}

/// The app's view of the journey: loads the store, derives state with the
/// engine and turns player actions into events (STATE_MODEL §3).
enum WritingAvailability: Equatable {
    case available, waiting, missing, unreadable
}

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
    @ObservationIgnored private let clock: AppClock
    private var device: DeviceRecord
    private var factory: EventFactory?
    private let rules = RulesConfig.v1
    @ObservationIgnored private var midnightTask: Task<Void, Never>?

    /// Earlier builds kept a tester clock offset under this key. It is removed
    /// at launch and never read, so it cannot affect gameplay after an upgrade.
    static let retiredOffsetKey = "EverlightTestDayOffset"

    init(store: LocalStore, pack: ContentPack?, clock: AppClock = SystemClock()) {
        self.store = store
        self.pack = pack
        self.clock = clock
        if let saved = store.loadDevice() {
            device = saved
        } else {
            device = DeviceRecord(deviceID: DeviceID(UUID()), clockWall: 0, clockCounter: 0, sequence: 0)
        }
    }

    // MARK: Time

    var now: Date { clock.now }
    var timeZone: TimeZone { clock.timeZone }
    var today: LocalDate { LocalDate(date: now, timeZone: timeZone) }

    /// Refreshes at the next local midnight, then again each midnight after.
    /// Computed with the calendar, so daylight-saving days are handled.
    func scheduleMidnightRefresh() {
        midnightTask?.cancel()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.startOfDay(for: now)
        guard let next = calendar.date(byAdding: .day, value: 1, to: start) else { return }
        let wait = max(1, next.timeIntervalSince(now) + 1)
        midnightTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            Log.info(.calendar, "midnight_refresh")
            self.refresh()
            self.scheduleMidnightRefresh()
        }
    }

    // MARK: Loading

    func load() {
        if UserDefaults.standard.object(forKey: Self.retiredOffsetKey) != nil {
            UserDefaults.standard.removeObject(forKey: Self.retiredOffsetKey)
            Log.info(.calendar, "retired_clock_offset_removed")
        }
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

    /// "Month name · Day n" on the fictional calendar.
    func fictionalDateText(_ day: Int) -> String {
        guard let pack, let date = pack.calendar.date(forGameDay: day) else { return "Day \(day)" }
        return "\(pack.calendar.months[date.monthIndex].name) · Day \(date.day)"
    }

    func season(_ day: Int) -> String? { pack?.calendar.season(forGameDay: day) }

    func seasonIndex(_ day: Int) -> Int {
        guard let pack, let season = season(day) else { return 0 }
        return pack.calendar.seasons.firstIndex(of: season) ?? 0
    }

    /// What kind of day it is, as players see it: Journal, Event, Lead n or a holy day's name.
    func roleLabel(_ day: Int) -> String {
        switch dayType(day) {
        case .ordinary: return "Journal"
        case .event: return "Event"
        case .lead: return lead(onGameDay: day).map { "Lead \($0.number)" } ?? "Lead"
        case .holiday:
            return pack?.holidays.first { pack?.calendar.gameDay(monthIndex: $0.monthIndex, day: $0.day) == day }?.name ?? "Holy day"
        }
    }

    func upcomingSpecialDays(after day: Int, limit: Int) -> [Int] {
        guard day < 366 else { return [] }
        return Array(((day + 1)...366).filter { dayType($0) != .ordinary }.prefix(limit))
    }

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

    /// Every version of an entry, oldest first, for Earlier and Newer.
    func versions(for entry: EntryID) -> [StoredRevision] {
        revisions(for: entry).sorted { $0.hlc < $1.hlc }
    }

    /// Whether the writing behind a completed day is here (SYNC_SPEC §4.1).
    /// "missing" needs three full fetches with nothing pending; until sync
    /// reports that, an absent revision is "waiting".
    func availability(ofDay day: Int) -> WritingAvailability {
        guard let entry = entryID(forDay: day), state.completedDays.contains(day) else { return .available }
        let referenced = state.completionsByDay[day]?.map(\.facts.revisionID) ?? []
        let present = Set(revisions(for: entry).map(\.id))
        if referenced.contains(where: present.contains) || !present.isEmpty {
            return unreadableRevisions.isDisjoint(with: present) ? .available : .unreadable
        }
        return completedFullFetches >= 3 ? .missing : .waiting
    }

    /// Full fetches with nothing pending, counted by sync across launches.
    var completedFullFetches: Int { UserDefaults.standard.integer(forKey: "EverlightCompletedFullFetches") }
    /// Revisions whose document failed its hash or could not be decoded.
    private(set) var unreadableRevisions: Set<RevisionID> = []

    func markUnreadable(_ ids: [RevisionID]) {
        unreadableRevisions.formUnion(ids)
        if !ids.isEmpty { Log.error(.sync, "unreadable_revisions", [("count", .int(ids.count))]) }
    }

    /// Days whose writing is not available: shown in the Journal, not on every row.
    var syncProblemDays: [Int] {
        state.completedDays.sorted().filter { availability(ofDay: $0) != .available }
    }

    var completionPercent: Int {
        Int((Double(state.completedDays.count) / Double(rules.yearLength) * 100).rounded(.down))
    }

    /// Rewinds this device confirmed that were merged into another device's.
    var reconciliations: [RewindReconciliation] {
        Engine.reconciliations(state, device: device.deviceID, rules: rules)
    }

    /// Canonical rewinds in order, as "Day from → Day to".
    var rewindHistory: [(from: Int, to: Int)] {
        state.canonicalRewinds.map { ($0.facts.fromGameDay, $0.facts.destinationGameDay) }
    }

    func realDate(ofGameDay day: Int) -> LocalDate? {
        guard let start = state.parameters?.startLocalDate else { return nil }
        return start.adding(days: day - 1 + state.totalOffset)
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
    func finish(day: Int, blocks: [EntryBlock]) {
        guard var factory, let entry = entryID(forDay: day), !blocks.trimmed.isEmpty else { return }
        let card = offer(forGameDay: day).items.first?.ref
        let revision = makeRevision(entry: entry, day: day, blocks: blocks.trimmed, card: card, factory: &factory)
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
    func saveEdit(entry: EntryID, day: Int?, blocks: [EntryBlock], card: ContentRef?) {
        guard var factory, !blocks.trimmed.isEmpty else { return }
        let revision = makeRevision(entry: entry, day: day, blocks: blocks.trimmed, card: card, factory: &factory)
        self.factory = factory
        drafts[entry] = nil
        persistDrafts()
        append(events: [], revisions: [revision])
        Log.info(.journal, "entry_edited")
    }

    func resolveReplay(day: Int, keep: Bool, blocks: [EntryBlock] = []) {
        guard var factory, let present, let entry = entryID(forDay: day) else { return }
        var revisions: [StoredRevision] = []
        if !keep {
            let card = shownRevision(for: entry).revision?.card
            guard !blocks.trimmed.isEmpty else { return }
            revisions.append(makeRevision(entry: entry, day: day, blocks: blocks.trimmed, card: card, factory: &factory))
        }
        do {
            let event = try factory.resolveReplay(day: day, choice: keep ? .keep : .rewrite, revisionID: revisions.first?.id,
                                                  present: present, state: state, now: now, timeZone: timeZone)
            self.factory = factory
            drafts[entry] = nil
            persistDrafts()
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

    func completeRestoration(blocks: [EntryBlock]) {
        guard var factory, let entry = restorationEntryID, !blocks.trimmed.isEmpty else { return }
        let revision = makeRevision(entry: entry, day: nil, blocks: blocks.trimmed,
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

    /// D25 (test policy): the ending waits until every eligible lead day's writing
    /// and the restoration entry are here. Ordinary days never block it.
    var endingBlockedByWriting: Bool {
        guard rules.revealRequiresAvailableWriting.value, let schedule else { return false }
        let leadDays = state.eligibleDays.intersection(schedule.leadDays)
        let restorationHere = restorationEntryID.map { !revisions(for: $0).isEmpty } ?? false
        return leadDays.contains { availability(ofDay: $0) != .available } || !restorationHere
    }

    func revealEnding() {
        guard var factory, let present, state.revealedEnding == nil, !endingBlockedByWriting else { return }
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

    private func makeRevision(entry: EntryID, day: Int?, blocks: [EntryBlock], card: ContentRef?,
                              factory: inout EventFactory) -> StoredRevision {
        let parent = shownRevision(for: entry)
        let parents = parent.conflictHeads.isEmpty ? (parent.revision.map { [$0.id] } ?? []) : parent.conflictHeads.map(\.id)
        let stamp = factory.stamp(now: now)
        return StoredRevision(id: RevisionID(UUID()), entryID: entry, gameDay: day, parentIDs: parents, hlc: stamp,
                              deviceID: device.deviceID, blocks: blocks, card: card, createdAtUTC: now)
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
