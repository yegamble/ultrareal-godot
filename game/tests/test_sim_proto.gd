extends TestCase
## SimProto against every golden vector in core/proto/testdata: client -> core
## messages are encoded from the JSON description and must match the .bin
## byte for byte; core -> client messages are decoded and compared field by
## field. A vector without a check here fails test_every_vector_is_covered.

const ENCODED: PackedStringArray = ["hello", "open_world", "set_viewer", "report_events", "report_events_door", "report_events_moving", "save", "get_stats",
	"env_control", "reset", "shutdown", "tick", "snapshot_op", "get_overview", "obstacles", "obstacles_clear",
	"get_route"]


static func testdata_dir() -> String:
	return ProjectSettings.globalize_path("res://").path_join("../core/proto/testdata").simplify_path()


func _bin(n: String) -> PackedByteArray:
	var b: PackedByteArray = FileAccess.get_file_as_bytes(testdata_dir().path_join(n + ".bin"))
	check(not b.is_empty(), "golden vector %s.bin present" % n)
	return b


func _json(n: String) -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(testdata_dir().path_join(n + ".json")))
	check(d is Dictionary, "golden vector %s.json parses" % n)
	return d if d is Dictionary else {}


static func u64(s: Variant) -> int:
	return WorldConfig.u64_from_dec(str(s))


static func f(v: Variant) -> float:
	if v is String and v == "NaN":
		return NAN
	return float(v)


func _same_bytes(got: PackedByteArray, want: PackedByteArray, what: String) -> void:
	if got == want:
		return
	var first: int = -1
	for i: int in mini(got.size(), want.size()):
		if got[i] != want[i]:
			first = i
			break
	check(false, "%s: encoded %d bytes, golden %d bytes, first difference at %d" % [what, got.size(), want.size(), first])


func _encode(n: String) -> PackedByteArray:
	var j: Dictionary = _json(n)
	var m: Dictionary = j.get("message", {})
	var req: int = int(j.get("req", 0))
	match n:
		"hello": return SimProto.encode_hello(req, int(m["proto_version"]))
		"open_world": return SimProto.encode_open_world(req, int(m["mode"]), m["save_dir"], m["config_json"])
		"set_viewer":
			var p: Array = m["pos"]
			return SimProto.encode_set_viewer(req, f(p[0]), f(p[1]), f(p[2]), f(m["load_radius_m"]), f(m["detail_radius_m"]))
		"report_events", "report_events_door", "report_events_moving":
			var batch := SimProto.EventBatch.new()
			for e: Dictionary in m["events"]:
				var p: Array = e["pos"]
				var r: Array = e["rot"]
				var q := Quaternion(f(r[0]), f(r[1]), f(r[2]), f(r[3]))
				match int(e["kind"]):
					1: batch.object_moved(u64(e["id"]), f(p[0]), f(p[1]), f(p[2]), q, int(e["sleeping"]) != 0)
					2: batch.component_destroyed(u64(e["building"]), int(e["component"]), f(e["value"]))
					3: batch.component_damaged(u64(e["building"]), int(e["component"]), f(e["value"]))
					4: batch.terrain_edit(f(p[0]), f(p[1]), f(p[2]), f(e["radius_m"]), f(e["delta_m"]))
					5: batch.object_spawned(u64(e["id"]), int(e["obj_kind"]), f(p[0]), f(p[1]), f(p[2]), q)
					6: batch.object_removed(u64(e["id"]))
					7: batch.vegetation_destroyed(int(e["chunk"][0]), int(e["chunk"][1]), int(e["index"]))
					8: batch.debris_settled(u64(e["building"]), int(e["component"]), f(p[0]), f(p[1]), f(p[2]), q)
					9: batch.door_state(u64(e["building"]), int(e["component"]), int(e["open"]) != 0)
					10: batch.debris_moving(u64(e["building"]), int(e["component"]), f(p[0]), f(p[1]), f(p[2]), q,
						Vector3(f(e["lin_vel"][0]), f(e["lin_vel"][1]), f(e["lin_vel"][2])), Vector3(f(e["ang_vel"][0]), f(e["ang_vel"][1]), f(e["ang_vel"][2])), int(e["flags"]))
					_: check(false, "unknown event kind %s in golden vector" % str(e["kind"]))
			return SimProto.encode_report_events(req, batch)
		"save": return SimProto.encode_save(req, int(m["kind"]), m["name"])
		"get_stats": return SimProto.encode_get_stats(req)
		"env_control": return SimProto.encode_env_control(req, m["json"])
		"reset":
			var cs := PackedInt32Array()
			for c: Array in m["chunks"]:
				cs.append(int(c[0]))
				cs.append(int(c[1]))
			return SimProto.encode_reset(req, int(m["scope"]), cs)
		"shutdown": return SimProto.encode_shutdown(req)
		"tick": return SimProto.encode_tick(req, f(m["dt_seconds"]))
		"snapshot_op": return SimProto.encode_snapshot_op(req, int(m["op"]), m["name_or_dir"])
		"get_overview": return SimProto.encode_get_overview(req, f(m["x0"]), f(m["z0"]), f(m["size_m"]), int(m["n"]))
		"obstacles", "obstacles_clear":
			var kinds := PackedByteArray()
			var pos := PackedFloat64Array()
			var rad := PackedFloat32Array()
			var hgt := PackedFloat32Array()
			for o: Dictionary in m["obstacles"]:
				kinds.append(int(o["kind"]))
				for v: Variant in o["pos"]:
					pos.append(f(v))
				rad.append(f(o["radius_m"]))
				hgt.append(f(o["height_m"]))
			return SimProto.encode_obstacles(req, kinds, pos, rad, hgt)
		"get_route":
			return SimProto.encode_get_route(req, f(m["from"][0]), f(m["from"][1]), f(m["to"][0]), f(m["to"][1]), int(m["mode"]))
	check(false, "no encoder for " + n)
	return PackedByteArray()


