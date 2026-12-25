#if DEBUG
import EverlightCore
import Foundation

/// Sample journeys for automated UI tests and review screenshots only. Compiled
/// into Debug builds alone, never into Internal Beta, TestFlight or release
/// builds, and reachable only through a launch argument that tests pass.
/// It writes past-dated sample entries; it never changes the clock.
enum UITestScenario {
    /// A long sample entry with several typed sections.
    static let longEntry: [EntryBlock] = (1...6).map { part in
        .text("[Sample long entry · part \(part)] " + Array(repeating: "The ferry crossed in the dark and the water held the lantern light like a second sky. I counted the bells from the far shore and wrote each one down before it faded.", count: 3).joined(separator: " "))
    }

    static func seed(named name: String, into store: LocalStore) {
        guard name == "midyear", let pack = AppContent.load() else { return }
        let timeZone = TimeZone.current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let todayStart = calendar.startOfDay(for: Date())
        guard let start = calendar.date(byAdding: DateComponents(day: -46, hour: 20), to: todayStart) else { return }

        let device = DeviceID(UUID())
        let playthrough = PlaythroughID(UUID())
        var factory = EventFactory(playthroughID: playthrough, deviceID: device, clock: HLCClock(deviceID: device))
        let seed = PlaythroughSeed(high: 7, low: 47)
        var events = [factory.start(now: start, timeZone: timeZone, seed: seed, contentPackID: pack.id,
                                    contentPackVersion: pack.version, calendarVersion: pack.calendar.version)]
        var revisions: [StoredRevision] = []
        let schedule = Schedule(pack: pack)
        let dealer = Dealer(pack: pack, seed: seed)

        for day in 1...46 where ![40, 44].contains(day) {
            guard let now = calendar.date(byAdding: .day, value: day - 1, to: start) else { continue }
            let state = Engine.derive(events: events, schedule: schedule)
            let entry = EntryID.derived(playthrough: playthrough, key: .day(day))
            let revision = StoredRevision(id: RevisionID(UUID()), entryID: entry, gameDay: day, parentIDs: [],
                                          hlc: factory.stamp(now: now), deviceID: device,
                                          blocks: day == 45 ? longEntry : [.text("[Sample entry · Day \(day)] The road went on beneath the lanterns, and I wrote what I saw.")],
                                          card: dealer.offer(forGameDay: day).items.first?.ref, createdAtUTC: now)
            guard let event = try? factory.complete(day: day, revisionID: revision.id, assignmentID: nil, state: state,
                                                    now: now, timeZone: timeZone) else { continue }
            events.append(event)
            revisions.append(revision)
            if day == 42 {
                // A second version written on another device before syncing: a conflict to review.
                let other = DeviceID(UUID())
                revisions.append(StoredRevision(id: RevisionID(UUID()), entryID: entry, gameDay: day, parentIDs: [],
                                                hlc: HLC(wallMillis: revision.hlc.wallMillis + 1, counter: 0, deviceID: other),
                                                deviceID: other, blocks: [.text("[Sample · the iPad's version of Day 42]")],
                                                card: revision.card, createdAtUTC: now))
            }
        }
        try? store.saveJournal(JournalSnapshot(events: events, revisions: revisions))
        try? store.saveDevice(DeviceRecord(deviceID: device, clockWall: factory.clock.highWaterWall,
                                           clockCounter: factory.clock.highWaterCounter, sequence: factory.sequence))
    }
}
#endif
