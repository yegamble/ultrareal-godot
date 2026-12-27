class_name BuildingSystem
extends Node3D
## BUILDINGS (+ DEBRIS) sections: renders components in batches and gives
## intact ones static collision; turns components into rigid bodies when they
## detach; turns tool hits and hard contacts into ComponentDamaged /
## ComponentDestroyed events.
##
## Rendering: per chunk, one MultiMesh per (render material, shape variant,
## interior) group with unit meshes scaled per instance (BuildingShapes; the
## building shader keeps patterns metric through the instance scale). Doors,
## furniture and fixtures use detailed unit meshes (DetailMeshes); doors add
## handles and a casing, window frames a profiled frame, sash, sill and
## window board, pitched roofs fascia / barge boards (extra box instances of
## the same component). Glass uses the glass material without shadows;
## interiors (detail 1 only) get a short visibility range. Instance buffers are
## computed on WorkerThreadPool from immutable snapshots; the main thread only
## creates RIDs, within [member budget_ms].
## Per-instance custom data (every group, see building.gdshader): x = damage
## (from health / state 1), y = window light on glass or facade_finish,
## z = interior (1), floor / ceiling slab ([constant CUSTOM_SLAB]), or
## negative for a coordinated facade finish and panel offset ([method facade_z]).
## w = window treatment on glass, otherwise 1 + [method weather_offset].
## Collision (chunks with lod <= [member collision_max_lod]): one static
## PhysicsServer body per chunk holding a shape per intact component (boxes and
## convex hulls, shared by size), so a raycast hit (body RID + shape index)
## maps back to (building, component).
## Single components react immediately (MultiMesh instance hidden, shape
## disabled) and the chunk is rebuilt in the background.

const STATE_INTACT: int = 0
const STATE_DAMAGED: int = 1
const STATE_DETACHED: int = 2
const STATE_REMOVED: int = 3
const GLASS: int = 5
const DOOR_OPEN_ANGLE: float = PI * 0.5
const INTERIOR_BIT: int = 1 << 20
const FLOATS_PER_INSTANCE: int = 16   # 3x4 transform + custom vec4
## Damage shown for state 1 (damaged / highly utilised) even at full health.
const STATE1_DAMAGE: float = 0.35
## Custom data z of floor / ceiling slabs (interior components: 1, others 0).
const CUSTOM_SLAB: float = 0.5
const STOREY_H: float = 2.85
const GROUND_FLOOR: float = 0.15
## Exterior wall thickness by facade (BUILDINGS style low byte: timber, brick, stone).
const WALL_T: PackedFloat32Array = [0.2, 0.3, 0.45]
const ARCH_MIDRISE: int = 8
const PARTITION_T: float = 0.1

## A component broke near the viewer (destroyed, detached or shattered glass):
## centre, material, the impulse that did it (0 for core-driven failures), mass.
signal component_broken(pos: Vector3, material_id: int, impulse_ns: float, mass_kg: float)
## A hit (tool or contact) damaged an intact component.
signal component_hit(pos: Vector3, material_id: int, impulse_ns: float)

var world: SimWorld
var debris: DebrisSystem
var origin: Vector3 = Vector3.ZERO
var collision_max_lod: int = 1
var collision_layer: int = 1
var interior_range: float = 70.0
var exterior_range: float = 2500.0
var budget_ms: float = 2.0
var max_jobs: int = 2
## Rebuild the affected chunks through the normal bounded worker path
## when a quality change moves the silhouette and fine detail limits.
var small_details: bool = true:
	set(enabled):
		if enabled == small_details:
			return
		small_details = enabled
		for c: BChunk in _chunks.values():
			if c.detail > 0 or c.lod == 1:
				c.dirty = true
## Smallest damage worth reporting from a contact.
var min_report_damage: float = 0.02
## World fidelity (destruction.debris_bodies): false = detached components
## vanish (reported destroyed) instead of becoming rigid bodies.
var debris_bodies: bool = true
## World fidelity (destruction.damaged_visuals): false = damage is not drawn.
var damaged_visuals: bool = true

# A short-lived opening for a walking occupant. Its frame is relative to
# the chunk, so origin shifts need no changes to the hinge or animation.
class Passage:
	var bi: int
	var comp: int
	var key: String
	var chunk: Vector2i
	var threshold: Vector3
	var normal: Vector3
	var hold: float
	var fraction: float

class BChunk:
	var passages: Array[Passage] = []
	var key: Vector2i
	var lod: int = 0
	var detail: int = 0
	var buildings: Array[SimBuilding] = []
	var debris_pose: Dictionary = {}     # "bid:comp" -> Transform3D relative to the chunk corner
	## Detached components in flight at the last report (MOVING): "bid:comp" ->
	## [Transform3D relative to the chunk corner, linear velocity, angular
	## velocity, flags]. A body spawned for one starts from there.
	var inflight: Dictionary = {}
	var rids: Array[RID] = []            # instances and multimeshes to free
	var instances: Array[RID] = []
	var groups: Array[RID] = []          # multimesh per group index
	var group_keys: PackedInt32Array = PackedInt32Array()
	var group_data: Array[GroupData] = []   # CPU copies of the instance buffers (custom data kept in sync)
	var slots: Dictionary = {}           # ckey -> PackedInt32Array (group << 20 | instance)
	var body: RID
	var shape_owner: PackedInt32Array = PackedInt32Array()   # shape index -> ckey
	var shape_of: Dictionary = {}        # ckey -> shape index
	var disabled: Dictionary = {}        # ckey -> true (shape disabled)
	var hidden: Dictionary = {}          # ckey -> true (instances zeroed)
	var dirty_groups: Dictionary = {}    # group index -> true: CPU copy changed, upload pending
	var task: int = -1
	var job: BuildJob
	var dirty: bool = true
	var built: bool = false

class BuildJob:
	# input (immutable snapshots)
	var cx: int
	var cz: int
	var buildings: Array[SimBuilding] = []
	var states: Array[PackedByteArray] = []
	var roles: PackedStringArray = []
	var exclude: Dictionary = {}
	var debris_pose: Dictionary = {}
	var inflight_pose: Dictionary = {}   # "bid:comp" -> Transform3D (in flight, not yet a body)
	var open_doors: Dictionary = {}
	var lit: Dictionary = {}             # "bid:comp" -> window light 0..1
	var damage_shown: bool = true
	var want_collision: bool = false
	var near_detail: bool = true
	var small_details: bool = false
	var architecture: bool = false
	# output
	var group_keys: PackedInt32Array = PackedInt32Array()
	var groups: Array[GroupData] = []
	var col_shape: PackedInt32Array = PackedInt32Array()
	var col_size: PackedVector3Array = PackedVector3Array()
	var col_xform: Array[Transform3D] = []
	var col_owner: PackedInt32Array = PackedInt32Array()
	var instance_count: int = 0

class GroupData:
	var buf: PackedFloat32Array = PackedFloat32Array()
	var keys: PackedInt32Array = PackedInt32Array()

var _chunks: Dictionary = {}          # Vector2i -> BChunk
# Jobs own immutable snapshots. A dropped chunk can go away immediately
# while its worker finishes, still counting against the same job limit.
var _retired_tasks: Array[int] = []
var _dirty_chunks: Dictionary = {}    # Vector2i -> true: chunks with groups to upload
var _upload_hooked: bool = false
## Group buffers uploaded after single-instance changes (see [method upload_instances]).
var stat_group_uploads: int = 0
var _bld_chunk: Dictionary = {}       # building id -> Vector2i
var _body_chunk: Dictionary = {}      # body RID -> Vector2i
var _crossing: Dictionary[String, Passage] = {}
var _passage_timer: float = 0.0
var _open_doors: Dictionary = {}      # "bid:comp" -> true
## Detached components waiting to become rigid bodies ("bid:comp" -> impulse),
## in arrival order: a StructuralUpdate can detach hundreds of components at
## once; they turn into bodies within a per-frame time budget and only while
## the debris cap has room, and stay drawn and solid as they were until then.
var _detach_wait: Dictionary = {}
var _spawn_frame: int = -1
var _spawn_us: int = 0
## Main-thread time per frame for turning detached components into bodies.
var spawn_budget_ms: float = 2.0
var stat_detach_waited: int = 0
var stat_fragments_skipped: int = 0
var _locally_destroyed: Dictionary = {}  # "bid:comp" -> true (fragments already spawned)
var _box_shapes: Dictionary = {}      # Vector3i (mm) -> RID
var _hull_shapes: Dictionary = {}     # "shape:sx:sy:sz" (cm) -> RID
var _lit: Dictionary = {}             # "bid:comp" -> window light 0..1 (glass of occupied buildings)
var _lit_comps: Dictionary = {}       # building id -> PackedInt32Array of lit glass components
var _occupancy: Dictionary = {}       # building id -> Array of {storey, room, awake}
## Daylight used for [method lit_window_count] / [method night_level];
## < 0 reads the environment's ur_daylight (tests set it).
var daylight_override: float = -1.0
## Real room lights behind the nearest lit windows (pool size, range m).
var room_light_pool: int = 6
var room_light_range: float = 45.0
var _room_lights: Array[OmniLight3D] = []
var _t_room_lights: int = 0
var stat_instances: int = 0
var stat_shapes: int = 0
var stat_builds: int = 0
var stat_last_commit_ms: float = 0.0
var stat_events_damaged: int = 0
var stat_events_destroyed: int = 0
var stat_events_door: int = 0
## Debris bodies spawned from an in-flight record (MOVING) instead of the built pose.
var stat_resumed: int = 0


static func ckey(bidx: int, comp: int) -> int:
	return (bidx << 16) | comp


static func dkey(building: int, comp: int) -> String:
	return "%d:%d" % [building, comp]


func _exit_tree() -> void:
	_collect_retired(true)
	if RenderingServer.frame_pre_draw.is_connected(upload_instances):
		RenderingServer.frame_pre_draw.disconnect(upload_instances)
	_upload_hooked = false
	for k: Vector2i in _chunks.keys():
		var c: BChunk = _chunks[k]
		if c.task >= 0:
			WorkerThreadPool.wait_for_task_completion(c.task)
			c.task = -1
		_free_render(c)
		_free_body(c)
	_chunks.clear()
	for k: Vector3i in _box_shapes:
		PhysicsServer3D.free_rid(_box_shapes[k])
	for k: String in _hull_shapes:
		PhysicsServer3D.free_rid(_hull_shapes[k])
	_box_shapes.clear()
	_hull_shapes.clear()


# --- data in ---------------------------------------------------------------------------

func set_chunk(ch: SimChunkData) -> void:
	if not ThreadGuard.main("BuildingSystem.set_chunk"):
		return
	var key: Vector2i = ch.key()
	var c: BChunk = _chunks.get(key)
	if c == null:
		c = BChunk.new()
		c.key = key
		_chunks[key] = c
	c.lod = ch.lod
	c.detail = ch.detail
	if ch.has_buildings:
		for b: SimBuilding in c.buildings:
			if _bld_chunk.get(b.id) == key:
				_bld_chunk.erase(b.id)
		_forget_passages(c)
		c.buildings = ch.buildings
		for b: SimBuilding in c.buildings:
			_bld_chunk[b.id] = key
		c.debris_pose.clear()
		c.inflight.clear()   # MOVING belongs to BUILDINGS like DEBRIS
	if ch.has_debris:
		c.debris_pose.clear()
		var corner := Vector3(key.x * 64.0, 0.0, key.y * 64.0)
		for i: int in ch.debris_building.size():
			var q := Quaternion(ch.debris_rot[i * 4], ch.debris_rot[i * 4 + 1], ch.debris_rot[i * 4 + 2], ch.debris_rot[i * 4 + 3]).normalized()
			var p := Vector3(float(ch.debris_pos[i * 3] - corner.x), float(ch.debris_pos[i * 3 + 1]), float(ch.debris_pos[i * 3 + 2] - corner.z))
			c.debris_pose[dkey(ch.debris_building[i], ch.debris_component[i])] = Transform3D(Basis(q), p)
	if ch.has_moving:
		c.inflight.clear()
		var corner := Vector3(key.x * 64.0, 0.0, key.y * 64.0)
		for i: int in ch.moving_building.size():
			var q := Quaternion(ch.moving_rot[i * 4], ch.moving_rot[i * 4 + 1], ch.moving_rot[i * 4 + 2], ch.moving_rot[i * 4 + 3]).normalized()
			var p := Vector3(float(ch.moving_pos[i * 3] - corner.x), float(ch.moving_pos[i * 3 + 1]), float(ch.moving_pos[i * 3 + 2] - corner.z))
			c.inflight[dkey(ch.moving_building[i], ch.moving_component[i])] = [Transform3D(Basis(q), p), ch.moving_lin[i], ch.moving_ang[i], int(ch.moving_flags[i])]
	_reconcile_debris(c)
	if ch.has_buildings:
		# The core's persisted door state (component flag 8) is authoritative.
		for bi: int in c.buildings.size():
			var b: SimBuilding = c.buildings[bi]
			for i: int in b.count():
				if b.kind(i) == SimBuilding.KIND_DOOR:
					var size: Vector3 = b.size(i)
					if c.lod <= collision_max_lod and maxf(size.x, size.z) <= 1.35:
						var frame := Transform3D(b.basis(), Vector3(b.ox - key.x * 64.0, b.oy, b.oz - key.y * 64.0)) * b.local_frame(i)
						var door := Passage.new()
						door.chunk = key
						door.bi = bi
						door.comp = i
						door.key = dkey(b.id, i)
						door.threshold = frame.origin - Vector3.UP * (size.y * 0.5)
						door.normal = frame.basis.z if size.x >= size.z else frame.basis.x
						c.passages.append(door)
					if (b.cflags(i) & SimBuilding.FLAG_DOOR_OPEN) != 0:
						_open_doors[dkey(b.id, i)] = true
					else:
						_open_doors.erase(dkey(b.id, i))
		for b: SimBuilding in c.buildings:
			if _occupancy.has(b.id) or _lit_comps.has(b.id):
				_update_lit(b.id)
	c.dirty = true


