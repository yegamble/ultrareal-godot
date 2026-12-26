extends TestCase
## GrassField: tiles are scattered on worker jobs (plain data) and committed
## on the main thread; results are deterministic and stale jobs are dropped.


func _lawn_chunk(cx: int, cz: int) -> TerrainChunkData:
	var d := TerrainChunkData.new()
	d.cx = cx
	d.cz = cz
	d.lod = 0
	d.allocate(65)
	for k: int in d.n * d.n:
		d.heights[k] = 2.0 + 0.01 * float(k % d.n)
		d.splat[k * 4] = 255
		d.aux[k] = TerrainChunkData.AUX_LAWN if (k / d.n) < 32 else TerrainChunkData.AUX_NATURAL
	return d


func _field() -> Array:
	var r := TerrainRenderer.new()
	add(r)
	r.submit_chunk(_lawn_chunk(0, 0))
	r.flush()
	var cam := Camera3D.new()
	add(cam)
	cam.current = true
	cam.global_position = Vector3(32, 3, 32)
	var g := GrassField.new()
	g.terrain = r
	add(g)
	g.radius = 20.0   # after _ready (Settings): every wanted tile lies in chunk (0, 0)
	return [r, g, cam]


func test_tiles_are_built_by_worker_jobs() -> void:
	var f: Array = _field()
	var g: GrassField = f[1]
	var tasks0: int = ThreadGuard.tasks_started()
	for i: int in 200:
		await frames(1)
		if g.pending_count() == 0 and g.tile_count() > 0:
			break
	check_eq(g.pending_count(), 0, "every wanted tile scattered")
	check(g.tile_count() >= 4, "tiles around the camera: %d" % g.tile_count())
	check_eq(g.stat_built, g.tile_count(), "every tile came from a committed job")
	check(g._jobs.size() <= g.max_jobs, "bounded job count")
	check(ThreadGuard.violations().is_empty(), "no thread violations: %s" % str(ThreadGuard.violations()))
	check(ThreadGuard.tasks_started() > tasks0, "worker tasks started")


func test_scatter_is_deterministic_and_reads_only_the_snapshot() -> void:
	var d: TerrainChunkData = _lawn_chunk(0, 0)
	var a := GrassField.TileJob.new()
	a.key = Vector2i(1, 1)
	a.data = d
	a.step = 0.42
	a.seed = 7
	var b := GrassField.TileJob.new()
	b.key = a.key
	b.data = d
	b.step = a.step
	b.seed = a.seed
	GrassField.scatter(a)
	GrassField.scatter(b)
	check(a.count > 100, "a lawn tile gets tufts: %d" % a.count)
	var cells := {}
	for i: int in a.count:
		var w: float = a.buf[i * 16 + 15]
		check(w >= 1.0 and w < 1.0 + GroundAssets.CELLS, "custom.w = cell + 1 + rank")
		cells[int(w) - 1] = true
	check(cells.size() >= 3, "several atlas cells used: %s" % str(cells.keys()))
	check_eq(a.buf, b.buf, "same tile, same tufts")
	check_eq(a.buf.size(), a.count * 16, "buffer sized to the count")
	var m := GrassField.TileJob.new()
	m.key = a.key
	m.step = a.step
	GrassField.scatter(m)
	check(m.missing and m.count == 0, "no terrain data: retried later, nothing placed")


func test_canopy_turns_meadow_into_forest_floor() -> void:
	var d: TerrainChunkData = _lawn_chunk(0, 0)
	for k: int in d.n * d.n:
		d.aux[k] = TerrainChunkData.AUX_NATURAL
	var open := GrassField.TileJob.new()
	open.key = Vector2i(1, 1)
	open.data = d
	open.step = 0.42
	open.seed = 7
	GrassField.scatter(open)
	var shaded := GrassField.TileJob.new()
	shaded.key = open.key
	shaded.data = d
	shaded.step = open.step
	shaded.seed = open.seed
	var full := PackedByteArray()
	full.resize(CanopyMap.RES * CanopyMap.RES * CanopyMap.CH)
	for k: int in CanopyMap.RES * CanopyMap.RES:
		full[k * CanopyMap.CH] = 250
		full[k * CanopyMap.CH + 2] = 250
	shaded.canopy = full
	GrassField.scatter(shaded)
	check(shaded.count < open.count * 0.25, "closed canopy: sparse undergrowth (%d vs %d)" % [shaded.count, open.count])
	var ferns: int = 0
	for i: int in shaded.count:
		if int(shaded.buf[i * 16 + 15]) - 1 == GroundAssets.CELL_FERN:
			ferns += 1
	check(ferns > 0, "ferns under the canopy")


