# Game: people on screen, player body, up-close visuals, UI gaps, audio

Branch `feat/game-people-visuals` (items 1-2; this report), with sibling
branches for items 3-5 (sections 6-8). Date 2026-12-01. Apple M2 (8 cores,
24 GB), macOS, Godot 4.5.2. The machine was heavily shared during this work
(other agents' Go race tests and Godot suites; load averages 100-220 for long
stretches); every timing below carries its load average.

Status words: **PASS** = executed with the named evidence, **PARTIAL**,
**UNVERIFIED** = not executed (reason given).

## 1. People (item 1)

### What exists

| part | file | what it does |
|---|---|---|
| Body parameters | `game/people/body_params.gd` | NpcIdentity -> stature-relative anthropometrics blended by age (head 1/4 of stature at 1 year, ~1/6 at 6, 1/7.5 adult; leg (hip joint) 0.33 H -> 0.505 H), sex (shoulder/hip ratios, bust, neck), build (girth, waist, belly, limbs), elderly stoop; skin tone from the protocol value (measured-reflectance range), hair colour/style, glasses, beard (adult men), clothing colours; appearance seed varies head size, leg ratio, iris, shoe colour, sleeve length, shorts/long trousers, neckline |
| Skeleton | `game/people/human_skeleton.gd` | 21 bones (hips, spine, chest, neck, head, clavicles, arms, hands, legs, feet, toes); identity rest rotations so pose rotations are in the model frame; per-person rests and Skin bind poses |
| Mesh | `game/people/human_mesh.gd` | lofted generalized cylinders with superellipse sections: one loft for pelvis + torso + neck + head (angular samples denser at the front), arms, hand paddles with thumbs, legs (calf bulge), shoes; anatomical detail as radial displacement (nose, nostrils, eye sockets, lids, brow, cheekbones, lips, chin, ears, bust, pecs, buttocks, scapulae); hair as offset shells (short, medium, long + curtain, ponytail, curly, bald horseshoe) cut by alpha scissor for a smooth hairline; beard shell; glasses as tube frames. Smooth 4-bone skin weights incl. shoulder caps -> upper arm and buttocks -> thighs. ~7.3-8.5 k vertices / 14.5-17 k triangles near; crowd templates ~2 k vertices |
| Shading | `game/people/human_common.gdshaderinc`, `human.gdshader` | skin (subsurface scattering, backlight, mottling), painted face (sclera / iris / pupil / lids, brows, lips, cheeks, nostrils, stubble shadow), clothing (top / trousers / sleeves / hem / collar from mesh coordinates, knit noise, side seams, darker and glossier when wet outdoors), hair strand noise, shoes with soles, glasses frames |
| Animation | `game/people/human_pose.gd` | see "Animation" below |
| Near tier | `game/people/human_rig.gd` | pooled Skeleton3D + skinned MeshInstance3D, re-targeted per person |
| Crowd tier | `game/people/crowd_renderer.gd`, `human_crowd.gdshader` | one RenderingServer MultiMesh per body template (adult male / female, child, toddler), instance scaled to the person, colours packed into the instance colour (rgb565 + flags), leg angles in custom data; the vertex shader animates thighs, shins, feet (kept level), upper arms and forearms by two-segment skinning about the template joints; unused hair styles collapse |
| System | `game/people/people_system.gd`, `person.gd` | protocol in, interpolation, placement, tiers, pooling, async mesh cache, collision, reactions, occupancy, inspect/map API |

### Animation

- **Walking**: feet are planted in the world. A stance foot's anchor never
  moves; the swing foot flies (clearance arc, toe drop / toe rise) to a
  landing point predicted from the travel direction and the distance left in
  the cycle; legs are two-bone IK with the knee toward the foot's forward
  direction. The gait phase advances by the distance actually travelled
  divided by the stride, so cadence = speed / stride by construction. Stride
  from a dimensionless power law fitted to adult walking (stride/leg =
  2.55 (v / sqrt(g leg))^0.56), capped by leg reach; duty factor 0.62 walking,
  0.27 running. The pelvis height is limited every frame by what the stance
  legs can reach, which produces the compass-gait bob; the trailing heel rises
  about the ball of the foot exactly as far as needed (closed-form solve).
  Pelvis yaw/roll, lateral sway, counter-rotating chest, arm swing scaled by
  speed, age (children livelier, elderly smaller) and running.
