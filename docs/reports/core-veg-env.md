# Report: vegetation placement (core/veg) and environment simulation (core/env)

Branch `feat/core-veg-env`. Stdlib only (no new dependencies). Both packages
are wired into `ultrareal-sim` (`core/cmd/ultrareal-sim/components.go`).

![512 m x 512 m, forest preset, climate 0.5, vegetation_density 0.5](img/veg-temperate.png)
![boreal (climate 0.3, density 0.8)](img/veg-boreal.png)

(`ULTRAREAL_RENDER=<dir> go test ./veg -run Render`; 1 px = 1 m; crowns drawn
at full radius: dark greens oak/beech/alder/spruce/pine, light green birch,
olive hazel shrubs, yellow grass tufts, cyan ferns, magenta reeds.)

## 1. API

### core/env

```go
m := env.New(cfg, simTime)                  // or env.Factory(ctx, cfg, simTime)
m.Advance(simTime, dt) (proto.EnvState, bool) // sim.Environment: state + "push now"
m.Control(jsonDoc) error                    // sim.Environment: EnvControl
m.MarshalState() / m.RestoreState(b)        // sim.EnvironmentPersister (world meta "env")
m.WeatherAt(t) env.Weather                  // full state: pressure, cloud, precip mm/h, snow fraction,
                                            //   storm, wind/gust speed+dir, T, dew point, RH, fog
m.TemperatureAt(t, altM)                    // for other systems (lapse rate 6.5 K/km)
m.Calendar(t) (dayOfYear, hour); m.SunDirection(t); m.MoonPhase(t)
m.Strikes(t0, t1, fn(t, distKm))            // lightning, deterministic per sim second
env.SunPosition(lat, day, hour) (elevation, azimuth); env.Declination(day); env.SunDirection(...)
env.NewClimate(cfg) Climate                 // latitude, annual mean, seasonal/diurnal amplitude, tree line
env.SaturationVaporPressure, RelativeHumidity, FogVisibilityM, PresetNames
```

### core/veg

```go
g, _ := veg.NewGenerator(cfg, terrainGen, hasSea, veg.Options{Factor: plan.VegetationFactor /* optional */})
g.AppendChunk(ctx, chunk, lod, terrainSection /* heights for y, may be nil */, destroyed *veg.Destroyed, dst) ([]proto.Plant, error)
g.Count(ctx, chunk)                         // LOD-0 plant count (valid indices)
g.Species() / veg.SpeciesTable()            // WorldInfo species (JSON-ready)
veg.Destroyed                               // per-chunk destroyed index set; MarshalBinary/UnmarshalBinary = layer-3 blob
veg.NewComponent(g, layerStore)             // sim.Vegetation: FillChunk, ApplyEvent, ResetChunks, Info
veg.Factory(opts) sim.VegetationFactory     // uses opts.Factor, else WorldContext.VegetationFactor
```

### Changes to core/sim (minimal)
- `WorldContext.VegetationFactor func(x, z float64) float64`, filled by the
  engine when the settlement implements `sim.VegetationFactorer`
  (`VegetationFactor(x, z) float64` — `settle.Plan` already has exactly this
  method, so a settlement adapter that embeds or forwards to the plan gets
  vegetation clearing for free). Without a settlement, the factor is 1.
- `layerView.Chunks()` so a whole-world Reset can find vegetation deltas
  written in earlier sessions (veg uses it through an optional interface).
- `sim.EnvironmentPersister` (optional): the engine stores
  `MarshalState()` in the world meta field `env` on every commit and calls
  `RestoreState` right after the factory on load.

## 2. Wire semantics the Godot client must know

All documented in `docs/PROTOCOL.md` (VEGETATION bullets, "Environment"
section). Summary:
- VEGETATION: trees first, then shrubs/ground plants by LOD rank; LOD 1-3
  lists are **prefixes** of the LOD 0 list, so indices are stable across
  LODs (LOD 3 = trees only). Indices refer to LOD 0.
  `y` = bilinear interpolation of the same frame's TERRAIN heights (sits on
  the rendered, graded, edited surface). Collide only `tree` species
  (trunk cylinder `trunk_radius_m * scale`).
