# Nevernight

Home of **The Chronicles of Everlight**, a year-long Christian fantasy journaling game for iPhone and iPad, by Krowsingre Publishing.

The project is in planning. No app code has been written yet.

## Documents

| File | What it holds |
| --- | --- |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | Every game rule decided so far, plus what is still open. Exported from the shared requirements doc on December 24, 2026. |
| [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md) | How the app will be built: stack, architecture, time rules, sync, logging, verification and phases. |

## For the auditor

These two documents are ready for an independent review before any code is written. Please check:

1. **Faithfulness.** Does the plan implement every rule in the requirements, and nothing the requirements do not state? Flag any feature, mechanic or assumption in the plan that has no basis in the requirements.
2. **Consistency.** Do the requirements contradict themselves anywhere? Do the plan's formulas (section 3.2 to 3.7) produce the outcomes the requirements describe, including the worked Rewind Time example and the endings table?
3. **Gaps.** Is any rule needed to build the app missing from both the requirements and the plan's open questions?
4. **Technical soundness.** Can SwiftData with CloudKit, PencilKit, XcodeGen and GitHub Actions deliver the plan as described, given that the developer works on Windows with no Mac? Are the sync design (section 3.8) and the time model (section 3.2) safe against offline edits on two devices, time zone changes and daylight saving?
5. **Scope.** Do phases 0 and 1 form a sensible skeleton that does not depend on the open questions?

Report each finding with the file, the section, what is wrong, and a concrete example of how it would fail.

## Ground rules for any code in this repository

- Every build includes logging and startup diagnostics.
- Only the requested tasks are coded. New code must have no issues, must not conflict with unchanged code, and the app as a whole must work after each change.
- No AI-generated story content or AI features in the app.
