# Loop ledger

One line per wave: date | item | PR | result | minutes | next smallest step.

| Date | Item | PR | Result | Minutes | Next |
|---|---|---|---|---|---|
| 2026-12-25 | Tier 1 #3 default preset Medium, settings rebuild bug | #56 | PASS (tests) | — | owner merge |
| 2026-12-25 | Process: tiers, decisions 80-85, finish conditions, loop brief | this PR | — | — | owner merge; first scheduled wave picks tier 1 #4 |
| 2026-12-26 | Tier 1 #4 performance gate (`tools/perf_gate.sh`), CI stall limit 250 -> 100 ms | #61 | PARTIAL: gate built and unit-tested; live M2 verdict UNVERIFIED (17/18 runs contended) | 45 | owner: quiet-machine rerun of `tools/perf_gate.sh` (expect FAIL at Medium/High), then tier 1 #5 High retune |
| 2026-12-26 | PR upkeep, no new item (three loop PRs open): merged `main` into #61, #64, #82 | #61, #64, #82 | PARTIAL: #61 `BENCHMARKS.md` conflict resolved (both sections kept), #64 and #82 merged clean, all three contain `main` at `cee02fb`. Local on a loaded M2 (load 18-37): go race 22 of 23 packages ok; `cabi` timed out at 180 s in the full run and passed alone in 50 s (`core/` identical to `main`). go non-race and Godot tests not run locally (free disk fell to 2.5 GB); CI is the check | 55 | owner: merge one of #61 / #64 / #82. The other two then conflict in this ledger (every wave appends at the same place) and #64 x #82 in `TASKS.md`; the next wave re-syncs them. #61: `main` now records 2 of 10 one-minute Linux walks over 100 ms (BENCHMARKS "Complete walk intervals"), so watch the 100 ms CI stall limit for flakes |