func test_client_messages_byte_exact() -> void:
	for n: String in ENCODED:
		var want: PackedByteArray = _bin(n)
		var got: PackedByteArray = _encode(n)
		_same_bytes(got, want, n)
		check_eq(SimProto.frame_type(got), int(_json(n)["type"]), n + " type")


func test_every_vector_is_covered() -> void:
	var names: PackedStringArray = []
	for fn: String in DirAccess.get_files_at(testdata_dir()):
		if fn.ends_with(".bin"):
			names.append(fn.get_basename())
	check(names.size() >= 26, "found the golden vectors (%d)" % names.size())
	for n: String in names:
		var b: PackedByteArray = _bin(n)
		var t: int = SimProto.frame_type(b)
		if t < 0x80:
			check(ENCODED.has(n), "client message %s has a byte-exact encoder test" % n)
			continue
		var d: Dictionary = SimProto.decode(b)
		check(not d.has("decode_error"), "%s decodes: %s" % [n, str(d.get("decode_error", ""))])
		check(not d.has("unknown"), "%s type 0x%x is known to the client" % [n, t])
		check_eq(int(d["req"]), int(_json(n)["req"]), n + " req")
		if d.has("chunk"):
			var c: SimChunkData = d["chunk"]
			check(c.unknown_tags.is_empty(), "%s: all section tags known (%s)" % [n, str(c.unknown_tags)])


func test_frames_reassemble_from_stream() -> void:
	var all := PackedByteArray()
	var names: PackedStringArray = ["hello_ack", "chunk_data", "env_state", "bye"]
	for n: String in names:
		all.append_array(_bin(n))
	# Feed in awkward pieces: the assembler must emit exactly the frames.
	var asm := SimProto.Assembler.new()
	var out: Array[PackedByteArray] = []
	var o: int = 0
	var step: int = 1
	while o < all.size():
		var e: int = mini(all.size(), o + step)
		asm.feed(all.slice(o, e))
		asm.drain(out)
		o = e
		step = step * 2 + 1
	check_eq(out.size(), names.size(), "frames out")
	for i: int in mini(out.size(), names.size()):
		check(out[i] == _bin(names[i]), "frame %d identical" % i)
	check_eq(asm.buffered(), 0, "nothing left over")


