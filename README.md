# Nevernight

Home of **The Chronicles of Everlight**, a year-long Christian fantasy journaling game for iPhone and iPad, by Krowsingre Publishing.

The project is in planning. No app code has been written yet.

## Documents

| File | What it holds |
| --- | --- |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | Every game rule decided so far, plus what is still open |
| [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md) | How the app will be built: stack, build setup, architecture, logging, verification, phases, and the audit response table |
| [docs/STATE_MODEL.md](docs/STATE_MODEL.md) | Game state and journal revision model |
| [docs/SYNC_SPEC.md](docs/SYNC_SPEC.md) | Offline synchronization and conflict resolution |
| [docs/DECISIONS.md](docs/DECISIONS.md) | Unresolved owner, author and technical decisions, with the test policies used meanwhile |
| [docs/PHASE_0_1_CHECKLIST.md](docs/PHASE_0_1_CHECKLIST.md) | Detailed checklist for Phases 0 and 1 |
| [docs/TRACEABILITY.md](docs/TRACEABILITY.md) | Each requirement, where it is designed and how it is tested |
| [docs/audits/](docs/audits/) | Audit reports |

## For the auditor: review round 2

Revision 2 answers the audit of commit `d5136ab` (`docs/audits/2026-12-24-audit-1.md`), which asked for six deliverables. The list below shows where each one is:

1. A revised plan addressing every finding: IMPLEMENTATION_PLAN.md, with the mapping in §9
2. Unresolved decisions: DECISIONS.md
3. The sync and conflict specification: SYNC_SPEC.md
4. The game-state and journal revision model: STATE_MODEL.md
5. The Phase 0 and 1 checklist: PHASE_0_1_CHECKLIST.md
6. The traceability table: TRACEABILITY.md

Please check:

1. **Coverage.** Is each of the 33 audit requirements actually resolved where §9 says it is?
2. **Faithfulness.** Is any undecided rule treated as decided anywhere? Every undecided rule should appear only as a labelled test policy.
3. **Convergence.** Do the rules in SYNC_SPEC.md §5 make derived state order-independent, with no writing lost, in every case, including ones not listed?
4. **Rewind and endings.** Are concurrent rewinds limited to six accepted uses in all orderings? Can a late sync or post-Day-366 make-up ever change ending eligibility wrongly?
5. **Technical choices.** Is CKSyncEngine (T3) the right replacement for SwiftData's automatic CloudKit mirroring? Is the cloud-managed signing plan (plan §2.2) workable from Windows?
6. **Readiness.** Can Phase 0 and Phase 1 proceed as written?

Report each finding with the file, the section, what is wrong, and a concrete case where it fails.

## Ground rules for any code in this repository

- Every build includes logging and startup diagnostics.
- Only the requested tasks are coded. New code must have no issues, must not conflict with unchanged code, and the app as a whole must work after each change.
- No AI-generated story content or AI features in the app.
- No unapproved gameplay mechanic is implemented except as a labelled test policy.
- No change to a player's writing is ever destructive.
