# Core <-> Godot wire protocol (version 2)

The Go core and Godot exchange **frames**: batched, versioned binary buffers.
The same frames travel over both integration mechanisms:

1. **IPC**: `ultrareal-sim` child process, one TCP connection on loopback.
2. **Native**: GDExtension bridge linking the Go core (C ABI: send frame / poll frames).

All integers little-endian. Floats IEEE-754. `str` = `u16 len` + UTF-8 (so at most 65535 bytes).
This document is authoritative. `core/proto` and `game/sim_client/sim_proto.gd`
must match it, and `core/proto` carries golden byte vectors for each message:
`core/proto/testdata/<name>.bin` is one complete frame (with the `u32 len`
prefix) and `<name>.json` describes it (`type`, `req`, `size`, `message` with
the decoded field values; u64 values are decimal strings, `u8` arrays are
number arrays, a NaN float is the string `"NaN"`).

## Frame

```
u32 len      // number of bytes following this field (8 + payload)
u16 type
u16 flags    // 0, except bit 0 (FlagPartial) on ChunkData updates (see ChunkData)
u32 req      // request id chosen by the client; replies echo it; pushes use 0
...payload
```
Max frame 64 MiB (`len` <= 64 MiB). Unknown types are ignored (forward compatibility).

## IPC process contract

`ultrareal-sim --listen 127.0.0.1:0 --parent-pid <pid>`
- prints exactly one line `ULTRAREAL_SIM_LISTEN 127.0.0.1:<port>` to stdout, then accepts one connection;
- exits when the connection closes, on `Shutdown`, or when `<pid>` no longer exists (checked every second). On exit it commits pending save data unless persistence is disabled.
- closes gracefully: after the last frame (e.g. Bye) it half-closes the socket (FIN), keeps reading and discarding until the client closes its side (at most 3 s), then closes. A client may keep sending until it has read Bye; it then sees a clean EOF (never a reset).
- logs go to stderr; a client may drop that pipe (SIGPIPE is ignored). Flags: `--autosave <duration>` (default 2m, 0 disables), `--gomemlimit-mib <n>`, `--workers <n>`, `--pprof <addr>`, `-v`.

## Native ABI (C)

```c
int32_t  ur_init(void);                                  // 0 = ok
void     ur_send(const uint8_t* frame, uint32_t len);    // copies; frame without the u32 len prefix is NOT allowed - same bytes as IPC
uint32_t ur_poll(uint8_t* dst, uint32_t cap);            // copies as many whole pending frames as fit; returns bytes written (0 = none)
uint32_t ur_pending(void);                               // size in bytes of the next pending frame, 0 if none
void     ur_shutdown(void);
```
Ownership: the caller owns every buffer it passes; the core never retains caller memory and never hands out Go memory.
`ur_shutdown` returns only after every core goroutine has stopped and pending
world changes are committed (persistent worlds). The Go runtime itself stays
loaded; the bridge pins its library so it is never unmapped while runtime
threads exist. `ur_send`/`ur_poll` do not allocate in steady state. The library
caps GOMAXPROCS at 4 (generation workers = GOMAXPROCS-1) unless `GOMAXPROCS` is
set; `ULTRAREAL_GOMEMLIMIT` (e.g. `1536MiB`) sets a soft heap limit.

## Coordinates

World space: float64 meters, Y up. Bulk geometry is float32 **chunk-local**:
relative to `(cx*64, 0, cz*64)`. Building components are float32
**building-local** (relative to the building origin, rotated by its yaw about Y).
Godot keeps a floating origin and never sees large float32 values.

## Client -> core

| type | name | payload | reply |
|---|---|---|---|
| 0x01 | Hello | `u32 proto_version` | 0x81 |
| 0x02 | OpenWorld | `u8 mode` (0 load, 1 create, 2 create-or-load), `str save_dir` ("" = in-memory), `str config_json` (ignored on load) | 0x82 |
| 0x03 | SetViewer | `f64 x,y,z`, `f32 load_radius_m`, `f32 detail_radius_m` | none (pushes follow) |
| 0x05 | ReportEvents | `u32 count`, events (below) | none; may trigger 0x85 / 0x90 |
| 0x06 | Save | `u8 kind` (0 manual, 1 auto, 2 snapshot), `str name` | 0x86 (a barrier, see Delivery order) |
| 0x07 | GetStats | - | 0x87 |
| 0x08 | EnvControl | `str json` (`time_scale`, `set_time_of_day_h`, `set_day_of_year`, `weather` override, `paused`) | none |
| 0x09 | Reset | `u8 scope` (0 chunks, 1 world), `u32 n`, n x (`i32 cx, i32 cz`) | 0x89 |
| 0x0A | Shutdown | - | 0x8A (a barrier) then exit |
| 0x0B | Tick | `f64 dt_seconds` (real time elapsed; core advances sim time by dt*time_scale) | none |
| 0x0C | SnapshotOp | `u8 op` (0 list, 1 restore, 2 clone), `str name_or_dir` | 0x8C |
| 0x0D | GetOverview | `f64 x0, z0, f32 size_m, u16 n` (see Overview) | 0x8B |
| 0x0E | Obstacles | `u32 n`, n x (`u8 kind, f64 x,y,z, f32 radius_m, f32 height_m`) (see Population: obstacles) | none |
| 0x0F | GetRoute | `f64 from_x, from_z, to_x, to_z, u8 mode` (see Routes) | 0x92 |

### Events (in ReportEvents)

Each: `u8 kind` then
- 1 ObjectMoved: `u64 id, f64 x,y,z, f32 qx,qy,qz,qw, u8 sleeping`
- 2 ComponentDestroyed: `u64 building, u32 component, f32 impulse_ns`
- 3 ComponentDamaged: `u64 building, u32 component, f32 damage` (0..1 added to accumulated damage)
- 4 TerrainEdit: `f64 x,y,z, f32 radius_m, f32 delta_m` (negative digs, positive raises; smooth falloff)
- 5 ObjectSpawned: `u64 id` (0 = core allocates), `u16 kind, f64 x,y,z, f32 qx,qy,qz,qw`
- 6 ObjectRemoved: `u64 id`
- 7 VegetationDestroyed: `i32 cx, i32 cz, u32 index`
- 8 DebrisSettled: `u64 building, u32 component, f64 x,y,z, f32 qx,qy,qz,qw` (final resting pose of a detached component)
- 9 DoorState: `u64 building, u32 component, u8 open` (1 = left open, 0 = closed; the component must be a door, kind 7)
- 10 DebrisMoving (version 2): `u64 building, u32 component, f64 x,y,z, f32 qx,qy,qz,qw, f32 vx,vy,vz, f32 wx,wy,wz, u8 flags` (a detached component still moving: world pose of its centre, world linear velocity m/s, angular velocity rad/s; flags bit 0 `quiet`, see MOVING)

