# Game State and Journal Revision Model

Status: revision 3, December 24, 2026 (amended after audit 2; see AMENDMENTS_R3.md). This is the "revised game-state and journal revision model" the audit asked for. It is written for review, and nothing in it is implemented yet.

**Guiding principle:** the player's journal is an independently preserved body of original writing. Game progress is calculated around it and never owns it. No rule, rewind, conflict or content update ever deletes or overwrites a revision of the player's writing.

Decision IDs (D…, A…, T…) refer to DECISIONS.md.

---

## 1. Identities

| Identity | Form | Created | Notes |
| --- | --- | --- | --- |
| `PlaythroughID` | UUID | when a playthrough starts | one active playthrough per Apple ID (D18) |
| `DeviceID` | random UUID | first launch on an install | an **installation** identity: generated randomly, never derived from hardware identifiers or serial numbers, and never shown to the player. The app generates and stores it locally, and it travels in synced event metadata (including the HLC stamp) as an opaque value. A reinstall gets a new one. |
| `EventID` | UUID | each event | also the CloudKit record name, which makes duplicate delivery harmless |
| `EntryID` | UUID v5 of (`PlaythroughID`, entry key) | derived | deterministic: two devices writing the same day create the **same** entry identity |
| `RevisionID` | UUID | each committed revision | immutable |
| `AssignmentID` | UUID v5 of (`PlaythroughID`, game day, assignment kind) | derived | deterministic per day |
| `ContentItemID` | stable string, such as `prompt.spring.0104` | by the author's content pack | never reused for different content |
| `ContentRevision` | integer per item | each time an item's wording or art changes | old revisions are kept (§7) |

An **entry key** is `day:<n>` for game day *n*, or `restoration` for the final restoration entry (A2).

---

## 2. Time

### 2.1 Stored per playthrough

- `startLocalDate`: the calendar date of Day 1, such as 2027-01-03. It is stored as a date, not an instant, so it is never reinterpreted in another time zone.
- `startTimeZone`: the time zone identifier at the start, kept for diagnostics and for D13 options.
- `startedAtUTC`.
- **Pinned playthrough parameters,** fixed for the life of the playthrough and carried in `playthroughStarted` (§3.2):

  | Field | Purpose |
  | --- | --- |
  | `randomSeed` | 128 random bits from the system's secure random generator; every random choice in the playthrough derives from it |
  | `assignmentAlgorithmVersion` | which version of the deterministic selection algorithm this playthrough uses |
  | `rulesVersion` | which version of `RulesConfig` this playthrough follows |
  | `contentPackID`, `contentPackVersion` | the content the playthrough started with |
  | `calendarVersion` | which fictional calendar definition (month names and lengths) the playthrough uses |

  An app update never changes these for an existing playthrough. Every past version of the selection algorithm and calendar stays in the app, selected by version. A rules or content change reaches an existing playthrough only through an explicit, tested migration.

### 2.2 Stored per event

