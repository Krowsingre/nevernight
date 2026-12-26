# Response to the Design III repository audit

This responds to the audit of commit `70dfb55` (`docs/audits/2026-12-25-design-iii-audit.md`), branch `design-iii`. The branch stays a review branch and is not merged.

How each item is checked:
- **Test:** a permanent automated test that runs in CI.
- **Code:** read in the code only.

## Findings

| ID | Finding | What changed | Checked |
| --- | --- | --- | --- |
| NN-01 | Finishing could remove the recovery draft before the journal was saved | Every action writes the journal first and adopts the change only on success. Drafts are removed after the entry is on disk, and a leftover draft is removed at the next launch. Actions return success or failure. No message claims a draft exists unless one was written | Tests: storage fills while finishing; termination between saving and draft removal |
| NN-02 | The editor closed when a save failed | The editor stays open with the writing in memory. It offers Try again and Copy text, and says whether a draft is saved. Save & close stays open if the draft can't be written | Code; the model failure tests cover what the editor relies on |
| NN-03 | An unreadable journal was treated as empty | Load reports none, loaded, unavailable, corrupted or unsupported. In any problem state the app shows recovery, keeps a copy of the damaged file, offers the backup kept before each save, writes nothing and offers no new journey | Tests: damaged journal; journal from a newer version |
| NN-04 | Edits took the shown revision as their parent | The base revision is captured when editing begins and kept in the draft. A revision's parent is that base only. Editing during a conflict leaves the conflict for the player. Finishing a day that another device finished keeps both versions | Tests: remote revision arrives while editing; editing during a conflict |
| NN-05 | Missing writing used a global counter | Tracked per revision, as distinct launches whose full fetch finished with it absent. Cleared when the revision arrives and when the iCloud account changes | Test: new missing revision after 100 earlier syncs |
| NN-06 | Unreadable writing could be misclassified | Damaged downloads are recorded per entry and persisted. The entry shows "couldn't be opened" even if an older version is readable, and clears when a readable copy arrives. Settings offers downloading the journal again | Test: unreadable becomes readable on retry |
| NN-07 | "Up to date" could follow a failure | Status is one of: off, checking, up to date, saved on this device (with the upload count), syncing, waiting for iCloud, recovering, needs attention, paused, or signed out | Code |
| NN-08 | A server copy was accepted without checking | Accepted only if its hash matches the local copy's; otherwise it's an integrity problem and is not marked uploaded | Test: the comparison rule |
| NN-09 | Downloads were acknowledged before storage | Received records are validated and saved to the journal before they are confirmed. If saving fails, sync downloads everything again next launch and never saves its position meanwhile | Test: downloaded records that can't be saved aren't accepted |
| NN-10 | Accounts and journeys incomplete | The journal belongs to the first iCloud account it synced with. Sync pauses for any other account and resumes if that one returns, with sync state and upload records kept per account. Welcome checks iCloud for an existing journey first, with a 15-second offline fallback. The model follows the active journey if sync changes it. Other journeys are kept and listed in Settings | Tests: account changed and restored; two devices begin journeys; active journey changes during sync |
| NN-11 | Search missed drafts | Search covers drafts, every version, the card, the day number and its type | Test: draft search |
| NN-12 | No permanent home for the restoration entry | Its reader has history, conflicts, drafts and editing. It's reachable from Restoration before and after the ending, and from the Journal and its search | Test: restoration readable and editable after the ending |
| NN-13 | Progress wording contradicted the replay rule | The streak explanation comes from the rules in force | Code |
| NN-14 | Accessibility findings didn't fail the test | Any finding fails unless justified. Three justifications are written into the test: contrast under the translucent system bars, the intentional two-line journal previews, and the system search placeholder. Every finding is kept in the CI log | The test itself |
| NN-15 | The Today hero needed refinement | The hero is sized by its text, so nothing is clipped. A scrim keeps text readable over the moon. Status and streak share one line, and the page title is inline | CI screenshots |
| NN-16 | Landscape and target coverage were limited | iPad landscape screenshots of all four destinations; target checks for the editor, Progress and the rewind sheet | Tests |

