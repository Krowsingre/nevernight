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

/// Whether the writing behind a completion is on this device (SYNC_SPEC §4.1).
enum WritingAvailability: Equatable {
    case available, waiting, missing, unreadable
}

/// Why the journal can't be used right now. The model never writes in these
/// states, and never offers a new journey over an existing journal.
enum StorageProblem: Equatable {
    case unavailable
    case corrupted(damagedCopy: URL?, backupAvailable: Bool)
    case unsupported(version: Int)
}

/// The app's view of the journey: loads the store, derives state with the
/// engine and turns player actions into events (STATE_MODEL §3).
@MainActor
@Observable
final class GameModel {
    enum Phase: Equatable {
        case loading
        case contentMissing
        case storageProblem(StorageProblem)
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
    /// A message for the app-level alert, for actions outside the editor.
    var lastError: String?
    /// True when an unreadable drafts file was set aside at launch.
    private(set) var draftsWereDamaged = false

    /// Increases whenever the journal changes, so sync can push new records.
    private(set) var journalGeneration = 0

    let store: any JournalStorage
    @ObservationIgnored private let clock: AppClock
    private var device: DeviceRecord
    private var factory: EventFactory?
    private let rules = RulesConfig.v1
    @ObservationIgnored private var midnightTask: Task<Void, Never>?

    /// Earlier builds kept a tester clock offset under this key. It is removed
    /// at launch and never read, so it cannot affect gameplay after an upgrade.
    static let retiredOffsetKey = "EverlightTestDayOffset"

    init(store: any JournalStorage, pack: ContentPack?, clock: AppClock = SystemClock()) {
        self.store = store
        self.pack = pack
        self.clock = clock
        device = store.loadDevice() ?? DeviceRecord(deviceID: DeviceID(UUID()), clockWall: 0, clockCounter: 0, sequence: 0)
    }

    var deviceID: DeviceID { device.deviceID }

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

        switch store.loadJournal() {
        case .none:
            journal = JournalSnapshot()
        case .loaded(let loaded):
            journal = loaded
        case .unavailable:
            phase = .storageProblem(.unavailable)
            return
        case .corrupted:
            let copy = store.preserveDamagedJournal()
            phase = .storageProblem(.corrupted(damagedCopy: copy, backupAvailable: store.loadBackup() != nil))
            return
        case .unsupported(let version):
            phase = .storageProblem(.unsupported(version: version))
            Log.error(.journal, "journal_from_newer_version", [("format", .int(version))])
            return
        }

        let loadedDrafts = store.loadDrafts()
        drafts = loadedDrafts.drafts
        draftsWereDamaged = loadedDrafts.damaged
        missingTracking = store.loadValue([String: [String]].self, named: "missing-tracking.json") ?? [:]
        unreadable = store.loadValue([String: String].self, named: "unreadable-revisions.json") ?? [:]

        let clock = HLCClock.recovering(deviceID: device.deviceID, savedWall: device.clockWall,
                                        savedCounter: device.clockCounter,
                                        storedStamps: journal.events.map(\.hlc) + journal.revisions.map(\.hlc))
        device.clockWall = clock.highWaterWall
        device.clockCounter = clock.highWaterCounter
        device.sequence = max(device.sequence, journal.events.filter { $0.deviceID == device.deviceID }
            .map(\.deviceSequence).max() ?? 0)
        refresh()
        removeFinishedDrafts()
        Log.info(.journal, "journal_loaded", [("events", .int(journal.events.count)),
                                              ("revisions", .int(journal.revisions.count))])
    }

    /// Restores the journal from the backup kept before the last write.
    @discardableResult
    func restoreBackup() -> Bool {
        guard let backup = store.loadBackup() else { return false }
        do {
            try store.saveJournal(backup)
            Log.info(.journal, "journal_restored_from_backup")
            phase = .loading
            load()
            return true
        } catch {
            Log.error(.journal, "journal_restore_failed")
            return false
        }
    }

    /// Tries loading again, for example once the device is unlocked.
    func retryLoad() {
        phase = .loading
        load()
    }

    /// A finished entry whose draft cleanup was interrupted leaves a draft that
    /// matches a saved revision exactly. Those drafts are removed at launch.
    private func removeFinishedDrafts() {
        let finished = drafts.filter { entry, draft in
            revisions(for: entry).contains { $0.blocks == draft.blocks.trimmed }
        }.map(\.key)
        guard !finished.isEmpty else { return }
        for entry in finished { drafts[entry] = nil }
        try? store.saveDrafts(drafts)
        Log.info(.journal, "finished_drafts_removed", [("count", .int(finished.count))])
    }

