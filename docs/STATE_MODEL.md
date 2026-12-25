# Game State and Journal Revision Model

Status: revision 2, December 24, 2026. This is the "revised game-state and journal revision model" the audit asked for. It is written for review, and nothing in it is implemented yet.

**Guiding principle:** the player's journal is an independently preserved body of original writing. Game progress is calculated around it and never owns it. No rule, rewind, conflict or content update ever deletes or overwrites a revision of the player's writing.

Decision IDs (D…, A…, T…) refer to DECISIONS.md.

---

## 1. Identities

| Identity | Form | Created | Notes |
| --- | --- | --- | --- |
| `PlaythroughID` | UUID | when a playthrough starts | one active playthrough per Apple ID (D18) |
| `DeviceID` | UUID | first launch on an install | stored locally only, never synced; a reinstall gets a new one |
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

### 2.2 Stored per event

`occurredAtUTC`, `recordedLocalDate` (the device's calendar date at that moment), `recordedTimeZone`, and a hybrid logical clock stamp (SYNC_SPEC.md §3).

A recorded local date is never recalculated later in a different time zone.

### 2.3 Calculated

All date arithmetic uses Gregorian calendar dates, not 24-hour intervals, so daylight-saving changes and leap days do not shift anything.

```
realDayIndex(date) = daysBetween(startLocalDate, date) + 1
gameDay(at event e) = realDayIndex(e.recordedLocalDate) − rewindOffset(before e)
rewindOffset(before e) = sum of shifts of accepted rewinds ordered before e
gameDayNow = realDayIndex(today in the device's current time zone) − rewindOffset(all accepted rewinds)
```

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
timelineRevision     accepted rewinds this device knew of when it created the event (diagnostic)
eventType
targetGameDay        the day the event is about, if any
recordedGameDay      the device's gameDayNow when it created the event (diagnostic; the engine recalculates it)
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
| `playthroughStarted` | Day 1 begins | startLocalDate, startTimeZone |
| `assignmentCreated` | the prompts offered for a day | assignmentID, kind (daily, lead), offered content refs with revisions |
| `cardSelected` | the player picks a prompt | assignmentID, selected content ref |
| `entryCompleted` | the player pressed Finish | entryID, revisionID, assignmentID |
| `replayResolved` | keep or rewrite on a replay day | entryID, choice, revisionID if rewritten |
| `rewindRequested` | the player confirmed Rewind Time | missedCountShown, shiftShown, destinationShown (what the device displayed) |
| `versionChosen` | the player resolved a two-version conflict | entryID, chosen revisionID |
| `restorationCompleted` | the final restoration entry was finished | entryID, revisionID |
| `endingRevealed` | an ending was shown to the player | ending, snapshot inputs |

Drafts are **not** events. Saving a draft never completes a day, unlocks a lead, adds to the streak or affects an ending.

---

## 4. Derived day status

A day's status is not a single state. It is six independent dimensions, each calculated from events and revisions:

| Dimension | Values | Calculated from |
| --- | --- | --- |
| Calendar position | past, today, future | day vs `gameDayNow` |
| Day type | ordinary, event, lead, holiday | content schedule |
| Entry state | empty, draft, completed | revisions and the local draft store |
| Completion origin | onTime, makeUp | the earliest accepted `entryCompleted` for the day: on time if `gameDay(at event) == day`, a make-up if greater |
| Replay status | none, pending, kept, rewritten | §6.3 |
| Ending eligibility | eligible, ineligible, notCompleted | the earliest accepted completion: eligible if `gameDay(at event) ≤ 366` |

"Missed" is not stored. It means calendar position past, plus entry state not completed.

A completion whose day is still in the future at its recorded moment can only happen after a concurrent-rewind conflict (SYNC_SPEC.md §5.3). It is treated as a **pending replay**: the writing is kept, and the player is offered keep or rewrite when that day arrives.

---

## 5. Journal model

| Model | Synced | Purpose |
| --- | --- | --- |
| `JournalEntry` | yes | stable identity of one entry (`EntryID`, entry key, playthrough) |
| `EntryRevision` | yes | an immutable snapshot of the player's writing |
| `EntryDraft` | no (T5) | autosaved, in-progress writing on this device |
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
2. **The displayed revision** of an entry is:
   - the revision named by the latest `versionChosen` event, if any; otherwise
   - the revision with no children (a *head*). If there is exactly one head, show it.
   - If there are two or more heads, there is a **conflict**: the earliest head by `hlc` is shown, with a banner: "Two versions of this entry were saved. Choose which version to show in your journal." The options are to keep this version, keep the other, or review both side by side. Drawings are never merged automatically.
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
- Offers come from a deterministic function of a per-playthrough random seed, the game day and the content pack. For unique-per-day prompts there is no randomness at all. For decks and the lead deck, the draw also depends on cards already selected (SYNC_SPEC.md §5.2).
- A replayed day keeps its original assignment unless a decision says otherwise (D3).

---

## 6. Progress rules

### 6.1 Counts

| Count | Definition |
| --- | --- |
| Completed days | distinct game days 1 to 366 with a completion, at any time |
| Completion percentage | completed days ÷ 366, for display only |
| Ending-eligible days | distinct days whose earliest completion happened while `gameDay ≤ 366` |
| Current leads | lead days with a completion, at any time |
| Ending-eligible leads | lead days whose earliest completion was ending-eligible |
| Current restoration | picture pieces for current leads (D20) |
| Play counter | distinct real local dates with at least one qualifying completion (D11) |
| Streak | consecutive real local dates, ending today or yesterday, each with an on-time completion of that date's game day (D10, D10b) |

Percentages are only for display. Every rule uses integer counts.

### 6.2 Rewind Time

**Available when:** fewer than 6 rewinds have been accepted, at least one day before `gameDayNow` is missed, and the year has not concluded (D9 test policy).

**Confirmation screen.** All values are calculated by the same engine function that applies the rewind:

> **Rewind Time?**
> You have **1 missed day**.
> Your story will go back from **Day 300** to **Day 10**, which extends your year by **290 days**.
> Your existing entries are kept. You can keep or rewrite each one as you reach it again.
> **5 rewinds left after this one.**
> Cancel · Rewind Time

**Applying it:**

```
firstMissed = earliest day < gameDayNow with no completion
shift = gameDayNow − firstMissed
```

Accepting the rewind adds `shift` to the offset, so the current game day becomes `firstMissed`. The rewind event records what was shown. When the engine applies the event (including on other devices), it recalculates `firstMissed` and `shift` from the canonical state at the event's position (SYNC_SPEC.md §5.3), so a rewind always means "go back to my first missed day".

**Worked example (from the requirements):** Days 4 and 6 are completed and Day 5 is missed. On real Day 7, the offset is 0 and the game day is 7. One day is missing, and the shift is 2. The game day becomes 5, the next day is game Day 6 (a replay), and Day 366 now falls on real Day 368.

### 6.3 Replay

After a rewind, a day after `firstMissed` that already has a completed entry has replay status **pending**. When that day becomes today, the player chooses:

- **Keep:** `replayResolved(keep)`. The day stays completed with its original origin and eligibility. Under the D10b test policy, this counts as playing today.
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
- **Integrity check:** 366 eligible days with fewer than 12 eligible leads is impossible, because every lead day is a day. If it ever appears, the engine logs a consistency error, shows the Diagnostics warning, and does not reveal an ending until the state is re-derived cleanly.
- **EndingSnapshot** `{eligibleDays, eligibleLeadIDs, ending, rulesVersion, contentPackVersion, derivedAtUTC}` is saved when an ending is revealed. Eligible counts can only grow, because events are never removed and eligibility depends on when an entry was written, not when it arrived. So a late sync can only upgrade an ending (D23). Days made up after Day 366 never change eligibility, whatever order things arrive in.

---

## 7. Content versioning

- Every content item has a stable `ContentItemID` and a `ContentRevision`.
- A content pack is **append-only across app versions**. An item's old revisions stay in the bundled content archive, even after the author revises the item, and art files are never replaced in place (a new revision gets a new file name).
- Every `CardAssignment` stores the item ID, revision and a **text snapshot** of the prompt as shown. An `EntryRevision` stores the same snapshot of what was beside it.
- **The journal always shows the content an entry was written against,** never a newer wording.
- An item removed from a newer pack still displays from its snapshot, and its art still ships in the archive. The content validator refuses any pack that drops an archived art file.