## Bodies the authoritative data no longer calls detached go away (reset,
## snapshot restore, reload).
func _reconcile_debris(c: BChunk) -> void:
	# A component this client destroyed (reported ComponentDestroyed) stays
	# destroyed when chunk data generated before the core applied the report
	# still says detached: the core always accepts 2 -> 3 and echoes it.
	for b: SimBuilding in c.buildings:
		for i: int in b.count():
			if b.states[i] == STATE_DETACHED and _locally_destroyed.has(dkey(b.id, i)):
				b.states[i] = STATE_REMOVED
	if debris == null:
		return
	for b: SimBuilding in c.buildings:
		for i: int in b.count():
			if b.states[i] != STATE_DETACHED and debris.has_debris(b.id, i):
				debris.release_component(b.id, i)
			if b.states[i] < STATE_DETACHED:
				_locally_destroyed.erase(dkey(b.id, i))


func drop_chunk(key: Vector2i) -> void:
	var c: BChunk = _chunks.get(key)
	if c == null:
		return
	if c.task >= 0:
		if FrameProbe.enabled and not WorkerThreadPool.is_task_completed(c.task):
			FrameProbe.count(&"building_dropped_busy")
		_retired_tasks.append(c.task)
		c.task = -1
	for b: SimBuilding in c.buildings:
		if debris != null:
			debris.release_building(b.id)
		if _bld_chunk.get(b.id) == key:
			_bld_chunk.erase(b.id)
	_forget_passages(c)
	_free_render(c)
	_free_body(c)
	_chunks.erase(key)


func clear() -> void:
	for k: Vector2i in _chunks.keys():
		drop_chunk(k)


func has_chunk(key: Vector2i) -> bool:
	return _chunks.has(key)


func chunk_count() -> int:
	return _chunks.size()


func building_count() -> int:
	return _bld_chunk.size()


func pending_count() -> int:
	var n: int = _retired_tasks.size()
	for k: Vector2i in _chunks:
		var c: BChunk = _chunks[k]
		if c.dirty or c.task >= 0:
			n += 1
	return n


## Key of the chunk that holds building [param id], null if not applied.
func chunk_key_of(id: int) -> Variant:
	return _bld_chunk.get(id)


func get_building(id: int) -> SimBuilding:
	var key: Variant = _bld_chunk.get(id)
	if key == null:
		return null
	for b: SimBuilding in (_chunks[key] as BChunk).buildings:
		if b.id == id:
			return b
	return null


func buildings() -> Array[SimBuilding]:
	var out: Array[SimBuilding] = []
	for k: Vector2i in _chunks:
		out.append_array((_chunks[k] as BChunk).buildings)
	return out


func set_origin(o: Vector3) -> void:
	origin = o
	for k: Vector2i in _chunks:
		_place(_chunks[k])


# --- frame work ----------------------------------------------------------------------

func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"building_system.proc", t0)


func _process_body(delta: float) -> void:
	var start := FrameProbe.begin()
	upload_instances()   # normally done before drawing; this catches frames that were not drawn
	var uploaded := FrameProbe.begin()
	_spawn_waiting()
	var spawned := FrameProbe.begin()
	pump(budget_ms)
	var pumped := FrameProbe.begin()
	_animate_passages(delta)
	var animated := FrameProbe.begin()
	var now: int = Time.get_ticks_msec()
	if now - _t_room_lights > 300:
		_t_room_lights = now
		_update_room_lights()
	if start > 0:
		# Nested in building_system.proc. Keep probes out of the pump budget.
		var finished := Time.get_ticks_usec()
		FrameProbe.count(&"building_upload_us", uploaded - start)
		FrameProbe.count(&"building_spawn_us", spawned - uploaded)
		FrameProbe.count(&"building_pump_us", pumped - spawned)
		FrameProbe.count(&"building_passages_us", animated - pumped)
		FrameProbe.count(&"building_lights_us", finished - animated)


## A few real lights in the rooms behind the nearest lit windows at night,
## so their interiors (and the ground in front) are lit, not only the glass.
func _update_room_lights() -> void:
	var night: float = night_level()
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if night < 0.05 or cam == null or _lit_comps.is_empty():
		for l: OmniLight3D in _room_lights:
			l.visible = false
		return
	var eye: Vector3 = cam.global_position
	var cands: Array = []   # [distance, position, light]
	for bid: int in _lit_comps:
		var key: Variant = _bld_chunk.get(bid)
		if key == null:
			continue
		var c: BChunk = _chunks[key]
		var b: SimBuilding = get_building(bid)
		if b == null:
			continue
		var bo: Vector3 = b.to_relative(Vector3.ZERO, origin.x, origin.y, origin.z)
		if bo.distance_to(eye) > room_light_range + 15.0:
			continue
		for i: int in (_lit_comps[bid] as PackedInt32Array):
			var p: Vector3 = b.pos(i)
			var inward: Vector3 = -Vector3(p.x, 0.0, p.z).normalized()
			var wp: Vector3 = b.to_relative(p + inward * 1.4 + Vector3(0, 0.5, 0), origin.x, origin.y, origin.z)
			var d: float = wp.distance_to(eye)
			if d < room_light_range:
				cands.append([d, wp, float(_lit.get(dkey(bid, i), 0.0))])
	cands.sort_custom(func(a: Array, bb: Array) -> bool: return a[0] < bb[0])
	while _room_lights.size() < mini(cands.size(), room_light_pool):
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.74, 0.46)
		l.omni_range = 5.0
		# Shadowed, or the light leaks through the walls onto the lawn. Cube
		# shadows with a small bias: dual-paraboloid shadows with the default
		# bias (0.2) let the thin walls (0.1-0.25 m) and the wall/slab joint
		# pass light, a bright patch on the lawn wider than the window.
		l.shadow_enabled = true
		l.omni_shadow_mode = OmniLight3D.SHADOW_CUBE
		l.shadow_bias = 0.03
		l.shadow_normal_bias = 0.4
		l.light_specular = 0.2
		add_child(l)
		_room_lights.append(l)
	for k: int in _room_lights.size():
		var l: OmniLight3D = _room_lights[k]
		l.visible = k < cands.size()
		if l.visible:
			l.global_position = cands[k][1]
			l.light_energy = 1.2 * float(cands[k][2]) * night


# Never publish an obsolete result, even if the same key has reloaded.
# Only teardown and explicit synchronous flushes may wait on unfinished work.
func _collect_retired(block: bool) -> void:
	var i: int = _retired_tasks.size()
	while i > 0:
		i -= 1
		var task: int = _retired_tasks[i]
		if block or WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			_retired_tasks.remove_at(i)


func pump(ms: float) -> void:
	var t0: int = Time.get_ticks_usec()
	_collect_retired(false)
	var running: int = _retired_tasks.size()
	for k: Vector2i in _chunks:
		var c: BChunk = _chunks[k]
		if c.task >= 0:
			if WorkerThreadPool.is_task_completed(c.task):
				WorkerThreadPool.wait_for_task_completion(c.task)
				c.task = -1
				_commit(c)
				if float(Time.get_ticks_usec() - t0) * 0.001 > ms:
					break
			else:
				running += 1
	if float(Time.get_ticks_usec() - t0) * 0.001 > ms:
		stat_last_commit_ms = float(Time.get_ticks_usec() - t0) * 0.001
		return
	var todo: Array = []
	for k: Vector2i in _chunks:
		var c: BChunk = _chunks[k]
		if c.dirty and c.task < 0:
			todo.append(c)
	if not todo.is_empty() and running < max_jobs:
		var vp: Vector3 = _viewer_world_chunk()
		todo.sort_custom(func(a: BChunk, b: BChunk) -> bool:
			return Vector2(a.key.x - vp.x, a.key.y - vp.z).length_squared() < Vector2(b.key.x - vp.x, b.key.y - vp.z).length_squared())
		for c: BChunk in todo:
			if running >= max_jobs:
				break
			_start(c)
			running += 1
	stat_last_commit_ms = float(Time.get_ticks_usec() - t0) * 0.001


## Synchronously builds everything pending (tests, loading screen).
func flush() -> void:
	_collect_retired(true)
	for i: int in 100:
		var any: bool = false
		for k: Vector2i in _chunks:
			var c: BChunk = _chunks[k]
			if c.task >= 0:
				WorkerThreadPool.wait_for_task_completion(c.task)
				c.task = -1
				_commit(c)
				any = true
			if c.dirty:
				_start(c)
				WorkerThreadPool.wait_for_task_completion(c.task)
				c.task = -1
				_commit(c)
				any = true
		if not any:
			break
	upload_instances()


func _viewer_world_chunk() -> Vector3:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var p: Vector3 = (cam.global_position if cam != null else Vector3.ZERO) + origin
	return Vector3(p.x / 64.0, 0.0, p.z / 64.0)


func _start(c: BChunk) -> void:
	var j := BuildJob.new()
	j.cx = c.key.x
	j.cz = c.key.y
	for b: SimBuilding in c.buildings:
		j.buildings.append(b.snapshot())   # the live objects keep changing on this thread
		j.states.append(b.states.duplicate())
		j.roles.append(building_role(b.id))
		if debris != null:
			for i: int in b.count():
				if b.states[i] == STATE_DETACHED and debris.has_debris(b.id, i):
					j.exclude[dkey(b.id, i)] = true
	j.debris_pose = c.debris_pose.duplicate()
	for dk: String in c.inflight:
		j.inflight_pose[dk] = c.inflight[dk][0]
	j.open_doors = _open_doors.duplicate()
	j.lit = _lit.duplicate()
	j.damage_shown = damaged_visuals
	j.want_collision = c.lod <= collision_max_lod
	j.near_detail = c.detail > 0
	j.small_details = j.near_detail and small_details
	# Preserve silhouettes through the first 192 m on Laptop. Higher
	# settings carry the additions one LOD ring farther, out to 384 m.
	j.architecture = j.near_detail or c.lod == 0 or (small_details and c.lod == 1)
	c.job = j
	c.dirty = false
	c.task = ThreadGuard.task(BuildingSystem._build_job.bind(j), "building chunk")