func test_decode_hello_ack_world_info() -> void:
	var d: Dictionary = SimProto.decode(_bin("hello_ack"))
	var m: Dictionary = _json("hello_ack")["message"]
	check_eq(int(d["proto_version"]), int(m["proto_version"]), "proto_version")
	check_eq(int(d["gen_version"]), int(m["gen_version"]), "gen_version")
	check_eq(d["core_version"], m["core_version"], "core_version")
	for n: String in ["world_info", "world_info_error"]:
		d = SimProto.decode(_bin(n))
		m = _json(n)["message"]
		check_eq(d["ok"], m["ok"], n + " ok")
		check_eq(d["error"], m["error"], n + " error")
		check_eq(d["config_json"], m["config_json"], n + " config")
		check_eq(d["info_json"], m["info_json"], n + " info")


func test_decode_small_replies() -> void:
	var d: Dictionary = SimProto.decode(_bin("structural_update"))
	var m: Dictionary = _json("structural_update")["message"]
	check_eq(int(d["building"]), u64(m["building"]), "building")
	var comps: PackedInt32Array = d["components"]
	var states: PackedByteArray = d["states"]
	check_eq(comps.size(), (m["changes"] as Array).size(), "changes")
	for i: int in comps.size():
		check_eq(comps[i], int(m["changes"][i]["component"]), "component %d" % i)
		check_eq(int(states[i]), int(m["changes"][i]["new_state"]), "state %d" % i)
	d = SimProto.decode(_bin("save_result"))
	m = _json("save_result")["message"]
	check_eq(d["ok"], m["ok"], "save ok")
	check_eq(int(d["bytes_written"]), u64(m["bytes_written"]), "bytes_written")
	check_near(float(d["ms"]), f(m["ms"]), 1e-6, "ms")
	d = SimProto.decode(_bin("stats"))
	check_eq(d["json"], _json("stats")["message"]["json"], "stats json")
	d = SimProto.decode(_bin("reset_result"))
	check_eq(d["ok"], _json("reset_result")["message"]["ok"], "reset ok")
	d = SimProto.decode(_bin("snapshot_result"))
	m = _json("snapshot_result")["message"]
	check_eq(d["ok"], m["ok"], "snapshot ok")
	check_eq(d["json"], m["json"], "snapshot json")
	d = SimProto.decode(_bin("overview"))
	m = _json("overview")["message"]
	check(not d.has("decode_error"), "overview decodes")
	check_eq(int(d["n"]), int(m["n"]), "overview n")
	check_near(float(d["x0"]), f(m["x0"]), 1e-9, "overview x0")
	var oh: PackedFloat32Array = d["heights"]
	check_eq(oh.size(), (m["heights"] as Array).size(), "overview heights")
	check_near(oh[1], f(m["heights"][1]), 1e-6, "overview height 1")
	check_eq((d["roads"] as Array).size(), (m["roads"] as Array).size(), "overview roads")
	check_eq((d["buildings"] as Array).size(), (m["buildings"] as Array).size(), "overview buildings")
	check_eq(int(d["buildings"][0]["id"]), u64(m["buildings"][0]["id"]), "overview building id")
	for rn: String in ["route", "route_error"]:
		d = SimProto.decode(_bin(rn))
		m = _json(rn)["message"]
		check(not d.has("decode_error"), rn + " decodes")
		check_eq(d["ok"], m["ok"], rn + " ok")
		check_eq(d["error"], m["error"], rn + " error")
		check_near(float(d["length_m"]), f(m["length_m"]), 1e-6, rn + " length")
		var rp: PackedFloat64Array = d["points"]
		var rk: PackedByteArray = d["kinds"]
		check_eq(rk.size(), (m["points"] as Array).size(), rn + " points")
		for i: int in rk.size():
			var wp: Dictionary = m["points"][i]
			check_near(rp[i * 3], f(wp["pos"][0]), 1e-9, rn + " x")
			check_near(rp[i * 3 + 1], f(wp["pos"][1]), 1e-9, rn + " y")
			check_near(rp[i * 3 + 2], f(wp["pos"][2]), 1e-9, rn + " z")
			check_eq(int(rk[i]), int(wp["kind"]), rn + " kind")
	d = SimProto.decode(_bin("bye"))
	check_eq(int(d["type"]), SimProto.BYE, "bye")
	d = SimProto.decode(_bin("chunk_drop"))
	m = _json("chunk_drop")["message"]
	check_eq(int(d["cx"]), int(m["cx"]), "drop cx")
	check_eq(int(d["cz"]), int(m["cz"]), "drop cz")
	d = SimProto.decode(_bin("env_state"))
	var s: EnvState = d["state"]
	m = _json("env_state")["message"]
	check_near(s.sim_time_s, f(m["sim_time_s"]), 1e-9, "sim time")
	check_near(s.fog, f(m["fog"]), 1e-7, "fog")
	d = SimProto.decode(_bin("npc_batch"))
	m = _json("npc_batch")["message"]
	var ids: PackedInt64Array = d["ids"]
	check_eq(ids.size(), (m["npcs"] as Array).size(), "npc count")
	for i: int in ids.size():
		var npc: Dictionary = m["npcs"][i]
		check_eq(ids[i], u64(npc["id"]), "npc id")
		var pos: PackedFloat64Array = d["pos"]
		check_near(pos[i * 3], f(npc["pos"][0]), 1e-9, "npc x")
		check_near(pos[i * 3 + 2], f(npc["pos"][2]), 1e-9, "npc z")
		check_near((d["heading"] as PackedFloat32Array)[i], f(npc["heading"]), 1e-6, "heading")
		check_eq(int((d["activity"] as PackedByteArray)[i]), int(npc["activity"]), "activity")


