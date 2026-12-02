class_name CanopyMap
extends Node
## Canopy-density raster built on the client from the VEGETATION instances the
## core already sends (no protocol change; deterministic: a pure function of a
## chunk's instance list and the species table).
##
## Per 64 m chunk a RES x RES raster (4 m cells) of
##   r = tree-crown cover 0..1 (soft crown discs, overlaps combine as
##       1 - prod(1 - c)),
##   g = conifer share of that cover 0..1,
##   b = stand cover: the cover averaged over the 3 x 3 cells around (~12 m),
##       high only inside a stand, low under a lone yard or street tree
##       (forest floor needs a stand; a single tree only shades),
##   a = settled: share of roads, sidewalks and lawns within ~10 m (from the
##       chunk's TERRAIN aux, [method set_terrain]): wooded yards and street
##       trees in a settlement keep grass under them, not forest litter.
## Chunks are written into one RGBA8 texture that wraps every SPAN metres of
## world space (toroidal: texel = world position mod SPAN), exposed to shaders
## as the global `ur_canopy` (sample at world xz / SPAN, see
## materials/canopy_inc.gdshaderinc) with `ur_canopy_on` = 1 while a map is
## live. SPAN covers the largest terrain radius (2 x 2048 m), so loaded chunks
## never alias.
##
## Consumers: the terrain (forest floor vs meadow ground, under-canopy ambient
## occlusion, far "forest carpet" colour), the grass field (what grows where:
## [method cover_at]) and the shaders of grass and trunks (ambient under trees).
##
## Rasterising runs on WorkerThreadPool (plain data); the texture is uploaded
## at most once per frame on the main thread.

const RES: int = 16                           # cells per chunk side (4 m)
const CELL_M: float = TerrainChunkData.CHUNK_SIZE_M / RES
const TEX: int = 1024                         # texels per side
const SPAN: float = TEX * CELL_M              # metres per texture wrap (4096)
## Trees lower than this (m) do not count as canopy (shrubs, saplings).
const MIN_TREE_M: float = 4.5
## Bytes per raster cell (cover, conifer share, stand cover, settled).
const CH: int = 4

## A chunk's raster was (re)built (the grass field re-scatters that chunk).
signal chunk_ready(cx: int, cz: int)

## species id -> PackedFloat32Array [crown radius (m at scale 1), height (m at scale 1), conifer 0/1]
var table: Dictionary = {}
var max_jobs: int = 2

var _image: Image
var _tex: ImageTexture
var _dirty: bool = false
var _rasters: Dictionary = {}    # Vector2i -> PackedByteArray (RES*RES*2)
var _means: Dictionary = {}      # Vector2i -> mean cover of the chunk (0..1)
var _mean_sum: float = 0.0
var _inst: Dictionary = {}       # Vector2i -> instance dict (for destroy updates)
var _terrain: Dictionary = {}    # Vector2i -> TerrainChunkData (aux for the settled channel)
var _jobs: Dictionary = {}       # Vector2i -> [task, out Array, gen]
var _want: Dictionary = {}       # Vector2i -> gen requested
var _gen: int = 0
## Chunk rasters committed (tests / stats).
var stat_built: int = 0


func _init() -> void:
	_image = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	_tex = ImageTexture.create_from_image(_image)


func _enter_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"ur_canopy", _tex.get_rid())
	RenderingServer.global_shader_parameter_set(&"ur_canopy_on", 1.0)


func _exit_tree() -> void:
	for k: Vector2i in _jobs:
		WorkerThreadPool.wait_for_task_completion(int((_jobs[k] as Array)[0]))
	_jobs.clear()
	_want.clear()
	RenderingServer.global_shader_parameter_set(&"ur_canopy_on", 0.0)


## Species table from the registered vegetation species.
func set_species(species: Dictionary) -> void:
	table.clear()
	for id: int in species:
		var s: VegetationSpecies = species[id]
		table[id] = PackedFloat32Array([s.crown_radius, s.height, 1.0 if s.kind == VegetationMeshGen.KIND_CONIFER else 0.0])


func set_chunk(cx: int, cz: int, inst: Dictionary) -> void:
	var key := Vector2i(cx, cz)
	_inst[key] = {"species": inst["species"], "state": (inst["state"] as PackedByteArray).duplicate(), "positions": inst["positions"], "scale": inst["scale"]}
	_request(key)


## The chunk's terrain (its aux surface kinds feed the settled channel).
func set_terrain(data: TerrainChunkData) -> void:
	var key := data.key()
	_terrain[key] = data
	if _inst.has(key):
		_request(key)


