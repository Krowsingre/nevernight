// everlight-content: the content tool (plan §4.1).
//
//   everlight-content placeholder            prints the placeholder pack as JSON
//   everlight-content validate <pack.json>   checks a pack; --release also refuses placeholders
//   everlight-content validate --placeholder checks the built-in placeholder pack
//
// Output names IDs and counts only, never content text, so it is safe in
// public build logs (DECISIONS O3).

import EverlightCore
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func report(_ pack: ContentPack, release: Bool) -> Never {
    let problems = ContentValidator().problems(in: pack, release: release)
    let schedule = Schedule(pack: pack)
    let ordinary = (1...FictionalCalendar.yearLength).filter { schedule.type(of: $0) == .ordinary }.count
    print("pack \(pack.id) v\(pack.version): \(pack.calendar.months.count) months, \(pack.dailyCards.count) daily cards, "
          + "\(pack.events.count) events, \(pack.leads.count) leads, \(pack.leadCards.count) lead cards, "
          + "\(pack.holidays.count) holidays, \(ordinary) ordinary days")
    // A full deal must give every ordinary day a card.
    let dealer = Dealer(pack: pack, seed: PlaythroughSeed(high: 1, low: 2))
    let undealt = (1...FictionalCalendar.yearLength).filter { schedule.type(of: $0) == .ordinary && dealer.dailyCard(forGameDay: $0) == nil }
    var all = problems
    if !undealt.isEmpty { all.append("\(undealt.count) ordinary days received no card in a test deal") }
    for problem in all { print("ERROR: \(problem)") }
    print(all.isEmpty ? "Content check passed" : "Content check failed: \(all.count) problems")
    exit(all.isEmpty ? 0 : 1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "placeholder":
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(PlaceholderContent.make()) else { fail("could not encode the placeholder pack") }
    FileHandle.standardOutput.write(data)
case "validate":
    let release = arguments.contains("--release")
    if arguments.contains("--placeholder") { report(PlaceholderContent.make(), release: release) }
    guard let path = arguments.dropFirst().first(where: { !$0.hasPrefix("--") }) else { fail("usage: validate <pack.json> [--release]") }
    guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    do { report(try ContentPack.decode(data), release: release) } catch { fail("cannot decode \(path): \(error)") }
default:
    fail("usage: everlight-content placeholder | validate <pack.json> [--release] | validate --placeholder")
}
