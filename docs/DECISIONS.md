# Open Decisions

Status: revision 3, December 24, 2026 (amended after audit 2; see AMENDMENTS_R3.md). Answers the audit's request for "a separate list of unresolved owner and author decisions".

Each decision belongs to someone:

- **Author:** the game's author, for story, theology and content.
- **Owner:** the project owner and developer, for gameplay rules and product scope.
- **Technical:** the developer, subject to audit.

Every **test policy** below is a placeholder used only so the engine can be built and tested. It is labelled `TestPolicy` in code, is not an approved rule, and must be replaced by the decided rule before release. The engine reads all of them from one `RulesConfig`, so changing a decision changes configuration, not engine code.

The column "Blocks" says which phase cannot finish until the decision is made.

Gameplay IDs D5, D7 and D14 are not used: those questions are story matters and appear in the author table as A1, A2 and A3 to A5.

---

## Decided by the owner

| ID | Decision | Date |
| --- | --- | --- |
| O1 | No Mac is used at any step. Every build, test, signing and upload runs in GitHub Actions; no option that needs a Mac (Xcode Cloud setup, a rented or cloud Mac) is planned. | 2026-12-24 |
| O2 | The code is developed in the public repository `Krowsingre/nevernight`, using GitHub's free public-repository runners. The repository is made private once the app is complete. No paid GitHub resources are used. After it goes private, builds run only within the free plan's included allowance. | 2026-12-24 |
| A | Daily prompts: **one card a night from seasonal decks** (decides D1, D2 and D3). Each season's deck is shuffled once per playthrough from the seed; each ordinary day takes the next card unlocked by that day. The player does not choose. Cards never repeat within a playthrough. Cards that mention later things unlock on a calendar day. Every device computes the same card for the same day, so offline devices cannot disagree. Make-ups and replays keep their own day's card. About 330 cards, plus spares. | 2026-12-24 |
| O3 | The author's unreleased content (prompts, events, leads, endings, art) lives only in the private repository `Krowsingre/nevernight-archive`, with GitHub Actions disabled. It never enters the public repository. From Phase 6, the public repository's release workflow fetches it with a read-only access token, limited to that repository and stored as a GitHub secret. Build logs print only IDs and counts, never content. Development uses placeholder content. | 2026-12-24 |

## Gameplay decisions (owner)

