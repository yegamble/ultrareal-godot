# Game sim client: the Godot game on the real Go core

Branch `feat/game-sim-client`. Date 2026-12-01. Apple M2 (8 cores, 24 GB),
macOS, Godot 4.5.2, Go 1.26.2. The machine was shared with another job; the
load average is given next to every measurement.

Status words: **PASS** = executed with the named evidence, **UNVERIFIED** =
not executed (reason given). Nothing below is claimed from code reading alone.

## 1. What works end to end

The game scene (`game/scenes/game_world.tscn`, entered from the main menu's
Create / Load) starts the core, opens or creates the world, streams it into
the presentation systems, spawns the player at WorldInfo `spawn` (or the saved
viewer of a loaded world) and runs the in-game UI. The presentation test scene
(`scenes/sandbox_local.tscn`, no core) is still reachable from the menu and
its tests still pass.

**Milestone flow, executed for real in two separate Godot processes against
the integrated core** (`tools/run_milestone.sh`, windowed, native transport,
2026-12-01 06:0x, load ~3):

```
MILESTONE play PASS: game scene ready (native)
MILESTONE play PASS: walked 4.6 m on streamed ground
MILESTONE play PASS: destroyed 30 ground-floor wall pieces of building 6253323052999067314
MILESTONE play PASS: debris settled and reported (29 bodies, 34 reports)
MILESTONE play PASS: pushed prop came to rest
MILESTONE play PASS: terrain dug 12.34 -> 11.24
MILESTONE play PASS: saved: {ok: true, bytes_written: 2223, ms: 6.3}
  (quit through the scene: Shutdown -> Bye -> process exit)
MILESTONE verify PASS: game scene ready (native)
MILESTONE verify PASS: component states identical (removed 30, detached 39)
MILESTONE verify PASS: debris poses restored (29 pieces, worst 0.0000 m)
MILESTONE verify PASS: dug terrain restored (11.240 vs 11.240)
MILESTONE verify PASS: moved prop at its new pose (off 0.0000 m)
MILESTONE FLOW: PASS
```

Re-run on the final branch head (06:39, load ~2.6): native PASS (33 debris
bodies, 55 settle reports; after reload removed 30 / detached 43 identical,
33 debris poses exact, terrain and prop exact) and IPC
(`--transport=ipc`) PASS.

Before save / after relaunch + load (same camera):

![collapsed house before save](../screenshots/sim-collapse-before-save.jpg)
![same house after quit, relaunch, load](../screenshots/sim-collapse-after-reload.jpg)

The same flow runs headless in the test suite on **both transports**
(`test_game_scene:test_game_scene_flow_ipc` / `_native`), plus the per-feature
end-to-end tests in section 5.

## 2. Architecture

```
game/sim_client/                     game/world/
 SimProto        codec (all messages)  SimWorld        chunk queue, floating origin, env, stats
 SimChunkData    ChunkData sections    BuildingSystem  BUILDINGS/DEBRIS batches + static collision
 SimBuilding     BUILDINGS record      DebrisSystem    detached components / fragments (pooled)
 SimTransport    interface             PropSystem      PROPS as pooled Jolt bodies
  SimIpcTransport  child process       RoadMeshes      MESH sections (+ trimesh collision)
  SimNativeTransport GDExtension       StreetFurniture POINTS + streetlight pool
 SimClient       signals, requests,    SimBody         pooled RigidBody3D (props/debris/shards)
                 ordered worker decode SimInteraction  WorldInteraction -> ReportEvents
                                       SimEnvController time & weather UI -> EnvControl
                                       SimSession      save / save-as / load / reset / snapshots / quit
                                       WorldSaves      user://saves/<name> listing
```

