# Phase 0 and Phase 1 Checklist

Status: revision 3, December 24, 2026 (amended after audit 2; see AMENDMENTS_R3.md). For review. Nothing here is started until the plan revision is approved.

Each item is done only when its check passes.

---

## Phase 0: Foundation

### Apple (on the web, from Windows)

- [ ] Confirm T1 (iOS 18) and T2 (bundle and container IDs).
- [ ] Register the App ID `com.krowsingre.everlight` with the iCloud (CloudKit) and Push Notifications capabilities.
- [ ] Create the iCloud containers `iCloud.com.krowsingre.everlight` (release) and `iCloud.com.krowsingre.everlight.staging` (staging), and attach both to the App ID (plan §2.5).
- [ ] Create a CloudKit management token in the CloudKit Console and store it as the GitHub secret `CK_MANAGEMENT_TOKEN`, for the `cloudkit-schema` workflow.
- [ ] Create the App Store Connect app record.
- [ ] Create an App Store Connect API key (Admin or App Manager) and store it as GitHub secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (base64).
- [ ] Store `APPLE_TEAM_ID` as a GitHub variable.
- [ ] Set up a TestFlight internal tester group containing the developer's Apple ID.

### Repository

- [ ] `project.yml`: app target (universal iPhone and iPad), unit test and UI test targets, a local dependency on `Packages/EverlightCore`, entitlements, Info.plist values, a version and build number scheme.
- [ ] Three build configurations, Debug, Internal Beta and Production (plan §2.6), each with its own entitlements file naming its container, the CloudKit service and the matching `aps-environment`.
- [ ] A "Beta" badge shown in Debug and Internal Beta builds.
- [ ] Background mode: remote notifications.
- [ ] A minimal SwiftUI app with a single screen and a Diagnostics screen.
- [ ] **Logging:** `Log` wrapper over `os.Logger` with the categories in plan §5.1, `privacy: .private` by default, and an allowlist for safe types.
- [ ] **Startup diagnostics:** the plan §5.3 fields that exist in Phase 0 (app, OS, device, build tools, iCloud account status, time zone). Fields that come later show "not yet available".
- [ ] Diagnostics export with a preview before sharing.

### CI

- [ ] `core-tests` (Linux): runs `swift test` on the package. In Phase 0 it holds a single smoke test.
- [ ] `content-validate` (Linux): runs the validator on `Content/`; in Phase 0 only checks that the folder exists.
- [ ] `app-build` (macOS): pinned Xcode version, pinned XcodeGen, `xcodegen generate`, builds for an iPhone and an iPad simulator, runs the app tests. No signing.
- [ ] `testflight` (macOS, manual or `beta/*` tag): **Internal Beta** configuration, cloud-managed signing via the API key, archive, export, upload, then polls App Store Connect until the build is processed or reports an error.
- [ ] `release` (macOS, `release/*` tag): **Production** configuration, with the Production guard (plan §2.6). In Phase 0 it only runs the guard against an empty app, which must pass.
- [ ] `cloudkit-schema` (macOS, manual): imports `CloudKit/schema/` into the staging container's development environment with `xcrun cktool`; in Phase 0 an empty placeholder schema.
- [ ] Fallback signing steps (certificate and profile in a temporary keychain) documented in the workflow, disabled until needed.

### Phase 0 done when

- [ ] All six workflows pass.
- [ ] The Internal Beta build appears in TestFlight and installs on the developer's iPhone.
- [ ] The Diagnostics screen on the device shows the correct app version, build, configuration (Internal Beta), container (staging), OS, device model and time zone, and an accurate iCloud account status.
- [ ] The in-app diagnostic export, previewed on the device, shows the startup diagnostics with no private values. (Reading device logs directly would need a Mac, so the export is the check, O1.)
- [ ] The CloudKit Console (web) shows both containers, and the staging development environment shows the imported placeholder schema.

---

## Phase 1: Rules skeleton

Everything in this phase is pure Swift in `Packages/EverlightCore`, with tests running on Linux and macOS, plus screen shells in the app.

### Configuration

- [ ] `RulesConfig` with a field for every decision in DECISIONS.md that affects rules, each set to its `TestPolicy` value. Each test policy carries a `TestPolicy` marker so diagnostics can list them.
- [ ] The Production guard (plan §2.6) as a test that runs only for the Production configuration. It fails if any `TestPolicy` or placeholder content remains. Debug and Internal Beta list their test policies in Diagnostics instead.

### Time and calendar

- [ ] `FictionalCalendar`: months with lengths, loaded from content; checks the 366-day total; converts between game day and month/day.
- [ ] `LocalDate` value type (year, month, day) with Gregorian arithmetic, independent of time zones.
- [ ] `Clock` protocol with a real clock and a test clock (a settable instant and time zone).
- [ ] `realDayIndex`, `gameDay(at:)` and `gameDayNow` per STATE_MODEL §2.3.
- [ ] Tests: Feb 29 start, leap year crossing, both daylight-saving changes, date line in both directions, a repeated local date, launch after year end.

### Identities and events

