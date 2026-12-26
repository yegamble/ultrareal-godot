class_name SimMapFeed
extends Node
## Builds the map from what the client has streamed and feeds [MapView]:
## one 64x64 px tile (1 m/px) per terrain chunk, coloured from the TERRAIN
## section (aux surface kind per sample: asphalt road, concrete sidewalk,
## lawn; otherwise land cover from the splat weights; standing water) with
## hillshading from the sent normals, and building footprints (foundation
## boxes, or walls when a building has no foundation) stamped on top. Tiles
## stay after ChunkDrop (explored area) up to [member max_tiles].
## Base layer: the core's Overview (GetOverview 0x0D -> 0x8B) of the whole
## bounded world (4 km around the spawn when unbounded), rasterised the same
## way (surface kinds, water, hillshade, building footprints) and drawn under
## the streamed tiles, which refine it near the player. See
## [method request_overview].
## Also sends the player marker (world position + heading) and nearby people
## (SimWorld.people, when present) while the map is visible.
##
## Threading: tiles are rasterised on WorkerThreadPool from immutable
## snapshots (packed arrays copied by value); the main thread only uploads
## finished tiles (Image + ImageTexture.update), at most
## [member max_tiles_per_job] per job and one job in flight.

const TILE_PX: int = 64
const ROAD := Color8(52, 53, 58)
const SIDEWALK := Color8(184, 181, 172)
const LAWN := Color8(108, 150, 80)
const WATER := Color8(52, 92, 132)
const BUILDING := Color8(196, 112, 88)
const BUILDING_EDGE := Color8(96, 48, 38)
const COVER: Array[Color] = [Color(0.36, 0.48, 0.28), Color(0.5, 0.42, 0.3), Color(0.56, 0.54, 0.5), Color(0.76, 0.7, 0.52)]
## Footprint record: centre x, z (chunk-local of the owning tile), half x, half z, cos, sin.
const RECT_STRIDE: int = 6

var world: SimWorld
var view: MapView
## Node whose position / `yaw` is the player marker (defaults to world.viewer).
var player: Node3D
var max_tiles: int = 2048
var max_tiles_per_job: int = 8
var marker_interval_ms: int = 100

var stat_tiles_built: int = 0
var stat_commit_ms_max: float = 0.0
## Main-thread ms per uploaded tile, last 256 uploads.
var stat_tile_ms := PackedFloat32Array()

var _terrain: Dictionary = {}       # Vector2i -> TerrainChunkData (latest of each loaded chunk; shared with the renderer)
var _tiles: Dictionary = {}         # Vector2i -> {"img": Image, "tex": ImageTexture}
var _dirty: Dictionary = {}         # Vector2i -> true
var _bld_rects: Dictionary = {}     # building id -> PackedFloat64Array (world: cx, cz, hx, hz, cos, sin)
var _chunk_blds: Dictionary = {}    # origin chunk -> PackedInt64Array building ids
var _tile_blds: Dictionary = {}     # tile key -> {building id: true} (footprints overlapping the tile)
var _task: int = -1
var _job: Array = []                # [keys: Array[Vector2i], out: Array[PackedByteArray]]
var _t_marker: int = 0
var _people_pos := PackedVector3Array()
var _people_heading := PackedFloat32Array()
var _people_2d := PackedVector2Array()
## Last Overview reply (SimProto decode) and its rendered image.
var overview: Dictionary = {}
var overview_image: Image
var overview_rect: Rect2
var _ov_task: int = -1
var _late_req: int = 0


func setup(p_world: SimWorld, p_view: MapView) -> void:
	world = p_world
	view = p_view
	world.client.chunk_data.connect(_on_chunk)
	world.client.chunk_drop.connect(_on_drop)
	world.client.overview_available.connect(_on_overview_available)
	var size_m: float = float(world.config.get("size_m", 0.0))
	view.set_world_bounds(size_m)
	view.follow_player = true
	if CrossingLandscape.enabled(world.config):
		# Frame both ends from the suburban spawn. Do this before the
		# asynchronous overview so it never resets the player's zoom.
		view.meters_per_px = clampf(9000.0 / maxf(640.0, view.size.x), 2.0, 14.0)
	# Site coordinates already use world metres. Unlike the overview,
	# these markers do not change when the map image is refreshed.
	var region: Dictionary = world.info.get("region", {})
	if region.get("version") == 1:
		for site: Dictionary in region.sites:
			var c: Array = site.center_xz_m
			view.add_marker(site.name, Vector2(c[0], c[1]), BUILDING, true)