### Transports (both pass the same tests)
- **IPC**: `ultrareal-sim --listen 127.0.0.1:0 --parent-pid <pid>` spawned with
  non-blocking pipes; the listen line is read without blocking the main
  thread; stderr is drained every frame into an 8 KB tail (shown on a crash).
  Liveness: the child is polled every 250 ms and the socket state every frame;
  a dead child or broken socket -> `core_failed(reason, stderr tail)` and the
  game shows an error overlay with a way back to the menu (no hang). Frames
  that arrived before the failure are still delivered (this fixed a CI flake:
  a Bye read after the child had exited was lost; received bytes are now read
before the socket is polled for closure, and if the Bye still cannot be read
but the core exited with code 0 after Shutdown - it commits before answering
Shutdown - the shutdown counts as clean, with a warning. On CI Linux this
fallback fired in 2 of the ~20 IPC shutdowns of one run (never on macOS); the
likely cause is Godot's `StreamPeerTCP` on Linux dropping unread bytes when it
notices the peer closed - UNVERIFIED, not traced in the engine). On close the child gets up
  to 3 s to exit (it commits on disconnect), then is killed.
- **Native**: `UltrarealNative` from `bridge/` (in-process Go core);
  `ur_shutdown` once, after Bye.
- **Selection**: `--sim-transport=native|ipc|auto`, `$ULTRAREAL_TRANSPORT`,
  Settings `sim_transport` (settings screen), default `auto` = native when the
  library is built, else IPC; a native library that fails to start falls back
  to IPC with a warning.
- `tools/build_core.sh` builds `game/bin/<os>-<arch>/ultrareal-sim` and
  `game/bin/libultrareal_native.<platform>.<arch>.<ext>` plus the
  `.gdextension` file next to it (game/bin is git-ignored, so the extension is
  only registered when built). `--no-native`, `--clean`, `CORE_ROOT=`.

### Frame loop and threading
- `SimClient._process` (priority -100) reads at most 4 MiB per frame,
  appends frames to an ordered inbox and dispatches from the head within
  `drain_budget_ms` (Settings `mesh_budget_ms`, Low 2 ms). ChunkData frames of
  16 KiB or more are decoded on `WorkerThreadPool`; a frame is dispatched only
  after every earlier frame, so a ChunkDrop never overtakes its ChunkData. At
  64 undispatched frames the client stops reading and the core's outbox
  applies backpressure. Decoders never touch the scene tree.
- Bulk decode only: TERRAIN/MESH/BUILDINGS/VEGETATION arrays are
  `slice().to_float32_array()/to_vector3_array()/to_int32_array()`; records
  with mixed fields (PROPS 52 B, POINTS 18 B, DEBRIS 52 B, StructuralUpdate,
  NpcBatch) are read with strided `decode_*` on the worker.
- `Tick(real dt)` every frame (real elapsed time, not the slow-motion scaled
  delta); `SetViewer` throttled (>= 200 ms and >= 2 m or a radius change);
  `GetStats` once per second into the diagnostics overlay's core slot.
- ReportEvents: gameplay appends to one `EventBatch`; it is flushed once per
  physics tick at most (`_physics_process`, priority 100).
- Non-terrain sections are applied by `SimWorld` from a per-chunk queue
  (nearest first, newer frames merge into queued ones) within
  `apply_budget_ms`; terrain goes to the existing budgeted builder;
  buildings to `BuildingSystem`'s own worker/commit queue.
- Re-issued chunks with identical terrain (the core re-sends a chunk after
  every event that touches it) keep their built mesh and collision.

