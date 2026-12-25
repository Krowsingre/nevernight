# Offline Synchronization and Conflict Resolution

Status: revision 2, December 24, 2026. This is the explicit specification the audit asked for. It replaces revision 1's claim that "an append-only log merges cleanly". Identities, fields and event types are defined in STATE_MODEL.md.

## 1. Acceptance requirement

> **Given the same set of events and revisions, every device computes the same game state, whatever order they arrived in, and no revision of the player's writing is ever lost.**

Three properties guarantee this:

1. **Records are immutable** and identified by UUIDs. Events and revisions are created once and never edited, so there are no write-write conflicts on them, and a duplicate delivery is the same record twice.
2. **State is a pure function of the set** of events and revisions. Each time the local set changes, the engine sorts all events into one total order and replays them from the beginning. A full year is at most a few thousand events, so this takes milliseconds.
3. **Conflicts are resolved by fixed rules over that total order** (§5), never by which record happened to arrive last.

## 2. Technology (T3)

- **Local store:** SwiftData, local only. This is the source the app reads from, so the app works fully offline.
- **Sync:** CloudKit's `CKSyncEngine` against the user's **private database**, in one custom zone per playthrough.

**Why not SwiftData's automatic CloudKit mirroring:** it hides per-record upload state, account changes and server errors. The app needs those to tell "saved on this device" apart from "in iCloud" (§7), and to handle quota and account events explicitly. `CKSyncEngine` reports each of these.

**CloudKit record types:**

| Type | Fields | Notes |
| --- | --- | --- |
| `Playthrough` | id, startLocalDate, startTimeZone, startedAtUTC | |
| `Event` | the common fields from STATE_MODEL.md §3.1, plus payload (JSON, versioned) | record name = eventID |
| `EntryRevision` | the fields from STATE_MODEL.md §5.1; `document` as a CKAsset | record name = revisionID |

`CardAssignment` and `JournalEntry` are carried by events (`assignmentCreated`, `cardSelected`) and by deterministic IDs, so they need no mutable CloudKit record. Drafts never leave the device (T5).

**Schema evolution:** a production CloudKit schema can only grow. Types and fields are frozen in Phase 1, exercised only in the CloudKit **development** environment during Phases 2 to 4, and deployed to **production** only after review. New fields are always optional, and event payloads carry their own version number.

## 3. Ordering

Each event carries a **hybrid logical clock** stamp `(wallMillis, counter, deviceID)`:

- When a device creates an event: `wallMillis = max(local clock, last hlc.wallMillis)`. `counter` increases if `wallMillis` didn't change, otherwise it resets to 0.
- When a device receives events, it advances its clock past the largest stamp it received.

The **total order** is `(wallMillis, counter, deviceID, eventID)`. This order is identical on every device. Unlike raw timestamps, it respects cause and effect: an event created after seeing another always sorts after it.

A device with a badly wrong clock can sort its events strangely. That only changes how a rare conflict is broken, never whether writing is kept. Large clock gaps are logged and shown in Diagnostics.

## 4. Deriving state

```
events = all Event records for the playthrough, deduplicated by eventID
sort events by total order
state = initial
for e in events: state = apply(state, e)     // apply() enforces every rule in §5
```

`apply` is deterministic and has no other inputs: no "now", no device identity beyond the event's own fields, and no network state. "Today" (`gameDayNow`) is applied only afterward, to place the derived state on the calendar.

**Partial sync:**

- An event can refer to a revision that hasn't downloaded yet. The event still counts for game progress, and the entry shows "Waiting for iCloud" with the card. It is never shown as empty or missing.
- A revision can arrive before its completion event. It is stored and displayed, and the day becomes completed once the event arrives.
- A `cardSelected` event can arrive before its `assignmentCreated`. Both are idempotent, and the assignment is rebuilt from whichever arrives.

## 5. Conflict rules

### 5.1 The same day completed on two devices

The iPhone and iPad, both offline, each complete Day 42.