## Worker: instance buffers and collision lists from immutable snapshots.
static func _build_job(j: BuildJob) -> void:
	var groups: Dictionary = {}   # group key -> index
	var corner_x: float = j.cx * 64.0
	var corner_z: float = j.cz * 64.0
	for bi: int in j.buildings.size():
		var b: SimBuilding = j.buildings[bi]
		var st: PackedByteArray = j.states[bi]
		var role: String = j.roles[bi] if bi < j.roles.size() else ""
		var finish: float = facade_finish(b.id, role)
		var glazing: float = BuildingFrontage.glazing(role)
		var bx := Transform3D(Basis(Vector3.UP, b.yaw), Vector3(float(b.ox - corner_x), float(b.oy), float(b.oz - corner_z)))
		var wall_t: float = exterior_wall_thickness(b.style)
		var midrise: bool = (b.style >> 8) == ARCH_MIDRISE
		var layout: int = _hash3(b.id, b.style >> 8, 0)
		var footprint: Vector3 = b.size(0) if midrise and b.count() > 0 and b.kind(0) == SimBuilding.KIND_FOUNDATION else Vector3.ZERO
		var design: BuildingArchitecture = BuildingArchitecture.plan(b, wall_t, role, j.near_detail) if j.architecture and not midrise else BuildingArchitecture.new()
		for i: int in b.count():
			var s: int = st[i]
			if s == STATE_REMOVED:
				continue
			var dk: String = dkey(b.id, i)
			var frame: Transform3D
			if s == STATE_DETACHED:
				if j.exclude.has(dk):
					continue
				if j.debris_pose.has(dk):
					frame = j.debris_pose[dk]
				elif b.material(i) == GLASS:
					continue   # shattered
				elif j.inflight_pose.has(dk):
					frame = j.inflight_pose[dk]   # in flight: where it was reported (falls on from there when simulated)
				else:
					frame = bx * b.local_frame(i)   # not settled yet: original pose (falls when simulated)
			else:
				frame = bx * b.local_frame(i)
			var kind: int = b.kind(i)
			var interior: bool = b.is_interior(i)
			var mat: int = MaterialLibrary.component_material_id(kind, b.material(i), interior)
			var size: Vector3 = b.size(i)
			if midrise and (kind == SimBuilding.KIND_WALL or kind == SimBuilding.KIND_BEAM) and is_equal_approx(minf(size.x, size.z), wall_t):
				mat = panel_finish(b.style, b.pos(i).y)
			var key: int = ckey(bi, i)
			var ibit: int = INTERIOR_BIT if interior else 0
			var glass := kind == SimBuilding.KIND_WINDOW_GLASS
			var look: float = float(j.lit.get(dk, 0.0)) if glass else (0.0 if interior else finish)
			var treatment: float = glazing if glass else 1.0 + weather_offset(b, i, kind)
			var custom := Color(component_damage(s, b.health(i)) if j.damage_shown else 0.0, look, facade_z(b, i, kind, interior, layout), treatment)
			if midrise and kind == SimBuilding.KIND_FLOOR_SLAB and s != STATE_DETACHED:
				var fittings := Color(custom.r, 0.0, 0.0, 2.0)
				if b.pos(i).y > b.floors * STOREY_H:
					for cap: Array in roof_edges(b.pos(i).x, size, frame):
						_append(j, groups, cap[0], cap[1], key, custom)
					for part: Array in roof_services(layout >> 6, b.pos(i).x, size, frame):
						_append(j, groups, part[0], part[1], key, fittings)
				elif footprint != Vector3.ZERO:
					var local: Vector3 = b.pos(i) - b.pos(0)
					var storey: int = roundi((b.pos(i).y + size.y * 0.5 - GROUND_FLOOR) / STOREY_H)
					for band: Array in string_course(layout >> 12, storey, b.floors, footprint, local, size, frame):
						_append(j, groups, band[0], band[1], key, fittings)
			if i == design.bay:
				for part: Array in BuildingArchitecture.bay_parts(frame, size, wall_t, design.roof_material):
					_append(j, groups, part[0], part[1], key, custom)
			elif design.bay >= 0 and i == design.bay + 1 and s < STATE_DETACHED:
				for pane: Transform3D in BuildingArchitecture.bay_panes(frame, b.size(design.bay), wall_t):
					_append(j, groups, GLASS * 1024, pane, key, custom)
			elif _has_parts(kind, mat) and not (s == STATE_DETACHED and kind == SimBuilding.KIND_DOOR):
				# Each opening gets one treatment. A fitted shutter, awning or
				# canopy supersedes the standard surround or porch hood.
				var shades := layout if s < STATE_DETACHED else 0
				if kind == SimBuilding.KIND_WINDOW_FRAME and not midrise and (design.shutters.has(i) or i in design.awnings or role == "abandoned"):
					shades = 0
				var hood := kind == SimBuilding.KIND_DOOR and role == "" and hash(b.id) % 3 == 0 and design.canopy < 0 and design.entry_clearance > 0.81
				var parts: Array = render_parts(b, i, frame, s != STATE_DETACHED and j.open_doors.has(dk), wall_t, shades, j.near_detail, 1.0, hood)
				if not interior and s < STATE_DETACHED and not (midrise and kind == SimBuilding.KIND_DOOR):
					BuildingFrontage.append(parts, b, i, frame, wall_t, role, j.small_details if kind == SimBuilding.KIND_WINDOW_FRAME else j.near_detail, design)
				for p: Array in parts:
					_append(j, groups, int(p[0]) + ibit, p[1], key, custom)
			else:
				var shape: int = BuildingShapes.render_shape(kind, size, b.material(i), b.mass(i))
				if interior and kind == SimBuilding.KIND_FIXTURE and s < STATE_DETACHED:
					shape = DetailMeshes.fixture_for(shape, role, b.pos(i).y)
				var f: Transform3D = frame
				var sz: Vector3 = size
				if kind == SimBuilding.KIND_WINDOW_GLASS or kind == SimBuilding.KIND_DOOR:
					var cf: Array = BuildingShapes.canonical(frame, size, _outward(b, i))
					f = cf[0]
					sz = cf[1]
				_append(j, groups, mat * 1024 + shape + ibit, f * Transform3D(Basis.from_scale(sz), Vector3.ZERO), key, custom)
				if i == design.border_base and s < STATE_DETACHED:
					_append(j, groups, BuildingFrontage.TRIM + design.border_shape, frame * design.border, key, custom)
				if interior and kind == SimBuilding.KIND_TABLE and j.small_details and s < STATE_DETACHED:
					var seed: int = hash([b.id, i])
					var setting: int = DetailMeshes.tabletop_for(size, role, seed)
					if setting >= 0:
						var dims: Vector3 = DetailMeshes.TABLETOP_SIZES[setting - DetailMeshes.WORKSTATION]
						var bias: float = (float(seed % 19) - 9.0) * 0.008
						var pose := Transform3D(Basis.from_scale(dims), Vector3(bias, (size.y + dims.y) * 0.5, 0))
						_append(j, groups, mat * 1024 + setting + ibit, frame * pose, key, custom)
			var collide: bool = j.want_collision and kind != SimBuilding.KIND_WINDOW_FRAME and (s != STATE_DETACHED or j.debris_pose.has(dk))
			if collide:
				var cframe: Transform3D = frame
				if kind == SimBuilding.KIND_DOOR and j.open_doors.has(dk) and s != STATE_DETACHED:
					cframe = door_open_frame(frame, size)
				j.col_shape.append(BuildingShapes.shape_for(kind, size))
				j.col_size.append(size)
				j.col_xform.append(cframe)
				j.col_owner.append(key)
	for gd: GroupData in j.groups:
		j.instance_count += gd.keys.size()


## WorldInfo uses decimal strings to keep the full integer ID in JSON.
## Old cores and worlds without a population have no special uses.
func building_role(id: int) -> String:
	var population: Variant = world.info.get("population") if world != null else null
	if population is Dictionary:
		var roles: Variant = population.get("building_roles")
		if roles is Dictionary:
			return str(roles.get(str(id), ""))
	return ""


## A stable paint/roof palette per property, independent of chunk, LOD and
## individual wall sections. The whole part is the maintenance category.
static func facade_finish(id: int, role: String) -> float:
	var category: int = 3 if role == "abandoned" else (2 if role == "vacant" else 1)
	return float(category) + float(hash(id) & 0xffff) / 65536.0


## Damage shown by the shaders for a component in state [param s] with
## [param health] (0 intact .. 1 destroyed).
static func component_damage(s: int, health: float) -> float:
	var d: float = clampf(1.0 - health, 0.0, 1.0)
	if s == STATE_DAMAGED:
		d = maxf(d, STATE1_DAMAGE)
	return d


static func _has_parts(kind: int, mat: int) -> bool:
	if kind == SimBuilding.KIND_DOOR or kind == SimBuilding.KIND_WINDOW_FRAME or kind == SimBuilding.KIND_CHIMNEY:
		return true
	return (kind == SimBuilding.KIND_ROOF_PITCHED or kind == SimBuilding.KIND_ROOF_HIP) and _is_roof_material(mat)


static func _is_roof_material(mat: int) -> bool:
	return mat == MaterialLibrary.ROOF_TILE or mat == MaterialLibrary.Mat.ROOF_SHINGLE or mat == MaterialLibrary.Mat.METAL_SHEET


## Building-local direction from the footprint centre toward a component
## (outside of windows: the side away from the building centre).
static func _outward(b: SimBuilding, i: int) -> Vector3:
	var p: Vector3 = b.pos(i)
	return Vector3(p.x, 0.0, p.z)


## Thickness at windows and exterior doors. In core/settle the mid-rise
## archetype has 300 mm precast panels regardless of the facade finish.
static func exterior_wall_thickness(style: int) -> float:
	if (style >> 8) == ARCH_MIDRISE:
		return 0.3
	return WALL_T[clampi(style & 0xFF, 0, WALL_T.size() - 1)]


## The weather skin wraps the lintels. Only the outside 300 mm panels
## receive this treatment. Inside bearing walls retain their concrete.
static func panel_finish(style: int, center_y: float) -> int:
	match style & 0xFF:
		0:
			return MaterialLibrary.Mat.BRICK_MASONRY if center_y < STOREY_H else MaterialLibrary.Mat.TIMBER
		1:
			return MaterialLibrary.Mat.STONE if center_y < STOREY_H else MaterialLibrary.Mat.BRICK_MASONRY
	return MaterialLibrary.Mat.STONE


## Projecting belt of precast stone at the podium, optionally repeated
## under the penthouse or up each floor. Match the actual perimeter so
## strips cut around the stair opening never receive any inside trim.
static func string_course(layout: int, storey: int, floors: int, footprint: Vector3, local: Vector3, size: Vector3, frame: Transform3D) -> Array:
	var out: Array = []
	if storey != 1 and (layout & 1) == 0 and (storey != floors - 1 or (layout & 2) == 0):
		return out
	var concrete: int = MaterialLibrary.Mat.REINFORCED_CONCRETE * 1024 + BuildingShapes.SHAPE_BOX
	var edge: int = (MaterialLibrary.PAINTED_TRIM if (layout & 4) == 0 else MaterialLibrary.Mat.STEEL) * 1024 + BuildingShapes.SHAPE_BOX
	var d: float = 0.24 if storey == 1 else 0.14
	var h: float = size.y * 0.64
	for side: float in [-1.0, 1.0]:
		if absf(side * local.z + (size.z - footprint.z) * 0.5) < 0.002:
			_part(out, concrete, frame, Vector3(0, -0.02, side * (size.z + d) * 0.5), Vector3(size.x, h, d))
			_part(out, edge, frame, Vector3(0, h * 0.5 + 0.01, side * (size.z + d + 0.05) * 0.5), Vector3(size.x, 0.06, d + 0.05))
		if absf(side * local.x + (size.x - footprint.x) * 0.5) < 0.002:
			# Side strips run the full depth. Close both projecting ends.
			_part(out, concrete, frame, Vector3(side * (size.x + d) * 0.5, -0.02, 0), Vector3(d, h, size.z + 2.0 * d))
			_part(out, edge, frame, Vector3(side * (size.x + d + 0.05) * 0.5, h * 0.5 + 0.01, 0), Vector3(d + 0.05, 0.06, size.z + 2.0 * (d + 0.05)))
	return out


## Three uninterrupted strips make up the final deck. Keep the coping
## attached to its own strip, with end returns on the outer strips only.
static func roof_edges(local_x: float, size: Vector3, frame: Transform3D) -> Array:
	var out: Array = []
	var concrete: int = MaterialLibrary.Mat.REINFORCED_CONCRETE * 1024 + BuildingShapes.SHAPE_BOX
	var flashing: int = MaterialLibrary.Mat.STEEL * 1024 + BuildingShapes.SHAPE_BOX
	for side: float in [-1.0, 1.0]:
		var z: float = side * (size.z - 0.18) * 0.5
		_part(out, concrete, frame, Vector3(0, size.y * 0.5 + 0.18, z), Vector3(size.x, 0.36, 0.18))
		_part(out, flashing, frame, Vector3(0, size.y * 0.5 + 0.385, z), Vector3(size.x, 0.05, 0.24))
	if absf(local_x) > 0.01:
		var x: float = signf(local_x) * (size.x - 0.18) * 0.5
		_part(out, concrete, frame, Vector3(x, size.y * 0.5 + 0.18, 0), Vector3(0.18, 0.36, size.z - 0.36))
		_part(out, flashing, frame, Vector3(x, size.y * 0.5 + 0.385, 0), Vector3(0.24, 0.05, size.z - 0.42))
	return out


