# Revision 3 Amendments

Status: December 24, 2026. These are targeted amendments in response to the audit of commit `5ed7ac8` (`docs/audits/2026-12-24-audit-2.md`). Nothing is implemented. Each regression test below must be written, and must fail against a naive implementation and pass against the specified one, before the related engine code is accepted.

Every regression test asserts the **expected gameplay outcome**, not only that devices agree (SYNC_SPEC §8).

## Owner decisions recorded in this revision

O1 (no Mac at any step), O2 (public repository during development, private once complete, no paid GitHub resources) and O3 (the author's content lives only in the private `nevernight-archive`). See DECISIONS.md. Following O1, the plan's "rented cloud Mac" fallback is removed, and reading device logs, which would need a Mac, is replaced by the in-app diagnostic export.

## Corrections

| # | Audit finding | Documents | Correction | Test |
| --- | --- | --- | --- | --- |
| 1 | A late sync can make an eligible entry ineligible | STATE_MODEL §2.3, §3.3, §4, §6.2, §6.5; SYNC_SPEC §5.3, §5.6; DECISIONS D23 | Confirmed rewinds are binding and never recalculated or cancelled by later completions, so the calendar depends only on rewind events. Origin, eligibility and participation are recorded when the action happens and never recalculated. The claim "an ending can only improve" is withdrawn: the eligible set only gains members, endings are not ranked, and D23 decides what happens after a reveal. | RG-1 |
| 2 | A conflict choice hides later edits | STATE_MODEL §3.2, §5.2 | `versionChosen` replaced by `conflictResolved` (`resolutionID`, `resolvedHeadIDs`, `selectedRevisionID`). It sets aside only the heads it lists, so later children of the selected revision, and revisions that arrive later, remain eligible to show. | RG-2 |
| 3 | Two devices can use extra lead cards | STATE_MODEL §5.3; SYNC_SPEC §5.1, §5.2, §6; DECISIONS D3, D4; plan §4.1 | Lead *k* uses position *k* of a seeded 15-card permutation fixed at the start, so exactly 3 cards always stay unused. Offers never depend on earlier selections. The consequence for seasonal decks is recorded in D3. | RG-3 |
| 4 | The seed is not persisted | STATE_MODEL §2.1, §3.2; SYNC_SPEC §2 | `randomSeed`, `assignmentAlgorithmVersion`, `rulesVersion`, `contentPackID`, `contentPackVersion` and `calendarVersion` are pinned in `playthroughStarted` and the `Playthrough` record. Old algorithm and calendar versions stay selectable. | RG-4 |
| 5 | Concurrent rewinds can use two rewinds | STATE_MODEL §3.1, §3.2, §6.2; SYNC_SPEC §5.3 | `timelineRevision` replaced by `knownRewindID` and `parentRewindID`. Rewinds that share a parent are one group: one use, one canonical shift. One group per depth, and confirmation only at depth 6 or less, so uses never exceed 6 in any order. | RG-5 |
| 6 | The applied rewind can differ from the confirmed one | STATE_MODEL §6.2; SYNC_SPEC §5.3 | The canonical rewind applies exactly what was confirmed. A merged request shows a reconciliation notice with the confirmed destination, the actual destination, the new year-end date and the uses left. It is kept in the Calendar history. | RG-6 |
| 7 | HLC persistence and recovery are undefined | SYNC_SPEC §3, §3.1; STATE_MODEL §2.3 | A high-water mark is saved in the same transaction as each event. At launch the clock starts at the maximum of that mark and the stored event stamps. Rules cover clock jumps and future-dated events. The HLC breaks ties only and never decides a game day. | RG-7 |
| 8 | DeviceID is called "never synced" but it travels in event stamps | STATE_MODEL §1 | It is a random installation ID, never derived from hardware, generated and stored locally, and carried in synced metadata as an opaque value. | RG-8 |
| 9 | Journey switching has no event or home | SYNC_SPEC §2, §5.4; STATE_MODEL §3.2 | `AccountEvent` records of type `activeJourneySelected` in a separate `Account` zone, with rules for concurrency, offline use, discovery and account separation. | RG-9 |
| 10 | CKSyncEngine state handling is incomplete | SYNC_SPEC §2.1 | `State.Serialization` saved on every `stateUpdate`, keyed by user record ID. A durable outbox is written in the same transaction as each record. Startup reconciliation re-queues lost uploads. Rules cover already-existing records, token expiry and zone resets, and account changes. | RG-10 |
| 11 | Writing may be missing while completion counts | SYNC_SPEC §4, §4.1; STATE_MODEL §4, §6.5; DECISIONS D25 | Writing availability states: `available`, `waiting`, `missing`, `unreadable`. Missing writing is never described as "waiting" forever. An ending is revealed only when the lead and restoration writing it depends on is available (D25 test policy). | RG-11 |
| 12 | The streak rule conflicts with keeping a replay | STATE_MODEL §3.3, §6.1, §6.3 | `participationCredit` is recorded per action, with one table defining which actions count for the streak and the play counter. | RG-12 |
| 13 | The integrity check is too narrow | STATE_MODEL §6.1, §6.5 | Eligible leads are derived as the lead-day subset of eligible days. The general bounds `max(0, days − 354) ≤ leads ≤ min(12, days)` are checked. | RG-13 |
| 14 | Device-only drafts should be a product decision | DECISIONS D26 (formerly T5); STATE_MODEL §5 | Now owner decision D26. The test policy is device-only drafts with a notice in the editor; synced draft revisions are a later option. | RG-14 |
| 15 | TestFlight can't use the CloudKit development environment | plan §2.1, §2.4, §2.5; DECISIONS T2, T8; checklist Phase 0 | A staging container serves TestFlight beta builds in its production environment. The development environment receives candidate schemas through `cktool` in CI. The release container is used only by the Production configuration. All of this works without a Mac. | RG-15 |
| 16 | The release guard would block TestFlight testing | plan §2.4, §2.6; DECISIONS T7; checklist Phase 0 and Phase 1 | Three build configurations: Debug, Internal Beta and Production. Test policies and placeholder content are allowed and labelled in Debug and Internal Beta, and prohibited in Production. | RG-16 |
| 17 | Freezing the schema in Phase 1 is too early | SYNC_SPEC §2; plan §8; checklist Phase 1 | A candidate schema in Phase 1, validated in Phases 2 and 3, deployed to the release container only at release approval. | RG-17 |

## Regression tests

Each test is deterministic and uses the fake clock and fake sync. Tests RG-15 to RG-17 are build and CI checks.

**RG-1: late completion cannot move the calendar or remove eligibility**
1. The iPhone has completed Days 1 to 359, except Day 350. The iPad, offline, has completed Day 350.
2. On real Day 360, the iPhone confirms a rewind to Day 350: shift 10, offset 10.
3. The iPhone completes an entry on real Day 367. Its recorded game day is 357, and it is recorded as eligible.
4. The iPad's Day 350 completion arrives.

Expected: the rewind stays canonical with offset 10. The real-Day-367 entry is still game Day 357 and eligible. Day 350 counts as completed and eligible, and becomes a replay day on the iPhone. The eligible set gains Day 350 and loses nothing. Run it with both arrival orders, and with the arrival before step 3.

**RG-2: a resolved conflict never hides later writing**

A and B are created concurrently. The player chooses A. The player edits A, creating C. Close and reopen. Expected: C is shown, and A and B are in Previous versions.

Variants:
- D arrives later as a child of B: there is a C-versus-D conflict.
- E arrives later as a concurrent child of A: there is a C-versus-E conflict.
- If the same resolution event is delivered twice, the outcome is the same.

**RG-3: lead cards are the same on every device, and three stay unused**

Two offline devices complete Lead 4 with the same seed. Expected: the same card. Over a full year of any completion pattern, conflicts and rewinds included, exactly 12 distinct lead cards are used and the 3 cards at positions 13 to 15 never appear. The permutation matches the fixed test vectors for `assignmentAlgorithmVersion` 1.

**RG-4: pinned parameters survive updates**

A playthrough starts under algorithm version 1 and calendar version 1. The app then registers version 2 of both. Expected: the existing playthrough's offers and calendar are unchanged, and a new playthrough uses version 2. A `playthroughStarted` event missing any pinned field is rejected.

**RG-5: concurrent rewinds use one rewind**
- Two rewinds are left. The iPhone confirms one on Monday and the iPad on Wednesday, both with parent R4. Expected: one group, one use, the canonical shift is the earliest member's, and 1 rewind is left.
- A sequential rewind whose parent is the canonical R5 starts the next group: a second use.
- Seven devices each confirm a sixth rewind, delivered in every order: always exactly 6 uses.

**RG-6: the confirmed rewind is the applied rewind**

The player confirms going back to Day 50. A completion of Day 50 arrives later. Expected: the destination stays Day 50, Day 50 becomes a replay day, and no recalculation happens.

For a merged request, the reconciliation notice data contains: the confirmed destination 51, the actual destination 45, the year-end date and the uses left.

**RG-7: the logical clock recovers across launches**

The simulation covers:
- termination after an event write
- a restart
- the device clock moved back 2 days
- the local database rebuilt from its stored events
- receiving an event dated 3 days in the future

Expected: after each step, the next local event sorts after every stored event, and no game day changes.

**RG-8: installation identity**

DeviceID is a random version-4 UUID, the same across launches, and new after a simulated reinstall. It appears in event metadata. No code path reads a hardware identifier.

**RG-9: active journey selection**

There are two playthroughs. Two offline devices select different journeys. Expected: after sync, both show the journey chosen by the later selection in total order, the other device shows a notice, and the other journey is listed under Other journeys. Records from a second iCloud account never appear.

**RG-10: no saved record is left un-uploaded**
- An entry is saved, then the app is terminated before the fake engine registers the upload, then restarted. Expected: the record is re-queued from the outbox and uploaded.
- An "already exists" error with a matching hash marks the outbox row done.
- An "already exists" error with a different hash logs an integrity error and keeps both copies.
- An account change uploads nothing into the new account.
- An expired token causes a refetch, with nothing deleted locally.

**RG-11: writing availability and ending reveal**

A lead day's revision is absent after three complete fetches with nothing pending. Expected: its state is `missing`, never `waiting`. The ending is not revealed (D25 test policy). An undecodable document is `unreadable`, and its raw data is kept. An ordinary day still `waiting` does not block the reveal.

**RG-12: qualifying participation**

For each action in the STATE_MODEL §6.1 participation table, the streak and play counter credit is as listed. A day with only make-ups counts for the play counter but not the streak. Keeping today's replay counts for both, under D10b. Resolving a conflict counts for neither.

**RG-13: integrity bounds**

Corrupted inputs, such as 365 eligible days with 5 eligible leads, raise `inconsistentCounts`, and no ending is revealed. Normal derivation cannot produce such a state, checked over 10,000 random event sets.

**RG-14: drafts stay on the device**

A draft is never written to the outbox and never produces an event. The editor shows the D26 notice. Finishing creates a revision and deletes the draft.

**RG-15: environments per configuration**

A CI check reads the generated entitlements. Debug and Internal Beta name the staging container. Production names the release container. Internal Beta uses `aps-environment = production`.

**RG-16: build configuration guard**

A Production archive containing any `TestPolicy`, or any string marked "PLACEHOLDER", fails the `release` workflow. An Internal Beta archive containing both passes, and shows the Beta badge and the list of test policies in Diagnostics.

**RG-17: the schema stays a candidate**

`cloudkit-schema` imports the `.ckdb` file into the staging development environment, and exports a copy that matches. No workflow contains a step that deploys to any production environment. Deployment to production is done only by hand in the CloudKit Console, at the stages listed in SYNC_SPEC §2.
