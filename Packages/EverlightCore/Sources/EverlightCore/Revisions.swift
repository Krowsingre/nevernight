import Foundation

/// The minimal facts about a revision needed to choose what to show
/// (STATE_MODEL §5.1, §5.2). The writing itself lives in the app's store.
public struct RevisionNode: Hashable, Sendable {
    public let id: RevisionID
    public let parentIDs: [RevisionID]
    public let hlc: HLC

    public init(id: RevisionID, parentIDs: [RevisionID], hlc: HLC) {
        self.id = id
        self.parentIDs = parentIDs
        self.hlc = hlc
    }
}

public enum DisplayedRevision: Equatable, Sendable {
    case none
    case single(RevisionID)
    /// Two or more heads remain: show `shown` with the two-versions banner.
    case conflict(shown: RevisionID, heads: [RevisionID])
}

public enum RevisionRules {
    /// Chooses the displayed revision of one entry (STATE_MODEL §5.2).
    /// A resolution sets aside only the heads it listed and did not select, so
    /// later edits and later-arriving revisions are never hidden (RG-2).
    public static func displayed(revisions: [RevisionNode], resolutions: [ConflictResolutionFacts]) -> DisplayedRevision {
        guard !revisions.isEmpty else { return .none }
        let parents = Set(revisions.flatMap(\.parentIDs))
        let heads = revisions.filter { !parents.contains($0.id) }

        var setAside = Set<RevisionID>()
        for resolution in resolutions {
            for head in resolution.resolvedHeadIDs where head != resolution.selectedRevisionID {
                setAside.insert(head)
            }
        }
        let remaining = heads.filter { !setAside.contains($0.id) }.sorted { $0.hlc < $1.hlc }

        switch remaining.count {
        case 0:
            // Only possible with corrupted events: show the latest selected revision.
            if let selected = resolutions.last?.selectedRevisionID, revisions.contains(where: { $0.id == selected }) {
                return .single(selected)
            }
            return .single(heads.sorted { $0.hlc < $1.hlc }.last!.id)
        case 1:
            return .single(remaining[0].id)
        default:
            return .conflict(shown: remaining[0].id, heads: remaining.map(\.id))
        }
    }
}
