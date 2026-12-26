import Foundation

/// The parameters fixed for the life of a playthrough (STATE_MODEL §2.1).
public struct PlaythroughParameters: Codable, Hashable, Sendable {
    public let startLocalDate: LocalDate
    public let startTimeZone: String
    public let startedAtUTC: Date
    public let seed: PlaythroughSeed
    public let assignmentAlgorithmVersion: Int
    public let rulesVersion: Int
    public let contentPackID: String
    public let contentPackVersion: Int
    public let calendarVersion: Int

    public init(startLocalDate: LocalDate, startTimeZone: String, startedAtUTC: Date, seed: PlaythroughSeed,
                assignmentAlgorithmVersion: Int, rulesVersion: Int, contentPackID: String,
                contentPackVersion: Int, calendarVersion: Int) {
        self.startLocalDate = startLocalDate
        self.startTimeZone = startTimeZone
        self.startedAtUTC = startedAtUTC
        self.seed = seed
        self.assignmentAlgorithmVersion = assignmentAlgorithmVersion
        self.rulesVersion = rulesVersion
        self.contentPackID = contentPackID
        self.contentPackVersion = contentPackVersion
        self.calendarVersion = calendarVersion
    }
}

public enum CompletionOrigin: String, Codable, Sendable {
    case onTime, makeUp
}

/// Whether an action counts as playing that day (STATE_MODEL §6.1).
public struct ParticipationCredit: Codable, Hashable, Sendable {
    public let streak: Bool
    public let playCounter: Bool
    public init(streak: Bool, playCounter: Bool) {
        self.streak = streak
        self.playCounter = playCounter
    }
    public static let none = ParticipationCredit(streak: false, playCounter: false)
}

/// Facts recorded when the player presses Finish (STATE_MODEL §3.3).
public struct CompletionFacts: Codable, Hashable, Sendable {
    public let entryID: EntryID
    public let revisionID: RevisionID
    public let assignmentID: AssignmentID?
    public let recordedOrigin: CompletionOrigin
    public let recordedEligible: Bool
    public let participation: ParticipationCredit
}

public enum ReplayChoice: String, Codable, Sendable { case keep, rewrite }

public struct ReplayFacts: Codable, Hashable, Sendable {
    public let entryID: EntryID
    public let choice: ReplayChoice
    public let revisionID: RevisionID?
    public let participation: ParticipationCredit
}

/// Exactly what the player saw and confirmed. Binding (STATE_MODEL §6.2).
public struct RewindFacts: Codable, Hashable, Sendable {
    public let parentRewindID: EventID?
    public let missedCount: Int
    public let fromGameDay: Int
    public let destinationGameDay: Int
    public let shift: Int
    public let usesBefore: Int
}

public struct ConflictResolutionFacts: Codable, Hashable, Sendable {
    public let resolutionID: UUID
    public let entryID: EntryID
    public let resolvedHeadIDs: [RevisionID]
    public let selectedRevisionID: RevisionID
}

public struct AssignmentFacts: Codable, Hashable, Sendable {
    public let assignmentID: AssignmentID
    public let kind: AssignmentKind
    public let offered: [ContentRef]
    public let selected: ContentRef?
}

public struct RestorationFacts: Codable, Hashable, Sendable {
    public let entryID: EntryID
    public let revisionID: RevisionID
}

public struct EndingFacts: Codable, Hashable, Sendable {
    public let ending: Ending
    public let eligibleDayCount: Int
    public let eligibleLeadCount: Int
}

/// Event types (STATE_MODEL §3.2). Stored as text so that an event from a newer
/// app version is kept but not applied (SYNC_SPEC §5.7).
public enum EventKind: String, Codable, Sendable {
    case playthroughStarted, assignmentCreated, cardSelected, entryCompleted, replayResolved
    case rewindConfirmed, conflictResolved, restorationCompleted, endingRevealed
}

/// An immutable record of something that happened (STATE_MODEL §3).
public struct Event: Codable, Hashable, Sendable {
    public let id: EventID
    public let playthroughID: PlaythroughID
    public let deviceID: DeviceID
    public let deviceSequence: Int
    public let hlc: HLC
    public let knownRewindID: EventID?
    public let type: String
    public let targetGameDay: Int?
    public let recordedGameDay: Int
    public let occurredAtUTC: Date
    public let recordedLocalDate: LocalDate
    public let recordedTimeZone: String
    public let rulesVersion: Int
    public let payloadVersion: Int

    // Exactly one payload is set, matching `type`.
    public var started: PlaythroughParameters?
    public var assignment: AssignmentFacts?
    public var completion: CompletionFacts?
    public var replay: ReplayFacts?
    public var rewind: RewindFacts?
    public var resolution: ConflictResolutionFacts?
    public var restoration: RestorationFacts?
    public var ending: EndingFacts?

    public var kind: EventKind? { EventKind(rawValue: type) }

    public init(id: EventID, playthroughID: PlaythroughID, deviceID: DeviceID, deviceSequence: Int, hlc: HLC,
                knownRewindID: EventID?, kind: EventKind, targetGameDay: Int?, recordedGameDay: Int,
                occurredAtUTC: Date, recordedLocalDate: LocalDate, recordedTimeZone: String,
                rulesVersion: Int, payloadVersion: Int = 1) {
        self.id = id
        self.playthroughID = playthroughID
        self.deviceID = deviceID
        self.deviceSequence = deviceSequence
        self.hlc = hlc
        self.knownRewindID = knownRewindID
        self.type = kind.rawValue
        self.targetGameDay = targetGameDay
        self.recordedGameDay = recordedGameDay
        self.occurredAtUTC = occurredAtUTC
        self.recordedLocalDate = recordedLocalDate
        self.recordedTimeZone = recordedTimeZone
        self.rulesVersion = rulesVersion
        self.payloadVersion = payloadVersion
    }

    /// The total order every device sorts events by (SYNC_SPEC §3).
    public static func totalOrder(_ a: Event, _ b: Event) -> Bool {
        if a.hlc != b.hlc { return a.hlc < b.hlc }
        return a.id.uuid.uuidString < b.id.uuid.uuidString
    }
}
