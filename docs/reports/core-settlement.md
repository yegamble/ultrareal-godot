# Report: settlement planning, buildings, materials, structural integrity

Packages: `core/material`, `core/settle` (+ `internal/detrand`), `core/structure`,
debug tool `core/cmd/plandump`. Stdlib only. Branch `feat/core-settlement`.

![1 km² world, seed 7: neighbourhood (600 m crop)](img/settlement-seed7.png)
![floor plan of a single-storey L house with a study wing](img/house-floorplans.png)

(Rendered by `go run ./cmd/plandump -seed 7 -cx 0 -cz 0 -view 600 -out x.png`
and `-building 10`. Asphalt dark grey, sidewalks/driveways light grey, yards
light green, forest dark green, 2 m contours; dots: streetlights yellow, poles
brown, hydrants red, mailboxes blue, signs white, props magenta. Floor plans:
front of the house at the bottom; walls black, partitions grey, doors orange,
glass blue, beds blue, sofas red, tables/cabinets brown, fixtures white.)

## 1. Integrator API

### Material table — `core/material`
- `material.ID` = wire enum (0 concrete … 15 metal_sheet), `material.Table() []Properties`
  (JSON-ready for `WorldInfo.info_json.materials`), `Get(id)`, `MustGet(id)`.
- `Properties`: `density` kg/m³, `friction`, `restitution`, `youngs_modulus`,
  `tensile_strength`, `compressive_strength`, `shear_strength`, `flexural_strength` (Pa),
  `fracture_toughness` (Pa·√m), `yield_strain`, `ultimate_strain`, `brittle`.
  Every entry carries a source comment (Eurocodes EN 1992/1993/1996/338/572/520,
  ASTM, Das, Goodman, Ashby …). Composite products (RC, masonry) use smeared
  member-level values.

### Settlement plan — `core/settle`
```go
p := settle.NewPlan(cfg, terrain.Height /* settle.HeightFunc */, settle.WithWater(terrain.IsWater))
```
`NewPlan` is deterministic in (cfg, base, GenVersion), computed once, then
immutable; all methods are safe for concurrent use.

| ChunkData need | call |
|---|---|
| TERRAIN heights | `p.Height(x, z, base(x, z))` — graded height (pads, driveways, road beds, kerb step), continuous |
| TERRAIN aux bits 0-1 | `p.Surface(x, z)` → 0 natural, 1 asphalt, 2 sidewalk/driveway concrete, 3 yard/verge/park lawn |
| VEGETATION exclusion | `p.Cleared(x, z)` (bool) and `p.VegetationFactor(x, z)` (0 cleared, 0.12 yards, 0.3 park, 0.8 vacant lots, 1 forest) |
| MESH sections | `p.RoadMeshesIn(c) []settle.Mesh` — kerbs (concrete, collidable), collector centre dashes + stop lines (plaster_painted, vertex colour), driveway slabs (concrete, collidable); float32 chunk-local, ready to serialise |
| BUILDINGS | `p.BuildingsIn(c) []*Building`; `b.AllComponents(detail)` → components + links (head = exterior/structural, tail = interior, indices stable); `b.Interior()` regenerates the tail on demand (pure) |
| PROPS | `p.PropsIn(c) []Prop` (id, kind, world pos, quaternion); kinds: `settle.PropKinds()` for `WorldInfo.prop_kinds` |
| STREETLIGHTS / POINT FEATURES | `p.PointFeaturesIn(c)` (world float64 position: convert to chunk-local f32 when packing) |
| WorldInfo | `p.Summary()` (counts, population estimate, `spawn` on a sidewalk near the centre) |
| lookup | `p.Building(id)`, `p.Roads()`, `p.Lots()`, `p.Buildings()`, `p.Props()`, `p.PointFeatures()` |

`Component` mirrors the wire record: `Kind`, `Material`, `Flags` (1 load-bearing,
2 interior, 4 opening child), `Pos`/`Yaw`/`Size` (building-local, float64 →
float32 at packing), `Mass` kg, plus `Storey`, `Room` and structural metadata
(not on the wire). Health = 1 − structure damage, state = `structure.Status`.
`Building.Origin` is the footprint centre on the levelled pad (ground floor at
+0.15 m); `Yaw` follows Godot `Basis(UP, yaw)`; local +Z faces the street.

