import Foundation

/// A confirmed rewind and its place in the chain (STATE_MODEL §6.2).
public struct RewindRecord: Hashable, Sendable {
    public let id: EventID
    public let facts: RewindFacts
    /// Position in the total order.
    public let order: Int
    /// True for the group's canonical rewind; false for a merged request.
    public let isCanonical: Bool
    /// The canonical rewind this one belongs to (itself if canonical).
    public let canonicalID: EventID
    /// The device that confirmed it.
    public let deviceID: DeviceID
}

/// One completion whose recorded facts were verified.
public struct VerifiedCompletion: Hashable, Sendable {
    public let eventID: EventID
    public let order: Int
    public let targetGameDay: Int
    public let facts: CompletionFacts
    public let recordedLocalDate: LocalDate
}

/// Game state rebuilt from the full set of events (SYNC_SPEC §4).
/// It never depends on "now"; `Engine.present` places it on today's calendar.
public struct DerivedState: Sendable {
    public var playthroughID: PlaythroughID?
    public var parameters: PlaythroughParameters?
    public var rewinds: [RewindRecord] = []
    public var completionsByDay: [Int: [VerifiedCompletion]] = [:]
    public var completedDays: Set<Int> = []
    public var eligibleDays: Set<Int> = []
    public var streakDates: Set<LocalDate> = []
    public var playDates: Set<LocalDate> = []
    /// Replay decisions: day → (order, choice).
    public var replayResolutions: [Int: [(order: Int, choice: ReplayChoice)]] = [:]
    public var restorationCompleted = false
    public var unverifiedEventIDs: Set<EventID> = []
    public var unappliedEventIDs: Set<EventID> = []
    public var integrityErrors: [String] = []
    public var revealedEnding: EndingFacts?
    /// The latest conflict resolutions per entry (STATE_MODEL §5.2).
    public var resolutionsByEntry: [EntryID: [ConflictResolutionFacts]] = [:]

    public init() {}

    public var canonicalRewinds: [RewindRecord] { rewinds.filter(\.isCanonical) }
    public var rewindUses: Int { canonicalRewinds.count }
    /// The offset of the current timeline: the path to the canonical tip, each
    /// rewind applying its confirmed shift. New events are recorded on it.
    public var totalOffset: Int = 0
    /// The tip of the canonical chain: new events record it as `knownRewindID`.
    public var canonicalTip: EventID? { canonicalRewinds.last?.id }
}

/// What a confirmation screen shows for Rewind Time (STATE_MODEL §6.2).
public struct RewindPreview: Hashable, Sendable {
    public let available: Bool
    public let missedCount: Int
    public let fromGameDay: Int
    public let destinationGameDay: Int
    public let daysRewound: Int
    public let usesLeftAfter: Int
}

/// The derived state placed on today's calendar.
public struct RewindReconciliation: Hashable, Sendable {
    public let rewindID: EventID
    public let confirmedDestination: Int
    public let actualDestination: Int
    public let yearEnd: LocalDate
    public let usesLeft: Int
}

public struct PresentState: Sendable {
    public let today: LocalDate
    public let realDayIndex: Int
    public let gameDayNow: Int
    public let yearConcluded: Bool
    public let missedDays: [Int]
    public let pendingReplayDays: [Int]
    public let streak: Int
    public let playCounter: Int
    public let rewindPreview: RewindPreview
    public let eligibleDayCount: Int
    public let eligibleLeadCount: Int
    public let currentLeadCount: Int
    /// The longest run of consecutive streak dates so far.
    public let longestStreak: Int
    /// Days already written that lie ahead of today because of a rewind; they
    /// come round again as replays (STATE_MODEL §6.2).
    public let writtenAheadDays: [Int]
    /// The real date of Day 366 on the current timeline.
    public let projectedYearEnd: LocalDate
    /// nil while the counts are inconsistent (an integrity error).
    public let ending: Ending?
}

public enum Engine {
    public static func realDayIndex(start: LocalDate, date: LocalDate) -> Int {
        LocalDate.daysBetween(start, date) + 1
    }

