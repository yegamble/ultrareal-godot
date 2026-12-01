extends SceneTree
## The milestone flow on the real core in two separate Godot processes
## (windowed or headless):
##   play   <out_dir> <world>: create a persistent suburb world in the game
##          scene, explore (walk), knock out a house's front ground-floor
##          walls (collapse -> debris), push a prop, dig, save, screenshot,
##          quit through the scene (Shutdown -> Bye).
##   verify <out_dir> <world>: relaunch, load the world in the game scene,
##          compare with what play recorded, screenshot, quit.
## Writes <out_dir>/<phase>.json and prints MILESTONE lines. Exit code 0 = OK.
## Usage: Godot --path game -s res://bench/milestone_run.gd -- play|verify <out_dir> <world>

var phase: String = "play"
var out_dir: String = "user://milestone"
var world_name: String = "milestone"
var game: GameWorldScene
var failures: PackedStringArray = []


func _initialize() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() > 0:
		phase = a[0]
	if a.size() > 1:
		out_dir = a[1]
	if a.size() > 2:
		world_name = a[2]
	DirAccess.make_dir_recursive_absolute(out_dir)
	BenchUtil.keep_window_drawable()
	# tools/run_milestone.sh points $ULTRAREAL_SAVE_ROOT at a temporary
	# directory shared by both phases (and removes it).
	print("MILESTONE save root: %s" % ProjectSettings.globalize_path(WorldSaves.root()))
	if phase == "play":
		var cfg := WorldConfig.from_preset("suburb", "7")
		cfg.data["persistence"] = 2
		GameSession.pending_config = cfg
		GameSession.pending_name = world_name
		GameSession.pending_save = ""
	else:
		GameSession.pending_config = null
		GameSession.pending_save = world_name
	game = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("MILESTONE %s %s: %s" % [phase, "PASS" if ok else "FAIL", what])
	if not ok:
		failures.append(what)


func _wait(pred: Callable, ms: int) -> bool:
	var t: int = Time.get_ticks_msec() + ms
	while not pred.call():
		if Time.get_ticks_msec() > t:
			return false
		await process_frame
	return true


func _run() -> void:
	var ready: bool = await _wait(func() -> bool: return not game.loading, 120000)
	_check(ready and game.error_text == "", "game scene ready (%s): %s" % [game.client.transport_name if game.client else "?", game.error_text])
	if not ready or game.error_text != "":
		quit(1)
		return
	var w: SimWorld = game.world
	if phase == "play":
		await _play(w)
	else:
		await _verify(w)
	print("MILESTONE %s done: %d failures" % [phase, failures.size()])
	await game._shutdown()
	quit(0 if failures.is_empty() else 1)


