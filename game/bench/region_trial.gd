extends SceneTree
## R2 functional check. Run once per transport and seed on a regiontrial build.
## Godot --headless --fixed-fps 8 --path game -s res://bench/region_trial.gd \
##   -- --sim-transport=ipc seed=7 [--routes-only|--map-only] </dev/null
## For windowed maps use tools/region_trial.sh --map-only capture=/absolute/path
## Use scratch HOME or --log-file and ULTRAREAL_SAVE_ROOT per AGENTS.md.
## Fixed FPS accelerates wall time. Jolt still steps at the world's tick rate.

const Trial = preload("res://bench/region_session.gd")
const MapCheck = preload("res://bench/region_map_check.gd")

## Only the directional stick is scripted. The player keeps the game capsule,
## controller, acceleration, gravity, step climbing and collision mask.
class Walker extends PlayerController:
	var stick := Vector2.ZERO
	var drift: float = 0.0

	func _move_input() -> Vector2:
		return stick

	func rebase(shift: Vector3) -> void:
		var before: Vector3 = global_position
		super.rebase(shift)
		var dx: float = float(global_position.x) + shift.x - before.x
		var dy: float = float(global_position.y) + shift.y - before.y
		var dz: float = float(global_position.z) + shift.z - before.z
		drift = sqrt(dx * dx + dy * dy + dz * dz)

var session := Trial.new()
var world: SimWorld
var player: Walker
var _saves_dir: String
var _last_pos: PackedFloat64Array
var _shifts: int = 0
var _ticks: int = 0
var _max_drift: float = 0.0


func _initialize() -> void:
	_saves_dir = BenchUtil.isolate_saves()
	BenchUtil.keep_window_drawable()
	_run.call_deferred()


func _finalize() -> void:
	BenchUtil.cleanup_saves(_saves_dir)


func _run() -> void:
	var seed_dec: String = "7"
	var routes_only: bool = false
	var map_only: bool = false
	var capture: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("seed="):
			seed_dec = arg.trim_prefix("seed=")
		elif arg == "--routes-only":
			routes_only = true
		elif arg == "--map-only":
			map_only = true
		elif arg.begins_with("capture="):
			capture = arg.trim_prefix("capture=")
		elif not arg.begins_with("--sim-transport="):
			print("REGION FAIL unexpected argument " + arg)
			quit(1)
			return
	if (map_only and routes_only) or (not capture.is_empty() and (
			not map_only or not capture.is_absolute_path() or DisplayServer.get_name() == "headless")):
		print("REGION FAIL use --map-only for maps and a window with an absolute capture path for images")
		quit(1)
		return
	if map_only:
		root.disable_3d = true
	var scope: String = "routes" if routes_only else "routes+player"
	var ok: bool = await session.open(self, SimClient.preferred_transport(), seed_dec)
	if map_only:
		scope = "map"
		if ok:
			world = SimWorld.new()
			root.add_child(world)
			world.setup(session.client, session.info, session.config)
			ok = await MapCheck.run(self, world, session.sites, capture)
	else:
		if ok:
			ok = await _negative_routes()
		if ok and not routes_only:
			ok = await _traverse()
			Input.action_release("sprint")
	if not await session.close():
		ok = false
	await Trial.dispose_world(self, world)
	print("REGION %s scope=%s" % ["PASS" if ok else "FAIL", scope])
	quit(0 if ok else 1)


func _negative_routes() -> bool:
	var c: SimClient = session.client
	var a: Array = session.sites[0].walk_xz_m
	for bad: String in ["unknown mode", "nonfinite", "distant"]:
		var req: int = c.next_req()
		var x: float = NAN if bad == "nonfinite" else (4096.0 if bad == "distant" else a[0])
		c.send_frame(SimProto.encode_get_route(req, x, a[1], a[0], a[1], 1 if bad == "unknown mode" else 0))
		var m: Dictionary = await c.wait_reply(req)
		if m.get("ok", true) or m.get("error", "") == "" or m.has("decode_error"):
			return _fail("invalid reply to " + bad)
		print("REGION rejected %s: %s" % [bad, m.error])
	return true


# The first crossing can leave the spawn chunk before the next build
# finishes in accelerated headless runs. Warm the neighbouring ground once.
# From the first step onward missing collision or height fails the walk.
func _spawn_ready(pos: Vector3) -> bool:
	var chunk: Vector2i = world.chunk_of_local(pos)
	for dz: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if not world.terrain.get_body(chunk.x + dx, chunk.y + dz).is_valid():
				return false
	return world.buildings.building_count() > 0 and world.buildings.pending_count() == 0 and world._queue.is_empty()


