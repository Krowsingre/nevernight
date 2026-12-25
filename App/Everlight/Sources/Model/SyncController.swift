import CloudKit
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
    @ObservationIgnored private var enqueued: Set<String> = []
    @ObservationIgnored private let zoneID = CKRecordZone.ID(zoneName: "Journal", ownerName: CKCurrentUserDefaultName)
    @ObservationIgnored private let build = BuildInfo.current

    private static let enqueuedKey = "EverlightSyncEnqueued"

    func start(game: GameModel) {
        self.game = game
        guard build.cloudKitEnabled else {
            statusText = "Off in this build"
            Log.info(.sync, "sync_disabled_in_build")
            return
        }
        enqueued = Set(UserDefaults.standard.stringArray(forKey: Self.enqueuedKey) ?? [])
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

    /// Queues every local record not yet handed to the sync engine.
    func enqueueNewRecords() {
        guard let engine, let game else { return }
        let names = game.journal.events.map { "event-\($0.id.uuid.uuidString)" }
            + game.journal.revisions.map { "revision-\($0.id.uuid.uuidString)" }
        let fresh = names.filter { !enqueued.contains($0) }
        guard !fresh.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: fresh.map {
            .saveRecord(CKRecord.ID(recordName: $0, zoneID: zoneID))
        })
        enqueued.formUnion(fresh)
        UserDefaults.standard.set(Array(enqueued), forKey: Self.enqueuedKey)
        Log.info(.sync, "records_enqueued", [("count", .int(fresh.count))])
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
            let record = CKRecord(recordType: "Revision", recordID: id)
            let withoutDrawing = StoredRevision(id: revision.id, entryID: revision.entryID, gameDay: revision.gameDay,
                                                parentIDs: revision.parentIDs, hlc: revision.hlc,
                                                deviceID: revision.deviceID, text: revision.text, drawing: nil,
                                                card: revision.card, createdAtUTC: revision.createdAtUTC)
            record["payload"] = try? encoder.encode(withoutDrawing)
            if let drawing = revision.drawing {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).drawing")
                if (try? drawing.write(to: url, options: .atomic)) != nil {
                    record["drawing"] = CKAsset(fileURL: url)
                }
            }
            return record
        }
        return nil
    }

    private func decode(_ records: [CKRecord]) {
        let decoder = JSONDecoder()
        var events: [Event] = []
        var revisions: [StoredRevision] = []
        var failures = 0
        for record in records {
            guard let payload = record["payload"] as? Data else { failures += 1; continue }
            switch record.recordType {
            case "Event":
                if let event = try? decoder.decode(Event.self, from: payload) { events.append(event) } else { failures += 1 }
            case "Revision":
                guard let base = try? decoder.decode(StoredRevision.self, from: payload) else { failures += 1; continue }
                var drawing: Data?
                if let asset = record["drawing"] as? CKAsset, let url = asset.fileURL {
                    drawing = try? Data(contentsOf: url)
                }
                revisions.append(StoredRevision(id: base.id, entryID: base.entryID, gameDay: base.gameDay,
                                                parentIDs: base.parentIDs, hlc: base.hlc, deviceID: base.deviceID,
                                                text: base.text, drawing: drawing, card: base.card,
                                                createdAtUTC: base.createdAtUTC))
            default:
                continue
            }
        }
        if failures > 0 { Log.error(.sync, "records_undecodable", [("count", .int(failures))]) }
        // Records that arrived are already in iCloud: never upload them back.
        enqueued.formUnion(events.map { "event-\($0.id.uuid.uuidString)" } + revisions.map { "revision-\($0.id.uuid.uuidString)" })
        UserDefaults.standard.set(Array(enqueued), forKey: Self.enqueuedKey)
        game?.merge(events: events, revisions: revisions)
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
                statusText = "iCloud account changed"
                Log.info(.sync, "account_switched")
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
                    continue // records are immutable; the copy in iCloud is the same record
                case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy:
                    retry.append(.saveRecord(failure.record.recordID))
                default:
                    Log.error(.sync, "record_save_failed", [("code", .int(failure.error.code.rawValue))])
                }
            }
            if !retry.isEmpty { syncEngine.state.add(pendingRecordZoneChanges: retry) }
            Log.info(.sync, "records_sent", [("saved", .int(sent.savedRecords.count)),
                                             ("failed", .int(sent.failedRecordSaves.count))])
            statusText = sent.failedRecordSaves.isEmpty ? "Up to date" : "Will retry"
        case .didFetchChanges:
            statusText = "Up to date"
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