The core applies events to the world-state store. Godot/Jolt outcomes are
authoritative: the core stores resulting states, it never re-simulates them.

Event semantics (details: `docs/reports/core-integration.md`, `docs/reports/core-followups.md`):
- Every event that **changes** something bumps the `version` of the chunks it
  changed and the core re-issues those chunks if they are loaded, including
  changes the client reported itself; the re-issued data is authoritative. A
  chunk the client already holds at its current LOD/detail is re-issued as a
  **partial update** (frame flag `FlagPartial`) carrying only the changed
  sections: building events BUILDINGS (+ DEBRIS), prop events PROPS,
  VegetationDestroyed VEGETATION, TerrainEdit TERRAIN + VEGETATION; Reset and
  snapshot restore send complete chunks. Several changes of one chunk that
  arrive before its regeneration starts become one update. Clients reconcile
  PROPS by `id` and BUILDINGS by (building id, component index).
- Events that change nothing are accepted, counted in Stats `events_noop`, and
  cause no version bump and no re-issue: duplicates (a second ComponentDestroyed,
  the same DebrisSettled pose again, an ObjectMoved echoing the stored pose,
  removing a removed generated prop, DoorState equal to the stored state) and
  late or out-of-order reports (damage to a detached or removed component,
  DebrisSettled or DoorState for a component that was destroyed meanwhile).
- ObjectMoved: the object is now owned by the chunk containing its new position
  (it appears in that chunk's PROPS with flag 1 and is no longer generated at its
  origin). Unknown or removed ids are rejected.
- ObjectSpawned: `id` 0 lets the core allocate a runtime id (`world.RuntimeIDBit`
  set); the client learns it from the re-issued chunk (flag 2 = player placed). A
  client-chosen id must have the top bit set and be unused. `kind` indexes
  `prop_kinds`.
- ComponentDamaged / ComponentDestroyed (state 3, removed) / DebrisSettled
  (state 2 + resting pose, see DEBRIS): the core solves the building to a fixed
  point and sends one StructuralUpdate listing every component whose state changed.
  Ordering: a StructuralUpdate is never delivered before a ChunkData of its
  building's chunk that was generated before the event (it follows any such
  frame still queued), so applying frames in arrival order never takes a
  component back to an older state; the re-issued chunk that follows carries
  the new state.
  Damage reaching 1 detaches a component, except a foundation (kind 0): it
  rests on the soil, so it is wrecked in place (state 1, health 0) and keeps
  carrying what stands on it; it never becomes debris.
  ComponentDestroyed also applies to a detached component (2 -> 3, e.g. the
  client shattered a piece of debris): its stored pose is dropped. Fragments of
  destroyed components are not persistent (client-side only).
- DebrisMoving (in flight): the core stores the pose, velocities and flags
  as the component's in-flight record (MOVING section; the BUILDINGS record
  carries the pose like a settled one), replacing a settled pose; the next
  DebrisSettled replaces the record, ComponentDestroyed drops it. An intact or
  damaged component becomes detached (Godot simulates it as debris), like
  DebrisSettled; for a destroyed component it is an accepted no-op. Rejected:
  non-finite values, a speed or spin above 1000, unknown flag bits. Clients
  send it (a) for every debris body not at rest right before a request that
  commits (Save, SnapshotOp clone, Shutdown, the answer to SaveRequest), in
  the same stream, so the commit holds where every piece is at that moment;
  (b) when a body that was reported settled is woken up again (its stored
  resting pose is stale); (c) for moving bodies of a chunk the client unloads.
- DoorState: persisted per door; BUILDINGS carries it as component flag 8.
  Doors that detach or are destroyed lose the open state. No StructuralUpdate.
- Rejected events (unknown ids, out-of-range indices, non-finite values,
  positions outside the world) are counted in Stats `events_invalid` and change
  nothing.
Events carry no length, so a receiver that meets an unknown kind applies the
events before it and discards the rest of that batch; a client must only send
new event kinds to a core whose HelloAck version supports them.

## Core -> client