| Question | Rule |
| --- | --- |
| Does Day 42 count once or twice? | Once. A day is either completed or not. |
| Which completion decides origin and eligibility? | The earliest `entryCompleted` in the total order. |
| Which entry is shown? | Both revisions are kept as two heads of the same `EntryID` (the ID is deterministic, so both devices made the same entry). The earliest head is shown with the two-versions banner until the player chooses (STATE_MODEL.md §5.2). |
| Which card belongs to Day 42? | The card of the displayed revision. Each revision keeps its own content snapshot, so each version always shows beside the card it was written for. |
| Which card leaves the deck? | Every card that was selected and completed leaves the deck. This rule is a set union, so it is monotonic and order-independent. The content validator requires enough spare cards to absorb this (§6). |
| Which completion counts for the streak? | The earliest one decides whether the day was on time. The streak and play counter count each real date once, however many devices completed something on it. |

### 5.2 Assignments created offline on two devices

With unique-per-day prompts (the D1 test policy), offers depend only on content, so both devices offer the same prompts.

With decks and the lead deck, the offer depends on cards already used. Two devices may compute different offers for the same day if they have not seen each other's selections:

- The canonical assignment is the earliest `assignmentCreated` for that day in total order.
- Any later assignment for the same game day is superseded. If the player already completed an entry against the superseded assignment, that entry's revision is kept and stays paired with its own snapshot. It appears as a second version (§5.1), so no writing and no prompt context is lost.
- Leads: whichever lead card frames the displayed revision is the lead's card, and both cards leave the lead deck. The lead's piece of history is the same whichever card framed it.

### 5.3 Concurrent Rewind Time

Five rewinds have been used. Both devices, offline, each use the sixth.

The engine accepts a `rewindRequested` event, at its position in total order, only if all of these hold:

1. fewer than 6 rewinds are already accepted,
2. the year has not concluded at that point (D9 test policy), and
3. at least one day before the current game day is missed **in the canonical state at that point**.

If accepted, `firstMissed` and `shift` are **recalculated from the canonical state**, not taken from the numbers the device displayed. An event that is not accepted is **superseded**: it does not use up a rewind, and it changes nothing.

**Result in the audit's example:** the first rewind in total order is accepted, and the game day becomes the canonical first missed day, so every earlier day is completed. The second event then finds zero missed days and is superseded. Only six rewinds are ever counted.

**Writing done against the losing timeline:** completions are never discarded. They are reclassified against the canonical timeline:

- earlier than the canonical game day at that moment: a make-up
- equal to it: on time
- later than it (for example, the losing iPad had moved to Day 51 while the canonical day is 45): the writing is kept, the day counts as completed, and when that day comes up it is offered as a keep-or-rewrite replay

The device whose rewind was superseded shows one message: "Your rewind on this iPad was combined with one made on your iPhone. You are on Day 45. One rewind was used."

### 5.4 Two playthroughs started independently

Before the first `playthroughStarted`, the app waits for the first iCloud check: "Checking iCloud for your journal…". The wait has a timeout, and the player can always start offline. If an existing playthrough is found, the app opens it.

If two playthroughs still get created (D18 test policy):

- the earliest `playthroughStarted` in total order stays active
- the other is marked archived. Its entries stay readable in "Other journeys", and nothing is deleted
- the player is told once and can switch which journey is active. Switching is itself an event, so every device agrees

### 5.5 Concurrent edits of an entry

Two devices edit the same completed entry offline, for example with typing on one and handwriting on the other. This creates two child revisions of one parent, so there are two heads (§5.1). The two are never merged automatically. The player chooses which to show, and both stay available. A later "combine" feature could be added without changing storage.

### 5.6 Delayed sync across Day 366

Eligibility uses the canonical game day **at the event's own position**, which comes from its recorded local date, not from when it arrived. So:

- An entry completed offline on Day 365 and synced on Day 370 is eligible.
- An entry made up on Day 370 is never eligible, whenever it syncs.
- Eligible counts can only grow, so a late arrival can only upgrade the ending (D23).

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

When D1 is decks, the content validator simulates every season under these cases:

- every card selected on time
- the maximum number of conflict double-consumptions
- every unlocking event missed
- make-ups taken from their own season

It refuses any pack in which a day could be left with no eligible card, or with fewer cards than the selection policy requires (D3).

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

CloudKit integration tests run against the development environment in Phase 3.