func test_malformed_geography_completes_overview_request() -> void:
	var frame: PackedByteArray = _bin("overview_geography")
	frame.resize(frame.size() - 1)
	frame.encode_u32(0, frame.size() - 4)
	var message: Dictionary = SimProto.decode(frame)
	var client := SimClient.new()
	add(client)
	client._dispatch(message)
	var reply: Dictionary = await client.wait_reply(int(message.req))
	check_eq(reply.get("decode_error"), "bad Overview geography length", "report the error to the waiting caller")
	check_eq(reply.get("ok"), false, "a truncated map cannot claim success")
	check(not reply.has("heights") and not reply.has("roads"), "never publish the partial overview")
	check(client._replies.is_empty(), "the failure is consumed exactly once")


func test_overview_geography() -> void:
	check(not SimProto.decode(_bin("overview")).has("geography"), "legacy overview without a trailer")
	var frame: PackedByteArray = _bin("overview_geography")
	var d: Dictionary = SimProto.decode(frame)
	if not check(d.has("geography"), "geography decoded from Overview"):
		return
	var g: Dictionary = d["geography"]
	var source: String = _json("overview_geography")["message"]["geography_json"]
	var want: Dictionary = JSON.parse_string(source)
	check_eq(g["n"], int(want["n"]), "province grid width")
	check_eq(g["size_m"], want["size_m"], "province grid extent")
	_same_bytes(g["cells"], Marshalls.base64_to_raw(want["cells"]), "province indices")
	for key: String in ["countries", "provinces", "places"]:
		check_eq(g[key].size(), want[key].size(), key)
		for field: String in want[key][0]:
			check_eq(g[key][0][field], want[key][0][field], key + "." + field)
	var base: PackedByteArray = frame.slice(0, frame.size() - source.to_utf8_buffer().size() - 2)
	for cut: int in [base.size() + 1, frame.size() - 1]:
		var truncated: PackedByteArray = frame.slice(0, cut)
		truncated.encode_u32(0, truncated.size() - 4)
		check(SimProto.decode(truncated).has("decode_error"), "partial geography at %d" % cut)
	for invalid: String in ["{", "[]", source.replace("2048", "2049"), source.replace("AAEB", "BAEB"),
			source.replace("AAEB", "!aeb"), source.replace("9223372036854775807", "9223372036854775808"),
			source.replace('"country":1', '"country":0'), source.replace('"cell":28', '"cell":24'),
			source.replace('"cell":28', '"cell":2.5'), source.replace('"cell":28', '"cell":64'),
			source.replace('"kind":"capital"', '"kind":"town"'), source.replace('"province":1', '"province":"1"')]:
		var w := SimProto.Writer.new()
		w.bytes(base)
		w.string(invalid)
		SimProto.end_frame(w, 0)
		check(SimProto.decode(w.to_bytes()).has("decode_error"), "rejected bad geography " + invalid)


