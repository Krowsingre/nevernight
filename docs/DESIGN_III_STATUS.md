# Design III integration status

Branch `design-iii`, based on `phase-0`. Not merged into `main`; it is for review. See also `AUDIT_4_RESPONSE.md` for the fixes made after the Design III audit. This maps the integration requirements to the code and says how each was checked.

How each item was checked:
- **CI:** an automated test or a CI screenshot, on the iPhone SE (3rd generation) and iPad mini (A17 Pro) simulators.
- **Code:** read in the code only.

| # | Requirement | Where | Checked |
| --- | --- | --- | --- |
| 1 | No card chooser; one card a night from the seasonal deck (decision A) | `PromptCard`, `Dealer` | Code: there is no chooser anywhere. CI: engine dealing tests |
| 2 | Streak on Today; Progress figures | `TodayHero`, `ProgressSheet`, `Engine.present` (longest streak, projected year end, written-ahead days) | CI: screenshots, engine and model tests |
| 3 | No manual time advancement in any build; injected test clock; retired offset ignored | `AppClock`, `GameModel.retiredOffsetKey`, `GameModelTests` | CI: midnight, spring forward, fall back, suspension, reopening, make-up and rewind tests. Code: no clock control in any build |
| 4 | Today, Journal, Calendar, Restoration; Settings separate; tabs on iPhone, sidebar on iPad | `MainTabs`, `ScreenToolbar` | CI: screenshots |
| 5 | Today layout, with seasonal scenery that is not hardcoded | `TodayView`, `SceneArt` (`SceneStyle.forSeason`, author art via `scene-season-N`) | CI: screenshots |
| 6 | Mixed-media editor | `EntryEditorView` | CI: screenshots, draft-recovery test. Code: undo and redo |
| 7 | Journal search, filters, versions, conflicts, sync problems | `JournalView`, `EntryReaderView` | CI: screenshots, conflict-resolution test |
| 8 | Calendar, rewind confirmation with the revised end date, history, reconciliation notices, written-ahead explanation | `CalendarView`, `RewindSheet`, `Engine.reconciliations` | CI: screenshots, engine test RG-6 |
| 9 | Restoration all year; pieces open their history and entry | `RestorationView`, `LeadSheet` | CI: screenshots |
| 10 | Design system: colours, type, spacing, radii, components | `Theme.swift` | Code: text uses Dynamic Type styles. CI: largest-text screenshots |
| 11 | Verification | `ScreenshotTests`, `LaunchTests`, `GameModelTests` | See below |
| 12 | Repository: docs merged, prototypes kept outside the app target | `docs/mockups/design-iii`; sample journeys only in Debug builds (`UITestScenario`) | Code: the guard checks Production builds |

## Verification (item 11)

| Check | Result |
| --- | --- |
| iPhone and iPad layouts | CI screenshots of every main screen at both sizes |
| Portrait and landscape | iPad landscape screenshots. The iPhone is portrait only (project setting) |
| Dynamic Type | Screenshots at accessibility XL. Two-column layouts become one column at accessibility sizes |
| VoiceOver | Apple's automated accessibility audit runs on each main screen and the editor. It fails on any finding that isn't covered by a justification written in the test. **Not yet checked by a person with VoiceOver on a device** |
| 44-point targets | Test passes for every button the app draws. System bar items are skipped, because UIKit gives them 44-point touch areas |
| Long prompts and long entries | Screenshots, using Debug-only long sample text |
| Software keyboard | Screenshots with the keyboard showing. Editor actions stay on the page |
| Apple Pencil | **Needs a device.** The PencilKit canvas accepts finger and Pencil input; the simulator can't simulate a Pencil |
| Offline | The journal is local first, and CI runs with iCloud off. **Real offline-then-sync needs devices and iCloud** |
| Draft recovery | UI test: type, close, relaunch, the draft is back |
| Conflicting revisions | UI test: choose a version; the banner clears and both versions stay in history |

## Not part of this branch
- Streak rewards, until the owner decides them.
- Author art and real content (Phase 6, from the private archive).
- Restoration picture art: the drawn scene stands in for it.