func _exit_tree() -> void:
	_late_req = 0
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _ov_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_ov_task)
		_ov_task = -1


## Generating erosion regions for a large world can take minutes on a busy
## machine. The wait scales with the area (cold overviews may need hundreds
## of 2 km regions) and Highland Crossing keeps at least its 3 minute budget.
## This background request never gates entering the world, and a late reply
## still updates the map. An explicit caller deadline is used as given.
static func overview_timeout_ms(config: Dictionary) -> int:
	var size_m: float = float(config.get("size_m", 0.0))
	var across: int = ceili(size_m / 2048.0) + 2
	var ms: int = clampi(across * across * 3000, 60000, 900000)
	if CrossingLandscape.enabled(config):
		ms = maxi(ms, 180000)
	return ms


## Asks the core for the overview of the world (bounded: all of it; else
## 4096 m around the spawn) and makes it the map's base layer. Returns true
## when the map has it within the caller's budget. The default background
## request also accepts a late response for as long as this world is open.
func request_overview(timeout_ms: int = -1) -> bool:
	if world == null or world.client == null or not world.client.is_ready():
		return false
	var background: bool = timeout_ms < 0
	if background:
		timeout_ms = overview_timeout_ms(world.config)
	var size_m: float = float(world.config.get("size_m", 0.0))
	var n: int = clampi(int(size_m / 2.0), 256, 1024) if size_m > 0.0 else 1024
	if size_m >= 2048 and size_m <= 32768 and world.config.get("preset") in ["small_city", "metropolis", "region"]:
		view.set_geography_pending()
	var req: int = world.client.next_req()
	_late_req = 0
	world.client.send_frame(SimProto.encode_get_overview(req, 0.0, 0.0, 0.0, n))
	var m: Dictionary = await world.client.wait_reply(req, timeout_ms)
	if m.is_empty() and background and world.client.is_ready() and is_inside_tree():
		# Erosion is already running in the core. Remember the request
		# rather than generating the region again or polling every frame.
		_late_req = req
		return false
	return await _install_overview(m)


func _on_overview_available(req: int) -> void:
	if req == 0 or req != _late_req:
		return
	_late_req = 0
	var m: Dictionary = await world.client.wait_reply(req, 0)
	await _install_overview(m)


