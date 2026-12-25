/// A complete placeholder content pack for development (plan §4.1).
///
/// Every text says PLACEHOLDER, so the Production guard and the release
/// validator refuse to ship it. The author's real content replaces it in
/// Phase 6, from the private nevernight-archive repository (O3).
public enum PlaceholderContent {
    public static let packID = "placeholder"

    public static func make(version: Int = 1) -> ContentPack {
        // 12 months: alternating 31 and 30 days = 366. Four seasons of three months.
        let months = (0..<12).map { index in
            FictionalMonth(name: "PLACEHOLDER Month \(index + 1)", length: index % 2 == 0 ? 31 : 30,
                           season: "PLACEHOLDER Season \(index / 3 + 1)")
        }
        let calendar = FictionalCalendar(version: 1, months: months)

        func item(_ id: String, _ category: String?, _ text: String, season: String? = nil, unlock: Int? = nil) -> ContentItem {
            ContentItem(id: id, revision: 1, category: category, text: "PLACEHOLDER \(text)", art: "art/\(id).png",
                        season: season, unlockGameDay: unlock)
        }

        // Events every 14 days: days 14, 28, ... 364.
        let eventDays = (1...26).map { $0 * 14 }
        var taken = Set(eventDays)
        func freeDay(month: Int, preferred: Int) -> Int {
            var day = preferred
            while let gameDay = calendar.gameDay(monthIndex: month, day: day), taken.contains(gameDay) { day += 1 }
            let gameDay = calendar.gameDay(monthIndex: month, day: day) ?? 1
            taken.insert(gameDay)
            return gameDay
        }
        let events = eventDays.enumerated().map { index, day in
            ScheduledItem(gameDay: day, item: item("event.\(index + 1)", "event", "event \(index + 1)"))
        }
        // One lead per month, near the middle of the month.
        let leads = (0..<12).map { month in
            Lead(number: month + 1, gameDay: freeDay(month: month, preferred: 15),
                 history: item("lead.\(month + 1).history", nil, "piece of history \(month + 1)"),
                 pictureArt: "art/restoration-piece-\(month + 1).png")
        }
        // Holidays on fixed in-game dates, moved a day if a special already sits there.
        func holiday(_ name: String, month: Int, preferred: Int, id: String) -> HolidayItem {
            let gameDay = freeDay(month: month, preferred: preferred)
            let date = calendar.date(forGameDay: gameDay) ?? FictionalDate(monthIndex: month, day: preferred)
            return HolidayItem(name: name, monthIndex: date.monthIndex, day: date.day, item: item(id, "holiday", name))
        }
        let holidays = [
            holiday("Easter", month: 3, preferred: 10, id: "holiday.easter"),
            holiday("Christmas", month: 11, preferred: 25, id: "holiday.christmas")
        ]

        // Daily decks: per season, one card per ordinary day plus 3 spare; three
        // cards per season unlock at the season's midpoint (decision A).
        let pack = ContentPack(id: packID, version: version, calendar: calendar, dailyCards: [], events: events,
                               leads: leads, leadCards: [], holidays: holidays,
                               restorationPrompt: item("restoration", nil, "restoration prompt"),
                               endings: EndingTexts(trueEnding: item("ending.true", nil, "true ending"),
                                                    specialAddition: item("ending.special", nil, "special addition"),
                                                    nonCanonA: item("ending.a", nil, "non-canon ending A"),
                                                    nonCanonB: item("ending.b", nil, "non-canon ending B"),
                                                    nonCanonC: item("ending.c", nil, "non-canon ending C")))
        let schedule = Schedule(pack: pack)
        let categories = ["person", "place", "scenario", "event"]
        var cards: [ContentItem] = []
        for (seasonIndex, season) in calendar.seasons.enumerated() {
            let days = (1...FictionalCalendar.yearLength).filter {
                calendar.season(forGameDay: $0) == season && schedule.type(of: $0) == .ordinary
            }
            let midpoint = days[days.count / 2]
            for index in 0..<(days.count + 3) {
                let id = "card.s\(seasonIndex + 1).\(String(index + 1).leftPadded(to: 3))"
                cards.append(item(id, categories[index % 4], "daily card \(id)", season: season,
                                  unlock: index < 3 ? midpoint : nil))
            }
        }
        let leadCards = (1...15).map { item("leadcard.\(String($0).leftPadded(to: 2))", nil, "lead framing card \($0)") }

        return ContentPack(id: packID, version: version, calendar: calendar, dailyCards: cards, events: events,
                           leads: leads, leadCards: leadCards, holidays: holidays,
                           restorationPrompt: pack.restorationPrompt, endings: pack.endings)
    }
}
