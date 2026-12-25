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
        return PlaceholderContent.make()
        #else
        return nil
        #endif
    }

    static var isPlaceholder: Bool {
        Bundle.main.url(forResource: "content-pack", withExtension: "json") == nil
    }
}