func _install_overview(m: Dictionary) -> bool:
	if m.is_empty() or m.has("decode_error") or not bool(m.get("ok", false)):
		view.set_geography({})
		push_warning("SimMapFeed: no overview (%s)" % str(m.get("error", m.get("decode_error", "no reply"))))
		return false
	overview = m
	# Footprints in metres relative to (x0, z0): centre, half extents, rotation.
	var rects := PackedFloat32Array()
	for b: Dictionary in m["buildings"]:
		var a: float = float(b["yaw"])
		var p: Vector2 = b["pos"]
		var hh: Vector2 = b["half"]
		rects.append_array(PackedFloat32Array([p.x, p.y, hh.x, hh.y, cos(a), sin(a)]))
	# out[0] map RGB, out[1] Highland landscape, out[2] country water mask (LA8),
	# out[3] regional paving atlas.
	var out: Array = [null, {}, PackedByteArray(), {}]
	var roads: Array = m.roads.duplicate(true) if world.region_ground != null else []
	var nn: int = int(m["n"])
	if m.has("geography"):
		out[2].resize(nn * nn * 2)
	var cell: float = float(m["cell_m"])
	var route: PackedVector2Array = crossing_route(world.config, m)
	_ov_task = ThreadGuard.task(SimMapFeed._overview_job.bind(out, m, rects, CrossingLandscape.enabled(world.config), route, roads), "map overview")
	while not WorkerThreadPool.is_task_completed(_ov_task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(_ov_task)
	_ov_task = -1
	overview_image = Image.create_from_data(nn, nn, false, Image.FORMAT_RGB8, out[0])
	# Sample (i, j) sits at x0 + i*cell: pixel i covers [x0 + (i - 0.5) cell, x0 + (i + 0.5) cell).
	overview_rect = Rect2(float(m["x0"]) - cell * 0.5, float(m["z0"]) - cell * 0.5, nn * cell, nn * cell)
	view.set_heightmap(overview_image, overview_rect)
	view.set_crossing_route(route)
	if not (out[1] as Dictionary).is_empty():
		world.set_crossing_landscape(out[1])
	view.set_geography(m.get("geography", {}), out[2])
	if world.info.get("region", {}).get("version") == 1:
		_set_region_roads(view, m)
		if (out[3] as Dictionary).is_empty():
			push_warning("SimMapFeed: invalid regional road overview")
			return false
		var origin := Vector2(m.x0, m.z0)
		_apply_paving(world.region_ground, out[3], origin)
		world.grass.set_region_paving(out[3], origin)
	return true


## Only the full preset has a single collector linking all seven areas.
## The core supplies its centreline relative to the overview's origin.
static func crossing_route(config: Dictionary, data: Dictionary) -> PackedVector2Array:
	var route := PackedVector2Array()
	if not CrossingLandscape.enabled(config):
		return route
	for road: Dictionary in data.get("roads", []):
		if int(road["class"]) != 0:
			continue
		var pts: PackedFloat32Array = road["pts"]
		if pts.size() < 4:
			continue
		var origin := Vector2(float(data["x0"]), float(data["z0"]))
		for i: int in range(0, pts.size() - 1, 2):
			route.append(origin + Vector2(pts[i], pts[i + 1]))
		break
	return route


# At 4 m per overview sample the asphalt raster alone can miss a bend.
# Reuse the final core polylines, which are relative to the first sample.
static func _set_region_roads(target: MapView, m: Dictionary) -> void:
	var offset := Vector2(m.x0, m.z0)
	var lines: Array[PackedVector2Array] = []
	var widths := PackedFloat32Array()
	for road: Dictionary in m.roads:
		var p: PackedFloat32Array = road.pts
		if p.size() < 4:
			continue
		var line := PackedVector2Array()
		for i: int in range(0, p.size(), 2):
			line.append(offset + Vector2(p[i], p[i + 1]))
		lines.append(line)
		widths.append(road.width_m)
	target.set_roads(lines, widths)


## One metre per texel, cropped to the roads plus a border. The two
## channels hold distance to the closest collector and local centreline
## at 4 cm per unit. Linear sampling reconstructs a straight edge at any
## bearing, independently of the terrain triangles and LOD. Coordinates
## are relative to Overview's first sample, not the map's half-cell extent.
static func paving_atlas(roads: Array) -> Dictionary:
	const SIZE_M: int = 4096
	const PAD: int = 10
	var lo := Vector2(SIZE_M, SIZE_M)
	var hi := Vector2.ZERO
	if roads.is_empty() or roads.size() > 96:
		return {}
	for road: Dictionary in roads:
		var pts: PackedFloat32Array = road.pts
		var kind: int = road["class"]
		if pts.size() < 4 or pts.size() % 2 != 0 or kind not in [0, 1] or road.width_m != (7.0 if kind == 0 else 6.0):
			return {}
		for i: int in range(0, pts.size(), 2):
			var q := Vector2(pts[i], pts[i + 1])
			if not q.is_finite() or q.x < 0.0 or q.y < 0.0 or q.x > SIZE_M or q.y > SIZE_M:
				return {}
			lo = lo.min(q)
			hi = hi.max(q)
		var bulb: float = road.get("bulb_r", 0.0)
		if bulb != 0.0:
			if kind != 1 or bulb != 9.0:
				return {}
			var end := Vector2(pts[-2], pts[-1])
			var extra: Vector2 = Vector2.ONE * (bulb - road.width_m * 0.5)
			lo = lo.min(end - extra)
			hi = hi.max(end + extra)
	var left := Vector2i(lo.floor() - Vector2.ONE * PAD).max(Vector2i.ZERO)
	var right := Vector2i(hi.ceil() + Vector2.ONE * PAD).min(Vector2i.ONE * SIZE_M)
	var size: Vector2i = right - left + Vector2i.ONE
	var px := PackedByteArray()
	px.resize(size.x * size.y * 2)
	px.fill(255)
	for road: Dictionary in roads:
		var pts: PackedFloat32Array = road.pts
		var channel: int = road["class"]
		var a := Vector2(pts[0], pts[1]) - Vector2(left)
		for i: int in range(2, pts.size(), 2):
			var b := Vector2(pts[i], pts[i + 1]) - Vector2(left)
			var low := Vector2i(a.min(b).floor()) - Vector2i.ONE * PAD
			var high := Vector2i(a.max(b).ceil()) + Vector2i.ONE * PAD
			for z: int in range(maxi(low.y, 0), mini(high.y + 1, size.y)):
				var row: int = z * size.x
				for x: int in range(maxi(low.x, 0), mini(high.x + 1, size.x)):
					var q := Vector2(x, z)
					var d: float = q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b))
					var k: int = (row + x) * 2 + channel
					px[k] = mini(px[k], roundi(d * 25.0))
			a = b
		# Local turning circles have the same verge and sidewalk widths
		# as the approach. Offset their radial distance so the asphalt
		# threshold still represents the full 9 m turning radius.
		var bulb: float = road.get("bulb_r", 0.0)
		if bulb > 0.0:
			var extra: float = bulb - road.width_m * 0.5
			var reach: int = PAD + ceili(extra)
			for z: int in range(maxi(floori(a.y) - reach, 0), mini(ceili(a.y) + reach + 1, size.y)):
				for x: int in range(maxi(floori(a.x) - reach, 0), mini(ceili(a.x) + reach + 1, size.x)):
					var d: float = maxf(0.0, Vector2(x, z).distance_to(a) - extra)
					var k: int = (z * size.x + x) * 2 + channel
					px[k] = mini(px[k], roundi(d * 25.0))
	return {"pixels": px, "left": left, "size": size}


