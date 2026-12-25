import Foundation

public enum ActionError: Error, Equatable {
    case noPlaythrough
    case dayNotPlayable(Int)
    case alreadyCompleted(Int)
    case rewindUnavailable
    case notAReplayDay(Int)
}

/// Creates this device's events with their recorded facts (STATE_MODEL §3.3).
/// The app never builds an Event any other way.
public struct EventFactory: Sendable {
    public let playthroughID: PlaythroughID
    public let deviceID: DeviceID
    public private(set) var clock: HLCClock
    public private(set) var sequence: Int
    public let rules: RulesConfig

    public init(playthroughID: PlaythroughID, deviceID: DeviceID, clock: HLCClock, sequence: Int = 0, rules: RulesConfig = .v1) {
        self.playthroughID = playthroughID
        self.deviceID = deviceID
        self.clock = clock
        self.sequence = sequence
        self.rules = rules
    }

    private mutating func base(kind: EventKind, state: DerivedState?, startDate: LocalDate, target: Int?,
                               now: Date, timeZone: TimeZone, knownRewindID: EventID?, recordedGameDay: Int) -> Event {
        sequence += 1
        let stamp = clock.next(nowMillis: Int64((now.timeIntervalSince1970 * 1000).rounded(.down)))
        return Event(id: EventID(UUID()), playthroughID: playthroughID, deviceID: deviceID, deviceSequence: sequence,
                     hlc: stamp, knownRewindID: knownRewindID, kind: kind, targetGameDay: target,
                     recordedGameDay: recordedGameDay, occurredAtUTC: now,
                     recordedLocalDate: LocalDate(date: now, timeZone: timeZone),
                     recordedTimeZone: timeZone.identifier, rulesVersion: rules.version)
    }

    private func currentDay(_ state: DerivedState, now: Date, timeZone: TimeZone) throws -> (start: LocalDate, gameDay: Int) {
        guard let parameters = state.parameters else { throw ActionError.noPlaythrough }
        let today = LocalDate(date: now, timeZone: timeZone)
        return (parameters.startLocalDate, Engine.realDayIndex(start: parameters.startLocalDate, date: today) - state.totalOffset)
    }

    /// Starts a playthrough. Day 1 is today in the device's time zone.
    public mutating func start(now: Date, timeZone: TimeZone, seed: PlaythroughSeed, contentPackID: String,
                               contentPackVersion: Int, calendarVersion: Int) -> Event {
        let today = LocalDate(date: now, timeZone: timeZone)
        var event = base(kind: .playthroughStarted, state: nil, startDate: today, target: nil, now: now,
                         timeZone: timeZone, knownRewindID: nil, recordedGameDay: 1)
        event.started = PlaythroughParameters(startLocalDate: today, startTimeZone: timeZone.identifier,
                                              startedAtUTC: now, seed: seed,
                                              assignmentAlgorithmVersion: Dealer.algorithmVersion,
                                              rulesVersion: rules.version, contentPackID: contentPackID,
                                              contentPackVersion: contentPackVersion, calendarVersion: calendarVersion)
        return event
    }

    /// The player pressed Finish on a day's entry (today's, or a make-up).
    public mutating func complete(day: Int, revisionID: RevisionID, assignmentID: AssignmentID?,
                                  state: DerivedState, now: Date, timeZone: TimeZone) throws -> Event {
        let (start, gameDay) = try currentDay(state, now: now, timeZone: timeZone)
        guard (1...rules.yearLength).contains(day), day <= gameDay else { throw ActionError.dayNotPlayable(day) }
        guard !state.completedDays.contains(day) else { throw ActionError.alreadyCompleted(day) }
        let origin: CompletionOrigin = day == gameDay ? .onTime : .makeUp
        let participation = ParticipationCredit(
            streak: origin == .onTime,
            playCounter: origin == .onTime || rules.makeUpCountsForPlayCounter.value
        )
        var event = base(kind: .entryCompleted, state: state, startDate: start, target: day, now: now, timeZone: timeZone,
                         knownRewindID: state.canonicalTip, recordedGameDay: gameDay)
        event.completion = CompletionFacts(
            entryID: EntryID.derived(playthrough: playthroughID, key: .day(day)), revisionID: revisionID,
            assignmentID: assignmentID, recordedOrigin: origin, recordedEligible: gameDay <= rules.yearLength,
            participation: participation)
        return event
    }