- EnvState: `sun_dir` +X east, -Z north, Y up; `wind` = air velocity incl.
  gusts; temperature at sea level (-6.5 K/km); `rain` = mm/h / 10, `snow` =
  w.e. mm/h / 5; fog -> visibility `20000 * 400^-fog` m; `lightning` = km to
  the nearest strike since the previous push (0 = none; a strike pushes
  immediately). Pushes: every 0.25 s of real time while ticking (real dt =
  sim dt / time_scale), on every EnvControl, on strikes; none while
  time_scale = 0 and nothing changes.

## 3. How it works

### Environment
- **Calendar**: calendar seconds = sim time + offset (persisted). New worlds
  start on 1 May 09:00. `set_time_of_day_h` / `set_day_of_year` change the
  offset only; sim time (and therefore the weather process) is untouched.
- **Sun**: Spencer (1971) declination series, hour angle 15 deg/h from
  local solar noon, standard elevation/azimuth spherical trigonometry.
  Latitude from climate: `85 * (1 - climate^1.25)` (northern hemisphere).
- **Climate baseline**: zonal annual mean `27 - 0.0068 lat^2` C, seasonal
  half-amplitude `1 + 0.22 lat` K peaking on day 200 (4-week lag after the
  solstice), diurnal cycle peaking 15:00 damped by cloud, mean dew-point
  depression from climate. Tree line where the warmest-season mean drops to
  10 C (used by veg; ~1900 m at climate 0.5).
- **Weather**: a low-dimensional state that is a pure function of sim time
  and the seed (C2-smooth 1D gradient-noise fBm per variable, lattice values
  hashed from `seed.Derive(seed, EnvEvents, k)`): synoptic pressure anomaly
  (3.5-day systems) and its tendency, air-mass moisture (2.2 d) and
  temperature (4.5 d) anomalies, wind direction drift (2.5 d), frontal
  detail (5 h), rain bands (70 min), convective cells (50 min), gusts (7 s)
  and gust direction (25 s). Derived: frontal forcing = low + falling
  pressure + moist air -> cloud and frontal rain; convective instability =
  warmth x moisture x afternoon heating x cell -> showers, thunderstorms
  (storm intensity) and outflow cooling; precipitation scaled by saturation
  vapour pressure of the air mass (Clausius-Clapeyron: cold climates are
  dry); dew point from the air mass, RH by the Magnus formula; fog where RH
  is near saturation with light wind and no heavy rain; wind speed from
  pressure depth/tendency, storms and daytime mixing, prevailing direction
  by latitude band (trades / westerlies / polar easterlies), veering with
  fronts. Rain/snow split by air temperature (-0.5..+2.5 C ramp).
- **Surface state** integrated on a fixed 60 s sim-time grid (state at T is
  independent of tick sizes; the partial step to T is evaluated, not
  committed): snow pack as SWE + depth (fresh snow 100 kg/m3, compaction
  toward 400 kg/m3, tau 6 d), melt by degree-day (4 mm/K/day) + clear-sky
  radiation + rain-on-snow heat (c_w/L_f); surface water film (0.8 mm
  interception) from rain, melt and dew, evaporation from vapour-pressure
  deficit x wind plus sunshine, slowed below freezing. Jumps over a year
  restart the integration one year before the target. New worlds integrate
  the 60 preceding days so a winter start already has snow.
- **Overrides**: weight and parameter vector move linearly in sim time
  (90 s for the full range) and are evaluated analytically from the last
  change, so they are tick-size independent too.
- **Lightning**: per sim second, a strike happens when
  `hash(seed, second) < 0.12 * storm^2` (about 7/min in a full storm);
  distance uniform over a 15 km disc. Storm sampled every 30 s.

### Vegetation
- **Three candidate grids** in world coordinates: trees 2.5 m, shrubs 2 m,
  ground 1.5 m cells, one jittered candidate per cell, every attribute from
  a hash of the cell (`seed.Vegetation` domain). A chunk evaluates the cells
  covering it plus the conflict radius, so a plant near a border is computed
  identically by both chunks.