func _play(w: SimWorld) -> void:
	var p: PlayerController = game.player
	var sp: Vector3 = p.global_position
	# Explore: walk forward for 3 s on streamed collision.
	Input.action_press("move_forward")
	for i: int in 180:
		await physics_frame
	Input.action_release("move_forward")
	_check(p.global_position.distance_to(sp) > 2.0 and p.is_on_floor(), "walked %.1f m on streamed ground" % p.global_position.distance_to(sp))
	var b: SimBuilding = w.buildings.nearest_building(p.global_position)
	var bo: Vector3 = b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z)
	var front: Vector3 = b.basis() * Vector3(0, 0, 1)
	var walls: Array = []
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and b.pos(i).y < 2.8 and not b.is_interior(i):
			if w.buildings.destroy_component(b.id, i, -front * 150.0):
				walls.append(i)
	_check(walls.size() > 0, "destroyed %d ground-floor wall pieces of building %d" % [walls.size(), b.id])
	await _wait(func() -> bool: return w.debris.debris_count() > 0, 10000)
	await _wait(func() -> bool:
		for k: String in w.debris._debris:
			if not (w.debris._debris[k] as SimBody).reported_settled:
				return false
		return true, 40000)
	_check(w.debris.stat_settled_reports > 0, "debris settled and reported (%d bodies, %d reports)" % [w.debris.debris_count(), w.debris.stat_settled_reports])
	var bo_avoid: Vector3 = b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z)
	var prop: SimBody = w.props.find_pushable(p.global_position, bo_avoid, 25.0)
	var prop_rec: Dictionary = {}
	if prop != null:
		var id0: int = prop.entity_id
		prop.sleeping = false
		prop.apply_central_impulse(Vector3(0.7, 0.5, 0.3).normalized() * prop.mass * 3.0)
		await _wait(func() -> bool: return prop.sleeping and w.props.stat_moved_reports > 0, 30000)
		for i: int in 30:
			await process_frame
		var pw: PackedFloat64Array = w.local_to_world(prop.global_position)
		prop_rec = {"id": str(id0), "pos": [pw[0], pw[1], pw[2]]}
	_check(not prop_rec.is_empty(), "pushed prop came to rest")
	var dig: Vector3 = p.global_position + Vector3(10, 0, 10)
	var h0: float = w.terrain.height_at(dig.x, dig.z)
	game.interaction.terrain_edit(Vector3(dig.x, h0, dig.z), 3.0, -1.2)
	await _wait(func() -> bool: return w.terrain.height_at(dig.x, dig.z) < h0 - 0.6, 15000)
	var h1: float = w.terrain.height_at(dig.x, dig.z)
	_check(h1 < h0 - 0.6, "terrain dug %.2f -> %.2f" % [h0, h1])
	if prop != null:
		# The dig may undercut the prop: record its final resting pose.
		for i: int in 60:
			await process_frame
		await _wait(func() -> bool: return prop.sleeping, 20000)
		for i: int in 3:
			await physics_frame
		var pw2: PackedFloat64Array = w.local_to_world(prop.global_position)
		prop_rec["pos"] = [pw2[0], pw2[1], pw2[2]]
	await _wait(func() -> bool: return w.buildings.pending_count() == 0, 10000)
	var states: PackedByteArray = w.buildings.get_building(b.id).states
	var debris: Dictionary = {}
	for i: int in states.size():
		var pose: Array = w.buildings.debris_world_pose(b.id, i)
		if not pose.is_empty():
			var q: Quaternion = pose[1]
			debris[str(i)] = {"pos": [pose[0][0], pose[0][1], pose[0][2]], "rot": [q.x, q.y, q.z, q.w]}
	var dw: PackedFloat64Array = w.local_to_world(dig)
	game.session.save_world("")
	var saved: bool = await _wait(func() -> bool: return game.session.saves > 0, 15000)
	_check(saved and bool(game.session.last_save.get("ok", false)), "saved: %s" % str(game.session.last_save))
	var cam := Camera3D.new()
	game.add_child(cam)
	cam.global_position = bo + front * 15.0 + Vector3(0, 4.0, 0) + b.basis() * Vector3(-5, 0, 0)
	cam.look_at(bo + Vector3(0, 2.0, 0))
	cam.make_current()
	game.ui.hud.visible = false
	for i: int in 60:
		await process_frame
	BenchUtil.save_image(await BenchUtil.capture(self), out_dir.path_join("play_collapse.png"))
	var rec: Dictionary = {"building": str(b.id), "states": Array(states), "removed": states.count(3), "detached": states.count(2),
		"debris": debris, "prop": prop_rec, "dig": [dw[0], dw[1], dw[2]], "dig_h": h1,
		"cam": {"pos": w.local_to_world(cam.global_position), "at": w.local_to_world(bo + Vector3(0, 2.0, 0))}}
	var f := FileAccess.open(out_dir.path_join("play.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(rec, "  "))


func _verify(w: SimWorld) -> void:
	var rec: Variant = JSON.parse_string(FileAccess.get_file_as_string(out_dir.path_join("play.json")))
	if not rec is Dictionary:
		_check(false, "play.json readable")
		return
	var bid: int = WorldConfig.u64_from_dec(str(rec["building"]))
	await _wait(func() -> bool: return w.buildings.get_building(bid) != null and w.buildings.pending_count() == 0, 30000)
	var b: SimBuilding = w.buildings.get_building(bid)
	_check(b != null, "building loaded")
	if b == null:
		return
	var want := PackedByteArray(rec["states"])
	_check(b.states == want, "component states identical (removed %d, detached %d)" % [b.states.count(3), b.states.count(2)])
	var worst: float = 0.0
	for k: String in (rec["debris"] as Dictionary):
		var pose: Array = w.buildings.debris_world_pose(bid, int(k))
		if pose.is_empty():
			worst = INF
			continue
		var wp: Array = rec["debris"][k]["pos"]
		worst = maxf(worst, Vector3(pose[0][0] - float(wp[0]), pose[0][1] - float(wp[1]), pose[0][2] - float(wp[2])).length())
	_check(worst < 0.02, "debris poses restored (%d pieces, worst %.4f m)" % [(rec["debris"] as Dictionary).size(), worst])
	var d: Array = rec["dig"]
	var dl: Vector3 = w.world_to_local(float(d[0]), 0.0, float(d[2]))
	await _wait(func() -> bool: return not is_nan(w.terrain.height_at(dl.x, dl.z)), 10000)
	_check(absf(w.terrain.height_at(dl.x, dl.z) - float(rec["dig_h"])) < 0.02, "dug terrain restored (%.3f vs %.3f)" % [w.terrain.height_at(dl.x, dl.z), float(rec["dig_h"])])
	var pr: Dictionary = rec["prop"]
	if not pr.is_empty():
		var pb: SimBody = w.props.get_prop(WorldConfig.u64_from_dec(str(pr["id"])))
		var ok: bool = false
		var off: float = INF
		if pb != null:
			var pw: PackedFloat64Array = w.local_to_world(pb.global_position)
			off = Vector3(pw[0] - float(pr["pos"][0]), pw[1] - float(pr["pos"][1]), pw[2] - float(pr["pos"][2])).length()
			ok = off < 0.03
		_check(ok, "moved prop at its new pose (off %.4f m)" % off)
	var cam := Camera3D.new()
	game.add_child(cam)
	var cp: Array = rec["cam"]["pos"]
	var ca: Array = rec["cam"]["at"]
	cam.global_position = w.world_to_local(float(cp[0]), float(cp[1]), float(cp[2]))
	cam.look_at(w.world_to_local(float(ca[0]), float(ca[1]), float(ca[2])))
	cam.make_current()
	game.ui.hud.visible = false
	for i: int in 90:
		await process_frame
	BenchUtil.save_image(await BenchUtil.capture(self), out_dir.path_join("verify_collapse.png"))
