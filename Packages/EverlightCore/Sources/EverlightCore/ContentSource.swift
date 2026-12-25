import Foundation

/// Builds a content pack from the author's spreadsheet, saved as one CSV file
/// per sheet (DECISIONS T6). Problems name the file, row and column only,
/// never the text, so they are safe in public build logs (DECISIONS O3).
///
/// Sheets (first row is the header, columns in any order):
///   pack.csv        key, value                 (rows: id, version)
///   calendar.csv    month, length, season      (in calendar order)
///   cards.csv       id, season, category, text, art, unlock_day
///   events.csv      id, day, text, art
///   leads.csv       number, day, id, text, picture_art
///   lead_cards.csv  id, text, art
///   holidays.csv    id, name, month, day, text, art   (month counts from 1)
///   writing.csv     id, kind, text, art        (kind: restoration, ending_true,
///                                               ending_special, ending_a, ending_b, ending_c)
public enum ContentSource {
    public struct BuildError: Error, CustomStringConvertible {
        public let problems: [String]
        public var description: String { problems.joined(separator: "\n") }
    }

    public static let sheetNames = ["pack", "calendar", "cards", "events", "leads", "lead_cards", "holidays", "writing"]

    /// `sheets` maps a sheet name (without .csv) to its file contents.
    public static func build(sheets: [String: String]) throws -> ContentPack {
        var problems: [String] = []
        var tables: [String: Table] = [:]
        for name in sheetNames {
            guard let text = sheets[name] else { problems.append("\(name).csv is missing"); continue }
            do { tables[name] = try Table(name: name, csv: text) } catch let error as BuildError { problems += error.problems }
        }
        guard problems.isEmpty else { throw BuildError(problems: problems) }

        func required(_ table: Table, _ row: Table.Row, _ column: String) -> String {
            let value = row[column]
            if value.isEmpty { problems.append("\(table.name).csv row \(row.number): \(column) is empty") }
            return value
        }
        func number(_ table: Table, _ row: Table.Row, _ column: String) -> Int {
            let text = required(table, row, column)
            guard let value = Int(text) else {
                if !text.isEmpty { problems.append("\(table.name).csv row \(row.number): \(column) is not a whole number") }
                return 0
            }
            return value
        }
        func optional(_ row: Table.Row, _ column: String) -> String? {
            let value = row[column]
            return value.isEmpty ? nil : value
        }

        let pack = tables["pack"]!
        var manifest: [String: String] = [:]
        for row in pack.rows { manifest[row["key"]] = row["value"] }
        let packID = manifest["id"] ?? ""
        if packID.isEmpty { problems.append("pack.csv: id is missing") }
        guard let version = Int(manifest["version"] ?? "") else {
            problems.append("pack.csv: version is missing or not a whole number")
            throw BuildError(problems: problems)
        }

        let calendarTable = tables["calendar"]!
        let months = calendarTable.rows.map {
            FictionalMonth(name: required(calendarTable, $0, "month"), length: number(calendarTable, $0, "length"),
                           season: required(calendarTable, $0, "season"))
        }
        let calendar = FictionalCalendar(version: version, months: months)

        let cardTable = tables["cards"]!
        let cards = cardTable.rows.map { row in
            ContentItem(id: required(cardTable, row, "id"), revision: version, category: optional(row, "category"),
                        text: required(cardTable, row, "text"), art: optional(row, "art"),
                        season: required(cardTable, row, "season"),
                        unlockGameDay: optional(row, "unlock_day").flatMap { Int($0) })
        }
        for row in cardTable.rows where !row["unlock_day"].isEmpty && Int(row["unlock_day"]) == nil {
            problems.append("cards.csv row \(row.number): unlock_day is not a whole number")
        }

        let eventTable = tables["events"]!
        let events = eventTable.rows.map { row in
            ScheduledItem(gameDay: number(eventTable, row, "day"),
                          item: ContentItem(id: required(eventTable, row, "id"), revision: version, category: "event",
                                            text: required(eventTable, row, "text"), art: optional(row, "art")))
        }

        let leadTable = tables["leads"]!
        let leads = leadTable.rows.map { row in
            Lead(number: number(leadTable, row, "number"), gameDay: number(leadTable, row, "day"),
                 history: ContentItem(id: required(leadTable, row, "id"), revision: version, category: "lead",
                                      text: required(leadTable, row, "text"), art: nil),
                 pictureArt: required(leadTable, row, "picture_art"))
        }

        let leadCardTable = tables["lead_cards"]!
        let leadCards = leadCardTable.rows.map { row in
            ContentItem(id: required(leadCardTable, row, "id"), revision: version, category: "lead",
                        text: required(leadCardTable, row, "text"), art: optional(row, "art"))
        }

        let holidayTable = tables["holidays"]!
        let holidays = holidayTable.rows.map { row in
            HolidayItem(name: required(holidayTable, row, "name"), monthIndex: number(holidayTable, row, "month") - 1,
                        day: number(holidayTable, row, "day"),
                        item: ContentItem(id: required(holidayTable, row, "id"), revision: version, category: "holiday",
                                          text: required(holidayTable, row, "text"), art: optional(row, "art")))
        }

        let writingTable = tables["writing"]!
        var writing: [String: ContentItem] = [:]
        for row in writingTable.rows {
            let kind = required(writingTable, row, "kind")
            if writing[kind] != nil { problems.append("writing.csv row \(row.number): a second \(kind) row") }
            writing[kind] = ContentItem(id: required(writingTable, row, "id"), revision: version, category: nil,
                                        text: required(writingTable, row, "text"), art: optional(row, "art"))
        }
        let kinds = ["restoration", "ending_true", "ending_special", "ending_a", "ending_b", "ending_c"]
        for kind in kinds where writing[kind] == nil { problems.append("writing.csv: no \(kind) row") }
        for kind in writing.keys where !kinds.contains(kind) { problems.append("writing.csv: unknown kind \(kind)") }

        guard problems.isEmpty else { throw BuildError(problems: problems) }
        return ContentPack(id: packID, version: version, calendar: calendar, dailyCards: cards, events: events,
                           leads: leads, leadCards: leadCards, holidays: holidays,
                           restorationPrompt: writing["restoration"]!,
                           endings: EndingTexts(trueEnding: writing["ending_true"]!,
                                                specialAddition: writing["ending_special"]!,
                                                nonCanonA: writing["ending_a"]!, nonCanonB: writing["ending_b"]!,
                                                nonCanonC: writing["ending_c"]!))
    }