    /// Rebuilds state from events. Pure: the same set gives the same state in
    /// any arrival order. `playthrough` selects one journey; by default the
    /// earliest started in total order.
    public static func derive(events input: [Event], schedule: Schedule, rules: RulesConfig = .v1,
                              playthrough: PlaythroughID? = nil) -> DerivedState {
        var state = DerivedState()
        var seen = Set<EventID>()
        let events = input.filter { seen.insert($0.id).inserted }.sorted(by: Event.totalOrder)

        guard let start = events.first(where: {
            $0.kind == .playthroughStarted && $0.started != nil && (playthrough == nil || $0.playthroughID == playthrough)
        }), let parameters = start.started else {
            return state
        }
        state.playthroughID = start.playthroughID
        state.parameters = parameters
        let mine = events.filter { $0.playthroughID == start.playthroughID }

        // Pass 1: the rewind tree. Rewinds that share a resolved parent form a
        // group; the first in total order is canonical (STATE_MODEL §6.2).
        var rewindsByID: [EventID: RewindRecord] = [:]
        var groupCanonical: [String: EventID] = [:]
        var depth: [EventID: Int] = [:]
        for (order, event) in mine.enumerated() where event.kind == .rewindConfirmed {
            guard let facts = event.rewind else {
                state.integrityErrors.append("rewind \(event.id.uuid) has no facts")
                continue
            }
            var resolvedParent: EventID?
            if let parent = facts.parentRewindID {
                guard let parentRecord = rewindsByID[parent] else {
                    state.unverifiedEventIDs.insert(event.id)
                    continue
                }
                resolvedParent = parentRecord.canonicalID
            }
            let parentDepth = resolvedParent.flatMap { depth[$0] } ?? 0
            let valid = facts.shift > 0
                && facts.destinationGameDay == facts.fromGameDay - facts.shift
                && facts.destinationGameDay >= 1
                && facts.usesBefore < rules.maximumRewinds
                && (rules.rewindAfterYearEnd.value || facts.fromGameDay <= rules.yearLength)
            guard valid else {
                state.integrityErrors.append("rewind \(event.id.uuid) failed validation")
                continue
            }
            let key = resolvedParent?.uuid.uuidString ?? "root"
            let record: RewindRecord
            if let canonical = groupCanonical[key] {
                record = RewindRecord(id: event.id, facts: facts, order: order, isCanonical: false,
                                      canonicalID: canonical, deviceID: event.deviceID)
            } else if parentDepth + 1 > rules.maximumRewinds {
                state.integrityErrors.append("rewind \(event.id.uuid) exceeds \(rules.maximumRewinds) uses")
                continue
            } else {
                groupCanonical[key] = event.id
                depth[event.id] = parentDepth + 1
                record = RewindRecord(id: event.id, facts: facts, order: order, isCanonical: true,
                                      canonicalID: event.id, deviceID: event.deviceID)
            }
            rewindsByID[event.id] = record
            state.rewinds.append(record)
        }

        // The offset along the path a device knew: each rewind's confirmed
        // shift, canonical or merged (STATE_MODEL §3.3). nil if a rewind on the
        // path has not arrived.
        func pathOffset(_ tip: EventID?) -> Int? {
            var total = 0
            var cursor = tip
            var guardCount = 0
            while let id = cursor {
                guard let record = rewindsByID[id], guardCount <= rules.maximumRewinds * 4 else { return nil }
                total += record.facts.shift
                cursor = record.facts.parentRewindID
                guardCount += 1
            }
            return total
        }

        state.totalOffset = pathOffset(state.canonicalTip) ?? 0

        func verifiedRecordedDay(_ event: Event) -> Bool {
            guard let offset = pathOffset(event.knownRewindID) else {
                state.unverifiedEventIDs.insert(event.id)
                return false
            }
            let expected = realDayIndex(start: parameters.startLocalDate, date: event.recordedLocalDate) - offset
            guard expected == event.recordedGameDay else {
                state.integrityErrors.append("event \(event.id.uuid) recorded game day \(event.recordedGameDay), expected \(expected)")
                return false
            }
            return true
        }

        // Pass 2: everything else, in total order.
        for (order, event) in mine.enumerated() {
            guard let kind = event.kind else {
                state.unappliedEventIDs.insert(event.id)
                continue
            }
            switch kind {
            case .entryCompleted:
                guard let facts = event.completion, let day = event.targetGameDay else {
                    state.integrityErrors.append("completion \(event.id.uuid) is incomplete")
                    continue
                }
                guard verifiedRecordedDay(event) else { continue }
                let expectedOrigin: CompletionOrigin = day == event.recordedGameDay ? .onTime : .makeUp
                let expectedEligible = event.recordedGameDay <= rules.yearLength
                guard (1...rules.yearLength).contains(day), day <= event.recordedGameDay,
                      facts.recordedOrigin == expectedOrigin, facts.recordedEligible == expectedEligible,
                      !(facts.participation.streak && expectedOrigin == .makeUp) else {
                    state.integrityErrors.append("completion \(event.id.uuid) has inconsistent recorded facts")
                    continue
                }
                let completion = VerifiedCompletion(eventID: event.id, order: order, targetGameDay: day,
                                                    facts: facts, recordedLocalDate: event.recordedLocalDate)
                state.completionsByDay[day, default: []].append(completion)
                state.completedDays.insert(day)
                if facts.recordedEligible { state.eligibleDays.insert(day) }
                if facts.participation.streak { state.streakDates.insert(event.recordedLocalDate) }
                if facts.participation.playCounter { state.playDates.insert(event.recordedLocalDate) }

            case .replayResolved:
                guard let facts = event.replay, let day = event.targetGameDay, verifiedRecordedDay(event) else { continue }
                state.replayResolutions[day, default: []].append((order, facts.choice))
                if facts.participation.streak { state.streakDates.insert(event.recordedLocalDate) }
                if facts.participation.playCounter { state.playDates.insert(event.recordedLocalDate) }

            case .restorationCompleted:
                if verifiedRecordedDay(event) { state.restorationCompleted = true }

            case .conflictResolved:
                if let facts = event.resolution { state.resolutionsByEntry[facts.entryID, default: []].append(facts) }

            case .endingRevealed:
                if state.revealedEnding == nil, let facts = event.ending { state.revealedEnding = facts }

            case .playthroughStarted, .rewindConfirmed, .assignmentCreated, .cardSelected:
                continue
            }
        }
        return state
    }