static func _apply_paving(mat: ShaderMaterial, atlas: Dictionary, offset: Vector2) -> void:
	var size: Vector2i = atlas.size
	var image: Image = Image.create_from_data(size.x, size.y, false, Image.FORMAT_RG8, atlas.pixels)
	var start := offset + Vector2(atlas.left) - Vector2(0.5, 0.5)
	mat.set_shader_parameter("region_paving", ImageTexture.create_from_image(image))
	mat.set_shader_parameter("region_paving_uv", Vector4(start.x, start.y, 1.0 / size.x, 1.0 / size.y))


## The overview grid as RGB8 n x n (same palette as the tiles); footprints
## are stamped per building over its bounding box only.
static func rasterize_overview(n: int, cell: float, heights: PackedFloat32Array, flags: PackedByteArray, rects: PackedFloat32Array, water_mask: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var px := PackedByteArray()
	px.resize(n * n * 3)
	var light := Vector3(-1.0, 1.4, -1.0).normalized()
	for j: int in n:
		for i: int in n:
			var s: int = j * n + i
			var f: int = flags[s]
			var kind: int = f & 3
			var c: Color
			if kind == TerrainChunkData.AUX_ROAD:
				c = ROAD
			elif kind == TerrainChunkData.AUX_SIDEWALK:
				c = SIDEWALK
			elif (f & TerrainChunkData.AUX_WET_BIT) != 0 and kind == TerrainChunkData.AUX_NATURAL:
				c = WATER
				if not water_mask.is_empty():
					water_mask[2 * s + 1] = 255  # LA8 alpha cuts water out of the country tint.
			else:
				var hx: float = heights[j * n + mini(i + 1, n - 1)] - heights[j * n + maxi(i - 1, 0)]
				var hz: float = heights[mini(j + 1, n - 1) * n + i] - heights[maxi(j - 1, 0) * n + i]
				var nv := Vector3(-hx / (2.0 * cell), 1.0, -hz / (2.0 * cell)).normalized()
				var shade: float = clampf(nv.dot(light) * 0.9 + 0.25, 0.4, 1.15)
				var ground: Color = COVER[0].lerp(COVER[3], float(f >> 3) / 31.0)
				c = (LAWN if kind == TerrainChunkData.AUX_LAWN else ground) * shade
			var p: int = s * 3
			px[p] = clampi(roundi(c.r * 255.0), 0, 255)
			px[p + 1] = clampi(roundi(c.g * 255.0), 0, 255)
			px[p + 2] = clampi(roundi(c.b * 255.0), 0, 255)
	var br: PackedByteArray = PackedByteArray([roundi(BUILDING.r * 255.0), roundi(BUILDING.g * 255.0), roundi(BUILDING.b * 255.0)])
	for r: int in range(0, rects.size(), RECT_STRIDE):
		var cx: float = rects[r]
		var cz: float = rects[r + 1]
		var ext: float = absf(rects[r + 2] * rects[r + 4]) + absf(rects[r + 3] * rects[r + 5])
		var ext_z: float = absf(rects[r + 2] * rects[r + 5]) + absf(rects[r + 3] * rects[r + 4])
		for j: int in range(maxi(floori((cz - ext_z) / cell), 0), mini(ceili((cz + ext_z) / cell) + 1, n)):
			for i: int in range(maxi(floori((cx - ext) / cell), 0), mini(ceili((cx + ext) / cell) + 1, n)):
				var dx: float = i * cell - cx
				var dz: float = j * cell - cz
				if absf(dx * rects[r + 4] - dz * rects[r + 5]) <= rects[r + 2] + cell * 0.5 and absf(dx * rects[r + 5] + dz * rects[r + 4]) <= rects[r + 3] + cell * 0.5:
					var p: int = (j * n + i) * 3
					px[p] = br[0]
					px[p + 1] = br[1]
					px[p + 2] = br[2]
	return px


func _on_chunk(ch: SimChunkData) -> void:
	var key: Vector2i = ch.key()
	if ch.has_terrain:
		_terrain[key] = ch.terrain
		_dirty[key] = true
	if ch.has_buildings:
		_set_buildings(key, ch.buildings)


## The tile stays (explored area); its terrain reference goes with the chunk.
func _on_drop(cx: int, cz: int) -> void:
	var k := Vector2i(cx, cz)
	_terrain.erase(k)
	_dirty.erase(k)


## Footprints of the buildings whose origin lies in chunk [param key].
func _set_buildings(key: Vector2i, blds: Array[SimBuilding]) -> void:
	var old: PackedInt64Array = _chunk_blds.get(key, PackedInt64Array())
	for id: int in old:
		_unregister(id)
	var ids := PackedInt64Array()
	for b: SimBuilding in blds:
		var rects: PackedFloat64Array = footprint(b)
		if rects.is_empty():
			continue
		_bld_rects[b.id] = rects
		ids.append(b.id)
		for t: Vector2i in _rect_tiles(rects):
			var d: Dictionary = _tile_blds.get(t, {})
			d[b.id] = true
			_tile_blds[t] = d
			if _terrain.has(t):
				_dirty[t] = true
	_chunk_blds[key] = ids


func _unregister(id: int) -> void:
	var rects: PackedFloat64Array = _bld_rects.get(id, PackedFloat64Array())
	for t: Vector2i in _rect_tiles(rects):
		var d: Dictionary = _tile_blds.get(t, {})
		d.erase(id)
		if d.is_empty():
			_tile_blds.erase(t)
		if _terrain.has(t):
			_dirty[t] = true
	_bld_rects.erase(id)


## Oriented footprint boxes of a building in world XZ: foundations that are
## not removed; walls when it has no foundation.
static func footprint(b: SimBuilding) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for pass_kind: int in [SimBuilding.KIND_FOUNDATION, SimBuilding.KIND_WALL]:
		for i: int in b.count():
			if b.kind(i) != pass_kind or b.is_interior(i) or b.states[i] == BuildingSystem.STATE_REMOVED:
				continue
			var p: Vector3 = b.basis() * b.pos(i)
			var a: float = b.yaw + b.cyaw(i)
			var s: Vector3 = b.size(i)
			out.append_array(PackedFloat64Array([b.ox + p.x, b.oz + p.z, s.x * 0.5, s.z * 0.5, cos(a), sin(a)]))
		if not out.is_empty():
			break
	return out


static func _rect_tiles(rects: PackedFloat64Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for r: int in range(0, rects.size(), RECT_STRIDE):
		var ext: float = absf(rects[r + 2] * rects[r + 4]) + absf(rects[r + 3] * rects[r + 5])
		var ext_z: float = absf(rects[r + 2] * rects[r + 5]) + absf(rects[r + 3] * rects[r + 4])
		for tx: int in range(floori((rects[r] - ext) / 64.0), floori((rects[r] + ext) / 64.0) + 1):
			for tz: int in range(floori((rects[r + 1] - ext_z) / 64.0), floori((rects[r + 1] + ext_z) / 64.0) + 1):
				var k := Vector2i(tx, tz)
				if not out.has(k):
					out.append(k)
	return out


# --- frame work --------------------------------------------------------------------

func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"sim_map_feed.proc", t0)


func _process_body(_delta: float) -> void:
	if world == null or view == null:
		return
	pump()
	if view.visible:
		var now: int = Time.get_ticks_msec()
		if now - _t_marker >= marker_interval_ms:
			_t_marker = now
			update_markers()


## Commits a finished job and starts the next one (nearest dirty tiles first).
func pump() -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_commit()
	if _dirty.is_empty():
		return
	var keys: Array = []
	for k: Vector2i in _dirty.keys():
		if _terrain.has(k):
			keys.append(k)
		else:
			_dirty.erase(k)
	if keys.is_empty():
		return
	var c: Vector2 = _player_world_2d() / 64.0
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (Vector2(a) - c).length_squared() < (Vector2(b) - c).length_squared())
	keys.resize(mini(keys.size(), max_tiles_per_job))
	var inputs: Array = []
	for k: Vector2i in keys:
		_dirty.erase(k)
		inputs.append(_snapshot(k))
	var out: Array = []
	out.resize(keys.size())
	_job = [keys, out]
	_task = ThreadGuard.task(SimMapFeed._run_job.bind(inputs, out), "map tiles")