Ids: roads, lots, buildings and props get `world.EntityID`s from
`Derive(seed, domain, index…)` with the runtime bit cleared; component id =
index in the list.

**Swap at integration:** `core/settle/internal/detrand` (SplitMix64 `Derive` +
PRNG) is a clearly marked stand-in for `core/seed`. Replace its two functions
with `seed.Derive` / the seed PRNG (bump `world.GenVersion` if streams differ).

### Structural integrity — `core/structure`
```go
m, _ := b.StructureModel(detail, cfg.Gravity) // or structure.NewModel(elements, links, g)
st := m.NewState()                             // per-building mutable state (store deltas from it)
st.Remove(i)                                   // ComponentDestroyed
m.Impact(st, i, impulseNs)                     // impact damage (ComponentDestroyed impulse / collisions)
st.AddDamage(i, d)                             // ComponentDamaged
var sv structure.Solver                        // reusable scratch, one per goroutine
for _, f := range sv.Solve(m, st) { /* StructuralUpdate: f.Index → state 2 (detached) */ }
// st.Status[i] == structure.Damaged → state 1; st.Damage[i] → health
```
`Solve` returns only the components that failed in this call (reasons:
unsupported, tipped, crushed, bending, shear, broken). Zero allocations per
solve after warm-up.

## 2. How it works

### Planning (`settle`)
1. **Terrain cache**: base heights on an 8 m grid (≤ 400² samples for big worlds).
2. **Site**: candidate centres scored by mean slope, share of steep (>15 %) and wet
   ground, slight preference for the world centre so forest surrounds the
   settlement. The built-up area has an irregular radius (two sinusoids).
   Size scales with `UrbanDensity`.
3. **Entry collector**: A* on the terrain grid from the nearest world edge
   (16-neighbour moves, cost = length·(1 + 25·grade² + meander noise), grades
   > 14 % and water forbidden), Laplacian-smoothed; it continues as a *spine*
   grown across the site.
4. **Street growth** (tensor-field streamlines): local streets branch
   alternately left/right at block spacing (2 lot depths + reserve), each step
   steered toward the terrain field direction closest to the heading (contour
   or fall line, weighted by slope), a low-frequency meander field, a 35 m
   minimum radius and the grade limit. Growth stops at the site edge, on
   unbuildable ground, when running parallel to another street too closely,
   or by snapping to another street (T-junction). Up to three branching levels.
5. **Loops**: some dead ends (share grows with `UrbanDensity`) are extended
   with a tangent-continuous Bézier into a street ahead of them; the rest
   become cul-de-sacs with a 9 m turning circle (trimmed until clear).
6. **Finalize**: Catmull-Rom smoothing to 3 m spacing, junctions re-projected,
   **grade-limited profiles** (±15 m smoothing, held level across the other
   road's reserve at junctions, forward/backward clamp to 8 % collector / 10 %
   local; infeasible pinned pairs become cul-de-sacs), profiles in dependency order.
7. **Lots**: both sides of every street inside the site, rectangles following
   the road tangent, frontage 15–25 m and depth 31–40 m (narrower with
   `BuildingDensity`), rejected if they overlap a road reserve, turning circle,
   lot, water, steep ground (>6 m relief) or leave the site; the lot nearest the
   centre (plus neighbours on bigger plans) becomes a park (zone concept:
   `ZoneResidential`, `ZonePark`; road classes via `roadSpec`, so towns can add
   arterials/commercial zones).
8. **Houses** on occupied lots (occupancy from `BuildingDensity`), front
   setback 6–8.5 m, side 1.5 m, rear 7 m; pad = mean terrain under the footprint
   clamped to [road −0.6, road +2.2] m; straight driveway to the garage door or
   a parking spot.
9. **Grading index** (16 m cells): pads (flat apron +2 m, 7 m cut/fill blend,
   plus a *lock zone* — footprint + 0.5 m, fading over 1 m — inside which no
   other feature acts, so pads are exact), driveways (linear ramp kerb → pad),
   road reserves (profile across the full reserve, verge/sidewalk raised 12 cm
   behind the kerb, 7 m blend), turning circles. The road target height is a
   partition-of-unity blend of the segment-wise profile within 1.5 m of the
   nearest segment, so it stays continuous inside bends.
