extends TestCase
## Rain / snow occluder (ShelterMap): roof and slab height lookup from
## synthetic components (exact gable / hip surfaces, yaw), and on the real
## core: high over a house, nothing over the street.


func _building(id: int, yaw: float, recs: Array) -> SimBuilding:
	var b := SimBuilding.new()
	b.id = id
	b.yaw = yaw
	var raw := PackedByteArray()
	raw.resize(recs.size() * SimProto.COMPONENT_BYTES)
	for r: int in recs.size():
		var e: Array = recs[r]
		var o: int = r * SimProto.COMPONENT_BYTES
		raw[o] = e[0]
		raw[o + 1] = 9
		raw[o + 2] = e[1]
		raw[o + 3] = 1
		var p: Vector3 = e[2]
		var sz: Vector3 = e[3]
		raw.encode_float(o + 4, p.x)
		raw.encode_float(o + 8, p.y)
		raw.encode_float(o + 12, p.z)
		raw.encode_float(o + 16, 0.0)
		raw.encode_float(o + 20, sz.x)
		raw.encode_float(o + 24, sz.y)
		raw.encode_float(o + 28, sz.z)
		raw.encode_float(o + 32, 1.0)
		raw.encode_float(o + 36, 100.0)
	b.set_components(raw)
	return b


func _h(hs: PackedFloat32Array, x0: float, z0: float, t: float, n: int, x: float, z: float) -> float:
	return hs[floori((z - z0) / t) * n + floori((x - x0) / t)]


func test_rasterize_roofs_and_slabs() -> void:
	# gable roof 10 x 2 (rise) x 8 over a ceiling slab at 2.75..2.95, origin (0, 10, 0)
	var b: SimBuilding = _building(1, 0.0, [
		[15, 0, Vector3(0, 3.95, 0), Vector3(10, 2, 8)],
		[4, 0, Vector3(0, 2.85, 0), Vector3(9, 0.2, 7)],
		[22, 0, Vector3(20, 3.95, 0), Vector3(10, 2, 8)],
		[15, 3, Vector3(0, 9.0, 0), Vector3(10, 2, 8)],   # removed: ignored
	])
	b.oy = 10.0
	var n: int = 100
	var t: float = 0.5
	var hs: PackedFloat32Array = ShelterMap.rasterize([b], Vector3.ZERO, -10.0, -10.0, t, n)
	check_near(_h(hs, -10, -10, t, n, 0.1, 0.1), 10.0 + 2.95 + 2.0 * (1.0 - 0.35 / 4.0), 0.15, "near the ridge")
	check_near(_h(hs, -10, -10, t, n, 0.1, 3.8), 10.0 + 2.95 + 2.0 * (1.0 - 3.75 / 4.0), 0.15, "at the eave (exact slope)")
	check_eq(_h(hs, -10, -10, t, n, 0.1, 4.6), ShelterMap.NONE, "outside the roof")
	check_eq(_h(hs, -10, -10, t, n, -9.9, -9.9), ShelterMap.NONE, "open ground")
	# hip roof: lower toward its ends along X
	var hip_mid: float = _h(hs, -10, -10, t, n, 20.1, 0.1)
	var hip_end: float = _h(hs, -10, -10, t, n, 24.6, 0.1)
	check(hip_mid > hip_end + 1.0, "hip roof slopes at its ends (%.2f vs %.2f)" % [hip_mid, hip_end])
	# rotated building: the roof footprint turns with it
	var r: SimBuilding = _building(2, PI * 0.5, [[15, 0, Vector3(0, 3.95, 0), Vector3(10, 2, 4)]])
	var hr: PackedFloat32Array = ShelterMap.rasterize([r], Vector3.ZERO, -10.0, -10.0, t, n)
	check(_h(hr, -10, -10, t, n, 0.1, 4.6) > 3.0, "yawed roof covers along Z")
	check_eq(_h(hr, -10, -10, t, n, 4.6, 0.1), ShelterMap.NONE, "and not along X")


func test_ipc_shelter_over_houses_not_streets() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return
	check(await h.settle(90000), "streamed")
	var w: SimWorld = h.world
	var sp: Vector3 = h.local_spawn()
	var b: SimBuilding = w.buildings.nearest_building(sp)
	if not check(b != null, "a house"):
		await h.stop()
		return
	var c: Vector3 = b.to_relative(Vector3(0, 0, 0), w.origin.x, w.origin.y, w.origin.z)
	var t0: int = Time.get_ticks_usec()
	w.shelter.rebuild(c)
	var ms: float = float(Time.get_ticks_usec() - t0) * 0.001
	print("    shelter map rebuild %.1f ms (%d texels)" % [ms, w.shelter.res * w.shelter.res])
	var over: float = w.shelter.height_at(c.x + 0.3, c.z + 0.3)
	check(over > c.y + 2.5, "house roof above its centre (%.2f vs pad %.2f)" % [over, c.y])
	var street: float = w.shelter.height_at(sp.x, sp.z)
	check(street < sp.y, "nothing over the spawn sidewalk (%.2f)" % street)
	# horizon ring (bounded world): from the horizon plane up to eye height, inside the far plane
	h.viewer.global_position = sp + Vector3(0, 300, 0)
	await frames(3)
	var ring: Array = w.horizon_ring_extent()
	if check(ring.size() == 3, "horizon ring shown from a high viewpoint"):
		check_near(float(ring[2]), h.viewer.global_position.y, 0.01, "ring reaches eye height")
		check(float(ring[0]) < h.viewer.far, "ring inside the far plane")
		check(float(ring[1]) < sp.y, "ring starts at the horizon plane")
	await h.stop()
