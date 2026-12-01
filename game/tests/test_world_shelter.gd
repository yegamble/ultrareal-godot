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


## Regression (docs/reports/ceiling-gaps.md): on the real core, every visible
## point of every floor / ceiling slab's underside in the houses nearest the
## spawn gets the interior finish, right up to the walls. The shelter map
## alone (0.8 m texels, 0.7 m probes) read a band along the outer walls as
## outdoors, which drew mossy exterior boards in wedges along the
## wall-ceiling junction of every room.
func test_ipc_ceilings_read_as_interior_at_the_walls() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "4242")):
		return
	check(await h.settle(90000), "streamed")
	var w: SimWorld = h.world
	var sp: Vector3 = h.local_spawn()
	var houses: Array[SimBuilding] = []
	var all: Array[SimBuilding] = w.buildings.buildings()
	all.sort_custom(func(a: SimBuilding, c: SimBuilding) -> bool:
		return a.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z).distance_to(sp) < c.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z).distance_to(sp))
	for b: SimBuilding in all:
		if houses.size() < 3 and _has_slabs(b):
			houses.append(b)
	if not check(houses.size() == 3, "three houses with slabs near the spawn"):
		await h.stop()
		return
	for b: SimBuilding in houses:
		w.shelter.rebuild(b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z))
		var pts: int = 0
		var near_wall: int = 0
		var bad: int = 0
		var bad_near: int = 0
		var first_bad: String = ""
		for i: int in b.count():
			if b.kind(i) != SimBuilding.KIND_FLOOR_SLAB or b.states[i] != BuildingSystem.STATE_INTACT:
				continue
			var cd: Variant = w.buildings.instance_custom(b.id, i)
			if not check(cd is Color, "slab %d of building %d is drawn" % [i, b.id]):
				continue
			var z: float = (cd as Color).b
			var c: Vector3 = b.pos(i)
			var s: Vector3 = b.size(i)
			var y: float = c.y - s.y * 0.5
			var nx: int = maxi(1, ceili(s.x / 0.25))
			var nz: int = maxi(1, ceili(s.z / 0.25))
			for ix: int in nx + 1:
				for iz: int in nz + 1:
					var lp := Vector3(c.x - s.x * 0.5 + s.x * ix / nx, y, c.z - s.z * 0.5 + s.z * iz / nz)
					if _covered_below(b, i, lp):
						continue   # on a wall top, a partition or anything else touching the ceiling
					pts += 1
					var nw: bool = _wall_within(b, i, lp, 0.7)
					if nw:
						near_wall += 1
					var p: Vector3 = b.to_relative(lp, w.origin.x, w.origin.y, w.origin.z)
					if not BuildingSystem.face_reads_interior(z, p, Vector3.DOWN, w.shelter):
						bad += 1
						if nw:
							bad_near += 1
						if first_bad == "":
							first_bad = "slab %d at local %s" % [i, str(lp)]
		print("    building %d: %d visible slab-underside points (%d within 0.7 m of a wall), %d read as outdoors (%d of them near a wall)" % [b.id, pts, near_wall, bad, bad_near])
		check(pts > 50 and near_wall > 0, "building %d: slab undersides sampled (%d, %d near walls)" % [b.id, pts, near_wall])
		check_eq(bad, 0, "building %d: ceiling points reading as outdoors (first: %s)" % [b.id, first_bad])
	await h.stop()


func _has_slabs(b: SimBuilding) -> bool:
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_FLOOR_SLAB:
			return true
	return false


## Whether building-local point [param p] (on the underside of slab
## [param slab]) lies on top of / inside another intact component.
func _covered_below(b: SimBuilding, slab: int, p: Vector3) -> bool:
	for j: int in b.count():
		if j == slab or b.kind(j) == SimBuilding.KIND_FLOOR_SLAB or b.states[j] >= BuildingSystem.STATE_DETACHED:
			continue
		var q: Vector3 = b.local_frame(j).affine_inverse() * (p - Vector3(0, 0.01, 0))
		var hs: Vector3 = b.size(j) * 0.5 + Vector3(1e-3, 0.02, 1e-3)
		if absf(q.x) <= hs.x and absf(q.y) <= hs.y and absf(q.z) <= hs.z:
			return true
	return false


## Whether an exterior wall piece of the storey under [param slab] lies within
## [param d] m of [param p] horizontally.
func _wall_within(b: SimBuilding, slab: int, p: Vector3, d: float) -> bool:
	for j: int in b.count():
		if b.kind(j) != SimBuilding.KIND_WALL or b.is_interior(j):
			continue
		var c: Vector3 = b.pos(j)
		var s: Vector3 = b.size(j)
		if absf(c.y + s.y * 0.5 - p.y) > 0.05:
			continue
		var dx: float = maxf(absf(p.x - c.x) - s.x * 0.5, 0.0)
		var dz: float = maxf(absf(p.z - c.z) - s.z * 0.5, 0.0)
		if Vector2(dx, dz).length() <= d:
			return true
	return false