10. **Street furniture**: streetlights (spacing from `InfrastructureDensity`,
    only inside the settlement), utility poles (unless TechEra is
    contemporary/future), hydrants, a mailbox per driveway, street-name and
    no-through-road signs; all in the verge, nudged off driveways/junctions.
11. **Props**: bins by each driveway, patio sets, barbecues, footballs, crates,
    wheelbarrows, mowers, bicycles, kennels, cones in yards; plant pots at the
    front door; benches, picnic table and litter bin in the park.

### Houses
- **Massing**: main block 8–13.5 × 7.6–11 m, archetypes rect / L / T /
  front-gable wing, ± attached single or double garage, 1–2 storeys
  (`PopulationDensity`; narrow plans are always two-storey), continuous
  dimension variation, offsets never thinner than a wall.
- **Wall systems** by `ArchStyle`/`TechEra`: timber platform frame (0.2 m,
  shingles), brick cavity wall (0.3 m, clay tiles), stone (0.45 m, tiles).
- **Outline**: per storey, exterior and party walls from the union of blocks on
  a compressed grid; X-walls run through corners, Z-walls are trimmed; party
  walls lie inside the taller block so upper walls stand on lower ones.
- **Floor plan**: a hall from the front door to the back wall (centre hall, or
  side hall on narrow plans) with rooms sliced along it on each side; room
  programmes with weights, minimum lengths, minimum areas and keep priorities
  (living, kitchen, bathroom, a bedroom are essential). Every room has a door
  to the hall; wings and the garage connect through the party wall to the best
  adjoining room (never garage → bedroom/bathroom), else get an outside door.
  Two-storey houses: straight stair (16 risers × 178 mm, 15 goings × 260 mm)
  along the hall wall with an entry area in front; stairwell opening in the
  floor above; doors never open onto the stair.
- **Components** (head, then tail): foundations (RC), wall pieces split around
  openings — full-height piers, sills under windows, lintels over openings
  (RC beam in masonry, solid timber header in frame walls) — window frames +
  glass, exterior doors, interior bearing hall walls (two-storey), joist floors
  split per bay with the stairwell, ceilings, roofs (gable prism or hip, mass =
  slope area × covering + sheathing + rafters), solid gable end walls,
  external chimney with its own footing; tail: partitions with doors, interior
  door leaves, stair, furniture and fixtures. Mass = volume × density × fill
  (fill < 1 for framed/hollow assemblies, catalogue masses for furniture).
- **Support links**: geometric stacking (bottom face on top face with overlap),
  plus explicit links: lintels bear on their jamb piers, frames/doors attached
  to jambs, glass to frames, roofs and gables bear on their own block's walls
  (not on ceilings), stairwell trimmer strips attached to adjoining floor bays.
- **Furniture**: wall-scan placement (random start, deterministic) with door
  swing zones, stair/landing zones and windows (tall items never in front of
  a window) blocked, use strips in front of furniture, composite sets (bed +
  nightstands with fallbacks, sofa + coffee table, desk + chair, table +
  chairs centred with circulation ring, kitchen runs fridge/sink/stove/counters,
  bathroom tub/shower/toilet/basin, utility washer/dryer, garage workbench/shelving).

### Structural solver (`structure`)
Graph, not FEM. Per solve iteration, O(elements + links):
1. **Connectivity**: BFS from alive `Ground` elements along supporter→supported
   links; anything unreached fails (*unsupported*).
2. **Loads**: Kahn order on the support DAG from the top: each element passes
   its own weight + received load to its alive supporters in proportion to
   contact area (cycles in malformed input are passed in index order).
3. **Capacity**:
   - `Column` (walls, piers, chimneys, gables): σ = load / (A · section factor)
     vs. compressive strength × Rankine slenderness factor 1/(1+(h/t/30)²).
   - `Beam` (slabs, lintels, roofs): equilibrium first — bearing supports
     transmit no moment, so the centre of mass must lie over the support
     bounding box (2D) and, per span direction, between the support lines,
     unless a support is `Attached` (moment connection). Support lines =
     clustered contacts running across the span; one-way members (joists,
     rafters) need lines covering ≥ 25 % of their width. Bending
     q·max(gap²/8, cantilever²/2) vs. f_flex·sf·t²/6, shear vs. f_v·sf·t·2/3,
     reduced by (1 − damage). Two-way members use the cheaper direction.
   - `Payload` (glass, doors, furniture): only connectivity.
