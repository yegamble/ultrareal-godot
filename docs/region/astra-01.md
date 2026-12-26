# Astra 01 · select three sites on real terrain

**Assigned to Astra · [PR #49](https://github.com/yegamble/ultrareal-godot/pull/49) · R1 only**

Read [AGENTS.md](../../AGENTS.md), [ARCHITECTURE.md](../../ARCHITECTURE.md), [ROADMAP.md](../../ROADMAP.md), [PROTOCOL.md](../PROTOCOL.md), the [region design](README.md) and [review gates](review.md) before editing. Recheck the base against current main. Use `feat/region-sites` and the repository's small-commit PR workflow.

## Outcome and boundary

Given the production terrain generator for one bounded world, return up to eight ranked alternatives. Each contains exactly **one coastal, one agricultural and one upland centre** on the same connected land. Report a typed failure if the bounded search cannot deliver one. This resolves a siting question before any road or save code depends on the answer.

Own **`core/region/` only** for code, tests and benchmarks. Use the standard library and existing `terrain`, `world`, `seed` and `proto` packages. Include `docs/reports/region-sites.md` and factual tracking updates in `PROGRESS.md`, `ACCEPTANCE.md`, `BENCHMARKS.md` and `DECISIONS.md`. No changes to generation version, seed domains, config, protocol, save data, existing planners, engine wiring, Godot, UI or tools. No roads, building generation, history or economy in this PR. Do not publish a gameplay feature.

## Interface

Implement `Select(ctx context.Context, g *terrain.Generator) (Selection, error)`. Use `g.Config()` as the single source of inputs. Factor pure grid selection internally so synthetic edge cases can bypass erosion. Keep the public result value-owned with no pointers into generator or scratch memory.

| Result | Required fields |
|---|---|
| `Selection` | Region ID, count 1–8, fixed array of up to eight alternatives. Only the first count entries are valid. |
| `Alternative` | Ordered three-site array (coast=1, fields=2, hills=3) and integer total penalty. |
| `Site` | Nonzero `world.EntityID`, role, signed integer X/Z in metres, radius in metres, centre height in mm, dry and total sample counts, dry mean slope and moisture in parts per thousand, squared distance to sea in m² (capped at 400²), integer penalty. |

Use `seed.ID(seedValue, seed.Regions, 1, 0, 0)` for recipe 1 at region (0,0). Use `seed.ID(seedValue, seed.Settlements, 1, int64(regionID), role, xM, zM)` with signed int64 keys per site. A site shared between alternatives keeps its ID. Fail on collisions between distinct identities. Never salt by rank, process, generation version or worker count. No changes to existing domain constants.

## Site selection

1. Use `world.DefaultConfig("region", seed)` with `SizeM=4096`, `TerrainElevation=0.25` and `WaterCoverage=0.12` for the acceptance fixtures. Keep the other defaults and `terrain.Options{}`. Reject nil generators, unbounded or wrong-sized worlds and nonzero planet radius. Reject invalid grids internally. Do not branch on a seed.
2. Call `SampleRect` once on the 257 × 257 grid from (−2048,−2048) to (+2048,+2048), inclusive, step 16 m. Use `g.Wet(s)`. Define sea by `s.WaterKind == proto.WaterSea` **and** `s.Water > s.Height` using the existing water constant. Under-bank levels alone are insufficient. Accept NaN for absent water. Reject non-finite height or moisture. Sample before grading or player edits.
3. Label four-connected components of dry samples whose eight neighbours are also dry. Exclude the outermost grid ring. Choose the largest component reaching the ring one sample inside the boundary, ties by smallest row-major member index. A candidate centre must be on it. This is a coarse access test. A narrow stream may still block a future road.
4. Enumerate centres on the 64 m world lattice, inclusive X/Z from −1792 to +1792 (3,249 possibilities). Reject a centre if its nearest wet sample is <96 m away. Use Euclidean distances including disc boundaries. Measure fractions on the original grid, before the neighbour filter. Require ≥85% dry and ≥70% of dry samples below 100‰ slope. Compare ratios by integer cross-products.
5. Round heights to mm and moisture × 1,000 to integers before scoring. Slope per sample in ‰ is `round(hypot(eastMM−westMM, southMM−northMM)/32)` using the immediate neighbours. Use nearest rounding with halves away from zero. Let `G` and `M` be rounded means of slope and moisture over **dry** samples in each disc. Let `W` be rounded wet share in ‰ and `D` the nearest sea distance rounded to metres, capped at 400. Apply height and slope thresholds to rounded values and distance limits to exact squared distances. Use signed 64-bit arithmetic for squared values and costs. Search only within 400 m for distance checks. If no sea lies in range, set D to 400 and squared distance to 160000.

| Role | Radius | Additional eligibility | Penalty, lower wins |
|---|---:|---|---|
| Coast | 192 m | Centre 2–12 m high, sea within 192 m | `W + 2G + abs(D−144)` |
| Fields | 144 m | Centre ≤28 m, sea ≥400 m away, G ≤45, M ≥470 | `W + 3G + abs(M−550)` |
| Hills | 176 m | Centre ≥36 m, G between 45 and 90 inclusive | `W + 2×abs(G−60) + abs(M−450)` |

6. Sort each role by penalty then signed Z, X. Keep up to 24 per role, skipping candidates <256 m from an already kept centre of that role. Exhaustively examine at most 13,824 triples from those lists. Each pair must be 768–3,072 m apart. Hills must stand ≥16 m above fields. For the two shortest pair distances d1, d2 in metres use `sum(penalties) + (round(d1) + round(d2)) / 32`, dividing once with integer division. Break ties by the three site IDs in role order. Return the best eight or all if fewer. No hard-coded coordinates, retries with a different seed, invented sea, relaxed filters or partial successes.
7. Wrap errors with context. Distinguish unsupported inputs, no feasible triple and cancellation via `errors.Is`. Check cancellation before sampling, between scan rows and during enumeration. Reuse the generator's context handling. Do not spawn background work. The existing erosion cache may finish its current computation before returning.

## Verification

- **Real terrain.** Seeds 7 and 42 must succeed and produce different placements. Record the result or specific rejection for 73 and 2026. Compare pre-ranking role counts with the [independent check](survey.md#independent-check-of-the-site-filters). A separate reviewer supplies a holdout. Its result must match an independent bounded search, including a justified no-triple outcome. Recompute every winning constraint using an independent test oracle. Use the [survey windows](survey.md) as probes only. The survey reports unrounded inputs and distance to any wet sample. For Merefield that is 400 m, while the nearest sea is about 858 m away. Establish a canonical digest over ordered, explicit integer fields, excluding padding and timing. Include a readable seed-7 golden record and explain its generation.
- **Properties.** Compare repeated, reversed and shuffled enumeration (shuffle via `core/seed`), concurrent reads of a shared generator under `-race`, and cold/warm cache results within one build. Run fixtures on CI architectures and report any differences. The underlying terrain can differ in its low bits across CPUs. Assert every ID is nonzero with its runtime bit clear. Verify tie ordering, result independence, finite bounds, no duplicate triple and cancellation. Test a wet barrier, diagonal-only contact, dry shore band, no sea, all wet, too steep, thresholds exactly at bounds, negative coordinates, missing roles and a viable fourth candidate when the top three conflict. Keep artificial grids labelled as unit tests. Always run production fixtures without race instrumentation. If needed, use the existing reduced erosion settings only for the labelled race stress test.
- **Measured cost.** Write `BenchmarkSelectCold` with a fresh production generator per iteration and `BenchmarkSelectWarm` with terrain prewarmed, including sampling and all planner allocations in the timed loop. Use `b.ReportAllocs()`. Log computed regions and evictions. Target the [R1 budgets](review.md#proposed-budgets) of ≤20 s cold median, ≤250 ms warm median, ≤32 MiB warm allocation/op, ≤64 KiB retained result, ≤16 cold regions and no default-cache evictions. Record hardware, Go version, commit and raw samples. Keep race timing separate.

```sh
# From the repository root
set -eu
(
  cd core
  go vet ./region
  go test -count=1 -timeout 30m ./region
  go test -race -count=1 -timeout 30m ./region
  GOMAXPROCS=4 go test ./region -run '^$' -bench '^BenchmarkSelectCold$' -benchmem -benchtime=1x -count=5
  GOMAXPROCS=4 go test ./region -run '^$' -bench '^BenchmarkSelectWarm$' -benchmem -benchtime=10x -count=5
)
tools/test.sh
```

## Evidence to return

Produce a test-only diagnostic plot from the **actual selected samples** with scale, wet mask, labelled centres, radii and IDs for each successful seed. Keep output opt-in and outside normal test runs. Include per-role rejection counts and ranked scores. Include a fresh rendered aerial and street view of the **unchanged** `suburb:7` control using [sim_preview](../../game/bench/sim_preview.gd). It verifies launch and presentation regression only. Follow [unattended rules](../../AGENTS.md). For example, with the built core and `GODOT` set to the project editor executable, run from the repository root.

```sh
out="$(mktemp -d)"
HOME="$out" ULTRAREAL_SAVE_ROOT="$out/saves" ULTRAREAL_UNATTENDED=1 \
  "$GODOT" --path game --windowed --resolution 800x450 --log-file "$out/godot.log" \
  -s res://bench/sim_preview.gd -- "$out/shots" suburb:7 all </dev/null
```

Check the saved pixels, dimensions and render metadata. A log line alone cannot verify a capture. Keep large artifacts outside Git. Return the revision, changed paths, command log, raw timings, golden record, diagnostic images, control renders, CI status and a PASS / FAIL / BLOCKED / UNVERIFIED matrix. If a limit fails, provide a reproducible case and stop at this boundary.

**Review decision.** Independently rebuild from the submitted commit, verify the diff stays in scope, recompute eligibility for the winners on seed 7 and a holdout, compare digests, rerun the slowest benchmark and inspect both control views. Any mismatch gets a correction identifying the failing seed, coordinate, metric and expected value. Only R1 can be accepted here. Regional visual sign-off still requires the [rendered sequences](review.md#rendered-evidence-and-sign-off) after integration.
