class_name GrassField
extends Node3D
## Client-side ground cover: scanned grass clumps, flowers, herbs and ferns
## ([GroundCover], [GroundAssets]) scattered around the camera in 16 m tiles,
## placed from the loaded terrain's height + splat (grass weight, lawn aux)
## and the canopy raster ([CanopyMap]: forest floor vs meadow), rendered as
## one MultiMesh per tile without shadows. Purely visual (no collision); the
## core is not involved, as is standard for ground cover.
##
## Density: each tile is scattered at the density band of its nearest point
## to the camera (BANDS: relative density 1 / 0.55 / 0.3 of the base
## spacing) and rebuilt when its band changes; within a tile the shader thins
## instances continuously with distance (by a per-instance rank) and grows the
## survivors, so there are no band edges and far clumps are fewer but larger.
##
## Tiles are scattered on WorkerThreadPool (at most [member max_jobs] at once,
## nearest first) from the tile's TerrainChunkData and canopy raster (a 16 m
## tile lies inside one 64 m chunk; both are replaced, never mutated); the
## main thread only creates the RIDs, within [member budget_ms], and recycles
## tiles as the camera moves.
## Highland Crossing adds one opaque MultiMesh per stone-bearing tile in
## the same job and rendering budget. Stones do not affect clump counts.

const TILE: float = 16.0
## Combined rock and sand fraction where natural ground cover fades away.
const MINERAL_FADE: float = 0.2
const MINERAL_BARE: float = 0.55
## Relative clump density of the tile bands (1 = [member spacing]).
const BANDS: PackedFloat32Array = [1.0, 0.55, 0.3]

var terrain: TerrainRenderer
var canopy: CanopyMap
var radius: float = 55.0
var spacing: float = 0.4       # m between clump samples at full density
var density: float = 1.0
var budget_ms: float = 1.5
var seed: int = 7
var crossing_stones: bool = false
var stone_seed: int = 7

var max_jobs: int = 2

var _tiles: Dictionary = {}      # Vector2i -> {"mm": RID, "inst": RID, "band": int, "count": int}
var _center := Vector2i(1 << 30, 0)
var _queue: Array[Vector2i] = []
var _settings: Node
var _jobs: Dictionary = {}       # Vector2i -> TileJob (running)
var _gen: int = 0                # bumped by clear(): results of older jobs are dropped
var _cam_pos := Vector3.ZERO
var _paving: Paving
## Tiles scattered (worker jobs finished and committed).
var stat_built: int = 0

## Immutable regional overview raster shared by the tile workers. The
## actual texels are the same packed array uploaded to terrain.gdshader.
## Its first texel centre is at 'start' in world metres, regardless of LOD.
class Paving:
	var pixels: PackedByteArray
	var start: Vector2
	var size: Vector2i
	var half_width: float

	func fits(wx: float, wz: float, width_scale: float) -> bool:
		var x: float = wx - start.x
		var z: float = wz - start.y
		if x < 0.0 or z < 0.0 or x > size.x - 1 or z > size.y - 1:
			return true
		var ix: int = mini(floori(x), size.x - 2)
		var iz: int = mini(floori(z), size.y - 2)
		var k: int = (iz * size.x + ix) * 2
		# The saturated distance is 10.2 m. Even a diagonal cell away
		# the widest card cannot reach a sidewalk from there.
		if pixels[k] == 255 and pixels[k + 1] == 255:
			return true
		var tx: float = x - ix
		var tz: float = z - iz
		var south: int = k + size.x * 2
		# Reproduce the shader's linear filtering and the two cross
		# sections. A 5 cm allowance covers quantisation and edge AA.
		var margin: float = width_scale * half_width + 0.05
		for channel: int in 2:
			var a: int = k + channel
			var b: int = south + channel
			var d: float = lerpf(lerpf(pixels[a], pixels[a + 2], tx), lerpf(pixels[b], pixels[b + 2], tx), tz) / 25.0
			if channel == 0:
				if d <= 3.5 + margin or absf(d - 5.9) <= 0.9 + margin:
					return false
			elif d <= 3.0 + margin or absf(d - 4.75) <= 0.75 + margin:
				return false
		return true


## Scatter input (immutable snapshot) and output of one tile.
class TileJob:
	var key: Vector2i
	var gen: int
	var data: TerrainChunkData
	var canopy := PackedByteArray()
	var paving: Paving
	var origin: Vector3
	var step: float
	var band: int = 0
	var seed: int
	var stone_seed: int
	var stone_density: float = 0.0
	var stones := PackedFloat32Array()
	var task: int = -1
	var buf := PackedFloat32Array()
	var count: int = 0
	var missing: bool = false


