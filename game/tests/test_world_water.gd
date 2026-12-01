extends TestCase
## WATER section rendering (sea / lake / river surfaces) and swimming level,
## partial chunk updates ("present replaces, absent keeps"; BUILDINGS without
## DEBRIS = no settled debris) applied through SimWorld.


func _bin(n: String) -> PackedByteArray:
	var dir: String = ProjectSettings.globalize_path("res://").path_join("../core/proto/testdata").simplify_path()
	var b: PackedByteArray = FileAccess.get_file_as_bytes(dir.path_join(n + ".bin"))
	check(not b.is_empty(), "golden vector %s.bin present" % n)
	return b


func test_water_mesh_from_golden_section() -> void:
	var c: SimChunkData = SimProto.decode(_bin("chunk_data_water"))["chunk"]
	if not check(c.has_water and c.water_n > 1, "golden WATER"):
		return
	var n: int = c.water_n
	var want: int = 0
	for z: int in n - 1:
		for x: int in n - 1:
			var i: int = z * n + x
			if not (is_nan(c.water_levels[i]) or is_nan(c.water_levels[i + 1]) or is_nan(c.water_levels[i + n]) or is_nan(c.water_levels[i + n + 1])):
				want += 1
	var arr: Array = WaterSystem.build_arrays(n, c.water_levels)
	var got: int = 0 if arr.is_empty() else (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 6
	check_eq(got, want, "one quad per cell whose four corners have a level")
	if not arr.is_empty():
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bb := AABB(v[0], Vector3.ZERO)
		for p: Vector3 in v:
			bb = bb.expand(p)
		check(bb.position.x >= -1e-4 and bb.end.x <= 64.0001 and bb.position.z >= -1e-4 and bb.end.z <= 64.0001, "chunk-local")


func test_level_at_bilinear_and_dry() -> void:
	var ws := WaterSystem.new()
	add(ws)
	var n: int = 3   # cells of 32 m
	var lv := PackedFloat32Array([10.0, 11.0, NAN, 12.0, 13.0, NAN, 14.0, 15.0, NAN])
	ws.set_chunk(Vector2i(1, 0), n, lv)
	# The mesh is built on a worker; levels are usable at once.
	check_eq(ws.pending_count(), 1, "mesh build started off the main thread")
	ws.flush()
	check_eq(ws.cell_count(Vector2i(1, 0)), 2, "two wet cells (third column dry)")
	check_near(ws.level_at(Vector3(64.0 + 16.0, 0, 16.0)), (10.0 + 11.0 + 12.0 + 13.0) / 4.0, 1e-4, "bilinear centre of a cell")
	check_near(ws.level_at(Vector3(64.0 + 0.0, 0, 32.0)), 12.0, 1e-4, "on a sample")
	check(is_nan(ws.level_at(Vector3(64.0 + 48.0, 0, 16.0))), "dry cell: NaN")
	check(is_nan(ws.level_at(Vector3(-10.0, 0, 16.0))), "no chunk: NaN")
	ws.set_origin(Vector3(64.0, 5.0, 0.0))
	check_near(ws.level_at(Vector3(16.0, 0, 16.0)), 11.5 - 5.0, 1e-4, "floating origin")


func _bld(id: int) -> SimBuilding:
	var b := SimBuilding.new()
	b.id = id
	b.ox = 10.0
	b.oz = 10.0
	var raw := PackedByteArray()
	raw.resize(SimProto.COMPONENT_BYTES)
	raw[0] = 1
	raw[1] = 4
	raw[2] = 2   # detached
	raw.encode_float(4 + 4, 1.5)
	raw.encode_float(20, 2.0)
	raw.encode_float(24, 2.6)
	raw.encode_float(28, 0.3)
	raw.encode_float(32, 1.0)
	raw.encode_float(36, 900.0)
	b.set_components(raw)
	return b


func test_partial_updates_keep_absent_sections() -> void:
	var w := SimWorld.new()
	add(w)
	await frames(1)
	var full := SimChunkData.new()
	full.cx = 0
	full.cz = 0
	full.detail = 1
	full.has_buildings = true
	full.buildings = [_bld(5)]
	full.has_debris = true
	full.debris_building = PackedInt64Array([5])
	full.debris_component = PackedInt32Array([0])
	full.debris_pos = PackedFloat64Array([12.0, 1.0, 12.0])
	full.debris_rot = PackedFloat32Array([0, 0, 0, 1])
	full.has_water = true
	full.water_n = 2
	full.water_levels = PackedFloat32Array([1.0, 1.0, 1.0, 1.0])
	full.water_kinds = PackedByteArray([2, 2, 2, 2])
	w._on_chunk(full)
	w.flush()
	check_eq(w.buildings.building_count(), 1, "building applied")
	check(not w.buildings.debris_world_pose(5, 0).is_empty(), "settled debris pose known")
	check_eq(w.water.chunk_count(), 1, "water applied")
	# partial: only PROPS changed
	var p1 := SimChunkData.new()
	p1.detail = 1
	p1.has_props = true
	w._on_chunk(p1)
	w.flush()
	check_eq(w.buildings.building_count(), 1, "absent BUILDINGS kept")
	check(not w.buildings.debris_world_pose(5, 0).is_empty(), "absent DEBRIS kept")
	check_eq(w.water.chunk_count(), 1, "absent WATER kept")
	# partial: BUILDINGS without DEBRIS = no settled debris any more
	var p2 := SimChunkData.new()
	p2.detail = 1
	p2.has_buildings = true
	p2.buildings = [_bld(5)]
	w._on_chunk(p2)
	w.flush()
	check(w.buildings.debris_world_pose(5, 0).is_empty(), "BUILDINGS without DEBRIS clears settled poses")
	# the golden partial frame decodes with the flag and only its sections
	var d: Dictionary = SimProto.decode(_bin("chunk_data_partial"))
	var c: SimChunkData = d.get("chunk")
	if check(c != null, "golden partial decodes"):
		check(c.has_buildings and c.has_props and not c.has_terrain and not c.has_vegetation and not c.has_water, "only the changed sections")


func test_ipc_water_surfaces_and_swimming_level() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	# lakes are common on the default preset's hills; the suburb has rivers / ponds on some seeds
	if not await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7"), 512.0):
		return
	check(await h.settle(120000), "streamed")
	var w: SimWorld = h.world
	var found: bool = false
	for k: Vector2i in w.water._chunks:
		var c: WaterSystem.WChunk = w.water._chunks[k]
		if c.cells == 0:
			continue
		for i: int in c.levels.size():
			if is_nan(c.levels[i]):
				continue
			var x: int = i % c.n
			var z: int = i / c.n
			if x >= c.n - 1 or z >= c.n - 1:
				continue
			var cell: float = 64.0 / float(c.n - 1)
			var p := Vector3(k.x * 64.0 + (x + 0.5) * cell, 0.0, k.y * 64.0 + (z + 0.5) * cell) - Vector3(w.origin.x, 0.0, w.origin.z)
			var l: float = w.water.level_at(p)
			if is_nan(l):
				continue
			found = true
			var si := SimInteraction.new(w)
			check_near(si.water_height_at(p), l, 1e-4, "swimming uses the WATER surface")
			break
		if found:
			break
	if not found:
		skip("no water surface within 512 m of the suburb spawn")
	await h.stop()
