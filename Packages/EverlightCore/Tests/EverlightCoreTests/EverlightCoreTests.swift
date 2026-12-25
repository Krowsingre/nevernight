import XCTest
@testable import EverlightCore

/// Phase 0 smoke test: proves the package builds and its tests run on
/// Linux and macOS in CI.
final class EverlightCoreTests: XCTestCase {
    func testEngineReportsItsVersion() {
        XCTAssertFalse(EverlightCore.version.isEmpty)
        XCTAssertEqual(EverlightCore.phase, 0)
    }
}
