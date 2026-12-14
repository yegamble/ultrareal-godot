extends SceneTree
## R2 evidence, from the same tagged session and exact walks as region_trial.
## Only the camera moves here. The separate player test must pass on Jolt.

const Session := preload("res://bench/region_session.gd")
const FPS: int = 6
const STEP_M: float = 3.0 / FPS

var session := Session.new()
var w: SimWorld
var cam: Camera3D
var feed: SimMapFeed
var map_view: MapView
var out: String
var manifest: FileAccess
var saves: String
var transport: String
var seed_dec: String = "7"
var stills: bool = false


func _initialize() -> void:
	saves = BenchUtil.isolate_saves()
	BenchUtil.keep_window_drawable()
	root.disable_3d = true
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("capture="):
			out = a.trim_prefix("capture=")
		elif a.begins_with("seed="):
			seed_dec = a.trim_prefix("seed=")
		elif a.begins_with("--sim-transport="):
			transport = a.trim_prefix("--sim-transport=")
		elif a == "--stills":
			stills = true
	_run.call_deferred()


func _run() -> void:
	if not out.is_absolute_path() or DisplayServer.get_name() == "headless":
		push_error("Windowed run with capture=/absolute/path required")
		quit(1)
		return
	manifest = FileAccess.open(out.path_join("frames.jsonl"), FileAccess.WRITE)
	if manifest == null:
		quit(1)
		return
	root.get_node("Settings").apply_preset(2, false)
	var ok: bool = await session.open(self, transport, seed_dec)
	if ok:
		ok = await _record()
	root.disable_3d = true
	if not await session.close():
		ok = false
	await Session.dispose_world(self, w)
	manifest.close()
	print("REGION capture ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _record() -> bool:
	w = SimWorld.new()
	root.add_child(w)
	cam = Camera3D.new()
	w.add_child(cam)
	cam.current = true
	cam.fov = 70.0
	cam.far = 6000.0
	w.setup(session.client, session.info, session.config)
	w.viewer = cam
	cam.global_position = w.world_to_local(w.spawn_world[0], w.spawn_world[1] + 2.0, w.spawn_world[2])
	map_view = MapView.new()
	root.add_child(map_view)
	map_view.hide()
	feed = SimMapFeed.new()
	root.add_child(feed)
	feed.setup(w, map_view)
	session.client.env_control({"weather": "clear", "time_scale": 120.0})
	if not await feed.request_overview(120000):
		return false
	for i: int in 60:
		await process_frame
	session.client.env_control({"set_day_of_year": 171.0, "set_time_of_day_h": 10.5, "time_scale": 0.0})
	if map_view.roads.size() != feed.overview.roads.size() or map_view.markers.size() != session.sites.size():
		push_error("Map lost regional road or site metadata")
		return false
	var junctions: PackedVector2Array = _junctions(feed.overview)
	print("REGION junctions ", junctions, " buildings ", feed.overview.buildings.size())
	if junctions.size() < 3 or feed.overview.buildings.size() < 3:
		return false
	for i: int in junctions.size():
		var q: Vector2 = junctions[i]
		if not await _stream(q):
			return false
		var focus: Vector3 = w.world_to_local(q.x, 0.0, q.y)
		focus.y = w.terrain.height_at(focus.x, focus.z)
		if not is_finite(focus.y):
			return false
		# Reproduce the original oblique review at the obstructed junction.
		if i == 1 and stills:
			cam.global_position = focus + Vector3(-32, 54, 48)
			cam.look_at(focus)
			if not await _warm() or not await _save("sightline"):
				return false
			root.disable_3d = true
		# Use the same steeper view at every junction, including tall forest.
		cam.global_position = focus + Vector3(-9, 54, 15)
		cam.look_at(focus)
		if not await _warm() or not await _save("junction-%02d" % i):
			return false
		root.disable_3d = true
		if i == 2 and not stills:
			var eye: Vector3 = cam.global_position + w.origin
			var prior: Vector3 = w.origin
			w.set_origin_world(prior.x + 128.0, prior.z - 64.0)
			if w.origin == prior or (cam.global_position + w.origin).distance_to(eye) > 0.02:
				push_error("Rebase moved the camera")
				return false
			if not await _warm() or not await _save("rebase"):
				return false
			root.disable_3d = true
		if i == 0:
			map_view.follow_player = false
			map_view.center = Vector2.ZERO
			map_view.meters_per_px = 4.8
			map_view.show()
			for frame: int in 5:
				await process_frame
			if not await _save("map"):
				return false
			map_view.hide()
	if stills:
		return true
	for leg: int in 2:
		var i: int = leg * 2 if session.itinerary[2] == 0 else leg
		var key := Vector2i(session.itinerary[i], session.itinerary[i + 1])
		if not await _approach(leg, session.routes[key].points):
			return false
	return true


# Each branch begins at an existing junction. Also include contacts at far
# ends. Read these from the final overview instead of assuming site centres.
func _junctions(m: Dictionary) -> PackedVector2Array:
	var found := PackedVector2Array()
	var offset := Vector2(m.x0, m.z0)
	for i: int in m.roads.size():
		var pts: PackedFloat32Array = m.roads[i].pts
		for k: int in [0, pts.size() - 2]:
			var p := Vector2(pts[k], pts[k + 1])
			if found.has(p + offset):
				continue
			for j: int in i:
				var other: PackedFloat32Array = m.roads[j].pts
				for v: int in range(2, other.size(), 2):
					var a := Vector2(other[v - 2], other[v - 1])
					var b := Vector2(other[v], other[v + 1])
					if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) < 0.02:
						found.append(p + offset)
						break
				if found.has(p + offset):
					break
	return found


