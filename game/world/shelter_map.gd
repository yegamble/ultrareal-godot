class_name ShelterMap
extends Node
## Rain / snow occluder: a top-down height map of building roofs and floor
## slabs around the viewer (CPU-rasterised from the BuildingSystem's
## components, exact prism / hip roof surfaces), uploaded as the global
## shader texture `ur_shelter_tex` (R32F, metres, Godot-local Y) covering
## `ur_shelter_rect` = (x0, z0, size, 1/size) in Godot-local X/Z.
##   precipitation.gdshader hides drops below the height (no rain indoors),
##   weather_inc.gdshaderinc ur_sheltered(): no wetness / puddles / snow /
##   moss under roofs; inside faces of exterior walls and floors on the
##   foundation read as interior finishes.
## Rebuilt when the viewer moved [member move_threshold] m or building
## chunks were rebuilt (at most every [member min_interval_ms]); the
## rasterisation runs on the WorkerThreadPool, the main thread only uploads.

const NONE: float = -100000.0

var buildings: BuildingSystem
var viewer: Node3D
var res: int = 160
var texel_m: float = 0.8
var move_threshold: float = 12.0
var min_interval_ms: int = 500
var heights := PackedFloat32Array()
var rect := Vector4(0, 0, 1, 1)      # x0, z0, size, 1/size (Godot local)
var stat_builds: int = 0
var stat_last_ms: float = 0.0
var stat_garden_bytes: int = 0

var _image: Image
var _tex: ImageTexture
var _center := Vector3(INF, 0, INF)
var _seen_builds: int = -1
var _t_last: int = 0
var _task: int = -1
var _job_out: Array = []   # heights and optional RGBA8 garden coverage
var _job_rect := Vector4()
var _job_t0: int = 0
## Highland Crossing alone binds a terrain renderer for front gardens.
var garden_terrain: TerrainRenderer
var _garden_tex: ImageTexture
var _job_origin: Vector3
var _gardens_dirty: bool = false


func _ready() -> void:
	heights.resize(res * res)
	heights.fill(NONE)
	_image = Image.create_from_data(res, res, false, Image.FORMAT_RF, heights.to_byte_array())
	_tex = ImageTexture.create_from_image(_image)
	RenderingServer.global_shader_parameter_set(&"ur_shelter_tex", _tex.get_rid())
	RenderingServer.global_shader_parameter_set(&"ur_shelter_rect", Vector4(0, 0, 0, 0))


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	RenderingServer.global_shader_parameter_set(&"ur_shelter_rect", Vector4(0, 0, 0, 0))
	if _garden_tex != null:
		RenderingServer.global_shader_parameter_set(&"ur_garden_rect", Vector4.ZERO)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"shelter_map.proc", t0)


func _process_body(_delta: float) -> void:
	if buildings == null:
		return
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_upload()
	var eye: Vector3 = Vector3.ZERO
	if viewer != null and is_instance_valid(viewer):
		eye = viewer.global_position
	else:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam == null:
			return
		eye = cam.global_position
	var now: int = Time.get_ticks_msec()
	var moved: bool = Vector2(eye.x - _center.x, eye.z - _center.z).length() > move_threshold
	var changed: bool = buildings.stat_builds != _seen_builds
	if (moved or changed or _gardens_dirty) and now - _t_last >= min_interval_ms:
		_t_last = now
		start(eye)


## Origin shift: positions are Godot-local, so rebuild around the viewer.
func rebase() -> void:
	_center = Vector3(INF, 0, INF)
	if _garden_tex != null:
		RenderingServer.global_shader_parameter_set(&"ur_garden_rect", Vector4.ZERO)