func test_decode_vehicle_batch() -> void:
	var packet: PackedByteArray = _bin("vehicle_batch")
	var d: Dictionary = SimProto.decode(packet)
	var cars: PackedByteArray = d["vehicles"]
	check_eq(cars.size(), 2 * SimProto.VEHICLE_BYTES, "two cars")
	check_near(d["calendar"], 10368000.5, 0.00001, "calendar")
	check_eq(cars.decode_u64(8), 1001, "driver")
	check_eq(cars.decode_u64(16), 77, "destination")
	check_near(cars.decode_double(40), -567890.125, 0.00001, "world z")
	check_near(cars.decode_float(52), -1.5, 0.00001, "reverse")
	check_eq(cars[58], 10, "appointment")
	check_eq(cars.decode_u64(59), 77002, "second household")
	check(not SimProto.decode(packet.slice(0, packet.size() - 1)).has("vehicles"), "refuse incomplete set")


func test_decode_chunk_data_all_sections() -> void:
	var d: Dictionary = SimProto.decode(_bin("chunk_data"))
	var m: Dictionary = _json("chunk_data")["message"]
	var c: SimChunkData = d["chunk"]
	check_eq(c.cx, int(m["cx"]), "cx")
	check_eq(c.cz, int(m["cz"]), "cz")
	check_eq(c.lod, int(m["lod"]), "lod")
	check_eq(c.detail, int(m["detail"]), "detail")
	check_eq(c.version, int(m["version"]), "version")
	# TERRAIN
	check(c.has_terrain, "terrain")
	var mt: Dictionary = m["terrain"]
	check_eq(c.terrain.n, int(mt["n"]), "n")
	for i: int in c.terrain.heights.size():
		check_near(c.terrain.heights[i], f(mt["heights"][i]), 1e-6, "height %d" % i)
	check_near(c.terrain.water_level, f(mt["water_level"]), 1e-6, "water")
	# MESH
	check(c.has_meshes, "meshes")
	var mm: Array = m["meshes"]
	check_eq(c.meshes.size(), mm.size(), "mesh count")
	for k: int in mini(c.meshes.size(), mm.size()):
		var g: Dictionary = c.meshes[k]
		var w: Dictionary = mm[k]
		check_eq(int(g["material"]), int(w["material"]), "mesh material")
		check_eq(int(g["flags"]), int(w["flags"]), "mesh flags")
		var pos: PackedVector3Array = g["pos"]
		check_eq(pos.size() * 3, (w["pos"] as Array).size(), "mesh vertices")
		for i: int in pos.size():
			check_vec_near(pos[i], Vector3(f(w["pos"][i * 3]), f(w["pos"][i * 3 + 1]), f(w["pos"][i * 3 + 2])), 1e-6, "mesh pos")
		var idx: PackedInt32Array = g["idx"]
		for i: int in idx.size():
			check_eq(idx[i], int(w["idx"][i]), "mesh idx")
		if w.has("uv"):
			var uv: PackedVector2Array = g["uv"]
			check_eq(uv.size() * 2, (w["uv"] as Array).size(), "uv count")
			check_near(uv[1].x, f(w["uv"][2]), 1e-6, "uv")
		if w.has("col"):
			var col: PackedColorArray = g["col"]
			check_eq(col.size() * 4, (w["col"] as Array).size(), "col count")
			check_eq(col[2].a8, int(w["col"][11]), "col alpha")
			check_eq(col[0].r8, int(w["col"][0]), "col red")
	# BUILDINGS
	check(c.has_buildings, "buildings")
	var wb: Array = m["buildings"]["buildings"]
	check_eq(c.buildings.size(), wb.size(), "building count")
	if c.buildings.size() == wb.size() and wb.size() > 0:
		var b: SimBuilding = c.buildings[0]
		var w: Dictionary = wb[0]
		check_eq(b.id, u64(w["id"]), "building id")
		check_near(b.ox, f(w["origin"][0]), 1e-12, "ox (f64)")
		check_near(b.oy, f(w["origin"][1]), 1e-12, "oy")
		check_near(b.oz, f(w["origin"][2]), 1e-12, "oz")
		check_near(b.yaw, f(w["yaw"]), 1e-6, "yaw")
		check_eq(b.style, int(w["style"]), "style")
		check_eq(b.floors, int(w["floors"]), "floors")
		check_eq(b.count(), (w["components"] as Array).size(), "components")
		for i: int in b.count():
			var wc: Dictionary = w["components"][i]
			check_eq(b.kind(i), int(wc["kind"]), "kind %d" % i)
			check_eq(b.material(i), int(wc["material"]), "material %d" % i)
			check_eq(int(b.states[i]), int(wc["state"]), "state %d" % i)
			check_eq(b.cflags(i), int(wc["flags"]), "flags %d" % i)
			check_vec_near(b.pos(i), Vector3(f(wc["pos"][0]), f(wc["pos"][1]), f(wc["pos"][2])), 1e-6, "pos %d" % i)
			check_near(b.cyaw(i), f(wc["yaw"]), 1e-6, "cyaw %d" % i)
			check_vec_near(b.size(i), Vector3(f(wc["size"][0]), f(wc["size"][1]), f(wc["size"][2])), 1e-6, "size %d" % i)
			check_near(b.health(i), f(wc["health"]), 1e-6, "health %d" % i)
			check_near(b.mass(i), f(wc["mass_kg"]), 1e-3, "mass %d" % i)
		check_eq(b.links.size(), (w["links"] as Array).size() * 2, "links")
		if not b.links.is_empty():
			check_eq(b.links[0], int(w["links"][0][0]), "link a")
			check_eq(b.links[1], int(w["links"][0][1]), "link b")
	# VEGETATION
	var plants: Array = m["vegetation"]["plants"]
	check(c.has_vegetation, "vegetation")
	check_eq((c.vegetation["species"] as PackedInt32Array).size(), plants.size(), "plants")
	if plants.size() > 0:
		check_eq(int(c.vegetation["species"][0]), int(plants[0]["species"]), "species")
		check_eq(int(c.vegetation["state"][0]), int(plants[0]["state"]), "plant state")
		check_vec_near(c.vegetation["positions"][0], Vector3(f(plants[0]["pos"][0]), f(plants[0]["pos"][1]), f(plants[0]["pos"][2])), 1e-6, "plant pos")
		check_near(float(c.vegetation["scale"][0]), f(plants[0]["scale"]), 1e-6, "plant scale")
		# Same result as the presentation layer's reference decoder.
		var ref: Dictionary = VegetationSystem.decode_section(VegetationSystem.encode_section(c.vegetation))
		check(ref["positions"] == c.vegetation["positions"], "bulk decode == reference decode")
	# PROPS
	var props: Array = m["props"]["props"]
	check(c.has_props, "props")
	check_eq(c.prop_ids.size(), props.size(), "props count")
	if props.size() > 0:
		check_eq(c.prop_ids[0], u64(props[0]["id"]), "prop id (u64 > 2^63)")
		check_eq(c.prop_kinds[0], int(props[0]["kind"]), "prop kind")
		check_eq(c.prop_flags[0], int(props[0]["flags"]), "prop flags")
		check_near(c.prop_pos[0], f(props[0]["pos"][0]), 1e-12, "prop x")
		check_near(c.prop_pos[2], f(props[0]["pos"][2]), 1e-12, "prop z")
		check_near(c.prop_rot[3], f(props[0]["rot"][3]), 1e-7, "prop qw")
	# POINTS
	var pts: Array = m["points"]["points"]
	check(c.has_points, "points")
	check_eq(c.point_kinds.size(), pts.size(), "points count")
	if pts.size() > 0:
		check_vec_near(c.point_pos[0], Vector3(f(pts[0]["pos"][0]), f(pts[0]["pos"][1]), f(pts[0]["pos"][2])), 1e-6, "point pos")
		check_near(c.point_yaw[0], f(pts[0]["yaw"]), 1e-6, "point yaw")
	# DEBRIS (tag 7) when the vector carries it.
	if m.has("debris"):
		var pieces: Array = m["debris"]["pieces"] if m["debris"] is Dictionary else m["debris"]
		check(c.has_debris, "debris")
		check_eq(c.debris_building.size(), pieces.size(), "debris count")