    /// Keep or rewrite today's replay day.
    public mutating func resolveReplay(day: Int, choice: ReplayChoice, revisionID: RevisionID?, present: PresentState,
                                       state: DerivedState, now: Date, timeZone: TimeZone) throws -> Event {
        let (start, gameDay) = try currentDay(state, now: now, timeZone: timeZone)
        guard present.pendingReplayDays.contains(day), day == gameDay else { throw ActionError.notAReplayDay(day) }
        let credit = rules.replayCountsForStreak.value
        var event = base(kind: .replayResolved, state: state, startDate: start, target: day, now: now, timeZone: timeZone,
                         knownRewindID: state.canonicalTip, recordedGameDay: gameDay)
        event.replay = ReplayFacts(entryID: EntryID.derived(playthrough: playthroughID, key: .day(day)), choice: choice,
                                   revisionID: revisionID,
                                   participation: ParticipationCredit(streak: credit, playCounter: credit))
        return event
    }

    /// The player confirmed Rewind Time with exactly these preview values.
    public mutating func rewind(preview: PresentState, state: DerivedState, now: Date, timeZone: TimeZone) throws -> Event {
        let (start, gameDay) = try currentDay(state, now: now, timeZone: timeZone)
        let p = preview.rewindPreview
        guard p.available, p.fromGameDay == gameDay else { throw ActionError.rewindUnavailable }
        var event = base(kind: .rewindConfirmed, state: state, startDate: start, target: nil, now: now, timeZone: timeZone,
                         knownRewindID: state.canonicalTip, recordedGameDay: gameDay)
        event.rewind = RewindFacts(parentRewindID: state.canonicalTip, missedCount: p.missedCount, fromGameDay: p.fromGameDay,
                                   destinationGameDay: p.destinationGameDay, shift: p.daysRewound,
                                   usesBefore: state.rewindUses)
        return event
    }

    /// Records that a cross-device conflict was resolved (STATE_MODEL §5.2).
    public mutating func resolveConflict(entryID: EntryID, resolvedHeads: [RevisionID], selected: RevisionID,
                                         state: DerivedState, now: Date, timeZone: TimeZone) throws -> Event {
        let (start, gameDay) = try currentDay(state, now: now, timeZone: timeZone)
        var event = base(kind: .conflictResolved, state: state, startDate: start, target: nil, now: now, timeZone: timeZone,
                         knownRewindID: state.canonicalTip, recordedGameDay: gameDay)
        event.resolution = ConflictResolutionFacts(resolutionID: UUID(), entryID: entryID, resolvedHeadIDs: resolvedHeads,
                                                   selectedRevisionID: selected)
        return event
    }

    /// The player finished the restoration entry after the year concluded.
    public mutating func completeRestoration(revisionID: RevisionID, state: DerivedState, now: Date,
                                             timeZone: TimeZone) throws -> Event {
        let (start, gameDay) = try currentDay(state, now: now, timeZone: timeZone)
        guard gameDay > rules.yearLength else { throw ActionError.dayNotPlayable(gameDay) }
        var event = base(kind: .restorationCompleted, state: state, startDate: start, target: nil, now: now,
                         timeZone: timeZone, knownRewindID: state.canonicalTip, recordedGameDay: gameDay)
        event.restoration = RestorationFacts(entryID: EntryID.derived(playthrough: playthroughID, key: .restoration),
                                             revisionID: revisionID)
        return event
    }

    /// Records the ending shown, with the counts it was resolved from.
    public mutating func revealEnding(present: PresentState, state: DerivedState, now: Date,
                                      timeZone: TimeZone) throws -> Event {
        let (start, gameDay) = try currentDay(state, now: now, timeZone: timeZone)
        guard let ending = present.ending, present.yearConcluded else { throw ActionError.dayNotPlayable(gameDay) }
        var event = base(kind: .endingRevealed, state: state, startDate: start, target: nil, now: now,
                         timeZone: timeZone, knownRewindID: state.canonicalTip, recordedGameDay: gameDay)
        event.ending = EndingFacts(ending: ending, eligibleDayCount: present.eligibleDayCount,
                                   eligibleLeadCount: present.eligibleLeadCount)
        return event
    }

    /// A stamp for a record that is not an event, such as a revision, so it
    /// sorts consistently with this device's events.
    public mutating func stamp(now: Date) -> HLC {
        clock.next(nowMillis: Int64((now.timeIntervalSince1970 * 1000).rounded(.down)))
    }

    /// Adopts stamps received from other devices, so new events sort after them.
    public mutating func receive(_ events: [Event]) {
        for event in events { clock.receive(event.hlc) }
    }

    /// Adopts stamps of received records that are not events.
    public mutating func receive(stamps: [HLC]) {
        for stamp in stamps { clock.receive(stamp) }
    }
}
