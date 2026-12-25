# Offline Synchronization and Conflict Resolution

Status: revision 3, December 24, 2026 (amended after audit 2; see AMENDMENTS_R3.md). This is the explicit specification the audit asked for. It replaces revision 1's claim that "an append-only log merges cleanly". Identities, fields and event types are defined in STATE_MODEL.md.

## 1. Acceptance requirement

> **Given the same set of events and revisions, every device computes the same game state, whatever order they arrived in, and no revision of the player's writing is ever lost.**

Three properties guarantee this:

1. **Records are immutable** and identified by UUIDs. Events and revisions are created once and never edited, so there are no write-write conflicts on them, and a duplicate delivery is the same record twice.
2. **State is a pure function of the set** of events and revisions. Each time the local set changes, the engine sorts all events into one total order and replays them from the beginning. A full year is at most a few thousand events, so this takes milliseconds.
3. **Conflicts are resolved by fixed rules over that total order** (§5), never by which record happened to arrive last.

## 2. Technology (T3)

- **Local store:** SwiftData, local only. This is the source the app reads from, so the app works fully offline.
- **Sync:** CloudKit's `CKSyncEngine` against the user's **private database**. There is one custom zone per playthrough, plus one `Account` zone for account-level records (§5.4).

**Why not SwiftData's automatic CloudKit mirroring:** it hides per-record upload state, account changes and server errors. The app needs those to tell "saved on this device" apart from "in iCloud" (§7), and to handle quota and account events explicitly. `CKSyncEngine` reports each of these.

**CloudKit record types:**

| Type | Fields | Notes |
| --- | --- | --- |
| `Playthrough` | id, startLocalDate, startTimeZone, startedAtUTC, and the pinned parameters (STATE_MODEL §2.1): randomSeed, assignmentAlgorithmVersion, rulesVersion, contentPackID, contentPackVersion, calendarVersion | playthrough zone; written once |
| `Event` | the common fields from STATE_MODEL.md §3.1, plus payload (JSON, versioned) | playthrough zone; record name = eventID |
| `EntryRevision` | the fields from STATE_MODEL.md §5.1; `document` as a CKAsset; `documentHash` (SHA-256 of the asset) | playthrough zone; record name = revisionID |
| `AccountEvent` | eventID, deviceID, hlc, occurredAtUTC, type, payload | `Account` zone (§5.4) |

`CardAssignment` and `JournalEntry` are carried by events (`assignmentCreated`, `cardSelected`) and by deterministic IDs, so they need no mutable CloudKit record. Drafts never leave the device (D26).

**Schema evolution:** a production CloudKit schema can only grow. New fields are always optional, and event payloads carry their own version number. The schema goes through these stages (plan §2.5):

| Stage | Status |
| --- | --- |
| Phase 1 | **Candidate** schema, with stable identity contracts. Written as a versioned schema file in the repository. |
| Phase 2 | Validated against real journal documents, including handwriting |
| Phase 3 | Validated against real sync, interruption and recovery, through the staging container |
| Release approval | Deployed to the release container's production environment, then versioned |

### 2.1 CKSyncEngine state and durable uploads

`CKSyncEngine` keeps no state on its own between launches. The app must save it.

- **Engine state.** Every `CKSyncEngine.Event.stateUpdate` carries a `CKSyncEngine.State.Serialization`. The app writes it to the local store in the same transaction as any related local changes. It is keyed by the CloudKit **user record ID**, so each iCloud account has its own sync state. At launch, the engine is created with the saved serialization for the current account, or with none for a new account.
- **Durable outbox.** Saving a new event or revision locally also writes an `Outbox` row (record ID, zone, enqueuedAt) **in the same local transaction**. Both exist or neither does. A row is deleted only when `sentRecordZoneChanges` reports that record as saved.
- **Startup reconciliation.** Before the first sync of each launch, the app compares the outbox with the engine's pending changes and re-adds any record that the engine has lost. This fixes the audit's sequence, where the entry was saved, the app terminated before the upload was registered, and the app restarted: the outbox row survived the termination, so the record is queued again.
- **Already-saved records.** Events and revisions are immutable, so a "record already exists" or "server record changed" error for one of them means it was uploaded earlier. If the server copy's hash matches, the outbox row is marked done. If it differs, the app logs an integrity error, keeps both locally, and shows Diagnostics.
- **Change tokens.** When the server reports an expired token, or a zone was deleted or reset, the engine refetches the zone from the start. Local records not on the server are queued again from the outbox. If the zone was deleted by the user (for example, iCloud data was erased), the account-reset flow applies (§7.2). Local data is never deleted because of a server-side reset.
- **Account changes.** On `accountChange`, the app saves the old account's state under its user record ID, stops syncing, and follows §7.2. It never uploads one account's records into another account's database.