## Each air handler sits on the central hall strip. Exhaust stacks occupy
## just one outer strip. No fitting bridges a breakable slab joint.
static func roof_services(layout: int, local_x: float, size: Vector3, frame: Transform3D) -> Array:
	var out: Array = []
	var concrete: int = MaterialLibrary.Mat.REINFORCED_CONCRETE * 1024 + BuildingShapes.SHAPE_BOX
	var steel: int = MaterialLibrary.Mat.STEEL * 1024 + BuildingShapes.SHAPE_BOX
	var enamel: int = MaterialLibrary.PAINTED_TRIM * 1024 + BuildingShapes.SHAPE_BOX
	var deck: Transform3D = frame.translated_local(Vector3.UP * size.y * 0.5)
	var offset_z: float = size.z * (0.21 if (layout & 1) == 0 else -0.21)
	if absf(local_x) <= 0.01:
		for n: int in 1 + ((layout >> 1) & 1):
			var unit: Transform3D = deck.translated_local(Vector3(0, 0, offset_z if n == 0 else -offset_z))
			_part(out, concrete, unit, Vector3(0, 0.075, 0), Vector3(2.1, 0.15, 1.54))
			_part(out, enamel, unit, Vector3(0, 0.61, 0), Vector3(1.96, 0.92, 1.4))
			_part(out, steel, unit, Vector3(0, 1.11, 0), Vector3(2.04, 0.08, 1.48))
			for side: float in [-1.0, 1.0]:
				_part(out, steel, unit, Vector3(-0.24, 0.62, side * 0.72), Vector3(1.18, 0.64, 0.04))
				for y: float in [0.51, 0.73]:
					_part(out, enamel, unit, Vector3(-0.24, y, side * 0.78), Vector3(1.18, 0.045, 0.08))
	elif (local_x < 0.0) == ((layout & 4) == 0):
		for n: int in 1 + ((layout >> 3) & 1):
			var stack: Transform3D = deck.translated_local(Vector3(n * 0.94 - 0.47, 0, -offset_z))
			var height: float = 1.1 + 0.22 * ((layout >> 4) & 3)
			_part(out, concrete, stack, Vector3(0, 0.1, 0), Vector3(0.68, 0.2, 0.68))
			_part(out, steel, stack, Vector3(0, 0.2 + height * 0.5, 0), Vector3(0.42, height, 0.42))
			_part(out, enamel, stack, Vector3(0, 0.25 + height, 0), Vector3(0.64, 0.1, 0.64))
	return out


## Gen 4 splits one roof along its ridge into consecutive prisms. Only
## exposed gable ends carry verge trim. Test in the roof's own frame, as
## consecutive IDs run in opposite directions on an east/west vs north/south
## ridge. Adjacent roofs at a different height or pitch keep their end boards.
static func roof_ends(b: SimBuilding, i: int) -> int:
	var mask: int = 3
	var size: Vector3 = b.size(i)
	var frame: Transform3D = b.local_frame(i)
	for other: int in [i - 1, i + 1]:
		if other < 0 or other >= b.count() or b.kind(other) != SimBuilding.KIND_ROOF_PITCHED or b.material(other) != b.material(i):
			continue
		var s: Vector3 = b.size(other)
		var delta: Vector3 = frame.basis.transposed() * (b.pos(other) - frame.origin)
		if absf(b.cyaw(i) - b.cyaw(other)) > 0.001 or absf(s.y - size.y) > 0.001 or absf(s.z - size.z) > 0.001:
			continue
		if absf(delta.y) < 0.001 and absf(delta.z) < 0.001 and absf(absf(delta.x) - (size.x + s.x) * 0.5) < 0.001:
			mask &= 2 if delta.x < 0.0 else 1
	return mask


## Render instances of a multi-part component: [[group key without the
## interior bit, Transform3D (scaled)], ...] in a fixed order (slot order;
## [method toggle_door] relies on it).
static func render_parts(b: SimBuilding, i: int, frame: Transform3D, open: bool, wall_t: float, shade_layout: int = 0, near_detail: bool = true, swing: float = 1.0, porch_hood: bool = true) -> Array:
	var kind: int = b.kind(i)
	var size: Vector3 = b.size(i)
	var interior: bool = b.is_interior(i)
	var out: Array = []
	var trim: int = MaterialLibrary.PAINTED_TRIM * 1024 + BuildingShapes.SHAPE_BOX
	if kind == SimBuilding.KIND_WINDOW_FRAME:
		var cf: Array = BuildingShapes.canonical(frame, size, _outward(b, i))
		var f: Transform3D = cf[0]
		var s: Vector3 = cf[1]
		var tw: float = PARTITION_T if interior else wall_t
		var w: float = s.x
		var h: float = s.y
		var t: float = s.z
		var bw: float = minf(0.065, minf(w, h) * 0.2)
		var sw: float = minf(0.04, minf(w, h) * 0.1)
		var sd: float = minf(0.05, t)
		var surround: float = bw if near_detail else bw + sw
		_part(out, trim, f, Vector3(0, h * 0.5 - surround * 0.5, 0), Vector3(w, surround, t))
		_part(out, trim, f, Vector3(0, -h * 0.5 + surround * 0.5, 0), Vector3(w, surround, t))
		_part(out, trim, f, Vector3(-w * 0.5 + surround * 0.5, 0, 0), Vector3(surround, h - 2.0 * surround, t))
		_part(out, trim, f, Vector3(w * 0.5 - surround * 0.5, 0, 0), Vector3(surround, h - 2.0 * surround, t))
		var iw: float = w - 2.0 * bw
		var ih: float = h - 2.0 * bw
		# Beyond the detail radius, bake the 40 mm sash into the outer
		# surround. The glass aperture and the muntins stay the same size.
		if near_detail:
			_part(out, trim, f, Vector3(0, ih * 0.5 - sw * 0.5, 0.005), Vector3(iw, sw, sd))
			_part(out, trim, f, Vector3(0, -ih * 0.5 + sw * 0.5, 0.005), Vector3(iw, sw, sd))
			_part(out, trim, f, Vector3(-iw * 0.5 + sw * 0.5, 0, 0.005), Vector3(sw, ih - 2.0 * sw, sd))
			_part(out, trim, f, Vector3(iw * 0.5 - sw * 0.5, 0, 0.005), Vector3(sw, ih - 2.0 * sw, sd))
		# Replacement windows typically match across a house. Preserve the
		# same major divisions at all LODs, including narrow side windows.
		var sash: int = hash([b.id, 891]) % 4
		var opening := Vector2(iw - 2.0 * sw, ih - 2.0 * sw)
		if sash == 1 and w > 1.4:
			for side: float in [-1.0, 1.0]:
				_part(out, trim, f, Vector3(opening.x * 0.26 * side, 0, 0.005), Vector3(0.046, opening.y, sd))
		elif w > (1.85 if sash == 0 else 1.25):
			_part(out, trim, f, Vector3(0, 0, 0.005), Vector3(0.05, opening.y, sd))
		if (sash == 2 and h > 1.0) or (sash == 3 and h > 1.22):
			_part(out, trim, f, Vector3(0, 0 if sash == 2 else ih * 0.2, 0.005), Vector3(opening.x, 0.045, sd))
		var bottom: float = b.pos(i).y - h * 0.5
		var above_floor: float = fposmod(bottom - GROUND_FLOOR, STOREY_H)
		if above_floor > 0.3 and above_floor < STOREY_H - 0.3:
			var out_d: float = tw * 0.5 + 0.05
			_part(out, trim, f, Vector3(0, -h * 0.5 - 0.03, out_d * 0.5), Vector3(w + 0.12, 0.06, out_d))
			var in_d: float = tw * 0.5 + 0.03
			_part(out, trim, f, Vector3(0, -h * 0.5 - 0.0125, -in_d * 0.5), Vector3(w + 0.06, 0.025, in_d))
		if (b.style >> 8) != ARCH_MIDRISE:
			if near_detail and shade_layout != 0 and not interior and w > 0.85:
				# The core leaves 450 mm between openings. Each casing or
				# decorative shutter uses at most 210 mm of its neighbour's pier.
				var shutters: bool = (shade_layout & 1) != 0
				var jamb: int = MaterialLibrary.Mat.TIMBER * 1024 + BuildingShapes.SHAPE_BOX if shutters else trim
				var width: float = 0.20 if shutters else 0.08
				for side: float in [-1.0, 1.0]:
					_part(out, jamb, f, Vector3(side * ((w + width) * 0.5 + 0.01), 0, tw * 0.5 + 0.021), Vector3(width, h, 0.05))
				var hood: float = 0.085 if shutters else 0.15
				_part(out, trim, f, Vector3(0, h * 0.5 + 0.05, (tw + hood) * 0.5), Vector3(w + width * 2.0 + 0.04, 0.10, hood))
			return out
		# One bit per elevation keeps the brise-soleil aligned up the block.
		# The tilted panel starts on the head rail and carries a folded lip.
		if shade_layout != 0 and not interior and bottom > STOREY_H and w > 1.0:
			var p: Vector3 = b.pos(i)
			var elevation: int = 0 if p.z > 0 else 1
			if size.x < size.z:
				elevation = 2 if p.x > 0 else 3
			if (shade_layout & (1 << elevation)) != 0:
				var steel: int = MaterialLibrary.Mat.STEEL * 1024 + BuildingShapes.SHAPE_BOX
				var light: bool = (shade_layout & 16) != 0
				var depth: float = 0.8 if (shade_layout & 32) != 0 else 0.6
				var shade: Transform3D = f * Transform3D(Basis(Vector3.RIGHT, 0.28), Vector3(0, h * 0.5 - 0.025, 0))
				_part(out, trim if light else steel, shade, Vector3(0, 0, depth * 0.5), Vector3(w + 0.14, 0.055, depth))
				_part(out, steel if light else trim, shade, Vector3(0, -0.04, depth + 0.02), Vector3(w + 0.14, 0.135, 0.04))
		return out
	if kind == SimBuilding.KIND_DOOR:
		var cf: Array = BuildingShapes.canonical(frame, size)
		var f: Transform3D = cf[0]
		var s: Vector3 = cf[1]
		var leaf_f: Transform3D = _door_open_canonical(f, s, swing) if open else f
		var mat: int = MaterialLibrary.component_material_id(kind, b.material(i), interior)
		var shape: int = BuildingShapes.render_shape(kind, s, b.material(i), b.mass(i))
		var garage: bool = shape == DetailMeshes.GARAGE_DOOR
		if garage and hash([b.id, 903]) % 2 == 1:
			shape = BuildingArchitecture.CARRIAGE
		elif not garage and not interior:
			match hash([b.id, 904]) % 3:
				1: shape = DetailMeshes.DOOR_PAIR
				2: shape = DetailMeshes.DOOR_HORIZONTAL
		out.append([mat * 1024 + shape, leaf_f * Transform3D(Basis.from_scale(s), Vector3.ZERO)])
		if not garage:
			var steel: int = MaterialLibrary.Mat.STEEL * 1024 + BuildingShapes.SHAPE_BOX
			var hx: float = s.x * 0.5 - 0.075
			var hy: float = 1.0 - s.y * 0.5
			for side: float in [-1.0, 1.0]:
				_part(out, steel, leaf_f, Vector3(hx, hy, side * (s.z * 0.5 + 0.02)), Vector3(0.05, 0.06, 0.04))
				_part(out, steel, leaf_f, Vector3(hx - 0.06, hy, side * (s.z * 0.5 + 0.045)), Vector3(0.14, 0.02, 0.02))
		# Mid-rise rooms all open through 200 mm bearing walls onto the hall.
		var tw: float = wall_t
		if interior:
			tw = 0.2 if (b.style >> 8) == ARCH_MIDRISE else PARTITION_T
		var w: float = s.x
		var h: float = s.y
		_part(out, trim, f, Vector3(-w * 0.5 + 0.0075, 0, 0), Vector3(0.015, h, tw))
		_part(out, trim, f, Vector3(w * 0.5 - 0.0075, 0, 0), Vector3(0.015, h, tw))
		_part(out, trim, f, Vector3(0, h * 0.5 - 0.0075, 0), Vector3(w, 0.015, tw))
		for side: float in [-1.0, 1.0]:
			var z: float = side * (tw * 0.5 + 0.01)
			_part(out, trim, f, Vector3(-w * 0.5 - 0.035, 0.035, z), Vector3(0.07, h + 0.07, 0.02))
			_part(out, trim, f, Vector3(w * 0.5 + 0.035, 0.035, z), Vector3(0.07, h + 0.07, 0.02))
			_part(out, trim, f, Vector3(0, h * 0.5 + 0.035, z), Vector3(w + 0.14, 0.07, 0.02))
		if not interior and (b.style >> 8) == ARCH_MIDRISE:
			# Fixed to the frame above the leaf. Opening the door never
			# swings the canopy into the entrance.
			var outer: Transform3D = BuildingShapes.canonical(frame, size, _outward(b, i))[0]
			var steel_key: int = MaterialLibrary.Mat.STEEL * 1024 + BuildingShapes.SHAPE_BOX
			var y: float = h * 0.5 + 0.27
			_part(out, steel_key, outer, Vector3(0, y, 0.85), Vector3(w + 1.2, 0.12, 1.5))
			_part(out, trim, outer, Vector3(0, y - 0.075, 0.86), Vector3(w + 1.12, 0.03, 1.4))
		elif porch_hood and not interior and not garage and size.x > size.z and b.pos(i).z > 0.0:
			# Front porch hood carried on two short raking brackets. Clear
			# the swing and the neighbouring windows' trim on narrow piers.
			var z0: float = tw * 0.5
			var y0: float = h * 0.5 + 0.22
			var cap: int = MaterialLibrary.Mat.STEEL * 1024 + BuildingShapes.SHAPE_BOX
			_part(out, trim, f, Vector3(0, y0, z0 + 0.47), Vector3(w + 0.40, 0.12, 0.94))
			_part(out, cap, f, Vector3(0, y0 + 0.085, z0 + 0.50), Vector3(w + 0.44, 0.05, 1.0))
			for side: float in [-1.0, 1.0]:
				var brace := Transform3D(Basis(Vector3.RIGHT, -0.6), Vector3(side * (w * 0.5 + 0.12), y0 - 0.26, z0 + 0.29))
				_part(out, trim, f * brace, Vector3.ZERO, Vector3(0.09, 0.09, 0.72))
		return out
	# Pitched / hip roof: the roof itself, fascia boards under the eaves and
	# barge boards along the gable verges.
	var mat2: int = MaterialLibrary.component_material_id(kind, b.material(i), interior)
	var shape2: int = BuildingShapes.shape_for(kind, size)
	out.append([mat2 * 1024 + shape2, frame * Transform3D(Basis.from_scale(size), Vector3.ZERO)])
	if kind == SimBuilding.KIND_CHIMNEY:
		return out
	var fh: float = 0.2
	var ft: float = 0.03
	var y0: float = -size.y * 0.5
	for side: float in [-1.0, 1.0]:
		_part(out, trim, frame, Vector3(0, y0 - fh * 0.5 + 0.02, side * (size.z * 0.5 - ft * 0.5)), Vector3(size.x, fh, ft))
	if kind == SimBuilding.KIND_ROOF_HIP:
		for side: float in [-1.0, 1.0]:
			_part(out, trim, frame, Vector3(side * (size.x * 0.5 - ft * 0.5), y0 - fh * 0.5 + 0.02, 0), Vector3(ft, fh, size.z - 2.0 * ft))
		return out
	var run: float = size.z * 0.5
	var slope_len: float = sqrt(size.y * size.y + run * run)
	var ends: int = roof_ends(b, i)
	for sx: float in [-1.0, 1.0]:
		if (ends & (1 if sx < 0.0 else 2)) == 0:
			continue
		for sz: float in [-1.0, 1.0]:
			# verge from the eave (z = sz * run, y = y0) up to the ridge (z = 0, y = -y0)
			var up_out := Vector3(0.0, run, sz * size.y) / slope_len
			var mid := Vector3(sx * (size.x * 0.5 - ft * 0.5), 0.0, sz * run * 0.5) - up_out * (fh * 0.5 - 0.02)
			var zz: Vector3 = Vector3(1, 0, 0).cross(up_out)
			var basis := Basis(Vector3(1, 0, 0), up_out, zz)
			out.append([trim, frame * Transform3D(basis * Basis.from_scale(Vector3(ft, fh, slope_len)), mid)])
	return out