func test_empty_sections_clear() -> void:
	var c: SimChunkData = SimProto.decode(_bin("chunk_data_empty_sections"))["chunk"]
	check(c.has_buildings and c.buildings.is_empty(), "empty BUILDINGS present")
	check(c.has_vegetation and (c.vegetation["species"] as PackedInt32Array).is_empty(), "empty VEGETATION present")
	check(c.has_props and c.prop_ids.is_empty(), "empty PROPS present")
	check(c.has_points and c.point_kinds.is_empty(), "empty POINTS present")
	check(not c.has_terrain and not c.has_meshes, "absent sections stay absent")


func test_truncated_frames_are_rejected() -> void:
	var b: PackedByteArray = _bin("chunk_data")
	for cut: int in [13, 30, 100, b.size() - 1]:
		var t: PackedByteArray = b.slice(0, cut)
		t.encode_u32(0, t.size() - 4)
		var d: Dictionary = SimProto.decode(t)
		check(d.has("decode_error"), "truncated at %d rejected" % cut)


func test_decode_debris_section() -> void:
	var c: SimChunkData = SimProto.decode(_bin("chunk_data_debris"))["chunk"]
	var pieces: Array = _json("chunk_data_debris")["message"]["debris"]["pieces"]
	check(c.has_debris, "DEBRIS present")
	check_eq(c.debris_building.size(), pieces.size(), "pieces")
	for i: int in mini(pieces.size(), c.debris_building.size()):
		var w: Dictionary = pieces[i]
		check_eq(c.debris_building[i], u64(w["building"]), "building")
		check_eq(c.debris_component[i], int(w["component"]), "component")
		for a: int in 3:
			check_near(c.debris_pos[i * 3 + a], f(w["pos"][a]), 1e-12, "pos f64")
		for a: int in 4:
			check_near(c.debris_rot[i * 4 + a], f(w["rot"][a]), 1e-7, "rot")