| ID | Decision | Options | Recommendation (not approved) | Test policy until decided | Blocks |
| --- | --- | --- | --- | --- | --- |
| D1 | **Decided (A, above).** How daily prompts are organized | Unique prompts per day (6 a day, about 1,956 prompts) / seasonal decks (about 360 cards) | Seasonal decks: about 82% less writing for the author | Unique per day, 6 a day (the last explicit answer) | 5, 6 |
| D2 | **Decided (A, above).** How the player gets one prompt on an ordinary day | See all six and choose / one at random / draw three and choose / other | Depends on D1 | Player chooses from all offered prompts | 5 |
| D3 | **Decided (A, above).** Seasonal deck rules, if D1 is decks. **Technical constraint (audit 2):** offers must be derived only from the playthrough seed, the day and the content, never from earlier selections, or two offline devices can offer different cards and drain the deck. "Draw three, keep one, return two" with no repeats depends on earlier selections, so with decks the owner must accept one of: cards may repeat within a season; each day gets a fixed pre-shuffled hand (about three times as many cards); or a different rule. | Can used cards return? What if fewer than three eligible cards remain? Are unlocks tied to world dates or to completed story? What if the player missed the unlocking event? Does a make-up use its own season's deck? Does a replayed day keep its original card? | Cards never return within a playthrough. Offer however many remain (at least one is guaranteed by validation). Unlocks tied to world dates. Make-ups use their own day's season. Replays keep the original card. | not used while D1 is unique per day | 5 |
| D4 | Lead card on a lead day | One card drawn at random from the 15 (literal reading) / a few to choose from | One drawn, as stated | One card per lead, drawn without replacement by a fixed per-playthrough permutation: lead *k* gets permutation position *k*, and 3 cards stay unused (STATE_MODEL §5.3). This is how the literal rule is implemented, and the same on every device. | 5 |
| D6 | What completes an event day and a holiday day | Writing an entry and pressing Finish / reading and pressing Finish / other | Writing and Finish, the same as other days | Writing a non-empty entry and pressing Finish, for every day type | 4 |
| D8 | When the ending is shown | As soon as Day 366 ends / when the player chooses after Day 366 / after a review screen of anything still eligible to finish | After Day 366 ends, with a review of outstanding eligible actions first | Available once Day 366 has ended | 5 |
| D9 | Rewind Time after Day 366 | Disabled once the year ends / still allowed | Disabled after Day 366; ordinary make-ups continue indefinitely | Disabled after Day 366 | 4 |
| D10 | Rewind Time and the streak | Rewind resets the streak / keeps the current streak / pauses it | Keep the historical streak; never credit days the player did not play | The streak continues from where it was; rewound days give no credit | 4 |
| D10b | Replay days and the streak | Does choosing "keep" on a replay day count as playing that day? | Yes, the player made an active choice on that day | Yes | 4 |
| D11 | Play counter | Does a day on which the player only made up old entries count as a day played? | Yes | Yes: any real date with at least one completion | 4 |
| D12 | An entry started before midnight and finished after | It counts for the day it was assigned, on time / it becomes a make-up / a short grace period | A grace period (for example, until 3:00 a.m.) if the entry was opened before midnight | Classified by the moment Finish is pressed (literal reading of "a day ends at midnight") | 4 |
| D13 | Travel across time zones | The device's current time zone (literal requirement) / a fixed home time zone chosen at start / a game time zone the player can change in settings | Keep the device's time zone, plus a rule that a date jump caused only by travel never creates a missed day | The device's current time zone, no travel forgiveness | 4 |
| D15 | Previous versions of rewritten or conflicting entries | Visible to the player / kept but hidden | Visible: a year of personal writing should always be recoverable | Kept and visible in a "Previous versions" list | 2 |
| D16 | Layout of a journal entry | Separate typed and handwritten sections / fixed notebook pages / ordered blocks of typing and handwriting / one free canvas | Ordered blocks | Ordered blocks (the storage format supports all four; see STATE_MODEL.md §5) | 2 (screen design only) |
| D17 | Handwriting on iPhone | View only / finger drawing allowed | Finger drawing allowed on iPhone, Apple Pencil on iPad | View only on iPhone; Pencil or finger on iPad | 2 |
| D18 | Two playthroughs started separately on two devices before either synced | The player chooses which one to continue, and the other is kept as an archive / the earlier one automatically continues | The player chooses; nothing is deleted | The earlier one continues; the later one is archived and shown to the player | 3 |
| D19 | Streak rewards | not yet designed | none | No rewards | 5 |
| D20 | A lead made up after Day 366 | It completes the restoration picture for the journal, without changing the ending / it does not change anything shown | Completes the picture; the ending stays as earned | Completes the picture; the ending is unchanged | 5 |
| D21 | Journal backup and export (new feature proposed by the audit) | Approve for release / defer / reject | Approve before public release: PDF and plain-text export of the player's own journal | Not in scope | 7 |
| D22 | Final name of Rewind Time | | | "Rewind Time" | 5 |
| D23 | An eligible entry, written before the cutoff, arrives after the ending was revealed | Re-resolve the ending from the larger eligible set and tell the player / keep the revealed ending | Re-resolve, with a short message. The eligible set only gains members (STATE_MODEL §6.5), but endings are not ranked, so this is a choice, not an automatic "upgrade" | Re-resolve and show a notice | 5 |
| D24 | Ending reveal when iCloud has not caught up | Wait for sync before revealing / reveal now, handle late entries per D23 | Reveal now, subject to D25 | Reveal now, subject to D25 | 5 |
| D25 | Ending reveal when writing it depends on is not available | Reveal only when every eligible lead day (and the restoration entry, if A2 requires it) has its writing available / reveal regardless | Reveal only when available; ordinary days may still be waiting | Reveal only when available (SYNC_SPEC §4.1) | 5 |
| D26 | Unfinished drafts on two devices | Device-only drafts (an unfinished entry on the iPhone is not on the iPad until finished) / synced drafts as separate, recoverable draft revisions, never counted as completions | Device-only drafts at first, with the limitation stated in the editor ("Drafts stay on this device until you press Finish"); synced draft revisions later | Device-only, with the notice | 2 |