static func _part(out: Array, gkey: int, frame: Transform3D, center: Vector3, size: Vector3) -> void:
	out.append([gkey, frame * Transform3D(Basis.from_scale(size), center)])


static func _append(j: BuildJob, groups: Dictionary, gkey: int, xf: Transform3D, key: int, custom: Color) -> void:
	var gi: int = groups.get(gkey, -1)
	if gi < 0:
		gi = j.group_keys.size()
		groups[gkey] = gi
		j.group_keys.append(gkey)
		j.groups.append(GroupData.new())
	var gd: GroupData = j.groups[gi]
	var b: Basis = xf.basis
	var o: Vector3 = xf.origin
	gd.buf.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z, custom.r, custom.g, custom.b, custom.a]))
	gd.keys.append(key)


## Canonical door frame (width X, thickness Z) swung open about its hinge
## edge (local -X side).
static func _door_open_canonical(f: Transform3D, s: Vector3, swing: float = 1.0) -> Transform3D:
	var hinge := Vector3(-s.x * 0.5, 0.0, 0.0)
	return f * Transform3D(Basis.IDENTITY, hinge) * Transform3D(Basis(Vector3.UP, DOOR_OPEN_ANGLE * swing), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -hinge)


## Door component frame (wire axes, for its collision box) swung open about
## the hinge edge of its width.
static func door_open_frame(frame: Transform3D, size: Vector3, swing: float = 1.0) -> Transform3D:
	var cf: Array = BuildingShapes.canonical(frame, size)
	var opened: Transform3D = _door_open_canonical(cf[0], cf[1], swing)
	if size.x < size.z:
		opened = opened * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3.ZERO)
	return opened


func _commit(c: BChunk) -> void:
	if not ThreadGuard.main("BuildingSystem._commit"):
		return
	var j: BuildJob = c.job
	c.job = null
	if j == null:
		return
	var old_rids: Array[RID] = c.rids
	var old_body: RID = c.body
	if old_body.is_valid():
		_body_chunk.erase(old_body)
	c.rids = []
	c.instances = []
	c.groups = []
	c.group_keys = j.group_keys
	c.group_data = j.groups
	c.dirty_groups.clear()
	c.slots = {}
	var scenario: RID = get_world_3d().scenario
	for gi: int in j.group_keys.size():
		var gkey: int = j.group_keys[gi]
		var interior: bool = (gkey & INTERIOR_BIT) != 0
		var shape: int = (gkey & (INTERIOR_BIT - 1)) % 1024
		var mat: int = (gkey & (INTERIOR_BIT - 1)) / 1024
		var gd: GroupData = j.groups[gi]
		var n: int = gd.keys.size()
		var mm: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(mm, BuildingShapes.mesh(shape).get_rid())
		RenderingServer.multimesh_allocate_data(mm, n, RenderingServer.MULTIMESH_TRANSFORM_3D, false, true)
		RenderingServer.multimesh_set_buffer(mm, gd.buf)
		var inst: RID = RenderingServer.instance_create2(mm, scenario)
		RenderingServer.instance_geometry_set_material_override(inst, MaterialLibrary.render_material(mat).get_rid())
		var vis: float = interior_range if interior else exterior_range
		RenderingServer.instance_geometry_set_visibility_range(inst, 0.0, vis, 0.0, vis * 0.08, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
		RenderingServer.instance_geometry_set_cast_shadows_setting(inst, RenderingServer.SHADOW_CASTING_SETTING_OFF if mat == GLASS else RenderingServer.SHADOW_CASTING_SETTING_ON)
		c.rids.append(inst)
		c.rids.append(mm)
		c.instances.append(inst)
		c.groups.append(mm)
		var sk: PackedInt32Array = gd.keys
		for ii: int in sk.size():
			var k: int = sk[ii]
			var cur: PackedInt32Array = c.slots.get(k, PackedInt32Array())
			cur.append((gi << 20) | ii)
			c.slots[k] = cur
	c.body = RID()
	c.shape_owner = PackedInt32Array()
	c.shape_of = {}
	c.disabled = {}
	c.hidden = {}
	if j.want_collision and not j.col_owner.is_empty():
		c.body = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(c.body, PhysicsServer3D.BODY_MODE_STATIC)
		for si: int in j.col_owner.size():
			PhysicsServer3D.body_add_shape(c.body, _shape(j.col_shape[si], j.col_size[si]), j.col_xform[si])
			c.shape_of[j.col_owner[si]] = si
		c.shape_owner = j.col_owner
		PhysicsServer3D.body_set_collision_layer(c.body, collision_layer)
		PhysicsServer3D.body_set_collision_mask(c.body, 0)
		PhysicsServer3D.body_attach_object_instance_id(c.body, get_instance_id())
		PhysicsServer3D.body_set_space(c.body, get_world_3d().space)
		_body_chunk[c.body] = c.key
	_place(c)
	for r: RID in old_rids:
		RenderingServer.free_rid(r)
	if old_body.is_valid():
		PhysicsServer3D.free_rid(old_body)
	c.built = true
	for door: Passage in c.passages:
		if door.fraction > 0.0 and c.buildings[door.bi].states[door.comp] < STATE_DETACHED:
			_update_leaf(c, door.bi, door.comp, _door_swing(door.key))
	stat_builds += 1
	_recount()
	# State changed while the job ran: hide what must not be static any more,
	# and let not-yet-settled detached components fall when simulated here.
	for bi: int in c.buildings.size():
		var b: SimBuilding = c.buildings[bi]
		var snap: PackedByteArray = j.states[bi] if bi < j.states.size() else PackedByteArray()
		for i: int in b.count():
			var s: int = b.states[i]
			if s < STATE_DETACHED:
				continue
			var dk: String = dkey(b.id, i)
			var has_body: bool = debris != null and debris.has_debris(b.id, i)
			var falls_here: bool = s == STATE_DETACHED and not has_body and not c.debris_pose.has(dk) and j.want_collision
			if s == STATE_REMOVED or has_body or (i < snap.size() and snap[i] < STATE_DETACHED and not c.debris_pose.has(dk) and not falls_here):
				_hide(c, ckey(bi, i))
			if s == STATE_DETACHED and not has_body and not c.debris_pose.has(dk) and j.want_collision:
				_detach(c, bi, i, Vector3.ZERO, false)


func _place(c: BChunk) -> void:
	var xf := Transform3D(Basis.IDENTITY, Vector3(c.key.x * 64.0, 0.0, c.key.y * 64.0) - origin)
	for inst: RID in c.instances:
		RenderingServer.instance_set_transform(inst, xf)
		RenderingServer.instance_geometry_set_shader_parameter(inst, &"chunk_origin", xf.origin)
	if c.body.is_valid():
		PhysicsServer3D.body_set_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM, xf)


func _free_render(c: BChunk) -> void:
	for r: RID in c.rids:
		RenderingServer.free_rid(r)
	c.rids.clear()
	c.instances.clear()
	c.groups.clear()
	c.group_keys = PackedInt32Array()
	c.group_data = []
	c.dirty_groups.clear()
	c.slots.clear()


func _free_body(c: BChunk) -> void:
	if c.body.is_valid():
		_body_chunk.erase(c.body)
		PhysicsServer3D.free_rid(c.body)
		c.body = RID()
	c.shape_owner = PackedInt32Array()
	c.shape_of.clear()


func _recount() -> void:
	var n: int = 0
	var s: int = 0
	for k: Vector2i in _chunks:
		var c: BChunk = _chunks[k]
		n += c.slots.size()
		s += c.shape_owner.size()
	stat_instances = n
	stat_shapes = s


func _shape(shape_id: int, size: Vector3) -> RID:
	if shape_id == BuildingShapes.SHAPE_BOX:
		var k := Vector3i(roundi(size.x * 1000.0), roundi(size.y * 1000.0), roundi(size.z * 1000.0))
		var r: RID = _box_shapes.get(k, RID())
		if not r.is_valid():
			r = PhysicsServer3D.box_shape_create()
			PhysicsServer3D.shape_set_data(r, Vector3(k) * 0.0005)
			_box_shapes[k] = r
		return r
	var hk: String = "%d:%d:%d:%d" % [shape_id, roundi(size.x * 100.0), roundi(size.y * 100.0), roundi(size.z * 100.0)]
	var h: RID = _hull_shapes.get(hk, RID())
	if not h.is_valid():
		var pts: PackedVector3Array = BuildingShapes.hull(shape_id).duplicate()
		for i: int in pts.size():
			pts[i] *= size
		h = PhysicsServer3D.convex_polygon_shape_create()
		PhysicsServer3D.shape_set_data(h, pts)
		_hull_shapes[hk] = h
	return h


# --- single components -------------------------------------------------------------------