## Rasterises everything pending now (tests, screenshots).
func flush() -> void:
	for i: int in 10000:
		if _task >= 0:
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1
			_commit()
		pump()
		if _task < 0 and _dirty.is_empty():
			return


## Immutable input of one tile: terrain arrays (by value) + footprints in tile-local metres.
func _snapshot(k: Vector2i) -> Dictionary:
	var t: TerrainChunkData = _terrain[k]
	var d: Dictionary = {"key": k, "n": t.n, "heights": t.heights, "normals": t.normals, "splat": t.splat, "aux": t.aux, "water": t.water_level}
	var rects := PackedFloat32Array()
	var ids: Dictionary = _tile_blds.get(k, {})
	for id: int in ids:
		var r: PackedFloat64Array = _bld_rects.get(id, PackedFloat64Array())
		for j: int in range(0, r.size(), RECT_STRIDE):
			rects.append_array(PackedFloat32Array([float(r[j] - k.x * 64.0), float(r[j + 1] - k.y * 64.0), r[j + 2], r[j + 3], r[j + 4], r[j + 5]]))
	d["rects"] = rects
	return d


static func _overview_job(out: Array, data: Dictionary, rects: PackedFloat32Array, crossing: bool, route: PackedVector2Array, roads: Array) -> void:
	var nn: int = int(data["n"])
	out[0] = rasterize_overview(nn, data["cell_m"], data["heights"], data["flags"], rects, out[2])
	if crossing:
		var land: Dictionary = CrossingLandscape.build(nn, data["heights"], data["flags"])
		if not land.is_empty() and not route.is_empty():
			var origin := Vector2(data["x0"], data["z0"])
			land["road"] = CrossingLandscape.road_profile(route, data["roads"], origin)
		out[1] = land
	if not roads.is_empty():
		out[3] = paving_atlas(roads)