## Story and content decisions (author)

| ID | Decision | Notes | Blocks |
| --- | --- | --- | --- |
| A1 | Lead order and out-of-order discovery | Leads fall on fixed calendar days. If a player misses Lead 3 and reaches Lead 4, Lead 4 still unlocks on its day (the literal reading). The author decides how each lead's text should read if an earlier one is missing, or whether any lead should wait for an earlier one. | 6 |
| A2 | Final restoration writing | Is it a separate journal entry, or part of the twelfth lead? Is it required for the true ending? Can it be written after Day 366? The engine treats it as an extra entry that does not count toward the 366 days, so no 367th day is ever required. | 5 |
| A3 | Fictional months | Names and lengths, totalling 366 days. | 6 |
| A4 | Seasons | Which fictional months belong to which season. | 6 |
| A5 | Easter and Christmas | A fixed in-game month and day for each. | 6 |
| A6 | Special ending | Confirmed as "the true ending plus something extra". The content holds the true ending once and a separate addition, so there is never a second copy of the canonical ending. | none |
| A7 | Who the player is | A villager, the Keeper of the Journal, or a traveller. | 6 |
| A8 | The map | A picture to look at, a map that fills in, or one players tap. | 5 |
| A9 | Letters, seals and artifacts | How they appear in the journal. | 5 |
| A10 | Recurring cast | Whether there is a set cast of characters. | 6 |
| A11 | Illustrations | Who creates them. | 6 |
| A12 | Theological review | Who checks the Christian and biblical content. | 6 |

## Technical decisions (developer, for audit)

| ID | Decision | Proposal | Blocks |
| --- | --- | --- | --- |
| T1 | Minimum OS | iOS / iPadOS 18 | 0 |
| T2 | Identifiers | Bundle id `com.krowsingre.everlight`; release iCloud container `iCloud.com.krowsingre.everlight`; staging container `iCloud.com.krowsingre.everlight.staging` for beta builds (plan §2.5) | 0 |
| T3 | Sync technology | A local store plus CloudKit `CKSyncEngine`, replacing SwiftData's automatic CloudKit mirroring (reasons in SYNC_SPEC.md §2). **Implemented with atomically written, file-protected JSON files instead of SwiftData:** the journal is an append-only set of immutable records that is always read whole to derive state, so a database adds nothing, and plain files can be tested without a Mac. Revisit if journals grow past a few megabytes. | 3 |
| T4 | Signing | Cloud-managed signing through an App Store Connect API key; fallback is a manually exported certificate and provisioning profile stored as CI secrets | 0 |
| T5 | Drafts | Moved to owner decision D26, because it affects what the player experiences across devices (audit 2, Finding 14) | n/a |
| T7 | Build configurations | Debug, Internal Beta, Production (plan §2.6): test policies and placeholder content are allowed and clearly labelled in Debug and Internal Beta, and prohibited in Production | 0 |
| T8 | CloudKit environments | Local fake sync for tests; the development environment for development-signed CI builds; the staging container (production environment) for TestFlight beta builds; the release container only for approved releases (plan §2.5) | 0 |
| T6 | Content authoring format for the author | A spreadsheet template converted to the JSON content pack by a validating tool | 6 |