func _traverse() -> bool:
	if ProjectSettings.get_setting("physics/3d/physics_engine") != "Jolt Physics":
		return _fail("Jolt required")
	world = SimWorld.new()
	root.add_child(world)
	world.setup(session.client, session.info, session.config)
	world.load_radius = 192.0
	world.rebase_distance = 256.0
	# Fixed-FPS runs cover metres faster than the wall clock. Keep the
	# usual movement threshold, with no extra 200 ms wall-clock throttle.
	session.client.viewer_min_interval_ms = 0
	var sp: PackedFloat64Array = world.spawn_world
	var start := Node3D.new()
	world.add_child(start)
	start.position = world.world_to_local(sp[0], sp[1], sp[2])
	world.viewer = start
	var deadline: int = Time.get_ticks_msec() + 90000
	while not _spawn_ready(start.position):
		if Time.get_ticks_msec() > deadline or not session.client.is_ready():
			return _fail("spawn did not stream: " + world.summary())
		await process_frame
	player = Walker.new()
	player.world = SimInteraction.new(world)
	player.show_body = false
	player.position = start.position + Vector3.UP * 0.2
	world.add_child(player)
	world.viewer = player
	start.queue_free()
	for i: int in Engine.physics_ticks_per_second:
		await physics_frame
	if not player.is_on_floor() or not world.has_ground_collision(player.position):
		return _fail("player failed to land on the streamed spawn")
	_last_pos = world.local_to_world(player.position)
	var trip: PackedInt32Array = session.itinerary
	print("REGION start=%s hz=%d" % [str(_last_pos), Engine.physics_ticks_per_second])
	world.origin_shifted.connect(_on_shift)
	Input.action_press("sprint")
	for leg: int in range(1, trip.size()):
		var pair := Vector2i(trip[leg - 1], trip[leg])
		if not await _walk(pair, session.routes[pair].points):
			return false
	if _shifts == 0 or _max_drift > 0.02 or world.stat_drops == 0:
		return _fail("expected a continuous journey with chunk drops and precise origin shifts")
	print("REGION floor_ticks=%d rebases=%d worst_drift_m=%.7f chunks=%d drops=%d" % [
		_ticks, _shifts, _max_drift, session.client.stat_chunks, world.stat_drops])
	return true


func _on_shift(shift: Vector3) -> void:
	var pos: PackedFloat64Array = world.local_to_world(player.global_position)
	# SimWorld emits after the physics step. The next physics_frame checks
	# displacement including movement, so isolate rebase drift here instead.
	_shifts += 1
	_max_drift = maxf(_max_drift, player.drift)
	print("REGION rebase=%d step=%d shift=%s pos=%s drift_m=%.7f" % [_shifts, _ticks, str(shift), str(pos), player.drift])


func _walk(pair: Vector2i, points: PackedFloat64Array) -> bool:
	var hz: int = Engine.physics_ticks_per_second
	var first_tick: int = _ticks
	var node: int = 0
	var last_node_tick: int = _ticks
	var max_error: float = 0.0
	while node * 3 < points.size():
		var j: int = node * 3
		var delta := Vector2(points[j] - _last_pos[0], points[j + 2] - _last_pos[2])
		if delta.length() <= 0.04:
			max_error = maxf(max_error, delta.length())
			node += 1
			last_node_tick = _ticks
			continue
		# Brake at each node. No look-ahead, corner cutting or waypoint skips.
		player.stick = (delta / (player.run_speed * 0.07)).limit_length()
		await physics_frame
		_ticks += 1
		var pos: PackedFloat64Array = world.local_to_world(player.position)
		var step := Vector2(pos[0] - _last_pos[0], pos[2] - _last_pos[2])
		var h: float = world.terrain.height_at(player.position.x, player.position.z)
		if not session.client.is_ready() or not player.is_on_floor() or player.swimming or player.stat_nonfinite_resets > 0 \
				or not world.has_ground_collision(player.position) or not is_finite(h) or absf(h - pos[1]) > 0.35 \
				or step.length() > player.run_speed / hz + 0.02 or absf(pos[1] - _last_pos[1]) > player.step_height + 0.02 \
				or _ticks - last_node_tick > 10 * hz:
			return _fail("link=%s node=%d target=%s pos=%s ground=%.5f contact=%s step=%.6f" % [
				str(pair), node, str(points.slice(j, j + 3)), str(pos), h, player.is_on_floor(), step.length()])
		_last_pos = pos
		if _ticks % (hz * 10) == 0:
			print("REGION step=%d link=%s node=%d pos=%s floor=%s" % [
				_ticks, str(pair), node, str(pos), str(player.get_floor_normal())])
	var dst := Vector3(points[-3] - _last_pos[0], points[-2] - _last_pos[1], points[-1] - _last_pos[2])
	print("REGION arrived=%s nodes=%d floor_ticks=%d pos=%s destination_m=%.5f max_node_xz_m=%.5f" % [
		str(pair), node, _ticks - first_tick, str(_last_pos), dst.length(), max_error])
	return dst.length() <= 1.0 and _ticks > first_tick


static func _fail(reason: String) -> bool:
	print("REGION FAIL " + reason)
	return false
