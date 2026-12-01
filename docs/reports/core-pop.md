# Core population: residents, routines, pedestrian navigation, near/far tiers

Branch `feat/core-pop`. Date 2026-12-01. Apple M2 (8 cores), Go 1.26.2. Stdlib
only (no new dependencies). Status tags: **VERIFIED** (executed, test named),
**UNVERIFIED** (not executed; reason given).

![walkway graph, seed 1234 (240 m crop)](img/pop-walkways-seed1234.png)

(`ULTRAREAL_RENDER=<dir> ULTRAREAL_RENDER_SEED=1234 ULTRAREAL_RENDER_VIEW=240
go test ./pop -run Render`. Blue sidewalk edges, yellow crossings, orange front
paths / park paths, cyan door nodes, white park benches; brown footprints,
light grey sidewalks and driveways, light green lots, dark grey carriageway.)

## 1. What exists

`core/pop` gives every settlement a population that is a pure function of
the world seed, the settlement plan, the environment's calendar and weather,
and one short list of persisted deviations:

| part | file | what it does |
|---|---|---|
| Census | `census.go`, `identity.go` | one household (1-5 people) per house with a walkable entrance, generated from (seed, building id): ages, sex, occupation, carer of young children, walking speed, chronotype, two friend households; identities (appearance, clothing colours, name) regenerated on demand |
| Walkway graph | `graph.go` | sidewalks on both sides of every street, crossings at junction mouths and beside every junction, turning-circle rings, front paths (with a walk-around for side doors), park benches, an off-map portal on the entry road; edges ≤ 1.5 m, every piece validated; A* with a path cache |
| Interiors | `buildings.go` | per house (lazy): sleeping / sitting / desk / standing spots from the generated furniture (beds, chairs, sofas), room graph through interior doors and the stair, a route from every spot to the outside of the entrance; bed assignment (couples share the master bed) |
| Plans | `model.go` | a plan per person per day (04:00 to 04:00): sleep, home spots by time of day, work / school / errands off the map, leisure walks (park bench or a turnaround point 120-400 m away), visits to friends; weather-, daylight- and weekday-aware; displacement windows |
| Closed form | `model.go` | `Model.StateAt(resident, simTime)`: activity, purpose, building / room / storey, position, heading, speed - no stepping |
| Near tier | `near.go`, `population.go` | the people inside the viewer's detail radius, nearest first up to a cap, advanced every Tick on their plan legs with keep-right passing and following lag; NpcIdentity / NpcPlace / NpcBatch pushes |
| Engine glue | `population.go` | `pop.Factory` (sim.PopulationFactory), `EnvSky` (env calendar, precipitation, sun), displacement from the settlement's building state, meta persistence |

## 2. API

```go
m := pop.NewModel(cfg, plan, ground /* graded ground height */, sky /* pop.Sky */)
st, err := m.StateAt(i, simTime)      // closed form, safe for concurrent use, allocation-free
m.Census().Residents(); m.Census().Person(i); m.Census().Identity(i) // proto.NpcPerson
m.Graph()                             // walkway graph (Node, Edges, Portal, Door)

p := pop.New(m, structureSource, maxActive)        // sim.Population (+ PopulationPersister)
p.Advance(simTime, simDT, realDT, viewer, emit)    // per Tick; pushes messages through emit
p.Stats(); p.Info(info); p.MarshalState(); p.RestoreState(b); p.EnvChanged()

pop.Factory(ctx, sim.WorldContext{...})            // what core/wiring plugs in
type Sky interface { CalendarOffset() float64; Rain(t float64) float64; SunUp(t float64) float64 }
type StructureSource interface { StructureVersion() uint64; BuildingIntegrity(world.EntityID) float64 }
```

## 3. Wire semantics for the Godot client

Authoritative text: `docs/PROTOCOL.md`, section "Population". Summary:

- **When**: while the client sends Tick and has sent SetViewer, every 0.2 s
  of real time: `NpcIdentity` (people entering the active set) -> `NpcPlace`
  (entries and changes) -> `NpcBatch` (every active person). An id missing from
  a batch left the active set. An empty batch is sent once when the last one
  leaves. All three are control-lane pushes with `req` 0.
