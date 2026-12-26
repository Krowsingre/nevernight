import XCTest
@testable import Everlight

final class DiagnosticsTests: XCTestCase {
    private func fixedEnvironment(configuration: String = "InternalBeta") -> DiagnosticsEnvironment {
        let build = BuildInfo(info: [
            "CFBundleShortVersionString": "0.0.1",
            "CFBundleVersion": "42",
            "EverlightBuildConfiguration": configuration,
            "EverlightCloudKitContainer": "iCloud.com.krowsingre.everlight.staging",
            "EverlightCloudKitEnabled": "NO",
            "DTXcode": "2600",
            "EverlightXcodeGenVersion": "2.42.0"
        ])
        return DiagnosticsEnvironment(
            build: build,
            osVersion: "18.0",
            deviceModel: "iPhone",
            deviceMachine: "iPhone15,3",
            timeZoneIdentifier: "America/Chicago",
            installationID: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
            iCloudAccountStatus: { "not_checked_no_entitlement" }
        )
    }

    func testReportContainsEveryAllowedKeyAndNothingElse() async {
        let report = await StartupDiagnostics.run(environment: fixedEnvironment())
        XCTAssertEqual(report.entries.map(\.key), DiagnosticsReport.allowedKeys)
    }

    func testLaterPhaseFieldsSayNotYetAvailable() async {
        let report = await StartupDiagnostics.run(environment: fixedEnvironment())
        for key in DiagnosticsReport.laterPhaseKeys {
            XCTAssertEqual(report.value(for: key), .id("not_yet_available"), key)
        }
    }

    func testReportCarriesBuildFacts() async {
        let report = await StartupDiagnostics.run(environment: fixedEnvironment())
        XCTAssertEqual(report.value(for: "build_configuration"), .id("InternalBeta"))
        XCTAssertEqual(report.value(for: "beta_badge"), .bool(true))
        XCTAssertEqual(report.value(for: "cloudkit_container"), .id("iCloud.com.krowsingre.everlight.staging"))
        XCTAssertEqual(report.value(for: "icloud_account_status"), .id("not_checked_no_entitlement"))
        XCTAssertEqual(report.value(for: "time_zone"), .id("America/Chicago"))
    }

    func testProductionHasNoBetaBadge() async {
        let report = await StartupDiagnostics.run(environment: fixedEnvironment(configuration: "Production"))
        XCTAssertEqual(report.value(for: "beta_badge"), .bool(false))
    }

    func testUnknownConfigurationIsReportedAsUnknown() {
        let build = BuildInfo(info: [:])
        XCTAssertEqual(build.configuration, .unknown)
        XCTAssertEqual(build.appVersion, "unknown")
        XCTAssertFalse(build.cloudKitEnabled)
    }

    func testExportContainsOnlyAllowlistedReportFields() async {
        let report = await StartupDiagnostics.run(environment: fixedEnvironment())
        let text = DiagnosticsExport.makeText(report: report, logLines: [], generatedAt: Date(timeIntervalSince1970: 0))
        let section = text.components(separatedBy: "[startup diagnostics]\n")[1]
            .components(separatedBy: "\n\n")[0]
        let keys = section.split(separator: "\n").map { String($0.split(separator: "=")[0]) }
        XCTAssertEqual(keys, DiagnosticsReport.allowedKeys)
        XCTAssertTrue(text.contains("(no log lines available)"))
    }
}

final class LogTests: XCTestCase {
    func testIdentifierKeepsOnlySafeCharacters() {
        XCTAssertEqual(SafeValue.identifier("America/Chicago"), .id("America/Chicago"))
        XCTAssertEqual(SafeValue.identifier("a b\nc\"d"), .id("a_b_c_d"))
    }

    func testIdentifierIsCappedInLength() {
        let long = String(repeating: "x", count: 500)
        guard case .id(let value) = SafeValue.identifier(long) else { return XCTFail("expected id") }
        XCTAssertEqual(value.count, SafeValue.maximumIdentifierLength)
    }

    func testFormatRendersEventAndFields() {
        XCTAssertEqual(Log.format("event", []), "event")
        XCTAssertEqual(Log.format("event", [("count", .int(3)), ("ok", .bool(true))]), "event count=3 ok=true")
    }

    func testEveryCategoryFromThePlanExists() {
        XCTAssertEqual(
            Log.Category.allCases.map(\.rawValue),
            ["startup", "calendar", "content", "journal", "sync", "rewind", "endings", "ui"]
        )
    }
}

final class InstallationIDTests: XCTestCase {
    func testIDIsStableAndRandomVersion4() throws {
        let suite = "InstallationIDTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = InstallationID.current(in: defaults)
        let second = InstallationID.current(in: defaults)
        XCTAssertEqual(first, second)
        // Version 4 UUIDs have "4" as the first digit of the third group.
        XCTAssertEqual(first.uuidString.split(separator: "-")[2].first, "4")
    }

    func testFreshStorageGetsANewID() throws {
        let a = try XCTUnwrap(UserDefaults(suiteName: "InstallationIDTests-a-\(UUID().uuidString)"))
        let b = try XCTUnwrap(UserDefaults(suiteName: "InstallationIDTests-b-\(UUID().uuidString)"))
        XCTAssertNotEqual(InstallationID.current(in: a), InstallationID.current(in: b))
    }
}
