# Interior ceiling "gaps" (verification-2, finding 2)

Branch `fix/ceiling-gaps`. Status: **fixed on the client; no gen_version step.**

## Cause

There was no gap. The wedges were the ceiling's own underside, drawn with
the **exterior** timber finish (dark boards, weathering, moss). That finish
looks like roof tiles from below.

- `game/materials/building.gdshader` picks the finish of exterior components
  (walls, slabs) per fragment from the shelter map (`ShelterMap`). A horizontal
  face got the interior finish (plaster ceiling, floor boards) only if four
  probes, 0.7 m to each side and 0.3 m below it, were all under a roof or slab.
- Near an outer wall, the outward probe lands 0.4-0.5 m beyond the wall's outer
  face. Eaves overhang 0.45 m (gables 0.3 m, joined sides 0 m). The shelter map
  uses 0.8 m texels, sampled at their centres, on a grid that is not aligned
  with the rotated houses. So that probe often finds no roof, and a band along
  every outer wall was classed as "outdoors". The texel staircase gives the
  wedge shapes.

## Evidence

- **Core geometry is right.** Component dump of the first houses of the settle package's first test seed:
  - Ceiling sections tile each mass from `X0` to `X1` and `Z0` to `Z1`, which
    is the walls' outer faces. They sit at `cy0` (wall tops) to `cy0 + 0.2`.
  - Roof sections and gable prisms start at the ceiling top.
  - This is now pinned by `settle.TestCeilingsCloseAgainstTheWalls`.
    Mutation-checked: it fails if a ceiling section is missing or the roof is
    raised 1 cm.
- **Not the roof mesh.** `game/bench/ceiling_preview.gd` with
  `CEIL_DIAG=noroof` hides every prism and hip render group. The wedges stayed,
  textured exactly as before. With `CEIL_DIAG=all` (all building groups hidden)
  they were gone. Something other than the roof was drawing them.
- **Numbers, on the real core.** The new test samples every visible point of
  every slab underside on a 0.25 m grid. It skips points on wall tops and
  partitions. This is suburb seed 4242, the 3 houses nearest the spawn:

| house | points | of them within 0.7 m of a wall | read as outdoors before | after |
|---|---|---|---|---|
| 1 | 2152 | 822 | 150 (all near a wall) | 0 |
| 2 | 1503 | 498 | 31 (all near a wall) | 0 |
| 3 | 2625 | 1192 | 187 (all near a wall) | 0 |

For the "before" column, the slab marker was turned off. That gives the old
shader rule through the same CPU mirror.

## Fix

The fix is presentational. The core data was already correct.

- `BuildingSystem.custom_z()`: floor and ceiling slabs now get
  `INSTANCE_CUSTOM.z = 0.5` (`CUSTOM_SLAB`). Interior components still get 1,
  everything else 0. This is set both when a chunk is built and when an
  instance is refreshed.
- `building.gdshader`:
  - `outdoor` is now `1 - step(0.75, z)`, so 0 and 1 behave as before.
  - A slab face pointing down (wn.y < -0.5) always gets the interior finish.
    This is safe because the core only emits slabs inside a mass's walls: the
    floors of upper storeys and the top ceilings.
  - Slab tops and all other faces keep the shelter-map rule. An exposed attic
    floor or upper floor still weathers when the roof above it is destroyed.
- `BuildingSystem.face_reads_interior()` is the CPU mirror of the shader rule,
  for tests.

**Why no gen_version step.** Components, identities, geometry and the wire
format are unchanged. Saves and determinism are untouched. Progressive
ceiling and roof failure is unchanged: the fix changes no geometry and no
state. A destroyed section is still removed or detached, and only that one.

## Tests

- `test_world_shelter:test_ipc_ceilings_read_as_interior_at_the_walls`, the
  regression test. It runs on the real core over IPC. It failed before the fix
  (150 / 31 / 187) and passes after.
- `settle.TestCeilingsCloseAgainstTheWalls` is a core contract test. It passed
  before and after, because the core was never wrong.

## Screenshots

`docs/screenshots/ceiling-gaps/house{1,2,3}-{before,after}.jpg` show 3 houses
on suburb seed 4242, looking up at the top-storey wall-ceiling junction from
inside.

- House 1 is a single view.
- Houses 2 and 3 are four views each.

They were taken with `Godot --path game -s res://bench/ceiling_preview.gd --
<out_dir> suburb:4242 3`.

## Not done / not verified

- **Window and door head soffits** (the undersides of lintels in exterior
  walls) still use the exterior finish across the whole reveal. From inside,
  this shows as a thin dark band above the window trim. It uses the same
  shelter-map rule but is not a slab. It is left as a TODO in `TASKS.md`.
- **Ground-floor ceilings** (the undersides of the upper floor slabs) are
  covered by the regression test's numbers but were not photographed.
- **Not re-checked visually:** destroyed ceiling sections, a house collapsed
  under rain or snow, and the player camera (the views use a free camera).
  Only the live interiors on seed 4242 were looked at.
- **Debris:** detached slabs drawn as debris (`MeshInstance3D`, custom data 0)
  keep the old behaviour.
