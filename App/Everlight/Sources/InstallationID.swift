import Foundation

/// The random installation identity (STATE_MODEL §1).
///
/// It is a random version-4 UUID created on first launch and stored on this
/// device. It is never derived from hardware identifiers or serial numbers.
/// From Phase 3 it travels in synced event metadata as an opaque value.
/// Deleting the app removes it, so a reinstall gets a new one.
enum InstallationID {
    static let defaultsKey = "everlight.installationID"

    static func current(in defaults: UserDefaults = .standard) -> UUID {
        if let stored = defaults.string(forKey: defaultsKey), let id = UUID(uuidString: stored) {
            return id
        }
        let id = UUID()
        defaults.set(id.uuidString, forKey: defaultsKey)
        Log.info(.startup, "installation_id_created")
        return id
    }
}