- **Who**: people within `detail_radius_m` of the viewer (horizontal distance)
  who are on the map, nearest first, at most `max_active_npcs` (config; 0 =
  128, `small` preset 32). Active people are kept up to radius + 6 m
  (hysteresis). Selection runs at 2 Hz and whenever the viewer moves > 4 m.
- **NpcBatch** (existing layout, unchanged): `x,y,z` feet position (seat
  surface when sitting, mattress top when sleeping), `heading` =
  `atan2(dx, dz)` (Godot `Basis(UP, heading)`, local +Z = facing), `speed` m/s
  (0 unless walking), `activity` 0 idle / 1 walking / 2 sitting / 3 sleeping /
  4 working / 5 talking / 6 distressed, `flags` 1 indoors, 2 entered (first
  batch: place, do not interpolate).
- **NpcIdentity** (new, 0x8E): id, household, home building, appearance seed,
  sex, age, occupation, build, skin, hair colour / style, flags (glasses,
  beard), height, top / bottom sRGB, name. Enough to pick and tint a procedural
  character; `appearance_seed` for anything else.
- **NpcPlace** (new, 0x8F): id, building (0 outdoors), purpose (0 home,
  1 sleep, 2 commute, 3 work, 4 school, 5 errand, 6 leisure, 7 visit,
  8 displaced, 9 away), storey, room type (255 outdoors). Clients that do not
  render interiors hide people with flag 1, or show them at a window.
- **WorldInfo** `info_json.population`: residents, households, vacant houses,
  age bands, occupations, household sizes, `max_active`, the enum names
  (`activities`, `purposes`, `occupation_names`), portal position, walkway
  node/edge counts; `null` without houses.
- **Stats**: `npc_residents`, `npc_households`, `npc_active`,
  `npc_active_cap`, `npc_in_radius`, `npc_away`, `npc_displaced`,
  `npc_tick_us`.
- Golden vectors: `core/proto/testdata/npc_identity.*`, `npc_place.*`
  (`npc_batch.*` unchanged).

## 4. How it works

**Households.** Size ~ round(1.3 + 2.1·population_density + 0.9·N(0,1)),
clamped to 1..min(5, bedrooms+1). Types by size: singles (22-90), couples
(24-66 or 66-88), single parents, flatmates, couples with children (child ages
keep parents ≥ 20 years older), three generations. Occupations by age: < 5
young child, 5-17 pupil, 18-22 student / commuter / not working, 23-66 commuter
68 % / works from home 12 % / homemaker 10 % / not working 10 %, ≥ 67 retired.
A household with a child under five always has an adult at home who is that
child's carer. Speeds: 1.15 m/s (5-9), 1.30 (10-15), 1.38 ± 0.10 (+0.04 male,
16-64), 1.20 (65-74), 1.00 (75+), ±8-10 %; leisure ×0.92, commute ×1.04.

**Walkway graph.** Sidewalk centre lines at `half_asphalt + verge +
sidewalk/2` sampled every 4 m (only on sidewalk surface); gaps up to 30 m along
a sidewalk (junction mouths) are bridged by crossing edges; a crossing of the
parent road 2.5 m beside each junction mouth; dangling sidewalk ends joined to
the nearest other sidewalk within 12 m; cul-de-sac rings; door nodes 0.95 m in
front of the entrance joined to the nearest reachable sidewalk node, or around
the house's corners when the house blocks the way (side doors); park benches;
the portal 40 m before the entry road's first junction or lot (at the world
edge when the settlement starts there). Every edge is split into ≤ 1.5 m pieces
and each piece is validated at 0.2 m: on sidewalk / lawn / paving, natural
ground only in runs ≤ 0.6 m (the 0.3 m strip between sidewalk and property
line), never within 0.3 m of a footprint, carriageway only on crossing edges.
Only the component holding the portal is kept. Heights: graded ground at
every node, linear in between (within 0.17 m of the ground, measured).

**Interiors.** Spots: beds (two per double bed), kitchen / dining chairs,
living-room sofa seats (two per sofa) and chairs, study chairs (desks), room
centres of kitchen, living room and hall. Routes go spot -> door of the room
toward the entrance (points 0.35 m inside each room, crossing inside the door
opening) -> ... -> stair (foot to top along the flight) -> entrance -> 0.95 m
outside; walks between two spots of one house join the two routes in their
first common room. Every route segment is tagged with the room it lies in.

