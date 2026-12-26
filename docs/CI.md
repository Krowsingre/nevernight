# Continuous integration

Everything is built and tested on GitHub's hosted runners. There is no Mac in the
workflow at any step.

## Workflows

| Workflow | Runs on | What it does |
|---|---|---|
| `app-build` | pushes (not docs-only), fork pull requests, manual | Entitlements and source guard (Linux), then iPhone and iPad simulator tests (one macOS job each, one after the other), then a Production build with the source guard |
| `core-tests` | changes under `Packages/` | Engine tests on Linux and macOS |
| `content-validate` | changes under `Content/` | Content pack validation |
| `testflight` | manual, or a `beta/*` tag | Signed Internal Beta upload, only for contents that passed both devices |
| `release`, `cloudkit-schema` | manual (and `release/*` tags) | Not part of routine CI |

## Avoiding duplicate runs

- **Pull requests.** A pull request from a branch in this repository is already
  tested by that branch's push run, so `app-build` runs only for pull requests from
  forks. A fork pull request always runs every device.
- **Identical contents.** Before the macOS jobs, `Tools/ci/prior_pass.py` asks the
  GitHub API whether an earlier `app-build` run, from a push or manual run in this
  repository in the last 7 days, passed that device on a commit with the identical
  Git tree. The tree includes the code, content, project and workflow files (and so
  the pinned Xcode and XcodeGen versions). If it did, that device's job is skipped
  and the log names the run it relied on. A skipped job reports as passing to
  branch protection. A merge that changes anything has a new tree and runs in full.
  Any lookup error means a full run.
- **What is not compared.** The hosted macOS runner image can change within the
  7 days and cannot be checked without holding a macOS runner. Each job prints its
  image version (`Tool versions` step), and the 7-day limit bounds the drift.
- **Forcing a full run.** Actions, then app-build, then Run workflow, with "Run every
  device even if these contents already passed" ticked.
- **Production guard, core tests, content validation** are never skipped by this.

## Cancelled or failed infrastructure jobs

GitHub cancels a job that gets no macOS runner in time. Restart it with
**Re-run failed jobs** on that run. Do not push a new commit to restart a run.

## Accessibility audit timeouts

A screen whose audit does not complete fails the test; it is never counted as a
pass. Each audit attempt's duration is written to the audit report, and when both
attempts time out, each audit type is timed on its own (for diagnosis only, the
screen still fails) to find the slow check.

Measured so far: on iPad the Today audit took about 52 seconds in every passing
run, against about 7 seconds for Journal. In run 51899384823 both Today attempts
stopped after about 15 seconds each with "Audit failed to complete in time".