- **Standing**: breathing, slow weight shift (contrapposto via the IK),
  look-around; feet re-step when they drift or the body turns in place.
- **Sitting** (sitting, working, talking on a sofa): pelvis 0.095 H/1.75 above
  the reported seat surface, feet on the floor in front (dangling when the
  legs cannot reach, e.g. children); working leans in with forearms on the
  desk and typing motion; talking gestures one arm at a time with head nods.
- **Sleeping**: lying on the back on the reported mattress top, head toward
  the end of the bed that is closer to a wall (two rays along the bed's long
  axis), breathing.
- **Distressed**: hands to the head / arms crossed cycle, faster weight shift.
- **Transitions**: getting up / sitting down follow the core's seat <-> floor
  ramp over the first / last metre of a walk (sit weight from the height above
  the floor), lying down blends the whole body over ~1 s; reactions (below).

### Placement

Outdoors the feet stand on the rendered terrain under each foot
(`TerrainRenderer.height_at`), not on the core's walkway height, which may
differ by up to 0.17 m. Indoors the floor is the highest floor-slab /
foundation top of the person's building at or below the reported height, or
the stair tread under the foot (stairs: the box's step count from the riser
height). Seats and beds use the reported point directly.

### Motion from 5 Hz batches

Each sample is stored with its local arrival time in a 16-entry ring; people
are drawn 0.24 s in the past, interpolated between the surrounding samples
(heading on the shortest arc, then smoothed by the pose), "entered" (flag 2)
places without interpolation, and a late batch extrapolates along the heading
for at most 0.25 s.

### Tiers, pooling, cost controls

Per frame the visible people are ranked by camera distance: the nearest
`near_count` inside `near_range` get a near rig (per preset Low 6 / 16 m,
Medium 10 / 22 m, High 16 / 28 m, Ultra 24 / 36 m, Experimental 32 / 45 m),
the rest up to `far_range` (100-300 m) go to the crowd MultiMesh; people
indoors beyond 70 m (the interior visibility range) and people "away" are
culled. Near meshes and skins are built on WorkerThreadPool (2 jobs at a time,
~130 ms each in GDScript) and cached per person (LRU 24); until ready the
person stays in the crowd. Crowd people beyond 40 / 80 m update their gait at
1/2 / 1/3 rate (their position still every frame); settled stationary people
skip the gait solve entirely. Rigs and physics bodies are pooled; the node
count is bounded by the near slots.

### Collision and reactions

Visible people within 45 m get a kinematic capsule (PhysicsServer, layer 16,
sized from shoulders and girth, shorter when seated, none when lying). The
player (mask now includes 16) is blocked by people and props (SimBody mask
includes 16) hit them. Contacts are forwarded to the people system (player
slide collisions, SimBody contacts): a touch or slow bump makes the person
stop and look at the cause (0.7 s), a hard hit (impulse > 12 N s at > 2 m/s,
or > 4 m/s) makes them stumble (lean away, arms out, 1.1 s). Client-side only:
the person's interpolation time is held during the reaction and then catches
up at 1.5x; the core keeps its schedule (it has no input for this).

## 2. The player's body (item 2)