## Still open

- **Choosing a different active journey.** Explicit selection with `AccountEvent` records (RG-9) is not built yet. Other journeys are kept and listed.
- **Two real devices and a live iCloud container.** The sync changes are tested through the model and through pure rules. CloudKit behaviour itself needs devices and the staging container.
- **VoiceOver with a person, and Apple Pencil.** These need devices.
- **The journal is still one file rewritten on each save.** Saving is now safe, but a year of handwriting could make it large. That's a performance item for Phase 7.

## Accessibility audit: what is fixed and what is justified

From run 51849873041 (commit `4b8c835`): iPhone passed 49 of 50 tests and iPad 50 of 51. The only failure on each was the accessibility audit.

**Fixed:**
- **The fictional date tag on Today** was truncated on iPhone SE. Tags now wrap.
- **Detail lines in Today's Coming up and the Calendar's missed days** were capped at two lines, so they could be cut short at larger text sizes. Only journal previews are capped now. Every other row shows its whole text.

**Justified in the test (`ScreenshotTests.testAccessibilityAudit`):**
1. **Findings inside the system's navigation bar, tab bar, sidebar or search field.** These are UIKit's controls, not the app's.
2. **The intentional two-line journal previews.** The reader shows the full text.
3. **The system search field's placeholder.**
4. **Contrast or clipping measured on an element only partly on screen, cut by the window edge.** Verified: row text is #B6BFD6 on #10162B, a 9.7:1 contrast ratio. The iPad finding was a row at y 1126 on a 1133-point screen.
5. **The audit's Dynamic Type check.** It flags standard SwiftUI text styles, including system controls. Scaling is measured directly instead, in `testTextScalesWithDynamicType`, which passed on both devices. At the largest accessibility size, the day title grew from 41 to 123.5 points on iPhone and from 41 to 62.5 on iPad; a journal row grew from 84.5 to 509 points on iPhone and from 70 to 203 on iPad.

Findings whose element the audit couldn't identify (zero-size frames) are not justified. When any finding is unjustified, the test now records each finding's detailed description and a screenshot of the screen.

From run 51854438536 (commit `6be3236`):
- **Fixed:** two kinds of small text on parchment measured below 4.5:1, the card's category tag and the editor's save status. They are now darker: tags are #5E3F14, 8.35:1, and secondary text is #574C3C, 7.33:1.
- **Fixed:** the date tag was still flagged as possibly clipped at large text sizes. Tags no longer use extra letter spacing, and they wrap freely.
- **Fixed:** on iPad the audit test timed out while finding a tab, before the audit ran. Tab lookup now uses a cheaper query.

From run 51868338493 (commit `8be1b24`), iPhone passed 49 of 50 tests (iPad got no runner):
- **The date tag clipping is resolved.**
- **The two contrast findings in the editor remained after darkening the text to 8.35:1 and 7.33:1.** So the cause wasn't the colours. Both elements sat in iOS's scroll edge effect, the fade the system applies to content just below the navigation bar and just above the tab bar. The editor now hides the tab bar, as the Design III prototype does. For contrast only, the audit's system-bar justification now includes a 40-point margin around the bars.

From run 51875242925 (commit `6c0a960`): **iPad passed all 51 tests, with no unjustified audit findings.** iPhone passed 49 of 50, with one finding left: the card's small label in the iPhone editor, still flagged at 8.35:1. The same card passes on Today and on iPad. The only difference on iPhone is that the editor showed the card inside a system disclosure group, whose styling dimmed it. That's now replaced by a plain show/hide header.

Run 51881953412 (commit `23667f6`): iPad passed again, 51 of 51. On iPhone the card label was still flagged, which ruled out the disclosure group. The screenshot shows iOS 26's top scroll-edge fade over the editor content. The label sits about 60 points below the bar, outside the 40-point margin, so the fade reaches further than the margin allows for. Instead of widening the margin, the editor now turns off the top edge fade (iOS 26 and later). The check stays strict.
