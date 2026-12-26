// EverlightCore
//
// The pure rules engine: calendar, dealing, events, derivation, endings and
// content validation (docs/STATE_MODEL.md). No UI, storage or CloudKit.

/// Identity of the rules engine, reported in startup diagnostics.
public enum EverlightCore {
    /// Version of the engine package. Increases with every engine change.
    public static let version = "0.1.0"

    /// The development phase this engine build belongs to.
    public static let phase = 1
}