## 3. Ordering

Each event carries a **hybrid logical clock** stamp `(wallMillis, counter, deviceID)`:

- When a device creates an event: `wallMillis = max(local clock, last hlc.wallMillis)`. `counter` increases if `wallMillis` didn't change, otherwise it resets to 0.
- When a device receives events, it advances its clock past the largest stamp it received.

The **total order** is `(wallMillis, counter, deviceID, eventID)`. This order is identical on every device. Unlike raw timestamps, it respects cause and effect: an event created after seeing another always sorts after it.

**What the order is for.** It only breaks ties deterministically: which concurrent rewind is canonical, and which head is shown first in a conflict. Game days, on-time status and ending eligibility come from recorded local dates and the rewind chain (STATE_MODEL §2.3, §3.3), never from the HLC.

### 3.1 Persistence and recovery

- **Persisted high-water mark.** The highest HLC stamp the device has created or received is saved in the local store **in the same transaction** as each event write, and each received batch.
- **At launch,** before any new event can be created, the clock starts at `max(saved high-water mark, highest stamp among all locally stored events)`. This also covers a rebuilt or restored local database: the stamps in its events are enough to recover the mark.
- **Device clock moves backward** (a manual change, a restore): `wallMillis` never decreases. The clock keeps the saved mark and advances the counter, so the next event still sorts after everything the device has seen.
- **Device clock moves forward:** new stamps follow the new time. Nothing breaks, but the jump is logged.
- **Received event dated in the future** (more than 24 hours ahead of the local clock): it is stored and ordered normally, because determinism requires that every device order the same events the same way. The local clock advances past it, so causality holds. The event is flagged in Diagnostics as clock skew. It cannot distort gameplay, because the HLC never decides a game day.
- **Every new local event** sorts after every event the device has stored, which includes everything it causally depends on. A test checks this property across simulated terminations, restores and clock changes.

## 4. Deriving state

```
events = all Event records for the playthrough, deduplicated by eventID
sort events by total order
state = initial
for e in events: state = apply(state, e)     // apply() enforces every rule in §5
```

`apply` is deterministic and has no other inputs: no "now", no device identity beyond the event's own fields, and no network state. "Today" (`gameDayNow`) is applied only afterward, to place the derived state on the calendar.

**Partial sync:**

- An event can refer to a revision that hasn't downloaded yet. Its writing availability is then `waiting` (§4.1).
- A revision can arrive before its completion event. It is stored and displayed, and the day becomes completed once the event arrives.
- A `cardSelected` event can arrive before its `assignmentCreated`. Both are idempotent, and the assignment is rebuilt from whichever arrives.
- An event whose known rewind chain hasn't arrived yet is **unverified**. It is stored but not counted for ending inputs until its chain is present (STATE_MODEL §6.5).

### 4.1 Writing availability

For every completed day, the app tracks separately whether the completion is recorded and whether the writing behind it is available:

| State | Meaning | Shown to the player |
| --- | --- | --- |
| `available` | the revision is stored locally and its document decodes and validates | the entry |
| `waiting` | the revision is referenced but not yet downloaded, while sync still has work to do | "Waiting for iCloud", with the card |
| `missing` | sync has finished a full fetch with nothing pending, three times on separate launches, and the revision is still absent | "This entry hasn't arrived. Open the app on your other device so it can upload it." Diagnostics lists the revision ID |
| `unreadable` | the revision is present but its document fails to decode or validate, or its hash doesn't match | "This entry couldn't be opened." The raw data is kept untouched for recovery, and Diagnostics records the error |

Missing writing is never described as "waiting" indefinitely.

The completion still counts for the day in every state. That is the stated rule, and the writing may exist on another device. But **an ending is revealed only when the writing it depends on is `available`** (STATE_MODEL §6.5, D25). Restoration pieces whose lead writing is `missing` or `unreadable` are shown with a notice, not as normal pieces.

## 5. Conflict rules

### 5.1 The same day completed on two devices

The iPhone and iPad, both offline, each complete Day 42.

