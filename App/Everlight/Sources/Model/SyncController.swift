import CloudKit
import CryptoKit
import EverlightCore
import Foundation
import Observation

/// Syncs the journal across the player's devices on the same Apple ID with
/// CKSyncEngine (SYNC_SPEC). Events and revisions are immutable records in one
/// private zone, so sync is a union: nothing is ever overwritten or deleted.
@MainActor
@Observable
final class SyncController {
    private(set) var statusText = "Starting"

    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private weak var game: GameModel?
    /// Records iCloud has confirmed it holds. Anything local and not in this set
    /// is queued again at every launch, so a termination between saving an
    /// entry and registering its upload never loses it (SYNC_SPEC §2.1, RG-10).
    @ObservationIgnored private var confirmed: Set<String> = []
    @ObservationIgnored private var countedFetchThisLaunch = false
    @ObservationIgnored private let zoneID = CKRecordZone.ID(zoneName: "Journal", ownerName: CKCurrentUserDefaultName)
    @ObservationIgnored private let build = BuildInfo.current

    private static let confirmedKey = "EverlightSyncConfirmed"
    private static let pausedKey = "EverlightSyncPausedForAccountChange"

    func start(game: GameModel) {
        self.game = game
        guard build.cloudKitEnabled else {
            statusText = "Off in this build"
            Log.info(.sync, "sync_disabled_in_build")
            return
        }
        if UserDefaults.standard.bool(forKey: Self.pausedKey) {
            statusText = "Paused: a different iCloud account signed in"
            Log.info(.sync, "sync_paused_for_account_change")
            return
        }
        confirmed = Set(UserDefaults.standard.stringArray(forKey: Self.confirmedKey) ?? [])
        var saved: CKSyncEngine.State.Serialization?
        if let data = game.store.loadSyncState() {
            saved = try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
        }
        let container = CKContainer(identifier: build.cloudKitContainer)
        let configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                       stateSerialization: saved, delegate: self)
        let engine = CKSyncEngine(configuration)
        self.engine = engine
        if saved == nil {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        }
        statusText = "Syncing"
        Log.info(.sync, "sync_started", [("restored_state", .bool(saved != nil))])
        enqueueNewRecords()
    }

    /// Queues every local record iCloud hasn't confirmed and the engine isn't
    /// already sending.
    func enqueueNewRecords() {
        guard let engine, let game else { return }
        let names = game.journal.events.map { "event-\($0.id.uuid.uuidString)" }
            + game.journal.revisions.map { "revision-\($0.id.uuid.uuidString)" }
        let pending = Set(engine.state.pendingRecordZoneChanges.compactMap { change -> String? in
            if case .saveRecord(let id) = change { return id.recordName }
            return nil
        })
        let fresh = names.filter { !confirmed.contains($0) && !pending.contains($0) }
        guard !fresh.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: fresh.map {
            .saveRecord(CKRecord.ID(recordName: $0, zoneID: zoneID))
        })
        Log.info(.sync, "records_enqueued", [("count", .int(fresh.count))])
    }

    private func confirm(_ names: [String]) {
        guard !names.isEmpty else { return }
        confirmed.formUnion(names)
        UserDefaults.standard.set(Array(confirmed), forKey: Self.confirmedKey)
    }

    func fetchNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
        } catch {
            Log.error(.sync, "fetch_failed")
        }
    }

    // MARK: Records

    private func record(for id: CKRecord.ID) -> CKRecord? {
        guard let game else { return nil }
        let name = id.recordName
        let encoder = JSONEncoder()
        if name.hasPrefix("event-"), let event = game.journal.events.first(where: { "event-\($0.id.uuid.uuidString)" == name }) {
            let record = CKRecord(recordType: "Event", recordID: id)
            record["payload"] = try? encoder.encode(event)
            record["playthroughID"] = event.playthroughID.uuid.uuidString
            return record
        }
        if name.hasPrefix("revision-"),
           let revision = game.journal.revisions.first(where: { "revision-\($0.id.uuid.uuidString)" == name }) {
            // Metadata in the record; the writing itself (which can include large
            // handwriting) in a document asset with its SHA-256 (SYNC_SPEC §2).
            let record = CKRecord(recordType: "EntryRevision", recordID: id)
            record["payload"] = try? encoder.encode(revision.withBlocks([]))
            guard let document = try? encoder.encode(revision.blocks) else { return nil }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).document")
            guard (try? document.write(to: url, options: .atomic)) != nil else { return nil }
            record["document"] = CKAsset(fileURL: url)
            record["documentHash"] = Self.hash(document)
            return record
        }
        return nil
    }

    private func decode(_ records: [CKRecord]) {
        let decoder = JSONDecoder()
        var events: [Event] = []
        var revisions: [StoredRevision] = []
        var failures = 0
        var unreadable: [RevisionID] = []
        for record in records {
            guard let payload = record["payload"] as? Data else { failures += 1; continue }
            switch record.recordType {
            case "Event":
                if let event = try? decoder.decode(Event.self, from: payload) { events.append(event) } else { failures += 1 }
            case "EntryRevision":
                guard let base = try? decoder.decode(StoredRevision.self, from: payload) else { failures += 1; continue }
                guard let asset = record["document"] as? CKAsset, let url = asset.fileURL,
                      let document = try? Data(contentsOf: url),
                      Self.hash(document) == record["documentHash"] as? String,
                      let blocks = try? decoder.decode([EntryBlock].self, from: document) else {
                    unreadable.append(base.id)
                    continue
                }
                revisions.append(base.withBlocks(blocks))
            default:
                continue
            }
        }
        if failures > 0 { Log.error(.sync, "records_undecodable", [("count", .int(failures))]) }
        // Records that arrived are already in iCloud: never upload them back.
        confirm(events.map { "event-\($0.id.uuid.uuidString)" } + revisions.map { "revision-\($0.id.uuid.uuidString)" })
        game?.markUnreadable(unreadable)
        game?.merge(events: events, revisions: revisions)
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

extension SyncController: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            if let data = try? JSONEncoder().encode(update.stateSerialization) {
                try? game?.store.saveSyncState(data)
            }
        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                statusText = "Syncing"
                Log.info(.sync, "account_signed_in")
            case .signOut:
                statusText = "Sign in to iCloud to sync"
                Log.info(.sync, "account_signed_out")
            case .switchAccounts:
                // Never upload one account's journal into another (SYNC_SPEC §2.1).
                // Syncing stops; the journal stays on this device.
                statusText = "Paused: a different iCloud account signed in"
                self.engine = nil
                UserDefaults.standard.set(true, forKey: Self.pausedKey)
                Log.info(.sync, "account_switched_sync_paused")
            @unknown default:
                break
            }
        case .fetchedRecordZoneChanges(let changes):
            decode(changes.modifications.map(\.record))
        case .sentRecordZoneChanges(let sent):
            var retry: [CKSyncEngine.PendingRecordZoneChange] = []
            for failure in sent.failedRecordSaves {
                switch failure.error.code {
                case .zoneNotFound:
                    syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                    retry.append(.saveRecord(failure.record.recordID))
                case .serverRecordChanged:
                    confirm([failure.record.recordID.recordName]) // immutable: iCloud already holds it
                case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy:
                    retry.append(.saveRecord(failure.record.recordID))
                default:
                    Log.error(.sync, "record_save_failed", [("code", .int(failure.error.code.rawValue))])
                }
            }
            if !retry.isEmpty { syncEngine.state.add(pendingRecordZoneChanges: retry) }
            confirm(sent.savedRecords.map(\.recordID.recordName))
            Log.info(.sync, "records_sent", [("saved", .int(sent.savedRecords.count)),
                                             ("failed", .int(sent.failedRecordSaves.count))])
            statusText = sent.failedRecordSaves.isEmpty ? "Up to date" : "Will retry"
        case .didFetchChanges:
            statusText = "Up to date"
            if syncEngine.state.pendingRecordZoneChanges.isEmpty, !countedFetchThisLaunch {
                countedFetchThisLaunch = true
                // Counted for the "missing writing" rule (SYNC_SPEC §4.1).
                let key = "EverlightCompletedFullFetches"
                UserDefaults.standard.set(UserDefaults.standard.integer(forKey: key) + 1, forKey: key)
            }
        case .willFetchChanges:
            statusText = "Syncing"
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                   syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !changes.isEmpty else { return nil }
        var records: [CKRecord.ID: CKRecord] = [:]
        for change in changes {
            if case .saveRecord(let id) = change, let record = record(for: id) { records[id] = record }
        }
        let batch = records
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { id in batch[id] }
    }
}