## Streaming may deliver a sidewalk after the house it serves.
func terrain_changed(key: Vector2i) -> void:
	if garden_terrain == null:
		return
	var focus := Vector2(_center.x + buildings.origin.x, _center.z + buildings.origin.z)
	var span: float = TerrainChunkData.CHUNK_SIZE_M
	var far: float = res * texel_m * 0.5 + CrossingGardens.REACH
	if Rect2(Vector2(key) * span, Vector2.ONE * span).grow(far).has_point(focus):
		_gardens_dirty = true


## Starts an asynchronous rebuild around [param eye] (Godot local).
func start(eye: Vector3) -> void:
	if _task >= 0:
		return
	_job_t0 = Time.get_ticks_usec()
	_center = eye
	_seen_builds = buildings.stat_builds
	var size: float = res * texel_m
	var x0: float = floorf((eye.x - size * 0.5) / texel_m) * texel_m
	var z0: float = floorf((eye.z - size * 0.5) / texel_m) * texel_m
	_job_rect = Vector4(x0, z0, size, 1.0 / size)
	# Snapshots: the main thread keeps changing the live buildings' states
	# (StructuralUpdate, destruction) while the worker reads them.
	var blds: Array[SimBuilding] = []
	for b: SimBuilding in buildings.buildings():
		# Apply the same 40 m raster guard before copying components.
		# The front walks fit inside this guard too.
		var x: float = b.ox - buildings.origin.x
		var z: float = b.oz - buildings.origin.z
		if x < x0 - 40.0 or x > x0 + size + 40.0 or z < z0 - 40.0 or z > z0 + size + 40.0:
			continue
		blds.append(b.snapshot())
	_job_out = []
	_job_origin = buildings.origin
	_gardens_dirty = false
	var chunks: Dictionary = {}
	if garden_terrain != null and not blds.is_empty():
		# Hold immutable references, like GrassField. Never query the tree
		# on the worker, including when a path crosses a chunk boundary.
		var corner := Vector2(x0 + _job_origin.x, z0 + _job_origin.z)
		var extent := Rect2(corner, Vector2.ONE * size).grow(CrossingGardens.REACH)
		var lo := Vector2i((extent.position / TerrainChunkData.CHUNK_SIZE_M).floor())
		var hi := Vector2i((extent.end / TerrainChunkData.CHUNK_SIZE_M).floor())
		for z: int in range(lo.y, hi.y + 1):
			for x: int in range(lo.x, hi.x + 1):
				chunks[Vector2i(x, z)] = garden_terrain.get_chunk_data(x, z)
	_task = ThreadGuard.task(ShelterMap._job.bind(_job_out, blds, _job_origin, x0, z0, texel_m, res, chunks), "shelter map")


static func _job(out: Array, blds: Array[SimBuilding], o: Vector3, x0: float, z0: float, tx: float, n: int, chunks: Dictionary) -> void:
	out.append(rasterize(blds, o, x0, z0, tx, n))
	if not chunks.is_empty():
		out.append(CrossingGardens.rasterize(blds, chunks, Vector2(x0 + o.x, z0 + o.z), tx * 0.5, n * 2))


func _upload() -> void:
	if not ThreadGuard.main("ShelterMap._upload"):
		return
	if buildings.origin != _job_origin:
		return # rebase() has already scheduled a fresh local snapshot
	heights = _job_out[0]
	rect = _job_rect
	_image.set_data(res, res, false, Image.FORMAT_RF, heights.to_byte_array())
	_tex.update(_image)
	RenderingServer.global_shader_parameter_set(&"ur_shelter_rect", rect)
	if garden_terrain != null:
		var pixels: PackedByteArray = _job_out[1] if _job_out.size() > 1 else PackedByteArray()
		stat_garden_bytes = pixels.size()
		if pixels.is_empty():
			RenderingServer.global_shader_parameter_set(&"ur_garden_rect", Vector4.ZERO)
		else:
			var image := Image.create_from_data(res * 2, res * 2, false, Image.FORMAT_RGBA8, pixels)
			if _garden_tex == null:
				_garden_tex = ImageTexture.create_from_image(image)
				RenderingServer.global_shader_parameter_set(&"ur_garden_tex", _garden_tex.get_rid())
			else:
				_garden_tex.update(image)
			RenderingServer.global_shader_parameter_set(&"ur_garden_rect", rect)
	stat_builds += 1
	stat_last_ms = float(Time.get_ticks_usec() - _job_t0) * 0.001