func test_decode_moving_section() -> void:
	var c: SimChunkData = SimProto.decode(_bin("chunk_data_moving"))["chunk"]
	var m: Dictionary = _json("chunk_data_moving")["message"]
	var pieces: Array = m["moving"]["pieces"]
	check(c.has_moving and c.has_debris, "MOVING and DEBRIS present")
	check_eq(c.moving_building.size(), pieces.size(), "pieces")
	for i: int in mini(pieces.size(), c.moving_building.size()):
		var w: Dictionary = pieces[i]
		check_eq(c.moving_building[i], u64(w["building"]), "building")
		check_eq(c.moving_component[i], int(w["component"]), "component")
		for a: int in 3:
			check_near(c.moving_pos[i * 3 + a], f(w["pos"][a]), 1e-12, "pos f64")
			check_near(c.moving_lin[i][a], f(w["lin_vel"][a]), 1e-7, "linear velocity")
			check_near(c.moving_ang[i][a], f(w["ang_vel"][a]), 1e-7, "angular velocity")
		for a: int in 4:
			check_near(c.moving_rot[i * 4 + a], f(w["rot"][a]), 1e-7, "rot")
		check_eq(int(c.moving_flags[i]), int(w["flags"]), "flags")
	var r: Dictionary = SimProto.decode(_bin("save_request"))
	check_eq(int(r["type"]), SimProto.SAVE_REQUEST, "SaveRequest type")
	check_eq(int(r["kind"]), int(_json("save_request")["message"]["kind"]), "SaveRequest kind")


