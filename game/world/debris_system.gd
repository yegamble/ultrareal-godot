class_name DebrisSystem
extends Node3D
## Detached building components as pooled Jolt rigid bodies.
##
## - spawn_component: a component that lost support (StructuralUpdate state 2)
##   leaves the static batch and becomes a body (mass from the wire, friction /
##   restitution from WorldInfo materials). When it falls asleep the client
##   reports DebrisSettled with its world pose; the body stays (sleeping).
## - spawn_fragments: a destroyed component (state 3) or shattered glass
##   breaks into a few temporary pieces that are never reported and are
##   recycled a few seconds after they come to rest.
##
## Caps (per quality preset, Settings `debris_cap`): at most [member max_active]
## bodies are simulated at once. Policy when a new body needs a slot:
##   1. recycle the oldest temporary fragment;
##   2. otherwise freeze the oldest awake debris body where it is, reporting
##      DebrisSettled with that pose (it is "settled" from then on).
## Settled bodies are kept up to [member max_bodies]; beyond that the oldest
## settled body is handed back to the BuildingSystem, which renders it as a
## static instance at its reported pose (same as after a reload).

signal settled(building: int, component: int, xform: Transform3D)
signal released_to_static(building: int, component: int, xform: Transform3D)
## A hard contact of any debris body or fragment (audio).
signal body_hit(pos: Vector3, impulse_ns: float, material_id: int, role: int)

var world: SimWorld
var max_active: int = 64
var max_bodies: int = 256
## Debris that rests on something (in contact, barely moving) for this much
## SIMULATED time (physics steps x step length, not wall-clock) without Jolt
## putting it to sleep (jitter) is settled where it is. A body still falling,
## sliding or tumbling is never frozen by this timer, however slow the
## machine is; one that never comes to rest stays simulated (the
## [member max_active] cap still bounds the cost).
var max_awake_ms: int = 25000
## Fragments are recycled after resting this long, or this old (physics time).
var fragment_rest_ms: int = 4000
var fragment_max_ms: int = 15000
## "Resting" for the forced settle: in contact and slower than these.
var settle_max_speed: float = 0.5
var settle_max_spin: float = 1.0
var shrink: float = 0.985
## World fidelity (WorldInfo `fidelity`, SimWorld.apply_fidelity): pieces a
## destroyed component breaks into (-1 = by size, 0 = it vanishes) and
## continuous collision detection for every debris body.
var fragments_per_component: int = -1
var ccd_debris: bool = false

var _pool: Array[SimBody] = []
var _debris: Dictionary = {}          # "bid:comp" -> SimBody
var _fragments: Array[SimBody] = []
var stat_spawned: int = 0
var stat_settled_reports: int = 0
var stat_forced: int = 0
var stat_released_static: int = 0
var stat_rescued: int = 0


static func key_of(building: int, component: int) -> String:
	return "%d:%d" % [building, component]


func has_debris(building: int, component: int) -> bool:
	return _debris.has(key_of(building, component))


func get_debris(building: int, component: int) -> SimBody:
	return _debris.get(key_of(building, component))


func debris_count() -> int:
	return _debris.size()


func fragment_count() -> int:
	return _fragments.size()


func active_count() -> int:
	var n: int = 0
	for k: String in _debris:
		var b: SimBody = _debris[k]
		if not b.sleeping and not b.freeze:
			n += 1
	for b: SimBody in _fragments:
		if not b.sleeping:
			n += 1
	return n


func pooled_count() -> int:
	return _pool.size()


func _acquire() -> SimBody:
	_make_room()
	var b: SimBody
	if _pool.is_empty():
		b = SimBody.new()
		b.name = "Body%d" % get_child_count()
		add_child(b)
		b.emit_hits = true
		b.hit.connect(_on_body_hit)
	else:
		b = _pool.pop_back()
	return b


func _on_body_hit(b: SimBody, pos: Vector3, impulse_ns: float) -> void:
	if b.role != SimBody.Role.NONE:
		body_hit.emit(pos, impulse_ns, b.material_id, b.role)


func _make_room() -> void:
	if active_count() < max_active:
		_trim_settled()
		return
	if not _fragments.is_empty():
		_release_fragment(_fragments[0])
		return
	# Cap reached: freeze the oldest awake body, preferring one that already
	# rests on something over one still in the air.
	var oldest: SimBody = null
	var oldest_resting: SimBody = null
	for k: String in _debris:
		var b: SimBody = _debris[k]
		if b.sleeping or b.freeze:
			continue
		if oldest == null or b.spawned_ms < oldest.spawned_ms:
			oldest = b
		if is_resting(b) and (oldest_resting == null or b.spawned_ms < oldest_resting.spawned_ms):
			oldest_resting = b
	if oldest_resting != null:
		_force_settle(oldest_resting)
	elif oldest != null:
		_force_settle(oldest)
	_trim_settled()


