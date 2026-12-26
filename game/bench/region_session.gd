extends RefCounted
## Shared by the R2 physics and capture drivers. No public preset or save path.
## Caller owns the SceneTree and must call close() even on failure.

const ROLES: PackedStringArray = ["coast", "fields", "hills"]

var client: SimClient
var info: Dictionary
var config: Dictionary
var sites: Array[Dictionary] = []
var routes: Dictionary[Vector2i, Dictionary] = {}
var itinerary: PackedInt32Array = []
var _anchors: Array[PackedFloat64Array] = []


func open(tree: SceneTree, transport: String, seed_dec: String) -> bool:
	if transport not in ["ipc", "native"] or not seed_dec.is_valid_int():
		return _fail("specify ipc or native and a decimal seed")
	client = SimClient.new()
	client.tick_enabled = false
	tree.root.add_child(client)
	if not await client.connect_core(transport):
		return _fail("connect: " + client.last_error)
	var version: String = client.hello.get("core_version", "")
	print("REGION hello transport=%s core=%s seed=%s" % [client.transport_name, version, seed_dec])
	if client.transport_name != transport or not version.ends_with(" regiontrial"):
		return _fail("wrong transport or untagged core, refusing OpenWorld")
	var fixture: Dictionary = {"preset": "region", "seed": seed_dec, "size_m": 4096,
		"terrain_elevation": 0.25, "water_coverage": 0.12, "persistence": 0}
	var start: int = Time.get_ticks_msec()
	var req: int = client.open_world(SimProto.MODE_CREATE, "", JSON.stringify(fixture))
	var msg: Dictionary = await client.wait_reply(req, 90000)
	if not msg.get("ok", false):
		return _fail("OpenWorld: " + str(msg.get("error", "no reply")))
	var size: int = msg["info_json"].to_utf8_buffer().size()
	print("REGION open_ms=%d info_bytes=%d" % [Time.get_ticks_msec() - start, size])
	var parsed: Variant = JSON.parse_string(msg["info_json"])
	var cfg: Variant = JSON.parse_string(msg["config_json"])
	if size >= 48 * 1024 or not parsed is Dictionary or not cfg is Dictionary:
		return _fail("invalid or oversized WorldInfo")
	info = parsed
	config = cfg
	for key: String in fixture:
		if config.get(key) != fixture[key]:
			return _fail("unexpected fixture value for " + key)
	if info.get("persistence") != "disabled" or not info.get("region") is Dictionary:
		return _fail("expected in-memory region")
	if not _read_region(info.region):
		return false
	for i: int in 3:
		for j: int in 3:
			if i == j:
				continue
			var a: PackedFloat64Array = _anchors[i]
			var b: PackedFloat64Array = _anchors[j]
			var reply: Dictionary = await client.wait_reply(client.get_route(a[0], a[1], b[0], b[1]))
			if not _validate_route(reply, a, b):
				return _fail("route %d->%d: %s" % [i, j, reply.get("error", "no reply")])
			routes[Vector2i(i, j)] = reply
			print("REGION route=%d->%d nodes=%d length_m=%.4f" % [i, j, reply.kinds.size(), reply.length_m])
	client.tick_enabled = true
	return true


func _read_region(region: Dictionary) -> bool:
	if region.get("version") != 1 or not region.get("sites") is Array or region.sites.size() != 3:
		return _fail("expected three sites in region version 1")
	var ids: PackedStringArray = []
	for site: Dictionary in region.sites:
		var id: String = site.get("id", "")
		if not id.is_valid_int() or id in ids or site.get("role") != ROLES[ids.size()] or site.get("homes", 0) < 1:
			return _fail("invalid site " + str(site))
		# Keep the core's millimetre-aligned anchors in binary64. Narrowing
		# through Vector2 here would add tiny off-network legs at both ends.
		var xz: Array = site.get("walk_xz_m", [])
		if xz.size() != 2 or not is_finite(xz[0]) or not is_finite(xz[1]):
			return _fail("invalid sidewalk coordinates at " + id)
		_anchors.append(PackedFloat64Array(xz))
		ids.append(id)
		sites.append(site)
	# Start and finish in Ternwick. The degree-two site is the interchange.
	if not region.get("links") is Array or region.links.size() != 2:
		return _fail("expected two collector links")
	var degree: PackedInt32Array = [0, 0, 0]
	for link: Dictionary in region.links:
		var a: int = ids.find(link.get("from", ""))
		var b: int = ids.find(link.get("to", ""))
		if a < 0 or b < 0 or a == b:
			return _fail("invalid link " + str(link))
		degree[a] += 1
		degree[b] += 1
	if 0 in degree:
		return _fail("disconnected collector links")
	var mid: int = degree.find(2)
	itinerary = [0, 1, 0, 2, 0] if mid == 0 else [0, mid, 3 - mid, mid, 0]
	print("REGION itinerary=%s" % str(itinerary))
	return true


func _validate_route(m: Dictionary, a: PackedFloat64Array, b: PackedFloat64Array) -> bool:
	if not m.get("ok", false) or m.has("decode_error"):
		return false
	var p: PackedFloat64Array = m.points
	var kinds: PackedByteArray = m.kinds
	if kinds.size() < 2 or p.size() != 3 * kinds.size() or kinds[0] != 0:
		return _fail("invalid path dimensions or start")
	if p[0] != a[0] or p[2] != a[1] or p[-3] != b[0] or p[-1] != b[1]:
		return _fail("endpoint differs from the published sidewalk node")
	var length: float = 0.0
	for i: int in range(1, kinds.size()):
		var j: int = i * 3
		var dx: float = p[j] - p[j - 3]
		var dy: float = p[j + 1] - p[j - 2]
		var dz: float = p[j + 2] - p[j - 1]
		var step: float = sqrt(dx * dx + dy * dy + dz * dz)
		if not is_finite(step) or step <= 0.0 or kinds[i] < 1 or kinds[i] > 3:
			return _fail("leg %d kind=%d distance=%.9f" % [i, kinds[i], step])
		length += step
	if not is_finite(m.length_m) or absf(length - m.length_m) > 0.1:
		return _fail("invalid route length %.6f, measured %.6f" % [m.length_m, length])
	return true


func close() -> bool:
	if client == null:
		return false
	var ok: bool = await client.shutdown_and_close()
	client.queue_free()
	return ok


static func dispose_world(tree: SceneTree, world: SimWorld) -> void:
	if world != null:
		world.queue_free()
		await tree.process_frame
		# AudioServer mixes on wall time even at fixed FPS. Let the
		# dummy driver release the departed world's WAV playbacks.
		var until: int = Time.get_ticks_msec() + 100
		while Time.get_ticks_msec() < until:
			OS.delay_msec(5)
			await tree.process_frame
	await tree.process_frame


static func _fail(reason: String) -> bool:
	print("REGION FAIL " + reason)
	return false