**Plans.** Wake-up (usual time ± ≤ 30 min, +1 h on weekends for 13+) and
bedtime (≥ 7 h before the next usual wake-up; later on Friday/Saturday). At
home: bed -> kitchen (40 min) -> living room (or the study desk for remote
workers on weekdays) -> kitchen for dinner at 18:00-18:30 (45 min) -> living
room -> bed. Outings, each a walk out, a stay and a walk back, dropped if they
would overlap or end within 30 min of bedtime:
commuters / students on 93 % of weekdays (leave 0.8-1.3 h after waking, 8.5-
9.7 h away; students 5-9 h), pupils on 96 % of weekdays (leave 07:33-07:57,
back 15:00-15:45), errands off the map (40 % for people at home, 15 % others,
+30 % on Saturdays, ×0.4 on Sundays, ×0.5 in heavy rain; 35-105 min), leisure
walks (30 %, 60 % retired, 50 % weekends; evenings on weekdays for workers,
10:00-17:30 otherwise; only between 07:30 and 20:30 while the sun is above
-3°, never in heavy rain; park bench 10-40 min or a turnaround pause), visits
to a friend household (12 % weekday evenings, 30 % weekend afternoons, ×0.6 in
heavy rain, age ≥ 8, never to an uninhabitable home; 30-120 min, talking on
their sofa). Young children copy their carer's plan. Weather and sun come from
`core/env` (`EnvSky`): precipitation rate / 10 mm/h, sun elevation; the
calendar offset follows `set_time_of_day_h` / `set_day_of_year`. Weekday =
(calendar day + seed offset) mod 7.

**Closed form.** The state at sim time T: calendar time = T + offset, plan day
= floor((cal - 4 h) / 1 day), plan built from (seed, person, day, sky,
displacements) into a pooled scratch plan, segment found by binary search, walk
position = leg geometry at (cal - t0) × speed. 1.7 µs per query cold, 40 ns
from a cached plan.

**Near tier.** Each Tick (engine goroutine): plan states of all active people
(plans cached per person and day, invalidated on day change, EnvControl or a
displacement change); avoidance over a fixed-capacity spatial hash (2 m cells):
oncoming people within 2 m both shift to their right (0.5 m), faster people
overtake on the left, a slower person < 0.8 m ahead in the same lane adds lag
(≤ 2 m) that is made up at 25 % extra speed; default keep-right offset 0.2 m;
lateral offsets relax with τ = 0.7 s and fade to zero within 2.5 m of either end
of the outdoor part of a walk (doors, benches). Rendered position = plan leg at
(s - lag) + lateral offset. Entering the near tier sets lag = lateral = 0, so a
person appears exactly where the plan says (`TestNearEntryMatchesSchedule`);
leaving drops them while they are ≤ 2.6 m from their plan position.

**Displacement.** The settlement layer reports `BuildingIntegrity` (mass share
of above-ground exterior/structural components still standing) and a
`StructureVersion` counter. When the version changes, every home is checked:
below 0.7 a displacement window opens at the current calendar time; back at or
above 0.7 (a chunk Reset rebuilt it) the window closes. Inside a window people
at home walk out at once; people away come back to the curb instead of going
in; everyone lingers 20-45 min in front of the house ("distressed"), then
leaves the map; on the following days they stay away; when the window closes
they walk back from the portal and resume their routine.

**Persistence.** Only the windows are stored, in the world meta field `pop`
(`{"v":1,"displaced":[{"building":"<id>","since":<cal s>,"until":<cal s, absent
while open>}]}`), committed with every save like the environment state;
windows that ended before yesterday are pruned. Everything else is regenerated.
Sim time is the engine's.

## 5. Modelled versus approximated