func _trim_settled() -> void:
	while _debris.size() + _fragments.size() >= max_bodies:
		var oldest: SimBody = null
		var ok: String = ""
		for k: String in _debris:
			var b: SimBody = _debris[k]
			if not b.reported_settled:
				continue
			if oldest == null or b.spawned_ms < oldest.spawned_ms:
				oldest = b
				ok = k
		if oldest == null:
			return
		var xf: Transform3D = oldest.global_transform
		_debris.erase(ok)
		var bid: int = oldest.entity_id
		var comp: int = oldest.component
		_park(oldest)
		stat_released_static += 1
		released_to_static.emit(bid, comp, xf)


func _park(b: SimBody) -> void:
	b.park()
	_pool.append(b)


## Turns a component into a falling body at [param xf] (Godot local space,
## orthonormal) with full extents [param size].
func spawn_component(building: int, component: int, kind: int, material_id: int, size: Vector3, xf: Transform3D, mass_kg: float, impulse: Vector3 = Vector3.ZERO, sink: Node = null) -> SimBody:
	var k: String = key_of(building, component)
	if _debris.has(k):
		return _debris[k]
	var b: SimBody = _acquire()
	var shape_id: int = BuildingShapes.shape_for(kind, size)
	# Furniture and fixtures keep their detailed mesh while they fall (planar
	# doors would need their canonical frame: plain box).
	var mesh_id: int = shape_id if kind == SimBuilding.KIND_DOOR else BuildingShapes.render_shape(kind, size, material_id, mass_kg)
	b.configure(SimBody.Role.DEBRIS, _shape(shape_id, size * shrink), BuildingShapes.mesh(mesh_id), size, MaterialLibrary.render_material(MaterialLibrary.component_material_id(kind, material_id)),
		mass_kg, world.phys_material(material_id) if world != null else null)
	b.entity_id = building
	b.component = component
	b.material_id = material_id
	b.size = size
	b.shape_id = shape_id
	b.impact_sink = sink
	b.continuous_cd = ccd_debris or minf(size.x, minf(size.y, size.z)) < 0.1
	b.global_transform = xf
	b.reset_physics_interpolation()
	if impulse != Vector3.ZERO:
		b.apply_central_impulse(impulse)
	_debris[k] = b
	stat_spawned += 1
	return b


## Breaks a box of [param size] at [param xf] into 2-3 pieces per axis
## (glass: thin shards) that fly apart with [param impulse]. Temporary.
func spawn_fragments(xf: Transform3D, size: Vector3, material_id: int, impulse: Vector3, glass: bool, total_mass: float) -> int:
	var nx: int = 3 if size.x > 1.2 else 2
	var ny: int = 3 if size.y > 1.2 else 2
	var nz: int = 1 if size.z < 0.12 else 2
	if glass:
		nx = 3
		ny = 2
		nz = 1
	if fragments_per_component == 0:
		return 0
	if fragments_per_component > 0:
		var g: Vector3i = fragment_grid(size, fragments_per_component, glass)
		nx = g.x
		ny = g.y
		nz = g.z
	var piece := Vector3(size.x / nx, size.y / ny, size.z / nz)
	var count: int = nx * ny * nz
	var m: float = maxf(total_mass / count, 0.05)
	var made: int = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(xf.origin)
	for ix: int in nx:
		for iy: int in ny:
			for iz: int in nz:
				var local := Vector3((ix + 0.5) * piece.x - size.x * 0.5, (iy + 0.5) * piece.y - size.y * 0.5, (iz + 0.5) * piece.z - size.z * 0.5)
				var ps: Vector3 = piece * (rng.randf_range(0.55, 0.8) if glass else 0.92)
				var b: SimBody = _acquire()
				b.configure(SimBody.Role.FRAGMENT, _shape(BuildingShapes.SHAPE_BOX, ps), BuildingShapes.mesh(BuildingShapes.SHAPE_BOX), ps,
					MaterialLibrary.building_material(material_id), m, world.phys_material(material_id) if world != null else null)
				b.material_id = material_id
				b.continuous_cd = minf(ps.x, minf(ps.y, ps.z)) < 0.05
				var rot := Basis(Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5).normalized(), rng.randf_range(0.0, 0.4)) if glass else Basis.IDENTITY
				b.global_transform = Transform3D(xf.basis * rot, xf * local)
				b.reset_physics_interpolation()
				var spread: Vector3 = (xf.basis * local).normalized() * (0.6 if glass else 0.25)
				b.apply_central_impulse(impulse / count + spread * m)
				_fragments.append(b)
				made += 1
	stat_spawned += made
	return made


