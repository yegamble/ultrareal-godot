class_name GrassField
extends Node3D
## Client-side grass detail: tufts scattered around the camera in 16 m tiles,
## placed from the loaded terrain's height + splat (grass weight, lawn aux),
## rendered as one MultiMesh per tile. Purely visual (no collision); the core
## is not involved, as is standard for ground cover. Tiles are built a few per
## frame within a time budget and recycled as the camera moves.

const TILE: float = 16.0

var terrain: TerrainRenderer
var tuft: VegetationSpecies
var radius: float = 55.0
var spacing: float = 0.42        # m between clumps at full density
var density: float = 1.0
var budget_ms: float = 1.5
var seed: int = 7

var _tiles: Dictionary = {}      # Vector2i -> {"mm": RID, "inst": RID}
var _center := Vector2i(1 << 30, 0)
var _queue: Array[Vector2i] = []
var _settings: Node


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


func clear() -> void:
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
	var t0: int = Time.get_ticks_usec()
	while not _queue.is_empty() and float(Time.get_ticks_usec() - t0) * 0.001 < budget_ms:
		var k: Vector2i = _queue.pop_front()
		if not _tiles.has(k):
			_build_tile(k, cp)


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


func _build_tile(k: Vector2i, cp: Vector3) -> void:
	var c := Vector2((k.x + 0.5) * TILE, (k.y + 0.5) * TILE)
	var far: bool = c.distance_to(Vector2(cp.x, cp.z)) > radius * 0.55
	var step: float = spacing / sqrt(maxf(density, 0.05)) * (1.6 if far else 1.0)
	var n: int = int(TILE / step)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(k.x, k.y, seed))
	var buf := PackedFloat32Array()
	buf.resize(n * n * 16)
	var count: int = 0
	var o: int = 0
	var x0: float = k.x * TILE
	var z0: float = k.y * TILE
	var missing: bool = false
	for j: int in n:
		for i: int in n:
			var x: float = x0 + (i + rng.randf()) * step
			var z: float = z0 + (j + rng.randf()) * step
			var h: float = terrain.height_at(x, z)
			if is_nan(h):
				missing = true
				continue
			var wx: float = x + terrain.origin.x
			var wz: float = z + terrain.origin.z
			var cx: int = floori(wx / TerrainChunkData.CHUNK_SIZE_M)
			var cz: int = floori(wz / TerrainChunkData.CHUNK_SIZE_M)
			var data: TerrainChunkData = terrain.get_chunk_data(cx, cz)
			var lx: float = wx - cx * TerrainChunkData.CHUNK_SIZE_M
			var lz: float = wz - cz * TerrainChunkData.CHUNK_SIZE_M
			var w: Color = data.splat_at_local(lx, lz)
			var aux: int = data.aux_at_local(lx, lz) & 3
			var g: float = w.r
			if aux == TerrainChunkData.AUX_LAWN:
				g = 1.0
			elif aux != TerrainChunkData.AUX_NATURAL:
				g = 0.0
			if rng.randf() > g * g:
				continue
			var s: float = rng.randf_range(0.6, 1.2) * (1.3 if far else 1.0)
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
	if missing and count == 0:
		_queue.append(k) # terrain not loaded yet; retry later
		return
	buf.resize(count * 16)
	var tile: Dictionary = {}
	if count > 0:
		var mm: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(mm, tuft.lods[0].get_rid())
		RenderingServer.multimesh_allocate_data(mm, count, RenderingServer.MULTIMESH_TRANSFORM_3D, false, true)
		RenderingServer.multimesh_set_buffer(mm, buf)
		var inst: RID = RenderingServer.instance_create2(mm, get_world_3d().scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(inst, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		tile = {"mm": mm, "inst": inst}
	_tiles[k] = tile


func _free_tile(t: Dictionary) -> void:
	if t.has("inst"):
		RenderingServer.free_rid(t["inst"])
		RenderingServer.free_rid(t["mm"])
