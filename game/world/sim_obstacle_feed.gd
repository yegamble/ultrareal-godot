class_name SimObstacleFeed
extends Node
## Tells the core where the player's body and nearby large props are
## (Obstacles 0x0E, core wave 3) so residents walk around them or wait.
##
## Each message replaces the core's set. A new set is sent when an entry
## appeared or disappeared, when any entry moved more than [member min_move_m]
## since it was last reported, or (for smaller moves) at most every
## [member interval_s]: so every 0.2 s while something moves, and once more
## after it stops. In free flight the body is not on the ground and is left
## out (the core would ignore it by height anyway). The set is cleared when
## nothing is left to report.

const PLAYER_KEY: int = -1
## The core uses at most 32 entries.
const MAX_ENTRIES: int = 32

var client: SimClient
var world: SimWorld
## The player's body (feet at its origin). A [PlayerController] supplies its
## capsule and camera mode; any other Node3D uses the default size.
var player: Node3D
var min_move_m: float = 0.25
var interval_s: float = 0.2
## Props within this distance of the player (horizontal) are reported.
var prop_radius_m: float = 24.0
## A prop is "large" when its bounding circle has at least this radius and it
## is at least [member min_prop_height_m] tall (wheelie bins, benches,
## barbecues, bicycles; not footballs or watering cans).
var min_prop_radius_m: float = 0.3
var min_prop_height_m: float = 0.5
## How often the prop scan runs (s); the player is checked every tick.
var prop_scan_s: float = 0.2

var stat_sent: int = 0
## Entries in the last message sent.
var last_count: int = 0

var _keys := PackedInt64Array()
var _kinds := PackedByteArray()
var _pos := PackedFloat64Array()
var _radius := PackedFloat32Array()
var _height := PackedFloat32Array()
# Last sent set: key -> PackedFloat64Array world base position.
var _sent: Dictionary = {}
var _last_t: float = -1e9
var _props_t: float = -1e9
# Cached prop entries from the last scan (same layout as the message arrays).
var _prop_keys := PackedInt64Array()
var _prop_pos := PackedFloat64Array()
var _prop_radius := PackedFloat32Array()
var _prop_height := PackedFloat32Array()


func _physics_process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_physics_process_body(delta)
	FrameProbe.end(&"sim_obstacle_feed.phys", t0)


func _physics_process_body(_delta: float) -> void:
	if client == null or world == null or player == null or not client.is_ready():
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if now - _props_t >= prop_scan_s:
		_props_t = now
		_scan_props()
	_collect()
	if not due(now):
		return
	_send(now)


## True when the collected set differs from the last one sent enough to send it.
func due(now: float) -> bool:
	if _keys.size() != _sent.size():
		return true
	var small: bool = false
	for i: int in _keys.size():
		var last: Variant = _sent.get(_keys[i])
		if last == null:
			return true
		var d: float = _dist(_pos, i, last as PackedFloat64Array)
		if d > min_move_m:
			return true
		if d > 0.01:
			small = true
	return small and now - _last_t >= interval_s


func _dist(pos: PackedFloat64Array, i: int, last: PackedFloat64Array) -> float:
	var dx: float = pos[i * 3] - last[0]
	var dy: float = pos[i * 3 + 1] - last[1]
	var dz: float = pos[i * 3 + 2] - last[2]
	return sqrt(dx * dx + dy * dy + dz * dz)


func _player_reported() -> bool:
	if not player.is_inside_tree():
		return false
	var pc := player as PlayerController
	return pc == null or pc.mode != PlayerController.CameraMode.FREE_FLIGHT


func _collect() -> void:
	_clear_collected()
	if _player_reported():
		var w: PackedFloat64Array = world.local_to_world(player.global_position)
		var pc := player as PlayerController
		var r: float = 0.3
		var h: float = 1.78
		if pc != null and pc.capsule != null:
			r = pc.capsule.radius
			h = pc.capsule.height
		_add(PLAYER_KEY, SimProto.OBSTACLE_PLAYER, w[0], w[1], w[2], r, h)
	for i: int in _prop_keys.size():
		if _keys.size() >= MAX_ENTRIES:
			break
		_add(_prop_keys[i], SimProto.OBSTACLE_BODY, _prop_pos[i * 3], _prop_pos[i * 3 + 1], _prop_pos[i * 3 + 2], _prop_radius[i], _prop_height[i])


func _clear_collected() -> void:
	_keys.clear()
	_kinds.clear()
	_pos.clear()
	_radius.clear()
	_height.clear()


func _add(key: int, kind: int, x: float, y: float, z: float, r: float, h: float) -> void:
	_keys.append(key)
	_kinds.append(kind)
	_pos.append(x)
	_pos.append(y)
	_pos.append(z)
	_radius.append(r)
	_height.append(h)


func _scan_props() -> void:
	_prop_keys.clear()
	_prop_pos.clear()
	_prop_radius.clear()
	_prop_height.clear()
	if world.props == null or not player.is_inside_tree():
		return
	var centre: Vector3 = player.global_position
	var cand: Array = []
	for id: int in world.props.ids():
		var b: SimBody = world.props.get_prop(id)
		if b == null or not b.is_inside_tree():
			continue
		var e: Array = SimObstacleFeed.prop_entry(b.global_transform, b.size)
		if e.is_empty() or float(e[1]) < min_prop_radius_m or float(e[2]) < min_prop_height_m:
			continue
		var base: Vector3 = e[0]
		var d: float = Vector2(base.x - centre.x, base.z - centre.z).length()
		if d > prop_radius_m:
			continue
		cand.append([d, id, base, e[1], e[2]])
	cand.sort_custom(func(u: Array, v: Array) -> bool: return u[0] < v[0] or (u[0] == v[0] and u[1] < v[1]))
	for c: Array in cand:
		if _prop_keys.size() >= MAX_ENTRIES - 1:
			break
		var w: PackedFloat64Array = world.local_to_world(c[2])
		_prop_keys.append(int(c[1]))
		_prop_pos.append_array(w)
		_prop_radius.append(minf(float(c[3]), 10.0))
		_prop_height.append(minf(float(c[4]), 20.0))


## Upright cylinder around a box of [param size] at [param xf] (local
## coordinates): [base centre Vector3, radius, height], from the world-space
## bounding box of the rotated box (a bin knocked over is wide and low).
## Empty for a degenerate size.
static func prop_entry(xf: Transform3D, size: Vector3) -> Array:
	if size.x <= 0.0 or size.y <= 0.0 or size.z <= 0.0:
		return []
	var box: AABB = xf * AABB(-size * 0.5, size)
	var c: Vector3 = box.get_center()
	var r: float = Vector2(box.size.x, box.size.z).length() * 0.5
	return [Vector3(c.x, box.position.y, c.z), r, box.size.y]


func _send(now: float) -> void:
	if client != null:
		client.send_frame(SimProto.encode_obstacles(0, _kinds, _pos, _radius, _height))
	_sent.clear()
	for i: int in _keys.size():
		_sent[_keys[i]] = _pos.slice(i * 3, i * 3 + 3)
	_last_t = now
	last_count = _keys.size()
	stat_sent += 1