- **Habitat** from a 4 m world-aligned lattice of unmodified terrain samples
  (height, moisture, stream channel, height above sea/lake) plus noise
  fields, interpolated bilinearly in absolute lattice coordinates
  (bit-identical across chunks): temperature = annual mean - lapse x
  altitude, effective moisture (+ riparian), slope from the height gradient,
  tree line / dwarf-shrub line / plant line from the warmest-season mean
  (10 / 4 / 1 C).
- **Existence probability**: density knob x habitat suitability x stand
  structure x tree line x settlement factor (exact point value, plus a 5x5
  binomial blur on an 8 m lattice for edge thinning toward the
  neighbourhood). Stand structure = two-scale noise (280 m, 70 m) against a
  threshold set by `vegetation_density`: dense stands, glades, scattered
  lone trees; streams get riparian strips. Trees also need the settlement
  factor > 0 at 1.2 m around the trunk (no trunks on kerbs/driveway edges).
  Water: no trees below 0.6 m above standing water or in stream beds; reeds
  only at very wet margins.
- **Species mix**: suitability (bell curves over temperature and moisture,
  slope limit) x abundance x 160 m patch noise (stands dominated by one
  species) x riparian affinity (alder, reeds) x pioneer bonus for birch in
  open ground. Size: log-normal scale reduced in poor habitat/near the tree
  line.
- **Spacing**: within the tree and shrub layers, a candidate is removed
  when an existing candidate with a higher hash priority lies closer than
  the mean spacing of the two species (Matern type-II thinning). Only
  pre-pass existence is read, so the result is order independent and the
  minimum distance is exact across borders. Shrubs avoid tree candidates
  within 1 m, ground plants avoid trees/shrubs within 0.6 m.
- **LOD**: non-trees carry a hash rank (shrubs x0.4); the list is sorted by
  rank after the trees and cut at 0.3 (LOD 1), 0.06 (LOD 2), trees only at
  LOD 3. Ground candidates above the cut are skipped before any habitat work,
  LOD 3 skips shrubs and ground entirely.
- **Destroyed plants**: `VegetationDestroyed` is validated against the LOD-0
  count, stored as a varint-delta index list in store layer 3 (copy-on-write
  cache), applied as state 1; Reset clears it (whole-world reset enumerates
  the store).

## 4. Physically modelled vs. plausible approximation

| modelled (standard formulas) | approximation / stylized |
|---|---|
| solar declination (Spencer), hour angle, elevation/azimuth, polar day/night | no equation of time, no leap years, no longitude; latitude derived from the climate knob, northern hemisphere only; flat world (no cube-sphere) |
| saturation vapour pressure (Magnus), RH from dew point, rain/snow phase by temperature | dew point = air-mass value from noise, not a moisture budget |
| standard lapse rate 6.5 K/km | EnvState temperature is at sea level for the whole world (no per-viewer altitude); no inversions |
| snow: SWE, fresh-snow density, compaction, degree-day melt, rain-on-snow heat (c_w/L_f) | radiation melt is a fixed coefficient; no snow redistribution by wind, no slope/aspect |
| evaporation from vapour-pressure deficit, wind, sunshine (Penman-like structure) | coefficients chosen for plausible drying times (~1-2 h in sun), single water-film reservoir, no soil moisture or puddles |
| Clausius-Clapeyron scaling of precipitation with air-mass temperature | weather "dynamics" are smooth noise processes with physically motivated couplings (low/falling pressure -> fronts, warm+moist+afternoon -> convection), not a fluid model; one point weather for the whole world (no spatial fronts moving across the map) |
| zonal temperature, seasonal lag, prevailing wind belts | climatology tuned to plausible statistics (temperate test world: 10.5 C mean, Jan -1 / Jul 22 C, ~1200 mm/yr, 9 % rain hours, fog 2 %), not to a real station |
| tree line from warmest-season 10 C isotherm; species temperature/moisture/slope ranges | species table values are stylized from European/boreal/tropical ecology, not measured; moisture is terrain's 0..1 index, not soil water |
| Matern-II blue-noise spacing per layer | stand structure, glades and patches are noise fields, not succession/competition dynamics |

