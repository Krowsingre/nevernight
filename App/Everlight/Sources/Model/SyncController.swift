import CloudKit
import CryptoKit
import EverlightCore
import Foundation
import Observation

/// What the player is told about iCloud (audit NN-07). Local saving and iCloud
/// syncing are always distinguished.
enum SyncStatus: Equatable {
    case off
    case checking
    case upToDate
    case savedOnDevice(pending: Int)
    case syncing
    case waitingForICloud
    case recovering
    case needsAttention(String)
    case paused(String)
    case signedOut

    var text: String {
        switch self {
        case .off: return "Off in this build"
        case .checking: return "Checking iCloud"
        case .upToDate: return "Up to date"
        case .savedOnDevice(let pending):
            return pending == 1 ? "Saved on this device · 1 item to upload" : "Saved on this device · \(pending) items to upload"
        case .syncing: return "Syncing"
        case .waitingForICloud: return "Waiting for iCloud"
        case .recovering: return "Recovering entries"
        case .needsAttention(let reason): return "Needs attention: \(reason)"
        case .paused(let reason): return "Sync paused: \(reason)"
        case .signedOut: return "Sign in to iCloud to sync"
        }
    }
}

/// Whether this device may sync the journal with the signed-in iCloud account.
/// A journal belongs to the first account it synced with; it never uploads
/// into another (SYNC_SPEC §2.1, RG-10).
enum AccountGate: Equatable {
    case proceed(adoptOwner: Bool)
    case paused
    case noAccount

    static func decide(owner: String?, current: String?) -> AccountGate {
        guard let current else { return .noAccount }
        guard let owner else { return .proceed(adoptOwner: true) }
        return owner == current ? .proceed(adoptOwner: false) : .paused
    }
}

/// How to treat CloudKit's "server record changed" for an immutable record
/// (audit NN-08): the same writing is already there, or it differs.
enum ServerCopyCheck: Equatable {
    case sameRecord
    case differs

    static func compare(localHash: String?, serverHash: String?) -> ServerCopyCheck {
        guard let localHash, let serverHash else { return .differs }
        return localHash == serverHash ? .sameRecord : .differs
    }
}

/// Syncs the journal across the player's devices on the same Apple ID with
/// CKSyncEngine (SYNC_SPEC). Events and revisions are immutable records in one
/// private zone, so sync is a union: nothing is ever overwritten or deleted.
@MainActor
@Observable
final class SyncController {
    private(set) var status: SyncStatus = .checking
    /// True until the first fetch finishes, so Welcome can look for an existing
    /// journey before offering a new one (SYNC_SPEC §7.1).
    private(set) var initialCheckDone = false

    var statusText: String { status.text }

    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private weak var game: GameModel?
    @ObservationIgnored private var account: String?
    /// Records iCloud has confirmed it holds, for this account. Anything local
    /// and not in this set is queued again at every launch (RG-10).
    @ObservationIgnored private var confirmed: Set<String> = []
    @ObservationIgnored private let zoneID = CKRecordZone.ID(zoneName: "Journal", ownerName: CKCurrentUserDefaultName)
    @ObservationIgnored private let build = BuildInfo.current
    @ObservationIgnored private let launchID = UUID().uuidString
    @ObservationIgnored private var fetching = false
    @ObservationIgnored private var sending = false
    @ObservationIgnored private var networkWaiting = false
    @ObservationIgnored private var integrityProblems = 0
    @ObservationIgnored private var countedFetchThisLaunch = false

    private static let ownerKey = "EverlightJournalAccountOwner"
    private static let refetchKey = "EverlightSyncNeedsFullRefetch"
    private var confirmedKey: String { "EverlightSyncConfirmed-\(account ?? "none")" }

    // MARK: Starting

    func start(game: GameModel) {
        self.game = game
        guard build.cloudKitEnabled else {
            status = .off
            initialCheckDone = true
            Log.info(.sync, "sync_disabled_in_build")
            return
        }
        status = .checking
        Task { await startForCurrentAccount() }
        Task {
            // Offline or slow: after 15 seconds the player may begin without waiting.
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            if !initialCheckDone {
                initialCheckDone = true
                Log.info(.sync, "initial_check_timed_out")
            }
        }
    }

