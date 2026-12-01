extends TestCase
## Floating origin: in an unbounded world, teleport 50+ km from the origin;
## Godot coordinates stay small, collision matches the rendered terrain to the
## centimetre and a rigid body comes to rest on the ground.


func _far(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("continent", "5"), 192.0):
		return
	var w: SimWorld = h.world
	check(await h.settle(90000), "streamed at the spawn")
	# Teleport ~53 km away (world x +52 000, z -17 000).
	var tx: float = float(w.spawn_world[0]) + 52000.0
	var tz: float = float(w.spawn_world[2]) - 17000.0
	w.set_origin_world(tx, tz)
	h.viewer.global_position = w.world_to_local(tx, 400.0, tz)
	check(await h.settle(120000), "streamed 54 km away: " + w.summary())
	check(absf(w.origin.x) >= 50000.0, "origin moved: %s" % str(w.origin))
	check(h.viewer.global_position.length() < 1200.0, "viewer near the local origin: %s" % str(h.viewer.global_position))
	# Rendering precision: chunk-local data keeps every local coordinate small.
	var maxc: float = 0.0
	for k: Vector2i in w.terrain.loaded_keys():
		var local := Vector3(k.x * 64.0, 0, k.y * 64.0) - w.origin
		maxc = maxf(maxc, maxf(absf(local.x), absf(local.z)))
	check(maxc < 1000.0, "terrain chunk transforms within %.0f m of the local origin" % maxc)
	# Collision vs. rendered surface: ray casts at random points match
	# TerrainRenderer.height_at (same triangle split) to 1 cm.
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var worst: float = 0.0
	var n: int = 0
	for i: int in 40:
		var p := Vector3(rng.randf_range(-120, 120), 0, rng.randf_range(-120, 120))
		var hh: float = w.terrain.height_at(p.x, p.z)
		if is_nan(hh):
			continue
		var hit: Dictionary = h.ray(Vector3(p.x, hh + 50.0, p.z), Vector3(p.x, hh - 50.0, p.z), 1)
		if hit.is_empty() or hit["collider"] != w.terrain:
			continue
		worst = maxf(worst, absf((hit["position"] as Vector3).y - hh))
		n += 1
	check(n >= 20, "ray casts on streamed collision: %d" % n)
	check(worst < 0.01, "collision == mesh height to 1 cm at 54 km (worst %.4f m)" % worst)
	# Physics: a crate dropped from 1 m rests on the ground.
	var hh0: float = w.terrain.height_at(3.0, 5.0)
	var box := RigidBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.5, 0.5, 0.5)
	cs.shape = bs
	box.add_child(cs)
	box.mass = 20.0
	w.add_child(box)
	box.global_position = Vector3(3.0, hh0 + 1.25, 5.0)
	await physics_frames(240)
	check(box.sleeping or box.linear_velocity.length() < 0.05, "crate at rest")
	var hb: float = w.terrain.height_at(box.global_position.x, box.global_position.z)
	check_near(box.global_position.y, hb + 0.25, 0.15, "crate rests on the terrain (moved %.2f m on the slope)" % Vector2(box.global_position.x - 3.0, box.global_position.z - 5.0).length())
	box.queue_free()
	# Walking further triggers a rebase by whole chunks; the world stays
	# consistent (collision still matches the surface under the viewer).
	var before: Vector3 = w.origin
	var vw: PackedFloat64Array = w.local_to_world(h.viewer.global_position + Vector3(w.rebase_distance + 100.0, 0, 0))
	h.viewer.global_position += Vector3(w.rebase_distance + 100.0, 0, 0)
	await tree.process_frame
	await tree.process_frame
	check(w.origin != before, "origin rebased when the viewer passed %.0f m" % w.rebase_distance)
	check(fmod(absf(w.origin.x - before.x), 64.0) == 0.0, "rebase shift is whole chunks")
	var vw2: PackedFloat64Array = w.local_to_world(h.viewer.global_position)
	check(absf(vw2[0] - vw[0]) < 1e-6 and absf(vw2[2] - vw[2]) < 1e-6, "viewer world position unchanged by the rebase")
	check(await h.settle(60000), "streamed after the rebase")
	var vp: Vector3 = h.viewer.global_position
	var hv: float = w.terrain.height_at(vp.x, vp.z)
	var hit2: Dictionary = h.ray(Vector3(vp.x, hv + 50.0, vp.z), Vector3(vp.x, hv - 50.0, vp.z), 1)
	check(not hit2.is_empty() and absf((hit2["position"] as Vector3).y - hv) < 0.01, "collision matches after the rebase")
	await h.stop()


func test_ipc_floating_origin_far_away() -> void:
	await _far("ipc")


func test_native_floating_origin_far_away() -> void:
	await _far("native")
