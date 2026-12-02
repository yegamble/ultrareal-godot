class_name GrassField
extends Node3D
## Client-side grass detail: tufts scattered around the camera in 16 m tiles,
## placed from the loaded terrain's height + splat (grass weight, lawn aux),
## rendered as one MultiMesh per tile. Purely visual (no collision); the core
## is not involved, as is standard for ground cover. Tiles are scattered on
## WorkerThreadPool (at most [member max_jobs] at once, nearest first) from
## the tile's TerrainChunkData (a 16 m tile lies inside one 64 m chunk; the
## data object is replaced, never mutated, when the chunk changes); the main
## thread only creates the RIDs, within [member budget_ms], and recycles
## tiles as the camera moves.

const TILE: float = 16.0

var terrain: TerrainRenderer
var tuft: VegetationSpecies
var radius: float = 55.0
var spacing: float = 0.42        # m between clumps at full density
var density: float = 1.0
var budget_ms: float = 1.5
var seed: int = 7

var max_jobs: int = 2

var _tiles: Dictionary = {}      # Vector2i -> {"mm": RID, "inst": RID}
var _center := Vector2i(1 << 30, 0)
var _queue: Array[Vector2i] = []
var _settings: Node
var _jobs: Dictionary = {}       # Vector2i -> TileJob (running)
var _gen: int = 0                # bumped by clear(): results of older jobs are dropped
## Tiles scattered (worker jobs finished and committed).
var stat_built: int = 0

## Scatter input (immutable snapshot) and output of one tile.
class TileJob:
	var key: Vector2i
	var gen: int
	var data: TerrainChunkData
	var origin: Vector3
	var step: float
	var far: bool
	var seed: int
	var task: int = -1
	var buf := PackedFloat32Array()
	var count: int = 0
	var missing: bool = false


func _ready() -> void:
	_settings = get_node_or_null("/root/Settings")
	if _settings != null:
		_settings.changed.connect(_apply_settings)
		_apply_settings()


func _apply_settings() -> void:
	radius = _settings.get_f("grass_radius")
	density = _settings.get_f("veg_density")
	clear()


func _exit_tree() -> void:
	clear()


func _wait_jobs() -> void:
	for k: Vector2i in _jobs:
		WorkerThreadPool.wait_for_task_completion((_jobs[k] as TileJob).task)
	_jobs.clear()


## Tiles waiting or being scattered (tests).
func pending_count() -> int:
	return _queue.size() + _jobs.size()


func clear() -> void:
	_gen += 1
	_wait_jobs()
	for k: Vector2i in _tiles:
		_free_tile(_tiles[k])
	_tiles.clear()
	_queue.clear()
	_center = Vector2i(1 << 30, 0)


func tile_count() -> int:
	return _tiles.size()


## Forces a rebuild of tiles overlapping a terrain edit.
func invalidate_around(local_pos: Vector3, r: float) -> void:
	for k: Vector2i in _tiles.keys():
		var c := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
		if c.distance_to(Vector2(local_pos.x, local_pos.z)) < r + TILE:
			_free_tile(_tiles[k])
			_tiles.erase(k)
			_queue.push_front(k)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"grass_field.proc", t0)