    /// Rewinds this device confirmed that were merged into another device's
    /// concurrent rewind: the data for the reconciliation notice (correction 6, RG-6).
    public static func reconciliations(_ state: DerivedState, device: DeviceID,
                                       rules: RulesConfig = .v1) -> [RewindReconciliation] {
        guard let parameters = state.parameters else { return [] }
        let canonicalByID = Dictionary(uniqueKeysWithValues: state.canonicalRewinds.map { ($0.id, $0) })
        return state.rewinds.filter { !$0.isCanonical && $0.deviceID == device }.compactMap { merged in
            guard let canonical = canonicalByID[merged.canonicalID] else { return nil }
            return RewindReconciliation(
                rewindID: merged.id, confirmedDestination: merged.facts.destinationGameDay,
                actualDestination: canonical.facts.destinationGameDay,
                yearEnd: parameters.startLocalDate.adding(days: rules.yearLength - 1 + state.totalOffset),
                usesLeft: max(0, rules.maximumRewinds - state.rewindUses))
        }
    }

    /// Places derived state on today's calendar.
    public static func present(_ state: DerivedState, today: LocalDate, schedule: Schedule,
                               rules: RulesConfig = .v1) -> PresentState? {
        guard let parameters = state.parameters else { return nil }
        let real = realDayIndex(start: parameters.startLocalDate, date: today)
        let gameDayNow = real - state.totalOffset
        let yearConcluded = gameDayNow > rules.yearLength
        let lastPast = min(gameDayNow - 1, rules.yearLength)
        let missed = lastPast >= 1 ? (1...lastPast).filter { !state.completedDays.contains($0) } : []

        // Pending replays: days completed before a later canonical rewind put
        // them back in the future, with no decision recorded since.
        var pending: [Int] = []
        for (day, completions) in state.completionsByDay where day >= gameDayNow {
            guard let first = completions.map(\.order).min() else { continue }
            let laterRewinds = state.canonicalRewinds.filter { $0.order > first && $0.facts.destinationGameDay <= day }
            guard let lastRewind = laterRewinds.map(\.order).max() else { continue }
            let decided = state.replayResolutions[day]?.contains { $0.order > lastRewind } ?? false
            if !decided { pending.append(day) }
        }

        // Streak: consecutive dates ending today, or yesterday if today has none yet.
        var streak = 0
        var cursor = state.streakDates.contains(today) ? today : today.adding(days: -1)
        while state.streakDates.contains(cursor) {
            streak += 1
            cursor = cursor.adding(days: -1)
        }

        let uses = state.rewindUses
        let previewAvailable = uses < rules.maximumRewinds && !missed.isEmpty
            && (!yearConcluded || rules.rewindAfterYearEnd.value)
        let destination = missed.first ?? gameDayNow
        let preview = RewindPreview(available: previewAvailable, missedCount: missed.count, fromGameDay: gameDayNow,
                                    destinationGameDay: destination, daysRewound: gameDayNow - destination,
                                    usesLeftAfter: max(0, rules.maximumRewinds - uses - 1))

        var longest = 0
        var run = 0
        var previous: LocalDate?
        for date in state.streakDates.sorted() {
            run = (previous.map { LocalDate.daysBetween($0, date) == 1 } ?? false) ? run + 1 : 1
            longest = max(longest, run)
            previous = date
        }
        let ahead = state.completedDays.filter { $0 > gameDayNow && $0 <= rules.yearLength }.sorted()
        let yearEnd = parameters.startLocalDate.adding(days: rules.yearLength - 1 + state.totalOffset)

        let eligibleLeads = state.eligibleDays.intersection(schedule.leadDays).count
        let ending = try? EndingRules.resolve(eligibleDays: state.eligibleDays.count, eligibleLeads: eligibleLeads, rules: rules)

        return PresentState(today: today, realDayIndex: real, gameDayNow: gameDayNow, yearConcluded: yearConcluded,
                            missedDays: missed, pendingReplayDays: pending.sorted(), streak: streak,
                            playCounter: state.playDates.count, rewindPreview: preview,
                            eligibleDayCount: state.eligibleDays.count, eligibleLeadCount: eligibleLeads,
                            currentLeadCount: state.completedDays.intersection(schedule.leadDays).count,
                            longestStreak: longest, writtenAheadDays: ahead, projectedYearEnd: yearEnd,
                            ending: ending)
    }
}
