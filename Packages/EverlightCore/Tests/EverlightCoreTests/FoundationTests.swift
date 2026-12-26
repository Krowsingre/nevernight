import Foundation
import XCTest
@testable import EverlightCore

final class LocalDateTests: XCTestCase {
    func testRoundTripThroughEpochDays() {
        for days in stride(from: -800_000, through: 800_000, by: 997) {
            XCTAssertEqual(LocalDate(daysSinceEpoch: days).daysSinceEpoch, days)
        }
        XCTAssertEqual(LocalDate(year: 1970, month: 1, day: 1)!.daysSinceEpoch, 0)
        XCTAssertEqual(LocalDate(year: 2000, month: 3, day: 1)!.daysSinceEpoch, 11_017)
    }

    func testLeapDaysAndInvalidDates() {
        XCTAssertNotNil(LocalDate(year: 2028, month: 2, day: 29))
        XCTAssertNil(LocalDate(year: 2027, month: 2, day: 29))
        XCTAssertNil(LocalDate(year: 2100, month: 2, day: 29))
        XCTAssertNotNil(LocalDate(year: 2000, month: 2, day: 29))
        XCTAssertEqual(LocalDate.daysBetween(LocalDate(year: 2028, month: 2, day: 28)!, LocalDate(year: 2028, month: 3, day: 1)!), 2)
    }

    func testStartOnFebruary29AcrossALeapYear() {
        let start = LocalDate(year: 2028, month: 2, day: 29)!
        XCTAssertEqual(Engine.realDayIndex(start: start, date: start), 1)
        XCTAssertEqual(start.adding(days: 365).description, "2029-02-28")
        XCTAssertEqual(start.adding(days: 366).description, "2029-03-01")
        XCTAssertEqual(Engine.realDayIndex(start: start, date: LocalDate(year: 2029, month: 2, day: 28)!), 366)
    }

    func testDaylightSavingDoesNotShiftLocalDates() {
        let chicago = TimeZone(identifier: "America/Chicago")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = chicago
        // US clocks spring forward on 2027-03-14 and fall back on 2027-11-07.
        for (month, day) in [(3, 13), (3, 14), (3, 15), (11, 6), (11, 7), (11, 8)] {
            let late = calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: 23, minute: 30))!
            XCTAssertEqual(LocalDate(date: late, timeZone: chicago), LocalDate(year: 2027, month: month, day: day))
        }
        XCTAssertEqual(LocalDate.daysBetween(LocalDate(year: 2027, month: 3, day: 13)!, LocalDate(year: 2027, month: 3, day: 15)!), 2)
    }

    func testDateLineGivesDifferentLocalDatesForOneInstant() {
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        let east = LocalDate(date: instant, timeZone: TimeZone(identifier: "Pacific/Kiritimati")!)
        let west = LocalDate(date: instant, timeZone: TimeZone(identifier: "Pacific/Pago_Pago")!)
        XCTAssertEqual(LocalDate.daysBetween(west, east), 1)
    }

    func testISOCodingRoundTrip() throws {
        let date = LocalDate(year: 2027, month: 1, day: 3)!
        let data = try JSONEncoder().encode(date)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "\"2027-01-03\"")
        XCTAssertEqual(try JSONDecoder().decode(LocalDate.self, from: data), date)
    }
}

final class CalendarTests: XCTestCase {
    func testPlaceholderCalendarIsValid() {
        let calendar = PlaceholderContent.make().calendar
        XCTAssertEqual(calendar.problems(), [])
        XCTAssertEqual(calendar.date(forGameDay: 1), FictionalDate(monthIndex: 0, day: 1))
        XCTAssertEqual(calendar.date(forGameDay: 366), FictionalDate(monthIndex: 11, day: 30))
        XCTAssertNil(calendar.date(forGameDay: 367))
        XCTAssertEqual(calendar.gameDay(monthIndex: 1, day: 1), 32)
        XCTAssertEqual(calendar.seasons.count, 4)
    }