## Grid of about [param n] pieces: split the axis with the largest piece
## until there are enough (glass panes stay one piece thick).
static func fragment_grid(size: Vector3, n: int, glass: bool) -> Vector3i:
	var g := Vector3i.ONE
	while g.x * g.y * g.z < n:
		var px: float = size.x / g.x
		var py: float = size.y / g.y
		var pz: float = -1.0 if glass else size.z / g.z
		if px >= py and px >= pz:
			g.x += 1
		elif py >= pz:
			g.y += 1
		else:
			g.z += 1
	return g


func release_component(building: int, component: int) -> void:
	var k: String = key_of(building, component)
	var b: SimBody = _debris.get(k)
	if b != null:
		_debris.erase(k)
		_park(b)


## Releases every debris body of [param building] (chunk dropped). Sleeping,
## unreported bodies report their pose first so nothing is lost.
func release_building(building: int) -> void:
	for k: String in _debris.keys():
		var b: SimBody = _debris[k]
		if b.entity_id != building:
			continue
		if not b.reported_settled and b.sleeping:
			_report(b)
		_debris.erase(k)
		_park(b)


func release_all() -> void:
	for k: String in _debris.keys():
		_park(_debris[k])
	_debris.clear()
	for b: SimBody in _fragments:
		_park(b)
	_fragments.clear()


func rebase(shift: Vector3) -> void:
	for k: String in _debris:
		_shift(_debris[k], shift)
	for b: SimBody in _fragments:
		_shift(b, shift)


static func _shift(b: SimBody, shift: Vector3) -> void:
	var sl: bool = b.sleeping
	b.global_position -= shift
	b.reset_physics_interpolation()
	b.sleeping = sl


func _physics_process(delta: float) -> void:
	for k: String in _debris:
		var b: SimBody = _debris[k]
		if b.freeze:
			continue
		b.age_s += delta
		if b.sleeping:
			if not b.reported_settled:
				_report(b)
		else:
			if b.reported_settled:
				b.reported_settled = false   # woken up again: report the new rest pose later
				b.awake_s = 0.0
				b.rest_s = 0.0
			b.awake_s += delta
			b.rest_s = b.rest_s + delta if is_resting(b) else 0.0
			if b.rest_s * 1000.0 > max_awake_ms:
				_force_settle(b)
			else:
				_keep_above_ground(b)
	for i: int in range(_fragments.size() - 1, -1, -1):
		var f: SimBody = _fragments[i]
		f.age_s += delta
		if f.sleeping:
			f.asleep_s = maxf(f.asleep_s, 0.0) + delta
			if f.asleep_s * 1000.0 > fragment_rest_ms:
				_release_fragment(f)
				continue
		else:
			f.asleep_s = -1.0
		if f.age_s * 1000.0 > fragment_max_ms or f.global_position.y < -2000.0:
			_release_fragment(f)


## Physics state for a forced settle: touching something and barely moving
## (jittering in place instead of falling asleep).
func is_resting(b: SimBody) -> bool:
	return b.get_contact_count() > 0 and b.linear_velocity.length() < settle_max_speed and b.angular_velocity.length() < settle_max_spin


## A body pushed under the terrain (spawned overlapping it, or tunnelling)
## is put back on the surface instead of falling forever.
func _keep_above_ground(b: SimBody) -> void:
	if world == null or Engine.get_physics_frames() % 10 != (b.get_instance_id() % 10):
		return
	var p: Vector3 = b.global_position
	var h: float = world.terrain.height_at(p.x, p.z)
	if not is_nan(h) and p.y < h - maxf(b.size.y, 1.0):
		b.global_position = Vector3(p.x, h + b.size.length() * 0.5, p.z)
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		b.reset_physics_interpolation()
		stat_rescued += 1


func _release_fragment(f: SimBody) -> void:
	_fragments.erase(f)
	_park(f)


func _force_settle(b: SimBody) -> void:
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	b.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	b.freeze = true
	stat_forced += 1
	_report(b)


func _report(b: SimBody) -> void:
	b.reported_settled = true
	var xf: Transform3D = b.global_transform.orthonormalized()
	stat_settled_reports += 1
	if world != null and world.client != null:
		var w: PackedFloat64Array = world.local_to_world(xf.origin)
		world.client.events.debris_settled(b.entity_id, b.component, w[0], w[1], w[2], xf.basis.get_rotation_quaternion())
	settled.emit(b.entity_id, b.component, xf)


static var _shape_cache: Dictionary = {}


static func _shape(shape_id: int, size: Vector3) -> Shape3D:
	if shape_id == BuildingShapes.SHAPE_BOX:
		var bs := BoxShape3D.new()
		bs.size = size
		return bs
	var pts: PackedVector3Array = BuildingShapes.hull(shape_id).duplicate()
	for i: int in pts.size():
		pts[i] *= size
	var cs := ConvexPolygonShape3D.new()
	cs.points = pts
	return cs
