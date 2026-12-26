extends TestCase
## Verify the data that actually reaches the renderer, including points
## outside the playable square and the mask over streamed, editable terrain.

class SlowOverview extends SimClient:
	var sent: int = 0
	var requests: Array[int] = []
	var timeouts: int = 2

	func send_frame(_frame: PackedByteArray) -> void:
		sent += 1

	func wait_reply(req: int, _timeout_ms: int = 10000) -> Dictionary:
		requests.append(req)
		await get_tree().process_frame
		if requests.size() <= timeouts:
			return {}
		var n: int = DistantTerrain.N
		var heights := PackedFloat32Array()
		var flags := PackedByteArray()
		heights.resize(n * n)
		flags.resize(n * n)
		var corner: float = -DistantTerrain.SIDE_M * 0.5
		return {"ok": true, "n": n, "x0": corner, "z0": corner, "cell_m": DistantTerrain.CELL_M,
				"heights": heights, "flags": flags}


func test_delayed_overview() -> void:
	var terrain := TerrainRenderer.new()
	add(terrain)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://terrain/horizon.gdshader")
	for scenario: String in ["arrives", "timeout", "removed", "closed"]:
		var client := SlowOverview.new()
		add(client)
		client.state = SimClient.State.READY
		if scenario == "timeout":
			client.timeouts = 3
		elif scenario == "removed":
			client.timeouts = 0
		var d := DistantTerrain.new()
		add(d)
		d.setup(client, terrain, mat)
		if scenario == "removed":
			d.get_parent().remove_child(d)
		elif scenario == "closed":
			client.close()
		check(await SimHarness.wait_until(self, func() -> bool: return not d._requesting, 5000), scenario)
		check_eq(client.sent, 1, "single overview sent " + scenario)
		var stopped: bool = scenario == "removed" or scenario == "closed"
		check_eq(client.requests, [1] if stopped else [1, 1, 1], "bounded waits on same request " + scenario)
		check_eq(d.multimesh != null, scenario == "arrives", "only install a live reply " + scenario)
		check_eq(d._task, -1, "no pending worker " + scenario)


func test_ipc_horizon_relief() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("forest", "7"), 160.0):
		return
	var w: SimWorld = h.world
	var start: int = Time.get_ticks_msec()
	w.start_distant_terrain()
	var d: DistantTerrain = w.distant_terrain
	check(d != null and d.multimesh == null, "no synchronous wait for distant terrain")
	if not check(await SimHarness.wait_until(self, func() -> bool: return d.multimesh != null, 65000), "relief arrived"):
		await h.stop()
		return
	var latency: int = Time.get_ticks_msec() - start
	check(await h.settle(60000), "forest streamed")
	var mat: ShaderMaterial = d.material_override
	var image: Image = (mat.get_shader_parameter("heights") as Texture2D).get_image()
	check_eq(image.get_width(), DistantTerrain.N, "height image dimensions")
	var tile: PlaneMesh = d.multimesh.mesh
	check_eq(tile.size.x / (tile.subdivide_width + 1), DistantTerrain.CELL_M, "sample spacing")
	var flags: Image = (mat.get_shader_parameter("flags") as Texture2D).get_image()
	var sea_low: float = INF
	var low: float = INF
	var high: float = -INF
	var count: int = 0
	for z: int in DistantTerrain.N:
		for x: int in DistantTerrain.N:
			var dist: float = Vector2(x - 128, z - 128).length() * DistantTerrain.CELL_M
			if dist < 1000.0 or dist > 1600.0:
				continue
			var y: float = image.get_pixel(x, z).r
			sea_low = minf(sea_low, 0.0 if y < 0.0 and flags.get_pixel(x, z).r > 3.5 / 255.0 else y)
			low = minf(low, y)
			high = maxf(high, y)
			count += 1
	check(high - sea_low > 10.0, "generated forest horizon has actual relief")
	check(w._horizon.position.y < low, "fallback cannot occlude the valleys")
	# The headless dummy rendering server returns the initial texture from
	# get_image even after update. Check its live upload source and flush.
	check_eq(mat.get_shader_parameter("coverage"), d._mask, "mask bound to terrain material")
	var mask: Image = d._coverage
	var aligned: int = 0
	var err: float = 0.0
	var buf: PackedFloat32Array = d.multimesh.buffer
	for key: Vector2i in w.terrain.loaded_keys():
		var delta: Vector2i = key - d._corner
		var i: int = (delta.y * DistantTerrain.CHUNKS + delta.x) * 12
		check_eq(mask.get_pixelv(delta).r, 1.0, "mask hides real chunk %s" % key)
		var centre := Vector3(buf[i + 3], 0.0, buf[i + 11]) + d.position + w.origin
		check_vec_near(centre, Vector3(key.x + 0.5, 0.0, key.y + 0.5) * 64.0, 0.001, "tile centre")
		var td: TerrainChunkData = w.terrain.get_chunk_data(key.x, key.y)
		for z: int in 5:
			for x: int in 5:
				var y: float = image.get_pixel(delta.x * 4 + x, delta.y * 4 + z).r
				err = maxf(err, absf(y - td.height_at_index(x * (td.n - 1) / 4, z * (td.n - 1) / 4)))
				aligned += 1
	check(aligned > 100 and err < 0.001, "aligned heights agree with streamed terrain")
	print("    forest:7 horizon after %d ms, %d samples 1-1.6 km: %.2f to %.2f m (%.2f m relief, %.2f m above water); %d streamed samples max error %.6f m" % [latency, count, low, high, high - low, high - sea_low, aligned, err])
	var drop_key: Vector2i = w.terrain.loaded_keys()[0]
	var dropped: TerrainChunkData = w.terrain.get_chunk_data(drop_key.x, drop_key.y)
	w.terrain.drop_chunk(drop_key.x, drop_key.y)
	await frames(2)
	check(not d._dirty, "mask uploaded")
	check_eq(d._coverage.get_pixelv(drop_key - d._corner).r, 0.0, "dropped terrain reveals coarse tile")
	w.terrain.submit_chunk(dropped)
	w.terrain.flush()
	await frames(2)
	check(not d._dirty, "mask uploaded")
	check_eq(d._coverage.get_pixelv(drop_key - d._corner).r, 1.0, "rebuilt terrain covers coarse tile")
	var corner: Vector3 = d.position + w.origin
	w.set_origin_world(w.origin.x - 128.0, w.origin.z + 64.0)
	check_vec_near(d.position + w.origin, corner, 0.001, "existing relief stays fixed while refreshing")
	await h.stop()
	await frames(1)
	check(not d._requesting, "pending request released on shutdown")
