# Nevernight repository audit

**Audited branch:** [design-iii](https://github.com/Krowsingre/nevernight/tree/design-iii)  
**Commit:** [`70dfb55`](https://github.com/Krowsingre/nevernight/commit/70dfb559c1cfd68240c4d4a72ca79d4b0898348b)  
**Comparison:** Nine commits ahead of `phase-0`

I reviewed the native SwiftUI implementation, gameplay engine, journal storage, synchronization, automated tests, Design III integration report, and available simulator screenshots and GitHub Actions logs.

## Overall verdict

**The UI integration is progressing well. I would not approve merging this branch into production yet.**

Claude has implemented most of the requested interface. However, I found several serious problems with writing preservation, synchronization and conflict resolution.

The most concerning finding is that **a failed save can remove the recovery draft and then tell the player their writing is safely stored.**

| Area | Assessment |
|---|---|
| Design III visual integration | Good |
| Navigation | Good |
| Daily card restrictions | Good |
| Time progression | Good |
| Journal editing | Needs corrections |
| Writing preservation | Critical issues |
| iCloud synchronization | Critical issues |
| Conflict resolution | Needs corrections |
| Restoration | Incomplete |
| Accessibility | Unresolved findings |
| Production readiness | Not approved |

---

# 1. Critical findings

## NN-01. Finishing an entry can destroy its recovery draft

**Severity: Critical**

[GameModel.swift, lines 294–324](https://github.com/Krowsingre/nevernight/blob/design-iii/App/Everlight/Sources/Model/GameModel.swift#L294-L324)

The current save sequence is:

1. Create a new journal revision.
2. Remove the draft.
3. Persist the removal of the draft.
4. Append the revision to the journal.
5. Attempt to save the journal.

If step five fails, the recovery draft has already been removed from storage.

This affects ordinary entries, edited entries, replay entries and restoration writing.

The error handler then tells the player:

> Something went wrong. Your writing is saved as a draft.

That statement is not guaranteed to be true.

**Required correction**

- Persist the completed revision successfully before removing its draft.
- Make journal completion and draft cleanup recoverable after interruption.
- Preserve the previous durable state if saving fails.
- Return an explicit save result to the editor.
- Never claim a draft exists without confirming it.

This is the highest-priority issue in the repository.

## NN-02. The editor closes even when saving fails

**Severity: Critical**

`EntryEditorView.swift`, lines 439–478.

Both Save & Close and Finish perform their respective save operations and dismiss the editor without requiring a successful result.

Finish also sets `loaded = false`, preventing the normal disappearance handler from attempting another draft save.

A player could spend an hour writing, encounter a storage failure, and be returned to the previous screen without a reliable recovery path.

**Required correction:** Keep the editor open, preserve the text and handwriting in memory, offer Retry, and provide an emergency recovery or export option.

## NN-03. An unreadable journal is treated as an empty journal

**Severity: Critical**

`LocalStore.swift`, lines 94–124.

The storage implementation returns an empty journal when the existing file cannot be loaded or decoded.

It does not adequately distinguish between:

- A genuinely new installation.
- A damaged journal.
- A temporarily unavailable file.
- A journal written by a newer application version.
- An interrupted migration.

The next successful write could replace the existing journal with a newly constructed one.

**Required correction**

Introduce explicit storage states:

| State | Expected behavior |
|---|---|
| No journal exists | Allow a new journey |
| Journal loaded | Continue normally |
| Temporarily unavailable | Retry without writing |
| Corrupted journal | Enter recovery mode |
| Unsupported journal version | Require an appropriate update |
| Recoverable backup available | Offer restoration |

An existing unreadable journal must never independently trigger a fresh journey.

## NN-04. Concurrent edits can bypass conflict resolution

**Severity: Critical**

`GameModel.swift`, lines 428–435.  
`EntryEditorView.swift`, lines 439–447.

The design specifies immutable revisions whose parent identifies the version actually edited.

The current implementation determines the parent when saving by looking up whichever revision is currently displayed.

Consider this scenario:

1. The iPhone opens revision A.
2. The player begins writing.
3. The iPad finishes revision B.
4. Revision B arrives on the iPhone.
5. The iPhone finishes its own writing.

The iPhone can record B as the parent of its new revision, even though the player was editing A.

That can make two independently written versions appear to be sequential edits.

Additionally, when conflicts already exist, `makeRevision` uses all conflict heads as parents, potentially resolving the conflict implicitly.

The older writing may remain in history, but the player can lose the opportunity to make an informed choice.

**Required correction:** Capture the base revision when editing begins. Preserve it through draft saves and restoration. Never change that base because synchronization occurred.

This directly contradicts [SYNC_SPEC §5.5](https://github.com/Krowsingre/nevernight/blob/design-iii/docs/SYNC_SPEC.md#55-concurrent-edits-of-an-entry).

---

# 2. iCloud synchronization audit

The implementation still differs materially from the approved synchronization specification.

## NN-05. Missing-writing detection uses a global counter

**Severity: High**

`GameModel.swift`, lines 226–245.  
`SyncController.swift`, lines 199–214.

The specification requires missing writing to be classified after three completed fetches on separate launches.

The current implementation maintains a global `EverlightCompletedFullFetches` counter.

That means a player who has already completed dozens of successful synchronization sessions can have a newly absent revision classified as missing immediately.

The counter does not establish that the particular missing revision has been absent through three qualifying fetches.

**Required correction:** Track recovery attempts independently for each missing revision, scoped to its journey and account.

## NN-06. Unreadable writing can be incorrectly classified

**Severity: High**

When a revision fails its document integrity check, its ID is added to the unreadable set, but the revision itself is excluded from the successfully decoded revisions.

The availability calculation subsequently compares unreadable IDs against revisions that are present.

This produces two problems:

- A genuinely unreadable revision may appear to be waiting or missing.
- An older readable revision can conceal a newer unreadable revision.

The current implementation also lacks a clear persistent recovery process for those damaged records.

## NN-07. Synchronization can report “Up to date” after a failure

**Severity: High**

`SyncController.swift`, lines 157–215.

The completion of a fetch sets the synchronization status to Up to date.

That does not establish that:

- Every pending upload succeeded.
- Every expected revision arrived.
- Every downloaded document passed validation.
- Every local database write completed.
- Every failed record has been recovered.

I recommend the following user-facing states.

| Condition | Display |
|---|---|
| All records confirmed | Up to date |
| Local changes awaiting upload | Saved on this device |
| Active transfer | Syncing |
| Connection unavailable | Waiting for iCloud |
| Missing revisions | Recovering entries |
| Damaged documents | Writing needs attention |
| Different account | Sync paused |
| Unresolved failure | Sync needs attention |

The application must distinguish successful local storage from successful iCloud synchronization.

## NN-08. Server record conflicts are accepted without verification

**Severity: High**

The approved specification requires comparing the server record's hash when CloudKit reports an existing record or server-side change.

The current implementation immediately calls `confirm()` for `serverRecordChanged`.

It assumes the existing record is identical.

That omits the integrity comparison required by [SYNC_SPEC §2.1](https://github.com/Krowsingre/nevernight/blob/design-iii/docs/SYNC_SPEC.md#21-cksyncengine-state-and-durable-uploads).

## NN-09. Downloaded records can be acknowledged before durable storage

**Severity: Critical**

The synchronization controller confirms incoming record names before calling the journal merge and persistence functions.

The persistence function catches write failures internally.

Consequently, synchronization state can move forward while the corresponding writing has not been durably stored.

This is precisely the kind of synchronization failure that becomes difficult to diagnose weeks later.

**Required correction:** Separate received, validated, persisted and confirmed states. Do not advance the durable synchronization checkpoint until local persistence succeeds.

## NN-10. Account and journey separation remains incomplete

**Severity: High**

The specification describes:

- Separate journey storage.
- Account-specific synchronization state.
- An initial iCloud journal check.
- Archived journeys.
- Explicit active-journey selection.
- Recovery following account changes.

The current implementation uses a single CloudKit zone named `Journal`.

The welcome screen also allows beginning a journey immediately. I found no enforced initial recovery check with the documented offline fallback.

There is an additional issue in `GameModel.refresh()`. The event factory is recreated only when it is nil. If synchronization changes which journey becomes active, the existing factory can remain associated with the previous journey.

This needs dedicated two-device tests before approval.

---

# 3. Design III implementation audit

Claude has made substantial progress here.

| Requirement | Status |
|---|---|
| One ordinary card per night | Implemented |
| No manual card chooser | Implemented |
| No player-facing manual day advancement | Implemented |
| Retired clock offset removed | Implemented |
| Today, Journal, Calendar, Restoration | Implemented |
| Settings outside primary navigation | Implemented |
| Streak on Today | Implemented |
| Progress statistics | Implemented |
| Seasonal scene support | Implemented |
| Mixed text and drawing blocks | Implemented |
| Focus mode | Implemented |
| Undo and redo | Implemented in code |
| Journal search | Partial |
| Journal filters | Implemented |
| Revision history | Implemented |
| Conflict selection | Partial |
| Rewind confirmation | Implemented |
| Rewind history | Implemented |
| Revised completion date | Implemented |
| Restoration throughout the year | Implemented |
| Final restoration artwork | Placeholder |
| Native accessibility | Incomplete |
| Real two-device verification | Outstanding |

## NN-11. Journal search does not search drafts properly

**Severity: Medium**

`JournalView.swift`, lines 108–124.

The Drafts filter identifies draft entries, but search reads the displayed completed revision's plain text.

An unfinished entry containing a particular phrase may not appear when searching for that phrase.

Search should cover:

- Draft text.
- Completed writing.
- Day numbers.
- Entry types.
- Relevant card titles.
- Optionally, previous revisions.

## NN-12. Restoration writing lacks a permanent reading destination

**Severity: High**

The player can write the final restoration entry, after which the Restoration screen transitions into ending-related states.

I could not find a permanent reader for the completed restoration entry equivalent to the normal journal reader.

The restoration entry has its own identity and is separate from the 366 ordinary day entries.

It needs:

- A permanent reading destination.
- Revision history.
- Conflict resolution.
- Draft recovery.
- Search inclusion.
- Access after the ending is revealed.

The final piece of a year-long writing experience should remain readily accessible.

## NN-13. The progress explanation contradicts replay behavior

**Severity: Low**

The Progress screen explains that the streak counts nights on which the player wrote.

However, the current test policy allows choosing Keep during a replay to receive participation credit.

The explanation should derive from the active gameplay rules. This will prevent the interface from making promises that become incorrect when the remaining decisions are finalized.

---

# 4. Accessibility audit

This is where I disagree most strongly with the positive impression given by Claude's [Design III status report](https://github.com/Krowsingre/nevernight/blob/design-iii/docs/DESIGN_III_STATUS.md).

I retrieved the actual GitHub Actions simulator audit output from the preceding [successful workflow](https://github.com/Krowsingre/nevernight/actions/runs/51816884166).

### Recorded accessibility findings

| Device | Reported findings |
|---|---:|
| iPhone | 27 |
| iPad | 35 |
| **Total** | **62** |

The logs contain the following categories.

| Finding | Count |
|---|---:|
| Dynamic Type partially unsupported | 23 |
| Text clipping | 22 |
| Contrast failures | 15 |
| Contrast nearly passed | 1 |
| Audit did not complete | 1 |
| **Total** | **62** |

These are automated findings. Some may be false positives, particularly intentionally truncated journal previews. They still require individual review.

### NN-14. Accessibility findings do not fail the test

`ScreenshotTests.swift`, lines 167–189.

The accessibility test collects findings and attaches them to the test report. It also catches audit failures and records them.

The workflow can therefore pass with dozens of unresolved accessibility issues.

The preceding successful workflow demonstrates this.

**A passing build currently does not establish accessibility compliance.**

### NN-15. Today needs additional visual refinement

I inspected simulator screenshots extracted from the previous successful build.

The most obvious issues are:

- The fictional date overlaps the bright moon, reducing readability.
- The hero contains too many independently competing text elements.
- The large-text layout consumes most of the available first screen.
- The streak treatment needs more room at accessibility sizes.
- The prominent navigation heading takes space away from the illustrated experience.

I would retain the illustrated direction, but add a stronger adaptive contrast layer and simplify the header.

### NN-16. Landscape and device testing remain incomplete

The project explicitly restricts iPhone to portrait orientation.

The automated landscape screenshots cover the iPad editor and Today screen. They do not establish landscape compatibility for every major destination.

The minimum-target test passes for the controls it examines, but its scope is limited to visible, hittable buttons on the four primary destinations. It does not establish complete coverage of editor menus, dialogs and secondary screens.

---

# 5. What Claude has done well

Several previous concerns have been handled correctly.

- The manual day-advancement controls have been removed.
- The application clears the retired testing offset.
- Midnight refresh uses calendar-day arithmetic.
- Time-zone changes trigger refreshes.
- The clock can be injected for testing.
- Spring-forward and fall-back tests exist.
- Calendar make-up behavior has regression tests.
- Daily card selection follows Decision A.
- The prototype remains outside the shipped application.
- Journal revisions preserve immutable writing history.
- The editor supports interleaved text and handwriting.
- The restoration picture is available throughout the journey.

I would preserve these changes.

---

# 6. Recommended remediation order

| Priority | Work |
|---|---|
| P0 | Transactional journal saving and draft preservation |
| P0 | Prevent editor dismissal following failed saves |
| P0 | Corrupt and unavailable journal recovery |
| P0 | Correct revision parentage and concurrent editing |
| P0 | Durable synchronization acknowledgements |
| P1 | Missing and unreadable revision recovery |
| P1 | Account and journey separation |
| P1 | Accurate synchronization reporting |
| P1 | Permanent restoration entry access |
| P2 | Accessibility and responsive layouts |
| P2 | Search and progress explanations |
| P2 | Visual refinement |

# 7. Required regression tests

Before merging, I would require permanent tests for at least these scenarios.

- [ ] Storage fills while finishing an entry.
- [ ] Application terminates between draft removal and journal persistence.
- [ ] Journal JSON is damaged.
- [ ] Draft file cannot be written.
- [ ] A remote revision arrives while another device is actively editing.
- [ ] Two unresolved revisions exist when another edit begins.
- [ ] A downloaded revision cannot be saved locally.
- [ ] A new missing revision appears after 100 successful historical syncs.
- [ ] An unreadable revision becomes readable on retry.
- [ ] A CloudKit record with the same ID contains different writing.
- [ ] Two devices independently begin different journeys.
- [ ] The active journey changes during synchronization.
- [ ] An iCloud account is changed and subsequently restored.
- [ ] Final restoration writing remains readable after the ending.
- [ ] Draft search returns unfinished writing.
- [ ] Accessibility failures are individually resolved or justified.

## Final recommendation

**Keep `design-iii` as a review branch. Do not merge it yet.**

The native interface is sufficiently advanced to continue development. The remaining priority should be protecting the player's writing.

For a game built around 366 days of personal writing, losing even one completed entry is a fundamental failure.

### Verification limitations

I inspected the repository source and GitHub Actions output. The latest commit's build-and-test job was still running at my last check. The accessibility counts and simulator screenshots came from the preceding successful build.

The storage and synchronization findings are source-level findings. I have not reproduced them on physical Apple devices or against a live CloudKit container.

**No repository changes were made.**