4. Repeat until nothing new fails (cascade depth iterations). Failed elements
   become `Detached` permanently, so more destruction never revives anything;
   utilisation ≥ 85 % marks `Damaged`.

**Impacts**: plate punching under a hard impact. Critical impulse
J_c = 1.57·σ_f·t²·sf·τ·√ductility with σ_f = min(f_flex, K_Ic/√(π·1 mm)),
τ = 2 ms contact. 8 mm glass ≈ 2.7 N·s (a thrown stone breaks it), 250 mm brick
≈ 150 N·s, a stud wall several hundred. Damage = J / J_c, additive.

## 3. Physically modelled vs. approximated

| modelled | approximated / not modelled |
|---|---|
| SI material properties from published standards | composite assemblies via section factor and fill factor; no anisotropy, temperature, moisture |
| gravity load paths, load accumulation, contact-area load sharing | uniform load over a member (no point-load placement, no lever-rule redistribution) |
| crushing with slenderness reduction | buckling is a smooth factor, not Euler/second-order analysis |
| bending/shear over spans and cantilevers, bearing vs. fixed supports | members are single rigid boxes: a slab/roof fails as a whole, no partial collapse, no catenary or arching action, no lateral (wind/seismic) loads |
| progressive collapse to a fixed point | static only; no dynamics (Jolt handles debris motion) |
| impact damage from impulse, toughness, ductility | fixed contact time and flaw size; no energy/velocity, impactor stiffness or location on the element |
| grade-limited road profiles, cut/fill blends | no drainage, retaining walls or road camber; pads are flat |
| plausible dimensions (lanes 3–3.5 m, sidewalks 1.5–1.8 m, lots, setbacks, stairs, door/window sizes) | regulations (building codes, zoning law) not enforced beyond these rules |

## 4. Tests (all PASS locally, `go test -race ./...` green, CI green)

material: TestTableMatchesProtocolEnum, TestPhysicalPlausibility, TestJSONRoundTrip, TestGetBounds — PASS
detrand: TestDeriveIsPureAndKeySensitive, TestRandUniformity, TestRandSequenceReproducible — PASS
structure (synthetic models): TestRoomScenarios (intact; front wall removed → stands; bearing wall removed → floor tips + wardrobe falls; foundation removed → all fall; overload → bending; two-way slab survives; crushing), TestLoadsConserveWeight, TestLintelLosesPier, TestUnsupportedAlwaysFails, TestMonotonicUnderSequentialDestruction, TestDeterministic, TestImpact, TestNewModelValidation, TestCycleDoesNotHang, TestTowerStable — PASS
settle plan (4 seeds, 1 km², rolling hills): TestDeterminismAcrossGoroutines (4 concurrent NewPlan + concurrent queries, byte-identical JSON snapshot incl. heights, surfaces, meshes, interiors), TestSeedsAndConfigMatter, TestPlanBasics (sizes, park, furniture kinds, unique ids, lookup), TestBuildingsOnLotsWithoutOverlap, TestRoadAccessAndConnectivity (graph BFS from the entry collector reaches every road; junctions on their roads; every lot fronts its road; every driveway meets the kerb), TestRoadGradesWithinLimit, TestGradedHeightContinuous (1 mm probes, max change < 5 mm), TestPadLevelUnderBuildings (exact), TestSurfacesAndClearing, TestPointFeaturesAndPropsOnGround, TestPropKindTable, TestRoadMeshes, TestDegenerateConfigs (flat, unbounded, tiny, zero knobs, steep, wet), TestYawConventionMatchesGodot, TestOBB — PASS
settle buildings (~290 houses): TestEveryRoomReachable, TestRoomSizesPlausible, TestNoComponentOverlaps (5 mm tolerance, roof shells and glass-in-frame exempt), TestDoorsNotBlocked, TestDoorTopology, TestWindowsOnlyInExteriorWalls, TestComponentListContract (head/tail order and flags, links, pure Interior), TestFurnitureInsideRoomsOnFloor, TestRoomsFurnished (100 % of bedrooms/bathrooms/WCs/kitchens/living rooms), TestHouseVariety, TestMassesPlausible — PASS
settle × structure: TestIntactHousesStandUnderSelfWeight (with and without interiors, all houses), TestSinglePierRemovalIsLocal, TestWallLineRemovalCollapsesWhatItCarries (two-storey: floor bay + upper wall fall; single-storey: roof falls with its eave wall), TestUnsupportedComponentsAlwaysFall, TestDestructionIsMonotonic, TestGlassBreaksEasilyWallsDoNot — PASS

