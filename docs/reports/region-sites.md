# R1 review · selecting three sites on the Tern Coast

[Assignment](../region/astra-01.md) · [Acceptance gates](../region/review.md) · [PR #49](https://github.com/yegamble/ultrareal-godot/pull/49)

## Scope and revisions

From the design at `08fc0db`, Astra added [the selector](../../core/region/select.go), [terrain analysis](../../core/region/survey.go), tests, a seed 7 golden record and two benchmarks. The implementation is isolated in `core/region`. It reads the supplied generator once per selection through `SampleRect`. The result owns a fixed array of up to eight triples. No world entry point, seed-key change, road, save, migration, protocol, Godot or building change is part of this step. The design and survey also travel in this PR because the base on main was `13ceae0`.

The fixtures use `world.DefaultConfig("region", seed)` with `SizeM=4096`, `TerrainElevation=0.25`, `WaterCoverage=0.12` and `terrain.Options{}`. Coordinates are signed X,Z in metres. Role order throughout is coast, fields, hills. The held-back unsigned seed is 18446744073709551557.

## Independent verification

I sampled each of the 66,049 locations individually with `Generator.Sample` and `Wet`. A separate Python implementation used binary erosion, four-neighbour labelling, Euclidean distance transforms for wet ground and submerged sea, and circular convolution of dry count, gentle count, slope and moisture. It derived IDs from the seed mixing operations, sorted and thinned all eligible centres, enumerated every feasible triple and sorted the complete list. It used no Go selector output to establish expected values.

Each row starts with 3,249 possible centres per role. Rejections include every failed filter before spatial thinning. Only the retained centres enter the combinations. The score is the minimum over those combinations.

| Seed | Eligible | Rejected | Retained | Feasible triples | Best score | Coast | Fields | Hills |
|---|---|---|---|---:|---:|---|---|---|
| 7 | 55 / 244 / 499 | 3194 / 3005 / 2750 | 11 / 24 / 24 | 3062 | 196 | 192,1600 | −448,832 | 128,−256 |
| 42 | 89 / 190 / 559 | 3160 / 3059 / 2690 | 17 / 20 / 24 | 3941 | 212 | 64,1792 | 1216,1344 | 1536,448 |
| 73 | 91 / 127 / 135 | 3158 / 3122 / 3114 | 16 / 14 / 15 | 1012 | 291 | −576,1024 | 448,1280 | −896,−1472 |
| 2026 | 152 / 97 / 27 | 3097 / 3152 / 3222 | 24 / 15 / 5 | 639 | 331 | −1280,−1536 | −192,−1280 | 1408,−1664 |
| Holdout | 42 / 171 / 357 | 3207 / 3078 / 2892 | 8 / 21 / 24 | 2163 | 276 | −832,−256 | −1024,832 | −256,768 |

All 40 alternatives matched in order, including all 1,490 integer fields. The diagnostic plots matched the sampled wet and sea masks cell by cell. I checked the centre projections, radii, scale, IDs, rejections and corresponding raw selections. The visible rings denote the first choice. They convey no proposed road alignment.

| Seed | SHA-256 of the complete ordered selection |
|---|---|
| 7 | `20df37ff636235634e2b1cd421abe13aba7191d949457ac250177c9f65c151f2` |
| 42 | `1b2958c4b779844ef367e9de3f4928029a7519811ac07708807e5e729c85eadc` |
| 73 | `8714f6d2f3a38b5b5bfe35142aa64695a9d42643669a6dace1eb1eb13ee3e299` |
| 2026 | `1ccc843e6294ff5b8a5860310cfb5816459656df2d346bd68f41cae84a221b94` |
| Holdout | `98de4fe91b9cac825f6a9f7cdef38037f4a8727250b8772174d0b6d92aa062f9` |

### Reproduction

Run the [verification commands](../region/astra-01.md#verification) from the root. To export diagnostics on demand, use a fresh directory. The viewer can open the SVG directly. Use an integer-preserving reader for the JSON IDs.

```sh
out="$(mktemp -d)"
(cd core && ULTRAREAL_REGION_EVIDENCE="$out" go test -v -count=1 -timeout 30m -run '^TestProductionSites$' ./region)
cmp "$out/7.txt" core/region/testdata/7.txt
```

The first run generated [the golden](../../core/region/testdata/7.txt) before the expected file existed. The expected-file assertion failed on that bootstrap run. Astra copied the export into testdata and reran the test. The reviewer verified the resulting record against the independent enumeration. The [digest encoder](../../core/region/fixtures_test.go) writes the region ID and count, then the penalty and all three sites in declaration order for each populated alternative. Every value uses one little-endian 64-bit word including role. Signed numbers use two's complement. Padding, unused slots and timing are excluded. A separate Go test overlay ran the held-back seed through the same diagnostics without adding it to the committed fixture set.

### Corrections

* `800e64d` rounded an exact 50.5‰ slope down to 50‰. At (0,0), east–west and south–north differences of 1,584 and 320 mm give a length of 1,616 mm. On amd64 the scaled hypotenuse yielded 50.49999999999999‰. Astra's `03d1248` computes the sum of squares before the square root. The bounded grid guard protects this calculation. An independent midpoint comparison in the test oracle and a [two-case regression](../../core/region/survey_test.go) check 51‰ and 59‰ at (0,0) and (64,0). All fixture digests stayed stable. The final test changes are in `b498185`.
* [CI on b498185](https://github.com/yegamble/ultrareal-godot/actions/runs/49155857646/job/151213261846) selected Go 1.26.11. Three standard-library advisories (GO-2026-7052, GO-2026-7039, GO-2026-7037) failed the scan. The separately approved one-line `core/go.mod` change in `998b763` requires Go 1.26.12. The same `go run golang.org/x/vuln/cmd/govulncheck@v1.10.0 ./...` from `core/` passed locally and [in CI](https://github.com/yegamble/ultrareal-godot/actions/runs/49156011155/job/151213766327). No checks or dependencies changed.

### Geography to check before committing to a harbour

R1 defines coast by proximity to submerged `WaterSea`. On the winning seed 7 site the nearest such sample is (288,1696), 135.8 m away. The 192 m disc contains six such samples. The field and upland discs have 253/253 and 377/377 dry samples respectively. Their mean slopes are 21‰ and 59‰. These figures explain the three placements.

I made an additional check by flooding submerged sea from the square's edges using four neighbours. On a 16 m grid the winning coastal sites of seeds 42, 2026 and the holdout have such a connection within their disc. Two cases warranted a finer check.

| Seed | Coast centre | Nearest submerged sea at 16 m | Nearest sea reaching the edge at 16 m / 4 m / 2 m |
|---|---|---:|---:|
| 7 | 192,1600 | 135.8 m | 292.0 / 274.6 / 274.6 m |
| 73 | −576,1024 | 160.0 m | 336.4 / 331.4 / 328.7 m |

Both meet the specified R1 filter. A 4 km window can cut across a real bay. The observations cannot establish open-water access, draft or a usable quay. Before allocating harbour infrastructure, require a water path of sufficient width and depth, check the shore approach on fine terrain and reconsider alternatives if it fails. Apply the [road tests](../region/review.md#functional-acceptance) independently. A coarse land component can conceal a small stream.

## Rendered control

I rebuilt both transports at `998b763` with `tools/build_core.sh` and used Godot 4.5.2-stable, Forward+ on Vulkan llvmpipe (LLVM 19.1.7), in an unattended 800×450 window on an isolated virtual display. Each run used fresh temporary user data, isolated saves, audio disabled and the real `suburb:7` game scene. High uses 0.85 internal 3D scale and produces 1600×900 PNGs. The recorded client transport and a populated map overview were checked on each candidate. No presentation code was changed.

The external capture driver extends [sim_preview.gd](../../game/bench/sim_preview.gd). It keeps the original cameras, clear-weather request and 10:30 setting on the suburb's default day 120, with 70° FOV. It skips unrelated shots, defers main-viewport 3D drawing during streaming while allowing vegetation subviews to render, then draws at least five full frames before `BenchUtil.capture`. This short warm-up allowed software rendering on a CPU-only host. The evidence is useful for launch and scene regression. It cannot measure graphics performance, lighting fidelity or regional visual quality.

| Local camera | Position | Target |
|---|---|---|
| Aerial | −97.83003, 122.40550, 108.24290 | 22.16997, 12.40554, −31.75710 |
| Street | 22.16997, 14.10554, −31.75710 | 10.74365, 14.01396, −51.89447 |

The local origin was (−192,0,−192) m. I inspected the PNGs at their saved dimensions. Both views show the same suburb as the pre-R1 game, with 255 chunks, 57 buildings and 26 roads. The bend and turning bulb are visible through trees from above. At street level the brick gable, garage, sidewalk, hydrant and utility poles align. There is no loading overlay. I saw sharp changes in distant vegetation detail, bright roof highlights and dark street shadows. Exposure varied even between control runs with the old game code. For example, the mean of 8-bit street luma was 26.27 in the initial control and 143.08 when repeated from a clean archive of `08fc0db`. The candidate IPC frame measured 60.19. Do not infer pixel parity or stable exposure from this run.

An early discarded capture disabled all drawing and logged an overview timeout. The successful driver kept the subviews active. The first native street capture reported 19 queued updates, so I repeated it with a wait for three consecutive idle streaming polls before capture. Both the IPC and repeated native captures saved with zero terrain requests queued. At native street readback one building update was in flight. The repeated native street mean was 141.33. The large brightness range is also visible in the pre-R1 frames. The external evidence package contains the raw PNGs, camera and queue logs, capture drivers, image metrics and file hashes.

## Verification record

| Gate | Status | Evidence |
|---|---|---|
| Reproduce placements | PASS | Four fixtures and the holdout. The 1.26.10 and 1.26.12 selections were byte-identical on Linux amd64. All five returned eight distinct triples. |
| Bounds, ordering and failures | PASS | [Synthetic grid cases](../../core/region/survey_test.go), [ranking and error tests](../../core/region/select_test.go) and reversed and shuffled real candidates. The four concurrent calls share a reduced-erosion generator only in the stress test. |
| Retained data | PASS | 2,384 bytes including the complete eight-alternative array on amd64, under 65,536 bytes. All members are values. Mutating one caller's result left the next result unchanged. |
| Time, allocations and cache | PASS | [Raw series and budget comparison](../../BENCHMARKS.md#r1-site-selection). Two independent measurements, five cold and five warm samples each. |
| Launch and rendered control | PASS | Actual native and IPC clients, populated map overviews, two saved and inspected camera views each. The limits of the software render are described above. |
| Implementation checks | PASS | [CI on 998b763](https://github.com/yegamble/ultrareal-godot/actions/runs/49156011155) passed all eight jobs, including 255 Godot tests with zero failures or skips. The local Go run passed formatting, vet, staticcheck and 21 tested packages in both modes. The region package passed 14 top-level tests with race instrumentation and 15 without it. There were 13 intentional skips under race and 9 without it, none in the region package. The production fixtures run in the non-race binary. |
| Other runtime architectures | UNVERIFIED | CI cross-built for Linux, macOS and Windows on amd64 and arm64. It executed the fixtures only on Linux amd64. |
| Roads, navigability, regional gameplay and visual quality | UNVERIFIED | Separate gates apply from R2. R1 has no runtime integration. |

Review the final head checks and full local `tools/test.sh` result on [PR #49](https://github.com/yegamble/ultrareal-godot/pull/49). The budget and visual measurements here are tied to code revision `998b763`. Subsequent documentation changes do not change the package.
