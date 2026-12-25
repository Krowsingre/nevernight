# Phase 0 and Phase 1 Checklist

Status: revision 2, December 24, 2026. For review. Nothing here is started until the plan revision is approved.

Each item is done only when its check passes.

---

## Phase 0: Foundation

### Apple (on the web, from Windows)

- [ ] Confirm T1 (iOS 18) and T2 (bundle and container IDs).
- [ ] Register the App ID `com.krowsingre.everlight` with the iCloud (CloudKit) and Push Notifications capabilities.
- [ ] Create the iCloud container `iCloud.com.krowsingre.everlight` and attach it to the App ID.
- [ ] Create the App Store Connect app record.
- [ ] Create an App Store Connect API key (Admin or App Manager) and store it as GitHub secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (base64).
- [ ] Store `APPLE_TEAM_ID` as a GitHub variable.
- [ ] Set up a TestFlight internal tester group containing the developer's Apple ID.

### Repository

- [ ] `project.yml`: app target (universal iPhone and iPad), unit test and UI test targets, a local dependency on `Packages/EverlightCore`, entitlements, Info.plist values, a version and build number scheme.
- [ ] `App/Everlight/Everlight.entitlements`: iCloud container, CloudKit service, `aps-environment`.
- [ ] Background mode: remote notifications.
- [ ] A minimal SwiftUI app with a single screen and a Diagnostics screen.
- [ ] **Logging:** `Log` wrapper over `os.Logger` with the categories in plan §5.1, `privacy: .private` by default, and an allowlist for safe types.
- [ ] **Startup diagnostics:** the plan §5.3 fields that exist in Phase 0 (app, OS, device, build tools, iCloud account status, time zone). Fields that come later show "not yet available".
- [ ] Diagnostics export with a preview before sharing.

### CI

- [ ] `core-tests` (Linux): runs `swift test` on the package. In Phase 0 it holds a single smoke test.
- [ ] `content-validate` (Linux): runs the validator on `Content/`; in Phase 0 only checks that the folder exists.
- [ ] `app-build` (macOS): pinned Xcode version, pinned XcodeGen, `xcodegen generate`, builds for an iPhone and an iPad simulator, runs the app tests. No signing.
- [ ] `testflight` (macOS, manual or `release/*` tag): cloud-managed signing via the API key, archive, export, upload, then polls App Store Connect until the build is processed or reports an error.
- [ ] Fallback signing steps (certificate and profile in a temporary keychain) documented in the workflow, disabled until needed.

### Phase 0 done when

- [ ] All four workflows pass.
- [ ] The build appears in TestFlight and installs on the developer's iPhone.
- [ ] The Diagnostics screen on the device shows the correct app version, build, OS, device model and time zone, and an accurate iCloud account status.
- [ ] Console logs from the device show the startup diagnostics, with no private values.
- [ ] The CloudKit Console shows the container in the development environment.

---

## Phase 1: Rules skeleton

Everything in this phase is pure Swift in `Packages/EverlightCore`, with tests running on Linux and macOS, plus screen shells in the app.

### Configuration

- [ ] `RulesConfig` with a field for every decision in DECISIONS.md that affects rules, each set to its `TestPolicy` value. Each test policy carries a `TestPolicy` marker so diagnostics can list them.
- [ ] A test that fails if a release build configuration still contains any `TestPolicy`. It is skipped in debug.

### Time and calendar

- [ ] `FictionalCalendar`: months with lengths, loaded from content; checks the 366-day total; converts between game day and month/day.
- [ ] `LocalDate` value type (year, month, day) with Gregorian arithmetic, independent of time zones.
- [ ] `Clock` protocol with a real clock and a test clock (a settable instant and time zone).
- [ ] `realDayIndex`, `gameDay(at:)` and `gameDayNow` per STATE_MODEL §2.3.
- [ ] Tests: Feb 29 start, leap year crossing, both daylight-saving changes, date line in both directions, a repeated local date, launch after year end.

### Identities and events