### Floating origin
World float64 on the wire; Godot space = world - `origin`, where `origin` is
a chunk corner (multiples of 64 m are exact in float32 up to ~1e9 m). When the
viewer is more than 1024 m from the local origin, the origin moves by whole
chunks: terrain, vegetation (instance transforms only, nothing rebuilt), roads,
buildings, street furniture, debris and prop bodies, the player rig and the
horizon plane shift; grass re-scatters. `ur_origin` keeps procedural textures
continuous. PASS: `test_sim_far` (continent preset, 54 km from the origin:
chunk transforms < 1 km, collision == mesh height to < 1 cm at 40 random
points, a crate comes to rest on the terrain, a further rebase keeps the
viewer's world position to 1e-6 m and collision consistent; both transports).

### Buildings: batching, collision, destruction
- **Rendering**: per chunk one MultiMesh per (render material, shape variant,
  interior) with unit meshes scaled per instance (`BuildingShapes`): box, gable
  prism (kind 15), hip roof (kind 22, ridge fraction quantised to 1/16), straight
  stairs (kind 9, one variant per step count), window frames as four bars
  around the glass, glass with the glass material and no shadows. Ceramic on
  roof kinds renders as clay tiles (the core uses Ceramic for both roof tiles
  and bathroom fixtures). Interiors arrive only at detail 1 and get a 70 m
  visibility range. Measured: 57 houses near the spawn -> ~8 200 component
  instances in < 40 MultiMesh groups per building chunk (`test_sim_buildings`).
- **Collision**: chunks with LOD <= 1 get one static PhysicsServer body per
  chunk with a shape per intact component (boxes and convex hulls shared by
  size; stairs collide as a ramp); a ray hit (body RID + shape index) maps back
  to (building, component). ~7 200 shapes for the 57 houses above.
- **Instance buffers are built on WorkerThreadPool** from immutable snapshots;
  the main thread only creates RIDs (building commit max 3.3 ms, p99 < 0.6 ms).
- **Destruction**: tool hits and hard contacts compute damage = impulse /
  critical impulse (mirrors `core/structure.CriticalImpulse` with section factor
  1, materials from WorldInfo). A decisive tool hit (or any hit that reaches
  full damage, or breaks glass) sends ComponentDestroyed and the piece breaks
  into temporary fragments; smaller hits send ComponentDamaged (contacts at most
  0.5 per hit; failure is the core's call). Contact impulses come from the
  approach speed along the contact normal times the body mass (the solver's
  per-step impulse also contains resting weight).
- **StructuralUpdate**: state 2 -> the component leaves the static batch
  (instance zeroed, shape disabled at once, chunk rebuilt in the background)
  and becomes a Jolt body with the wire mass and WorldInfo friction/restitution
  (shapes shrunk 1.5 % so neighbours do not explode it apart); state 3 ->
  hidden (+ fragments if it was not already broken here); state 1 -> health.
  Detached glass shatters into shards and is not re-reported (the core cannot
  remove a detached component; re-reporting looped chunk re-issues, fixed).
- **Debris**: a body that falls asleep reports DebrisSettled with its world
  pose and stays (sleeping). After a reload the DEBRIS section's exact poses are
  rendered statically with static collision. A detached component without a
  pose (it never settled) falls when its chunk is simulated here; detached glass
  without a pose stays shattered (not rendered).
- **Caps** (Settings `debris_cap`: Low 32, Medium 64, High 128, Ultra 256,
  Experimental 512 simultaneously simulated bodies; kept bodies <= 4x cap).
  Policy when a new body needs a slot: recycle the oldest temporary fragment;
  else freeze the oldest awake debris body where it is and report its pose
  (DebrisSettled). Beyond the kept-body limit the oldest settled body is handed
  back to the static batch at its reported pose. Fragments are recycled 4 s
  after they rest (15 s at most). PASS: `test_sim_buildings:test_ipc_debris_cap_policy`.
- **Doors**: `F` (interact, gamepad R3) swings the door leaf 90 degrees about
  its hinge edge and moves its collision shape; client-side only, not persisted
  (the protocol has no door state).

### Props
Pooled `SimBody` rigid bodies, shape/size/mass/material from `prop_kinds`,
spawned asleep and frozen until terrain collision exists below them.
Reconciliation by id: a simulated body keeps its pose unless the core's pose
differs and is not an echo of one of this client's last 8 reports (re-issues
crossing a newer report used to teleport props back); props missing from their
chunk's PROPS are removed unless the body left that chunk. ObjectMoved when a
prop falls asleep and at most every 2 s while moving (each report costs the
core a chunk re-issue). Place tool -> ObjectSpawned with a client-chosen
runtime id (top bit set); remove tool -> ObjectRemoved. Grab / push / throw
use the existing tools on the Jolt bodies. Round props get angular damping
(no rolling resistance in Jolt otherwise).

### Environment, street furniture, UI
- EnvState pushes drive `EnvSystem` (first push snaps); the time & weather
  panel sends EnvControl through `SimEnvController` (core weather presets; the
  local driver's per-quantity sliders have no core equivalent and are not sent).
- Streetlights: emissive heads that switch on below daylight 0.22 plus a pool
  of 12 SpotLights moved to the nearest lamps at night (`night` screenshot).
- A soft light follows the viewer inside buildings (interiors have no lamps).
- Bounded worlds get a far "horizon" ground plane at the lowest terrain seen.
- Pause menu: Save (Save kind 0), Save as another name (SnapshotOp clone into
  `user://saves/<name>`), Load (Shutdown/Bye, reopen), Reset world / Reset chunk
  here, Snapshots (historical worlds: take = Save kind 2, list, restore in
  place with all chunks dropped and re-streamed), Settings, Quit to menu /
  desktop (both commit through Shutdown and wait for Bye, 15 s cap; the window
  close button too). Notices: autosave (SaveResult push, req 0), save results,
  corrupt / repaired records from WorldInfo. Load screen lists core worlds
  (`WorldSaves`; sandbox saves moved to `user://sandbox_saves`).
- Diagnostics overlay: core Stats JSON + client lines (transport, drain ms,
  apply ms, inbox, events, chunk/building/prop/debris counts, origin).

## 3. Measured frame times

`test_sim_frametime` (Low preset, IPC, suburb seed 7, laps of a 760 m square
25-40 m above the spawn at 30 m/s for 40 s while the core streams; the
per-frame columns are main-thread time spent in each stage).

| run | load avg | frames | avg ms | p50 | p95 | p99 | max | drain p99 / max | apply p99 / max | terrain commit p99 / max | building commit p99 / max | chunks / MB |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| windowed 1600x900, Metal | 4.0-6.0 | 4676 | 8.55 (117 FPS) | 8.46 | 10.05 | 12.84 | 27.8 | 0.34 / 2.37 | 2.58 / 4.56 | 0.80 / 2.05 | 0.06 / 3.15 | 286 / 10.7 |
| headless | 2.4-2.9 | 5785 | 6.91 | 6.89 | 8.80 | 9.85 | 32.1 | 0.40 / 2.46 | 2.34 / 7.06 | 0.80 / 2.22 | 0.09 / 3.28 | 288 / 10.8 |

Worker decode: 68-78 ms in total for ~290 chunks (~0.25 ms per chunk, off the
main thread). The test fails only on a frame > 250 ms; no run came close
(max 32 ms). Headless numbers are CPU-only (no GPU work). The windowed
`bench/sim_preview.gd` runs at the High preset reported 34-48 FPS on the
street / aerial views (GPU bound; see the presentation report).

## 4. Screenshots (checked)

`bench/sim_preview.gd` (windowed, always-on-top capture), suburb seed 7:

![neighbourhood from the air](../screenshots/sim-neighbourhood-aerial.jpg)
![street](../screenshots/sim-street.jpg)
![house](../screenshots/sim-house.jpg)
![interior at detail 1](../screenshots/sim-interior.jpg)
![forest](../screenshots/sim-forest.jpg)
![rain](../screenshots/sim-rain.jpg)
![night with streetlights](../screenshots/sim-night-streetlights.jpg)

Fixed after looking: white roofs (Ceramic roof tiles rendered as bathroom
tile -> clay tiles), the empty lower sky beyond the world edge (horizon plane),
interiors lit only by blue sky ambient (interior bounce light), grass vanishing
around damaged houses (every re-issued chunk rebuilt terrain and re-scattered
grass -> identical terrain is not rebuilt), interior view placement.

## 5. Tests (all executed: 84 passed, 0 failed, 0 skipped locally in 219 s; both transports)

`tools/test_godot.sh` (local darwin/arm64 and CI linux/x86_64; CI builds the
core first and sets `ULTRAREAL_NO_SKIP=1`, so a missing binary or library fails
instead of skipping). New suites:

| suite | what it checks |
|---|---|
| `test_sim_proto` (10) | every golden vector in `core/proto/testdata`: client messages byte-exact, core messages field by field incl. DEBRIS and population (NpcBatch, NpcIdentity, NpcPlace), coverage of every vector, stream reassembly, truncation |
| `test_sim_client` (7) | Hello/OpenWorld on IPC and native; streaming a seeded world twice: chunk count, byte-identical terrain, seams with neighbours; crash (killed child) and unexpected exit detected; frames before a failure delivered |
| `test_sim_world` (2) | a suburb streams into every system (terrain + collision, roads, buildings, vegetation, props, street furniture); collision under the spawn; population pushes received and exposed as signals |
| `test_sim_e2e` (8) | player stands on streamed collision; pushed prop persists through save -> quit (Bye) -> relaunch -> load; building walls destroyed -> StructuralUpdate -> dependent components become bodies -> settle -> DebrisSettled -> after reload same states, debris poses (< 2 cm, < 0.02 rad) rendered static, removed pieces gone without collision; terrain edit replaces mesh + collision, survives unload/reload and save/load. Each on IPC and native |
| `test_sim_far` (2) | floating origin 54 km out (see above), both transports |
| `test_sim_buildings` (2) | interiors at detail 1 render and collide; < 40 groups per chunk; door opens/closes (doorway ray); a thrown 6 kg crate shatters a window via a contact (ComponentDestroyed, core confirms state 3, shards recycled); debris cap policy |
| `test_sim_session` (2) | autosave push drives the indicator (`--autosave 1s`); snapshot take/list/restore in place; reset chunk; save-as clone loads with the state at save time |
| `test_game_scene` (3) | the game scene: create -> play -> save -> quit (Bye, process gone) -> relaunch -> load on IPC and native; core crash shown in the UI |
| `test_sim_frametime` (1) | section 3 |

## 6. Known shortfalls (frank)

- **Visual**: vegetation and building materials are the presentation layer's
  stylised procedural look (flat leaf cards, plank-like conifer fronds, moss
  also on interior faces). Window frames are four bars; doors, furniture and
  fixtures are boxes; prop kinds are boxes/cylinders/spheres (a wheelie bin is a
  box). Damaged (state 1) components look intact. Debris of window frames
  renders as a box while it is a body and as a frame once static.
- The horizon plane of bounded worlds is flat at the lowest terrain seen and
  ends at 30 km; a band of lower sky remains visible at the very horizon from
  high viewpoints.
- Grass is client-side decoration; a few tufts spill onto sidewalk edges (1 m
  aux sampling).
- Doors are client-side only (not persisted, not seen by the core).
- Destroyed pieces (state 3) break into temporary fragments that vanish after
  resting: the core keeps no debris for removed components. Detached glass is
  shards only (no pose is stored for it).
- Hit location on a component is ignored (the core's model is per component).
- The map view shows the player but no terrain/roads from the core yet.
- Population: NpcBatch / NpcIdentity / NpcPlace are decoded and exposed as `SimClient` signals (`npc_batch`, `npc_identity`, `npc_place`); nothing renders people yet (follow-up). Config `max_active_npcs` is not offered in the world creation UI (the core default applies).
- An IPC child that is killed loses unsaved changes since the last commit
  (by design: crash isolation); the native core aborts the whole process on a
  Go panic (not exercised).

## 7. Unverified

- Windows and Linux desktop runs of the game (CI runs the suite headless on
  Linux on both transports; nothing interactive).
- Gamepad interact binding on hardware.
- Frame times at Medium and above with streaming (only the Low run is
  measured as a benchmark; the preview tool's High FPS is an observation).
- Long sessions (> 5 min of play) and memory over time on the Godot side.