`occurredAtUTC`, `recordedLocalDate` (the device's calendar date at that moment), `recordedTimeZone`, and a hybrid logical clock stamp (SYNC_SPEC.md §3).

A recorded local date is never recalculated later in a different time zone.

### 2.3 Calculated

All date arithmetic uses Gregorian calendar dates, not 24-hour intervals, so daylight-saving changes and leap days do not shift anything.

```
realDayIndex(date) = daysBetween(startLocalDate, date) + 1
gameDay(at event e) = realDayIndex(e.recordedLocalDate) − rewindOffset(before e)
rewindOffset(before e) = sum of confirmed shifts of the canonical rewinds ordered before e (§6.2)
gameDayNow = realDayIndex(today in the device's current time zone) − rewindOffset(all canonical rewinds)
```

The canonical rewinds depend **only on rewind events**, never on completions (§6.2). A late-arriving completion therefore never moves the calendar.

**Two kinds of time, kept separate:**

- **Gameplay chronology** (which game day something happened on, whether it was on time, whether it counts for the ending) comes from recorded local dates and the rewind chain. The device records these facts when the action happens (§3.3).
- **Logical order** (the HLC total order in SYNC_SPEC §3) is used only to break ties deterministically: which concurrent rewind is canonical, and which head is shown first. It never decides a game day.

"Today" uses the device's current time zone, the literal requirement (test policy for D13). The travel-forgiveness option of D13, if approved, would be added here as a rule that a forward date jump coinciding with a time zone change creates no missed day.

**Year concluded:** `gameDayNow > 366`. Game days only run from 1 to 366. The year can end later in real time only because of rewinds.

**Seasons** follow the fictional calendar (A3, A4). Missing a day never delays them, because the world calendar keeps moving. Only Rewind Time shifts the game calendar relative to the real one. A 366-day fictional year also drifts by one day against a 365-day real year. So the requirements line about real seasons is corrected to say exactly this.

---

## 3. Events

Everything that changes game progress is an immutable event. State is **never stored**. It is recalculated from the full set of events every time the set changes (SYNC_SPEC.md §4).

### 3.1 Common fields

```text
eventID              UUID, also the CloudKit record name
playthroughID
deviceID
deviceSequence       increases by 1 for each event a device creates
hlc                  hybrid logical clock stamp: (wallMillis, counter, deviceID)
knownRewindID        the latest rewind this device knew of when it created the event, or none
                     (the timeline the event was made on; used by §6.2 and §3.3)
eventType
targetGameDay        the day the event is about, if any
recordedGameDay      the device's gameDayNow, on the timeline it knew, when it created the event
occurredAtUTC
recordedLocalDate
recordedTimeZone
contentPackID, contentPackVersion
relatedIDs           entryID, revisionID, assignmentID, as relevant
rulesVersion         version of the RulesConfig the device was running
```

### 3.2 Event types

| Type | Meaning | Key payload |
| --- | --- | --- |
| `playthroughStarted` | Day 1 begins | startLocalDate, startTimeZone, and every pinned parameter in §2.1 |
| `assignmentCreated` | the prompts offered for a day | assignmentID, kind (daily, lead), offered content refs with revisions |
| `cardSelected` | the player picks a prompt | assignmentID, selected content ref |
| `entryCompleted` | the player pressed Finish | entryID, revisionID, assignmentID, plus the recorded facts in §3.3 |
| `replayResolved` | keep or rewrite on a replay day | entryID, choice, revisionID if rewritten, `participationCredit` (§3.3) |
| `rewindConfirmed` | the player confirmed Rewind Time | `parentRewindID` (= knownRewindID), `missedCount`, `fromGameDay`, `destinationGameDay`, `shift`, `usesBefore`: exactly what the player saw and confirmed. These values are **binding** (§6.2). |
| `conflictResolved` | the player resolved a version conflict | resolutionID, entryID, `resolvedHeadIDs` (every head shown in the conflict), `selectedRevisionID`, resolvedAt |
| `restorationCompleted` | the final restoration entry was finished | entryID, revisionID |
| `endingRevealed` | an ending was shown to the player | ending, snapshot inputs |

The account-level `activeJourneySelected` event is described in SYNC_SPEC §5.4. It belongs to no playthrough.

Drafts are **not** events. Saving a draft never completes a day, unlocks a lead, adds to the streak or affects an ending.

### 3.3 Facts recorded at the moment of the action

Some gameplay facts depend on what the device knew when the player acted. Recalculating them later, after other devices' events arrive, would change history: the audit's revision 2 counterexample showed an eligible entry becoming ineligible. So the device **records these facts in the event when it is created**, and the engine never recalculates them:

| Fact | Recorded in | Definition at the moment of the action |
| --- | --- | --- |
| `recordedGameDay` | every event | `gameDayNow` on the timeline the device knew: the path of rewinds from the root to `knownRewindID`, each applying its confirmed shift, whether or not it later turned out to be canonical |
| `recordedOrigin` | `entryCompleted` | `onTime` if `targetGameDay == recordedGameDay`, `makeUp` if lower |
| `recordedEligible` | `entryCompleted` | `recordedGameDay ≤ 366` |
| `participationCredit` | `entryCompleted`, `replayResolved` | whether this action counts as playing today, under the rules in §6.1 |

A device's view of its own timeline is always one it legitimately had: every rewind on its path was confirmed by the player on some device, and each belongs to a group in the chain (§6.2). So a recorded fact is never based on an invented timeline. After a device receives a canonical rewind that merges its own, its `knownRewindID` becomes the tip of the canonical chain, and every event it creates afterward follows the canonical calendar. The engine validates the stored values when it applies an event: `recordedGameDay` must equal what the device's known chain gives for `recordedLocalDate`, and `recordedOrigin` and `recordedEligible` must follow from it. An event that fails this check is logged as an integrity error, shown in Diagnostics, and excluded from ending inputs. Its writing is kept.

---

## 4. Derived day status

A day's status is not a single state. It is six independent dimensions, each calculated from events and revisions:

| Dimension | Values | Calculated from |
| --- | --- | --- |
| Calendar position | past, today, future | day vs `gameDayNow` |
| Day type | ordinary, event, lead, holiday | content schedule |
| Entry state | empty, draft, completed | revisions and the local draft store |
| Completion origin | onTime, makeUp | `recordedOrigin` of the earliest `entryCompleted` for the day (§3.3) |
| Replay status | none, pending, kept, rewritten | §6.3 |
| Ending eligibility | eligible, ineligible, notCompleted | **eligible if any** `entryCompleted` for the day has `recordedEligible = true` (§3.3) |
| Writing availability | available, waiting, missing, unreadable | SYNC_SPEC §4.1 |

"Missed" is not stored. It means calendar position past, plus entry state not completed.

After a concurrent-rewind merge, the canonical calendar can put a day in the future even though one device has already completed it (SYNC_SPEC §5.3). That day is treated as a **pending replay**: its completion and recorded eligibility stand, the writing is kept, and the player is offered keep or rewrite when the day arrives.

---

## 5. Journal model

| Model | Synced | Purpose |
| --- | --- | --- |
| `JournalEntry` | yes | stable identity of one entry (`EntryID`, entry key, playthrough) |
| `EntryRevision` | yes | an immutable snapshot of the player's writing |
| `EntryDraft` | no (D26) | autosaved, in-progress writing on this device |
| `CardAssignment` | yes | the prompts offered and the one chosen for a day |
| `EntryCompletion` | yes (it is the `entryCompleted` event) | the act that completes the day for gameplay |

### 5.1 EntryRevision

```text
revisionID
entryID
parentRevisionIDs   zero, one, or two (a merge choice)
deviceID, hlc, createdAtUTC
documentFormat      integer, starting at 1
document            CloudKit asset: the entry's content in JournalDocument format
contentSnapshot     the prompt text, art reference and content revisions shown with this entry (§7)
```

**JournalDocument** is a versioned package: a JSON manifest of ordered blocks, plus PencilKit drawing files. Block kinds are `text` (styled text) and `drawing` (a `PKDrawing` with its size). The other layouts in D16 are also possible in this format: two sections are two blocks, and a fixed page is a drawing block with a page size. Because the CloudKit field is one asset plus a format number, the layout decision can change without a CloudKit schema change.

Editing typed text never rewrites the drawing data in an unchanged drawing block, and the reverse is also true.

### 5.2 Rules

1. **Every Finish commits a new revision.** Revisions are never edited or deleted by the app.
2. **The displayed revision** of an entry is chosen this way:
   1. Find the **heads**: revisions that have no children.
   2. Remove every head that a `conflictResolved` event **set aside**, meaning it was listed in `resolvedHeadIDs` but was not the `selectedRevisionID`. A resolution only affects the revisions it lists. The selected revision's later children are never set aside. A revision that arrives after a resolution was never part of it, so it is never set aside.
   3. If exactly one head remains, show it.
   4. If two or more remain, there is a **conflict**. Show the earliest by `hlc`, with the banner: "Two versions of this entry were saved. Choose which version to show in your journal." The player can keep this version, keep the other, or review both side by side. Drawings are never merged automatically.
   5. If every head was set aside (only possible with corrupted events), show the most recent selected revision and log an integrity error.

   *Example:* A and B conflict, and the player chooses A, so B is set aside. The player edits A, creating C. The heads are now B and C. B is set aside, so C is shown. A and B stay in Previous versions. If D later arrives from another device as a child of B, D was never set aside, so C and D form a new conflict.
3. **Rewriting** (a replay rewrite, or editing a completed entry) creates a child revision of the displayed one.
4. **Previous versions** stay available through a "Previous versions" list on every entry (D15, test policy: visible).
5. **Drafts** autosave locally every few seconds and when the app goes to the background. Opening an entry with a draft restores the draft. Finishing turns the draft into a revision and then deletes the draft. A draft survives app termination, device lock, low battery, calls and midnight. Classification across midnight follows D12.

### 5.3 CardAssignment

```text
assignmentID       deterministic per (playthrough, day, kind)
gameDay, kind      daily or lead
offered            [ContentRef(itemID, revision, textSnapshot, artRef)]
selected           ContentRef or none
policyID           which PromptProvider and selection policy produced it
policyVersion, contentPackVersion
```

- The assignment is created **the first time a day is opened**, before any writing, and saved immediately. Reopening the day, switching devices, crashing, making the day up later, or replaying it after a rewind all show the **same** assignment.
- Offers come only from the pinned parameters (§2.1), the game day and the content pack. **They never depend on what has already been selected or synced**, so every device computes the same offer offline.
- **Unique-per-day prompts** (D1 test policy): the offer is that day's prompts. No randomness is involved.
- **Lead cards:** at the start of the playthrough, the algorithm derives one permutation of the 15 lead cards from `randomSeed` (`assignmentAlgorithmVersion` 1: a Fisher–Yates shuffle driven by a seeded generator whose output is fixed by test vectors). Lead *k* is always framed by permutation position *k*. Positions 13 to 15 are the three unused cards. Two devices completing a lead offline therefore always use the same card, and exactly 12 of the 15 cards are ever used.
- **Seasonal decks,** if D1 chooses them, must follow the same rule: offers derived only from the seed, the day and the content, never from prior selections. Whether that design is acceptable is part of D3.
- A replayed day keeps its original assignment unless a decision says otherwise (D3).

---

## 6. Progress rules

### 6.1 Counts

| Count | Definition |
| --- | --- |
| Completed days | distinct game days 1 to 366 with a completion, at any time |
| Completion percentage | completed days ÷ 366, for display only |
| Ending-eligible days | the set of days with at least one verified completion whose `recordedEligible = true` (§3.3) |
| Current leads | lead days with a completion, at any time |
| Ending-eligible leads | the **subset of ending-eligible days that are lead days**. It is derived from the set, never counted separately |
| Current restoration | picture pieces for current leads (D20) |
| Play counter | distinct real local dates with at least one action whose `participationCredit` counts for the play counter (table below; D11) |
| Streak | consecutive real local dates, ending today or yesterday, each with at least one action whose `participationCredit` counts for the streak (table below; D10, D10b) |

Percentages are only for display. Every rule uses integer counts.

**Qualifying participation.** `participationCredit` is recorded at the moment of the action (§3.3). It does not depend on which event type happened:

| Action | Streak | Play counter |
| --- | --- | --- |
| Complete today's entry (`recordedOrigin = onTime`) | yes | yes |
| Make up an older entry | no (stated) | yes (D11 test policy) |
| Keep today's replayed entry | yes (D10b test policy) | yes (D10b test policy) |
| Rewrite today's replayed entry | yes (D10b test policy) | yes (D10b test policy) |
| Complete the restoration entry | no | yes (D11 test policy) |
| Open an entry, save a draft, choose a card, resolve a conflict | no | no |
| Rewind Time | no; the streak continues from where it was (D10 test policy) | no |

### 6.2 Rewind Time

**Available when,** on the device's own current state: fewer than 6 rewinds are in the device's known chain, at least one day before `gameDayNow` is missed, and the year has not concluded (D9 test policy).

**Confirmation screen.** All values are calculated by the same engine function that applies the rewind:

> **Rewind Time?**
> You have **1 missed day**.
> Your story will go back from **Day 300** to **Day 10**, which extends your year by **290 days**.
> Your existing entries are kept. You can keep or rewrite each one as you reach it again.
> **5 rewinds left after this one.**
> Cancel · Rewind Time

**Confirming it:**

```
firstMissed = earliest day < gameDayNow with no completion   (on this device's current state)
shift = gameDayNow − firstMissed
```

The device writes `rewindConfirmed` with `parentRewindID`, `missedCount`, `fromGameDay`, `destinationGameDay`, `shift` and `usesBefore`.

**A confirmed rewind is binding.** The engine applies exactly the shift and destination the player confirmed. It **never recalculates** them, and it never cancels a rewind because a completion arrives later. A completion that arrives later for a day inside the rewound span simply makes that day a replay day (§6.3). The calendar therefore depends only on rewind events. A late completion cannot move it, which removes the audit's revision 2 counterexample at its source (regression test RG-1).

**The rewind chain.** Rewinds form a tree through `parentRewindID`:

- **Rewinds that share a parent are concurrent requests.** They were confirmed by devices that knew the same history. The parent is resolved first, so a request whose parent was itself merged takes that group's canonical member as its parent. Concurrent requests form one **group**:
  - the earliest member in the total order (SYNC_SPEC §3) is the group's **canonical** rewind, and its confirmed shift is applied
  - the other members are **merged**: they apply no shift and use no extra rewind
  - each merged member's device shows a reconciliation notice with the actual numbers (SYNC_SPEC §5.3)
- **A rewind whose parent is the previous canonical rewind is a legitimate later rewind** and starts the next group.
- **The canonical chain** is the sequence of canonical rewinds from the root. Every group sits at one depth (1, 2, 3 …), and each depth has exactly one group: all depth-1 requests share the parent "none", and by induction every depth-*k* request's parent resolves to the single depth-*k−1* canonical rewind. A device only confirms a rewind at depth ≤ 6, so **at most 6 rewinds are ever used, in every ordering**. Two devices that rewind offline on different days, unaware of each other, are one group and use one rewind (audit 2, Finding 5).
- `rewindOffset` sums the confirmed shifts of canonical rewinds only (§2.3).

**What a merged request means for the player.** The merged device's own actions keep the facts recorded when they happened (§3.3), so nothing it showed the player is retroactively changed. From the merge onward, its calendar follows the canonical chain. Days it completed that are now in the future become pending replays, and all writing is kept.

**Worked example (from the requirements):** Days 4 and 6 are completed and Day 5 is missed. On real Day 7, the offset is 0 and the game day is 7. One day is missing, and the shift is 2. The game day becomes 5, the next day is game Day 6 (a replay), and Day 366 now falls on real Day 368.

### 6.3 Replay

After a rewind, a day after `firstMissed` that already has a completed entry has replay status **pending**. When that day becomes today, the player chooses:

- **Keep:** `replayResolved(keep)`. The day stays completed with its original origin and eligibility. Its `participationCredit` follows the participation table in §6.1 (D10b).
- **Rewrite:** a new child revision, then `replayResolved(rewrite)`. The original completion still decides origin and eligibility, so rewriting can never make a day ineligible. The new revision becomes the displayed one, and the old one stays in Previous versions.

A pending replay that is never resolved simply stays completed.

### 6.4 Leads and restoration

- Lead *k* belongs to its scheduled game day. It unlocks when that day is completed, on time or as a make-up. It does not wait for earlier leads (A1, literal reading).
- **At the final lead's day,** if any leads are missing, the app lists them, with a button to make each one up.
- The **restoration entry** (A2) becomes available when all 12 leads are current. It is its own `JournalEntry` with key `restoration`. It never counts toward the 366 days.

### 6.5 Endings

```swift
func resolveEnding(eligibleLeads: Int, eligibleDays: Int) -> Ending {
    if eligibleLeads == 12 {
        if eligibleDays == 366 { return .special }   // true ending + special addition
        return eligibleDays >= 330 ? .trueEnding : .nonCanonA
    }
    return eligibleDays >= 330 ? .nonCanonB : .nonCanonC
}
```

- The threshold of 330 days is 90% of 366 (329.4) rounded up. Screens show "330 of 366 days" beside any percentage, so a rounded "90%" can never be mistaken for qualifying.
- **Integrity check.** Eligible leads are derived as a subset of eligible days (§6.1), so most impossible combinations cannot be built at all. The engine still checks the general bound: with 354 non-lead days,

  ```swift
  let minimumLeads = max(0, eligibleDays - 354)
  let maximumLeads = min(12, eligibleDays)
  guard eligibleLeads >= minimumLeads, eligibleLeads <= maximumLeads else {
      throw ProgressError.inconsistentCounts
  }
  ```

  For example, 365 eligible days needs at least 11 leads. If the check fails, the engine logs a consistency error, shows a Diagnostics warning, and reveals no ending until state is re-derived cleanly.
- **What can change the ending inputs.** The inputs are the set of days with a verified completion whose recorded eligibility is true. Recorded facts are immutable (§3.3). A completion is **verified** only once its own known rewind chain is present locally. Verification depends only on the event and the rewinds it references, so once an event is verified it stays verified. **Therefore the set of ending-eligible days, and its lead-day subset, can only gain members as events arrive, in any order.** This is a property of the inputs, not a promise that the ending can only "improve": endings are not ranked, and whether a revealed ending may change is D23. The property is checked by adversarial tests (RG-1, RG-6, RG-7), not just asserted.
- Days made up after Day 366 are recorded as ineligible when they happen, so they never change the ending, whatever order things arrive in.
- **EndingSnapshot** `{eligibleDayIDs, eligibleLeadDayIDs, ending, rulesVersion, contentPackVersion, derivedAtUTC}` is saved when an ending is revealed.
- **Reveal requires available writing** (D25 test policy). The ending is revealed only when every eligible lead day and the restoration entry (if A2 requires it) has its writing in the `available` state (SYNC_SPEC §4.1). Ordinary days may still be waiting.

---

## 7. Content versioning

- Every content item has a stable `ContentItemID` and a `ContentRevision`.
- A content pack is **append-only across app versions**. An item's old revisions stay in the bundled content archive, even after the author revises the item, and art files are never replaced in place (a new revision gets a new file name).
- Every `CardAssignment` stores the item ID, revision and a **text snapshot** of the prompt as shown. An `EntryRevision` stores the same snapshot of what was beside it.
- **The journal always shows the content an entry was written against,** never a newer wording.
- An item removed from a newer pack still displays from its snapshot, and its art still ships in the archive. The content validator refuses any pack that drops an archived art file.