| modelled | approximated / not modelled |
|---|---|
| households with plausible size, age structure, parents/children age gaps, carers for young children; occupations by age | no births, deaths, moving house, relationships beyond household + two friend households; no employers or schools on the map |
| individual chronotypes, weekday/weekend rhythm, work/school hours, errands, leisure, visits; rain and darkness suppress walks | no holidays, illness beyond a daily absence probability, seasons only through daylight; no shift work (everyone is home asleep at 04:00) |
| walking on sidewalks, crossing only at junctions, front paths to doors, indoor routes through doors and stairs, age-dependent speeds | no cars or buses: commuting means walking to the portal and vanishing; no traffic lights, no waiting at crossings; jaywalking never happens |
| near tier: keep-right passing, overtaking, following lag | no collision with props, vegetation or the player; no reaction to obstacles the client reports (out of scope); indoor furniture is walked through on the way to a seat |
| beds, seats and desks from the generated furniture; couples share the master bed | indoor moves between spots are walks on short routes; nobody uses bathrooms; no cooking or other animations beyond the activity enum |
| displacement from real structural damage (core/structure state), persisted | displaced households are just "away"; no shelters, no reaction to damage of other houses, no panic or evacuation behaviour beyond the household |
| exact closed-form state for anyone at any time (far tier) | far tier is not a statistical aggregate: it is the exact per-person schedule evaluated on demand; selection evaluates everyone at 2 Hz (fine for thousands of residents, not for city scale) |
| the client's clock jumps / weather overrides change plans | after an EnvControl or a displacement change, near-tier people may jump to their new plan position (plans are re-evaluated, not blended) |

## 6. Tests (all PASS; `go test ./...` and `go test -race ./...`)