| Question | Rule |
| --- | --- |
| Does Day 42 count once or twice? | Once. A day is either completed or not. |
| Which completion decides origin and eligibility? | Origin: the `recordedOrigin` of the earliest completion in total order. Eligibility: the day is eligible if any completion recorded it as eligible (STATE_MODEL §3.3, §4). |
| Which entry is shown? | Both revisions are kept as two heads of the same `EntryID` (the ID is deterministic, so both devices made the same entry). The earliest head is shown with the two-versions banner until the player chooses (STATE_MODEL.md §5.2). |
| Which card belongs to Day 42? | The card of the displayed revision. Each revision keeps its own content snapshot, so each version always shows beside the card it was written for. |
| Which card leaves the deck? | No deck state depends on selections. Lead cards come from the playthrough's fixed permutation, and unique-per-day offers come from content (STATE_MODEL §5.3). Two devices completing the same lead use the same card, and the three unused lead cards stay unused. |
| Which completion counts for the streak? | Each action's own recorded `participationCredit` (STATE_MODEL §6.1). The streak and play counter count each real date once, however many devices did something on it. |

### 5.2 Assignments created offline on two devices

Offers are a pure function of the pinned playthrough parameters, the game day and the content (STATE_MODEL §5.3), so **two devices always compute the same offer, offline or not**:

- **Unique per day:** the day's prompts.
- **Lead days:** lead *k* gets the card at position *k* of the playthrough's 15-card permutation. Exactly 12 cards are ever used, and three stay unused.
- **Seasonal decks** (if D1 chooses them): the same rule is required. D3 records what this means for "draw three, keep one".

Both devices therefore create identical `assignmentCreated` events, with the same deterministic `AssignmentID`. The only thing that can differ is the player's **selection**, on days that offer a choice. If two devices select differently and both complete, each revision keeps its own snapshot and the two appear as a version conflict (§5.1). No prompt context is lost, and no deck is consumed differently.

### 5.3 Concurrent Rewind Time

Five rewinds have been used. Both devices, offline, each use the sixth.

Rewinds follow the chain rules in STATE_MODEL §6.2:

- **Confirmed rewinds are binding.** A canonical rewind applies exactly the shift and destination the player confirmed. Nothing that arrives later, such as a completion that would have shown no missed days, cancels or recalculates it.
- **Concurrency comes from causality, not from game state.** Two rewinds are concurrent when they share a `parentRewindID`, meaning their devices knew the same rewind history. It doesn't matter what day each was made on or where each would go.
- **In each concurrent group,** the earliest in total order is canonical. The others are merged: they apply no shift, and they **use no extra rewind**. A device can only confirm a rewind at depth 6 or less, so no ordering ever produces more than 6 uses.

**The audit's cases:**

| Case | Result |
| --- | --- |
| Five used; both devices use the sixth offline | Both have parent = rewind 5, so they form one group. One is canonical, the other merged. Total uses: 6. |
| Two left; iPhone rewinds Monday, iPad rewinds Wednesday, neither aware of the other | Same parent, so one group: one use, not two. |
| A device rewinds, syncs, then later rewinds again | The second rewind's parent is the first, so it is a legitimate later rewind. |
| Revision 2 counterexample: a late completion would have shown no missed days | The rewind stays, with its confirmed shift. The calendar doesn't move, and the late-arriving day becomes a replay day (RG-1). |

**Reconciliation shown to the player.** A confirmed action is never silently replaced. When a device learns that its own rewind was merged, it shows the actual outcome once, with numbers:

> "Your rewind on this iPad was combined with one made earlier on your iPhone. You confirmed going back to Day 51. The rewind that applies took you back to Day 45, so your year now ends on [date]. One rewind was used in total; you have 1 left. All your entries are kept."

The notice stays in the Calendar screen's history.

**Writing done on a merged device:**

- every completion keeps the origin, eligibility and participation credit recorded when it happened (STATE_MODEL §3.3)
- days that the canonical calendar now puts in the future become pending replays
- no writing is discarded

From the merge onward, the device follows the canonical calendar.

### 5.4 Two playthroughs started independently

Before the first `playthroughStarted`, the app waits for the first iCloud check: "Checking iCloud for your journal…". The wait has a timeout, and the player can always start offline. If an existing playthrough is found, the app opens it.

If two playthroughs still get created (D18 test policy):

- each playthrough lives in its own zone. Archived journeys are found by listing the playthrough zones in the private database
- **which journey is active** is an account-level choice, stored as `AccountEvent` records of type `activeJourneySelected` (payload: playthroughID) in the `Account` zone. That zone belongs to no playthrough, so the choice never depends on any one journey's records
- **the active journey** is the one named by the latest `activeJourneySelected` in total order. If there is none yet, it is the playthrough with the earliest `playthroughStarted` in total order
- **concurrent selections** on two offline devices resolve by total order. Each selection is an immutable event, so all devices agree after sync. The device whose choice was overridden shows a notice
- **offline:** a selection is saved locally and through the outbox (§2.1) like any other record
- **account separation:** the `Account` zone is per iCloud account, like everything else (§2.1, §7.2)
- the other journey's entries stay readable in "Other journeys", and nothing is deleted