    private func startForCurrentAccount() async {
        let container = CKContainer(identifier: build.cloudKitContainer)
        let current = try? await container.userRecordID().recordName
        let owner = UserDefaults.standard.string(forKey: Self.ownerKey)
        switch AccountGate.decide(owner: owner, current: current) {
        case .noAccount:
            status = .signedOut
            initialCheckDone = true
            Log.info(.sync, "no_icloud_account")
            return
        case .paused:
            status = .paused("this journal belongs to a different iCloud account")
            initialCheckDone = true
            Log.info(.sync, "sync_paused_other_account")
            return
        case .proceed(let adopt):
            if adopt { UserDefaults.standard.set(current, forKey: Self.ownerKey) }
        }
        account = current
        confirmed = Set(UserDefaults.standard.stringArray(forKey: confirmedKey) ?? [])

        var saved: CKSyncEngine.State.Serialization?
        let refetch = UserDefaults.standard.bool(forKey: Self.refetchKey)
        if refetch, let current {
            game?.store.removeSyncState(account: current)
            Log.info(.sync, "full_refetch_requested")
        } else if let current, let data = game?.store.loadSyncState(account: current) {
            saved = try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
        }
        let configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                       stateSerialization: saved, delegate: self)
        let engine = CKSyncEngine(configuration)
        self.engine = engine
        if saved == nil {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        }
        Log.info(.sync, "sync_started", [("restored_state", .bool(saved != nil))])
        enqueueNewRecords()
        updateStatus()
    }

    /// Forgets the saved position so the next launch downloads the whole
    /// journal again. Used when downloaded records couldn't be saved locally,
    /// and for "Retry" on damaged entries. Records are immutable, so this is safe.
    func requestFullRefetch() {
        UserDefaults.standard.set(true, forKey: Self.refetchKey)
        if let account { game?.store.removeSyncState(account: account) }
        updateStatus()
    }

    // MARK: Uploading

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
        if !fresh.isEmpty {
            engine.state.add(pendingRecordZoneChanges: fresh.map {
                .saveRecord(CKRecord.ID(recordName: $0, zoneID: zoneID))
            })
            Log.info(.sync, "records_enqueued", [("count", .int(fresh.count))])
        }
        updateStatus()
    }

    func fetchNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
        } catch {
            Log.error(.sync, "fetch_failed")
        }
    }

    private func confirm(_ names: [String]) {
        guard !names.isEmpty else { return }
        confirmed.formUnion(names)
        UserDefaults.standard.set(Array(confirmed), forKey: confirmedKey)
    }

    // MARK: Status

    private func updateStatus() {
        guard engine != nil else { return }
        let pending = engine?.state.pendingRecordZoneChanges.count ?? 0
        let problems = game?.syncProblemDays ?? []
        let unreadable = game?.unreadableCount ?? 0
        if integrityProblems > 0 {
            status = .needsAttention("a record in iCloud doesn't match this device")
        } else if unreadable > 0 {
            status = .needsAttention("some writing arrived damaged")
        } else if networkWaiting {
            status = .waitingForICloud
        } else if fetching || sending {
            status = .syncing
        } else if UserDefaults.standard.bool(forKey: Self.refetchKey) {
            status = .recovering
        } else if !problems.isEmpty {
            status = .recovering
        } else if pending > 0 {
            status = .savedOnDevice(pending: pending)
        } else {
            status = .upToDate
        }
    }

    // MARK: Records

    private static let encoder = JSONEncoder()

    static func documentData(_ revision: StoredRevision) -> Data? { try? encoder.encode(revision.blocks) }

    private func record(for id: CKRecord.ID) -> CKRecord? {
        guard let game else { return nil }
        let name = id.recordName
        if name.hasPrefix("event-"), let event = game.journal.events.first(where: { "event-\($0.id.uuid.uuidString)" == name }) {
            let record = CKRecord(recordType: "Event", recordID: id)
            record["payload"] = try? Self.encoder.encode(event)
            record["playthroughID"] = event.playthroughID.uuid.uuidString
            return record
        }
        if name.hasPrefix("revision-"),
           let revision = game.journal.revisions.first(where: { "revision-\($0.id.uuid.uuidString)" == name }) {
            // Metadata in the record; the writing itself (which can include large
            // handwriting) in a document asset with its SHA-256 (SYNC_SPEC §2).
            let record = CKRecord(recordType: "EntryRevision", recordID: id)
            record["payload"] = try? Self.encoder.encode(revision.withBlocks([]))
            guard let document = Self.documentData(revision) else { return nil }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).document")
            guard (try? document.write(to: url, options: .atomic)) != nil else { return nil }
            record["document"] = CKAsset(fileURL: url)
            record["documentHash"] = Self.hash(document)
            return record
        }
        return nil
    }

    /// The hash of the local copy of a record, for comparing with iCloud's.
    private func localHash(for name: String) -> String? {
        guard let game else { return nil }
        if name.hasPrefix("revision-"),
           let revision = game.journal.revisions.first(where: { "revision-\($0.id.uuid.uuidString)" == name }),
           let document = Self.documentData(revision) {
            return Self.hash(document)
        }
        if name.hasPrefix("event-"), let event = game.journal.events.first(where: { "event-\($0.id.uuid.uuidString)" == name }),
           let data = try? Self.encoder.encode(event) {
            return Self.hash(data)
        }
        return nil
    }

    private func serverHash(_ record: CKRecord) -> String? {
        if record.recordType == "EntryRevision" { return record["documentHash"] as? String }
        guard let payload = record["payload"] as? Data,
              let event = try? JSONDecoder().decode(Event.self, from: payload),
              let data = try? Self.encoder.encode(event) else { return nil }
        return Self.hash(data)
    }

    /// Received → validated → persisted → confirmed. Records are confirmed only
    /// after the journal holds them on disk (NN-09).
    private func receive(_ records: [CKRecord]) {
        let decoder = JSONDecoder()
        var events: [Event] = []
        var revisions: [StoredRevision] = []
        var failures = 0
        var damaged: [(revision: RevisionID, entry: EntryID)] = []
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
                    damaged.append((base.id, base.entryID))
                    continue
                }
                revisions.append(base.withBlocks(blocks))
            default:
                continue
            }
        }
        if failures > 0 { Log.error(.sync, "records_undecodable", [("count", .int(failures))]) }
        game?.markUnreadable(damaged)
        guard let game else { return }
        if game.merge(events: events, revisions: revisions) {
            // Records that arrived are already in iCloud: never upload them back.
            confirm(events.map { "event-\($0.id.uuid.uuidString)" } + revisions.map { "revision-\($0.id.uuid.uuidString)" })
        } else {
            // Not saved here: download everything again next launch rather than
            // move past records this device doesn't hold.
            Log.error(.sync, "received_records_not_persisted", [("count", .int(events.count + revisions.count))])
            requestFullRefetch()
        }
        updateStatus()
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

