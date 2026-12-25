// EverlightCore
//
// Phase 0 contains only the engine's identity, so the app and CI can link
// against it and report its version in startup diagnostics. The rules
// themselves arrive in Phase 1 (docs/PHASE_0_1_CHECKLIST.md).

/// Identity of the rules engine, reported in startup diagnostics.
public enum EverlightCore {
    /// Version of the engine package. Increases with every engine change.
    public static let version = "0.0.1"

    /// The development phase this engine build belongs to.
    public static let phase = 0
}
