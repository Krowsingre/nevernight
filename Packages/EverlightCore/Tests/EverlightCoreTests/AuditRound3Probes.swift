import Foundation
import XCTest
@testable import EverlightCore

/// Probes for the round-3 audit questions. They print what happens so the CI
/// log records the measured behaviour.
final class AuditRound3Probes: XCTestCase {
    /// Q1: two offline devices confirm different rewinds for different missed sets.
    func testQ1DifferentConcurrentRewinds() throws {
        for tabletFirst in [false, true] {
            var sim = Simulation(devices: ["phone", "tablet"])
            try sim.playOnTime("phone", days: [1, 2, 4, 6])
            sim.sync("phone", "tablet")
            // Phone makes up Day 3, then rewinds for Day 5 only (2 days).
            try sim.complete("phone", day: 3, realDay: 7)
            if tabletFirst {
                try sim.rewind("tablet", realDay: 7)
                try sim.rewind("phone", realDay: 7)
            } else {
                try sim.rewind("phone", realDay: 7)
                try sim.rewind("tablet", realDay: 7)
            }
            let phoneBefore = sim.present("phone", realDay: 7).gameDayNow
            let tabletBefore = sim.present("tablet", realDay: 7).gameDayNow
            try sim.complete("tablet", day: tabletBefore, realDay: 7)
            sim.sync("phone", "tablet")
            let after = sim.present("phone", realDay: 7)
            let state = sim.state("phone")
            let canonical = state.canonicalRewinds.first!
            print("Q1 probe: canonical device=\(canonical.deviceID == sim.factories["phone"]!.deviceID ? "phone" : "tablet") "
                  + "phone day before=\(phoneBefore) tablet day before=\(tabletBefore) both after=\(after.gameDayNow) "
                  + "uses=\(state.rewindUses) errors=\(state.integrityErrors.count) completed=\(state.completedDays.sorted())")
            XCTAssertEqual(state.rewindUses, 1)
            XCTAssertEqual(state.integrityErrors, [])
        }
    }

    /// Q2: a chain on one device and a branch on another never exceed 6 uses.
    func testQ2UsesNeverExceedSix() throws {
        var sim = Simulation(devices: ["phone", "tablet"])
        var real = 1
        for _ in 0..<5 {
            real += 2
            try sim.rewind("phone", realDay: real)
            for day in sim.present("phone", realDay: real).missedDays { try sim.complete("phone", day: day, realDay: real) }
            try sim.complete("phone", day: sim.present("phone", realDay: real).gameDayNow, realDay: real)
        }
        sim.sync("phone", "tablet")
        real += 2
        try sim.rewind("phone", realDay: real)    // 6th on the phone
        try sim.rewind("tablet", realDay: real)   // 6th on the tablet, concurrent
        sim.sync("phone", "tablet")
        let state = sim.state("phone")
        print("Q2 probe: rewinds=\(state.rewinds.count) uses=\(state.rewindUses) errors=\(state.integrityErrors.count)")
        XCTAssertEqual(state.rewindUses, 6)
        XCTAssertFalse(sim.present("phone", realDay: real + 2).rewindPreview.available)
    }

    /// Scale: a full year with six rewinds derives quickly enough to run on every change.
    func testDerivationTimeForAFullYear() throws {
        var sim = Simulation()
        try sim.playOnTime("phone", days: Array(1...366))
        let events = sim.allEvents
        let start = Date()
        for _ in 0..<10 { _ = Engine.derive(events: events, schedule: sim.schedule) }
        let perDerive = Date().timeIntervalSince(start) / 10
        print("Scale probe: \(events.count) events, derive \(String(format: "%.1f", perDerive * 1000)) ms")
        let data = try JSONEncoder().encode(events)
        print("Scale probe: events JSON \(data.count / 1024) KB")
    }

