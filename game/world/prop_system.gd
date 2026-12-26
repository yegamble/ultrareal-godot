class_name PropSystem
extends Node3D
## PROPS sections: free physical objects as pooled Jolt rigid bodies
## (SimBody), shape/size/mass/material from WorldInfo `prop_kinds`.
##
## Reconciliation by id (the core re-issues chunks after every event, also
## for changes this client reported): a prop already simulated keeps its body
## (only teleported when the authoritative pose differs and the body is
## asleep and not held); props missing from their chunk's PROPS are removed,
## unless the body has left that chunk (it will appear in the chunk it rests
## in). Moved props are reported with ObjectMoved when they come to rest, and
## while moving at most every [member moving_report_ms] (batched by SimClient
## into one ReportEvents per physics tick).
## Bodies wait (frozen) until terrain collision exists below them.

## A hard contact of a prop (audio).
signal body_hit(pos: Vector3, impulse_ns: float, material_id: int, role: int)

var world: SimWorld
var origin: Vector3 = Vector3.ZERO
var kinds: Array = []
var moving_report_ms: int = 2000
var min_move_m: float = 0.02
## Bodies the grab tool holds are not teleported by reconciliation.
var held: RigidBody3D

var _props: Dictionary = {}       # id -> SimBody
var _owner: Dictionary = {}       # id -> Vector2i (chunk whose PROPS last listed it)
var _pool: Array[SimBody] = []
var _waiting_ground: Dictionary = {}   # id -> frozen SimBody until terrain streams in
var _awake: Dictionary = {}       # id -> true
var _shapes: Dictionary = {}      # kind -> Shape3D
var _meshes: Dictionary = {}      # shape name -> Mesh
var stat_moved_reports: int = 0
var stat_spawned_reports: int = 0
var stat_removed_reports: int = 0
var _rng := RandomNumberGenerator.new()
var _sent: Dictionary = {}        # id -> PackedVector3Array of recently reported positions


## True when the core's pose is one this client reported earlier (a re-issue
## that crossed a newer report): not a reason to move the body back.
func _is_echo(id: int, p: Vector3) -> bool:
	for q: Vector3 in (_sent.get(id, PackedVector3Array()) as PackedVector3Array):
		if q.distance_to(p) < 0.01:
			return true
	return false


func _ready() -> void:
	_rng.randomize()


func count() -> int:
	return _props.size()


func get_prop(id: int) -> SimBody:
	return _props.get(id)


func ids() -> Array:
	return _props.keys()


func kind_names() -> PackedStringArray:
	var out := PackedStringArray()
	for k: Dictionary in kinds:
		out.append(str(k.get("name", "prop")).replace("_", " "))
	return out


## PROPS for chunk [param key] (present section = complete list for that chunk).
func set_chunk(key: Vector2i, ch: SimChunkData) -> void:
	var listed: Dictionary = {}
	for i: int in ch.prop_ids.size():
		var id: int = ch.prop_ids[i]
		listed[id] = true
		var xf := Transform3D(Basis(ch.prop_quat(i).normalized()), world.world_to_local(ch.prop_pos[i * 3], ch.prop_pos[i * 3 + 1], ch.prop_pos[i * 3 + 2]))
		var b: SimBody = _props.get(id)
		if b == null:
			b = _spawn(id, ch.prop_kinds[i], xf)
		elif b != held and b.sleeping and b.global_position.distance_to(xf.origin) > 0.05 and not _is_echo(id, xf.origin):
			b.global_transform = xf
			b.reset_physics_interpolation()
			b.sleeping = true
		_owner[id] = key
	for id: int in _props.keys():
		if listed.has(id) or _owner.get(id) != key:
			continue
		var b: SimBody = _props[id]
		var here: Vector2i = world.chunk_of_local(b.global_position)
		if here != key or b == held or not b.sleeping:
			_owner[id] = here   # left the chunk: expected in the chunk it rests in
			continue
		_release(id)


func drop_chunk(key: Vector2i) -> void:
	for id: int in _props.keys():
		if _owner.get(id) == key and _props[id] != held:
			var b: SimBody = _props[id]
			if not b.sleeping and not b.waiting_for_ground:
				_report_moved(id, b, false)
			_release(id)


func clear() -> void:
	for id: int in _props.keys():
		_release(id)


func _kind(k: int) -> Dictionary:
	return kinds[k] if k >= 0 and k < kinds.size() else {"shape": "box", "size": [0.5, 0.5, 0.5], "mass": 10.0, "material": 3}