| type | name | payload |
|---|---|---|
| 0x81 | HelloAck | `u32 proto_version, u32 gen_version, str core_version` |
| 0x82 | WorldInfo | `u8 ok, str error, str config_json, str info_json` (info: `sim_time_s`, `spawn:[x,y,z]` (world position on dry ground; y = terrain height), `materials:[{id,name,density,friction,restitution,youngs_modulus,tensile_strength,compressive_strength,shear_strength,flexural_strength,fracture_toughness,yield_strain,ultimate_strain,brittle}]` (SI; `core/material`), `prop_kinds:[{id,name,shape ("box"/"cylinder"/"sphere"),size:[x,y,z],mass,material}]` (`settle.PropKinds`), `species`, `settlement` summary (`settle.Summary`, null without a neighbourhood; when present `spawn` is a sidewalk on the street nearest its centre), `persistence` (`"disabled"`, `"seed_only"`, `"persistent"`, `"historical"`), `viewer` (`{pos, load_radius_m, detail_radius_m}`: the last SetViewer of a loaded world), `fidelity` (client simulation budgets from the config: `physics {level, tick_hz, max_active_bodies, ccd_debris}`, `destruction {level, debris_bodies, fragments_per_component, fragment_lifetime_s, damaged_visuals}`, `environment {level, model}`), `unsupported` (`[{field, value, reason}]`: config values this core accepts but does not implement, e.g. `planet_radius_m`, or a `tech_era` without its own content: only `modern`, `contemporary` and `medieval` have it, `postwar` / `industrial` / free text generate like `modern`, `near_future` like `contemporary`, and the reason says so; empty for normal worlds), `migrated` / on failure `legacy_generation` (see Persistence), `corrupt` (`[{cx,cz,layer,error}]` stored deltas that could not be read: those chunks show generated content for that layer), `recovery` / `compaction` (what opening the save repaired / reclaimed)) |
| 0x85 | StructuralUpdate | `u64 building, u32 n`, n x (`u32 component, u8 new_state`) - every component whose state the event changed: lost support / broke and must detach (2), damaged or highly utilised (1), destroyed by a ComponentDestroyed (3) |
| 0x86 | SaveResult | `u8 ok, str error, u64 bytes_written, f32 ms` (also pushed unsolicited with `req` 0 after an autosave; a barrier, see Delivery order) |
| 0x87 | Stats | `str json` |
| 0x88 | EnvState | `f64 sim_time_s, f32 time_of_day_h, f32 day_of_year, f32 sun_dir[3], f32 wind[3] (m/s), f32 temperature_c, f32 humidity, f32 cloud_cover, f32 rain, f32 snow, f32 fog, f32 wetness, f32 snow_depth_m, f32 lightning` (pushed ~4 Hz while ticking and on change; field semantics below) |
| 0x89 | ResetResult | `u8 ok, str error` |
| 0x8B | Overview | below ("Overview") |
| 0x8A | Bye | - (a barrier) |
| 0x8C | SnapshotResult | `u8 ok, str error, str json` |
| 0x8D | NpcBatch | `u32 n`, n x (`u64 id, f64 x,y,z, f32 heading, f32 speed, u8 activity, u8 flags`) pushed ~5 Hz for individually simulated NPCs near the viewer; ids absent from a batch have left the active set (semantics: "Population" below) |
| 0x8E | NpcIdentity | `u32 n`, n x (`u64 id, u64 household, u64 home_building, u64 appearance_seed, u8 sex, u8 age_years, u8 occupation, u8 build, u8 skin, u8 hair_color, u8 hair_style, u8 flags, f32 height_m, u8 top_rgb[3], u8 bottom_rgb[3], str name`) - people entering the active set, pushed before the NpcBatch that first carries them |
| 0x8F | NpcPlace | `u32 n`, n x (`u64 id, u64 building, u8 purpose, u8 storey, u8 room`) - for people entering the active set and whenever one of these fields changes for an active person; pushed before that NpcBatch |
| 0x90 | ChunkData | below |
| 0x91 | ChunkDrop | `i32 cx, i32 cz` |
| 0x92 | Route | `u8 ok, str error, f32 length_m, u32 n`, n x (`f64 x,y,z, u8 kind`) (see Routes) |
| 0x94 | VehicleBatch | `f64 calendar, u32 n`, n × (`u64 id, u64 driver, u64 building, f64 x, f64 y, f64 z, f32 heading, f32 speed, u8 kind, u8 phase, u8 purpose`) |
| 0x93 | SaveRequest | `u8 kind` (1 auto), pushed with `req` 0 (version 2; a barrier): the core wants to commit while debris may be in flight; see Persistence |

### Regional layout (OpenWorld 0x02)

The optional OpenWorld preset `highland_crossing` selects a single
8,192 m square world. Its valley districts, mountain pass and dry basin
share one coordinate system, seed, streaming session and save. The
regional layout requires `size_m = 8192` (the preset default). An explicit
different size uses ordinary generation. Existing preset names, version
4 saves and binary section layouts are unchanged.

### Regional trial (test builds only)

The IPC and native cores built with Go tag `regiontrial` append ` regiontrial`
to `HelloAck.core_version`. Check the suffix before opening. These builds accept
only create mode, empty `save_dir` and the survey configuration below. Only the
decimal seed varies. Other settings retain the `region` defaults. The trial
rejects disk paths, persistence, unknown or duplicate fields, mixed-case keys
and other configurations.

```json
{"preset":"region","seed":"7","size_m":4096,"terrain_elevation":0.25,"water_coverage":0.12,"persistence":0}
```

`WorldInfo.info_json.region` has `version:1`, `id`, three `sites` in role order
(`coast`, `fields`, `hills`) and two `links` with `from` and `to` site IDs.
Each site has `id`, `name`, `role`, `center_xz_m`, `walk_xz_m`, `radius_m`
and `homes`. All IDs are decimal strings. Both coordinate pairs are JSON
numbers in world metres. Pass the millimetre-aligned sidewalk nodes
`walk_xz_m` to `GetRoute` as float64 to avoid off-network legs. Spawn is the
coastal node. Ordinary builds retain the existing single-settlement behaviour.

### Overview (GetOverview 0x0D / Overview 0x8B)

A coarse picture of a square region for the map and the distant view.
GetOverview asks for `[x0, x0+size_m] x [z0, z0+size_m]` sampled `n x n`:
`size_m` 0 = the whole bounded world (`x0 = z0 = -size/2`; on an unbounded
world 4096 m around the settlement spawn or the origin), `n` 0 = 256, larger
than 1024 is clamped, `size_m` must be in [0, 65536]. The core answers
asynchronously (other requests are served meanwhile; at most two overviews
are generated at a time, a third gets an error reply) and keeps the last four
results per world.
```
u8  ok, str error
f64 x0, z0            // world position of sample (0, 0)
f32 cell_m            // spacing: sample (i, j) at (x0 + i*cell_m, z0 + j*cell_m)
u16 n
f32 heights[n*n]      // row-major, z outer; graded generated ground (= LOD 0 TERRAIN height at that point), player edits not included
u8  flags[n*n]        // bits 0-1 surface kind, bit 2 water, bits 3-7 regional aridity
u32 nroads, each: u8 class (0 collector, 1 local street), f32 width_m (carriageway), f32 bulb_r (cul-de-sac turning circle, 0 = none),
                  u32 npts, f32 pts[npts*2] (x, z relative to x0, z0)
u32 nbuildings, each: u64 id, f32 x, z (footprint centre relative to x0, z0), f32 yaw (Basis(UP, yaw)), f32 half_x, half_z, u8 floors
[str geography_json]  // optional, omitted entirely when unavailable
```
Roads are those touching the square; buildings those whose origin lies in it.
The low three flag bits match TERRAIN aux. Highland Crossing also encodes
the regional rain shadow as `round(31 * aridity)` in bits 3–7. Divide the
upper five bits by 31 for a dry-ground blend from 0 to 1. These bits are
zero in other worlds. The streamed TERRAIN aux byte is unchanged.

#### Geography preview

