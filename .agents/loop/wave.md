# Development loop: one wave

A scheduled Claude Code task on the owner's Mac runs this file every few hours.
One run = one wave = one `TASKS.md` item moved forward and one PR into `main`.
`AGENTS.md` (including "Finish conditions") and `ARCHITECTURE.md` stay the
contract. This file only says how a wave is picked, bounded and reported.

## 0. Guard (stop early, cheaply)

- If `.agents/loop/PAUSE` exists on `origin/main` or in the main checkout, stop and do nothing.
- Lock: if `${TMPDIR}/ultrareal-loop.lock` exists and is younger than 4 hours,
  another wave is running: stop. Otherwise write it and remove it at the end.
- Free disk below 6 GB: clean only this loop's own artifacts (its worktrees
  under `.claude/worktrees/loop-*`, `build/look`, `build/bench`), and if still
  below, stop and report. Never delete the owner's saves or other worktrees.

## 1. Open-PR budget (no stacks)

List open PRs (`gh pr list`). If three or more PRs opened by the loop (label
`loop`) await review or merge, start **no new item**. Use the wave instead to
make those PRs mergeable: rebase onto `main`, fix red CI, answer review
comments. Never merge a PR yourself: merging is the owner's call. Never
base a branch on another unmerged branch (DECISIONS 85).

## 2. Pick

Read `TASKS.md` top down. Take the first item that is TODO, not marked
`[owner]`, not BLOCKED, not already covered by an open PR, and does not need
unmerged work. Tier 3 only when tiers 1-2 have nothing pickable. If nothing
is pickable, record that in the ledger and stop.

## 3. Brief (write it before any code)

In the PR description draft, state: the item, the decisive check (acceptance row,
score threshold or test), a time budget (default 3 hours, 1 hour for a [small]
item), and what to drop first. Look items name the capture views and the metric
to beat.

## 4. Work

- Worktree from `origin/main`: `.claude/worktrees/loop-<slug>`, branch
  `feat/<area>-<topic>` or `fix/...`.
- Commit often, tests with every behaviour change, regression test with every fix.
- Look work: build → capture → score → fix the worst metric. Captures only
  through the unattended tooling: never take the mouse, focus, or raise a window;
  a covered window is reported as contended.
- Performance-relevant work runs `tools/perf_gate.sh` once it exists and reports
  the Medium result.
- At half the budget, if the decisive check is not measurable yet, cut scope.
- Anything touching `docs/PROTOCOL.md`, the Go core design, a new dependency, or
  a download over 200 MB stops and goes to the owner (ledger + PR note).

## 5. Finish

- `tools/test.sh` green locally (or the relevant subset plus a note on what was
  not run, and CI green).
- Push, open the PR into `main` with label `loop`, captures attached, honest
  status (PASS / FAIL / PARTIAL / UNVERIFIED) against the decisive check.
- Update the item in `TASKS.md` (WIP + PR link) in the same PR. A remaining gap
  becomes one tier-ranked row, never a new ACCEPTANCE section.
- Append one line to `.agents/loop/ledger.md` in the same PR: date, item, PR,
  result, minutes spent, next smallest step.
- Remove the lock. Remove the worktree only after the push succeeded.