static func _run_job(inputs: Array, out: Array) -> void:
	for i: int in inputs.size():
		var d: Dictionary = inputs[i]
		out[i] = rasterize(d["n"], d["heights"], d["normals"], d["splat"], d["aux"], d["water"], d["rects"])


func _commit() -> void:
	if not ThreadGuard.main("SimMapFeed._commit"):
		return
	var t0: int = Time.get_ticks_usec()
	var keys: Array = _job[0]
	var out: Array = _job[1]
	_job = []
	for i: int in keys.size():
		var t1: int = Time.get_ticks_usec()
		var k: Vector2i = keys[i]
		var px: PackedByteArray = out[i]
		var tile: Dictionary = _tiles.get(k, {})
		var img: Image = Image.create_from_data(TILE_PX, TILE_PX, false, Image.FORMAT_RGB8, px)
		if tile.is_empty():
			var tex: ImageTexture = ImageTexture.create_from_image(img)
			tile = {"img": img, "tex": tex}
			_tiles[k] = tile
			view.set_tile(k, tex)
		else:
			tile["img"] = img
			(tile["tex"] as ImageTexture).update(img)
			view.queue_redraw()
		stat_tiles_built += 1
		if stat_tile_ms.size() >= 256:
			stat_tile_ms.remove_at(0)
		stat_tile_ms.append(float(Time.get_ticks_usec() - t1) * 0.001)
	_evict()
	stat_commit_ms_max = maxf(stat_commit_ms_max, float(Time.get_ticks_usec() - t0) * 0.001)