Successful whole-world overviews at 1024 × 1024 samples for `small_city`,
`metropolis` and `region` worlds 2048–32768 m wide can append one JSON object
after the buildings. Older clients ignore these trailing bytes. When a frame
ends after the buildings, the client uses the ordinary map. Geography describes
planned settlements and administrative boundaries derived from natural terrain.
It makes no claim about constructed buildings, passable roads or active residents.

| JSON field | Contents |
|---|---|
| `size_m`, `n` | World width and geography grid width in cells, `n = ceil(size_m / 256)` (8–128). Each square cell spans `size_m / n` m from the world’s north-west corner at `(-size_m/2, -size_m/2)`. |
| `cells` | Standard padded base64 of `n*n` bytes in row-major order, X fastest. Each byte is a **one-based** index into `provinces`. Zero marks water or unadministered land. |
| `countries` | Up to 4 records with `id, name, capital, works, delay_s`. Capital is the name of the country’s single capital place. Works describes public works and delay is in whole seconds. |
| `provinces` | Up to 12 records with `id, name, country`. Country is a one-based index into `countries`. |
| `places` | Up to 64 records with `id, name, kind, cell, province`. Kind is `capital`, `town` or `village`. Cell is a **zero-based** offset into the decoded grid. Province equals `cells[cell]` and must be positive. |
| `reason` | Optional text explaining an empty preview. In that case all three arrays are empty and the grid contains only zeroes. |

Record IDs are unique decimal strings in the range 1–9223372036854775807.
The array indices are local to the reply. The client validates references and
grid bounds before displaying any labels.

### Environment (EnvControl 0x08 / EnvState 0x88)

EnvControl JSON fields (all optional; invalid fields are ignored, valid ones in the same document still apply):
`time_scale` (0..1e6, sim seconds per real second), `paused` (bool), `set_time_of_day_h` ([0, 24): jumps
the clock within the current day), `set_day_of_year` ([0, 365): jumps to that day, keeping the time of day),
`weather`: a preset name (`"clear"`, `"cloudy"`, `"overcast"`, `"rain"`, `"storm"`, `"snow"`, `"fog"`) or an object of
per-quantity overrides, which may also carry `"preset"`. `"auto"`, `""`, `"none"` or `null` release the preset AND
every quantity (automatic weather). In the object, a number sets a quantity and `null` or `"auto"` releases that one.
Quantities, in EnvState units: `cloud_cover` 0..1, `rain` 0..1 (rate / 10 mm/h), `snow` 0..1 (liquid-equivalent rate /
5 mm/h), `fog` 0..1, `humidity` 0..1, `lightning` 0..1 (thunderstorm intensity; strike rate ~ intensity^2),
`wind_speed` 0..60 m/s (mean; gusts scale with it), `wind_dir_deg` [0, 360] (direction the wind blows toward,
clockwise from north = -Z), `temperature_c` -60..60, `wetness` 0..1, `snow_depth_m` 0..5. Presets and overrides fade
in and out over 90 sim seconds; a changed target moves at most its full range per 90 sim s (no jumps); overrides
apply on top of the preset. Rain, snow and temperature also feed the surface integration; `wetness` and
`snow_depth_m` override only the reported values. `rain`/`storm` hold the air at >= +3 C so it rains, `snow` at
<= -3 C; `cloudy` (cloud 0.7, dry) and `overcast` (0.95) are distinct. Out-of-range values and unknown names are
rejected; the valid fields of the same document still apply. Overrides are saved with the environment state.

EnvState fields:
- `time_of_day_h` local apparent solar time [0, 24) (12 = sun on the meridian); `day_of_year` fractional days since 1 January 00:00, [0, 365) (no leap years).
- `sun_dir` unit vector from the ground toward the sun, world space: +Y up, **+X east, -Z north**; below the horizon when y < 0. The latitude is derived from `Config.climate` (0 -> 85 N, 0.5 -> ~49 N, 1 -> equator).
- `wind` air velocity in m/s (the direction the air moves toward), 10 m height, gusts included, y = 0.
- `temperature_c` 2 m air temperature at sea level; subtract 6.5 K per km of altitude. `humidity` relative 0..1. `cloud_cover` 0..1.
- `rain` = rain rate / 10 mm/h, `snow` = liquid-equivalent snowfall rate / 5 mm/h, both clamped to [0, 1].
- `fog` 0..1, visibility = 20000 m * 400^(-fog) (20 km .. 50 m).
- `wetness` 0..1 surface water film (0.8 mm interception); `snow_depth_m` snow pack depth in meters.
- `lightning`: 0 = no strike since the previous EnvState; otherwise the distance in km (0.2..15) of the nearest strike since then. A strike also triggers an immediate push. Clients flash and delay thunder by distance / 0.343 s.

### Household vehicles (VehicleBatch 0x94)

Optional version 2 push. Each changed set replaces the previous one, including
an empty set on exit. Calendar is the plan clock in seconds at the sample.
ID is the household. Driver and destination building identify the outing
(zero at home). Coordinates are absolute metres at ground level. Heading
in radians turns +Z toward +X. Negative m/s means reversing. Kind uses
the POINTS car codes. Phases 0–3 are parked at home, outbound, parked at
the destination and returning. Purpose uses NpcPlace codes for the visit.
While riding, the occupants leave NpcBatch. They re-enter as pedestrians
by the car door. Clients without traffic rendering can skip this push.

### Population (NpcBatch 0x8D / NpcIdentity 0x8E / NpcPlace 0x8F)

Residents are generated per occupied home from the world seed (`core/pop`,
details in `docs/reports/core-pop.md`). The core simulates pedestrians within
the viewer's `detail_radius_m` (last SetViewer) individually, nearest first,
up to `max_active_npcs` (0 = core default, Stats `npc_active_cap`).
Other residents are evaluated in closed form and omitted from NpcBatch. While the client
sends Tick, the core pushes, every 0.2 s of real time, in this order: one
NpcIdentity for people that entered the active set (if any), one NpcPlace for
entries and changes (if any), then one NpcBatch with **every** active person
(nearest first as of the last selection, which runs at 2 Hz; selection cost
scales with the people near the viewer, not the population). An id missing
from a batch has left the active set; the client drops it (and its identity,
which is re-sent if it comes back). When the last pedestrian leaves, one
empty NpcBatch is sent. VehicleBatch updates can continue independently.

