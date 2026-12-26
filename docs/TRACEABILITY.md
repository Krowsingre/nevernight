# Requirements Traceability

Status: revision 3, December 24, 2026 (amended after audit 2; see AMENDMENTS_R3.md). Each row links one rule in REQUIREMENTS.md to where it is designed and how it is tested.

**Status key:**

- **Stated:** a rule given by the owner or author, implemented as stated.
- **Test policy:** the rule is open, and the engine uses a labelled placeholder (DECISIONS.md).
- **Open:** a content or design decision with no engine behaviour yet.

"Designed in" means the behaviour is specified there. It is **not** evidence that the behaviour is correct. Correctness is shown only by the tests in the "Tested by" column, which do not exist yet.

| ID | Requirement | Designed in | Tested by | Status |
| --- | --- | --- | --- | --- |
| R1 | A year-long journaling game app | Plan §1 | Full-year simulations (plan §7.1) | Stated |
| R2 | The player is the author; prompts are written in advance | Plan §4.1 (content is data); no AI | Content validator | Stated |
| R3 | The card used appears beside its entry automatically | STATE_MODEL §5.3, §7 (snapshots) | Content: changed wording, removed card | Stated |
| R4 | iPhone and iPad | Plan §1, §1.1 | UI smoke tests on both simulators | Stated |
| R5 | Typing and Apple Pencil handwriting | Plan §1.1; STATE_MODEL §5.1 | JournalDocument round trip; Phase 2 editor tests | Stated; D16, D17 open |
| R6 | Journals consistent on the same Apple ID | SYNC_SPEC | Permutation and conflict tests; RG-2, RG-7 to RG-11; Phase 3 TestFlight tests on the staging container | Stated |
| R7 | The year starts when the player starts and runs 366 game days | STATE_MODEL §2 | Calendar tests | Stated |
| R8 | Fictional months | STATE_MODEL §2; plan §4.1 | Calendar validator (366 total) | Stated; names and lengths A3 |
| R9 | A day ends at midnight in the player's time zone | STATE_MODEL §2.3 | DST, date line and repeated-date tests | Stated; travel policy D13 |
| R10 | The world calendar moves every real day; the player can miss days | STATE_MODEL §2.3, §4 | Offline-30-days test | Stated |
| R11 | Play counter separate from the world calendar | STATE_MODEL §6.1 | Counter tests | Stated; make-up-only days D11 |
| R12 | Seasons follow the fictional calendar | STATE_MODEL §2.3 | Calendar tests | Stated (wording corrected after audit); month-to-season map A4 |
| R13 | Missed days can be made up, with no limit; optional | STATE_MODEL §4, §6.1 | Make-up tests | Stated |
| R14 | Make-ups on or before Day 366 count for the ending; later ones for completion only | STATE_MODEL §3.3, §6.1, §6.5; SYNC_SPEC §5.6 | Endings tests (final lead after Day 366, delayed sync); RG-1 | Stated |
| R15 | A missed day never made up is lost | STATE_MODEL §4 | Ending counts | Stated |
| R16 | One mode only | Plan (no mode setting) | n/a | Stated |
| R17 | Rewind Time: 6 uses, covers all missed days, confirm with count | STATE_MODEL §6.2; SYNC_SPEC §5.3 | Rewind tests (six, seventh, no missed days); RG-5, RG-6 | Stated; the confirmation also shows days rewound (audit #10) |
| R18 | Rewind shifts back to the first missed day; nothing skipped; year ends later | STATE_MODEL §6.2 | Day 7 → Day 5 example; one day far back | Stated |
| R19 | Replayed days offer keep or rewrite | STATE_MODEL §6.3; §5.2 | Replay tests | Stated |
| R20 | Rewind Time after Day 366 | STATE_MODEL §6.2 | Rewind-after-366 test | Test policy D9 |
| R21 | The calendar view shows upcoming specials and missed days | Plan §6 | UI smoke test | Stated |
| R22 | Streak of consecutive days played; make-ups don't count | STATE_MODEL §3.3, §6.1 | Streak tests; RG-12 | Stated; rewind effect D10, replay D10b |
| R23 | Streak rewards | RulesConfig | n/a | Open D19 |
| R24 | Six prompts a day, for now | Plan §4.1 (UniquePerDayProvider) | Content validator | Test policy D1 |
| R25 | How one prompt is picked | STATE_MODEL §5.3 | Assignment tests | Test policy D2 |
| R26 | A special replaces that day's journal entry | STATE_MODEL §4 (day type) | Schedule tests | Stated |
| R27 | What completes an event or holiday | RulesConfig | Completion tests | Test policy D6 |
| R28 | 26 events every two weeks, 12 leads monthly, 2 holidays, on the game calendar | Plan §4.1 | Schedule validator | Stated; holiday dates A5 |
| R29 | No two specials on the same day | Plan §4.1 | Two-specials validator test | Stated |
| R30 | Twelve leads in a fixed order; each a piece of history and a picture piece | STATE_MODEL §6.4 | Lead tests | Stated; out-of-order story handling A1 |
| R31 | A lead card drawn from a shared deck of 15; 3 go unused | STATE_MODEL §5.3; SYNC_SPEC §5.2 | Lead deck tests; RG-3 | Stated (seeded permutation) |
| R32 | Writing the entry unlocks the lead; leads are never handed out | STATE_MODEL §6.4 | Lead tests | Stated |
| R33 | At the final lead, missing leads are listed and can be made up | STATE_MODEL §6.4 | Missing-lead test | Stated |
| R34 | The player writes the restoration and what it means | STATE_MODEL §6.4; plan §6 | Restoration entry test | Stated; details A2 |
| R35 | No guessing the mystery | Plan (no feature) | n/a | Stated |
| R36 | Five endings decided by restoration and days completed | STATE_MODEL §6.5 | 4,615 combinations; boundary tests | Stated |
| R37 | The special ending is the true ending plus something extra | Plan §4.1 | Ending content validator | Stated (A6) |
| R38 | One true ending; the tracker is leads plus days | STATE_MODEL §6.5 | Endings tests | Stated |
| R39 | When the ending is shown | STATE_MODEL §6.5 | Reveal tests | Test policy D8, D23, D24 |
| R40 | The author writes the prompts, events, leads and endings | Plan §4.1; content is data | Validator | Stated; authoring format T6 |
| R41 | No AI-written story or AI features | Plan rules | n/a | Stated |
| R42 | Logging and startup diagnostics in every build | Plan §5 | Diagnostics and privacy tests | Stated (developer standard) |
| R43 | Player identity, map, letters and seals, cast, illustrations, theology review | DECISIONS A7–A12 | n/a | Open |
| R44 | No Mac at any step; everything is built in GitHub | Plan §2 (O1) | CI workflows; RG-15 to RG-17 | Stated (owner) |
| R45 | Code developed in the public repository, made private when complete; no paid GitHub resources | Plan §2.4 (O2) | n/a | Stated (owner) |
| R46 | The author's content lives only in the private `nevernight-archive` | Plan §3, §8 Phase 6 (O3) | Phase 6 release workflow check: no content strings in public logs | Stated (owner) |
