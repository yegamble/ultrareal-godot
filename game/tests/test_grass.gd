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
	g.tuft = VegetationLibrary.create_default()[0]
	for s: VegetationSpecies in VegetationLibrary.create_default():
		if s.kind == VegetationMeshGen.KIND_GRASS:
			g.tuft = s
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
	check_eq(a.buf, b.buf, "same tile, same tufts")
	check_eq(a.buf.size(), a.count * 16, "buffer sized to the count")
	var m := GrassField.TileJob.new()
	m.key = a.key
	m.step = a.step
	GrassField.scatter(m)
	check(m.missing and m.count == 0, "no terrain data: retried later, nothing placed")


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
