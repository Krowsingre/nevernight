/// Deals cards from the playthrough's seed (STATE_MODEL §5.3, decision A).
///
/// Offers depend only on the seed, the game day and the content, never on what
/// was selected or synced, so every device deals the same cards offline.
/// `assignmentAlgorithmVersion` 1.
public struct Dealer: Sendable {
    public static let algorithmVersion = 1

    public let pack: ContentPack
    public let seed: PlaythroughSeed
    public let schedule: Schedule
    private let dailyByDay: [Int: ContentItem]
    private let leadCardOrder: [ContentItem]

    public init(pack: ContentPack, seed: PlaythroughSeed) {
        let schedule = Schedule(pack: pack)
        self.pack = pack
        self.seed = seed
        self.schedule = schedule

        // Lead cards: one permutation of the 15 cards; lead k uses position k.
        var leadGenerator = SeededGenerator(seed: seed, stream: 1)
        leadCardOrder = leadGenerator.shuffled(pack.leadCards.sorted { $0.id < $1.id })

        // Daily cards: each season's deck is shuffled once; each ordinary day
        // takes the next card in shuffled order that is already unlocked.
        var byDay: [Int: ContentItem] = [:]
        for (index, season) in pack.calendar.seasons.enumerated() {
            var generator = SeededGenerator(seed: seed, stream: 100 + UInt64(index))
            var deck = generator.shuffled(pack.dailyCards.filter { $0.season == season }.sorted { $0.id < $1.id })
            for day in 1...FictionalCalendar.yearLength
            where pack.calendar.season(forGameDay: day) == season && schedule.type(of: day) == .ordinary {
                if let position = deck.firstIndex(where: { ($0.unlockGameDay ?? 0) <= day }) {
                    byDay[day] = deck.remove(at: position)
                }
            }
        }
        dailyByDay = byDay
    }

    /// The card for an ordinary day, or nil for a special day.
    public func dailyCard(forGameDay day: Int) -> ContentItem? { dailyByDay[day] }

    /// The framing card for lead `number` (1...12).
    public func leadCard(forLead number: Int) -> ContentItem? {
        guard number >= 1, number <= pack.leads.count, number <= leadCardOrder.count else { return nil }
        return leadCardOrder[number - 1]
    }

    /// The lead cards never used in this playthrough (positions 13 to 15).
    public var unusedLeadCards: [ContentItem] { Array(leadCardOrder.dropFirst(pack.leads.count)) }

    /// What a day offers: its card, event, lead framing card or holiday item.
    public func offer(forGameDay day: Int) -> (kind: AssignmentKind, items: [ContentItem]) {
        switch schedule.type(of: day) {
        case .ordinary:
            return (.daily, dailyCard(forGameDay: day).map { [$0] } ?? [])
        case .event:
            return (.event, pack.events.filter { $0.gameDay == day }.map(\.item))
        case .lead:
            let number = schedule.leadNumberByDay[day] ?? 0
            return (.lead, leadCard(forLead: number).map { [$0] } ?? [])
        case .holiday:
            let items = pack.holidays.filter { pack.calendar.gameDay(monthIndex: $0.monthIndex, day: $0.day) == day }.map(\.item)
            return (.holiday, items)
        }
    }
}