    /// Re-derives state; call at launch, at midnight, on foreground and after sync.
    func refresh() {
        guard let schedule, canWrite || phase == .loading else { return }
        state = Engine.derive(events: journal.events, schedule: schedule, rules: rules)
        if let parameters = state.parameters, let pack, let id = state.playthroughID {
            if dealer?.seed != parameters.seed { dealer = Dealer(pack: pack, seed: parameters.seed) }
            // If sync changed which journey is active, the factory follows it (audit NN-10).
            if factory?.playthroughID != id { factory = makeFactory(id) }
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

    private var canWrite: Bool { phase == .notStarted || phase == .playing }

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

    func revision(_ id: RevisionID?) -> StoredRevision? {
        guard let id else { return nil }
        return journal.revisions.first { $0.id == id }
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

    /// Other journeys found in this journal, for example one begun on another
    /// device. They are kept; only the earliest started is active.
    var otherJourneys: [PlaythroughParameters] {
        journal.events.compactMap { event -> PlaythroughParameters? in
            guard event.kind == .playthroughStarted, event.playthroughID != state.playthroughID else { return nil }
            return event.started
        }
    }

    // MARK: Writing availability (SYNC_SPEC §4.1)

    /// Launch IDs during which a full fetch finished with each revision still
    /// absent, per revision (audit NN-05).
    @ObservationIgnored private var missingTracking: [String: [String]] = [:]
    /// Revisions that arrived but failed their integrity check, with their entry.
    private var unreadable: [String: String] = [:]

    func availability(ofDay day: Int) -> WritingAvailability {
        guard let entry = entryID(forDay: day), state.completedDays.contains(day) else { return .available }
        let referenced = (state.completionsByDay[day] ?? []).sorted { $0.order < $1.order }.map(\.facts.revisionID)
        return availability(entry: entry, referenced: referenced)
    }

    var restorationAvailability: WritingAvailability {
        guard let entry = restorationEntryID, state.restorationCompleted else { return .available }
        return availability(entry: entry, referenced: [])
    }

    private func availability(entry: EntryID, referenced: [RevisionID]) -> WritingAvailability {
        let present = Set(revisions(for: entry).map(\.id))
        // A newer revision that arrived damaged is never hidden by an older readable one (NN-06).
        if unreadable.values.contains(entry.uuid.uuidString) { return .unreadable }
        guard let latest = referenced.last, !present.contains(latest) else {
            return present.isEmpty && !referenced.isEmpty ? .waiting : .available
        }
        return Set(missingTracking[latest.uuid.uuidString] ?? []).count >= 3 ? .missing : .waiting
    }

    /// Called by sync after a full fetch with nothing pending. Each absent
    /// revision is counted once per launch; three launches make it "missing".
    func noteFullFetchCompleted(launchID: String) {
        var changed = false
        for (_, completions) in state.completionsByDay {
            for completion in completions where revision(completion.facts.revisionID) == nil {
                let key = completion.facts.revisionID.uuid.uuidString
                var launches = missingTracking[key] ?? []
                if !launches.contains(launchID) {
                    launches.append(launchID)
                    missingTracking[key] = launches
                    changed = true
                }
            }
        }
        if changed { try? store.saveValue(missingTracking, named: "missing-tracking.json") }
    }

    /// Records revisions that arrived but failed their integrity check, keeping
    /// which entry they belong to so the entry shows "needs attention".
    func markUnreadable(_ items: [(revision: RevisionID, entry: EntryID)]) {
        guard !items.isEmpty else { return }
        for item in items { unreadable[item.revision.uuid.uuidString] = item.entry.uuid.uuidString }
        try? store.saveValue(unreadable, named: "unreadable-revisions.json")
        Log.error(.sync, "unreadable_revisions", [("count", .int(items.count))])
    }

    var unreadableCount: Int { unreadable.count }

    /// Clears tracking when iCloud accounts change, so another account's
    /// history never classifies this one's writing.
    func resetAvailabilityTracking() {
        missingTracking = [:]
        try? store.saveValue(missingTracking, named: "missing-tracking.json")
    }

    /// Days whose writing is not available: shown in the Journal, not on every row.
    var syncProblemDays: [Int] {
        state.completedDays.sorted().filter { availability(ofDay: $0) != .available }
    }

    var missingRevisionCount: Int { syncProblemDays.filter { availability(ofDay: $0) == .missing }.count }

    // MARK: Progress

    var completionPercent: Int {
        Int((Double(state.completedDays.count) / Double(rules.yearLength) * 100).rounded(.down))
    }

    /// Explains the streak from the rules in force, so the words follow the rules (NN-13).
    var streakRuleText: String {
        var text = "The streak counts nights you wrote on the day itself. Make-ups count toward days played, not the streak."
        if rules.replayCountsForStreak.value {
            text += " On a day that comes round again after Rewind Time, keeping or rewriting the entry also counts."
        }
        return text
    }

    /// Rewinds this device confirmed that were merged into another device's.
    var reconciliations: [RewindReconciliation] {
        Engine.reconciliations(state, device: device.deviceID, rules: rules)
    }

    /// Canonical rewinds in order, as "Day from → Day to".
    var rewindHistory: [(from: Int, to: Int)] {
        state.canonicalRewinds.map { ($0.facts.fromGameDay, $0.facts.destinationGameDay) }
    }

    /// Restoration pieces earned: one per completed lead.
    var earnedLeadNumbers: [Int] {
        guard let schedule else { return [] }
        return state.completedDays.compactMap { schedule.leadNumberByDay[$0] }.sorted()
    }

    /// Everything a Journal search looks through for one day: drafts, every
    /// version, the card, the day number and its type (NN-11).
    func searchableText(forDay day: Int) -> String {
        var parts = ["day \(day)", roleLabel(day), fictionalDateText(day)]
        if let entry = entryID(forDay: day) {
            if let draft = drafts[entry] { parts.append(draft.blocks.plainText) }
            parts += revisions(for: entry).map(\.plainText)
            if let card = shownRevision(for: entry).revision?.card { parts.append(card.textSnapshot) }
        }
        parts += offer(forGameDay: day).items.map(\.text)
        return parts.joined(separator: " ").lowercased()
    }

    // MARK: Actions
    //
    // Every action is all-or-nothing: the journal is written first, and only
    // after it is safely on disk does the model adopt the change and remove
    // the draft. A failed write changes nothing and returns false (NN-01).

    /// Saves a draft. Returns false if it could not be written.
    @discardableResult
    func saveDraft(_ draft: Draft, for entry: EntryID) -> Bool {
        var next = drafts
        if draft.isEmpty { next[entry] = nil } else { next[entry] = draft }
        do {
            try store.saveDrafts(next)
            drafts = next
            return true
        } catch {
            Log.error(.journal, "draft_save_failed")
            return false
        }
    }

    @discardableResult
    func startJourney() -> Bool {
        guard let pack, state.parameters == nil, phase == .notStarted else { return false }
        var newFactory = makeFactory(PlaythroughID(UUID()))
        let event = newFactory.start(now: now, timeZone: timeZone, seed: .random(), contentPackID: pack.id,
                                     contentPackVersion: pack.version, calendarVersion: pack.calendar.version)
        let ok = commit(events: [event], revisions: [], clearing: [], factory: newFactory)
        if ok { Log.info(.journal, "journey_started") } else { lastError = "Couldn't begin the journey. Please try again." }
        return ok
    }

    /// Finishes a day's entry. `base` is the revision the player began editing,
    /// captured when the editor opened, never the one shown now (NN-04).
    func finish(day: Int, blocks: [EntryBlock], base: RevisionID?) -> Bool {
        guard var factory, let entry = entryID(forDay: day), !blocks.trimmed.isEmpty else { return false }
        let card = offer(forGameDay: day).items.first?.ref
        let revision = makeRevision(entry: entry, day: day, blocks: blocks.trimmed, card: card, base: base, factory: &factory)
        var events: [Event] = []
        if !state.completedDays.contains(day) {
            do {
                events.append(try factory.complete(day: day, revisionID: revision.id,
                                                   assignmentID: state.playthroughID.map {
                                                       AssignmentID.derived(playthrough: $0, gameDay: day, kind: offer(forGameDay: day).kind)
                                                   },
                                                   state: state, now: now, timeZone: timeZone))
            } catch {
                Log.error(.journal, "complete_failed")
                return false
            }
        }
        // If another device finished this day meanwhile, the writing is kept as
        // a version alongside theirs and the player chooses which shows first.
        let ok = commit(events: events, revisions: [revision], clearing: [entry], factory: factory)
        if ok { Log.info(.journal, "entry_completed", [("game_day", .int(day)), ("new_completion", .bool(!events.isEmpty))]) }
        return ok
    }

    /// Saves a new version of an entry already finished (no new completion).
    func saveEdit(entry: EntryID, day: Int?, blocks: [EntryBlock], card: ContentRef?, base: RevisionID?) -> Bool {
        guard var factory, !blocks.trimmed.isEmpty else { return false }
        let revision = makeRevision(entry: entry, day: day, blocks: blocks.trimmed, card: card, base: base, factory: &factory)
        let ok = commit(events: [], revisions: [revision], clearing: [entry], factory: factory)
        if ok { Log.info(.journal, "entry_edited") }
        return ok
    }

    @discardableResult
    func resolveReplay(day: Int, keep: Bool, blocks: [EntryBlock] = [], base: RevisionID? = nil) -> Bool {
        guard var factory, let present, let entry = entryID(forDay: day) else { return false }
        var revisions: [StoredRevision] = []
        if !keep {
            guard !blocks.trimmed.isEmpty else { return false }
            let card = revision(base)?.card ?? shownRevision(for: entry).revision?.card
            revisions.append(makeRevision(entry: entry, day: day, blocks: blocks.trimmed, card: card, base: base, factory: &factory))
        }
        do {
            let event = try factory.resolveReplay(day: day, choice: keep ? .keep : .rewrite, revisionID: revisions.first?.id,
                                                  present: present, state: state, now: now, timeZone: timeZone)
            let ok = commit(events: [event], revisions: revisions, clearing: keep ? [] : [entry], factory: factory)
            if ok { Log.info(.rewind, "replay_resolved", [("choice", .identifier(keep ? "keep" : "rewrite"))]) }
            else if keep { lastError = "Couldn't save your choice. Please try again." }
            return ok
        } catch {
            Log.error(.rewind, "replay_failed")
            return false
        }
    }

    @discardableResult
    func confirmRewind() -> Bool {
        guard var factory, let present else { return false }
        do {
            let event = try factory.rewind(preview: present, state: state, now: now, timeZone: timeZone)
            let ok = commit(events: [event], revisions: [], clearing: [], factory: factory)
            if ok {
                Log.info(.rewind, "rewind_confirmed", [("missed", .int(present.rewindPreview.missedCount)),
                                                       ("days_rewound", .int(present.rewindPreview.daysRewound))])
            } else {
                lastError = "Couldn't rewind time. Nothing was changed; please try again."
            }
            return ok
        } catch {
            Log.error(.rewind, "rewind_failed")
            return false
        }
    }

    @discardableResult
    func resolveConflict(entry: EntryID, heads: [StoredRevision], keep selected: RevisionID) -> Bool {
        guard var factory else { return false }
        do {
            let event = try factory.resolveConflict(entryID: entry, resolvedHeads: heads.map(\.id), selected: selected,
                                                    state: state, now: now, timeZone: timeZone)
            let ok = commit(events: [event], revisions: [], clearing: [], factory: factory)
            if ok { Log.info(.sync, "conflict_resolved") } else { lastError = "Couldn't save your choice. Both versions are still safe." }
            return ok
        } catch {
            Log.error(.sync, "conflict_resolution_failed")
            return false
        }
    }

    /// Finishes or edits the restoration entry.
    func saveRestoration(blocks: [EntryBlock], base: RevisionID?) -> Bool {
        guard var factory, let entry = restorationEntryID, !blocks.trimmed.isEmpty else { return false }
        let revision = makeRevision(entry: entry, day: nil, blocks: blocks.trimmed,
                                    card: pack?.restorationPrompt.ref, base: base, factory: &factory)
        var events: [Event] = []
        if !state.restorationCompleted {
            do {
                events.append(try factory.completeRestoration(revisionID: revision.id, state: state, now: now, timeZone: timeZone))
            } catch {
                Log.error(.endings, "restoration_failed")
                return false
            }
        }
        let ok = commit(events: events, revisions: [revision], clearing: [entry], factory: factory)
        if ok { Log.info(.endings, "restoration_saved", [("pieces", .int(earnedLeadNumbers.count))]) }
        return ok
    }

    /// D25 (test policy): the ending waits until every eligible lead day's writing
    /// and the restoration entry are here. Ordinary days never block it.
    var endingBlockedByWriting: Bool {
        guard rules.revealRequiresAvailableWriting.value, let schedule else { return false }
        let leadDays = state.eligibleDays.intersection(schedule.leadDays)
        let restorationHere = restorationEntryID.map { !revisions(for: $0).isEmpty } ?? false
        return leadDays.contains { availability(ofDay: $0) != .available } || !restorationHere
            || restorationAvailability != .available
    }

    @discardableResult
    func revealEnding() -> Bool {
        guard var factory, let present, state.revealedEnding == nil, !endingBlockedByWriting else { return false }
        do {
            let event = try factory.revealEnding(present: present, state: state, now: now, timeZone: timeZone)
            let ok = commit(events: [event], revisions: [], clearing: [], factory: factory)
            if ok { Log.info(.endings, "ending_revealed", [("ending", .identifier(present.ending?.rawValue ?? "unknown"))]) }
            else { lastError = "Couldn't open the ending. Please try again." }
            return ok
        } catch {
            Log.error(.endings, "ending_reveal_failed")
            return false
        }
    }

    /// Adds records from another device. Duplicates are ignored. Returns true
    /// only once the records are safely on disk, so sync can acknowledge them
    /// (NN-09). On failure nothing changes.
    func merge(events: [Event], revisions: [StoredRevision]) -> Bool {
        guard canWrite || phase == .loading else { return false }
        let knownEvents = Set(journal.events.map(\.id))
        let knownRevisions = Set(journal.revisions.map(\.id))
        let newEvents = events.filter { !knownEvents.contains($0.id) }
        let newRevisions = revisions.filter { !knownRevisions.contains($0.id) }
        guard !newEvents.isEmpty || !newRevisions.isEmpty else { return true }
        var next = journal
        next.events += newEvents
        next.revisions += newRevisions
        do {
            try store.saveJournal(next)
        } catch {
            Log.error(.sync, "merge_save_failed")
            return false
        }
        journal = next
        factory?.receive(newEvents)
        factory?.receive(stamps: newRevisions.map(\.hlc))
        // A revision that arrives readable clears an earlier unreadable copy.
        let arrived = Set(newRevisions.map { $0.id.uuid.uuidString })
        if !unreadable.keys.filter(arrived.contains).isEmpty {
            unreadable = unreadable.filter { !arrived.contains($0.key) }
            try? store.saveValue(unreadable, named: "unreadable-revisions.json")
        }
        if !missingTracking.keys.filter(arrived.contains).isEmpty {
            missingTracking = missingTracking.filter { !arrived.contains($0.key) }
            try? store.saveValue(missingTracking, named: "missing-tracking.json")
        }
        persistDevice()
        refresh()
        Log.info(.sync, "records_merged", [("events", .int(newEvents.count)), ("revisions", .int(newRevisions.count))])
        return true
    }

    // MARK: Helpers

    /// The parent is the revision the player began editing, so concurrent
    /// writing stays concurrent and conflicts are never resolved implicitly.
    private func makeRevision(entry: EntryID, day: Int?, blocks: [EntryBlock], card: ContentRef?,
                              base: RevisionID?, factory: inout EventFactory) -> StoredRevision {
        let parents = base.flatMap { id in revision(id).map { [$0.id] } } ?? []
        let stamp = factory.stamp(now: now)
        return StoredRevision(id: RevisionID(UUID()), entryID: entry, gameDay: day, parentIDs: parents, hlc: stamp,
                              deviceID: device.deviceID, blocks: blocks, card: card, createdAtUTC: now)
    }

    /// Writes the journal with the new records; adopts them only on success,
    /// then removes the drafts they replace.
    private func commit(events: [Event], revisions: [StoredRevision], clearing entries: [EntryID],
                        factory updated: EventFactory) -> Bool {
        guard canWrite else {
            Log.error(.journal, "write_refused_storage_problem")
            return false
        }
        var next = journal
        next.events += events
        next.revisions += revisions
        do {
            try store.saveJournal(next)
        } catch {
            Log.error(.journal, "journal_save_failed")
            return false
        }
        journal = next
        factory = updated
        persistDevice()
        journalGeneration += 1
        if entries.contains(where: { drafts[$0] != nil }) {
            var cleaned = drafts
            for entry in entries { cleaned[entry] = nil }
            do {
                try store.saveDrafts(cleaned)
                drafts = cleaned
            } catch {
                // The entry is saved; the leftover draft is removed at next launch.
                for entry in entries { drafts[entry] = nil }
                Log.error(.journal, "draft_cleanup_deferred")
            }
        }
        refresh()
        return true
    }

    /// The clock mark is recoverable from stored stamps, so a failed write here
    /// is logged, not fatal.
    private func persistDevice() {
        if let factory {
            device.clockWall = max(device.clockWall, factory.clock.highWaterWall)
            device.clockCounter = factory.clock.highWaterCounter
            device.sequence = max(device.sequence, factory.sequence)
        }
        do { try store.saveDevice(device) } catch { Log.error(.journal, "device_save_failed") }
    }
}