func test_decode_water_section() -> void:
	var c: SimChunkData = SimProto.decode(_bin("chunk_data_water"))["chunk"]
	var w: Dictionary = _json("chunk_data_water")["message"]["water"]
	check(c.has_water, "WATER present")
	check_eq(c.water_n, int(w["n"]), "water n")
	check_eq(c.water_levels.size(), w["levels"].size(), "levels")
	for i: int in mini(c.water_levels.size(), w["levels"].size()):
		var want: float = f(w["levels"][i])
		if is_nan(want):
			check(is_nan(c.water_levels[i]), "NaN level")
		else:
			check_near(c.water_levels[i], want, 1e-7, "level")
		check_eq(int(c.water_kinds[i]), int(w["kinds"][i]), "kind")
	var none: SimChunkData = SimProto.decode(_bin("chunk_data_water_none"))["chunk"]
	check(none.has_water and none.water_n == 0 and none.water_levels.is_empty(), "empty WATER = no water")


func test_decode_population() -> void:
	var d: Dictionary = SimProto.decode(_bin("npc_identity"))
	var people: Array = _json("npc_identity")["message"]["people"]
	check(not d.has("decode_error"), "NpcIdentity decodes")
	var got: Array = d.get("people", [])
	check_eq(got.size(), people.size(), "people")
	for i: int in mini(got.size(), people.size()):
		var g: Dictionary = got[i]
		var w: Dictionary = people[i]
		check_eq(g["id"], u64(w["id"]), "id")
		check_eq(g["household"], u64(w["household"]), "household")
		check_eq(g["home_building"], u64(w["home"]), "home")
		check_eq(g["appearance_seed"], u64(w["appearance_seed"]), "appearance seed")
		for k: String in ["sex", "occupation", "build", "skin", "hair_color", "hair_style", "flags"]:
			check_eq(int(g[k]), int(w[k]), k)
		check_eq(int(g["age_years"]), int(w["age"]), "age")
		check_near(float(g["height_m"]), f(w["height_m"]), 1e-6, "height")
		check_eq((g["top_rgb"] as Color).b8, int(w["top"][2]), "top colour")
		check_eq((g["bottom_rgb"] as Color).r8, int(w["bottom"][0]), "bottom colour")
		check_eq(g["name"], w["name"], "name")
	d = SimProto.decode(_bin("npc_place"))
	var places: Array = _json("npc_place")["message"]["places"]
	var gp: Array = d.get("places", [])
	check_eq(gp.size(), places.size(), "places")
	for i: int in mini(gp.size(), places.size()):
		check_eq(gp[i]["id"], u64(places[i]["id"]), "place id")
		check_eq(gp[i]["building"], u64(places[i]["building"]), "building")
		for k: String in ["purpose", "storey", "room"]:
			check_eq(int(gp[i][k]), int(places[i][k]), k)


func test_reused_tick_frame() -> void:
	var client := SimClient.new()
	var other := SimClient.new()
	for elapsed: float in [0.016, 0.0, 0.2557, -0.1, 1.4, 0.033]:
		client._encode_elapsed(elapsed)
		check(client._tick_frame == SimProto.encode_tick(0, clampf(elapsed, 0, 1)), "reused tick matches encoder")
		check(other._tick_frame == SimProto.encode_tick(0, 0), "tick frames are private")
	client.free()
	other.free()
