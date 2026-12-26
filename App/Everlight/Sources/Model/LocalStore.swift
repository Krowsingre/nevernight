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
    /// The file format this build writes. A newer number means a newer app wrote it.
    static let currentFormat = 1

    var formatVersion = JournalSnapshot.currentFormat
    var events: [Event] = []
    var revisions: [StoredRevision] = []

    init(events: [Event] = [], revisions: [StoredRevision] = []) {
        self.events = events
        self.revisions = revisions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decodeIfPresent(Int.self, forKey: .formatVersion) ?? 1
        events = try container.decode([Event].self, forKey: .events)
        revisions = try container.decode([StoredRevision].self, forKey: .revisions)
    }
}

/// This installation's identity and clock mark (SYNC_SPEC §3).
struct DeviceRecord: Codable, Sendable {
    var deviceID: DeviceID
    var clockWall: Int64
    var clockCounter: UInt32
    var sequence: Int
}

/// What reading the journal found. An existing journal that can't be read is
/// never treated as "no journal" (audit NN-03).
enum JournalLoad: Equatable {
    case none
    case loaded(JournalSnapshot)
    /// The file exists but couldn't be opened right now (for example before
    /// the device's first unlock). Retry later; never write.
    case unavailable
    /// The file exists but doesn't decode.
    case corrupted
    /// A newer app version wrote it.
    case unsupported(version: Int)

    static func == (lhs: JournalLoad, rhs: JournalLoad) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none), (.unavailable, .unavailable), (.corrupted, .corrupted): return true
        case (.loaded(let a), .loaded(let b)): return a.events.map(\.id) == b.events.map(\.id) && a.revisions.map(\.id) == b.revisions.map(\.id)
        case (.unsupported(let a), .unsupported(let b)): return a == b
        default: return false
        }
    }
}

/// Where the model keeps everything on this device. Tests substitute a store
/// that fails on purpose.
protocol JournalStorage: Sendable {
    var directory: URL { get }
    func loadJournal() -> JournalLoad
    /// Writes atomically, after keeping the previous journal as a backup.
    func saveJournal(_ journal: JournalSnapshot) throws
    /// The last journal before the most recent write, if it decodes.
    func loadBackup() -> JournalSnapshot?
    /// Copies an unreadable journal aside, untouched, and returns where.
    func preserveDamagedJournal() -> URL?
    func loadDevice() -> DeviceRecord?
    func saveDevice(_ record: DeviceRecord) throws
    func loadDrafts() -> (drafts: [EntryID: Draft], damaged: Bool)
    func saveDrafts(_ drafts: [EntryID: Draft]) throws
    func loadSyncState(account: String) -> Data?
    func saveSyncState(_ data: Data, account: String) throws
    func removeSyncState(account: String)
    func loadValue<T: Decodable>(_ type: T.Type, named name: String) -> T?
    func saveValue<T: Encodable>(_ value: T, named name: String) throws
}

/// Files in Application Support, written atomically and protected until the
/// device is first unlocked after a restart.
struct LocalStore: JournalStorage {
    let directory: URL

    static func live() -> LocalStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return LocalStore(directory: base.appendingPathComponent("Everlight", isDirectory: true))
    }

    /// A fresh, empty store for tests (never used in Production).
    static func temporary() -> LocalStore {
        LocalStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("Everlight-\(UUID().uuidString)", isDirectory: true))
    }

    private func url(_ name: String) -> URL { directory.appendingPathComponent(name) }
    private var journalURL: URL { url("journal.json") }
    private var backupURL: URL { url("journal.backup.json") }

    private func write(_ data: Data, _ name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Journal

    func loadJournal() -> JournalLoad {
        guard FileManager.default.fileExists(atPath: journalURL.path) else { return .none }
        let data: Data
        do {
            data = try Data(contentsOf: journalURL)
        } catch {
            Log.error(.journal, "journal_unavailable")
            return .unavailable
        }
        do {
            let journal = try JSONDecoder().decode(JournalSnapshot.self, from: data)
            if journal.formatVersion > JournalSnapshot.currentFormat { return .unsupported(version: journal.formatVersion) }
            return .loaded(journal)
        } catch {
            struct Header: Decodable { let formatVersion: Int? }
            if let header = try? JSONDecoder().decode(Header.self, from: data), let version = header.formatVersion,
               version > JournalSnapshot.currentFormat {
                return .unsupported(version: version)
            }
            Log.error(.journal, "journal_corrupted")
            return .corrupted
        }
    }

    func saveJournal(_ journal: JournalSnapshot) throws {
        let data = try JSONEncoder().encode(journal)
        if FileManager.default.fileExists(atPath: journalURL.path) {
            try? FileManager.default.removeItem(at: backupURL)
            try? FileManager.default.copyItem(at: journalURL, to: backupURL)
        }
        try write(data, "journal.json")
    }

    func loadBackup() -> JournalSnapshot? {
        guard let data = try? Data(contentsOf: backupURL) else { return nil }
        return try? JSONDecoder().decode(JournalSnapshot.self, from: data)
    }

    func preserveDamagedJournal() -> URL? {
        guard FileManager.default.fileExists(atPath: journalURL.path) else { return nil }
        let stamp = Int(Date().timeIntervalSince1970)
        let target = url("journal-damaged-\(stamp).json")
        do {
            try FileManager.default.copyItem(at: journalURL, to: target)
            return target
        } catch {
            Log.error(.journal, "damaged_journal_copy_failed")
            return nil
        }
    }

    // MARK: Device and drafts

    func loadDevice() -> DeviceRecord? {
        loadValue(DeviceRecord.self, named: "device.json")
    }

    func saveDevice(_ record: DeviceRecord) throws { try saveValue(record, named: "device.json") }

    func loadDrafts() -> (drafts: [EntryID: Draft], damaged: Bool) {
        let draftsURL = url("drafts.json")
        guard let data = try? Data(contentsOf: draftsURL) else { return ([:], false) }
        do {
            let list = try JSONDecoder().decode([DraftRecord].self, from: data)
            return (Dictionary(list.map { ($0.entryID, $0.draft) }, uniquingKeysWith: { _, last in last }), false)
        } catch {
            // Keep the unreadable file for recovery; start with no drafts.
            let target = url("drafts-damaged-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: draftsURL, to: target)
            Log.error(.journal, "drafts_corrupted_preserved")
            return ([:], true)
        }
    }

    func saveDrafts(_ drafts: [EntryID: Draft]) throws {
        try write(try JSONEncoder().encode(drafts.map { DraftRecord(entryID: $0.key, draft: $0.value) }), "drafts.json")
    }

    // MARK: Sync state, per iCloud account

    private func syncName(_ account: String) -> String {
        "sync-state-\(account.filter { $0.isLetter || $0.isNumber || $0 == "_" }.prefix(64)).bin"
    }

    func loadSyncState(account: String) -> Data? { try? Data(contentsOf: url(syncName(account))) }
    func saveSyncState(_ data: Data, account: String) throws { try write(data, syncName(account)) }
    func removeSyncState(account: String) { try? FileManager.default.removeItem(at: url(syncName(account))) }

    // MARK: Small values

    func loadValue<T: Decodable>(_ type: T.Type, named name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func saveValue<T: Encodable>(_ value: T, named name: String) throws {
        try write(try JSONEncoder().encode(value), name)
    }

    private struct DraftRecord: Codable {
        let entryID: EntryID
        let draft: Draft
    }
}
