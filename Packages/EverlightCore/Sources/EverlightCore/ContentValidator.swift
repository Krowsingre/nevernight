/// Checks a content pack against the rules (plan §4.1). Messages name IDs and
/// counts only, never content text, so they are safe in public build logs (O3).
public struct ContentValidator: Sendable {
    public let rules: RulesConfig

    public init(rules: RulesConfig = .v1) { self.rules = rules }

    public func problems(in pack: ContentPack, release: Bool = false) -> [String] {
        var found = pack.calendar.problems()
        let year = rules.yearLength

        // Schedule coverage.
        if pack.events.count != 26 { found.append("expected 26 events, found \(pack.events.count)") }
        if pack.leads.count != rules.leadCount { found.append("expected \(rules.leadCount) leads, found \(pack.leads.count)") }
        if pack.holidays.count != 2 { found.append("expected 2 holidays, found \(pack.holidays.count)") }
        if pack.leadCards.count != rules.leadCardCount {
            found.append("expected \(rules.leadCardCount) lead cards, found \(pack.leadCards.count)")
        }

        var specialDays: [Int: String] = [:]
        func claim(_ day: Int?, _ label: String) {
            guard let day, (1...year).contains(day) else { found.append("\(label) is outside days 1...\(year)"); return }
            if let other = specialDays[day] { found.append("day \(day) holds both \(other) and \(label)") }
            specialDays[day] = label
        }
        for event in pack.events { claim(event.gameDay, "event \(event.item.id)") }
        for lead in pack.leads { claim(lead.gameDay, "lead \(lead.number)") }
        for holiday in pack.holidays {
            claim(pack.calendar.gameDay(monthIndex: holiday.monthIndex, day: holiday.day), "holiday \(holiday.item.id)")
        }

        // One lead per month, numbered 1...12 in calendar order.
        let leadsByDay = pack.leads.sorted { $0.gameDay < $1.gameDay }
        if leadsByDay.map(\.number) != Array(1...pack.leads.count) {
            found.append("leads are not numbered 1...\(pack.leads.count) in calendar order")
        }
        let leadMonths = pack.leads.compactMap { pack.calendar.date(forGameDay: $0.gameDay)?.monthIndex }
        if pack.calendar.months.count == rules.leadCount, Set(leadMonths).count != rules.leadCount {
            found.append("leads must fall one per month")
        }

        // Unique IDs across the pack.
        var ids = Set<String>()
        let allItems = pack.dailyCards + pack.events.map(\.item) + pack.leads.map(\.history) + pack.leadCards
            + pack.holidays.map(\.item) + [pack.restorationPrompt, pack.endings.trueEnding, pack.endings.specialAddition,
                                           pack.endings.nonCanonA, pack.endings.nonCanonB, pack.endings.nonCanonC]
        for item in allItems where !ids.insert(item.id).inserted { found.append("duplicate content id \(item.id)") }

        // Daily decks: one card a night per season (decision A). Every season
        // needs, by each of its ordinary days, at least as many unlocked cards as
        // ordinary days so far.
        let schedule = Schedule(pack: pack)
        for season in pack.calendar.seasons {
            let days = (1...year).filter { pack.calendar.season(forGameDay: $0) == season && schedule.type(of: $0) == .ordinary }
            let cards = pack.dailyCards.filter { $0.season == season }
            var needed = 0
            for day in days {
                needed += 1
                let available = cards.filter { ($0.unlockGameDay ?? 0) <= day }.count
                if available < needed {
                    found.append("season \(season): only \(available) cards unlocked by day \(day), \(needed) needed")
                    break
                }
            }
            for card in cards {
                if let unlock = card.unlockGameDay, pack.calendar.season(forGameDay: unlock) != season {
                    found.append("card \(card.id) unlocks outside its season")
                }
            }
        }
        for card in pack.dailyCards where card.season == nil || !pack.calendar.seasons.contains(card.season ?? "") {
            found.append("card \(card.id) has no valid season")
        }

        if release {
            for item in allItems where item.text.contains("PLACEHOLDER") {
                found.append("placeholder content in \(item.id)")
            }
        }
        return found
    }
}