func _scatter_surface(weights: Vector4i, aux: int = TerrainChunkData.AUX_NATURAL) -> GrassField.TileJob:
	var d: TerrainChunkData = _lawn_chunk(0, 0)
	d.aux.fill(aux)
	for k: int in d.n * d.n:
		for channel: int in 4:
			d.splat[4 * k + channel] = weights[channel]
	var j := GrassField.TileJob.new()
	j.key = Vector2i(1, 1)
	j.data = d
	j.step = 0.42
	j.seed = 7
	GrassField.scatter(j)
	return j


func test_natural_ground_cover_fades_out_on_sand_and_rock() -> void:
	# Real dunes and ridges retain a soil contribution even when bare.
	for weights: Vector4i in [Vector4i(0, 45, 0, 210), Vector4i(0, 65, 190, 0), Vector4i(10, 65, 90, 90)]:
		var j: GrassField.TileJob = _scatter_surface(weights)
		check_eq(j.count, 0, "no clumps on bare ground %s" % weights)
		check(j.buf.is_empty() and not j.missing, "bare tile needs no buffer or retry")
	var meadow: GrassField.TileJob = _scatter_surface(Vector4i(190, 65, 0, 0))
	var edge: GrassField.TileJob = _scatter_surface(Vector4i(90, 65, 0, 100))
	check(edge.count > 0 and edge.count < meadow.count * 0.5, "sparse dune fringe, dense meadow")
	check(_scatter_surface(Vector4i(0, 255, 0, 0)).count > 500, "dry earth supports thinner meadow")
	check(_scatter_surface(Vector4i(0, 45, 0, 210), TerrainChunkData.AUX_LAWN).count > 500, "maintained lawns keep their turf")


func test_surface_change_discards_old_grass_heights() -> void:
	var f: Array = _field()
	var r: TerrainRenderer = f[0]
	var g: GrassField = f[1]
	var old: GrassField.TileJob = g._make_job(Vector2i.ZERO, Vector3.ZERO)
	GrassField.scatter(old)
	var lowered: TerrainChunkData = _lawn_chunk(0, 0)
	lowered.heights.fill(-3.0)
	r.submit_chunk(lowered)
	r.flush()
	g._commit_tile(old)
	check_eq(g.tile_count(), 0, "old clumps cannot float above lowered terrain")
	check(g._queue.has(old.key), "affected tile queued for a fresh scatter")
	var fresh: GrassField.TileJob = g._make_job(old.key, Vector3.ZERO)
	GrassField.scatter(fresh)
	check(fresh.count > 0, "lowered terrain still gets grass")
	if fresh.count > 0:
		check_near(fresh.buf[7], -3.03, 1e-5, "roots sit 3 cm below the new mesh")


func test_clear_drops_running_jobs() -> void:
	var f: Array = _field()
	var g: GrassField = f[1]
	await frames(1)
	g.clear()
	check_eq(g._jobs.size(), 0, "clear waits for and forgets running jobs")
	check_eq(g.tile_count(), 0, "no tiles after clear")
	for i: int in 200:
		await frames(1)
		if g.pending_count() == 0 and g.tile_count() > 0:
			break
	check(g.tile_count() > 0, "tiles rebuilt after clear")


func test_band_change_keeps_tiles_until_replaced() -> void:
	var f: Array = _field()
	var g: GrassField = f[1]
	var cam: Camera3D = f[2]
	g.radius = 40.0
	g.clear()
	for i: int in 300:
		await frames(1)
		if g.pending_count() == 0 and g.tile_count() > 0:
			break
	var before: Dictionary = {}
	for k: Vector2i in g._tiles:
		before[k] = int(g._tiles[k]["band"])
	cam.global_position += Vector3(17, 0, 0)
	await frames(1)
	var kept: int = 0
	var rebanded: int = 0
	for k: Vector2i in before:
		if g._tile_dist(k, cam.global_position) < g.radius:
			check(g._tiles.has(k), "tile %s still drawn while its replacement is built" % k)
			kept += 1
			if g.band_for(g._tile_dist(k, cam.global_position)) != before[k]:
				rebanded += 1
	check(kept > 0, "tiles stay in range")
	check(rebanded > 0, "moving changes some tiles' band (%d)" % rebanded)
	for i: int in 300:
		await frames(1)
		if g.pending_count() == 0:
			break
	for k: Vector2i in g._tiles:
		check_eq(int(g._tiles[k]["band"]), g.band_for(g._tile_dist(k, g._cam_pos)), "tile %s rebuilt at its band" % k)