## Keeps at most [member max_tiles]: the farthest from the player go first.
func _evict() -> void:
	if _tiles.size() <= max_tiles:
		return
	var c: Vector2 = _player_world_2d() / 64.0
	var keys: Array = _tiles.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (Vector2(a) - c).length_squared() > (Vector2(b) - c).length_squared())
	for i: int in keys.size() - max_tiles:
		_tiles.erase(keys[i])
		view.remove_tile(keys[i])


## One tile, RGB8 64x64 (1 m/px; pixel (x, z) covers chunk-local [x, x+1) x [z, z+1)).
## Samples the nearest TERRAIN sample at or before the pixel (any LOD).
static func rasterize(n: int, heights: PackedFloat32Array, normals: PackedByteArray, splat: PackedByteArray, aux: PackedByteArray, water_level: float, rects: PackedFloat32Array) -> PackedByteArray:
	var px := PackedByteArray()
	px.resize(TILE_PX * TILE_PX * 3)
	var cell: float = 64.0 / float(n - 1)
	var light := Vector3(-1.0, 1.4, -1.0).normalized()
	var has_water: bool = not is_nan(water_level)
	var nr: int = rects.size() / RECT_STRIDE
	for z: int in TILE_PX:
		var iz: int = mini(int((z + 0.5) / cell), n - 1)
		for x: int in TILE_PX:
			var ix: int = mini(int((x + 0.5) / cell), n - 1)
			var s: int = iz * n + ix
			var c: Color
			var b: int = -1
			# Building footprints win over the ground.
			for r: int in nr:
				var o: int = r * RECT_STRIDE
				var dx: float = x + 0.5 - rects[o]
				var dz: float = z + 0.5 - rects[o + 1]
				var lx: float = absf(dx * rects[o + 4] - dz * rects[o + 5])
				var lz: float = absf(dx * rects[o + 5] + dz * rects[o + 4])
				if lx <= rects[o + 2] and lz <= rects[o + 3]:
					b = 1 if (lx > rects[o + 2] - 0.75 or lz > rects[o + 3] - 0.75) else 0
					if b == 0:
						break
			if b == 0:
				c = BUILDING
			elif b == 1:
				c = BUILDING_EDGE
			else:
				var kind: int = aux[s] & 3
				if kind == TerrainChunkData.AUX_ROAD:
					c = ROAD
				elif kind == TerrainChunkData.AUX_SIDEWALK:
					c = SIDEWALK
				elif has_water and heights[s] < water_level:
					c = WATER
				else:
					var no: int = s * 3
					var nv := Vector3(_snorm(normals[no]), _snorm(normals[no + 1]), _snorm(normals[no + 2]))
					var shade: float = clampf(nv.dot(light) * 0.9 + 0.25, 0.4, 1.15)
					if kind == TerrainChunkData.AUX_LAWN:
						c = LAWN * shade
					else:
						var so: int = s * 4
						var w0: float = splat[so]
						var w1: float = splat[so + 1]
						var w2: float = splat[so + 2]
						var w3: float = splat[so + 3]
						var sum: float = maxf(w0 + w1 + w2 + w3, 1.0)
						c = (COVER[0] * w0 + COVER[1] * w1 + COVER[2] * w2 + COVER[3] * w3) * (shade / sum)
			var p: int = (z * TILE_PX + x) * 3
			px[p] = clampi(roundi(c.r * 255.0), 0, 255)
			px[p + 1] = clampi(roundi(c.g * 255.0), 0, 255)
			px[p + 2] = clampi(roundi(c.b * 255.0), 0, 255)
	return px


