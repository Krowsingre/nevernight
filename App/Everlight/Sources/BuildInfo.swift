import Foundation

/// Facts about this build, read from Info.plist values that `project.yml`
/// sets per build configuration (plan §2.6).
struct BuildInfo: Sendable {
    enum Configuration: String, Sendable {
        case debug = "Debug"
        case internalBeta = "InternalBeta"
        case production = "Production"
        case unknown

        /// Debug and Internal Beta builds show a Beta badge (plan §2.6).
        var showsBetaBadge: Bool { self != .production }
    }

    let appVersion: String
    let buildNumber: String
    let configuration: Configuration
    let cloudKitContainer: String
    /// False in unsigned simulator builds, which have no iCloud entitlement.
    /// Asking CloudKit for a container without the entitlement would crash.
    let cloudKitEnabled: Bool
    let xcodeVersion: String
    let xcodeGenVersion: String

    init(info: [String: Any]) {
        func string(_ key: String) -> String {
            let value = (info[key] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            return value.isEmpty ? "unknown" : value
        }
        appVersion = string("CFBundleShortVersionString")
        buildNumber = string("CFBundleVersion")
        configuration = Configuration(rawValue: string("EverlightBuildConfiguration")) ?? .unknown
        cloudKitContainer = string("EverlightCloudKitContainer")
        cloudKitEnabled = string("EverlightCloudKitEnabled").uppercased() == "YES"
        xcodeVersion = string("DTXcode")
        xcodeGenVersion = string("EverlightXcodeGenVersion")
    }

    static let current = BuildInfo(info: Bundle.main.infoDictionary ?? [:])
}