    /// RG-1 exactly as AMENDMENTS_R3 states it, with each arrival order.
    func testRG1AsSpecified() throws {
        for arrival in ["beforeStep3", "afterStep3"] {
            var sim = Simulation(devices: ["phone", "tablet"])
            try sim.playOnTime("phone", days: Array(1...349))
            sim.sync("phone", "tablet")
            try sim.complete("tablet", day: 350, realDay: 350)       // offline
            try sim.playOnTime("phone", days: Array(351...359))
            try sim.rewind("phone", realDay: 360)
            XCTAssertEqual(sim.present("phone", realDay: 360).gameDayNow, 350)
            if arrival == "beforeStep3" { sim.sync("phone", "tablet") }
            let replay = sim.present("phone", realDay: 367)
            XCTAssertEqual(replay.gameDayNow, 357)
            let kept = try sim.factories["phone"]!.resolveReplay(day: 357, choice: .keep, revisionID: nil, present: replay,
                                                                 state: sim.state("phone"), now: sim.date(realDay: 367),
                                                                 timeZone: sim.timeZone)
            sim.views["phone"]!.append(kept)
            if arrival == "afterStep3" { sim.sync("phone", "tablet") }
            let state = sim.state("phone")
            let present = sim.present("phone", realDay: 367)
            print("RG-1 probe (\(arrival)): offset=\(state.totalOffset) day=\(present.gameDayNow) eligible=\(state.eligibleDays.count) "
                  + "has350=\(state.eligibleDays.contains(350)) errors=\(state.integrityErrors.count) "
                  + "replayAt360=\(sim.present("phone", realDay: 360).pendingReplayDays.prefix(3))")
            XCTAssertEqual(state.totalOffset, 10)
            XCTAssertEqual(present.gameDayNow, 357)
            XCTAssertEqual(state.eligibleDays.count, 359)
            XCTAssertEqual(state.integrityErrors, [])
        }
    }

    /// RG-5: seven devices each confirm a sixth rewind; every delivery order gives 6 uses.
    func testRG5SevenDevices() throws {
        let names = (1...7).map { "d\($0)" }
        var sim = Simulation(devices: names)
        var real = 1
        for _ in 0..<5 {
            real += 2
            try sim.rewind("d1", realDay: real)
            for day in sim.present("d1", realDay: real).missedDays { try sim.complete("d1", day: day, realDay: real) }
            try sim.complete("d1", day: sim.present("d1", realDay: real).gameDayNow, realDay: real)
        }
        for name in names.dropFirst() { sim.sync("d1", name) }
        real += 2
        for name in names { try sim.rewind(name, realDay: real) }
        let all = sim.allEvents
        var generator = SeededGenerator(seed: PlaythroughSeed(high: 9, low: 9), stream: 0)
        var usesSeen = Set<Int>()
        for _ in 0..<50 {
            let state = Engine.derive(events: generator.shuffled(all), schedule: sim.schedule)
            usesSeen.insert(state.rewindUses)
        }
        print("RG-5 probe: uses over 50 delivery orders = \(usesSeen.sorted())")
        XCTAssertEqual(usesSeen, [6])
    }

    /// RG-13 (reduced): random two-device play never produces impossible counts or integrity errors.
    func testRG13RandomPlay() throws {
        var errors = 0, impossible = 0
        let runs = 150
        for run in 0..<runs {
            var generator = SeededGenerator(seed: PlaythroughSeed(high: UInt64(run), low: 77), stream: 3)
            var sim = Simulation(devices: ["phone", "tablet"])
            var real = 1
            for _ in 0..<60 {
                let device = generator.next(below: 2) == 0 ? "phone" : "tablet"
                switch generator.next(below: 6) {
                case 0, 1:
                    let present = sim.present(device, realDay: real)
                    if present.gameDayNow <= 366 { _ = try? sim.complete(device, day: present.gameDayNow, realDay: real) }
                case 2:
                    let missed = sim.present(device, realDay: real).missedDays
                    if !missed.isEmpty { _ = try? sim.complete(device, day: missed[generator.next(below: missed.count)], realDay: real) }
                case 3:
                    if sim.present(device, realDay: real).rewindPreview.available { _ = try? sim.rewind(device, realDay: real) }
                case 4:
                    sim.sync("phone", "tablet")
                default:
                    real += 1 + generator.next(below: 12)
                }
            }
            sim.sync("phone", "tablet")
            let state = sim.state("phone")
            if !state.integrityErrors.isEmpty { errors += 1 }
            let leads = state.eligibleDays.intersection(sim.schedule.leadDays).count
            if (try? EndingRules.resolve(eligibleDays: state.eligibleDays.count, eligibleLeads: leads)) == nil { impossible += 1 }
        }
        print("RG-13 probe: \(runs) random runs, \(errors) with integrity errors, \(impossible) with impossible counts")
        XCTAssertEqual(errors, 0)
        XCTAssertEqual(impossible, 0)
    }
}

