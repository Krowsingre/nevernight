import Foundation

/// A reference to one revision of one content item, with a snapshot of its
/// text, so a journal entry always shows the wording it was written against
/// (STATE_MODEL §7).
public struct ContentRef: Codable, Hashable, Sendable {
    public let itemID: String
    public let revision: Int
    public let textSnapshot: String
    public let artRef: String?

    public init(itemID: String, revision: Int, textSnapshot: String, artRef: String?) {
        self.itemID = itemID
        self.revision = revision
        self.textSnapshot = textSnapshot
        self.artRef = artRef
    }
}

/// One authored item: a daily card, event, lead framing card, holiday or ending part.
public struct ContentItem: Codable, Hashable, Sendable {
    public let id: String
    public let revision: Int
    /// The kind of prompt: a person, place, scenario or event (requirements).
    public let category: String?
    public let text: String
    public let art: String?
    /// Daily cards: the season whose deck holds the card.
    public let season: String?
    /// Daily cards that mention something introduced later unlock on this game day.
    public let unlockGameDay: Int?

    public init(id: String, revision: Int, category: String?, text: String, art: String?,
                season: String? = nil, unlockGameDay: Int? = nil) {
        self.id = id
        self.revision = revision
        self.category = category
        self.text = text
        self.art = art
        self.season = season
        self.unlockGameDay = unlockGameDay
    }

    public var ref: ContentRef { ContentRef(itemID: id, revision: revision, textSnapshot: text, artRef: art) }
}

/// A lead: a fixed piece of history and a picture piece (STATE_MODEL §6.4).
public struct Lead: Codable, Hashable, Sendable {
    public let number: Int
    public let gameDay: Int
    public let history: ContentItem
    public let pictureArt: String
}

public struct ScheduledItem: Codable, Hashable, Sendable {
    public let gameDay: Int
    public let item: ContentItem
}

public struct HolidayItem: Codable, Hashable, Sendable {
    public let name: String
    public let monthIndex: Int
    public let day: Int
    public let item: ContentItem
}

public struct EndingTexts: Codable, Hashable, Sendable {
    public let trueEnding: ContentItem
    /// Shown after the true ending for the special ending (A6).
    public let specialAddition: ContentItem
    public let nonCanonA: ContentItem
    public let nonCanonB: ContentItem
    public let nonCanonC: ContentItem
}

/// A content pack: all the authored material for a year (plan §4.1).
public struct ContentPack: Codable, Hashable, Sendable {
    public let id: String
    public let version: Int
    public let calendar: FictionalCalendar
    public let dailyCards: [ContentItem]
    public let events: [ScheduledItem]
    public let leads: [Lead]
    public let leadCards: [ContentItem]
    public let holidays: [HolidayItem]
    public let restorationPrompt: ContentItem
    public let endings: EndingTexts

    public init(id: String, version: Int, calendar: FictionalCalendar, dailyCards: [ContentItem],
                events: [ScheduledItem], leads: [Lead], leadCards: [ContentItem], holidays: [HolidayItem],
                restorationPrompt: ContentItem, endings: EndingTexts) {
        self.id = id
        self.version = version
        self.calendar = calendar
        self.dailyCards = dailyCards
        self.events = events
        self.leads = leads
        self.leadCards = leadCards
        self.holidays = holidays
        self.restorationPrompt = restorationPrompt
        self.endings = endings
    }

    public static func decode(_ data: Data) throws -> ContentPack {
        try JSONDecoder().decode(ContentPack.self, from: data)
    }
}

/// What kind of day a game day is (STATE_MODEL §4).
public enum DayType: String, Codable, Sendable {
    case ordinary, event, lead, holiday
}

/// The fixed schedule of special days, the same for every player.
public struct Schedule: Hashable, Sendable {
    public let dayTypes: [Int: DayType]
    public let leadNumberByDay: [Int: Int]

    public init(pack: ContentPack) {
        var types: [Int: DayType] = [:]
        var leads: [Int: Int] = [:]
        for event in pack.events { types[event.gameDay] = .event }
        for lead in pack.leads { types[lead.gameDay] = .lead; leads[lead.gameDay] = lead.number }
        for holiday in pack.holidays {
            if let day = pack.calendar.gameDay(monthIndex: holiday.monthIndex, day: holiday.day) { types[day] = .holiday }
        }
        dayTypes = types
        leadNumberByDay = leads
    }

    public func type(of gameDay: Int) -> DayType { dayTypes[gameDay] ?? .ordinary }
    public var leadDays: Set<Int> { Set(leadNumberByDay.keys) }
}