func drop_chunk(cx: int, cz: int) -> void:
	var key := Vector2i(cx, cz)
	_inst.erase(key)
	_terrain.erase(key)
	_want.erase(key)
	if _rasters.erase(key):
		_mean_sum -= float(_means.get(key, 0.0))
		_means.erase(key)
		_write_block(key, PackedByteArray())


## A destroyed plant (VegetationSystem.instance_destroyed): its crown no longer
## shades the ground.
func destroy_instance(cx: int, cz: int, index: int) -> void:
	var key := Vector2i(cx, cz)
	var d: Dictionary = _inst.get(key, {})
	if d.is_empty() or index < 0 or index >= (d["state"] as PackedByteArray).size():
		return
	var st: PackedByteArray = d["state"]
	st[index] = 1
	d["state"] = st
	_request(key)


## Raster of a loaded chunk (empty when none yet).
func chunk_raster(cx: int, cz: int) -> PackedByteArray:
	return _rasters.get(Vector2i(cx, cz), PackedByteArray())


## Cover 0..1 (bilinear inside the chunk) at chunk-local (x, z) metres of a
## raster from [method rasterize]; 0 for an empty raster.
static func cover_at(raster: PackedByteArray, x: float, z: float, channel: int = 0) -> float:
	if raster.size() < RES * RES * CH:
		return 0.0
	var fx: float = clampf(x / CELL_M - 0.5, 0.0, RES - 1.001)
	var fz: float = clampf(z / CELL_M - 0.5, 0.0, RES - 1.001)
	var ix: int = int(fx)
	var iz: int = int(fz)
	var tx: float = fx - ix
	var tz: float = fz - iz
	var a: float = raster[(iz * RES + ix) * CH + channel]
	var b: float = raster[(iz * RES + ix + 1) * CH + channel]
	var c: float = raster[((iz + 1) * RES + ix) * CH + channel]
	var d: float = raster[((iz + 1) * RES + ix + 1) * CH + channel]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz) / 255.0


## Pure: the RES x RES x (cover, conifer share, stand cover, settled = 0)
## raster of one chunk ([method _job] fills settled from the terrain).
static func rasterize(sp: PackedInt32Array, st: PackedByteArray, pos: PackedVector3Array, scale: PackedFloat32Array, tbl: Dictionary) -> PackedByteArray:
	var keep := PackedFloat32Array()     # per cell: product of (1 - c)
	keep.resize(RES * RES)
	keep.fill(1.0)
	var con := PackedFloat32Array()      # per cell: sum c * conifer, sum c
	con.resize(RES * RES * 2)
	for i: int in sp.size():
		if st[i] != 0 or not tbl.has(sp[i]):
			continue
		var t: PackedFloat32Array = tbl[sp[i]]
		var s: float = scale[i]
		if t[1] * s < MIN_TREE_M:
			continue
		var r: float = maxf(t[0] * s * 0.85, 1.0)
		var p: Vector3 = pos[i]
		var i0: int = maxi(0, floori((p.x - r - CELL_M) / CELL_M))
		var i1: int = mini(RES - 1, floori((p.x + r + CELL_M) / CELL_M))
		var j0: int = maxi(0, floori((p.z - r - CELL_M) / CELL_M))
		var j1: int = mini(RES - 1, floori((p.z + r + CELL_M) / CELL_M))
		for j: int in range(j0, j1 + 1):
			var dz: float = (j + 0.5) * CELL_M - p.z
			for ii: int in range(i0, i1 + 1):
				var dx: float = (ii + 0.5) * CELL_M - p.x
				var d: float = sqrt(dx * dx + dz * dz)
				# Soft crown disc: full inside r - 2 m, none beyond r + 2 m.
				var c: float = clampf((r + 2.0 - d) * 0.25, 0.0, 1.0) * 0.92
				if c <= 0.0:
					continue
				var k: int = j * RES + ii
				keep[k] *= 1.0 - c
				con[k * 2] += c * t[2]
				con[k * 2 + 1] += c
	var out := PackedByteArray()
	out.resize(RES * RES * CH)
	for k: int in RES * RES:
		out[k * CH] = clampi(roundi((1.0 - keep[k]) * 255.0), 0, 255)
		out[k * CH + 1] = clampi(roundi(con[k * 2] / maxf(con[k * 2 + 1], 1e-4) * 255.0), 0, 255) if con[k * 2 + 1] > 0.0 else 0
	# Stand cover: 3 x 3 mean (edges clamped to the chunk).
	for j: int in RES:
		for i: int in RES:
			var sum: int = 0
			for dj: int in range(-1, 2):
				for di: int in range(-1, 2):
					sum += out[(clampi(j + dj, 0, RES - 1) * RES + clampi(i + di, 0, RES - 1)) * CH]
			out[(j * RES + i) * CH + 2] = roundi(sum / 9.0)
	return out


