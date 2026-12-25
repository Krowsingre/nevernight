import EverlightCore
import Foundation

/// One saved version of an entry's writing (STATE_MODEL §5.1). Immutable once
/// written; edits create a new revision whose parent is the one edited.
struct StoredRevision: Codable, Hashable, Identifiable, Sendable {
    let id: RevisionID
    let entryID: EntryID
    /// The game day the entry belongs to; nil for the restoration entry.
    let gameDay: Int?
    let parentIDs: [RevisionID]
    let hlc: HLC
    let deviceID: DeviceID
    let text: String
    /// PencilKit drawing data, if the player wrote by hand.
    let drawing: Data?
    /// The card pasted next to the entry, as it read when the entry was written.
    let card: ContentRef?
    let createdAtUTC: Date

    var node: RevisionNode { RevisionNode(id: id, parentIDs: parentIDs, hlc: hlc) }
}

/// Unfinished writing. Device-only and never synced (DECISIONS D26).
struct Draft: Codable, Hashable, Sendable {
    var text: String
    var drawing: Data?
    var baseRevisionID: RevisionID?
    var updatedAtUTC: Date

    var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (drawing?.isEmpty ?? true) }
}

/// The synced journal: every event and every revision. Union-merged, never edited.
struct JournalSnapshot: Codable, Sendable {
    var events: [Event] = []
    var revisions: [StoredRevision] = []
}

/// This installation's identity and clock mark (SYNC_SPEC §3).
struct DeviceRecord: Codable, Sendable {
    var deviceID: DeviceID
    var clockWall: Int64
    var clockCounter: UInt32
    var sequence: Int
}

/// Files in Application Support, written atomically and protected until the
/// device is first unlocked after a restart.
struct LocalStore: Sendable {
    let directory: URL

    static func live() -> LocalStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return LocalStore(directory: base.appendingPathComponent("Everlight", isDirectory: true))
    }

    /// A fresh, empty store for UI tests (never used in Production).
    static func temporary() -> LocalStore {
        LocalStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("Everlight-\(UUID().uuidString)", isDirectory: true))
    }

    private func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    private func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            Log.error(.journal, "store_decode_failed", [("file", .identifier(name))])
            return nil
        }
    }

    private func write<T: Encodable>(_ value: T, _ name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(value)
        try data.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func loadJournal() -> JournalSnapshot { read(JournalSnapshot.self, "journal.json") ?? JournalSnapshot() }
    func saveJournal(_ journal: JournalSnapshot) throws { try write(journal, "journal.json") }

    func loadDevice() -> DeviceRecord? { read(DeviceRecord.self, "device.json") }
    func saveDevice(_ record: DeviceRecord) throws { try write(record, "device.json") }

    func loadDrafts() -> [EntryID: Draft] {
        let list = read([DraftRecord].self, "drafts.json") ?? []
        return Dictionary(list.map { ($0.entryID, $0.draft) }, uniquingKeysWith: { _, last in last })
    }

    func saveDrafts(_ drafts: [EntryID: Draft]) throws {
        try write(drafts.map { DraftRecord(entryID: $0.key, draft: $0.value) }, "drafts.json")
    }

    func loadSyncState() -> Data? { try? Data(contentsOf: url("sync-state.bin")) }
    func saveSyncState(_ data: Data) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url("sync-state.bin"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private struct DraftRecord: Codable {
        let entryID: EntryID
        let draft: Draft
    }
}
