import EverlightCore
import Foundation

/// Where the content pack comes from. A release bundles the author's pack as
/// content-pack.json, built from the private archive (DECISIONS O3). Debug and
/// Internal Beta builds fall back to the labelled placeholder pack.
enum AppContent {
    static func load() -> ContentPack? {
        if let url = Bundle.main.url(forResource: "content-pack", withExtension: "json"),
           let data = try? Data(contentsOf: url) {
            do {
                let pack = try ContentPack.decode(data)
                let problems = ContentValidator().problems(in: pack)
                if problems.isEmpty { return pack }
                Log.error(.content, "content_pack_invalid", [("problems", .int(problems.count))])
            } catch {
                Log.error(.content, "content_pack_unreadable")
            }
        }
        #if !PRODUCTION
        Log.info(.content, "placeholder_content_in_use")
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-EverlightUITestLongText") { return longTextPack() }
        #endif
        return PlaceholderContent.make()
        #else
        return nil
        #endif
    }

    #if DEBUG
    /// UI tests only: every daily card four times as long, to check long prompts.
    private static func longTextPack() -> ContentPack {
        let pack = PlaceholderContent.make()
        let cards = pack.dailyCards.map { card in
            ContentItem(id: card.id, revision: card.revision, category: card.category,
                        text: Array(repeating: card.text + " The road bends toward the hills, where a light has burned for three nights in a tower no one has climbed for years.", count: 3).joined(separator: " "),
                        art: card.art, season: card.season, unlockGameDay: card.unlockGameDay)
        }
        return ContentPack(id: pack.id, version: pack.version, calendar: pack.calendar, dailyCards: cards, events: pack.events,
                           leads: pack.leads, leadCards: pack.leadCards, holidays: pack.holidays,
                           restorationPrompt: pack.restorationPrompt, endings: pack.endings)
    }
    #endif

    static var isPlaceholder: Bool {
        Bundle.main.url(forResource: "content-pack", withExtension: "json") == nil
    }
}