static func _job(out: Array, sp: PackedInt32Array, st: PackedByteArray, pos: PackedVector3Array, scale: PackedFloat32Array, tbl: Dictionary, terrain: TerrainChunkData) -> void:
	var r: PackedByteArray = rasterize(sp, st, pos, scale, tbl)
	var settled: PackedByteArray = settled_raster(terrain)
	for k: int in RES * RES:
		r[k * CH + 3] = settled[k]
	out.append(r)


## Pure: per raster cell the share (0..255) of road, sidewalk and lawn
## samples within ~10 m (2 m sampling, 5 x 5 cell box blur clamped to the
## chunk); all zero without terrain data.
static func settled_raster(d: TerrainChunkData) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(RES * RES)
	if d == null:
		return out
	var cell := PackedFloat32Array()
	cell.resize(RES * RES)
	for j: int in RES:
		for i: int in RES:
			var n: int = 0
			for sj: int in 2:
				for si: int in 2:
					if (d.aux_at_local((i + 0.25 + si * 0.5) * CELL_M, (j + 0.25 + sj * 0.5) * CELL_M) & 3) != TerrainChunkData.AUX_NATURAL:
						n += 1
			cell[j * RES + i] = n * 0.25
	for j: int in RES:
		for i: int in RES:
			var sum: float = 0.0
			for dj: int in range(-2, 3):
				for di: int in range(-2, 3):
					sum += cell[clampi(j + dj, 0, RES - 1) * RES + clampi(i + di, 0, RES - 1)]
			out[j * RES + i] = clampi(roundi(sum / 25.0 * 255.0), 0, 255)
	return out


func _request(key: Vector2i) -> void:
	_gen += 1
	_want[key] = _gen


func _process(_delta: float) -> void:
	var t0: int = FrameProbe.begin()
	pump()
	FrameProbe.end(&"canopy_map.proc", t0)


## Collects finished rasters, starts new jobs and uploads the texture.
func pump() -> void:
	for key: Vector2i in _jobs.keys():
		if WorkerThreadPool.is_task_completed(int((_jobs[key] as Array)[0])):
			_finish(key)
	for key: Vector2i in _want.keys():
		if _jobs.size() >= max_jobs:
			break
		if _jobs.has(key):
			continue
		var d: Dictionary = _inst.get(key, {})
		if d.is_empty():
			_want.erase(key)
			continue
		var out: Array = []
		var task: int = ThreadGuard.task(CanopyMap._job.bind(out, d["species"], (d["state"] as PackedByteArray).duplicate(), d["positions"], d["scale"], table.duplicate(), _terrain.get(key)), "canopy chunk")
		_jobs[key] = [task, out, _want[key]]
	if _dirty:
		_dirty = false
		_tex.update(_image)


## Builds everything pending now (tests, captures).
func flush() -> void:
	for i: int in 10000:
		if _want.is_empty() and _jobs.is_empty():
			break
		for key: Vector2i in _jobs.keys():
			_finish(key)
		pump()
	pump()


## Waits for (normally: collects) a job and commits its raster if still wanted.
## Each task id is waited exactly once.
func _finish(key: Vector2i) -> void:
	var j: Array = _jobs[key]
	WorkerThreadPool.wait_for_task_completion(int(j[0]))
	_jobs.erase(key)
	if _want.get(key, -1) == int(j[2]):
		_want.erase(key)
		_commit(key, (j[1] as Array)[0])


func pending_count() -> int:
	return _want.size() + _jobs.size()


## Mean canopy cover of the loaded chunks (0..1; 0 when none): the land
## beyond the loaded range is coloured by it (SimWorld's horizon ground).
func mean_cover() -> float:
	return clampf(_mean_sum / maxf(_means.size(), 1), 0.0, 1.0) if not _means.is_empty() else 0.0


func _commit(key: Vector2i, raster: PackedByteArray) -> void:
	_rasters[key] = raster
	var sum: int = 0
	for k: int in RES * RES:
		sum += raster[k * CH]
	_mean_sum += sum / (255.0 * RES * RES) - float(_means.get(key, 0.0))
	_means[key] = sum / (255.0 * RES * RES)
	_write_block(key, raster)
	stat_built += 1
	chunk_ready.emit(key.x, key.y)


func _write_block(key: Vector2i, raster: PackedByteArray) -> void:
	var x0: int = posmod(key.x * RES, TEX)
	var y0: int = posmod(key.y * RES, TEX)
	var empty: bool = raster.size() < RES * RES * CH
	for j: int in RES:
		for i: int in RES:
			var k: int = (j * RES + i) * CH
			_image.set_pixel(x0 + i, y0 + j, Color(0, 0, 0, 0) if empty else Color8(raster[k], raster[k + 1], raster[k + 2], raster[k + 3]))
	_dirty = true
