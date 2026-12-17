extends TestCase
## A full-size Overview over a compact, coastal world. Cross the real wire
## twice per transport with a different map extent in between.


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


func _read_world(client: SimClient, config: WorldConfig) -> Dictionary:
	var info: Dictionary = await SimHarness.open_world(self, client, SimProto.MODE_CREATE, "", config.to_json())
	if info.is_empty():
		return {}
	var full: Dictionary = await _overview(client, 0.0)
	var geo: Dictionary = full.get("geography", {})
	if not check(not geo.is_empty(), "%s received geography" % client.transport_name):
		return {}
	_check_land(full, geo)
	var partial: Dictionary = await _overview(client, 256.0)
	check(not partial.has("geography"), "partial map omits world geography")
	var repeat: Dictionary = await _overview(client, 0.0)
	check_eq(repeat.get("geography", {}), geo, "%s cached geography" % client.transport_name)
	return geo


func test_ipc_native_whole_world_geography() -> void:
	var config := WorldConfig.from_preset("small_city", "7")
	config.data["size_m"] = 2048.0
	config.data["persistence"] = 0
	var baseline: Dictionary = {}
	for transport: String in SimHarness.TRANSPORTS:
		var why: String = SimHarness.unavailable(transport)
		if why != "" and skip(why):
			return
		var client: SimClient = await SimHarness.connect_client(self, transport)
		if client == null:
			return
		var geo: Dictionary = await _read_world(client, config)
		check(await client.shutdown_and_close(), "%s clean shutdown" % transport)
		if transport == "ipc":
			baseline = geo
		else:
			check_eq(geo, baseline, "IPC and native geography match including IDs and the province grid")