func _spawn(id: int, kind: int, xf: Transform3D) -> SimBody:
	var kd: Dictionary = _kind(kind)
	var sz: Array = kd.get("size", [0.5, 0.5, 0.5])
	var size := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
	var shape_name: String = str(kd.get("shape", "box"))
	var mat: int = int(kd.get("material", 3))
	var b: SimBody
	if _pool.is_empty():
		b = SimBody.new()
		b.name = "Prop%d" % get_child_count()
		add_child(b)
		b.sleeping_state_changed.connect(_on_sleep.bind(b))
		b.emit_hits = true
		b.hit.connect(_on_body_hit)
	else:
		b = _pool.pop_back()
	b.configure(SimBody.Role.PROP, _shape(kind, shape_name, size), _mesh_for(kd, shape_name), size, MaterialLibrary.render_material(MaterialLibrary.prop_material_id(mat)),
		float(kd.get("mass", 10.0)), world.phys_material(mat))
	b.entity_id = id
	b.prop_kind = kind
	b.material_id = mat
	b.size = size
	b.impact_sink = world.buildings
	b.continuous_cd = minf(size.x, minf(size.y, size.z)) < 0.15
	# Rolling resistance (grass, soft ground): Jolt has none for round shapes.
	b.angular_damp = 0.8 if shape_name != "box" else 0.0
	b.global_transform = xf
	b.reset_physics_interpolation()
	b.last_report_pos = xf.origin
	b.sleeping = true
	if not world.has_ground_collision(xf.origin):
		_waiting_ground[id] = b
		b.waiting_for_ground = true
		b.freeze = true
	_props[id] = b
	return b


func _on_body_hit(b: SimBody, pos: Vector3, impulse_ns: float) -> void:
	if b.role != SimBody.Role.NONE:
		body_hit.emit(pos, impulse_ns, b.material_id, b.role)


func _release(id: int) -> void:
	var b: SimBody = _props.get(id)
	if b == null:
		return
	_waiting_ground.erase(id)
	_props.erase(id)
	_owner.erase(id)
	_sent.erase(id)
	_awake.erase(id)
	b.park()
	_pool.append(b)


func _on_sleep(b: SimBody) -> void:
	if b.role != SimBody.Role.PROP:
		return
	if b.sleeping:
		_awake.erase(b.entity_id)
		if b.global_position.distance_to(b.last_report_pos) > min_move_m:
			_report_moved(b.entity_id, b, true)
	else:
		_awake[b.entity_id] = true


func _report_moved(id: int, b: SimBody, sleeping: bool) -> void:
	if world.client == null:
		return
	var xf: Transform3D = b.global_transform.orthonormalized()
	var w: PackedFloat64Array = world.local_to_world(xf.origin)
	world.client.events.object_moved(id, w[0], w[1], w[2], xf.basis.get_rotation_quaternion(), sleeping)
	b.last_report_pos = xf.origin
	b.last_report_ms = Time.get_ticks_msec()
	var hist: PackedVector3Array = _sent.get(id, PackedVector3Array())
	hist.append(xf.origin)
	if hist.size() > 8:
		hist = hist.slice(hist.size() - 8)
	_sent[id] = hist
	stat_moved_reports += 1
	_owner[id] = world.chunk_of_local(xf.origin)


func _physics_process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_physics_process_body(delta)
	FrameProbe.end(&"prop_system.phys", t0)