| requirement | test | result |
|---|---|---|
| census plausible and reproducible | `pop.TestCensusPlausibleAndDeterministic` (4 seeds: 1-5 people, unique ids, ages/occupations/carers, every house reachable, rebuild identical incl. identities) | PASS |
| population scales with density | `pop.TestPopulationScalesWithDensity` | 97 / 139 / 179 residents at density 0 / 0.5 / 1 (63 houses) |
| determinism, order and goroutine independence | `pop.TestStatesOrderAndGoroutineIndependent` (sequential vs 8 goroutines, shuffled, cold caches: identical) | PASS |
| week plausibility | `pop.TestWeekPlausibility` (4 seeds × every resident × 7 days, 60 s samples: valid positions, nobody faster than 1.75 m/s between samples, sleeping only at home, ≥ 6 h sleep every night; commuters away on 90-94 %, pupils at school on 93-99 % of weekdays; visits, leisure and errands all occur) | PASS |
| nobody teleports, plans continuous | `pop.TestPlansContinuous` (every segment boundary and every 04:00 day boundary, 8 days, ≤ 1 cm) | PASS |
| nobody inside a wall or on a roof | `checkPosition` in the week test and the path test: indoors inside a room (or a door opening / over the stair) at floor..furniture height, outdoors outside every footprint and within 0.35 m of the graded ground | PASS |
| path validity | `pop.TestWalkwayEdgesWalkable` (every edge at 0.2 m; crossings only at junctions), `pop.TestDoorToDoorPathsValid` (4 seeds, every household: home <-> portal, every park bench, its friends' guest spots, its own bed and sofa, both directions; every leg sampled at 0.25 m; indoor polylines change rooms only through door openings) | PASS |
| weather / daylight | `pop.TestWeatherAndDaylight` (constant heavy rain: 0 leisure walks instead of 381, errands 109 instead of 222; walks only in daylight) | PASS |
| far tier = stepping | `pop.TestFarTierNeedsNoStepping` (stepped across the 04:00 boundary vs a fresh model evaluated directly: identical states for all residents) | PASS |
| near/far transition | `pop.TestNearEntryMatchesSchedule` (entering = exactly the schedule; 10 min at 30 Hz within 2.55 m of it, never inside a building) | PASS |
| tick-size independence | `pop.TestTickSizeIndependence` (60 Hz vs 5 Hz for 5 min, 142 active: same set, positions equal to < 1 mm) | PASS |
| local avoidance | `pop.TestLocalAvoidance` (dense town at rush hour, 1000 active: every oncoming pair the plans put < 0.5 m apart kept ≥ 0.96 m apart) | PASS |
| cap respected, nearest first | `pop.TestCapNearestFirst` (cap 7: exactly the 7 nearest visible, ties by id; Stats counts) | PASS |
| message protocol | `pop.TestPushSequence` (identity -> place -> batch, entered flag once, no repeated identities, one empty batch on leaving) | PASS |
| destroyed home | `pop.TestDisplacedHousehold` (residents out within 10 min, curb, away for 36 h, friends do not visit, persisted windows restore identical plans, residents return after reconstruction) | PASS |
| through the engine, save / reload | `wiring.TestPopulationThroughEngine` (production wiring, disk store: NPC messages over the protocol, foundations destroyed -> household displaced -> nobody in the ruin -> Save -> new engine on the same directory: still displaced, nobody inside), `wiring.TestPopulationSaveReloadResume` (copy of the save loaded twice: the resumes are bit-identical; against the saving session, 12.5 s of ticks give the same people, identities, places and activities, and positions within 1 mm; avoidance offsets are transient and not persisted) | PASS |
| soak, bounded memory, no goroutines | `pop.TestSoakBoundedMemoryNoGoroutines` (30,000 ticks, 16.7 simulated hours, moving viewer: heap 20.1 -> 19.2 MiB, no goroutines, no plan errors) | PASS |
| allocation-free steady tick | `pop.TestSteadyTickDoesNotAllocate` (0 allocs per tick) and `BenchmarkTick` (0 B/op) | PASS |
| wire format | `proto.TestGolden` (`npc_identity`, `npc_place`), `proto.FuzzDecode` seed corpus | PASS |
| -race | `go test -race ./pop ./wiring ./sim ./settlement ./proto ./world` | PASS |

## 7. Benchmarks (2026-12-01, load average 2.5-3.7 from another job sharing the machine)

`cd core && go test ./pop -run x -bench . -benchtime 2s`; `Tick` and `Far*` on
a dense 2 km town (481 houses, 1,480 residents), weekday 07:45:

| benchmark | time/op | allocs |
|---|---|---|
| Tick, 50 active (60 Hz tick incl. amortised 2 Hz selection over all 1,480 residents and 5 Hz message building) | 10.2 µs | 0 |
| Tick, 200 active | 40.6 µs | 0 |
| Tick, 1000 active | 159 µs | 0 |
| far-tier state query, cold (plan built + evaluated) | 1.69 µs (590,000 queries/s; 10^5 people in 0.17 s of one core) | 0 |
| far-tier state query, cached plan | 40 ns | 0 |
| walkway graph, 1 km suburb (81 houses, 4,813 nodes) | 34.9 ms | 14 k |
| walkway graph, 2 km town (481 houses, 21,669 nodes) | 174 ms | 65 k |
| whole population model, suburb (graph + census) | 34.9 ms | 15 k |
| world open (`wiring.BenchmarkColdLoadModifiedWorld`) | 158 ms (was 122 ms without population) | |

## 8. Changes outside core/pop (minimal, additive)

- `core/proto`: messages 0x8E NpcIdentity, 0x8F NpcPlace (`npc.go`), golden
  vectors; `docs/PROTOCOL.md` section "Population", Stats fields, config field.
- `core/world`: `Config.MaxActiveNPCs` (`max_active_npcs`, 0..4096, omitted
  when 0) with validation.
- `core/sim`: `Population` interface, `PopulationFactory`, `ViewerState`,
  `PopulationStats` (embedded in Stats), `PopulationPersister` (meta field
  `pop`), `WorldContext.Settlement/Environment/SimTime`; the engine creates the
  population after the environment, calls `Advance` from Tick (also while paused,
  with sim dt 0), `EnvChanged` from EnvControl, and counts a displacement change
  as unsaved state.
- `core/settlement`: `Layer.StructureVersion`, `Layer.BuildingIntegrity`.
- `core/wiring`: `pop.Factory` in `Components`.

## 9. Limitations and open items

- One neighbourhood per world (settle's limit); populations are thousands,
  not cities. Selection evaluates every resident at 2 Hz (~0.1 ms per 1000
  residents with cached plans); city-scale needs spatial bucketing of plans
  or a true statistical aggregate - not done.
- No vehicles; commuters walk to the portal. No traffic interaction, no
  waiting at crossings.
- Near-tier avoidance is between NPCs only; the player, props, vegetation and
  client-reported obstacles are ignored (out of scope by the task).
- Indoors, people walk straight between door points; furniture is not avoided
  on the way to a seat; the stair is a straight flight between its foot and
  top (the house generator's only stair type).
- Ground heights come from the graded settlement terrain at open; later
  terrain edits (digging) do not move walkways.
- EnvControl clock jumps and weather overrides re-plan the day: visible people
  may jump to their new positions.
- The Godot client does not render these messages yet (the game engineer on
  `feat/game-sim-client` owns that); semantics are fixed by the golden vectors
  and this report.
- Runs on the Go side are VERIFIED on darwin/arm64 and CI linux/amd64; Windows
  UNVERIFIED (no host).
