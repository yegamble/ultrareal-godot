extends TestCase
## Create a coastal world over IPC, then reopen the save on the native core.
## Cross the real wire twice per transport with a local map in between.


func _overview(client: SimClient, size_m: float) -> Dictionary:
	var req: int = client.next_req()
	client.send_frame(SimProto.encode_get_overview(req, 0.0, 0.0, size_m, 1024))
	var reply: Dictionary = await client.wait_reply(req, 60000)
	check(bool(reply.get("ok", false)) and not reply.has("decode_error"), "%s Overview: %s" % [client.transport_name,
		reply.get("decode_error", reply.get("error", "no reply"))])
	return reply


func _check_land(overview: Dictionary, geo: Dictionary) -> void:
	var n: int = int(geo["n"])
	var cells: PackedByteArray = geo["cells"]
	var flags: PackedByteArray = overview["flags"]
	check_eq(float(geo["size_m"]), 2048.0, "country map spans the world")
	if not check(n == 8 and cells.size() == n * n and flags.size() == 1024 * 1024, "survey and terrain grid sizes"):
		return
	# Survey cells are centred within the world. Overview samples include
	# both edges, so round to the nearest sample on the 1023 intervals.
	var wet: int = 0
	for z: int in n:
		for x: int in n:
			var i: int = roundi((x + 0.5) * 1023.0 / n)
			var j: int = roundi((z + 0.5) * 1023.0 / n)
			if flags[j * 1024 + i] & TerrainChunkData.AUX_WET_BIT:
				wet += 1
				check_eq(cells[z * n + x], 0, "wet centre (%d, %d) has no province" % [x, z])
	check(wet > 0, "fixture includes wet centres")
	var countries: Array = geo["countries"]
	var provinces: Array = geo["provinces"]
	var places: Array = geo["places"]
	check(countries.size() >= 2 and provinces.size() >= countries.size() and places.size() >= provinces.size(),
		"coastal fixture has multiple countries with provincial seats")
	for place: Dictionary in places:
		check_eq(cells[int(place["cell"])], int(place["province"]), "province of %s" % place["name"])


func _read_world(client: SimClient, config: WorldConfig, dir: String) -> Dictionary:
	var create: bool = client.transport_name == "ipc"
	var mode: int = SimProto.MODE_CREATE if create else SimProto.MODE_LOAD
	var info: Dictionary = await SimHarness.open_world(self, client, mode, dir, config.to_json() if create else "")
	if info.is_empty():
		return {}
	var before: float = client.stat_decode_worker_ms
	var full: Dictionary = await _overview(client, 0.0)
	# No viewer has been sent, so no streamed chunks can account for this work.
	check(client.stat_decode_worker_ms > before, "large map frame decoded by the ordered worker queue")
	var geo: Dictionary = full.get("geography", {})
	if not check(not geo.is_empty(), "%s received geography" % client.transport_name):
		return {}
	_check_land(full, geo)
	var partial: Dictionary = await _overview(client, 256.0)
	check(not partial.has("geography"), "partial map omits world geography")
	var repeat: Dictionary = await _overview(client, 0.0)
	check_eq(repeat.get("geography", {}), geo, "%s cached geography" % client.transport_name)
	if create:
		var saved: Dictionary = await client.wait_reply(client.save(SimProto.SAVE_MANUAL), 20000)
		check(saved.get("ok", false), "save before native reload")
	return geo


func test_ipc_native_whole_world_geography() -> void:
	var config := WorldConfig.from_preset("small_city", "7")
	config.data["size_m"] = 2048.0
	var dir: String = SimHarness.temp_dir("geography")
	var baseline: Dictionary = {}
	for transport: String in SimHarness.TRANSPORTS:
		var why: String = SimHarness.unavailable(transport)
		if why != "" and skip(why):
			return
		var client: SimClient = await SimHarness.connect_client(self, transport)
		if client == null:
			return
		var geo: Dictionary = await _read_world(client, config, dir)
		check(await client.shutdown_and_close(), "%s clean shutdown" % transport)
		if transport == "ipc":
			baseline = geo
		else:
			check_eq(geo, baseline, "IPC and native geography match including IDs and the province grid")
	SimHarness.remove_dir(dir)


func test_overview_wait_and_water_mask() -> void:
	check_eq(SimMapFeed.overview_timeout_ms({"preset": "small_city", "size_m": 4000.0}), 60000, "small maps keep the normal deadline")
	check(SimMapFeed.overview_timeout_ms({"preset": "region", "size_m": 32000.0}) >= 300000, "cold regional terrain gets a longer wait")
	check(SimMapFeed.overview_timeout_ms({"preset": "region", "size_m": 32000.0}) <= 900000, "the wait stays bounded")
	var flags := PackedByteArray([0, 4, 5, 0])
	var heights := PackedFloat32Array([0, 0, 0, 0])
	var mask := PackedByteArray()
	mask.resize(8)
	var rgb: PackedByteArray = SimMapFeed.rasterize_overview(2, 64, heights, flags, PackedFloat32Array(), mask)
	check_eq(mask, PackedByteArray([0, 0, 0, 255, 0, 0, 0, 0]), "only natural water masks out the tint")
	check_eq(rgb, SimMapFeed.rasterize_overview(2, 64, heights, flags, PackedFloat32Array()), "the base layer is unchanged")
