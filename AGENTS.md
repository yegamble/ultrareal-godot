# Rules for engineers and agents

Read `ARCHITECTURE.md` and `docs/PROTOCOL.md` first. They are the contract.

## Workflow

- Work on a feature branch (`feat/<area>-<topic>`), never directly on `main`.
- **Commit often**: one small, verified, logically complete step per commit.
  Conventional prefixes (`feat:`, `fix:`, `test:`, `perf:`, `docs:`, `ci:`, `build:`).
- Open a pull request early; push as you go. `main` only changes through PRs with green CI.
- Before merging: rebase on current `main`, run the full local test suite, and
  **fix whatever the merge broke, including tests outside your area**. Never
  merge red, never disable or delete a failing test to get green; if a test is
  wrong, fix the test and say why in the commit.
- Squash-merge, delete the branch.
- Every behavior change comes with tests. Every bug fix comes with a regression test.
- Stay inside the directories you own for a task. If you need a change in a
  shared contract (`core/world`, `docs/PROTOCOL.md`), make it minimal, update
  the document in the same commit, and call it out in the PR description.
- Report honestly: PASS / FAIL / BLOCKED / UNVERIFIED. Unexecuted is never PASS.
  No empty classes, fake data or placeholder logic presented as features.
- Disk is tight on the dev machine (~5 GB free): no downloads over 200 MB
  without need, clean up build and benchmark artifacts, keep them out of git.

## Automated runs share the owner's desktop

Tests, benchmarks and screenshot captures run on the machine someone is using.
They must never capture, hide or move the mouse, take focus, raise or
re-raise a window, go full screen or simulate user activity (no `osascript`
to set the frontmost app, no `caffeinate -u`, no always-on-top, no
`window_move_to_foreground`). Use the provided tools and flags:
`tools/test.sh` / `tools/test_godot.sh` (headless), `tools/bench.sh`,
`tools/run_milestone.sh`, and `Godot --path game --windowed --resolution 800x450
-s res://bench/... -- ... </dev/null` for capture scripts. Every `-s` script run is
"unattended" (`Unattended`, also `--unattended` or `ULTRAREAL_UNATTENDED=1`): mouse look
is logical only, the window is unfocusable, small and parked in the bottom-right
corner, rendering stays 1600x900. Automated runs also never write into the
player's user data (`~/Library/Application Support/Godot/app_userdata/Ultrareal`
on macOS): the tools pass `--log-file` (Godot's file log) and a temporary
`ULTRAREAL_SAVE_ROOT` (saves, vegetation cache); ad-hoc `Godot` commands do the
same, or set `HOME` to a scratch directory (moves `user://` as a whole, incl.
the shader cache of windowed runs). Tests that need mouse look inject events. A run
whose window was covered is reported as contended (undrawn frames are counted);
never fight for the screen. `test_unattended.gd` guards the forbidden calls.

## Go standards (core/)

- Idiomatic modern Go, stdlib first; each new dependency needs a license and
  justification line in `DECISIONS.md`.
- Small packages with one purpose; accept interfaces defined by the consumer,
  return concrete types; no package-level mutable state; no `init()` side effects.
- The core never imports anything Godot-specific.
- Determinism: randomness only through `core/seed`; never iterate a map where
  order can influence output; no time- or scheduling-dependent results.
- Concurrency: bounded worker pools, `context.Context` for cancellation, clear
  ownership of every goroutine (who starts it, who stops it), no goroutine leaks;
  tests pass under `-race`.
- Hot paths are data-oriented: flat slices / structure-of-arrays, reuse buffers
  (`sync.Pool` or explicit arenas), no per-vertex or per-entity allocations,
  no interface dispatch in inner loops. Prove it with benchmarks (`b.ReportAllocs()`).
- Tests are table-driven where it fits; property-style tests for determinism
  and boundaries; golden vectors for the wire format; `testing.B` benchmarks
  for anything performance-relevant; fuzz the decoders.
- Errors are wrapped with context (`fmt.Errorf("...: %w", err)`); no panics
  across package boundaries; input from disk or the wire is validated.
- `gofmt`, `go vet` and `staticcheck` clean. Exported identifiers documented.

## Godot standards (game/)

- GDScript with static typing everywhere (`var x: int`, typed arrays, return types).
- Simulation logic does not live in Godot. Godot presents and runs local physics.
- Fixed physics timestep; rendering interpolates. Per-frame work is budgeted
  (ms per frame for mesh builds, collision builds, frame decoding); spread heavy
  work across frames or onto `WorkerThreadPool`, never touching the scene tree
  off the main thread.
- Few nodes: MultiMesh / RenderingServer / PhysicsServer for anything numerous
  (vegetation, building components, debris); pool and reuse.
- No allocations in `_process` hot loops; decode straight into packed arrays.
- Player/gameplay code depends on the sim client API, never the reverse.
- Tests run headless (`godot --headless`) and exit non-zero on failure.

## Finish conditions

Rules above make the work honest; these make it finish.

- Every task or wave brief states: the `TASKS.md` item it closes, a time budget
  (default 3 hours of agent time), the acceptance row or score that decides it,
  and what to drop first if the budget runs out.
- **Done** means the named acceptance row passes, or the named score beats its
  threshold, the before/after captures are attached to the PR, `tools/test.sh`
  is green, and the PR targets `main` and is mergeable. Anything less is
  reported as partial, with the remaining gap as one tier-ranked `TASKS.md` row.
- **Scope shedding.** At half the budget, if the decisive check is not yet
  measurable, cut scope to the smallest change that moves it and say so in the PR.
  Never extend the budget by opening a follow-up branch on top of the PR.
- **Look work** is build → capture → score → fix the worst metric, never build →
  describe. No new look row without a screenshot. Every look PR runs
  `tools/perf_gate.sh` (once it exists) and reports the Medium result.
- No stacked PRs: base every branch on `main` (DECISIONS 85).
- Pick work from `TASKS.md` top down (tiers, DECISIONS 83). Do not add rows to
  `ACCEPTANCE.md` outside the one verification per phase (DECISIONS 84).

## Verification

`tools/test.sh` runs everything CI runs. A task is done when its tests pass
locally and in CI, the game still launches, and the docs that describe it
(`PROGRESS.md`, `ACCEPTANCE.md`, `BENCHMARKS.md`, `DECISIONS.md`) are updated.
