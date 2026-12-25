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
| [docs/AMENDMENTS_R3.md](docs/AMENDMENTS_R3.md) | Revision 3: each audit 2 correction, the documents changed and its regression test |
| [docs/audits/](docs/audits/) | Audit reports |

## For the auditor: review round 3

Revision 3 makes targeted amendments for the audit of commit `5ed7ac8` (`docs/audits/2026-12-24-audit-2.md`). It is not a rewrite. Start with **docs/AMENDMENTS_R3.md**, which lists, for each of the 17 corrections, the documents changed and the regression test that must prove it.

Please check:

1. **The counterexample.** With binding rewinds and recorded eligibility (STATE_MODEL §3.3, §6.2), can any ordering of arrivals still make an eligible day ineligible, or change a confirmed rewind?
2. **Rewind uses.** Does the parent-based chain (STATE_MODEL §6.2) keep uses at 6 or fewer, and count overlapping offline requests once, in every ordering?
3. **Revision display.** Can a `conflictResolved` event ever hide writing made after it (STATE_MODEL §5.2)?
4. **Lead cards.** Is the seeded permutation (STATE_MODEL §5.3) free of order dependence?
5. **Sync durability.** Do SYNC_SPEC §2.1, §3.1 and §4.1 close the interruption, recovery and missing-writing gaps?
6. **Deployment.** Do the staging container and the three build configurations (plan §2.5, §2.6) work for TestFlight testing with no Mac at any step (DECISIONS O1)?
7. **New problems.** Did any amendment introduce a new contradiction?

Report each finding with the file, the section, what is wrong, and a concrete case where it fails.

## Ground rules for any code in this repository

- Every build includes logging and startup diagnostics.
- Only the requested tasks are coded. New code must have no issues, must not conflict with unchanged code, and the app as a whole must work after each change.
- No AI-generated story content or AI features in the app.
- No unapproved gameplay mechanic is implemented except as a labelled test policy.
- No change to a player's writing is ever destructive.