static func _snorm(b: int) -> float:
	return float(b - 256 if b > 127 else b) / 127.0


# --- markers -------------------------------------------------------------------------

func _player_node() -> Node3D:
	return player if player != null else world.viewer


func _player_world_2d() -> Vector2:
	var p: Node3D = _player_node()
	if p == null:
		return Vector2.ZERO
	var w: PackedFloat64Array = world.local_to_world(p.global_position)
	return Vector2(w[0], w[2])


## Player position (world XZ) + heading, and the people near the viewer.
func update_markers() -> void:
	var p: Node3D = _player_node()
	if p != null:
		var yaw: Variant = p.get("yaw")
		var heading: float = float(yaw) if yaw != null else p.global_rotation.y
		view.set_player(_player_world_2d(), heading)
	var people: Variant = world.get("people")
	_people_2d.resize(0)
	if people != null and (people as Object).has_method("marker_positions"):
		(people as Object).call("marker_positions", _people_pos, _people_heading)
		_people_2d.resize(_people_pos.size())
		for i: int in _people_pos.size():
			var q: Vector3 = _people_pos[i]
			_people_2d[i] = Vector2(float(q.x) + world.origin.x, float(q.z) + world.origin.z)
	view.set_people(_people_2d, _people_heading)


# --- queries (tests, tools) ------------------------------------------------------------

func has_tile(k: Vector2i) -> bool:
	return _tiles.has(k)


func tile_count() -> int:
	return _tiles.size()


func tile_image(k: Vector2i) -> Image:
	var t: Dictionary = _tiles.get(k, {})
	return t.get("img")


## Median main-thread ms per tile upload (diagnostics, tests).
func median_tile_ms() -> float:
	if stat_tile_ms.is_empty():
		return 0.0
	var a: PackedFloat32Array = stat_tile_ms.duplicate()
	a.sort()
	return a[a.size() / 2]


func pending_count() -> int:
	return _dirty.size() + (1 if _task >= 0 else 0)


## Map colour at a world position (x, z), or transparent when not mapped.
func color_at_world(x: float, z: float) -> Color:
	var k := Vector2i(floori(x / 64.0), floori(z / 64.0))
	var img: Image = tile_image(k)
	if img == null:
		return Color(0, 0, 0, 0)
	return img.get_pixel(clampi(floori(x - k.x * 64.0), 0, TILE_PX - 1), clampi(floori(z - k.y * 64.0), 0, TILE_PX - 1))