func _process_body(_delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or terrain == null or tuft == null:
		return
	var cp: Vector3 = cam.global_position
	var center := Vector2i(floori(cp.x / TILE), floori(cp.z / TILE))
	if center != _center:
		_center = center
		_retarget(cp)
	_collect(budget_ms)
	_start_jobs(cp)


## Commits finished jobs (main thread) within [param ms].
func _collect(ms: float) -> void:
	var t0: int = Time.get_ticks_usec()
	for k: Vector2i in _jobs.keys():
		var j: TileJob = _jobs[k]
		if not WorkerThreadPool.is_task_completed(j.task):
			continue
		WorkerThreadPool.wait_for_task_completion(j.task)
		_jobs.erase(k)
		_commit_tile(j)
		if float(Time.get_ticks_usec() - t0) * 0.001 >= ms:
			break


func _start_jobs(cp: Vector3) -> void:
	while _jobs.size() < max_jobs and not _queue.is_empty():
		var k: Vector2i = _queue.pop_front()
		if _tiles.has(k) or _jobs.has(k):
			continue
		var j: TileJob = _make_job(k, cp)
		j.task = ThreadGuard.task(GrassField.scatter.bind(j), "grass tile")
		_jobs[k] = j


func _make_job(k: Vector2i, cp: Vector3) -> TileJob:
	var c := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
	var j := TileJob.new()
	j.key = k
	j.gen = _gen
	j.far = c.distance_to(Vector2(cp.x, cp.z)) > radius * 0.55
	j.step = spacing / sqrt(maxf(density, 0.05)) * (1.6 if j.far else 1.0)
	j.seed = seed
	j.origin = terrain.origin
	var wx: float = c.x + terrain.origin.x
	var wz: float = c.y + terrain.origin.z
	j.data = terrain.get_chunk_data(floori(wx / TerrainChunkData.CHUNK_SIZE_M), floori(wz / TerrainChunkData.CHUNK_SIZE_M))
	return j


func _commit_tile(j: TileJob) -> void:
	if j.gen != _gen or _tiles.has(j.key):
		return
	if j.missing and j.count == 0:
		_queue.append(j.key) # terrain not loaded yet; retry later
		return
	var tile: Dictionary = {}
	if j.count > 0:
		var mm: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(mm, tuft.lods[0].get_rid())
		RenderingServer.multimesh_allocate_data(mm, j.count, RenderingServer.MULTIMESH_TRANSFORM_3D, false, true)
		RenderingServer.multimesh_set_buffer(mm, j.buf)
		var inst: RID = RenderingServer.instance_create2(mm, get_world_3d().scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(inst, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		tile = {"mm": mm, "inst": inst}
	_tiles[j.key] = tile
	stat_built += 1


func _retarget(cp: Vector3) -> void:
	var r: int = ceili(radius / TILE)
	var want: Dictionary = {}
	for dz: int in range(-r, r + 1):
		for dx: int in range(-r, r + 1):
			var k := Vector2i(_center.x + dx, _center.y + dz)
			var c := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
			if c.distance_to(Vector2(cp.x, cp.z)) < radius + TILE * 0.7:
				want[k] = true
	for k: Vector2i in _tiles.keys():
		if not want.has(k):
			_free_tile(_tiles[k])
			_tiles.erase(k)
	_queue.clear()
	var todo: Array = []
	for k: Vector2i in want:
		if not _tiles.has(k):
			todo.append(k)
	todo.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a - _center).length_squared() < Vector2(b - _center).length_squared())
	for k: Vector2i in todo:
		_queue.append(k)


## Worker: scatters one tile from its chunk's data (plain data only). The
## result depends only on the tile key, seed, density and terrain data.
static func scatter(j: TileJob) -> void:
	var n: int = int(TILE / j.step)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(j.key.x, j.key.y, j.seed))
	var buf := PackedFloat32Array()
	buf.resize(n * n * 16)
	var count: int = 0
	var o: int = 0
	var x0: float = j.key.x * TILE
	var z0: float = j.key.y * TILE
	var data: TerrainChunkData = j.data
	var step: float = j.step
	for jj: int in n:
		for i: int in n:
			var x: float = x0 + (i + rng.randf()) * step
			var z: float = z0 + (jj + rng.randf()) * step
			if data == null:
				j.missing = true
				continue
			var wx: float = x + j.origin.x
			var wz: float = z + j.origin.z
			var lx: float = wx - data.cx * TerrainChunkData.CHUNK_SIZE_M
			var lz: float = wz - data.cz * TerrainChunkData.CHUNK_SIZE_M
			var h: float = data.height_at_local(lx, lz)
			if is_nan(h):
				j.missing = true
				continue
			var w: Color = data.splat_at_local(lx, lz)
			var aux: int = data.aux_at_local(lx, lz) & 3
			var g: float = w.r
			if aux == TerrainChunkData.AUX_LAWN:
				g = 1.0
			elif aux != TerrainChunkData.AUX_NATURAL:
				g = 0.0
			if rng.randf() > g * g:
				continue
			var s: float = rng.randf_range(0.6, 1.2) * (1.3 if j.far else 1.0)
			if aux == TerrainChunkData.AUX_LAWN:
				s *= 0.45 # mown
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
			buf[o] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = x
			buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = h - 0.03
			buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = z
			buf[o + 12] = rng.randf()
			buf[o + 13] = rng.randf()
			buf[o + 14] = s
			buf[o + 15] = 0.0
			o += 16
			count += 1
	buf.resize(count * 16)
	j.buf = buf
	j.count = count


func _free_tile(t: Dictionary) -> void:
	if t.has("inst"):
		RenderingServer.free_rid(t["inst"])
		RenderingServer.free_rid(t["mm"])