`game/player/player_body.gd`: the same character system (canonical adult
male at the player's stand height), driven by the rig's interpolated motion:
walk / run cycle from the actual speed and travel direction (body faces the
travel direction, the view direction when idle), crouch (pelvis lowered, knees
bent by the IK), jump / fall (legs tucked, feet re-planted on landing).
Visible in third person and spectator mode, shadow-only in first person,
hidden in free flight; rebased with the floating origin.

## 3. Tests (headless; `tools/test_godot.sh`, CI runs the same on Linux)

| requirement | test | result |
|---|---|---|
| identity -> body parameters | `test_people:test_identity_drives_proportions` (child head ratio and leg ratio, female shoulders/hips, bust, build widens the waist, elderly stoop, adult head ~1/7.5, beard only on adult men, glasses flag, deterministic per seed) | PASS |
| mesh validity and size | `test_people:test_mesh_valid_and_sized` (5 identities: weights sum to 1, bone indices in range, finite positions, unit normals, valid index buffer, soles on y = 0 (+-12 mm), top of head/hair within [H, H + 6 cm]; crowd template low-poly with limb segments) | PASS |
| no foot sliding, cadence | `test_people:test_gait_feet_do_not_slide`: adult male, adult female, child, elder at 0.9-1.7 m/s straight and on a 5 m radius curve; the ball of the stance foot measured through the forward kinematics of the solved skeleton (not the planner's target) drifts **0.0 mm** in every case (tolerance 20 mm straight, 30 mm turning); cadence 1.67-2.67 steps/s adults, 2.2-3.0 children; adult at 1.4 m/s 2.0 steps/s (measured walking ~1.8-2.1) | PASS |
| animation selection per activity | `test_people:test_pose_per_activity` (sitting: pelvis on the seat +-2 cm, feet on the floor in front; working: hands forward; sleeping: horizontal, face up, on the mattress, head toward lie_yaw; talking on a sofa sits; distressed: hands reach the head; idle weight shift 0.5-5 cm with planted feet) | PASS |
| interpolation continuity | `test_people:test_interpolation_continuity` (5 Hz samples with 0-30 ms arrival jitter on a curve: no per-frame jump above 1.8x the walking step, heading change < 0.02 rad per frame; "entered" places directly and clears history; late batch extrapolates at most 0.25 s) | PASS |
| pooling, no node growth | `test_people:test_pooling_no_growth_after_churn` (12 waves of 40 new people: active count exact, both tiers used, rig nodes never above the near slots, child count bounded, mesh cache bounded, empty batch clears everyone and frees bodies) | PASS |
| occupancy (lit-window input), inspect readout, picking, map markers | `test_people:test_occupancy_and_describe` | PASS |
| collision and reactions | `test_people:test_collision_and_reactions` (a capsule for the nearby person; a thrown 8 kg crate is stopped by the person and makes them stumble and hold; the player is blocked and the person reacts) | PASS |
| CPU regression guard (50 / 128 people) | `test_people:test_cpu_cost_50_and_128_people` (loose bound; numbers in section 4) | PASS |
| player body | `test_player_body:test_player_body_animation` (third person visible with shadows; walking blend and foot plants; body stays on the rig; running blend; crouch lowers the pelvis > 0.2 m; airborne pose with feet off the ground; feet planted after landing; first person shadow-only; free flight hidden) | PASS |
| people on the real core, both transports | `test_people_world:test_ipc_people_in_suburb`, `test_native_people_in_suburb` (suburb seed 7 at 19:18 and 07:54: > 5 residents active, rendered in near + crowd tiers, names present; outdoor walkers stand on the rendered terrain, indoor standing people on their storey floor (+-0.2 m), seated people 0.3-0.6 m above the floor; pelvis on the seat for near-tier sitters; at 02:30 someone asleep near the viewer lies on their bed with the lying direction resolved; occupancy per building) | PASS |

Existing suites still pass with the people system in every SimWorld
(`test_sim_*`, `test_game_scene`, `test_player`, `test_audio` after the
merge). `test_sandbox:test_save_load_reset_round_trip` was made robust: it
compared the airborne player's restored position two frames after load,
which on a loaded machine spans several physics steps (gravity), so the test
now freezes the player's physics (it tests save/load, not falling).

## 4. Measurements

### CPU cost per person (GDScript, main thread)

`game/devtools/people_profile.gd` (headless; 2000 iterations each; load
average 132 at the time, so these are upper bounds): near pose update 32 us
(walking) / 33 us (idle) + rig write 3 us; crowd analytic gait 7.4 us, sample
interpolation 2.1 us, crowd instance write 1.5 us; two-bone leg IK 3.7 us,
upper body 8 us, heel-rise solve 1.8 us. Settled crowd people (seated,
asleep, standing) skip the gait solve; crowd people beyond 40 / 80 m solve it
at 1/2 / 1/3 rate. Mesh build per person ~0.13-0.5 s on a worker thread (main
thread: none).

### Frame times with 120 active residents

`game/devtools/people_bench.gd` (windowed 1600x900-class window on the
built-in display, Metal Forward+, suburb seed 7 at 17:30, core cap 128 ->
120 active, everyone on the map simulated individually and rendered indoors
too, camera on a fixed 120 m square 6 m above the street, 30 s; "off"
disables the people system for a baseline):

| preset | people | visible (avg / max) | near rigs (max) | frame avg ms | p50 | p95 | p99 | people update avg / p99 ms (CPU) | load average |
|---|---|---|---|---|---|---|---|---|---|
| Low | on | 83 / 105 | 4 | 23.9 | 20.6 | 41.0 | 59.2 | 2.94 / 6.31 | 149 120 134 |
| Low | off | - | - | 12.4 | 11.2 | 22.7 | 29.3 | - | 181 136 139 |
| Medium | on | 87 / 105 | 8 | 38.0 | 38.7 | 52.3 | 64.6 | 3.06 / 4.69 | 220 158 147 |
| Medium | off | - | - | 22.2 | 23.1 | 35.3 | 48.6 | - | 283 190 160 |
| High | on | 86 / 105 | 9 | 59.4 | 56.1 | 80.2 | 107.0 | 3.25 / 8.15 | 285 219 175 |
| High | off | - | - | 115.4 | 112.6 | 184.1 | 231.4 | - | 273 229 183 |

**These runs are not clean benchmarks**: the machine ran other agents' Go
race tests and Godot suites at load averages of 150-285 on 8 cores (the High
"off" run being slower than "on" shows the noise). What they do show: the
people system's own main-thread cost is ~3 ms per frame for ~85 visible /
120 active people (crowd ~1.45 ms, near rigs ~0.1-0.2 ms, the rest
interpolation, ranking and buffer upload), and that is the part that
scales; GPU-side changes (crowd shadows off, skin SSS off) made no
measurable difference in an A/B run at the same load. 
Second set, after the merge (main @ e383133, with the world-quality and audio
work), when the load briefly dropped:

| preset | people | frame avg / p50 / p95 / p99 ms | people CPU avg / p99 ms | load |
|---|---|---|---|---|
| Low | on (85 visible / 120 active) | 19.5 / 18.5 / 27.3 / 39.5 | 2.48 / 6.25 | 31 27 32 |
| Low | off | 19.3 / 18.4 / 27.0 / 34.2 | - | 113 56 42 (rose during the run) |

At Low the people system costs ~0.3 ms of average frame time and ~5 ms at
p99 against the baseline: its 2.5 ms of main-thread work overlaps with
rendering on other threads. Medium and High pairs were retaken twice and are
dominated by load (one Medium "on" run was faster than "off"); they are not
reported as measurements. One Medium "off" run aborted with "Caller thread
can't call this function in this node (/root)" followed by SIGSEGV (backtrace
only through the Go runtime's signal forwarder); it did not reproduce in the
retake - recorded as an open item.

## 5. How realistic is it (frank)

Screenshots (checked): `docs/screenshots/people-walker-side.jpg`,
`people-walker-close.jpg` (residents walking on the suburb's sidewalk, feet on
the ground), `people-asleep-on-bed.jpg` (lying on a bed, head at the wall
end), `people-lineup.jpg` (ages, sexes, builds, hair styles, glasses, beard),
`people-faces.jpg`, `people-gait-walk.jpg` / `people-gait-run.jpg` (side
contact sheets of one gait cycle), `people-crowd-vs-near.jpg` (crowd tier in
front of the near rigs of the same people),
`people-player-third-person.jpg` / `people-player-running.jpg` (the player's
body in the game, third person), `people-seated-sofa.jpg` (two residents on
their sofa in the evening, on the world-quality branch's sofa mesh),
`people-dusk-lit-window.jpg` (a lit window of an occupied, awake household,
driven by NpcPlace occupancy through `BuildingSystem.set_occupancy`).

What works: silhouettes, proportions by age/sex/build, clothing colours and
lengths, hair styles, glasses and beards read correctly from street distance;
the walk has believable stride, cadence, heel rise, pelvis bob and arm swing,
and feet do not slide; people sit on seats, lie on beds, stand on stairs and
floors, and walk on the rendered sidewalks; the crowd tier is
indistinguishable from the near tier beyond ~20 m.

What it is not: **photoreal**. Up close these are smooth procedural
mannequins with painted faces: no skin pores or wrinkles, no real eyes
(painted sclera/iris on the head surface), no teeth, no individual hair
strands or hair cards, no cloth folds or cloth simulation, mitten-like hands
without fingers, simple shoes, no facial animation or blinking, no
secondary motion (hair, clothes). Animation is procedural: plausible but
without the micro-variation of motion capture. Getting to photoreal needs
authored assets that cannot be produced on this machine: a scanned or
sculpted base mesh with blend shapes for identity (e.g. a MakeHuman /
MetaHuman-class body and head generator, exported via Blender), PBR texture
sets (albedo/normal/roughness/SSS maps) per skin tone and age, hair cards or
strand groom, tailored clothing meshes with cloth simulation or
pre-simulated morphs, a motion-capture library (locomotion, sitting, lying,
gestures) retargeted onto the 21-bone rig (the bone names are a subset of
Godot's SkeletonProfileHumanoid, so a retarget is possible), and facial rigging. The current
system is structured so that the mesh generator can be replaced by such
assets while the interpolation, placement, tiers, collision and pose logic
stay (the IK foot planting would drive mocap locomotion as foot locking).

## 6. Up-close world quality (item 3; PR #22, `feat/game-world-quality`)

| sub-item | state | evidence |
|---|---|---|
| doors, furniture, fixtures, props as procedural meshes | done | `game/world/detail_meshes.gd`: 22 building variants chosen by kind/size/material/mass (panel and garage doors with handles and casings; bed, table, coffee table, chair, sofa, armchair, low cabinet, nightstand, kitchen counter, wardrobe, bookshelf, steel shelving; toilet, basin, bathtub, shower, fridge, sink unit, stove, washer) authored in metres and mapped into the unit box, one draw per MultiMesh group (vertex-colour parts); all 16 prop kinds (wheelie bin with lid and wheels, bicycle, barbecue, kennel, ...); collision stays boxes; seat tops 0.45 m and bed tops at the box top (match the residents' seat / bed spots). `test_world_quality` (8 tests). Screenshots `wq-interior-furniture.jpg`, `wq-interior-kitchen.jpg`, `wq-interior-bathroom.jpg`, `wq-props.jpg`, `people-seated-sofa.jpg` |
| damage visible | done | per-instance custom data (damage, window light, interior) on every building MultiMesh; cracks, broken bricks, slipped tiles, spalled render exposing blockwork/brick/studs, darkening; immediate on a hit or StructuralUpdate state 1, survives rebuilds. `test_world_quality`; `wq-damaged-wall.jpg` |
| windows: frames, reflection | done (reflections weak up close) | profiled frame, sash, mullion/transom, sill and interior board; glass with sky reflection, darker interiors, curtains, cracks when damaged, fake rooms beyond 70 m. `wq-window-frame-glass.jpg`, `wq-house-eaves-windows.jpg`. Fixed: frames in Z-running walls rendered as solid panels; stretched-mesh normals |
| roof eaves / overhang, road markings and kerbs | done | fascia and barge boards; kerb/driveway striping (shader streak term on road meshes) fixed; local streets have no centre dashes by design |
| night: lit windows from occupancy, streetlights | done | `BuildingSystem.set_occupancy` fed by the people system (NpcPlace + activity); windows nearest the furniture of each occupied room light up, more when more people are awake, a dim hall light when everyone sleeps; 6 shadowed lights behind the nearest lit windows. `test_world_lights` (2); `wq-dusk-lit-windows.jpg` (synthetic occupancy), `people-dusk-lit-window.jpg` (real residents) |
| no rain / snow indoors, wet surfaces outdoors only | done | `game/world/shelter_map.gd` (roof/slab height map on the worker pool, ~9 ms per rebuild off the main thread, ~128 m around the viewer); precipitation below it hidden; no wetness/puddles/snow/moss under roofs; interior faces of exterior walls render as plaster. `test_world_shelter` (2); `wq-rain-house.jpg`, `wq-rain-interior-dry.jpg` |
| cloud shadows | done (subtle) | same cloud field as the sky projected along the sun onto terrain, buildings, vegetation; only visible with partial cover (checked by forcing 0.65) |
| horizon band | done | ring wall following the camera + lower sky blended into horizon haze; `test_world_shelter`; `wq-horizon.jpg` |
| exposure | partial | auto-exposure scale 0.3 -> 0.26, max sensitivity 1600 -> 1200; noon / overcast / sunset checked; full vs new moon night not distinguishable in captures (streetlights dominate) - moonless-night readability UNVERIFIED |
| audit extras: seasons, interior moss, snow through roofs | done | leaf cover, autumn colour, grass browning from day of year / temperature / humidity / latitude, bare broadleaf in winter, conifers green (`test_world_env`, 4; `wq-winter-bare-trees.jpg`); interior flag + shelter map remove moss and snow indoors |
| core follow-ups adopted | done | DoorState send + flag 8 restore (`test_world_doors`, IPC + native: open -> save/quit/load -> still open and colliding), partial chunk updates ("present replaces, absent keeps", BUILDINGS without DEBRIS clears debris; `test_world_water`), shattered glass reported destroyed (workaround removed), WATER section rendered with the water material and used for swimming (`test_world_water`, 4), collapse re-checked (`wq-collapse.jpg`: roof comes down) |

Still wrong: furniture is clean and boxy (no bevels, no fabric folds); a
heavily damaged brick wall looks blocky; lit-window light leaks onto the
lawn; snow cover needs a long snowfall to show; vegetation impostors are
baked once (summer); glass reflections weak without a reflection probe.

## 7. UI gaps (item 4; PR #16, `feat/game-ui-gaps`)

| sub-item | state | evidence |
|---|---|---|
| world creation offers every Config field incl. `max_active_npcs` | done | fields and GenVersion (3) read from `core/world/types.go` by the test, so a new core field fails until the client offers it; IPC: non-default values in every field echoed by the core, `max_active_npcs` 5000 rejected; unsupported options (planet radius, planet preset) disabled with the core's reason. `test_world_config`, `test_controls_live`; `docs/screenshots/ui-world-create.jpg` |
| map with terrain / roads / buildings, player and people | done | base layer from the core's Overview (GetOverview 0x0D -> 0x8B, ~2 m cells) + a 1 m/px tile per streamed chunk (asphalt, sidewalk, lawn, land cover with hillshade, water, footprints), both rasterised on WorkerThreadPool; player marker (world coordinates), people markers from `PeopleSystem.marker_positions`, world bounds, legend, pan/zoom. `test_map` (IPC + native), `test_people_ui`; `docs/screenshots/ui-map.jpg` |
| inspect tool (person, building component) | done | hotbar 7 / `I`; components: building id, index, kind, material, state, health, mass, load-bearing, interior, size, storey; people: name, age, sex, occupation, activity, purpose, home, indoors, building, storey, room (from `PeopleSystem.pick` / `describe`). `test_inspect`, `test_people_ui` (real resident, e.g. "54 years, male, homemaker / carer, doing: sitting, purpose: at home, ground floor, living room"); `docs/screenshots/ui-inspect.jpg` |
| audit: dead controls | done | every env-panel slider sends an EnvControl `weather` object, Auto releases overrides, Cloudy != Overcast; `test_controls_live` walks every settings / world-creation / env-panel control and requires an observable effect (engine state, config JSON, exact EnvControl bytes) or a disabled-with-reason state |
| core adoption | done | gen_version 3 and `legacy_generation` shown in the load list; WorldInfo `fidelity` budgets applied (physics rate, active bodies, CCD, debris vs vanish, fragments, lifetime, damage shading) - `test_fidelity` (levels 0 and 4) |

Open: the overview does not include player edits (core limit); the panel
does not show which quantities are currently overridden.

## 8. Audio (item 5; PR #18, `feat/game-audio`)

All synthesized in code (no samples): wind (level and brightness from wind
speed, gust LFO, breeze/gale crossfade; quieter and low-passed indoors), rain
(hiss + drop transients, light/heavy crossfade, muffled indoors), thunder
delayed by distance / 0.343 km/s (farther = lower, longer, quieter), footsteps
by surface (grass, lawn, dirt, asphalt, concrete, wood, tile, carpet, metal,
water; player stride from speed, crouch, landing, jump, swim strokes; NPC foot
plants of near-tier residents through `AudioSystem.play_footstep`), impacts
and breaks scaled by impulse and material (glass, wood, masonry, metal, soft;
14 pooled 3D voices, rate-limited), volume settings (master / effects /
ambience / mute, persisted, buses created in code). Ambience is rendered once
into seamless loops on a worker and modulated per frame (~0.02 ms per frame;
the first live-generator version cost 0.4-1.1 ms and was replaced); the sound
bank builds in 3-5 s off the main thread. `test_audio` (14, both transports
end to end: 24.4 m walked -> 21 footsteps over concrete, grass, lawn,
asphalt; weather reaches the ambience; a strike schedules thunder; a glass
break plays). Nobody listened to it (no listening session possible here):
levels were checked with Godot's movie writer (storm bed ~-20 dBFS RMS, -3 dBFS
peak, no clipping). Open: EnvSystem's visual lightning flash is still random,
not synced to the strike push.

## 9. Audit findings (verification-1) addressed on the way

- Pause-menu Save hang fixed (PR #24): SimClient keeps processing while
  paused (Tick suppressed so time and autosave do not advance);
  `test_game_scene:test_pause_menu_ops_while_paused_ipc` / `_native` (save,
  snapshot, reset chunk, save-as, quit while paused; each fails with the fix
  reverted).
- Tests that ran on IPC only now run on both transports (`test_sim_session`,
  `test_sim_buildings`, `test_sim_frametime`); the four remaining IPC-only
  tests state why (child-process crash detection has no in-process
  equivalent).
- Debris sleep test asserts real Jolt sleep (`sleeping and not freeze`, no
  forced settles) and `test_debris_rest_check_rejects_forced_freeze` proves it
  fails for a forced freeze. Found: `DebrisSystem.max_awake_ms` is wall-clock,
  so a slow machine can freeze debris mid-air (product behaviour unchanged,
  open item).
- Seasons, interior moss, snow through roofs: section 6.
- `test_audio`: the synthetic EnvState check raced real 4 Hz pushes under
  load (fixed by detaching the push during the check). `test_sandbox`
  save/load round trip checked an airborne player's position two frames after
  load (fixed by freezing its physics).

## 10. Not done / open

- Photoreal humans (section 5): needs authored assets and tools absent here.
- Medium / High frame times with people under a quiet machine: not obtained
  (load 60-285 throughout); only the Low pair is clean.
- Crowd gait could move into the vertex shader (CPU ~11 us per crowd person
  today); not done.
- One bench run aborted ("Caller thread can't call this function in this
  node (/root)" then SIGSEGV through the Go signal forwarder); not reproduced,
  cause not found.
- `test_sim_frametime` (250 ms stall check) and the debris-reload e2e test
  (`40:0->1` state after reload, core-side suspicion) fail intermittently under
  load; `DebrisSystem.max_awake_ms` is wall-clock (slow machines freeze debris
  mid-air).
- Visual: moonless-night readability unverified; boxy furniture; damaged
  brick blocky; lit-window light leaks onto lawns; glass reflections weak;
  lightning flash not synced to the thunder's strike push; audio not
  listened to.
- People react client-side only; the core does not know about the player or
  props (no protocol input), so residents walk into a standing player again
  after their stop.
