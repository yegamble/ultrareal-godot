# Loop ledger

One line per wave: date | item | PR | result | minutes | next smallest step.

| Date | Item | PR | Result | Minutes | Next |
|---|---|---|---|---|---|
| 2026-12-25 | Tier 1 #3 default preset Medium, settings rebuild bug | #56 | PASS (tests) | — | owner merge |
| 2026-12-25 | Process: tiers, decisions 80-85, finish conditions, loop brief | this PR | — | — | owner merge; first scheduled wave picks tier 1 #4 |
| 2026-12-26 | Tier 1 #4 performance gate (`tools/perf_gate.sh`), CI stall limit 250 -> 100 ms | see PR (feat/perf-gate) | PARTIAL: gate built and unit-tested; live M2 verdict UNVERIFIED (17/18 runs contended) | 45 | owner: quiet-machine rerun of `tools/perf_gate.sh` (expect FAIL at Medium/High), then tier 1 #5 High retune |
