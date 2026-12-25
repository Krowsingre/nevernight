import XCTest
@testable import EverlightCore

final class ProgressTests: XCTestCase {
    func testStartIsDayOne() {
        let sim = Simulation()
        let present = sim.present("phone", realDay: 1)
        XCTAssertEqual(present.gameDayNow, 1)
        XCTAssertEqual(present.missedDays, [])
        XCTAssertFalse(present.rewindPreview.available)
    }

    func testMissedDaysAndMakeUps() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: [1, 2, 4])
        var present = sim.present("phone", realDay: 5)
        XCTAssertEqual(present.missedDays, [3])
        try sim.complete("phone", day: 3, realDay: 5)
        present = sim.present("phone", realDay: 5)
        XCTAssertEqual(present.missedDays, [])
        let completion = sim.state("phone").completionsByDay[3]!.first!.facts
        XCTAssertEqual(completion.recordedOrigin, .makeUp)
        XCTAssertTrue(completion.recordedEligible)
        XCTAssertThrowsError(try sim.complete("phone", day: 3, realDay: 6))
        XCTAssertThrowsError(try sim.complete("phone", day: 9, realDay: 6), "future days cannot be written")
    }

    /// RG-12: make-ups count for the play counter, not the streak.
    func testStreakAndPlayCounter() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: [1, 2, 3])
        XCTAssertEqual(sim.present("phone", realDay: 3).streak, 3)
        XCTAssertEqual(sim.present("phone", realDay: 4).streak, 3, "today not played yet: yesterday still counts")
        XCTAssertEqual(sim.present("phone", realDay: 5).streak, 0)
        try sim.complete("phone", day: 4, realDay: 6)   // a make-up only
        let present = sim.present("phone", realDay: 6)
        XCTAssertEqual(present.streak, 0)
        XCTAssertEqual(present.playCounter, 4)
    }

    /// The requirements' worked example: Days 4 and 6 done, Day 5 missed, rewind on real Day 7.
    func testRewindWorkedExample() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: [1, 2, 3, 4, 6])
        let before = sim.present("phone", realDay: 7)
        XCTAssertEqual(before.rewindPreview, RewindPreview(available: true, missedCount: 1, fromGameDay: 7,
                                                           destinationGameDay: 5, daysRewound: 2, usesLeftAfter: 5))
        try sim.rewind("phone", realDay: 7)
        let after = sim.present("phone", realDay: 7)
        XCTAssertEqual(after.gameDayNow, 5)
        XCTAssertEqual(sim.state("phone").rewindUses, 1)
        try sim.complete("phone", day: 5, realDay: 7)
        let tomorrow = sim.present("phone", realDay: 8)
        XCTAssertEqual(tomorrow.gameDayNow, 6)
        XCTAssertEqual(tomorrow.pendingReplayDays, [6])
        // Day 366 now falls on real day 368.
        XCTAssertEqual(sim.present("phone", realDay: 368).gameDayNow, 366)
        XCTAssertFalse(sim.present("phone", realDay: 368).yearConcluded)
        XCTAssertTrue(sim.present("phone", realDay: 369).yearConcluded)
    }

    func testOneMissedDayFarBackShowsDaysRewound() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: Array(1...299).filter { $0 != 10 })
        let preview = sim.present("phone", realDay: 300).rewindPreview
        XCTAssertEqual(preview.missedCount, 1)
        XCTAssertEqual(preview.fromGameDay, 300)
        XCTAssertEqual(preview.destinationGameDay, 10)
        XCTAssertEqual(preview.daysRewound, 290)
    }

    func testSixRewindsThenNoMore() throws {
        var sim = Simulation()
        var real = 1
        for _ in 0..<6 {
            real += 2                       // miss a day each time
            try sim.rewind("phone", realDay: real)
            let now = sim.present("phone", realDay: real).gameDayNow
            try sim.complete("phone", day: now, realDay: real)
            // catch up the rest so only fresh misses remain
            for day in sim.present("phone", realDay: real).missedDays { try sim.complete("phone", day: day, realDay: real) }
        }
        XCTAssertEqual(sim.state("phone").rewindUses, 6)
        real += 3
        XCTAssertFalse(sim.present("phone", realDay: real).rewindPreview.available)
        XCTAssertThrowsError(try sim.rewind("phone", realDay: real))
    }

    func testRewindUnavailableAfterYearEnds() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: Array(2...366))
        let present = sim.present("phone", realDay: 367)
        XCTAssertTrue(present.yearConcluded)
        XCTAssertEqual(present.missedDays, [1])
        XCTAssertFalse(present.rewindPreview.available, "D9 test policy")
    }

    func testMakeUpAfterDay366IsNotEligible() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: Array(2...366))
        try sim.complete("phone", day: 1, realDay: 370)
        let state = sim.state("phone")
        XCTAssertTrue(state.completedDays.contains(1))
        XCTAssertFalse(state.eligibleDays.contains(1))
        let present = sim.present("phone", realDay: 370)
        XCTAssertEqual(present.eligibleDayCount, 365)
        XCTAssertEqual(present.eligibleLeadCount, 12, "placeholder leads fall mid-month, never on day 1")
        XCTAssertEqual(present.ending, .trueEnding)
    }
}