- [ ] ID types: `PlaythroughID`, `DeviceID`, `EventID`, `EntryID` (UUID v5), `RevisionID`, `AssignmentID` (UUID v5), `ContentItemID`, `ContentRevision`.
- [ ] `HLC` with create and receive rules, total ordering, the persisted high-water mark, and launch recovery (SYNC_SPEC §3, §3.1).
- [ ] Pinned playthrough parameters (STATE_MODEL §2.1): `randomSeed`, `assignmentAlgorithmVersion`, `rulesVersion`, `contentPackID`, `contentPackVersion`, `calendarVersion`, with a registry that keeps every algorithm and calendar version selectable.
- [ ] `Event` with all common fields (STATE_MODEL §3.1) and every event type (§3.2); versioned, Codable payloads; an unknown-type case.
- [ ] Tests: HLC monotonicity, causality across two simulated devices, total-order determinism, round-trip encoding, unknown events stored but not applied, and RG-7 (HLC recovery).

### Derivation

- [ ] `deriveState(events:revisions:config:)`: dedupe, sort, fold. Pure, with no clock input.
- [ ] Day dimensions (STATE_MODEL §4) as calculated values, not stored flags.
- [ ] Counts (§6.1): completed, eligible, leads (current and eligible), play counter, streak.
- [ ] Recorded facts (STATE_MODEL §3.3): `recordedGameDay`, `recordedOrigin`, `recordedEligible` and `participationCredit`, computed when an event is created, validated when it is applied, and never recalculated.
- [ ] Rewind (STATE_MODEL §6.2): availability, the confirmation values (missed, days rewound, destination, extension, uses left), binding application of the confirmed shift, the parent-based chain, concurrent groups, merged requests and the reconciliation notice data (SYNC_SPEC §5.3).
- [ ] Replay status and keep or rewrite (§6.3).
- [ ] Leads at fixed days; the missing-lead list; restoration entry availability (§6.4).
- [ ] `resolveEnding` with integers, eligible leads derived as a subset of eligible days, the general integrity bounds, verification of each event's known chain, `EndingSnapshot`, and the reveal condition (§6.5, D25).
- [ ] Conflict rules in SYNC_SPEC §5.1 to §5.5 and §5.7, at the state level. Revisions are modelled as IDs and parent links; no real documents yet.
- [ ] Tests: every Rewind Time, Synchronization and Endings case in plan §7.1 that needs no UI or network; all 4,615 ending combinations; permutation tests on event sets; and the regression tests RG-1 to RG-6, RG-9 and RG-11 to RG-13 (AMENDMENTS_R3.md), each asserting the expected gameplay outcome, not just agreement between devices.

### Journal contracts (no persistence yet)

- [ ] `JournalEntry`, `EntryRevision`, `CardAssignment` and `ContentRef` types, with snapshots (STATE_MODEL §5, §7).
- [ ] `JournalDocument` format version 1: a manifest of ordered blocks (`text`, `drawing`), encoded and decoded as a package, with a round-trip test using a fake drawing payload.
- [ ] The displayed-revision rule with `conflictResolved` semantics, and conflict detection (§5.2), with tests including RG-2.
- [ ] Writing availability states (SYNC_SPEC §4.1), modelled at the state level, with RG-11.

### Content

- [ ] JSON schema in `Content/schema/`.
- [ ] Placeholder pack generator: 366 days, a placeholder 12-month calendar, a schedule with no collisions, 6 prompts per ordinary day, 26 events, 12 leads, 15 lead cards, 2 holidays, the 5 ending parts, and placeholder art. Every string is marked "PLACEHOLDER" so none can ship by mistake.
- [ ] `UniquePerDayProvider` and assignment creation with snapshots. `SeasonalDeckProvider` is **not** built.
- [ ] The lead-card permutation (`assignmentAlgorithmVersion` 1) with fixed test vectors, and RG-3.
- [ ] Validator with every check in plan §4.1 that applies to unique-per-day packs, and a release check that fails on any placeholder string.
- [ ] Tests: each content case in plan §7.1 that applies.

### Persistence and CloudKit contracts

- [ ] **Candidate** CloudKit schema (`Playthrough`, `Event`, `EntryRevision`, `AccountEvent`) written as code and as a `.ckdb` file in `CloudKit/schema/`, imported to the staging development environment by `cloudkit-schema`. It is **not** frozen. It is validated in Phases 2 and 3, and deployed to the release container only at release approval (SYNC_SPEC §2).
- [ ] Interfaces for the `CKSyncEngine` state store and the durable outbox (SYNC_SPEC §2.1), with a fake engine. The startup-reconciliation logic is tested with RG-10 against the fake.
- [ ] Mapping functions between engine types and record fields, with round-trip tests. No live CloudKit yet.

### App shells

- [ ] Screen shells for every screen in plan §6, driven by the engine and the placeholder pack through a test clock in debug builds. Writing is a plain text field stand-in until Phase 2.
- [ ] Startup diagnostics extended with the content pack, validator result, game day, rewind values, consistency checks and the list of active test policies.

### Simulations

- [ ] Scripted full-year players: perfect, typical, irregular, heavy rewinding, and two devices. Each asserts its ending, its counts and that no revision is lost.

### Phase 1 done when

- [ ] `core-tests` pass on Linux and macOS; `content-validate` passes on the placeholder pack; `app-build` passes.
- [ ] The app on the developer's iPhone walks through placeholder days using the debug test clock, and Diagnostics lists every active test policy.
- [ ] The candidate CloudKit schema is imported into the staging development environment, and its round trip matches.
- [ ] A short Phase 1 report lists what was built, test results, and any rule that needed a new decision.