NpcBatch fields:
- `x,y,z` world position in meters: the feet while standing or walking (on the
  graded ground outdoors, on the floor indoors), the seat surface while
  sitting (chair / sofa / bench, ~0.45 m above the floor or ground), the top
  of the mattress (or sofa) while sleeping. Getting up and sitting down move
  the point between seat and floor over the first / last metre of a walk.
  Outdoors people walk on sidewalks, junction crossings, front paths and park
  lawns; indoors through doors and up the stair; never through walls. A young
  child (occupation 0) stays half a metre from their carer outdoors and shares
  the carer's spot indoors.
  After a clock jump, weather override or displacement change, active people
  do not jump: each finishes their current walk and then walks (activity 1 or
  0) to where the new plan has them, joining it there. Outdoors `y` follows
  terrain edits.
- `heading` radians about +Y, Godot `Basis(UP, heading)`: the character's local
  +Z faces its walking (or facing) direction, i.e. `heading = atan2(dx, dz)`.
- `speed` m/s along the path (0 when not walking); clients drive the walk cycle
  from it and may interpolate positions between batches.
- `activity`: 0 idle (standing), 1 walking, 2 sitting, 3 sleeping (lying on a
  bed or sofa), 4 working (desk), 5 talking (visiting or consulting), 6 distressed (standing
  outside a destroyed home). A clinician keeps work purpose 3 and uses
  pose 0 or 5 at a standing consultation station.
- `flags`: 1 indoors (inside `building` of the last NpcPlace; clients that do
  not render interiors hide the person), 2 entered (first batch after entering
  the active set: place without interpolation). Other bits are 0.

NpcIdentity fields: `household` id shared by everyone in a home; `home_building`
the BUILDINGS id of their house (0 = none); `appearance_seed` for any further
procedural variation the client wants (stable per person). `sex` is 0 for female
and 1 for male. `occupation` is 0 young child, 1 pupil, 2 commuter (local or off-map job),
3 works from home, 4 homemaker / carer, 5 retired, 6 not working, 7 student
(off the map); `build` 0 slender .. 255 heavy; `skin` 0 lightest .. 255
darkest tone; `hair_color` 0 black, 1 dark brown, 2 brown, 3 light brown,
4 blond, 5 red, 6 grey, 7 white; `hair_style` 0 short, 1 medium, 2 long,
3 bald, 4 ponytail, 5 curly; `flags` 1 glasses, 2 beard; `height_m` standing
height; `top_rgb` / `bottom_rgb` clothing colours (sRGB); `name` display name.

NpcPlace fields: `building` the BUILDINGS id the person is inside (0 =
outdoors); `purpose` 0 at home, 1 sleeping, 2 commuting, 3 working, 4 school,
5 errand, 6 leisure, 7 visiting, 8 displaced (home uninhabitable), 9 away,
10 clinic appointment;
`storey` 0 = ground floor; `room` the room type (settle `RoomType`: 0 hall,
1 living, 2 kitchen, 3 dining, 4 bedroom, 5 master bedroom, 6 bathroom, 7 wc,
8 utility, 9 study, 10 family, 11 garage), 255 outdoors.

WorldInfo `info_json.population` summarises the generated residents (counts by
age band, occupation and household size, `max_active`, enum names); it is
`null` for worlds without houses. Stats adds `npc_residents`, `npc_households`,
`npc_active`, `npc_active_cap`, `npc_in_radius` (visible people inside the
detail radius before the cap), `npc_away`, `npc_displaced` (households),
`npc_tick_us`, `npc_obstacles` (client obstacles used by the last tick),
`npc_avoiding` / `npc_waiting` (active people stepping around / waiting for an
obstacle) and `obstacles_invalid` (dropped Obstacles entries). The optional
config field `max_active_npcs` accepts integers from 0 to 4096.
`population.activities` includes 7 (driving). Riders leave the pedestrian
set, so NpcBatch still uses activities 0–6.

The optional `population.building_roles` object maps **decimal string**
building IDs to `"rental"`, `"vacant"`, `"abandoned"`, `"shop"`, `"cafe"`,
`"clinic"`, `"office"` or `"school"`. A missing entry uses the ordinary
owner-occupied residential presentation. Renters have a home and household
like owners. `vacant_houses` counts unoccupied dwellings, including abandoned
and unreachable homes, and excludes businesses and schools. Roles describe
intended use. Actual occupants arrive and leave through NpcPlace and NpcBatch.
Commuters and pupils can attend a local job or school. People without a local
place still walk to the map exit. A shop visit uses purpose 5, a cafe visit
uses 6, and an appointment uses 10. Clients unaware of the new purpose may
show it as unknown. No binary field sizes or earlier enum values changed.