final class MultiDeviceTests: XCTestCase {
    /// RG-1: a make-up written on Day 366 stays eligible however late it syncs.
    func testLateArrivingCompletionKeepsEligibility() throws {
        var sim = Simulation(devices: ["phone", "tablet"])
        try sim.playOnTime("phone", days: Array(2...366))
        try sim.complete("phone", day: 1, realDay: 366)   // offline, a make-up on the last day
        sim.sync("phone", "tablet")
        let present = sim.present("tablet", realDay: 400)
        XCTAssertEqual(present.eligibleDayCount, 366)
        XCTAssertEqual(present.ending, .special)
    }

    /// RG-5: two devices rewind offline for the same missed day; one use is spent.
    func testConcurrentRewindsUseOneRewind() throws {
        var sim = Simulation(devices: ["phone", "tablet"])
        try sim.playOnTime("phone", days: [1, 2, 3, 4, 6])
        sim.sync("phone", "tablet")
        try sim.rewind("phone", realDay: 7)
        try sim.rewind("tablet", realDay: 7)
        try sim.complete("tablet", day: 5, realDay: 7)    // written on the tablet's own timeline
        sim.sync("phone", "tablet")

        for device in ["phone", "tablet"] {
            let state = sim.state(device)
            XCTAssertEqual(state.rewinds.count, 2)
            XCTAssertEqual(state.rewindUses, 1)
            XCTAssertEqual(state.integrityErrors, [])
            XCTAssertTrue(state.completedDays.contains(5), "the tablet's entry verifies against its own rewind")
            XCTAssertEqual(sim.present(device, realDay: 7).gameDayNow, 5)
        }
    }

    /// Derivation is the same for any arrival order and duplicates.
    func testOrderIndependence() throws {
        var sim = Simulation(devices: ["phone", "tablet"])
        try sim.playOnTime("phone", days: [1, 2, 4])
        sim.sync("phone", "tablet")
        try sim.complete("tablet", day: 3, realDay: 5)
        try sim.rewind("phone", realDay: 6)
        sim.sync("phone", "tablet")
        let events = sim.allEvents
        let reference = Engine.derive(events: events, schedule: sim.schedule)
        var generator = SeededGenerator(seed: PlaythroughSeed(high: 3, low: 4), stream: 0)
        for _ in 0..<20 {
            let shuffled = generator.shuffled(events + events.prefix(3))
            let state = Engine.derive(events: shuffled, schedule: sim.schedule)
            XCTAssertEqual(state.completedDays, reference.completedDays)
            XCTAssertEqual(state.eligibleDays, reference.eligibleDays)
            XCTAssertEqual(state.rewindUses, reference.rewindUses)
            XCTAssertEqual(state.totalOffset, reference.totalOffset)
            XCTAssertEqual(state.streakDates, reference.streakDates)
        }
    }

