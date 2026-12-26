import XCTest
@testable import EverlightCore

final class ContentTests: XCTestCase {
    let pack = PlaceholderContent.make()

    func testPlaceholderPackIsValidForDevelopment() {
        XCTAssertEqual(ContentValidator().problems(in: pack), [])
        let schedule = Schedule(pack: pack)
        let ordinary = (1...366).filter { schedule.type(of: $0) == .ordinary }
        XCTAssertEqual(ordinary.count, 326, "366 days - 26 events - 12 leads - 2 holidays")
    }

    func testReleaseValidationRefusesPlaceholders() {
        let problems = ContentValidator().problems(in: pack, release: true)
        XCTAssertFalse(problems.isEmpty)
        XCTAssertTrue(problems.allSatisfy { $0.hasPrefix("placeholder content in ") })
    }

    func testTwoSpecialsOnOneDayAreRefused() {
        let clash = ContentPack(id: pack.id, version: 2, calendar: pack.calendar, dailyCards: pack.dailyCards,
                                events: pack.events, leads: pack.leads.map {
                                    $0.number == 1 ? Lead(number: 1, gameDay: 14, history: $0.history, pictureArt: $0.pictureArt) : $0
                                }, leadCards: pack.leadCards, holidays: pack.holidays,
                                restorationPrompt: pack.restorationPrompt, endings: pack.endings)
        XCTAssertTrue(ContentValidator().problems(in: clash).contains { $0.contains("day 14 holds both") })
    }

    func testTooFewCardsInASeasonIsRefused() {
        let trimmed = ContentPack(id: pack.id, version: 2, calendar: pack.calendar,
                                  dailyCards: Array(pack.dailyCards.dropLast(10)), events: pack.events, leads: pack.leads,
                                  leadCards: pack.leadCards, holidays: pack.holidays,
                                  restorationPrompt: pack.restorationPrompt, endings: pack.endings)
        XCTAssertTrue(ContentValidator().problems(in: trimmed).contains { $0.contains("cards unlocked by day") })
    }

    func testPackRoundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(pack)
        XCTAssertEqual(try ContentPack.decode(data), pack)
    }
}

final class DealingTests: XCTestCase {
    let pack = PlaceholderContent.make()

    /// Decision A: one card a night, no repeats, unlocks respected, same on every device.
    func testOneCardANightFromSeasonalDecks() {
        let seed = PlaythroughSeed(high: 99, low: 7)
        let dealer = Dealer(pack: pack, seed: seed)
        let schedule = Schedule(pack: pack)
        var used = Set<String>()
        for day in 1...366 where schedule.type(of: day) == .ordinary {
            guard let card = dealer.dailyCard(forGameDay: day) else { return XCTFail("day \(day) got no card") }
            XCTAssertTrue(used.insert(card.id).inserted, "card \(card.id) dealt twice")
            XCTAssertEqual(card.season, pack.calendar.season(forGameDay: day))
            XCTAssertLessThanOrEqual(card.unlockGameDay ?? 0, day)
        }
        for day in 1...366 where schedule.type(of: day) != .ordinary { XCTAssertNil(dealer.dailyCard(forGameDay: day)) }

        let again = Dealer(pack: pack, seed: seed)
        for day in 1...366 { XCTAssertEqual(again.dailyCard(forGameDay: day), dealer.dailyCard(forGameDay: day)) }
        let other = Dealer(pack: pack, seed: PlaythroughSeed(high: 1, low: 1))
        XCTAssertNotEqual((1...366).compactMap { other.dailyCard(forGameDay: $0)?.id },
                          (1...366).compactMap { dealer.dailyCard(forGameDay: $0)?.id })
    }

    /// RG-3: the same lead card on every device; exactly 12 used and 3 unused.
    func testLeadCardsAreFixedAndThreeStayUnused() {
        let seed = PlaythroughSeed(high: 5, low: 6)
        let phone = Dealer(pack: pack, seed: seed)
        let tablet = Dealer(pack: pack, seed: seed)
        let used = (1...12).compactMap { phone.leadCard(forLead: $0)?.id }
        XCTAssertEqual(used, (1...12).compactMap { tablet.leadCard(forLead: $0)?.id })
        XCTAssertEqual(Set(used).count, 12)
        XCTAssertEqual(phone.unusedLeadCards.count, 3)
        XCTAssertTrue(Set(phone.unusedLeadCards.map(\.id)).isDisjoint(with: used))
        XCTAssertNil(phone.leadCard(forLead: 13))
    }
}

