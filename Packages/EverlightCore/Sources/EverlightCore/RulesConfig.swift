/// Marks a rule that is a placeholder, not an approved decision (DECISIONS.md).
///
/// Debug and Internal Beta builds list every active test policy in Diagnostics.
/// The Production configuration refuses to ship any (plan §2.6, RG-16).
public struct TestPolicy<Value: Hashable & Sendable>: Hashable, Sendable {
    public let decision: String
    public let value: Value
    public init(_ decision: String, _ value: Value) {
        self.decision = decision
        self.value = value
    }
}

/// A rule that is either decided or still a test policy.
public enum Rule<Value: Hashable & Sendable>: Hashable, Sendable {
    case decided(Value)
    case testPolicy(TestPolicy<Value>)

    public var value: Value {
        switch self {
        case .decided(let value): return value
        case .testPolicy(let policy): return policy.value
        }
    }

    public var testPolicyDecision: String? {
        if case .testPolicy(let policy) = self { return policy.decision }
        return nil
    }
}

/// Every rule the engine follows, pinned per playthrough by `rulesVersion`.
public struct RulesConfig: Hashable, Sendable {
    public let version: Int
    public let yearLength: Int
    public let maximumRewinds: Int
    public let trueEndingThreshold: Int
    public let leadCount: Int
    public let leadCardCount: Int

    /// D9: Rewind Time stays available after Day 366.
    public let rewindAfterYearEnd: Rule<Bool>
    /// D10b: keeping or rewriting today's replay counts for the streak.
    public let replayCountsForStreak: Rule<Bool>
    /// D11: a make-up counts for the play counter.
    public let makeUpCountsForPlayCounter: Rule<Bool>
    /// D25: an ending is revealed only when the writing it depends on is available.
    public let revealRequiresAvailableWriting: Rule<Bool>
    /// D6: an event or holiday day needs written text to complete.
    public let specialDaysRequireWriting: Rule<Bool>

    /// Decisions still running as test policies, for Diagnostics and the Production guard.
    public var activeTestPolicies: [String] {
        [rewindAfterYearEnd.testPolicyDecision, replayCountsForStreak.testPolicyDecision,
         makeUpCountsForPlayCounter.testPolicyDecision, revealRequiresAvailableWriting.testPolicyDecision,
         specialDaysRequireWriting.testPolicyDecision].compactMap { $0 }
    }

    /// Rules version 1. Stated rules are decided; open ones are test policies.
    public static let v1 = RulesConfig(
        version: 1,
        yearLength: 366,
        maximumRewinds: 6,
        trueEndingThreshold: 330,
        leadCount: 12,
        leadCardCount: 15,
        rewindAfterYearEnd: .testPolicy(TestPolicy("D9", false)),
        replayCountsForStreak: .testPolicy(TestPolicy("D10b", true)),
        makeUpCountsForPlayCounter: .testPolicy(TestPolicy("D11", true)),
        revealRequiresAvailableWriting: .testPolicy(TestPolicy("D25", true)),
        specialDaysRequireWriting: .testPolicy(TestPolicy("D6", true))
    )
}