- [ ] ID types: `PlaythroughID`, `DeviceID`, `EventID`, `EntryID` (UUID v5), `RevisionID`, `AssignmentID` (UUID v5), `ContentItemID`, `ContentRevision`.
- [ ] `HLC` with create and receive rules, plus total ordering (SYNC_SPEC §3).
- [ ] `Event` with all common fields (STATE_MODEL §3.1) and every event type (§3.2); versioned, Codable payloads; an unknown-type case.
- [ ] Tests: HLC monotonicity, causality across two simulated devices, total-order determinism, round-trip encoding, unknown events stored but not applied.

### Derivation

- [ ] `deriveState(events:revisions:config:)`: dedupe, sort, fold. Pure, with no clock input.
- [ ] Day dimensions (STATE_MODEL §4) as calculated values, not stored flags.
- [ ] Counts (§6.1): completed, eligible, leads (current and eligible), play counter, streak.
- [ ] Rewind: availability, the confirmation values (missed, days rewound, destination, extension, uses left), acceptance or supersession, recalculation of the target at the event's position (STATE_MODEL §6.2, SYNC_SPEC §5.3).
- [ ] Replay status and keep or rewrite (§6.3).
- [ ] Leads at fixed days; the missing-lead list; restoration entry availability (§6.4).
- [ ] `resolveEnding` with integers, the integrity check, and `EndingSnapshot` (§6.5).
- [ ] Conflict rules in SYNC_SPEC §5.1 to §5.5 and §5.7, at the state level. Revisions are modelled as IDs and parent links; no real documents yet.
- [ ] Tests: every Rewind Time, Synchronization and Endings case in plan §7.1 that needs no UI or network; all 4,615 ending combinations; permutation tests on event sets.

### Journal contracts (no persistence yet)

- [ ] `JournalEntry`, `EntryRevision`, `CardAssignment` and `ContentRef` types, with snapshots (STATE_MODEL §5, §7).
- [ ] `JournalDocument` format version 1: a manifest of ordered blocks (`text`, `drawing`), encoded and decoded as a package, with a round-trip test using a fake drawing payload.
- [ ] The displayed-revision rule and conflict detection (§5.2), with tests.

### Content

- [ ] JSON schema in `Content/schema/`.
- [ ] Placeholder pack generator: 366 days, a placeholder 12-month calendar, a schedule with no collisions, 6 prompts per ordinary day, 26 events, 12 leads, 15 lead cards, 2 holidays, the 5 ending parts, and placeholder art. Every string is marked "PLACEHOLDER" so none can ship by mistake.
- [ ] `UniquePerDayProvider` and assignment creation with snapshots. `SeasonalDeckProvider` is **not** built.
- [ ] Validator with every check in plan §4.1 that applies to unique-per-day packs, and a release check that fails on any placeholder string.
- [ ] Tests: each content case in plan §7.1 that applies.

### Persistence and CloudKit contracts

- [ ] CloudKit record type definitions (`Playthrough`, `Event`, `EntryRevision`) written as code and as a schema document for review. Frozen at the end of Phase 1.
- [ ] Mapping functions between engine types and record fields, with round-trip tests. No live CloudKit yet.

### App shells

- [ ] Screen shells for every screen in plan §6, driven by the engine and the placeholder pack through a test clock in debug builds. Writing is a plain text field stand-in until Phase 2.
- [ ] Startup diagnostics extended with the content pack, validator result, game day, rewind values, consistency checks and the list of active test policies.

### Simulations

- [ ] Scripted full-year players: perfect, typical, irregular, heavy rewinding, and two devices. Each asserts its ending, its counts and that no revision is lost.

### Phase 1 done when

- [ ] `core-tests` pass on Linux and macOS; `content-validate` passes on the placeholder pack; `app-build` passes.
- [ ] The app on the developer's iPhone walks through placeholder days using the debug test clock, and Diagnostics lists every active test policy.
- [ ] The CloudKit record types are reviewed and frozen.
- [ ] A short Phase 1 report lists what was built, test results, and any rule that needed a new decision.