    /// Forged or corrupted facts are refused rather than counted.
    func testInconsistentFactsAreRefused() throws {
        var sim = Simulation()
        let event = try sim.complete("phone", day: 1, realDay: 1)
        var forged = event
        forged = Event(id: EventID(UUID()), playthroughID: event.playthroughID, deviceID: event.deviceID,
                       deviceSequence: 99, hlc: event.hlc, knownRewindID: nil, kind: .entryCompleted, targetGameDay: 2,
                       recordedGameDay: 1, occurredAtUTC: event.occurredAtUTC, recordedLocalDate: event.recordedLocalDate,
                       recordedTimeZone: event.recordedTimeZone, rulesVersion: 1)
        forged.completion = event.completion    // claims on time for a future day
        sim.views["phone"]!.append(forged)
        let state = sim.state("phone")
        XCTAssertEqual(state.completedDays, [1])
        XCTAssertEqual(state.integrityErrors.count, 1)
    }
}

final class YearEndTests: XCTestCase {
    func testRestorationAndEndingAfterTheYear() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: Array(1...366))
        XCTAssertThrowsError(try sim.factories["phone"]!.completeRestoration(
            revisionID: RevisionID(UUID()), state: sim.state("phone"), now: sim.date(realDay: 366), timeZone: sim.timeZone))
        let restoration = try sim.factories["phone"]!.completeRestoration(
            revisionID: RevisionID(UUID()), state: sim.state("phone"), now: sim.date(realDay: 367), timeZone: sim.timeZone)
        sim.views["phone"]!.append(restoration)
        XCTAssertTrue(sim.state("phone").restorationCompleted)

        let present = sim.present("phone", realDay: 367)
        XCTAssertEqual(present.ending, .special)
        let reveal = try sim.factories["phone"]!.revealEnding(present: present, state: sim.state("phone"),
                                                               now: sim.date(realDay: 367), timeZone: sim.timeZone)
        sim.views["phone"]!.append(reveal)
        XCTAssertEqual(sim.state("phone").revealedEnding?.ending, .special)
        XCTAssertEqual(sim.state("phone").integrityErrors, [])
    }
}

final class ProgressStatsTests: XCTestCase {
    func testLongestStreakYearEndAndWrittenAhead() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: [1, 2, 3, 5, 6])
        var present = sim.present("phone", realDay: 7)
        XCTAssertEqual(present.longestStreak, 3)
        XCTAssertEqual(present.streak, 2)
        XCTAssertEqual(present.projectedYearEnd, sim.startDate.adding(days: 365))
        try sim.rewind("phone", realDay: 7)                 // back to Day 4
        present = sim.present("phone", realDay: 7)
        XCTAssertEqual(present.writtenAheadDays, [5, 6])
        XCTAssertEqual(present.projectedYearEnd, sim.startDate.adding(days: 368))
    }

    /// RG-6: a merged request carries the confirmed and actual destinations.
    func testReconciliationNoticeForAMergedRewind() throws {
        var sim = Simulation(devices: ["phone", "tablet"])
        try sim.playOnTime("phone", days: [1, 2, 4, 6])
        sim.sync("phone", "tablet")
        try sim.complete("phone", day: 3, realDay: 7)
        try sim.rewind("phone", realDay: 7)     // to Day 5
        try sim.rewind("tablet", realDay: 7)    // to Day 3
        sim.sync("phone", "tablet")
        let state = sim.state("phone")
        let notices = Engine.reconciliations(state, device: sim.factories["phone"]!.deviceID)
            + Engine.reconciliations(state, device: sim.factories["tablet"]!.deviceID)
        XCTAssertEqual(notices.count, 1)
        let notice = notices[0]
        XCTAssertNotEqual(notice.confirmedDestination, notice.actualDestination)
        XCTAssertEqual(notice.usesLeft, 5)
    }
}