## Synchronous rebuild (tests).
func rebuild(eye: Vector3) -> void:
	start(eye)
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_upload()


## Highest shelter surface above Godot-local (x, z), or [constant NONE].
func height_at(x: float, z: float) -> float:
	var ix: int = floori((x - rect.x) / texel_m)
	var iz: int = floori((z - rect.y) / texel_m)
	if ix < 0 or iz < 0 or ix >= res or iz >= res:
		return NONE
	return heights[iz * res + ix]


static func is_shelter(kind: int) -> bool:
	return kind == SimBuilding.KIND_ROOF_PITCHED or kind == SimBuilding.KIND_ROOF_HIP or kind == SimBuilding.KIND_ROOF_PANEL or kind == SimBuilding.KIND_FLOOR_SLAB


## Rasterises the top surfaces of roofs and slabs: res x res heights,
## row-major z outer, texel centres at x0 + (i + 0.5) * texel.
static func rasterize(blds: Array[SimBuilding], origin: Vector3, x0: float, z0: float, texel: float, res: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(res * res)
	out.fill(NONE)
	var size: float = res * texel
	for b: SimBuilding in blds:
		var bo: Vector3 = b.to_relative(Vector3.ZERO, origin.x, origin.y, origin.z)
		if bo.x < x0 - 40.0 or bo.z < z0 - 40.0 or bo.x > x0 + size + 40.0 or bo.z > z0 + size + 40.0:
			continue
		for i: int in b.count():
			if not is_shelter(b.kind(i)) or b.states[i] >= BuildingSystem.STATE_DETACHED:
				continue
			var s: Vector3 = b.size(i)
			var f := Transform3D(Basis(Vector3.UP, b.yaw), bo) * b.local_frame(i)
			var inv: Transform3D = f.affine_inverse()
			# texel range of the footprint's bounding box
			var hx: float = s.x * 0.5
			var hz: float = s.z * 0.5
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for cx: float in [-hx, hx]:
				for cz: float in [-hz, hz]:
					var w: Vector3 = f * Vector3(cx, 0.0, cz)
					lo = Vector2(minf(lo.x, w.x), minf(lo.y, w.z))
					hi = Vector2(maxf(hi.x, w.x), maxf(hi.y, w.z))
			var ia: int = maxi(floori((lo.x - x0) / texel), 0)
			var ib: int = mini(floori((hi.x - x0) / texel), res - 1)
			var ja: int = maxi(floori((lo.y - z0) / texel), 0)
			var jb: int = mini(floori((hi.y - z0) / texel), res - 1)
			if ia > ib or ja > jb:
				continue
			var kind: int = b.kind(i)
			var base_y: float = f.origin.y - s.y * 0.5
			for jz: int in range(ja, jb + 1):
				for ix: int in range(ia, ib + 1):
					var q: Vector3 = inv * Vector3(x0 + (ix + 0.5) * texel, f.origin.y, z0 + (jz + 0.5) * texel)
					if absf(q.x) > hx or absf(q.z) > hz:
						continue
					var top: float
					if kind == SimBuilding.KIND_ROOF_PITCHED:
						top = base_y + s.y * (1.0 - absf(q.z) / maxf(hz, 1e-3))
					elif kind == SimBuilding.KIND_ROOF_HIP:
						top = base_y + s.y * minf(1.0, minf(1.0 - absf(q.z) / maxf(hz, 1e-3), (hx - absf(q.x)) / maxf(hz, 1e-3)))
					else:
						top = base_y + s.y
					var k: int = jz * res + ix
					if top > out[k]:
						out[k] = top
	return out