**Obstacles (0x0E)**: the client reports the player's body (kind 0) and other
large bodies (kind 1: vehicles, crates, debris piles) as upright cylinders:
`x,y,z` the world position of the base centre (the player's feet),
`radius_m` in (0, 10], `height_m` in (0, 20]. Each message replaces the
previous set (`n = 0` clears it); at most 32 entries are used; entries with
non-finite positions or out-of-range sizes are dropped (Stats
`obstacles_invalid`). The set is not persisted and is cleared when a world is
opened. Clients send it whenever an obstacle moved more than ~0.25 m or at
least every 0.2 s while one moves (SetViewer is rate-limited to 2 m / 0.2 s
and its position may be a camera, so the core does not use it for this).
Active walking residents react to obstacles whose base lies within 1.2 m of
their feet height (not to a flying player or another storey) and that are
up to 3.5 m ahead: they step around with 0.15 m clearance (body radius
0.3 m), on the sidewalk if it is wide enough, otherwise up to 1.3 m off
their line (onto the lawn or kerb edge); where they cannot (narrower gaps,
doorways, the ends of a walk) they stop 0.5 m short of the clearance circle
and wait, reported as activity 0 with speed 0, for at most ~6 s (8 m behind
their schedule) before continuing. Afterwards they catch up with their
schedule. Reactions are deterministic given the reported positions;
standing, sitting and transitioning (after a clock jump) people do not react.

### Routes (GetRoute 0x0F / Route 0x92)

A walkable route on the settlement's walkway network (the sidewalks,
junction crossings, front and park paths the residents use), for the
client's navigation (e.g. a scripted walker). `mode` 0 = walk (the only
mode). Each endpoint is joined by a straight leg to the network node nearest
to it, which must lie within 50 m; between them the route is the shortest
network path (unique). Route: `points` from the requested start (kind 0) to
the requested destination, `kind` = the kind of the leg ending at the point:
1 sidewalk, 2 crossing (crosses a carriageway at a junction), 3 path (front
path, park path), 4 off network (the endpoint legs); `y` is the walkway
height (endpoint `y` = their network node's height); `length_m` = the 3D
polyline length. Failures reply `ok = 0` with an `error` (no world, a world
without houses, an endpoint farther than 50 m from any walkway, non-finite
endpoints, unknown mode). Answered synchronously in request order (a route
across the 1 km suburb measured 0.2 ms, `pop.BenchmarkRoute`).

### ChunkData (0x90)

```
i32 cx, i32 cz
u8  lod            // 0 full detail (1 m cells); 1 = 2 m; 2 = 4 m; 3 = 8 m
u8  detail         // 1 = includes interiors/props/NPC-relevant detail (inside detail radius)
u32 version        // increases whenever this chunk's content changes (edits, damage), and only then
u16 nsections
sections: u16 tag, u32 len, bytes[len]
```
A ChunkData frame fully replaces the previous content of that chunk for the
sections it contains (a section with zero entries clears it; an absent section
leaves it as it was; if any MESH section is present, all meshes are replaced).
DEBRIS belongs to BUILDINGS: a frame with BUILDINGS and without DEBRIS means
the chunk has no settled debris. Unknown section tags are skipped using their
`len`.

**Updates (frame flag bit 0, `FlagPartial`)**: a ChunkData with this flag
updates a chunk the client holds at the same `lod` and `detail`; it carries
only the sections whose content changed (see Event semantics). Frames without
the flag are complete chunks (first send, LOD/detail change, reset). Clients
that apply sections as described above need no special handling.

Section tags:

**1 TERRAIN**
```
u16 n                 // samples per side (cells = n-1); cell = 64/(n-1) m; LOD 0..3 -> n = 65, 33, 17, 9
f32 heights[n*n]      // row-major, z outer, x inner; world Y in meters (for HeightMapShape3D + mesh)
i8  normals[n*n*3]    // snorm8 xyz: round(v*127), unit length
u8  splat[n*n*4]      // material weights: grass, dirt/soil, rock, sand/gravel (the core sends sums of exactly 255)
u8  aux[n*n]          // bits 0-1 surface kind (0 natural, 1 road asphalt, 2 sidewalk concrete, 3 lawn/yard); bit 2 water-wet
f32 water_level       // NaN if no standing water in chunk
```
Edge samples are shared with neighbours bit-exactly at equal LOD; the client
adds skirts for LOD transitions.

**2 MESH** (repeatable; roads markings, kerbs, bridges, anything not a box component; positions chunk-local)
```
u16 material, u16 flags (1 has_uv, 2 has_color, 4 collidable)
u32 vcount, u32 icount
f32 pos[vcount*3], f32 nrm[vcount*3], [f32 uv[vcount*2]], [u8 col[vcount*4]], u32 idx[icount]
```

**3 BUILDINGS** - buildings whose origin lies in this chunk
```
u32 nbuildings
each:
  u64 id
  f64 ox, oy, oz      // world origin (footprint centre; oy = levelled pad, ground floor at +0.15)
  f32 yaw             // radians about Y, Godot Basis(UP, yaw); building-local +Z faces the street
  u16 style, u8 floors, u8 flags  // style: low byte facade (0 timber siding, 1 brick, 2 stone), high byte archetype (8 mid-rise); flags: 1 garage, 2 chimney, 4 hip roof
  u32 ncomponents
  each component (index = position in list, stable for the building's lifetime):
    u8  kind          // enum ComponentKind
    u8  material      // enum Material
    u8  state         // 0 intact, 1 damaged, 2 detached (debris; pose below is its resting pose), 3 removed
    u8  flags         // 1 load_bearing, 2 interior, 4 has_opening_parent, 8 open (door left open, DoorState)
    f32 px,py,pz      // centre, building-local
    f32 yaw           // local rotation about Y
    f32 sx,sy,sz      // full extents of the oriented box (roof pitches: bounding box + kind decides the prism)
    f32 health        // 0..1
    f32 mass_kg
  u32 nlinks          // structural support graph: (supporter -> supported)
  each: u32 a, u32 b
```
Exterior and structural components always come first in the list, interior
components (flag 2) last. At `detail = 0` the interior tail is omitted
(`ncomponents` is just the exterior count, links only reference sent
components), so component indices are identical at both detail levels.

The `connected_rooms` boolean in the generation config selects the newer
entry, kitchen and compact bungalow plans. New presets enable it. A saved
or shared versioned config without this field selects the original plans
so its door, wall and furnishing indices still match persistent edits.

Since gen_version 4 the top ceiling of each house block (kind 4) and its
gable roof (kind 15, roof material) come in consecutive sections of about
3.2 m (ceiling strips side by side across the joists, roof prisms along the
ridge with the full cross-section), each its own component with its own
state: a section whose walls are gone detaches (StructureUpdate state 2)
while the others stay up. Hip roofs (kind 22) are still one component.

ComponentKind: 0 foundation, 1 wall, 2 column, 3 beam, 4 floor_slab, 5 roof_panel
(sloped: sy = thickness, `yaw` + pitch from kind 15), 6 window_glass, 7 door,
8 partition, 9 stair, 10 furniture_generic, 11 bed, 12 table, 13 chair, 14 sofa,
15 roof_pitched (triangular prism along local X), 16 cabinet, 17 fixture
(kitchen/bath), 18 chimney, 19 fence, 20 window_frame, 21 elevator_car, 22 roof_hip.

Shape conventions (box = the component's oriented box):
- 15 roof_pitched: isosceles triangle in local YZ (base = full `sz` at the
  bottom, apex at the top centre, height `sy`) extruded along local X (`sx`).
  Used for gable roofs (roof material; a shell over the attic, `mass_kg` is
  the real roof mass) and for gable end walls (wall material, solid).
- 22 roof_hip: hipped roof in its box: ridge along local X of length
  `max(sx - sz, 0)` at height `sy`, all four slopes at the same pitch.
- 9 stair: straight flight filling its box, bottom step at local -X, rising toward +X.
  Mid-rises alternate flights on opposite sides of the hall. The incoming
  flight ends at the opening in each upper slab. The last slab is the flat
  roof. Steel floor slabs have a concrete finish. Exterior panels are 0.30 m
  thick and the bearing walls of the hall are 0.20 m thick.
- 20 window_frame: box = outer extents of the frame (render as a ring);
  the glass (6, flag 4) sits inside it.
- 3 beam: also precast lintels over openings in masonry walls.

Material: 0 concrete, 1 reinforced_concrete, 2 steel, 3 timber, 4 brick_masonry,
5 glass, 6 gypsum_board, 7 asphalt, 8 soil, 9 roof_shingle, 10 stone, 11 fabric,
12 ceramic, 13 plaster_painted, 14 vinyl_siding, 15 metal_sheet. Physical
properties (SI) for each are sent in `WorldInfo.info_json.materials`.

**4 VEGETATION**
```
u32 n
each: u16 species, u8 state (0 alive, 1 destroyed), u8 pad, f32 x,y,z (chunk-local), f32 yaw, f32 scale
```
Index in list is the stable per-chunk vegetation index (id = derive(seed, VEGETATION, cx, cz, index)).

- `species` indexes `WorldInfo.info_json.species`: `[{id, name, kind ("broadleaf"/"conifer"/"palm"/"shrub"/"grass"/"fern"/"reed"), layer ("tree"/"shrub"/"ground"), tree (bool: collidable trunk), temp_c[3], moisture[3], slope_max, riparian, abundance, height_m, crown_radius_m, trunk_radius_m, spacing_m, scale[2], scale_sigma}]`; geometry is at scale 1 (meters) and scales uniformly with `scale`. Only `tree` species need a collider (cylinder of `trunk_radius_m * scale`, height `height_m * scale`).
- `yaw` is radians about +Y (Godot `Basis(UP, yaw)`); `y` is the height of this frame's TERRAIN section, bilinearly interpolated at (x, z), so plants sit on the graded and edited surface of the LOD being sent (y may differ between LODs; x, z, yaw, scale never do).
- **Order and LOD**: all trees come first, then shrubs and ground plants ordered by an internal LOD rank. At LOD 1-3 the list is a **prefix of the LOD 0 list** (LOD 1 keeps ~30 % of ground plants and most shrubs, LOD 2 a few shrubs, LOD 3 trees only), so index i means the same plant at every LOD. Indices always refer to the LOD 0 list; `VegetationDestroyed.index` must be smaller than the LOD 0 count (the core rejects larger ones), and a destroyed plant is sent with state 1 at every LOD.

**5 PROPS** - free physical objects (generated or player-placed), current authoritative pose
```
u32 n
each: u64 id, u16 kind, u16 flags (1 moved_from_origin, 2 player_placed), f64 x,y,z, f32 qx,qy,qz,qw
```

**6 STREETLIGHTS / POINT FEATURES**
```
u32 n
each: u16 kind (0 streetlight, 1 utility_pole, 2 hydrant, 3 mailbox, 4 sign, 5 sedan, 6 hatchback, 7 crossover), f32 x,y,z (chunk-local), f32 yaw
```

Kinds 5–7 are fixed parked vehicles. The position is the centre of the
vehicle footprint at road height. Local +Z points forward after rotation
about +Y by yaw in radians. The entire footprint fits in the owning chunk
so a renderer can align the wheels to TERRAIN. These are generated point
features without prop IDs or saved motion. The settlement summary's
`features` array now has eight counts indexed by kind. Fixed parking
can appear in older worlds independently of household traffic.

**7 DEBRIS** - exact resting poses of detached components (state 2) that Godot reported with `DebrisSettled`; sent with the chunk owning the building (the building's origin chunk), whenever BUILDINGS is sent
```
u32 n
each: u64 building, u32 component, f64 x,y,z (world position of the component centre), f32 qx,qy,qz,qw (world rotation)
```
The BUILDINGS record of such a component also carries the pose, approximated
in its building-local `px,py,pz` / `yaw` (rotation about Y only); clients that
render tumbled debris should use this section. A detached component with
neither a DEBRIS nor a MOVING entry has not started to fall: it is at its
original pose and the client lets it fall from there.

**9 MOVING** (version 2) - detached components in flight at the client's last report (DebrisMoving); sent with the chunk owning the building, whenever BUILDINGS is sent (BUILDINGS without MOVING: none in flight)
```
u32 n
each: u64 building, u32 component, f64 x,y,z (world position of the centre), f32 qx,qy,qz,qw (world rotation),
      f32 vx,vy,vz (linear velocity, m/s), f32 wx,wy,wz (angular velocity, rad/s), u8 flags (bit 0 quiet)
```
The client simulates such a component from this pose with this velocity
(never from where it was built); its BUILDINGS record carries the pose like
DEBRIS. Jolt is not deterministic across a reload, so the continued motion is
plausible, not frame-identical. `quiet`: the piece's contacts must not damage
buildings (the repair of an older save, see Persistence); a client keeps the
flag when it reports the piece again.

**8 WATER** - water surfaces (sea, lakes, rivers) on the TERRAIN sample grid; sent with every TERRAIN section of a complete chunk
```
u16 n              // 0 = no water surface anywhere in this chunk (arrays empty); otherwise = TERRAIN n
f32 level[n*n]     // row-major, z outer, x inner; world Y of the water surface, NaN = no water body here
u8  kind[n*n]      // 0 none (level NaN), 1 sea (level 0), 2 lake, 3 river
```
Water is present at a sample where `level` > TERRAIN `heights` there. A level is also given in a band around each
water body where it lies below the ground, so a surface built from the samples reaches under the banks and the
terrain hides the rest. Clients draw a cell whose four corners all have a level and clip it against the terrain;
swimming = the player is below the level interpolated bilinearly at their (x, z). Levels and kinds depend only on
world position (generated world: neither terrain edits nor the settlement change them, so terrain-edit updates do
not resend WATER), so edge samples are bit-identical to the neighbour's at equal LOD, like TERRAIN. Lakes are flat
inside (the lake's spill level). A river surface follows its valley downstream; at the centre line it lies 60 % of
the carved channel depth above the bed. Where two bodies overlap (a river mouth), the highest surface wins. The
TERRAIN `water_level` keeps its meaning (sea or the highest lake in the chunk; rivers are not included); the aux wet
bit is set where the ground lies less than 0.15 m above `level` or in a stream bed. Sea at level 0 covers ground below sea level connected to the open sea; enclosed basins
narrower than 512 m fill to their spill level like other depressions (gen_version 3). Older clients skip tag 8 by
its length.

## Delivery order

The core handles client frames strictly in arrival order, one at a time, on
both transports. Replies normally take the control lane and may overtake
queued bulk frames (ChunkData, ChunkDrop, and StructuralUpdates fenced behind
older frames of their chunk). Since version 2, **SaveResult** (reply and
autosave push), **SaveRequest** and **Bye** are barriers: the core delivers them only after
every frame it queued before them. A client may rely on this:

- the save covers every frame the client sent before the Save (or the Save
  answering a SaveRequest, or Shutdown): events, including the in-flight
  report sent right before it;
- when SaveResult / Bye arrives, the client has received every
  StructuralUpdate caused by the frames it sent before the request, so its
  component states are those of the save (as long as it sent nothing that
  changes them after the request);
- no frame after a SaveResult carries building state older than the save
  (re-issued chunks are generated after the change).

Not guaranteed: ChunkData re-issued for those changes is generated
asynchronously and may follow the SaveResult (it carries the same states);
frames queued after the request (e.g. a StructuralUpdate caused by a later
event, an EnvState push) may still arrive before it; ChunkData / ChunkDrop
queued at Shutdown may be discarded (the core stops streaming), but
StructuralUpdates never are.

## Persistence

`OpenWorld` with a non-empty `save_dir` honours `config.persistence`:
0 disabled (nothing is ever written; the directory is not even created; Save
replies an error), 1 seed only (config, sim time, viewer and environment state
are committed; world changes last for the session only), 2 persistent (sparse
per-chunk deltas against the generated world), 3 historical (2 plus a
timestamped log of every applied event and named snapshots: `Save` kind 2 with
a name; kind 2 is rejected below level 3).

Population state version 1 records `mixed_use`. A stored population record
without that flag keeps the residential census and any displaced households.
It has no local clinics or household traffic. If the entire population record
is absent, the core enables mixed use as it does for a new world. This choice
is independent of `connected_rooms`.

Generation version 4 predates `connected_rooms`. Avoid opening a connected
layout with a core that ignores this field. It can apply saved damage and
door states to different components even though the version matches.

Loading a world created by another `gen_version`: the core migrates it through
its registered generation steps when every step since that version is
compatible (WorldInfo `info_json.migrated`: `{from, to, regenerated, changes}`,
committed at once). If a step is incompatible (the older generator's content,
which the deltas refer to, cannot be reproduced) and the save holds deltas, the
load fails, the save is left untouched and WorldInfo carries `ok = 0`, an
explanatory `error` and `info_json` = `{"legacy_generation": {gen_version,
core_gen_version, status: "pinned_legacy_generation_unavailable", reason}}`. A
step may be incompatible for some delta layers only: steps 1 -> 2 and 2 -> 3
are incompatible for building, prop and vegetation deltas (they refer to the
old plan) but not for terrain edits, so a save holding only terrain edits (or
nothing) is regenerated by the current generator with its edits kept
(`regenerated`: true; the stored viewer and population state are dropped).
Step 3 -> 4 (ceiling and roof sections) is compatible: building component
indices are remapped on load (each section takes the stored state of the
ceiling or roof it was cut from; a settled DEBRIS pose of a sectioned
ceiling or roof is dropped, so its sections, detached without a pose, are
dropped in place without damage by the repair of pre-version-2 records
described below; every other component keeps its state at its shifted index)
and the result is committed at once. Clients that keep their own per-component
records of a save must not reuse them across a `migrated` load. A save
newer than the core fails with status `"newer_than_core"`. The core commits on Save, on
autosave (real-time interval, default 2 min, only with unsaved changes), before
answering Shutdown and when the connection closes.

Debris in flight (version 2): detached components that are still moving
exist only in the client's physics, so every commit needs the client's
report (DebrisMoving) first. Save, SnapshotOp clone and Shutdown are sent by
the client, which reports right before them. The autosave is the core's: when
it is due and some detached component has no settled pose (debris that may be
moving), a persistent or historical world does not commit blind; the core
pushes SaveRequest once and the client answers with its report followed by
Save (kind 1, `req` 0), which commits and is answered with SaveResult `req` 0
like an autosave. A client that does not answer within the grace period
(10 s of Tick time; `sim.Options.AutosaveGrace`) gets the autosave without
the report (Stats `autosave_unanswered`; `save_requests` counts requests):
moving pieces keep their last reported state, or none. A commit when the
connection closes without Shutdown (client crash) has no report either.
Without debris in flight the autosave commits at once as before.

Saves written before version 2 (settlement delta format 1 or 2) hold moving
pieces as detached without a pose. On load every such piece (detached,
neither settled nor in flight) gets an in-flight record at its built pose
with zero velocity and the `quiet` flag: the client drops it in place and its
contacts do not damage buildings, so the reloaded building keeps the saved
component states instead of replaying the collapse (WorldInfo `info_json`
`debris_repaired`: the number of such pieces; the record is written in the
current format at the next commit that touches the chunk). In current saves
(format 3) a detached piece with neither record never moved and falls from
its built pose with normal damage. `Reset` deletes the stored
deltas of the reset chunks (world: all; seed, config and sim time stay).
`SnapshotOp`: list -> `{"snapshots":[{name,seq}]}`, restore -> the open world is
reloaded in place from the snapshot and every chunk around the viewer is
re-sent, clone `name_or_dir` = a new directory -> committed state copied there
(pending changes are committed first).

## Diagnostics range

Message types 0xF0..0xFF are reserved for diagnostics (transport benchmarks
and proofs). Both shipped transports answer the proof set (0xF0 Echo -> 0xF1,
0xF2 Generate -> 0xF3 Blob pushes, 0xF4 Stress -> 0xF5; `core/cabi/proofengine`).
Production clients never send them; peers without a handler ignore them like
any unknown type.

## Versioning

`proto_version` = 2. A core receiving a different major version replies
HelloAck with its own version and ignores everything else; the client must
show an error. Section tags and event kinds may be added without bumping.

Version 2 (in-flight debris): event 10 DebrisMoving, section 9 MOVING, push
0x93 SaveRequest, SaveResult and Bye as barriers (Delivery order). The
version was bumped because a version 2 client must be able to rely on the
barrier and on a core that answers DebrisMoving and asks before autosaving;
saves are migrated on load (Persistence), not rejected.