    func testCalendarProblemsAreReported() {
        let bad = FictionalCalendar(version: 1, months: [FictionalMonth(name: "A", length: 365, season: "S")])
        XCTAssertEqual(bad.problems(), ["month lengths total 365, expected 366"])
    }
}

final class DeterminismTests: XCTestCase {
    /// Reference values computed independently (Python) for algorithm version 1.
    func testGeneratorMatchesReferenceVectors() {
        var generator = SeededGenerator(seed: PlaythroughSeed(high: 0x0123_4567_89AB_CDEF, low: 0xFEDC_BA98_7654_3210), stream: 0)
        XCTAssertEqual([generator.next(), generator.next(), generator.next()],
                       [0x1BEB_A660_2B3E_B3E3, 0xC4A7_0990_732A_2C52, 0x9149_5AE9_828D_3BAF])
        var shuffler = SeededGenerator(seed: PlaythroughSeed(high: 1, low: 2), stream: 7)
        XCTAssertEqual(shuffler.shuffled(Array(0..<15)), [8, 6, 0, 3, 1, 7, 5, 4, 10, 2, 11, 14, 12, 13, 9])
    }

    /// UUID v5 matches Python's uuid.uuid5.
    func testUUIDv5MatchesReference() {
        let dns = UUID(uuidString: "6ba7b810-9dad-11d1-80b4-00c04fd430c8")!
        XCTAssertEqual(UUIDv5.make(namespace: dns, name: "python.org").uuidString.lowercased(), "886313e1-3b8a-5372-9b90-0c9aee199e5d")
        let playthrough = PlaythroughID(UUID(uuidString: "00000000-0000-4000-8000-000000000001")!)
        XCTAssertEqual(EntryID.derived(playthrough: playthrough, key: .day(1)).uuid.uuidString.lowercased(),
                       "31618a94-ad78-51e3-a593-96ddedda2c0c")
    }

    func testDerivedIDsAreStableAndDistinct() {
        let p = PlaythroughID(UUID())
        XCTAssertEqual(EntryID.derived(playthrough: p, key: .day(5)), EntryID.derived(playthrough: p, key: .day(5)))
        XCTAssertNotEqual(EntryID.derived(playthrough: p, key: .day(5)), EntryID.derived(playthrough: p, key: .restoration))
        XCTAssertNotEqual(AssignmentID.derived(playthrough: p, gameDay: 5, kind: .daily),
                          AssignmentID.derived(playthrough: p, gameDay: 5, kind: .lead))
    }
}

final class HLCTests: XCTestCase {
    let device = DeviceID(UUID())

    func testStampsNeverGoBackwardWhenTheClockDoes() {
        var clock = HLCClock(deviceID: device)
        let a = clock.next(nowMillis: 10_000)
        let b = clock.next(nowMillis: 5_000)      // device clock moved back
        let c = clock.next(nowMillis: 5_000)
        XCTAssertLessThan(a, b)
        XCTAssertLessThan(b, c)
        XCTAssertEqual(b.wallMillis, 10_000)
    }

    /// RG-7: after termination, restore and a future-dated event, the next local
    /// event sorts after everything stored.
    func testRecoveryAcrossLaunchesAndFutureEvents() {
        var clock = HLCClock(deviceID: device)
        var stored = [clock.next(nowMillis: 1_000), clock.next(nowMillis: 2_000)]
        let other = DeviceID(UUID())
        let future = HLC(wallMillis: 2_000 + 3 * 86_400_000, counter: 4, deviceID: other)
        stored.append(future)
        XCTAssertTrue(HLCClock.isFutureSkewed(future, nowMillis: 2_000))

        // Relaunch with a stale saved mark (or a rebuilt database): recover from the stamps.
        var relaunched = HLCClock.recovering(deviceID: device, savedWall: 1_000, savedCounter: 0, storedStamps: stored)
        let next = relaunched.next(nowMillis: 500)   // clock moved back two days and more
        for stamp in stored { XCTAssertLessThan(stamp, next) }
    }
}