func _physics_process_body(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	# Only streamed bodies awaiting collision need polling. Keep testing
	# their current positions across chunk corrections and origin shifts.
	if not _waiting_ground.is_empty():
		for id: int in _waiting_ground.keys():
			var pending: SimBody = _waiting_ground[id]
			if world.has_ground_collision(pending.global_position):
				_waiting_ground.erase(id)
				pending.waiting_for_ground = false
				pending.freeze = false
				pending.sleeping = true
	for id: int in _awake.keys():
		var b: SimBody = _props.get(id)
		if b == null:
			_awake.erase(id)
			continue
		if b.global_position.y < -5000.0:
			_release(id)   # fell out of the world
			continue
		if now - b.last_report_ms > moving_report_ms and b.global_position.distance_to(b.last_report_pos) > min_move_m:
			_report_moved(id, b, false)


## Place tool: spawns locally with a client-chosen runtime id (top bit set)
## and reports ObjectSpawned. Returns the id.
func spawn_new(kind: int, xf: Transform3D) -> int:
	var id: int = (1 << 63) | ((_rng.randi() & 0x3FFFFFFF) << 30) | (_rng.randi() & 0x3FFFFFFF)
	while _props.has(id):
		id += 1
	var b: SimBody = _spawn(id, kind, xf)
	_waiting_ground.erase(id)
	b.sleeping = false
	b.waiting_for_ground = false
	b.freeze = false
	_owner[id] = world.chunk_of_local(xf.origin)
	var w: PackedFloat64Array = world.local_to_world(xf.origin)
	world.client.events.object_spawned(id, kind, w[0], w[1], w[2], xf.basis.orthonormalized().get_rotation_quaternion())
	b.last_report_pos = xf.origin
	b.last_report_ms = Time.get_ticks_msec()
	stat_spawned_reports += 1
	return id


## Remove tool: ObjectRemoved + body gone.
func remove(id: int) -> void:
	if not _props.has(id):
		return
	world.client.events.object_removed(id)
	stat_removed_reports += 1
	_release(id)


func rebase(shift: Vector3) -> void:
	for id: int in _props:
		var b: SimBody = _props[id]
		var sl: bool = b.sleeping
		b.global_position -= shift
		b.last_report_pos -= shift
		if _sent.has(id):
			var hs: PackedVector3Array = _sent[id]
			for i: int in hs.size():
				hs[i] -= shift
			_sent[id] = hs
		b.reset_physics_interpolation()
		b.sleeping = sl


## Lifts sleeping props that a terrain change buried (re-issued chunk).
func lift_above_terrain(key: Vector2i) -> void:
	for id: int in _props:
		var b: SimBody = _props[id]
		if world.chunk_of_local(b.global_position) != key:
			continue
		var h: float = world.terrain.height_at(b.global_position.x, b.global_position.z)
		var bottom: float = b.global_position.y - b.size.y * 0.5
		if not is_nan(h) and bottom < h - 0.02:
			b.global_position.y += h - bottom + 0.01
			b.reset_physics_interpolation()
			b.sleeping = false


func _shape(kind: int, shape_name: String, size: Vector3) -> Shape3D:
	if _shapes.has(kind):
		return _shapes[kind]
	var s: Shape3D
	match shape_name:
		"sphere":
			var sp := SphereShape3D.new()
			sp.radius = size.x * 0.5
			s = sp
		"cylinder":
			var cy := CylinderShape3D.new()
			cy.radius = size.x * 0.5
			cy.height = size.y
			s = cy
		_:
			var bx := BoxShape3D.new()
			bx.size = size
			s = bx
	_shapes[kind] = s
	return s


## Per-kind procedural mesh (DetailMeshes, authored in the kind's box and
## scaled by its size like the collision shape), else a primitive.
func _mesh_for(kd: Dictionary, shape_name: String) -> Mesh:
	var v: int = DetailMeshes.prop_variant(str(kd.get("name", "")))
	if v >= 0:
		return BuildingShapes.mesh(v)
	return _mesh(shape_name)


func _mesh(shape_name: String) -> Mesh:
	if _meshes.has(shape_name):
		return _meshes[shape_name]
	var m: Mesh
	match shape_name:
		"sphere":
			var sm := SphereMesh.new()
			sm.radius = 0.5
			sm.height = 1.0
			sm.radial_segments = 16
			sm.rings = 8
			m = sm
		"cylinder":
			var cm := CylinderMesh.new()
			cm.top_radius = 0.5
			cm.bottom_radius = 0.5
			cm.height = 1.0
			cm.radial_segments = 16
			m = cm
		_:
			m = BuildingShapes.mesh(BuildingShapes.SHAPE_BOX)
	_meshes[shape_name] = m
	return m


## A resting box prop of 4-40 kg nearest to [param near], at least
## [param min_avoid] m from [param avoid] (tests and scripted runs pick one
## that falling debris will not hit). Null when none.
func find_pushable(near: Vector3, avoid: Vector3, min_avoid: float) -> SimBody:
	var best: SimBody = null
	for id: int in _props:
		var b: SimBody = _props[id]
		if b.waiting_for_ground or b.mass < 4.0 or b.mass > 40.0 or not (b.col.shape is BoxShape3D):
			continue
		if b.global_position.distance_to(avoid) < min_avoid:
			continue
		if best == null or b.global_position.distance_to(near) < best.global_position.distance_to(near):
			best = b
	return best
