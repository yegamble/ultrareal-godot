extends TestCase
## Cross-checks the presentation-side decoders against the core's golden
## protocol vectors (core/proto/testdata), so EnvState / TERRAIN / VEGETATION
## data produced by the Go core lands in these systems unchanged.


func _testdata(name: String) -> PackedByteArray:
	var path: String = ProjectSettings.globalize_path("res://").path_join("../core/proto/testdata").simplify_path().path_join(name)
	var b: PackedByteArray = FileAccess.get_file_as_bytes(path)
	check(not b.is_empty(), "golden vector present: " + path)
	return b


func _json(name: String) -> Dictionary:
	var path: String = ProjectSettings.globalize_path("res://").path_join("../core/proto/testdata").simplify_path().path_join(name)
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


func test_env_state_golden() -> void:
	var b: PackedByteArray = _testdata("env_state.bin")
	var j: Dictionary = _json("env_state.json")
	if b.is_empty() or j.is_empty():
		return
	check_eq(b.decode_u16(4), 0x88, "frame type EnvState")
	var s: EnvState = EnvState.decode_payload(b, 12)
	check(s != null, "decodes")
	if s == null:
		return
	var m: Dictionary = j["message"]
	check_near(s.sim_time_s, float(m["sim_time_s"]), 1e-9, "sim_time_s")
	check_near(s.time_of_day_h, float(m["time_of_day_h"]), 1e-6, "time_of_day_h")
	check_vec_near(s.sun_dir, Vector3(m["sun_dir"][0], m["sun_dir"][1], m["sun_dir"][2]), 1e-6, "sun_dir")
	check_vec_near(s.wind, Vector3(m["wind"][0], m["wind"][1], m["wind"][2]), 1e-6, "wind")
	check_near(s.temperature_c, float(m["temperature_c"]), 1e-6, "temperature")
	check_near(s.fog, float(m["fog"]), 1e-6, "fog")
	check_near(s.wetness, float(m["wetness"]), 1e-6, "wetness")
	check_eq(b.size(), 12 + EnvState.PAYLOAD_SIZE, "frame = header + payload")


## Splits a ChunkData frame into {header..., sections: {tag: bytes}}.
func _chunk_sections(b: PackedByteArray) -> Dictionary:
	var o: int = 12
	var out: Dictionary = {"cx": b.decode_s32(o), "cz": b.decode_s32(o + 4), "lod": b[o + 8], "detail": b[o + 9], "version": b.decode_u32(o + 10)}
	var ns: int = b.decode_u16(o + 14)
	o += 16
	var secs: Dictionary = {}
	for i: int in ns:
		var tag: int = b.decode_u16(o)
		var length: int = b.decode_u32(o + 2)
		secs[tag] = b.slice(o + 6, o + 6 + length)
		o += 6 + length
	out["sections"] = secs
	return out


func test_terrain_and_vegetation_golden() -> void:
	var b: PackedByteArray = _testdata("chunk_data.bin")
	var j: Dictionary = _json("chunk_data.json")
	if b.is_empty() or j.is_empty():
		return
	var m: Dictionary = j["message"]
	var c: Dictionary = _chunk_sections(b)
	check_eq(int(c["cx"]), int(m["cx"]), "cx")
	check_eq(int(c["cz"]), int(m["cz"]), "cz")
	var secs: Dictionary = c["sections"]
	check(secs.has(1), "TERRAIN section present")
	var t: TerrainChunkData = TerrainChunkData.decode_section(secs[1], c["cx"], c["cz"], c["lod"], c["version"])
	check(t != null, "terrain decodes")
	if t != null:
		var mt: Dictionary = m["terrain"]
		check_eq(t.n, int(mt["n"]), "n")
		for i: int in t.heights.size():
			check_near(t.heights[i], float(mt["heights"][i]), 1e-6, "height %d" % i)
		check_near(t.normal_at_index(0, 0).y, 1.0, 1e-6, "snorm8 127 -> 1.0")
		check_near(t.normal_at_index(0, 0).x, -1.0 / 127.0, 1e-6, "snorm8 -1 -> -1/127")
		for i: int in t.splat.size():
			check_eq(int(t.splat[i]), int(mt["splat"][i]), "splat %d" % i)
		for i: int in t.aux.size():
			check_eq(int(t.aux[i]), int(mt["aux"][i]), "aux %d" % i)
		check_near(t.water_level, float(mt["water_level"]), 1e-6, "water level")
		# And it builds: n=3 -> 9 grid + 12 skirt vertices.
		var arr: Array = TerrainMeshBuilder.build_arrays(t)["arrays"]
		check_eq((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), 9 + 12, "mesh from core data")
	check(secs.has(4), "VEGETATION section present")
	if secs.has(4):
		var v: Dictionary = VegetationSystem.decode_section(secs[4])
		var plants: Array = m["vegetation"]["plants"]
		check_eq((v["species"] as PackedInt32Array).size(), plants.size(), "plant count")
		if not plants.is_empty():
			check_eq(int(v["species"][0]), int(plants[0]["species"]), "species")
			var p: Vector3 = v["positions"][0]
			check_vec_near(p, Vector3(plants[0]["pos"][0], plants[0]["pos"][1], plants[0]["pos"][2]), 1e-6, "position")
			check_near(float(v["yaw"][0]), float(plants[0]["yaw"]), 1e-6, "yaw")
			check_near(float(v["scale"][0]), float(plants[0]["scale"]), 1e-6, "scale")


func test_dry_terrain_nan_water() -> void:
	var b: PackedByteArray = _testdata("chunk_data_terrain_dry.bin")
	if b.is_empty():
		return
	var c: Dictionary = _chunk_sections(b)
	var t: TerrainChunkData = TerrainChunkData.decode_section(c["sections"][1], c["cx"], c["cz"], c["lod"], c["version"])
	check(t != null and is_nan(t.water_level), "NaN water level means no water")