    /// Writes a pack back out as sheets: used to make the author's template.
    public static func sheets(for pack: ContentPack) -> [String: String] {
        func csv(_ header: [String], _ rows: [[String]]) -> String {
            ([header] + rows).map { $0.map(CSV.escape).joined(separator: ",") }.joined(separator: "\n") + "\n"
        }
        let e = pack.endings
        return [
            "pack": csv(["key", "value"], [["id", pack.id], ["version", String(pack.version)]]),
            "calendar": csv(["month", "length", "season"],
                            pack.calendar.months.map { [$0.name, String($0.length), $0.season] }),
            "cards": csv(["id", "season", "category", "text", "art", "unlock_day"], pack.dailyCards.map {
                [$0.id, $0.season ?? "", $0.category ?? "", $0.text, $0.art ?? "", $0.unlockGameDay.map(String.init) ?? ""]
            }),
            "events": csv(["id", "day", "text", "art"], pack.events.map { [$0.item.id, String($0.gameDay), $0.item.text, $0.item.art ?? ""] }),
            "leads": csv(["number", "day", "id", "text", "picture_art"], pack.leads.map {
                [String($0.number), String($0.gameDay), $0.history.id, $0.history.text, $0.pictureArt]
            }),
            "lead_cards": csv(["id", "text", "art"], pack.leadCards.map { [$0.id, $0.text, $0.art ?? ""] }),
            "holidays": csv(["id", "name", "month", "day", "text", "art"], pack.holidays.map {
                [$0.item.id, $0.name, String($0.monthIndex + 1), String($0.day), $0.item.text, $0.item.art ?? ""]
            }),
            "writing": csv(["id", "kind", "text", "art"], [
                ("restoration", pack.restorationPrompt), ("ending_true", e.trueEnding), ("ending_special", e.specialAddition),
                ("ending_a", e.nonCanonA), ("ending_b", e.nonCanonB), ("ending_c", e.nonCanonC)
            ].map { [$0.1.id, $0.0, $0.1.text, $0.1.art ?? ""] })
        ]
    }

    struct Table {
        struct Row {
            let number: Int
            let values: [String: String]
            subscript(_ column: String) -> String { values[column] ?? "" }
        }
        let name: String
        let rows: [Row]

        init(name: String, csv: String) throws {
            self.name = name
            let records = try CSV.parse(csv, file: "\(name).csv")
            guard let header = records.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }) else {
                throw BuildError(problems: ["\(name).csv is empty"])
            }
            rows = records.dropFirst().enumerated().compactMap { index, fields in
                if fields.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { return nil }
                var values: [String: String] = [:]
                for (column, value) in zip(header, fields) { values[column] = value.trimmingCharacters(in: .whitespacesAndNewlines) }
                return Row(number: index + 2, values: values)
            }
        }
    }
}

/// RFC 4180 CSV, as spreadsheets export it: quoted fields, doubled quotes,
/// newlines inside quotes, CRLF or LF line ends, and an optional byte-order mark.
enum CSV {
    static func parse(_ text: String, file: String) throws -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var quoted = false
        var chars = Array(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        chars.append("\n")
        var index = 0
        var line = 1
        while index < chars.count {
            let c = chars[index]
            if quoted {
                if c == "\"" {
                    if index + 1 < chars.count, chars[index + 1] == "\"" { field.append("\""); index += 1 } else { quoted = false }
                } else {
                    if c == "\n" || c == "\r\n" { line += 1 }
                    field.append(c)
                }
            } else {
                switch c {
                case "\"":
                    if field.isEmpty { quoted = true } else { field.append(c) }
                case ",":
                    record.append(field); field = ""
                case "\n", "\r\n", "\r":
                    record.append(field); field = ""
                    if !(record.count == 1 && record[0].isEmpty && index == chars.count - 1) { records.append(record) }
                    record = []
                    line += 1
                default:
                    field.append(c)
                }
            }
            index += 1
        }
        if quoted { throw ContentSource.BuildError(problems: ["\(file): a quoted field is never closed (from near line \(line))"]) }
        return records
    }

    static func escape(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