## 5. Tests (all PASS: `go test ./...` and `go test -race ./...`, darwin/arm64)

env: TestDeclinationKnownValues (equinoxes 0 +-0.6 deg, solstices +-23.44 +-0.1), TestSunPositionKnownCases (equator equinox noon overhead, 40N and Greenwich June noon 73.44/61.96 deg, December noon, 80N midnight sun 13.44, 80N polar night, sunrise/sunset azimuth 90/270, equator June sun in the north), TestPolarDayAndNight, TestSunDirectionFrame, TestClimateDerivation, TestMoonPhase, TestClimatologyPlausible (one year hourly for polar/temperate/tropical worlds: temperature, seasons, cloud, rain frequency, annual precipitation, fog, thunderstorms, snow pack; skipped under -race), TestDeterministicPerSeed, TestTickSizeIndependence (10 s vs random 0.5-900 s vs 7 h ticks, with overrides and a calendar jump at the same sim times: bit-identical state), TestWeatherIsPureFunctionOfSimTime, TestSurfaceMonotoneResponses (rain raises wetness; drying increases with wind, warmth, sun; freezing + precip raises snow depth every step; 1.5 mm w.e. = 1.5 cm; melts within a day at +6 C), TestOverrideBehaviour (half-way blend exact, presets reached after 90 s, bounded rate on preset switch, release returns to bit-identical natural weather, snow preset below -3 C, unknown preset rejected), TestRainPresetRainsInWinter, TestCalendarControls, TestPushCadence (4 Hz real time at x1, x60, x10^4; none at time_scale 0), TestLightning (rate, distance range, interval-split invariance, none in clear weather), TestSmoothnessBounds (1 s steps at random times and around the strongest thunderstorm: largest changes temp 0.012 K/s, cloud 0.003/s, rain 0.011/s, wind 3.5 m/s per s incl. gusts — limits 0.05, 0.008, 0.02, 4), TestYearFastForward (a year at 10^4x with 60 fps ticks: no NaN/out-of-range, calendar exact, winter snow pack, end state identical to 5-day ticks), TestHugeJumpIsBounded, TestPersistenceRoundTrip (mid-blend, off-grid save: identical state and identical continuation; corrupt states rejected), TestCalmComplexity, TestFactoryRejectsInvalidConfig.

veg: TestDeterministicAndSeedSensitive, TestOrderAndGoroutineIndependence (shuffled, 8 goroutines, region cache 4), TestSpacingHoldsAcrossChunkBorders (3 climates, trees and shrubs: no pair below the required distance, 22-191 close pairs spanning borders per case, min ratio 1.000), TestEachPlantInExactlyOneChunk, TestDensityMonotoneInKnob (0 -> barren; trees 676/1286/1613/1644 and totals strictly increasing over 0.25..1), TestLODSubsetsKeepIndices (prefix property, LOD 3 = trees, destroyed state by index), TestHeightsFollowFinalTerrain (y = TERRAIN bilinear at every LOD; plants in a dug crater are lowered), TestNothingUnderWaterAndRiparianStructure (12 wet chunks: nothing in water, no trees in stream beds or on the waterline, 224 reeds, 187 alders), TestSpeciesFollowClimateAndAltitude (boreal conifer share >= 0.5, temperate lowland broadleaf >= 0.6, tropics 100 % tropical; mountains: conifer share 20 % below 300 m vs 86 % above 900 m, no tree above the tree line), TestSettlementExclusion (real `settle.Plan`, suburb: nothing on cleared ground, roads, sidewalks or driveways, no trunk within 1 m of cleared ground; yard trees 28/ha vs 203/ha natural), TestAppendChunkAllocationFree (0 allocs), TestSpeciesTableConsistent, TestDestroyedEncoding, FuzzDestroyedDecode (seed corpus in `go test`; 20 s fuzzing run without failure), TestComponentLifecycle (destroy -> Effect + re-issued state, idempotent, out-of-range/wrong-kind/out-of-world rejected, reload from the layer store, whole-world reset via store listing, species JSON).

