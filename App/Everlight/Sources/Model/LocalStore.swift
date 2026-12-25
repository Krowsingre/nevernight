import EverlightCore
import Foundation

/// One section of an entry: typed text or handwriting (PencilKit drawing data).
/// An entry is a sequence of blocks, so typing and handwriting can alternate.
enum EntryBlock: Codable, Hashable, Sendable {
    case text(String)
    case drawing(Data)

    var isEmpty: Bool {
        switch self {
        case .text(let text): return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .drawing(let data): return data.isEmpty
        }
    }
}

extension Array where Element == EntryBlock {
    /// The blocks worth saving: empty text and empty drawings removed.
    var trimmed: [EntryBlock] { filter { !$0.isEmpty } }
    var plainText: String {
        compactMap { if case .text(let text) = $0 { return text } else { return nil } }
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
    var hasDrawing: Bool { contains { if case .drawing(let data) = $0 { return !data.isEmpty } else { return false } } }
}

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
    /// The writing: typed and handwritten blocks in order.
    let blocks: [EntryBlock]
    /// The card pasted next to the entry, as it read when the entry was written.
    let card: ContentRef?
    let createdAtUTC: Date

    var node: RevisionNode { RevisionNode(id: id, parentIDs: parentIDs, hlc: hlc) }
    var plainText: String { blocks.plainText }

    func withBlocks(_ blocks: [EntryBlock]) -> StoredRevision {
        StoredRevision(id: id, entryID: entryID, gameDay: gameDay, parentIDs: parentIDs, hlc: hlc, deviceID: deviceID,
                       blocks: blocks, card: card, createdAtUTC: createdAtUTC)
    }
}

/// Unfinished writing. Device-only and never synced (DECISIONS D26).
struct Draft: Codable, Hashable, Sendable {
    var blocks: [EntryBlock]
    var baseRevisionID: RevisionID?
    var updatedAtUTC: Date

    var isEmpty: Bool { blocks.trimmed.isEmpty }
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
