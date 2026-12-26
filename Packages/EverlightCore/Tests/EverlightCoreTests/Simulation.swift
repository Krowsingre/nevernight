import Foundation
@testable import EverlightCore

/// A test harness: a playthrough on one or more simulated devices, each with
/// its own view of the events (offline until synced), on a fixed calendar.
struct Simulation {
    let pack = PlaceholderContent.make()
    let schedule: Schedule
    let timeZone = TimeZone(identifier: "America/Chicago")!
    let startDate = LocalDate(year: 2027, month: 1, day: 3)!
    let playthrough = PlaythroughID(UUID())
    let seed = PlaythroughSeed(high: 11, low: 22)
    var factories: [String: EventFactory] = [:]
    var views: [String: [Event]] = [:]

    init(devices: [String] = ["phone"]) {
        schedule = Schedule(pack: pack)
        for name in devices {
            let deviceID = DeviceID(UUID())
            factories[name] = EventFactory(playthroughID: playthrough, deviceID: deviceID,
                                           clock: HLCClock(deviceID: deviceID))
            views[name] = []
        }
        let first = devices[0]
        let started = factories[first]!.start(now: date(realDay: 1), timeZone: timeZone, seed: seed,
                                              contentPackID: pack.id, contentPackVersion: pack.version, calendarVersion: 1)
        for name in devices { views[name]!.append(started) }
    }

    /// 8 p.m. local time on real day `n` (day 1 is the start date).
    func date(realDay n: Int, hour: Int = 20) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let local = startDate.adding(days: n - 1)
        return calendar.date(from: DateComponents(year: local.year, month: local.month, day: local.day, hour: hour))!
    }

    func state(_ device: String) -> DerivedState {
        Engine.derive(events: views[device]!, schedule: schedule)
    }

    func present(_ device: String, realDay: Int) -> PresentState {
        Engine.present(state(device), today: startDate.adding(days: realDay - 1), schedule: schedule)!
    }

    var allEvents: [Event] {
        var seen = Set<EventID>()
        return views.values.flatMap { $0 }.filter { seen.insert($0.id).inserted }
    }

    @discardableResult
    mutating func complete(_ device: String, day: Int, realDay: Int) throws -> Event {
        let event = try factories[device]!.complete(day: day, revisionID: RevisionID(UUID()), assignmentID: nil,
                                                     state: state(device), now: date(realDay: realDay), timeZone: timeZone)
        views[device]!.append(event)
        return event
    }

    /// Completes each day on time, on its own real day (no rewinds in effect).
    mutating func playOnTime(_ device: String, days: [Int], offset: Int = 0) throws {
        for day in days { try complete(device, day: day, realDay: day + offset) }
    }

    @discardableResult
    mutating func rewind(_ device: String, realDay: Int) throws -> Event {
        let current = self.present(device, realDay: realDay)
        let event = try factories[device]!.rewind(preview: current, state: state(device),
                                                   now: date(realDay: realDay), timeZone: timeZone)
        views[device]!.append(event)
        return event
    }

    mutating func sync(_ a: String, _ b: String) {
        let union = allEventsIn([a, b])
        views[a] = union
        views[b] = union
        factories[a]!.receive(union)
        factories[b]!.receive(union)
    }

    private func allEventsIn(_ devices: [String]) -> [Event] {
        var seen = Set<EventID>()
        return devices.flatMap { views[$0]! }.filter { seen.insert($0.id).inserted }
    }
}