cmd/ultrareal-sim: TestComponentsWiredEndToEnd (sim.Engine with the production wiring: species in WorldInfo, VEGETATION on the TERRAIN surface, VegetationDestroyed re-issues the chunk with state 1, EnvControl push, ~4 Hz pushes over 2 s of ticks at x600 with the snow override effective, Save -> new engine -> Load resumes sim time, temperature, time of day and snow depth exactly and keeps the destroyed plant), TestSettlementVegetationFactorReachesVegetation. All pre-existing tests unchanged and passing.

## 6. Benchmarks

Apple M2, Go 1.26.2, darwin/arm64, 2026-12-01 ~04:00-04:15, 1-min load
average 4.8-6 (shared machine; a later rerun at load 12-14 was 10-40 %
slower and is not used). `cd core && go test ./env ./veg -run x -bench .`

| benchmark | time/op | allocs |
|---|---|---|
| env Advance, one 60 fps tick at x1 | 2.1 µs | 0 |
| env Advance, one tick at x10^4 (167 sim s: 3 grid steps, 167 lightning slots) | 13.5 µs | 0 |
| env WeatherAt (incl. gusts) | 0.95 µs | 0 |
| env one simulated day of surface integration (1440 steps) | 1.87 ms | 0 |
| env New (60-day spin-up; once per world open) | 104 ms | 1 |
| veg chunk, forest preset, LOD 0 (489 plants) | 1.70 ms | 0 |
| veg chunk, forest preset, LOD 3 (101 trees) | 0.96 ms | 0 |
| veg chunk, custom preset, LOD 0 (425 plants) | 1.53 ms | 0 |

`Component.FillChunk` adds 2 allocations (the output slice, sized once, and
the section struct) on top of the allocation-free generator. A simulated
year at 10^4x (189k ticks) plus the comparison run takes 1.7 s wall time in
TestYearFastForward.

## 7. Limitations / not done
- Vegetation roughly doubles per-chunk generation CPU (terrain tile LOD 0:
  1.24 ms; vegetation 1.7 ms, mostly the 529 terrain point samples and noise
  per chunk). A terrain batch-sampling API or caching the habitat lattice per
  region would cut it.
- Weather is one point time series for the whole world: no moving fronts,
  no spatial rain cells, no orographic precipitation; temperature/snow in
  EnvState are at sea level (no per-viewer altitude).
- Wetness/snow are world-global scalars, not per-chunk surface maps; no
  persistent environmental damage from storms.
- Strikes have no position or direction on the wire (one float); clients
  randomise the azimuth.
- Vegetation is static: no growth, seasons (leaf colour/fall is a client
  matter driven by day_of_year), wind sway or fallen-tree physics; a
  destroyed plant is just state 1.
- `climate` < ~0.15 yields polar desert (no plants at sea level) by design.
- Settlement wiring: `ultrareal-sim` does not configure a settlement yet
  (integration branch); once it does, implement `VegetationFactor` on the
  adapter (or embed `*settle.Plan`) and vegetation clears roads, drives and
  pads automatically (covered by the engine test with a fake settlement and
  by `TestSettlementExclusion` with a real plan).
- Cross-architecture bit-exactness has the same caveat as terrain (FMA).

## 8. Decisions
1. **Weather as a pure function of sim time** plus a fixed-grid integrator
   for the slow state: reproducible from the seed regardless of tick sizes,
   time scale or reloads; overrides are analytic in time for the same reason.
2. **Calendar offset separate from sim time**: setting the clock never
   changes the weather sequence, only sun and seasonal baseline.
3. **Matern-II hash-priority thinning** instead of sequential Poisson-disc:
   local, order independent and exact across borders at the cost of a lower
   maximum density (compensated by species spacing values).
4. **Prefix ordering for LODs**: index stability without sending dummy
   entries; the coarse LODs are cheaper (ground plants rejected before
   habitat evaluation).
5. **veg imports env** for the climate (tree line, lapse rate) so the
   vegetation and the weather agree on temperatures.
6. **Persistence through optional interfaces** (`EnvironmentPersister`,
   store listing) to keep the shared `sim` interfaces unchanged.