## 5. Benchmarks (Apple M2, Go 1.26, best of 5)

The machine was shared with other builds during measurement (load average
15–60 on 8 cores), so these are upper bounds; an earlier quiet run measured the
synthetic 300-element solve at 41 µs.

| benchmark | time/op | B/op | allocs/op |
|---|---|---|---|
| NewPlan, 1 km² (76 houses, 9 080 exterior components) | 112 ms | 7.7 MB | 31.5 k |
| one house (shell + plan) | 389 µs | 77 KB | 207 |
| interior of one house | 274 µs | 89 KB | 127 |
| `Plan.Height` per sample (built-up area) | 1.36 µs | 0 | 0 |
| structure solve, largest house with interior (300 components, 647 links, wall line removed → cascade) | 194 µs | 1 | 0 |
| structure solve, synthetic 300 elements (column removed, 9-element cascade) | 115 µs | 0 | 0 |
| structure solve, synthetic 2 600 elements | 1.43 ms | ~100 | 0 |

## 6. Limitations and follow-ups
- `Height` at ~1.4 µs/sample ≈ 6 ms per 64×64 chunk single-threaded; fine for
  the worker pool, but a per-chunk batch API (`HeightsIn(c, base []float64)`)
  that resolves features once per chunk would cut it several-fold.
- Water: without `WithWater` the planner assumes the lowest
  `WaterCoverage` fraction is wet; the terrain package should pass its mask.
- Lots are rectangles: none around turning circles or on the inside of tight
  curves (gaps there), no corner lots wrapping junctions. Kerbs have gaps at
  junction mouths instead of curved returns.
- One neighbourhood per world; towns/cities need multiple sites, arterials,
  commercial/civic zones (the zone and road-class enums and `roadSpec` are the
  extension points).
- Roof is one component per block: a damaged roof fails whole. No interior
  stair railing, no attic access, no basements, no balconies/porches.
- Floor plans are hall-spine plans (centre or side hall); no open-plan
  kitchen/living, en-suites or L-shaped rooms.
- Structural model limits are listed in §3; impact location/energy and
  lateral loads are not modelled.

## 7. Decisions and why
- **Hall-spine floor plans** instead of a squarified treemap: guarantees every
  room touches the corridor (reachability by construction), keeps exterior
  walls on every habitable room (windows), and makes stair/door conflicts
  tractable; plausibility enforced by tests.
- **Roofs as prisms** (kind 15) and hip volumes (new kind 22) rather than
  sloped panels: the box record has only a yaw, so sloped panels could not
  carry their pitch; a prism is fully described by its box. Mass is the real
  roof mass, not prism volume × density.
- **Rafters bear on eave walls, gables on end walls** (explicit links) — not on
  ceiling joists — matching real load paths and making "remove an eave wall →
  roof falls" emerge.
- **Bearing vs. attached supports** and one-way joist systems: the cheapest way
  to make tipping and loss of bearing physically meaningful without FEM.
- **Lock zones and partition-of-unity road heights**: grading must be exact
  under buildings and continuous everywhere (Godot builds collision from it).
- **Masses from fill factors** keep `mass = volume × density × fill`
  honest for framed assemblies instead of inventing material densities.
- **Dead ends closed by Bézier connectors** after growth, rather than during,
  so loops never depend on growth order beyond the deterministic queue.

## 8. Protocol document changes
`docs/PROTOCOL.md` (additive, no version bump): ComponentKind 22 `roof_hip`;
shape conventions for kinds 3 (lintel beams), 9 (stair rises toward local +X),
15 (triangle in local YZ extruded along X; roof shell or solid gable), 20
(window frame = outer extents, glass child inside), 22; BUILDINGS origin
(pad level, ground floor +0.15 m), yaw convention, `style` and `flags` bits;
the JSON fields of `WorldInfo.materials` and `prop_kinds`.
