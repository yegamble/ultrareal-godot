# Core follow-ups after the first end-to-end milestone

Branches `feat/core-followups` (items 1-3, PR #19, merged) and
`feat/core-followups-2` (items 4-8 and the verification-1 core findings).
Machine: Apple M2, shared with up to six other build and test jobs (1-minute
load average 30-200 during the measurements): byte counts and ratios are
reliable, absolute times are inflated.

## Protocol additions (all additive; golden vectors in `core/proto/testdata`)

For the Godot engineer, most useful first. Details in `docs/PROTOCOL.md`.

1. **Partial chunk updates**: frame header `flags` bit 0 (`FlagPartial`) on
   ChunkData. A re-issue of a chunk the client holds at the same LOD/detail
   carries only the changed sections (building events: BUILDINGS + DEBRIS;
   prop events: PROPS; VegetationDestroyed: VEGETATION; TerrainEdit: TERRAIN
   + VEGETATION). A client applying sections per the existing rule (present
   replaces, absent keeps) needs no change. Golden `chunk_data_partial`.
2. **No-op events**: duplicates, echoes and late reports are accepted and
   change nothing (no version bump, no frame); Stats `events_noop`. Clients
   may re-report freely.
3. **DEBRIS belongs to BUILDINGS**: BUILDINGS without DEBRIS means "no settled
   debris" (what the client already does).
4. **ComponentDestroyed on a detached component** (2 -> 3) is applied and its
   stored pose dropped. Detached glass the client shatters can be reported
   destroyed again (the client comment "the core cannot remove a detached
   component" is obsolete).
5. **Event 9 DoorState** `u64 building, u32 component, u8 open`; BUILDINGS
   **component flag 8** = door left open. Golden `report_events_door`;
   `SimProto.EventBatch.door_state()` exists in the client.
6. **ChunkData section 8 WATER** `u16 n, f32 level[n*n], u8 kind[n*n]` (sea,
   lake, river surfaces on the TERRAIN grid, NaN = none; `n = 0` = dry chunk).
   Goldens `chunk_data_water`, `chunk_data_water_none`; the client decodes it
   (`has_water`, `water_levels`, `water_kinds`) but renders nothing yet.
7. **GetOverview 0x0D / Overview 0x8B**: graded heightmap + surface/water
   flags + road centrelines + building footprints of the bounded world or a
   square region. Goldens `get_overview`, `overview`, `overview_error`;
   `SimProto.encode_get_overview()` and the decoder exist in the client.
8. **EnvControl per-quantity overrides**: `weather` may be an object with
   `cloud_cover, rain, snow, fog, humidity, lightning, wind_speed,
   wind_dir_deg, temperature_c, wetness, snow_depth_m` (+ optional
   `preset`); `"auto"` releases preset and all quantities; a field `null` /
   `"auto"` releases one; new preset `"cloudy"` distinct from `"overcast"`.
   The client's `sim_env_controller.gd` must stop mapping "cloudy" to
   "overcast" and send the slider values.
9. **WorldInfo `info_json`**: `fidelity` (client budgets from
   `physics_complexity` / `destruction_fidelity` / `env_complexity`),
   `unsupported` (`[{field, value, reason}]`, e.g. `planet_radius_m`),
   `migrated` on a migrated load, and on a refused load `legacy_generation`
   (`status: "pinned_legacy_generation_unavailable"`).
10. **Stats**: `events_noop`, `chunk_updates`, `chunk_updates_empty`.
11. **Behaviour**: after Bye the IPC server half-closes and drains (the client
    reads a clean EOF); visible NPCs walk to their new plan after clock /
    weather jumps instead of jumping; outdoor NPC `y` follows terrain edits.
12. **gen_version is now 3** (water, `arch_style` profiles). Saves of 1 and 2
    load if they hold no building/prop/plant deltas (terrain edits are kept);
    otherwise they are pinned (see item 8).

## Item 1: no-op re-sends, partial updates (done)

- Layers return the zero `sim.Effect` when an event changes nothing; the
  engine counts it in `events_noop` and neither bumps the version nor
  re-issues. Settlement: same status, damage and debris pose before and
  after; prop pose equal to the stored one; removing a removed prop.
- `Effect.Sections` names the changed sections; `stream.InvalidateChanges`
  accumulates them per chunk until its regeneration starts (a burst becomes
  one update; a running update that is restarted keeps its sections); a chunk
  held at its key is regenerated with only those sections and sent with
  `FlagPartial`, or not at all when none exists at that LOD/detail.
- Evidence: `wiring.TestRedundantReportsDoNotResend`,
  `TestDestructionBurstSendsOnlyChangedSections` (25 reports: 25 frames /
  1,812,348 B before, 14 / 160,666 B after), `TestUpdatesConvergeAfterCollapse`
  (merged updates equal the chunk streamed after reload, byte for byte),
  `stream.TestPartialUpdatesCoalesce`; the existing byte-identity tests now
  compare the client-side merge of updates with full regeneration.
- Limits: a building event still re-sends the whole BUILDINGS section of its
  chunk (all buildings there); finer per-building updates would need a new
  section.

## Item 2: component lifecycle, door state (done)

- Detached -> destroyed (2 -> 3) applied, pose dropped; duplicates and
  out-of-order reports are no-ops (not invalid).
- Fragments of destroyed components are **not persistent** (DECISIONS 23):
  their shapes come from the client's non-deterministic fracture, so a stored
  pose could not be restored faithfully; a client that wants a persistent
  wreck reports the piece as detached (DebrisSettled) instead.
- Doors: event 9, component flag 8, settlement delta format 2 (written only
  when some door is open). Detached/destroyed doors lose the state.
- Evidence: `settlement.TestEventValidation`, `settlement.TestDoorState`,
  `wiring.TestDoorStatePersists`, `wiring.TestRedundantReportsDoNotResend`.

## Item 3: shutdown reliability (done)

- `serve` flushes, `CloseWrite`s, drains the client until EOF (3 s bound) and
  only then closes; frames arriving after Shutdown are discarded.
- Evidence: `cmd/ultrareal-sim.TestShutdownAlwaysDeliversBye` (150 connect ->
  Hello -> Shutdown iterations with a client that keeps writing; asserts Bye
  and a clean EOF). Before the fix it failed on the first iteration with a
  reset/broken pipe on macOS; it runs in CI (Linux) with `go test -race`.

## Item 4: batched terrain sampling (done; speed-up smaller than hoped)

- `terrain.SampleRect` / `SamplePoints` (+ `Wet`, `WaterLevel`): one region
  acquisition per <= 2048 m block, bit-identical to `Sample`, 0 allocations.
  Vegetation's habitat lattice uses it; species patches are interpolated on
  demand and cheap site rejections come first.
- Evidence: `terrain.TestSampleRectMatchesSample`,
  `TestSamplePointsMatchesSample`, `TestSampleRectAllocationFree`,
  `veg.TestBatchedSamplingMatchesPointSampling` (every plant field, LOD 0-3,
  6 worlds), `veg.TestOutputGolden` (fingerprints recorded before the change).
- Numbers: lattice 163-180 -> 107 us; vegetation chunk CPU -14 % (forest LOD
  0 and 3), -4 % (custom). Profiling showed terrain sampling is only ~13 % of
  a vegetation chunk (the earlier "mostly terrain samples" was measured under
  heavy load); the rest is placement. Not "clearly faster": a placement cache
  is the next step (TASKS).
- NPC half: `sim.WorldContext.TerrainEditOffset` gives the summed edit height
  at a point; active outdoor NPCs add it (`wiring.TestNpcsFollowTerrainEdits`:
  within 0.31 m of the edited surface, 1.37 m off before).

## Item 5: overview for map and distant view (done in the core)

- GetOverview -> Overview: `SampleRect` on the requested grid, the
  settlement's grading/surface modifier (the same as TERRAIN tiles; player
  edits not included), water flag, roads (class, width, cul-de-sac radius,
  centreline) and footprints. Background job per request (at most 2), last 4
  cached per world; jobs are cancelled and awaited when the world closes.
- Evidence: `wiring.TestOverviewMatchesChunks` (1,000 samples bit-equal to
  LOD 0 TERRAIN heights and aux bits at the same points; every building;
  roads; cached reply identical; defaults; clamping; error reply),
  `TestOverviewOffHotPath` (a 1024^2 overview does not delay GetStats),
  goldens. `BenchmarkOverview`: 256 x 256 of the 1 km suburb 171-186 ms at
  load 68.
- Limits: the game's map does not request it yet; edits are not reflected.

## Item 6: population scalability, no teleports (done)

- Per-resident reach index (stay: its spot until the segment ends; short
  walk: midpoint +- L/2; long walk: 48 m windows renewed from the walk) in a
  32 m hash grid with an expiry heap; selection evaluates only candidates near
  the viewer; plans cached only around the viewer. Clock jumps, weather
  overrides and displacement changes start walk-over transitions for active
  people (finish the current walk, then walk to the new plan's place).
- Evidence: `pop.TestIndexedSelectionMatchesBruteForce` (1,500 selections
  identical), `pop.TestClockJumpDoesNotTeleport` (max 0.027 m per tick; 254 m
  before), `pop.TestPlanCacheBounded`, `TestSteadyTickDoesNotAllocate` (0).
- Numbers (CPU time, load 140-200, 10^5 synthetic residents: the 2 km town
  replicated 68x because a world has one neighbourhood): Tick 1.8-2.9 ->
  0.62 ms; selection r=40 m 49-54 -> 2.5-4.0 ms; heap 341 -> 108 MiB.
- Limits: a full re-plan after EnvControl is still a pass over everyone and
  30-40 % slower (~0.5 s CPU at 10^5, one-off); displacement changes re-plan
  everyone; transitions ignore avoidance.

## Item 7: rivers and lakes (done; GenVersion 3)

- `terrain.Sample` carries `Water` (level), `WaterKind`, `Sea`; tiles emit the
  WATER section (levels reach under the banks, clamped below ground at the
  band rim); the wet bit / `IsWater` follow the surface. Enclosed basins
  below sea level narrower than 512 m are no longer sea (they fill like other
  depressions; all overlapping regions agree, no seams).
- Evidence: `terrain.TestWaterSurfaceEdgesBitExact` (2,232 shared samples,
  804 wet), `TestWaterSurfaceOrderIndependent`, `TestRiverSurface`,
  `TestLakesFlat`, `TestNoWaterOnDryLand`, `TestMarkSea`,
  `TestInlandBasinsAreNotSea`; goldens. Tile cost +1-8 %, 0 allocs.
- GenVersion bumped to 3 (wet bits and lakes change, so plans can change).
- Limits: basins wider than 512 m below sea level stay sea; water ignores
  edits and grading; no flow vector; rendering/swimming is client work.

## Item 8: generation-version migration (done)

- `core/sim/genmigrate.go`: a registry of steps (one per bump) declaring the
  delta layers they invalidate. All compatible -> migrate (step functions)
  and commit at once (`migrated` in WorldInfo). Incompatible for layers that
  hold deltas -> the save is **pinned**: load refused, files untouched,
  `legacy_generation` in WorldInfo. Otherwise the plan is regenerated with
  the current generator, terrain edits kept, viewer and population meta
  dropped. Newer saves are refused (`newer_than_core`). Missing steps count
  as incompatible.
- 1 -> 2 (settlement randomness) and 2 -> 3 (water, `arch_style`) are
  registered as incompatible for the settlement and vegetation layers only:
  their deltas refer to buildings, component and plant indices of the old
  plan, which this core cannot regenerate (older generators are not in the
  tree). Honest scope: a modified gen 1 or 2 save with building/prop/plant
  changes cannot be migrated.
- Evidence: `sim.TestPlanMigration`, `TestMigrationLayers`,
  `TestDefaultGenStepsCoverHistory`, `wiring.TestGenVersion1SaveWithDeltasIsPinned`
  (error, info, every file byte-identical), `TestGenVersion1SaveWithoutDeltasRegenerates`
  (1 -> 3 through both steps, terrain edit kept, committed),
  `TestCompatibleGenStepMigrates` (injected compatible step runs once, chunks
  byte-identical, committed).
- The store's own format migration framework is unchanged; there is no
  production format step because the format has not changed.

## Verification-1 core findings

- **Structural believability** (done): the core already dropped ceiling and
  roof, but stud partitions (not linked to the ceiling), door leaves (on the
  foundation) and window frames (on sills) stayed, so the client's falling
  roof came to rest on them; frames carried lintels; a few piers held whole
  ceilings. Now payload never carries structure, partitions/doors/frames are
  braced (fail without a structural holder; `Brace` links carry no load), and
  one-way support lines may not leave > 3.6 m without bearing. Tests listed
  in ACCEPTANCE ("Structural believability"); no wire or GenVersion change.
  Solve of the worst case 236 -> 445 us (longer cascade). Limits: ceilings and
  roofs fail whole; 3.6 m is calibrated; furniture/stairs may still catch a
  falling roof on the client; no lateral or impact analysis.
- **Config fields** (done in the core): `arch_style` -> 8 house profiles
  (defaults bit-identical to gen 2); `env_complexity` -> weather tiers;
  `physics_complexity` / `destruction_fidelity` -> WorldInfo `fidelity`
  budgets (the client must read them); `planet_radius_m` / planet preset ->
  WorldInfo `unsupported`. `tech_era` still affects only 3 of 6 values.
- **EnvControl** (done in the core): 11 per-quantity overrides, `"auto"`,
  `"cloudy"`; persisted. Client adoption pending.
- **Weak assertions** (done): population resume now asserts two bit-identical
  resumes and positions within 1 mm (measured 2 um); door-to-door paths assert
  every household's legs, not a count; the crash test asserts kills on both
  sides of the commit point (adaptive delay); chunk edges compare all eight
  neighbours for all four arrays; `TestFullErosionDeterministic` runs under
  `-race` (CI). ACCEPTANCE rows corrected.

## Observed flakiness (not caused by these changes, watch)

- `test_sim_e2e:test_native_destruction_debris_persists_through_reload`
  failed once in CI on PR #19 (one component 0 -> 1 after reload) and passed
  on the rerun and in 3 local runs; the core-side convergence of updates is
  covered by `wiring.TestUpdatesConvergeAfterCollapse`.
- `sim.TestComponentRouting` panicked once in CI (a complete chunk without
  TERRAIN in the test client); 30 local `-race` runs pass; the test client now
  fails with a diagnostic message instead of a nil dereference.
- `wiring.TestInterruptedSaveRecovery` failed once at load ~150-190 before
  its assertions were reworked (adaptive kill delay).