func _hide(c: BChunk, k: int) -> void:
	c.hidden[k] = true
	var sl: PackedInt32Array = c.slots.get(k, PackedInt32Array())
	for p: int in sl:
		var gi: int = p >> 20
		if gi < c.groups.size():
			_set_instance_transform(c, gi, p & 0xFFFFF, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	if c.body.is_valid() and c.shape_of.has(k):
		PhysicsServer3D.body_set_shape_disabled(c.body, int(c.shape_of[k]), true)
		c.disabled[k] = true


## Component transform in Godot local space (no scale).
func component_transform(c: BChunk, b: SimBuilding, i: int) -> Transform3D:
	var dk: String = dkey(b.id, i)
	var corner: Vector3 = Vector3(c.key.x * 64.0, 0.0, c.key.y * 64.0) - origin
	if b.states[i] == STATE_DETACHED and c.debris_pose.has(dk):
		return Transform3D(Basis.IDENTITY, corner) * (c.debris_pose[dk] as Transform3D)
	if b.states[i] == STATE_DETACHED and c.inflight.has(dk):
		return Transform3D(Basis.IDENTITY, corner) * (c.inflight[dk][0] as Transform3D)
	var bx := Transform3D(Basis(Vector3.UP, b.yaw), Vector3(float(b.ox - c.key.x * 64.0), float(b.oy), float(b.oz - c.key.y * 64.0)))
	var f: Transform3D = Transform3D(Basis.IDENTITY, corner) * bx * b.local_frame(i)
	if b.kind(i) == SimBuilding.KIND_DOOR:
		var swing: float = _door_swing(dk)
		if swing > 0.0:
			f = door_open_frame(f, b.size(i), swing)
	return f


## Detached (state 2): leaves the static batch and becomes a rigid body.
## Glass shatters instead (and is reported destroyed: shards are not debris).
func _detach(c: BChunk, bi: int, i: int, impulse: Vector3, shatter: bool = true) -> void:
	var b: SimBuilding = c.buildings[bi]
	var k: int = ckey(bi, i)
	var xf: Transform3D = component_transform(c, b, i)
	if c.lod > collision_max_lod or debris == null:
		_hide(c, k)
		return
	if debris_bodies and b.material(i) != GLASS:
		# A rigid body: now if the frame's spawn budget and the debris cap
		# allow, else it waits (still drawn and solid) for _spawn_waiting.
		var dk: String = dkey(b.id, i)
		var t0: int = Time.get_ticks_usec()
		if not _spawn_allowed() or not debris.reserve_slot():
			_spawn_us += Time.get_ticks_usec() - t0
			if not _detach_wait.has(dk):
				stat_detach_waited += 1
			_detach_wait[dk] = impulse
			return
		_detach_wait.erase(dk)
		_hide(c, k)
		component_broken.emit(xf.origin, b.material(i), impulse.length(), b.mass(i))
		# A piece in flight at the last report (save, quit, unload) goes on
		# from there with its velocity, never from where it was built.
		var fl: Array = c.inflight.get(dk, []) if b.states[i] == STATE_DETACHED else []
		c.inflight.erase(dk)
		if fl.is_empty():
			debris.spawn_component(b.id, i, b.kind(i), b.material(i), b.size(i), xf, b.mass(i), impulse, self)
		else:
			debris.spawn_component(b.id, i, b.kind(i), b.material(i), b.size(i), xf, b.mass(i), impulse, self,
				fl[1], fl[2], (int(fl[3]) & SimProto.MOVING_QUIET) != 0)
			stat_resumed += 1
		_spawn_us += Time.get_ticks_usec() - t0
		return
	_hide(c, k)
	component_broken.emit(xf.origin, b.material(i), impulse.length(), b.mass(i))
	if not debris_bodies:
		# Low destruction fidelity: the piece is gone (2 -> 3 is accepted by the core).
		if b.states[i] != STATE_REMOVED and world != null and world.client != null:
			world.client.events.component_destroyed(b.id, i, impulse.length())
			stat_events_destroyed += 1
		b.states[i] = STATE_REMOVED
		return
	if b.material(i) == GLASS:
		# Detached glass shatters: shards near the viewer, and the pane is
		# reported destroyed (the core moves a detached component to state 3;
		# a duplicate report is a no-op there).
		var dk: String = dkey(b.id, i)
		if shatter and not _locally_destroyed.has(dk) and debris != null:
			debris.spawn_fragments(xf, b.size(i), b.material(i), impulse, true, b.mass(i))
		if not _locally_destroyed.has(dk) and world != null and world.client != null:
			world.client.events.component_destroyed(b.id, i, impulse.length())
			stat_events_destroyed += 1
		_locally_destroyed[dk] = true
		b.states[i] = STATE_REMOVED
		return


func _spawn_allowed() -> bool:
	var f: int = Engine.get_process_frames()
	if f != _spawn_frame:
		_spawn_frame = f
		_spawn_us = 0
	return float(_spawn_us) * 0.001 < spawn_budget_ms


## Turns waiting detached components into bodies, oldest first, within the
## frame's spawn budget and the debris cap.
func _spawn_waiting() -> void:
	if _detach_wait.is_empty() or debris == null:
		return
	for dk: String in _detach_wait.keys():
		if not _spawn_allowed():
			return
		var bid: int = int(dk.get_slice(":", 0))
		var i: int = int(dk.get_slice(":", 1))
		var key: Variant = _bld_chunk.get(bid)
		var c: BChunk = _chunks.get(key) if key != null else null
		var bi: int = -1
		if c != null:
			for x: int in c.buildings.size():
				if c.buildings[x].id == bid:
					bi = x
					break
		if bi < 0 or c.buildings[bi].states[i] != STATE_DETACHED or debris.has_debris(bid, i) or c.debris_pose.has(dk):
			_detach_wait.erase(dk)   # gone, settled meanwhile, or already a body
			continue
		_detach(c, bi, i, _detach_wait[dk])
		if _detach_wait.has(dk):
			return   # no slot (or budget) left this frame


func waiting_detach_count() -> int:
	return _detach_wait.size()


## Removed (state 3): hidden; near the viewer it breaks into temporary
## fragments (glass: shards).
func _destroy_local(c: BChunk, bi: int, i: int, impulse: Vector3, report: bool) -> void:
	var b: SimBuilding = c.buildings[bi]
	var dk: String = dkey(b.id, i)
	var xf: Transform3D = component_transform(c, b, i)
	_hide(c, ckey(bi, i))
	if report and b.states[i] != STATE_REMOVED and world != null and world.client != null:
		world.client.events.component_destroyed(b.id, i, impulse.length())
		stat_events_destroyed += 1
	b.states[i] = STATE_REMOVED
	if debris != null and debris.has_debris(b.id, i):
		debris.release_component(b.id, i)
	if _locally_destroyed.has(dk) or c.lod > collision_max_lod:
		return
	component_broken.emit(xf.origin, b.material(i), impulse.length(), b.mass(i))
	if debris == null:
		return
	_locally_destroyed[dk] = true
	# Fragments are cosmetic and temporary: none once this frame's spawn
	# budget is used up (a burst of hundreds of removals in one frame).
	if not _spawn_allowed():
		stat_fragments_skipped += 1
		return
	var t0: int = Time.get_ticks_usec()
	debris.spawn_fragments(xf, b.size(i), b.material(i), impulse, b.material(i) == GLASS, b.mass(i))
	_spawn_us += Time.get_ticks_usec() - t0


## StructuralUpdate (0x85): apply immediately, rebuild in the background.
func apply_structural(building: int, comps: PackedInt32Array, states: PackedByteArray) -> void:
	if not ThreadGuard.main("BuildingSystem.apply_structural"):
		return
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return
	var c: BChunk = _chunks[key]
	var bi: int = -1
	for x: int in c.buildings.size():
		if c.buildings[x].id == building:
			bi = x
			break
	if bi < 0:
		return
	var b: SimBuilding = c.buildings[bi]
	for n: int in comps.size():
		var i: int = comps[n]
		if i < 0 or i >= b.count():
			continue
		var s: int = states[n]
		var prev: int = b.states[i]
		if s == prev:
			continue
		match s:
			STATE_DETACHED:
				b.states[i] = s
				if not (debris != null and debris.has_debris(b.id, i)):
					_detach(c, bi, i, Vector3.ZERO)
			STATE_REMOVED:
				_destroy_local(c, bi, i, Vector3.ZERO, false)
			_:
				b.states[i] = s
				_refresh_custom(c, bi, i)
	c.dirty = true


## Resolves a physics hit (body RID + shape index) to {building, component, chunk}.
func lookup(body_rid: RID, shape_idx: int) -> Dictionary:
	var key: Variant = _body_chunk.get(body_rid)
	if key == null:
		return {}
	var c: BChunk = _chunks[key]
	if shape_idx < 0 or shape_idx >= c.shape_owner.size():
		return {}
	var k: int = c.shape_owner[shape_idx]
	var bi: int = k >> 16
	if bi >= c.buildings.size():
		return {}
	return {"chunk": c, "bi": bi, "component": k & 0xFFFF, "building": c.buildings[bi]}


## Critical impulse (N*s) of a hard hit that breaks the component in one go;
## mirrors core/structure.CriticalImpulse with section factor 1.
func critical_impulse(b: SimBuilding, i: int) -> float:
	var m: Dictionary = world.material_props(b.material(i)) if world != null else {}
	var flex: float = float(m.get("flexural_strength", 5e6))
	var kic: float = float(m.get("fracture_toughness", 1e6))
	var ys: float = float(m.get("yield_strain", 0.0))
	var us: float = float(m.get("ultimate_strain", 0.0))
	var ductility: float = us / ys if ys > 0.0 else 1.0
	var s: Vector3 = b.size(i)
	var t: float = minf(s.x, minf(s.y, s.z))
	var sigma: float = minf(flex, kic / sqrt(PI * 0.001))
	return (PI / 2.0) * sigma * t * t * 0.002 * sqrt(maxf(ductility, 1.0))


## A tool strike: damage = |impulse| / critical impulse. Reaching full damage
## (or any decisive hit on glass) destroys the component (ComponentDestroyed);
## otherwise ComponentDamaged. Returns what happened.
func strike(hit: Dictionary, impulse: Vector3) -> String:
	var h: Dictionary = lookup(hit.get("rid", RID()), int(hit.get("shape", -1)))
	if h.is_empty():
		return ""
	return _hit(h, impulse.length(), impulse, true)


## Hard contact of a body with a component (SimBody._integrate_forces).
func report_impact(body_rid: RID, shape_idx: int, impulse_ns: float, by: Node3D) -> void:
	var h: Dictionary = lookup(body_rid, shape_idx)
	if h.is_empty():
		return
	var dir: Vector3 = (by as RigidBody3D).linear_velocity.normalized() if by is RigidBody3D else Vector3.ZERO
	_hit(h, impulse_ns, dir * impulse_ns, false)


func _hit(h: Dictionary, j: float, impulse: Vector3, from_tool: bool) -> String:
	var c: BChunk = h["chunk"]
	var bi: int = h["bi"]
	var i: int = h["component"]
	var b: SimBuilding = h["building"]
	if b.states[i] >= STATE_DETACHED:
		return ""
	var d: float = j / maxf(critical_impulse(b, i), 1e-6)
	var glass: bool = b.material(i) == GLASS
	if (glass and d >= 1.0) or (from_tool and d + (1.0 - b.health(i)) >= 1.0):
		_destroy_local(c, bi, i, impulse, true)
		return "destroyed"
	if d < min_report_damage:
		return ""
	# Contacts only ever damage (the core's solver decides failure).
	d = minf(d, 1.0 if from_tool else 0.5)
	component_hit.emit(component_transform(c, b, i).origin, b.material(i), j)
	if world != null and world.client != null:
		world.client.events.component_damaged(b.id, i, d)
		stat_events_damaged += 1
	var k: int = i * SimProto.COMPONENT_FLOATS + 8
	b.comp_f[k] = maxf(b.comp_f[k] - d, 0.0)
	_refresh_custom(c, bi, i)
	return "damaged"


func _forget_passages(c: BChunk) -> void:
	for door: Passage in c.passages:
		_crossing.erase(door.key)
	c.passages.clear()


func _door_swing(key: String) -> float:
	if _open_doors.has(key):
		return 1.0
	var door: Passage = _crossing.get(key)
	return smoothstep(0.0, 1.0, door.fraction) if door != null else 0.0


# Check walking trajectories near the viewer at 10 Hz. Test the projected
# intersection with the door plane to ignore people walking along a wall.
func _check_passages(p: Person) -> void:
	var ahead := Vector3(sin(p.heading), 0, cos(p.heading))
	var cell: Vector2i = world.chunk_of_local(p.pos)
	for x: int in range(cell.x - 1, cell.x + 2):
		for z: int in range(cell.y - 1, cell.y + 2):
			var c: BChunk = _chunks.get(Vector2i(x, z))
			if c == null or not c.built or c.dirty or c.passages.is_empty():
				continue
			var feet: Vector3 = p.pos + origin - Vector3(x * 64.0, 0, z * 64.0)
			for door: Passage in c.passages:
				var gap: Vector3 = door.threshold - feet
				if absf(gap.y) > 0.64 or gap.length_squared() > 3.9:
					continue
				gap.y = 0.0
				var approach: float = ahead.dot(door.normal)
				if gap.length_squared() > 0.48:
					if absf(approach) < 0.3:
						continue
					var distance: float = gap.dot(door.normal) / approach
					# Paths can turn square to the wall at a landing
					# 80 cm out from the door.
					var tolerance: float = 0.95 if gap.length_squared() < 2.5 else 0.5
					if distance < 0.0 or (gap - ahead * distance).length_squared() > tolerance * tolerance:
						continue
				if _open_doors.has(door.key) or c.buildings[door.bi].states[door.comp] >= STATE_DETACHED:
					continue
				door.hold = 0.68
				_crossing[door.key] = door


func _animate_passages(delta: float) -> void:
	if world == null or world.people == null:
		return
	_passage_timer -= delta
	if _passage_timer <= 0.0:
		_passage_timer = 0.1
		for id: int in world.people.people:
			var p: Person = world.people.people[id]
			if p.visible and p.dist < 38.0 and p.activity == HumanPose.ACT_WALK:
				_check_passages(p)
	if _crossing.is_empty():
		return
	for key: String in _crossing.keys():
		var door: Passage = _crossing[key]
		var c: BChunk = _chunks[door.chunk]
		if _open_doors.has(key) or c.buildings[door.bi].states[door.comp] >= STATE_DETACHED:
			_crossing.erase(key)
			door.fraction = 0.0
			continue
		door.hold = maxf(0.0, door.hold - delta)
		var previous: float = door.fraction
		door.fraction = move_toward(previous, 1.0 if door.hold > 0.0 else 0.0, delta / (0.43 if door.hold > 0.0 else 0.70))
		if door.fraction <= 0.0:
			_crossing.erase(key)
		if door.fraction != previous:
			_update_leaf(c, door.bi, door.comp, _door_swing(key))


## Player actions persist. Brief crossings never send DoorState events.
func toggle_door(hit: Dictionary) -> bool:
	var h: Dictionary = lookup(hit.get("rid", RID()), int(hit.get("shape", -1)))
	if h.is_empty():
		return false
	var b: SimBuilding = h["building"]
	var i: int = h["component"]
	if b.kind(i) != SimBuilding.KIND_DOOR or b.states[i] >= STATE_DETACHED:
		return false
	var c: BChunk = h["chunk"]
	var dk: String = dkey(b.id, i)
	if _open_doors.has(dk):
		_open_doors.erase(dk)
	else:
		_open_doors[dk] = true
	# Persist it (DoorState): the core stores it and re-issues the chunk with
	# component flag 8.
	if world != null and world.client != null:
		world.client.events.door_state(b.id, i, _open_doors.has(dk))
		stat_events_door += 1
	_update_leaf(c, int(h["bi"]), i, _door_swing(dk))
	return true


func _update_leaf(c: BChunk, bi: int, i: int, swing: float) -> void:
	var b: SimBuilding = c.buildings[bi]
	var closed: Transform3D = Transform3D(Basis(Vector3.UP, b.yaw), Vector3(float(b.ox - c.key.x * 64.0), float(b.oy), float(b.oz - c.key.y * 64.0))) * b.local_frame(i)
	var parts: Array = render_parts(b, i, closed, swing > 0.0, exterior_wall_thickness(b.style), 0, c.detail > 0, swing, false)
	var k: int = ckey(bi, i)
	var sl: PackedInt32Array = c.slots.get(k, PackedInt32Array())
	# Slots are ordered by group, parts by construction: match them per group.
	var ibit: int = INTERIOR_BIT if b.is_interior(i) else 0
	var used := PackedByteArray()
	used.resize(sl.size())
	for part: Array in parts:
		var gk: int = int(part[0]) + ibit
		for n: int in sl.size():
			var p: int = sl[n]
			if used[n] == 0 and (p >> 20) < c.group_keys.size() and c.group_keys[p >> 20] == gk:
				_set_instance_transform(c, p >> 20, p & 0xFFFFF, part[1])
				used[n] = 1
				break
	if c.body.is_valid() and c.shape_of.has(k):
		var local: Transform3D = door_open_frame(closed, b.size(i), swing) if swing > 0.0 else closed
		PhysicsServer3D.body_set_shape_transform(c.body, int(c.shape_of[k]), local)


## Offset the panel-local height by the distance to the ground floor.
## Above 1.2 m the ground splash and moss terms are both fully faded.
static func weather_offset(b: SimBuilding, i: int, kind: int) -> float:
	match kind:
		SimBuilding.KIND_WALL, SimBuilding.KIND_BEAM, SimBuilding.KIND_FLOOR_SLAB, SimBuilding.KIND_WINDOW_FRAME, SimBuilding.KIND_ROOF_PITCHED, SimBuilding.KIND_ROOF_HIP:
			return clampf((b.pos(i).y - b.size(i).y * 0.5 - GROUND_FLOOR) / 1.2, 0.0, 1.0)
	return 0.0


## Reuse the exterior tag of the Forward+ float buffer for a common finish
## and the distance along the elevation (or gable ridge). Its integer part
## selects one of 128 finishes, the fractional part spans -64..64 metres.
## Building-local offsets let courses cross panel joints without drifting
## when the camera rebases. The second bank identifies window joinery.
static func facade_z(b: SimBuilding, i: int, kind: int, interior: bool, layout: int) -> float:
	if interior:
		return 1.0
	var along: float = 0.0
	var finish: int = 1 + ((layout >> 16) & 127)
	match kind:
		SimBuilding.KIND_WALL, SimBuilding.KIND_BEAM:
			var size: Vector3 = b.size(i)
			along = b.pos(i).x if size.x >= size.z else b.pos(i).z
		SimBuilding.KIND_ROOF_PITCHED:
			var f: Transform3D = b.local_frame(i)
			var axis: Vector3 = f.basis.x if _is_roof_material(MaterialLibrary.component_material_id(kind, b.material(i))) else f.basis.z
			along = f.origin.dot(axis)
		SimBuilding.KIND_WINDOW_FRAME:
			finish += 128
		SimBuilding.KIND_DOOR, SimBuilding.KIND_ROOF_HIP:
			# Door and whole hip roofs have no panel joints. Their UVs
			# stay centred on the leaf and the ridge respectively.
			along = 0.0
		_:
			return custom_z(kind, false)
	return -float(finish) - clampf(0.5 + along / 128.0, 0.0, 0.9999)


## Per-instance custom data of a component as the shaders get it.
func component_custom(b: SimBuilding, i: int) -> Color:
	var kind: int = b.kind(i)
	var layout: int = _hash3(b.id, b.style >> 8, 0)
	var interior: bool = b.is_interior(i)
	var role: String = building_role(b.id)
	var glass := kind == SimBuilding.KIND_WINDOW_GLASS
	var look: float = float(_lit.get(dkey(b.id, i), 0.0)) if glass else (0.0 if interior else facade_finish(b.id, role))
	var treatment: float = BuildingFrontage.glazing(role) if glass else 1.0 + weather_offset(b, i, kind)
	return Color(component_damage(b.states[i], b.health(i)) if damaged_visuals else 0.0, look, facade_z(b, i, kind, interior, layout), treatment)


## Custom data z of a component: 1 interior, [constant CUSTOM_SLAB] floor /
## ceiling slab, 0 other exterior components.
static func custom_z(kind: int, interior: bool) -> float:
	if interior:
		return 1.0
	return CUSTOM_SLAB if kind == SimBuilding.KIND_FLOOR_SLAB else 0.0


## Whether building.gdshader gives a face of an exterior (non-interior)
## component the interior finish (plaster walls / ceilings, floor boards) at
## Godot-local [param p] with outward normal [param n], given the component's
## custom data z and the [ShelterMap] (CPU mirror of the shader's rule; tests).
## Slab undersides are ceilings over rooms (the core only emits floor and
## ceiling slabs inside a mass's walls), so they always read as interior.
## Other faces ask the shelter map: vertical faces 1.1 m along their normal
## (450 mm overhang plus the 0.8 m texel's half diagonal),
## horizontal ones 0.7 m around (an eave soffit is not a ceiling). The map's
## 0.8 m texels cannot resolve a ceiling's edge from its wall, which is why
## slabs do not rely on it (docs/reports/ceiling-gaps.md).
static func face_reads_interior(z: float, p: Vector3, n: Vector3, shelter: ShelterMap) -> bool:
	if z > 0.75:
		return true
	if absf(z - CUSTOM_SLAB) < 0.25 and n.y < -0.5:
		return true
	if absf(n.y) < 0.5:
		return _sheltered(shelter, p + n * 1.1 + Vector3(0.0, 0.2, 0.0))
	var q: Vector3 = p + Vector3(0.0, 0.3 if n.y > 0.0 else -0.3, 0.0)
	return _sheltered(shelter, q + Vector3(0.7, 0, 0)) and _sheltered(shelter, q - Vector3(0.7, 0, 0)) \
		and _sheltered(shelter, q + Vector3(0, 0, 0.7)) and _sheltered(shelter, q - Vector3(0, 0, 0.7))


static func _sheltered(shelter: ShelterMap, p: Vector3) -> bool:
	return shelter.height_at(p.x, p.z) >= p.y + 0.05


## Pushes a component's custom data (damage, light) to its instances now.
func _refresh_custom(c: BChunk, bi: int, i: int) -> void:
	var b: SimBuilding = c.buildings[bi]
	var k: int = ckey(bi, i)
	if c.hidden.has(k):
		return
	var damage: float = component_damage(b.states[i], b.health(i)) if damaged_visuals else 0.0
	var glass: bool = b.kind(i) == SimBuilding.KIND_WINDOW_GLASS
	var light: float = float(_lit.get(dkey(b.id, i), 0.0)) if glass else 0.0
	for p: int in (c.slots.get(k, PackedInt32Array()) as PackedInt32Array):
		var gi: int = p >> 20
		if gi < c.groups.size():
			var o: int = (p & 0xFFFFF) * FLOATS_PER_INSTANCE + 12
			var gd: GroupData = c.group_data[gi]
			# Keep the geometry-specific weather and finish tags. A
			# fitting belongs to its slab but is never itself a ceiling.
			gd.buf[o] = damage
			if glass:
				gd.buf[o + 1] = light
			_mark_group(c, gi)


# --- instance writes ------------------------------------------------------------------
# Single instances change through the CPU copy of their group's buffer, and a
# changed group is uploaded whole once per frame (multimesh_set_buffer, right
# before drawing). RenderingServer.multimesh_instance_set_* would first read
# the MultiMesh back from the GPU the first time it is used on a MultiMesh
# (RD MeshStorage::_multimesh_make_local: buffer_get_data, a full GPU sync):
# 30-45 ms main-thread stalls when residents changed which windows are lit.

func _set_instance_transform(c: BChunk, gi: int, ii: int, xf: Transform3D) -> void:
	var gd: GroupData = c.group_data[gi]
	var o: int = ii * FLOATS_PER_INSTANCE
	var b: Basis = xf.basis
	gd.buf[o] = b.x.x; gd.buf[o + 1] = b.y.x; gd.buf[o + 2] = b.z.x; gd.buf[o + 3] = xf.origin.x
	gd.buf[o + 4] = b.x.y; gd.buf[o + 5] = b.y.y; gd.buf[o + 6] = b.z.y; gd.buf[o + 7] = xf.origin.y
	gd.buf[o + 8] = b.x.z; gd.buf[o + 9] = b.y.z; gd.buf[o + 10] = b.z.z; gd.buf[o + 11] = xf.origin.z
	_mark_group(c, gi)


func _mark_group(c: BChunk, gi: int) -> void:
	c.dirty_groups[gi] = true
	_dirty_chunks[c.key] = true
	if not _upload_hooked:
		_upload_hooked = true
		if not RenderingServer.frame_pre_draw.is_connected(upload_instances):
			RenderingServer.frame_pre_draw.connect(upload_instances, CONNECT_ONE_SHOT)


## Uploads every changed group buffer (once per frame, before drawing; tests
## and [method flush] call it directly). Returns the number of uploads.
func upload_instances() -> int:
	_upload_hooked = false
	if _dirty_chunks.is_empty():
		return 0
	var n: int = 0
	for key: Vector2i in _dirty_chunks:
		var c: BChunk = _chunks.get(key)
		if c == null:
			continue
		for gi: int in c.dirty_groups:
			if gi < c.groups.size() and gi < c.group_data.size():
				RenderingServer.multimesh_set_buffer(c.groups[gi], c.group_data[gi].buf)
				n += 1
		c.dirty_groups.clear()
	_dirty_chunks.clear()
	stat_group_uploads += n
	FrameProbe.count(&"building_group_uploads", n)
	return n


## Custom data of a component's first visible instance as last written to
## its MultiMesh (CPU copy of the buffer; tests), or null when it has none.
func instance_custom(building: int, comp: int) -> Variant:
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return null
	var c: BChunk = _chunks[key]
	for bi: int in c.buildings.size():
		if c.buildings[bi].id != building:
			continue
		var sl: PackedInt32Array = c.slots.get(ckey(bi, comp), PackedInt32Array())
		if sl.is_empty() or c.hidden.has(ckey(bi, comp)):
			return null
		var p: int = sl[0]
		var o: int = (p & 0xFFFFF) * FLOATS_PER_INSTANCE + 12
		var buf: PackedFloat32Array = c.group_data[p >> 20].buf
		return Color(buf[o], buf[o + 1], buf[o + 2], buf[o + 3])
	return null


## Render group keys (material * 1024 + shape, + INTERIOR_BIT) of a
## component's instances (tests).
func instance_groups(building: int, comp: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return out
	var c: BChunk = _chunks[key]
	for bi: int in c.buildings.size():
		if c.buildings[bi].id == building:
			for p: int in (c.slots.get(ckey(bi, comp), PackedInt32Array()) as PackedInt32Array):
				out.append(c.group_keys[p >> 20])
	return out


# --- occupancy and lit windows ----------------------------------------------------------

## Room types (settle RoomType, NpcPlace.room).
const ROOM_HALL: int = 0
const ROOM_OUTDOORS: int = 255
## Light of a hall / landing night light in a house where everyone sleeps.
const DIM_LIGHT: float = 0.25


## Who is in a building: one {"storey": int, "room": int, "awake": bool}
## per person (room = settle RoomType 0 hall .. 11 garage, 255 outdoors;
## storey 0 = ground). The people system calls it whenever NpcPlace or an
## activity changes. When it is dark, buildings with someone awake light a
## deterministic subset of their windows on the occupied storeys (the
## windows nearest to furniture typical of each occupied room); houses where
## everybody sleeps show at most a dim hall light; empty ones stay dark.
func set_occupancy(building_id: int, occupants: Array) -> void:
	if occupants.is_empty():
		_occupancy.erase(building_id)
	else:
		_occupancy[building_id] = occupants.duplicate(true)
	_update_lit(building_id)


func occupancy(building_id: int) -> Array:
	return _occupancy.get(building_id, [])


## Number of windows of a building that are lit now (0 by day).
func lit_window_count(building_id: int) -> int:
	var night: float = night_level()
	var n: int = 0
	for i: int in (_lit_comps.get(building_id, PackedInt32Array()) as PackedInt32Array):
		if float(_lit.get(dkey(building_id, i), 0.0)) * night > 0.02:
			n += 1
	return n


## Glass components a building would light (comp -> intensity), independent of daylight (tests).
func lit_windows(building_id: int) -> Dictionary:
	var out: Dictionary = {}
	for i: int in (_lit_comps.get(building_id, PackedInt32Array()) as PackedInt32Array):
		out[i] = _lit.get(dkey(building_id, i), 0.0)
	return out


## 0 by day .. 1 at night, the same ramp the glass shader applies.
func night_level() -> float:
	var d: float = daylight_override
	if d < 0.0:
		d = 1.0
		if world != null and world.env != null:
			d = float(world.env.last_globals.get(&"ur_daylight", 1.0))
	return 1.0 - smoothstep(0.08, 0.3, d)


func _update_lit(bid: int) -> void:
	var old: PackedInt32Array = _lit_comps.get(bid, PackedInt32Array())
	for i: int in old:
		_lit.erase(dkey(bid, i))
	_lit_comps.erase(bid)
	var b: SimBuilding = get_building(bid)
	var touched: Dictionary = {}
	for i: int in old:
		touched[i] = true
	if b != null and _occupancy.has(bid):
		var pick: Dictionary = lit_choice(b, _occupancy[bid])
		var comps := PackedInt32Array()
		for i: int in pick:
			_lit[dkey(bid, i)] = pick[i]
			comps.append(i)
			touched[i] = true
		if not comps.is_empty():
			_lit_comps[bid] = comps
	if b == null:
		return
	var key: Vector2i = _bld_chunk[bid]
	var c: BChunk = _chunks[key]
	var bi: int = c.buildings.find(b)
	for i: int in touched:
		if i < b.count():
			_refresh_custom(c, bi, i)


## Storey of a building-local height (0 = ground floor).
static func storey_of(y: float) -> int:
	return maxi(floori((y - GROUND_FLOOR) / STOREY_H), 0)


## Deterministic lit window choice: {glass component: light}.
static func lit_choice(b: SimBuilding, occupants: Array) -> Dictionary:
	var out: Dictionary = {}
	var glass_by_storey: Dictionary = {}   # storey -> PackedInt32Array
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WINDOW_GLASS and not b.is_interior(i) and b.states[i] < STATE_DETACHED:
			var s: int = storey_of(b.pos(i).y)
			var arr: PackedInt32Array = glass_by_storey.get(s, PackedInt32Array())
			arr.append(i)
			glass_by_storey[s] = arr
	if glass_by_storey.is_empty():
		return out
	var rooms: Array = []        # distinct [storey, room] with someone awake
	var awake: int = 0
	var inside: int = 0
	for o: Variant in occupants:
		if not (o is Dictionary):
			continue
		var room: int = int((o as Dictionary).get("room", ROOM_OUTDOORS))
		if room == ROOM_OUTDOORS:
			continue
		inside += 1
		if not bool((o as Dictionary).get("awake", false)):
			continue
		awake += 1
		var sr: Array = [int((o as Dictionary).get("storey", 0)), room]
		if not rooms.has(sr):
			rooms.append(sr)
	rooms.sort()
	if awake == 0:
		# everyone asleep: some houses keep a dim hall / landing light on
		if inside > 0 and _hash3(b.id, 0, 99) % 3 != 0:
			var g: PackedInt32Array = glass_by_storey.get(0, glass_by_storey.values()[0])
			out[g[_hash3(b.id, 0, ROOM_HALL) % g.size()]] = DIM_LIGHT
		return out
	for sr: Array in rooms:
		var s: int = sr[0]
		var room: int = sr[1]
		var g: PackedInt32Array = glass_by_storey.get(s, PackedInt32Array())
		if g.is_empty():
			continue
		var anchor: int = _room_anchor(b, s, room)
		if anchor >= 0:
			var ap: Vector3 = b.pos(anchor)
			var best: int = -1
			var bd: float = INF
			for i: int in g:
				var d: float = Vector2(b.pos(i).x - ap.x, b.pos(i).z - ap.z).length()
				if d < bd:
					bd = d
					best = i
			out[best] = 1.0
			# a second window of the same room (close to the first)
			for i: int in g:
				if i != best and Vector2(b.pos(i).x - ap.x, b.pos(i).z - ap.z).length() < bd + 1.2 and b.pos(i).distance_to(b.pos(best)) < 4.5:
					out[i] = 1.0
					break
		else:
			out[g[_hash3(b.id, s, room) % g.size()]] = 1.0
	if awake >= 3:
		var g0: PackedInt32Array = glass_by_storey.get(0, glass_by_storey.values()[0])
		var extra: int = g0[_hash3(b.id, 0, 77) % g0.size()]
		if not out.has(extra):
			out[extra] = 0.6
	return out


## Furniture typical of a room type on storey [param s] (deterministic pick), or -1.
static func _room_anchor(b: SimBuilding, s: int, room: int) -> int:
	var cands := PackedInt32Array()
	for i: int in b.count():
		if not b.is_interior(i) or storey_of(b.pos(i).y) != s:
			continue
		var k: int = b.kind(i)
		var m: int = b.material(i)
		var ok: bool = false
		match room:
			1, 10:
				ok = k == SimBuilding.KIND_SOFA
			2, 8:
				ok = k == SimBuilding.KIND_FIXTURE and (m == MaterialLibrary.Mat.METAL_SHEET or m == MaterialLibrary.Mat.STEEL)
			3:
				ok = k == SimBuilding.KIND_TABLE and b.size(i).y > 0.6 and b.size(i).x >= 1.1
			4, 5:
				ok = k == SimBuilding.KIND_BED
			6, 7:
				ok = k == SimBuilding.KIND_FIXTURE and m == MaterialLibrary.Mat.CERAMIC
			9:
				ok = k == SimBuilding.KIND_TABLE and b.size(i).x < 1.3 and b.size(i).y > 0.6
			11:
				ok = k == SimBuilding.KIND_CABINET and m == MaterialLibrary.Mat.STEEL
			ROOM_HALL:
				ok = k == SimBuilding.KIND_STAIR
		if ok:
			cands.append(i)
	if cands.is_empty():
		return -1
	return cands[_hash3(b.id, s, room) % cands.size()]


static func _hash3(a: int, b: int, c: int) -> int:
	return absi(hash([a, b, c]))


func is_door_open(building: int, comp: int) -> bool:
	return _door_swing(dkey(building, comp)) > 0.5


## Debris handed back by the pool (cap): render it static at its pose.
func on_debris_released(building: int, comp: int, xf: Transform3D) -> void:
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return
	var c: BChunk = _chunks[key]
	var corner: Vector3 = Vector3(c.key.x * 64.0, 0.0, c.key.y * 64.0) - origin
	c.debris_pose[dkey(building, comp)] = Transform3D(Basis.IDENTITY, -corner) * xf
	c.dirty = true


## Debris settled: remember the pose locally so a rebuild before the core's
## re-issue renders it correctly.
func on_debris_settled(building: int, comp: int, xf: Transform3D) -> void:
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return
	var c: BChunk = _chunks[key]
	var corner: Vector3 = Vector3(c.key.x * 64.0, 0.0, c.key.y * 64.0) - origin
	c.debris_pose[dkey(building, comp)] = Transform3D(Basis.IDENTITY, -corner) * xf


## Visible static instance count of a component (tests): 0 when hidden.
func visible_instances(building: int, comp: int) -> int:
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return 0
	var c: BChunk = _chunks[key]
	for bi: int in c.buildings.size():
		if c.buildings[bi].id != building:
			continue
		var k: int = ckey(bi, comp)
		if c.hidden.has(k):
			return 0
		return (c.slots.get(k, PackedInt32Array()) as PackedInt32Array).size()
	return 0


## Has an enabled collision shape (tests).
func has_collision(building: int, comp: int) -> bool:
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return false
	var c: BChunk = _chunks[key]
	for bi: int in c.buildings.size():
		if c.buildings[bi].id == building:
			var k: int = ckey(bi, comp)
			return c.body.is_valid() and c.shape_of.has(k) and not c.disabled.has(k)
	return false


## Destroys one component as a decisive tool hit would (tests, tools without a ray).
func destroy_component(building: int, comp: int, impulse: Vector3 = Vector3.ZERO) -> bool:
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return false
	var c: BChunk = _chunks[key]
	for bi: int in c.buildings.size():
		if c.buildings[bi].id == building:
			if comp < 0 or comp >= c.buildings[bi].count() or c.buildings[bi].states[comp] >= STATE_DETACHED:
				return false
			_destroy_local(c, bi, comp, impulse, true)
			return true
	return false


## Nearest loaded building to a local position (by origin), or null.
func nearest_building(local_pos: Vector3) -> SimBuilding:
	var best: SimBuilding = null
	var bd: float = INF
	for b: SimBuilding in buildings():
		var p: Vector3 = b.to_relative(Vector3.ZERO, origin.x, origin.y, origin.z)
		var d: float = Vector2(p.x - local_pos.x, p.z - local_pos.z).length()
		if d < bd:
			bd = d
			best = b
	return best


## Settled pose of a detached component as known to this client (DEBRIS
## section or a local settle report): [world position (f64 x,y,z), Quaternion],
## or [] when unknown.
func debris_world_pose(building: int, comp: int) -> Array:
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return []
	var c: BChunk = _chunks[key]
	var dk: String = dkey(building, comp)
	if not c.debris_pose.has(dk):
		return []
	var xf: Transform3D = c.debris_pose[dk]
	return [PackedFloat64Array([c.key.x * 64.0 + xf.origin.x, xf.origin.y, c.key.y * 64.0 + xf.origin.z]), xf.basis.get_rotation_quaternion()]


## A raycast-like hit on a component's collision shape (tests, scripted tools).
func hit_for(building: int, comp: int) -> Dictionary:
	var key: Variant = _bld_chunk.get(building)
	if key == null:
		return {}
	var c: BChunk = _chunks[key]
	for bi: int in c.buildings.size():
		if c.buildings[bi].id == building:
			var k: int = ckey(bi, comp)
			if c.body.is_valid() and c.shape_of.has(k):
				return {"collider": self, "rid": c.body, "shape": int(c.shape_of[k]), "position": component_transform(c, c.buildings[bi], comp).origin}
	return {}