### 5.5 Concurrent edits of an entry

Two devices edit the same completed entry offline, for example with typing on one and handwriting on the other. This creates two child revisions of one parent, so there are two heads (§5.1). The two are never merged automatically. The player chooses which to show, and both stay available. A later "combine" feature could be added without changing storage.

### 5.6 Delayed sync across Day 366

Eligibility is a fact recorded by the device when the player finishes the entry (STATE_MODEL §3.3). It doesn't depend on when the entry arrives, or on anything that arrives later. So:

- An entry completed offline on Day 365 and synced on Day 370 is eligible.
- An entry made up on Day 370 is never eligible, whenever it syncs.
- The set of ending-eligible days only gains members as events arrive, in any order (STATE_MODEL §6.5). This is a property of the inputs, demonstrated by tests RG-1, RG-6 and RG-7. Whether an already revealed ending may then change is decision D23.

**Known limit:** eligibility trusts the device clock. Someone changing their device date could game it. This is a single-player journal with no leaderboard, so the plan does not try to prevent it. It is listed so the decision is visible.

### 5.7 Duplicate, out-of-order and missing records

| Case | Handling |
| --- | --- |
| Duplicate event delivery | Same record name, so deduplicated |
| Events in reverse order | Sorted by total order before replay |
| Event refers to a missing record | Placeholder state, re-derived when the record arrives (§4) |
| Record deleted on the server (for example, the user erased iCloud data) | Local data is kept. The account-reset flow applies (§7.2) |
| Event from a newer app version with an unknown type or payload version | Stored but not applied. The app shows "Update the app to see your latest progress" and does not finalize an ending |

## 6. Deck safety

Offers never depend on selections (§5.2), so concurrent devices can't drain a deck.

- **Lead deck:** the validator requires exactly 15 lead cards. The permutation uses 12, by construction.
- **Seasonal decks,** if D1 and D3 choose them: the validator checks, for every season, that the chosen offer rule gives every day in the season at least as many eligible cards as the selection policy needs, including when every unlocking event was missed and when days are made up.

It refuses any pack that fails.

## 7. iCloud conditions

### 7.1 Status shown to the player

| Status | When | Shown |
| --- | --- | --- |
| Saved on this device | the local save succeeded | always, right after Finish |
| Waiting for iCloud | uploads are pending, or sync hasn't run since the last change | small cloud badge |
| In iCloud | `CKSyncEngine` confirmed the upload of every record for this entry | small check badge |
| Sync issue | a retryable error persists | banner with details in Diagnostics |
| iCloud storage full | quota exceeded | banner; all data stays on the device |
| iCloud unavailable | no account, iCloud Drive off, or the app is not allowed to use iCloud | banner; the app works locally |
| Two versions | a conflict needs the player's choice | entry banner |

"In iCloud" means only that the upload was confirmed. The app never claims another device has received anything.

### 7.2 Account conditions

| Condition | Behaviour |
| --- | --- |
| No account at first launch | Play locally; upload everything when an account appears |
| Signed out later | Keep all local data and stop syncing |
| Different account signs in | Local data from the previous account is kept separately and **not** uploaded into the new account. The player is told. Merging accounts is out of scope |
| Slow first sync on a new device | "Bringing your journal from iCloud…" with progress. The player can read what has arrived, but cannot start a new playthrough until the first fetch finishes or the player chooses to start offline (§5.4) |
| Failed upload | `CKSyncEngine` retries; the status stays "Waiting for iCloud" |
| Incomplete download | Placeholder states (§4) |
| Different app versions on two devices | §5.7 |

## 8. Tests

The deterministic sync tests run in the rules engine, with no network:

- the same set of events in every permutation (or in random permutations for large sets) produces identical state
- every case in §5 and §5.7, and every Synchronization case in the audit, Part XI

Permutation tests only prove that every device reaches the same state. A deterministic engine can reach the same wrong state everywhere. So each case also asserts the **expected gameplay outcome**: game days, origins, eligibility, uses, cards and the displayed revision. The regression tests RG-1 to RG-17 in AMENDMENTS_R3.md are part of this suite.

CloudKit integration testing is described in plan §2.5: development-signed CI builds against the development environment, and TestFlight builds against the staging container.
