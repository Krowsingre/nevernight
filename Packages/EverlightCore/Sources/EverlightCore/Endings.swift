/// The five endings (STATE_MODEL §6.5).
public enum Ending: String, Codable, Sendable, CaseIterable {
    /// All 12 leads and all 366 days: the true ending plus its special addition.
    case special
    case trueEnding
    case nonCanonA
    case nonCanonB
    case nonCanonC

    public var isCanon: Bool { self == .special || self == .trueEnding }
}

public enum ProgressError: Error, Equatable {
    case inconsistentCounts(eligibleDays: Int, eligibleLeads: Int)
}

public enum EndingRules {
    /// Lead days never exceed this many; 366 − 12 = 354 days are not lead days.
    public static func nonLeadDays(rules: RulesConfig) -> Int { rules.yearLength - rules.leadCount }

    /// Resolves the ending from integer counts only. Throws for impossible counts.
    public static func resolve(eligibleDays: Int, eligibleLeads: Int, rules: RulesConfig = .v1) throws -> Ending {
        let minimumLeads = max(0, eligibleDays - nonLeadDays(rules: rules))
        let maximumLeads = min(rules.leadCount, eligibleDays)
        guard eligibleDays >= 0, eligibleDays <= rules.yearLength,
              eligibleLeads >= minimumLeads, eligibleLeads <= maximumLeads else {
            throw ProgressError.inconsistentCounts(eligibleDays: eligibleDays, eligibleLeads: eligibleLeads)
        }
        if eligibleLeads == rules.leadCount {
            if eligibleDays == rules.yearLength { return .special }
            return eligibleDays >= rules.trueEndingThreshold ? .trueEnding : .nonCanonA
        }
        return eligibleDays >= rules.trueEndingThreshold ? .nonCanonB : .nonCanonC
    }
}