func _stream(q: Vector2) -> bool:
	root.disable_3d = true
	cam.global_position = w.world_to_local(q.x, 10, q.y)
	var until: int = Time.get_ticks_msec() + 180000
	var stable: int = 0
	var last: int = -1
	while Time.get_ticks_msec() < until:
		await process_frame
		var count: int = w.terrain.loaded_keys().size()
		var clear: bool = count == last and count >= 9 and w.has_ground_collision(cam.global_position)
		clear = clear and w.terrain.pending_count() == 0 and w.buildings.pending_count() == 0 and w._queue.is_empty()
		clear = clear and w.water.pending_count() == 0 and w.vegetation.pending_builds() == 0 and session.client.stat_inbox == 0
		stable = stable + 1 if clear else 0
		last = count
		if stable >= 24:
			print("REGION streamed ", q, " ", w.summary())
			return true
	push_error("Stream timeout at %s" % str(q))
	return false


func _warm() -> bool:
	for i: int in 20:
		await process_frame
	if w.last_env == null or floori(w.last_env.day_of_year) != 171 or absf(w.last_env.time_of_day_h - 10.5) > 0.001:
		push_error("Regional lighting mismatch")
		return false
	w.env.snap_state(w.last_env)
	root.disable_3d = false
	for i: int in 4:
		await RenderingServer.frame_post_draw
	return true


# Cross the first chunk seam on a direct walk that has room for a full
# approach and follow-through. Sample by arc length, including bent legs.
func _approach(leg: int, path: PackedFloat64Array) -> bool:
	var points := PackedVector3Array()
	var distances := PackedFloat64Array()
	var at: float = -1.0
	for i: int in range(0, path.size(), 3):
		var p := Vector3(path[i], path[i + 1], path[i + 2])
		var s: float = 0.0
		if not points.is_empty():
			var prev: Vector3 = points[-1]
			s = distances[-1] + prev.distance_to(p)
			if at < 0.0 and s > 65.0 and _key(prev) != _key(p):
				at = s
		points.append(p)
		distances.append(s)
	if at < 0.0 or at + 30 > distances[-1]:
		return false
	var start: Vector3 = _point(points, distances, at - 16.0)
	if not await _stream(Vector2(start.x, start.z)):
		return false
	var first: Vector2i = _key(start)
	var crossed: bool = false
	var last_hash: String = ""
	var previous: int = -1
	for i: int in 10 * FPS + 1:
		var s: float = at - 16.0 + i * STEP_M
		var p: Vector3 = _point(points, distances, s)
		var aim: Vector3 = _point(points, distances, s + 12.0)
		cam.global_position = p - w.origin + Vector3.UP * 1.7
		cam.look_at(aim - w.origin + Vector3.UP * 1.55)
		if i == 0 and not await _warm():
			return false
		crossed = crossed or _key(p) != first
		var label: String = "link-%d-%03d" % [leg, i]
		if not w.has_ground_collision(cam.global_position) or not await _save(label, float(i) / FPS):
			return false
		var drawn: int = Engine.get_frames_drawn()
		if i > 0 and drawn != previous + 1:
			push_error("Nonconsecutive drawn frame " + label)
			return false
		previous = drawn
		var digest: String = FileAccess.get_sha256(out.path_join(label + ".png"))
		if digest == last_hash:
			push_error("Repeated frame " + label)
			return false
		last_hash = digest
	return crossed


func _key(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / 64.0), floori(p.z / 64.0))


func _point(pts: PackedVector3Array, distances: PackedFloat64Array, s: float) -> Vector3:
	var i: int = distances.bsearch(s)
	return pts[i - 1].lerp(pts[i], inverse_lerp(distances[i - 1], distances[i], s))


func _save(label: String, seconds: float = -1.0) -> bool:
	var img: Image = await BenchUtil.capture(self, 180.0)
	var file: String = out.path_join(label + ".png")
	if img == null or img.get_size() != BenchUtil.RENDER_SIZE or img.save_png(file) != OK:
		push_error("Frame capture failed " + label)
		return false
	var pos: Vector3 = cam.global_position + w.origin
	manifest.store_line(JSON.stringify({"file": label + ".png", "path_time_s": seconds,
		"seed": seed_dec, "transport": session.client.transport_name, "core": session.client.hello.core_version,
		"eye": str(pos), "forward": str(-cam.global_basis.z), "origin": str(w.origin), "rebases": w.stat_rebases,
		"fov": cam.fov, "day": w.last_env.day_of_year, "hour": w.last_env.time_of_day_h,
		"preset": root.get_node("Settings").get_i("preset"), "scale": root.scaling_3d_scale,
		"radius": w.load_radius, "size": str(img.get_size()), "drawn": Engine.get_frames_drawn(),
		"elapsed_ms": Time.get_ticks_msec(), "driver": RenderingServer.get_current_rendering_method()}))
	manifest.flush()
	print("REGION saved ", label, " ", pos)
	return true


func _finalize() -> void:
	BenchUtil.cleanup_saves(saves)
