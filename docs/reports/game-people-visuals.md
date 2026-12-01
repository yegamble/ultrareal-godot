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

## 3. Evidence

(filled in below)