final class EndingTests: XCTestCase {
    func testEveryFeasibleCombinationMatchesTheTable() throws {
        var checked = 0
        for days in 0...366 {
            let minimumLeads = max(0, days - 354)
            let maximumLeads = min(12, days)
            guard minimumLeads <= maximumLeads else { continue }
            for leads in minimumLeads...maximumLeads {
                let expected: Ending
                if leads == 12 { expected = days == 366 ? .special : (days >= 330 ? .trueEnding : .nonCanonA) }
                else { expected = days >= 330 ? .nonCanonB : .nonCanonC }
                XCTAssertEqual(try EndingRules.resolve(eligibleDays: days, eligibleLeads: leads), expected)
                checked += 1
            }
        }
        XCTAssertEqual(checked, 4_615, "the audit's count of feasible combinations")
    }

    func testBoundaries() throws {
        XCTAssertEqual(try EndingRules.resolve(eligibleDays: 329, eligibleLeads: 12), .nonCanonA)
        XCTAssertEqual(try EndingRules.resolve(eligibleDays: 330, eligibleLeads: 12), .trueEnding)
        XCTAssertEqual(try EndingRules.resolve(eligibleDays: 365, eligibleLeads: 12), .trueEnding)
        XCTAssertEqual(try EndingRules.resolve(eligibleDays: 366, eligibleLeads: 12), .special)
        XCTAssertEqual(try EndingRules.resolve(eligibleDays: 330, eligibleLeads: 11), .nonCanonB)
    }

    /// RG-13: impossible counts are refused.
    func testImpossibleCountsThrow() {
        XCTAssertThrowsError(try EndingRules.resolve(eligibleDays: 365, eligibleLeads: 5))
        XCTAssertThrowsError(try EndingRules.resolve(eligibleDays: 366, eligibleLeads: 11))
        XCTAssertThrowsError(try EndingRules.resolve(eligibleDays: 5, eligibleLeads: 6))
    }

    func testRulesV1ListsItsTestPolicies() {
        XCTAssertEqual(RulesConfig.v1.activeTestPolicies, ["D9", "D10b", "D11", "D25", "D6"])
    }
}

final class RevisionTests: XCTestCase {
    let device = DeviceID(UUID())
    func stamp(_ n: Int64) -> HLC { HLC(wallMillis: n, counter: 0, deviceID: device) }

    /// RG-2: a resolved conflict never hides later writing.
    func testResolutionDoesNotHideLaterEdits() {
        let a = RevisionNode(id: RevisionID(UUID()), parentIDs: [], hlc: stamp(1))
        let b = RevisionNode(id: RevisionID(UUID()), parentIDs: [], hlc: stamp(2))
        XCTAssertEqual(RevisionRules.displayed(revisions: [a, b], resolutions: []), .conflict(shown: a.id, heads: [a.id, b.id]))

        let choose = ConflictResolutionFacts(resolutionID: UUID(), entryID: EntryID(UUID()), resolvedHeadIDs: [a.id, b.id], selectedRevisionID: a.id)
        XCTAssertEqual(RevisionRules.displayed(revisions: [a, b], resolutions: [choose]), .single(a.id))

        let c = RevisionNode(id: RevisionID(UUID()), parentIDs: [a.id], hlc: stamp(3))
        XCTAssertEqual(RevisionRules.displayed(revisions: [a, b, c], resolutions: [choose]), .single(c.id))
        XCTAssertEqual(RevisionRules.displayed(revisions: [a, b, c], resolutions: [choose, choose]), .single(c.id))

        // A later child of B was never part of the resolution: a new conflict.
        let d = RevisionNode(id: RevisionID(UUID()), parentIDs: [b.id], hlc: stamp(4))
        XCTAssertEqual(RevisionRules.displayed(revisions: [a, b, c, d], resolutions: [choose]), .conflict(shown: c.id, heads: [c.id, d.id]))

        // A concurrent child of A also conflicts with C.
        let e = RevisionNode(id: RevisionID(UUID()), parentIDs: [a.id], hlc: stamp(5))
        XCTAssertEqual(RevisionRules.displayed(revisions: [a, b, c, e], resolutions: [choose]), .conflict(shown: c.id, heads: [c.id, e.id]))
    }
}