extension SyncController: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            // While a full refetch is pending, the old position is never saved.
            guard !UserDefaults.standard.bool(forKey: Self.refetchKey), let account,
                  let data = try? JSONEncoder().encode(update.stateSerialization) else { break }
            try? game?.store.saveSyncState(data, account: account)
        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                Log.info(.sync, "account_signed_in")
            case .signOut:
                status = .signedOut
                Log.info(.sync, "account_signed_out")
            case .switchAccounts:
                // Never upload one account's journal into another. Sync stops; the
                // journal stays on this device. It resumes if the owner signs back in.
                self.engine = nil
                game?.resetAvailabilityTracking()
                status = .paused("a different iCloud account signed in")
                Log.info(.sync, "account_switched_sync_paused")
            @unknown default:
                break
            }
        case .fetchedRecordZoneChanges(let changes):
            receive(changes.modifications.map(\.record))
        case .sentRecordZoneChanges(let sent):
            var retry: [CKSyncEngine.PendingRecordZoneChange] = []
            var offline = false
            for failure in sent.failedRecordSaves {
                let name = failure.record.recordID.recordName
                switch failure.error.code {
                case .zoneNotFound:
                    syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                    retry.append(.saveRecord(failure.record.recordID))
                case .serverRecordChanged:
                    // Records are immutable: iCloud should hold the same writing.
                    // Check before treating it as uploaded (NN-08).
                    let server = failure.error.serverRecord.flatMap(serverHash)
                    if ServerCopyCheck.compare(localHash: localHash(for: name), serverHash: server) == .sameRecord {
                        confirm([name])
                    } else {
                        integrityProblems += 1
                        Log.error(.sync, "server_copy_differs")
                    }
                case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy:
                    offline = true
                    retry.append(.saveRecord(failure.record.recordID))
                default:
                    integrityProblems += 1
                    Log.error(.sync, "record_save_failed", [("code", .int(failure.error.code.rawValue))])
                }
            }
            if !retry.isEmpty { syncEngine.state.add(pendingRecordZoneChanges: retry) }
            confirm(sent.savedRecords.map(\.recordID.recordName))
            networkWaiting = offline
            Log.info(.sync, "records_sent", [("saved", .int(sent.savedRecords.count)),
                                             ("failed", .int(sent.failedRecordSaves.count))])
        case .willFetchChanges:
            fetching = true
        case .didFetchChanges:
            fetching = false
            networkWaiting = false
            initialCheckDone = true
            if syncEngine.state.pendingRecordZoneChanges.isEmpty, !countedFetchThisLaunch {
                countedFetchThisLaunch = true
                // Counted per absent revision for the "missing writing" rule (SYNC_SPEC §4.1).
                game?.noteFullFetchCompleted(launchID: launchID)
            }
            if UserDefaults.standard.bool(forKey: Self.refetchKey) {
                UserDefaults.standard.set(false, forKey: Self.refetchKey)
                Log.info(.sync, "full_refetch_completed")
            }
        case .willSendChanges:
            sending = true
        case .didSendChanges:
            sending = false
        default:
            break
        }
        updateStatus()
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
