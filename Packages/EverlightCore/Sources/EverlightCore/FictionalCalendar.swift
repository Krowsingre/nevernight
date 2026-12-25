/// One month of the game's fictional calendar (author decision A3, A4).
public struct FictionalMonth: Codable, Hashable, Sendable {
    public let name: String
    public let length: Int
    /// The season this month belongs to.
    public let season: String

    public init(name: String, length: Int, season: String) {
        self.name = name
        self.length = length
        self.season = season
    }
}

/// A position in the fictional calendar: month index from 0, day from 1.
public struct FictionalDate: Hashable, Sendable {
    public let monthIndex: Int
    public let day: Int
    public init(monthIndex: Int, day: Int) {
        self.monthIndex = monthIndex
        self.day = day
    }
}

/// The game's own calendar: a 366-day year of fictional months (STATE_MODEL §2).
/// Game day 1 is the first day of the first month.
public struct FictionalCalendar: Codable, Hashable, Sendable {
    public static let yearLength = 366

    /// Pinned per playthrough as `calendarVersion` (STATE_MODEL §2.1).
    public let version: Int
    public let months: [FictionalMonth]

    public init(version: Int, months: [FictionalMonth]) {
        self.version = version
        self.months = months
    }

    /// Problems with the calendar, or an empty list if it is valid.
    public func problems() -> [String] {
        var found: [String] = []
        if months.isEmpty { found.append("calendar has no months") }
        let total = months.reduce(0) { $0 + $1.length }
        if total != Self.yearLength {
            found.append("month lengths total \(total), expected \(Self.yearLength)")
        }
        for (index, month) in months.enumerated() where month.length < 1 {
            found.append("month \(index + 1) has length \(month.length)")
        }
        let names = months.map(\.name)
        if Set(names).count != names.count { found.append("month names are not unique") }
        return found
    }

    /// The fictional date of a game day (1...366), or nil outside the year.
    public func date(forGameDay gameDay: Int) -> FictionalDate? {
        guard gameDay >= 1 else { return nil }
        var remaining = gameDay
        for (index, month) in months.enumerated() {
            if remaining <= month.length { return FictionalDate(monthIndex: index, day: remaining) }
            remaining -= month.length
        }
        return nil
    }

    /// The game day of a fictional date, or nil if it doesn't exist.
    public func gameDay(monthIndex: Int, day: Int) -> Int? {
        guard months.indices.contains(monthIndex), day >= 1, day <= months[monthIndex].length else { return nil }
        return months[..<monthIndex].reduce(0) { $0 + $1.length } + day
    }

    /// The season of a game day, or nil outside the year.
    public func season(forGameDay gameDay: Int) -> String? {
        date(forGameDay: gameDay).map { months[$0.monthIndex].season }
    }

    /// Seasons in calendar order, each listed once.
    public var seasons: [String] {
        var seen: [String] = []
        for month in months where !seen.contains(month.season) { seen.append(month.season) }
        return seen
    }
}