func _ready() -> void:
	_settings = get_node_or_null("/root/Settings")
	if _settings != null:
		_settings.changed.connect(_apply_settings)
		_apply_settings()
	else:
		GroundCover.set_radius(radius)


var _applied_settings: Array = []


## Clears the tiles only when a key the grass reads changed: an audio or FOV
## change must not rebuild the grass.
func _apply_settings() -> void:
	var sig: Array = [_settings.get_value("grass_radius"), _settings.get_value("veg_density")]
	if sig == _applied_settings:
		return
	_applied_settings = sig
	radius = _settings.get_f("grass_radius")
	density = _settings.get_f("veg_density")
	GroundCover.set_radius(radius)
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


## A regional overview can arrive after the initial terrain. Discard
## already scattered tiles and let in-flight jobs finish on their old
## snapshot. Ordinary clears and origin shifts keep this world-space mask.
func set_region_paving(atlas: Dictionary, offset: Vector2) -> void:
	var p := Paving.new()
	p.pixels = atlas.pixels
	p.size = atlas.size
	p.start = offset + Vector2(atlas.left)
	p.half_width = GroundAssets.card_m().x * 0.5 * GroundCover.FAR_GROWTH
	_paving = p
	_invalidate_tiles()


func clear() -> void:
	_wait_jobs()
	_invalidate_tiles()


func _invalidate_tiles() -> void:
	_gen += 1
	for k: Vector2i in _tiles:
		_free_tile(_tiles[k])
	_tiles.clear()
	_queue.clear()
	_center = Vector2i(1 << 30, 0)


func tile_count() -> int:
	return _tiles.size()


## Scattered clumps per density band of the current tiles (before the
## shader's distance thinning).
func band_counts() -> PackedInt32Array:
	var out := PackedInt32Array([0, 0, 0])
	for k: Vector2i in _tiles:
		var t: Dictionary = _tiles[k]
		out[int(t.get("band", 0))] += int(t.get("count", 0))
	return out


## Clumps the shader keeps (not thinned) per band, for the camera position
## the tiles were last retargeted to (expected values, from each instance's
## rank and distance; stats / benchmarks).
func drawn_counts() -> PackedInt32Array:
	var out := PackedInt32Array([0, 0, 0])
	for k: Vector2i in _tiles:
		var t: Dictionary = _tiles[k]
		if not t.has("mm"):
			continue
		var buf: PackedFloat32Array = t["buf"]
		var lvl: float = BANDS[int(t["band"])]
		for i: int in range(0, buf.size(), 16):
			var d: float = Vector2(buf[i + 3] - _cam_pos.x, buf[i + 11] - _cam_pos.z).length()
			if fposmod(buf[i + 15], 1.0) * lvl <= GroundCover.wanted_density(d, radius):
				out[int(t["band"])] += 1
	return out


## Forces a rebuild of tiles overlapping a terrain edit.
func invalidate_around(local_pos: Vector3, r: float) -> void:
	for k: Vector2i in _tiles.keys():
		var c := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
		if c.distance_to(Vector2(local_pos.x, local_pos.z)) < r + TILE:
			_free_tile(_tiles[k])
			_tiles.erase(k)
			_queue.push_front(k)


## Rebuilds the tiles of a world chunk (its canopy raster arrived / changed).
func invalidate_chunk(cx: int, cz: int) -> void:
	if terrain == null:
		return
	var s: float = TerrainChunkData.CHUNK_SIZE_M
	var c := Vector3(cx * s + s * 0.5, 0.0, cz * s + s * 0.5) - terrain.origin
	for k: Vector2i in _tiles.keys():
		var tc := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
		if absf(tc.x - c.x) < s * 0.5 and absf(tc.y - c.z) < s * 0.5:
			_free_tile(_tiles[k])
			_tiles.erase(k)
			_queue.append(k)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"grass_field.proc", t0)


