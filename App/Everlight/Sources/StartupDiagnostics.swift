import CloudKit
import EverlightCore
import Foundation
import UIKit

/// One line of the diagnostics report: a fixed key and a safe value.
struct DiagnosticsEntry: Equatable, Sendable, Identifiable {
    let key: String
    let value: SafeValue
    var id: String { key }
}

/// The startup diagnostics report (plan §5.3). Every key is on `allowedKeys`,
/// which is also what the export allows (plan §5.4).
struct DiagnosticsReport: Equatable, Sendable {
    let entries: [DiagnosticsEntry]

    /// Every key the report and export may contain. Adding a field means adding
    /// it here, which keeps the export allowlisted.
    static let allowedKeys: [String] = [
        "app_version", "build_number", "build_configuration", "beta_badge",
        "engine_version", "engine_phase",
        "os_version", "device_model", "device_machine",
        "xcode_version", "xcodegen_version",
        "cloudkit_container", "cloudkit_enabled", "icloud_account_status",
        "time_zone", "installation_id",
        "content_pack", "validator_result", "game_day", "rewind_values",
        "consistency_checks", "test_policies"
    ]

    /// Fields that later phases fill in. Phase 0 reports them as not yet available.
    static let laterPhaseKeys: [String] = [
        "content_pack", "validator_result", "game_day", "rewind_values",
        "consistency_checks", "test_policies"
    ]

    func value(for key: String) -> SafeValue? {
        entries.first { $0.key == key }?.value
    }
}

/// Everything startup diagnostics reads from the outside world, gathered in one
/// place so tests can supply fixed values.
struct DiagnosticsEnvironment: Sendable {
    var build: BuildInfo
    var osVersion: String
    var deviceModel: String
    var deviceMachine: String
    var timeZoneIdentifier: String
    var installationID: UUID
    var iCloudAccountStatus: @Sendable () async -> String

    @MainActor
    static func live() -> DiagnosticsEnvironment {
        let build = BuildInfo.current
        return DiagnosticsEnvironment(
            build: build,
            osVersion: UIDevice.current.systemVersion,
            deviceModel: UIDevice.current.model,
            deviceMachine: machineIdentifier(),
            timeZoneIdentifier: TimeZone.current.identifier,
            installationID: InstallationID.current(),
            iCloudAccountStatus: { await StartupDiagnostics.liveAccountStatus(build: build) }
        )
    }

    /// The hardware model name (for example "iPhone15,3"). It names a model,
    /// not a device, so it identifies no one.
    static func machineIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

enum StartupDiagnostics {
    /// Builds the report and writes every field to the `startup` log.
    static func run(environment: DiagnosticsEnvironment) async -> DiagnosticsReport {
        Log.info(.startup, "diagnostics_started")
        let accountStatus = await environment.iCloudAccountStatus()
        let build = environment.build

        var entries: [DiagnosticsEntry] = [
            .init(key: "app_version", value: .identifier(build.appVersion)),
            .init(key: "build_number", value: .identifier(build.buildNumber)),
            .init(key: "build_configuration", value: .identifier(build.configuration.rawValue)),
            .init(key: "beta_badge", value: .bool(build.configuration.showsBetaBadge)),
            .init(key: "engine_version", value: .identifier(EverlightCore.version)),
            .init(key: "engine_phase", value: .int(EverlightCore.phase)),
            .init(key: "os_version", value: .identifier(environment.osVersion)),
            .init(key: "device_model", value: .identifier(environment.deviceModel)),
            .init(key: "device_machine", value: .identifier(environment.deviceMachine)),
            .init(key: "xcode_version", value: .identifier(build.xcodeVersion)),
            .init(key: "xcodegen_version", value: .identifier(build.xcodeGenVersion)),
            .init(key: "cloudkit_container", value: .identifier(build.cloudKitContainer)),
            .init(key: "cloudkit_enabled", value: .bool(build.cloudKitEnabled)),
            .init(key: "icloud_account_status", value: .identifier(accountStatus)),
            .init(key: "time_zone", value: .identifier(environment.timeZoneIdentifier)),
            .init(key: "installation_id", value: .identifier(environment.installationID.uuidString))
        ]
        entries += DiagnosticsReport.laterPhaseKeys.map {
            DiagnosticsEntry(key: $0, value: .identifier("not_yet_available"))
        }

        for entry in entries {
            Log.info(.startup, "diagnostic", [(entry.key, entry.value)])
        }
        if build.configuration == .unknown {
            Log.error(.startup, "unknown_build_configuration")
        }
        Log.info(.startup, "diagnostics_finished", [("field_count", .int(entries.count))])
        return DiagnosticsReport(entries: entries)
    }

    /// Asks CloudKit for the iCloud account status. "unknown" is reported as
    /// unknown, never as available (plan §5.3).
    static func liveAccountStatus(build: BuildInfo) async -> String {
        guard build.cloudKitEnabled, build.cloudKitContainer != "unknown" else {
            return "not_checked_no_entitlement"
        }
        do {
            let status = try await CKContainer(identifier: build.cloudKitContainer).accountStatus()
            switch status {
            case .available: return "available"
            case .noAccount: return "no_account"
            case .restricted: return "restricted"
            case .couldNotDetermine: return "could_not_determine"
            case .temporarilyUnavailable: return "temporarily_unavailable"
            @unknown default: return "unknown"
            }
        } catch {
            let nsError = error as NSError
            Log.error(.startup, "icloud_status_failed", [
                ("domain", .identifier(nsError.domain)), ("code", .int(nsError.code))
            ])
            return "error"
        }
    }
}
