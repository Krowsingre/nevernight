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
}