func _process_body(_delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or terrain == null:
		return
	var cp: Vector3 = cam.global_position
	var center := Vector2i(floori(cp.x / TILE), floori(cp.z / TILE))
	if center != _center:
		_center = center
		_cam_pos = cp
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
		if _jobs.has(k):
			if (_jobs[k] as TileJob).gen != _gen:
				# The tile still needs a replacement after the old job exits.
				_queue.push_front(k)
				break
			continue
		var j: TileJob = _make_job(k, cp)
		j.task = ThreadGuard.task(GrassField.scatter.bind(j), "grass tile")
		_jobs[k] = j


## Density band (index into BANDS) for a tile whose nearest point is
## [param d] metres from the camera: the sparsest band still at least as
## dense as the shader wants anywhere in the tile.
func band_for(d: float) -> int:
	var want: float = GroundCover.wanted_density(d, radius)
	for b: int in range(BANDS.size() - 1, -1, -1):
		if BANDS[b] >= want - 1e-4:
			return b
	return 0


func _tile_dist(k: Vector2i, cp: Vector3) -> float:
	var dx: float = maxf(maxf(k.x * TILE - cp.x, cp.x - (k.x + 1) * TILE), 0.0)
	var dz: float = maxf(maxf(k.y * TILE - cp.z, cp.z - (k.y + 1) * TILE), 0.0)
	return sqrt(dx * dx + dz * dz)


func _make_job(k: Vector2i, cp: Vector3) -> TileJob:
	var j := TileJob.new()
	j.key = k
	j.gen = _gen
	j.band = band_for(_tile_dist(k, cp))
	j.step = spacing / sqrt(maxf(density * BANDS[j.band], 0.02))
	j.seed = seed
	j.stone_seed = stone_seed
	j.stone_density = density if crossing_stones else 0.0
	j.origin = terrain.origin
	j.paving = _paving
	var c := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
	var cx: int = floori((c.x + terrain.origin.x) / TerrainChunkData.CHUNK_SIZE_M)
	var cz: int = floori((c.y + terrain.origin.z) / TerrainChunkData.CHUNK_SIZE_M)
	j.data = terrain.get_chunk_data(cx, cz)
	if canopy != null:
		j.canopy = canopy.chunk_raster(cx, cz)
	return j


func _commit_tile(j: TileJob) -> void:
	if j.gen != _gen or (_tiles.has(j.key) and int((_tiles[j.key] as Dictionary).get("band", -1)) == j.band):
		return
	# An edit or LOD change can replace a chunk while the worker is
	# scattering. Never commit clumps at the previous surface's height.
	if j.data != null and terrain.get_chunk_data(j.data.cx, j.data.cz) != j.data:
		if _tile_dist(j.key, _cam_pos) < radius and not _queue.has(j.key):
			_queue.append(j.key)
		return
	if j.missing and j.count == 0:
		_queue.append(j.key) # terrain not loaded yet; retry later
		return
	var tile: Dictionary = {"band": j.band, "count": j.count}
	if j.count > 0:
		var mm: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(mm, GroundCover.mesh().get_rid())
		RenderingServer.multimesh_allocate_data(mm, j.count, RenderingServer.MULTIMESH_TRANSFORM_3D, false, true)
		RenderingServer.multimesh_set_buffer(mm, j.buf)
		var inst: RID = RenderingServer.instance_create2(mm, get_world_3d().scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(inst, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		RenderingServer.instance_geometry_set_shader_parameter(inst, &"tile_density", BANDS[j.band])
		tile["mm"] = mm
		tile["inst"] = inst
		tile["buf"] = j.buf
	if not j.stones.is_empty():
		var stones: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(stones, GroundStones.mesh().get_rid())
		RenderingServer.multimesh_allocate_data(stones, j.stones.size() / 16, RenderingServer.MULTIMESH_TRANSFORM_3D, false, true)
		RenderingServer.multimesh_set_buffer(stones, j.stones)
		var rocks: RID = RenderingServer.instance_create2(stones, get_world_3d().scenario)
		var offset := Vector3(j.key.x * TILE, -j.origin.y, j.key.y * TILE)
		RenderingServer.instance_set_transform(rocks, Transform3D(Basis.IDENTITY, offset))
		RenderingServer.instance_geometry_set_cast_shadows_setting(rocks, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		var extent: float = minf(radius, GroundStones.RANGE_M)
		RenderingServer.instance_geometry_set_shader_parameter(rocks, &"stone_range", extent)
		RenderingServer.instance_geometry_set_visibility_range(rocks, 0.0, extent + TILE, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
		tile["stones"] = stones
		tile["rocks"] = rocks
	if _tiles.has(j.key):
		_free_tile(_tiles[j.key])   # replaced (band change)
	_tiles[j.key] = tile
	stat_built += 1


func _retarget(cp: Vector3) -> void:
	var r: int = ceili(radius / TILE)
	var want: Dictionary = {}
	for dz: int in range(-r, r + 1):
		for dx: int in range(-r, r + 1):
			var k := Vector2i(_center.x + dx, _center.y + dz)
			if _tile_dist(k, cp) < radius:
				want[k] = band_for(_tile_dist(k, cp))
	for k: Vector2i in _tiles.keys():
		if not want.has(k):
			_free_tile(_tiles[k])
			_tiles.erase(k)
	_queue.clear()
	var todo: Array = []
	for k: Vector2i in want:
		# Missing, or scattered for another band: (re)build; a tile keeps
		# drawing until its replacement is committed (no holes).
		if not _tiles.has(k) or int(want[k]) != int((_tiles[k] as Dictionary).get("band", 0)):
			todo.append(k)
	todo.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a - _center).length_squared() < Vector2(b - _center).length_squared())
	for k: Vector2i in todo:
		_queue.append(k)


## Worker: scatters one tile from its chunk's data (plain data only). The
## result depends only on the tile key, seed, band, density, terrain data,
## canopy and the optional regional pavement raster.
static func scatter(j: TileJob) -> void:
	if j.data == null:
		j.missing = true
		return
	var n: int = int(TILE / j.step)
	var rng := RandomNumberGenerator.new()
	var key: Vector2i = j.key
	if j.paving != null:
		# A rebase shifts by whole 64 m chunks. Keep the regional
		# outskirts and verge plants on the same world-space lattice.
		key += Vector2i(roundi(j.origin.x / TILE), roundi(j.origin.z / TILE))
	rng.seed = hash(Vector3i(key.x, key.y, j.seed))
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
			var r1: float = rng.randf()
			var r2: float = rng.randf()
			var r3: float = rng.randf()
			var yaw: float = rng.randf() * TAU
			var rank: float = rng.randf()
			var phase: float = rng.randf()
			var tint: float = rng.randf()
			var wx: float = x + j.origin.x
			var wz: float = z + j.origin.z
			var lx: float = wx - data.cx * TerrainChunkData.CHUNK_SIZE_M
			var lz: float = wz - data.cz * TerrainChunkData.CHUNK_SIZE_M
			var aux: int = data.aux_at_local(lx, lz) & 3
			if aux != TerrainChunkData.AUX_NATURAL and aux != TerrainChunkData.AUX_LAWN:
				continue
			var w: Color = data.splat_at_local(lx, lz)
			# Dunes and exposed rock still have some soil in the splat.
			# Thin before picking a species so that residual soil and forest
			# litter cannot seed grass on bare ground. Reuse the density roll.
			var mineral: float = w.b + w.a
			if aux == TerrainChunkData.AUX_NATURAL and mineral > MINERAL_FADE:
				var keep: float = 1.0 - smoothstep(MINERAL_FADE, MINERAL_BARE, mineral)
				if r1 >= keep:
					continue
				r1 /= keep
			# Stand cover caps the cover (a lone tree does not make forest
			# floor), settled ground keeps grass (as the terrain's
			# ur_forest_floor).
			var cover: float = minf(CanopyMap.cover_at(j.canopy, lx, lz), CanopyMap.cover_at(j.canopy, lx, lz, 2) * 1.15)
			cover *= 1.0 - smoothstep(0.04, 0.2, CanopyMap.cover_at(j.canopy, lx, lz, 3))
			# Dry (soil-weighted) natural ground grows thinner grass.
			var patch: float = GroundCover.patch_at(wx, wz, j.seed)
			var p: Vector3 = GroundCover.pick(aux, w.r + w.g * 0.55, cover, r1, r2, r3, patch)
			if p.x < 0.0:
				continue
			var h: float = data.height_at_local(lx, lz)
			if is_nan(h):
				j.missing = true
				continue
			if j.paving != null and not j.paving.fits(wx, wz, p.y):
				continue
			var b := Basis(Vector3.UP, yaw).scaled(Vector3(p.y, p.z, p.y))
			buf[o] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = x
			buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = h - 0.03
			buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = z
			buf[o + 12] = phase
			buf[o + 13] = tint
			buf[o + 14] = p.y
			if j.stone_density > 0.0 and aux == TerrainChunkData.AUX_NATURAL and w.a > 0.025:
				# Negative custom Z selects the dry scan gradually. Exposed
				# sand kills the last clumps only after their blades yellow.
				buf[o + 14] = -smoothstep(0.025, 0.38, w.a) * (0.77 + 0.23 * patch)
			buf[o + 15] = p.x + 1.0 + rank * 0.999
			o += 16
			count += 1
	buf.resize(count * 16)
	j.buf = buf
	j.count = count
	if j.stone_density > 0.0:
		var world_key := j.key + Vector2i(roundi(j.origin.x / TILE), roundi(j.origin.z / TILE))
		j.stones = GroundStones.scatter(data, world_key, TILE, j.stone_seed, j.stone_density)


func _free_tile(t: Dictionary) -> void:
	if t.has("inst"):
		RenderingServer.free_rid(t["inst"])
		RenderingServer.free_rid(t["mm"])
	if t.has("rocks"):
		RenderingServer.free_rid(t["rocks"])
		RenderingServer.free_rid(t["stones"])
