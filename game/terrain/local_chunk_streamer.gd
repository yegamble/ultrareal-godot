class_name LocalChunkStreamer
extends Node
## PRESENTATION TEST STREAMER: emulates what the core's `stream` package does
## for the sandbox (wanted chunk set around the viewer, LOD by distance,
## nearest first, background generation, drops) and hands the results to the
## same consumers the sim client will feed: [TerrainRenderer] and
## [VegetationSystem]. Replaced by the sim client next wave.

signal chunk_generated(data: TerrainChunkData)

var source: LocalHeightfield
var renderer: TerrainRenderer
## Optional vegetation sink: Callable(cx, cz, instances: Dictionary) and drop Callable(cx, cz).
var vegetation_sink: Callable
var vegetation_drop: Callable
var vegetation_generator: Callable # (data: TerrainChunkData) -> Dictionary
## Load radius (m) and LOD distance bands (m) for lod 0..2; beyond = lod 3.
var load_radius: float = 900.0
var lod_bands: PackedFloat32Array = [160.0, 320.0, 640.0]
var max_jobs: int = 3
var viewer: Vector3 = Vector3.ZERO

var _have: Dictionary = {}      # Vector2i -> lod
var _jobs: Dictionary = {}      # Vector2i -> {"task": int, "lod": int, "out": Dictionary}
var _version: Dictionary = {}   # Vector2i -> int
var _dirty: Dictionary = {}     # Vector2i -> true (regenerate after edits)


func _exit_tree() -> void:
	for key: Vector2i in _jobs.keys():
		WorkerThreadPool.wait_for_task_completion(int(_jobs[key]["task"]))
	_jobs.clear()


func lod_for_distance(d: float) -> int:
	for i: int in lod_bands.size():
		if d < lod_bands[i]:
			return i
	return lod_bands.size()


func wanted() -> Dictionary:
	var out: Dictionary = {}
	var s: float = TerrainChunkData.CHUNK_SIZE_M
	var r: int = ceili(load_radius / s)
	var vc := Vector2i(floori(viewer.x / s), floori(viewer.z / s))
	for dz: int in range(-r, r + 1):
		for dx: int in range(-r, r + 1):
			var key := Vector2i(vc.x + dx, vc.y + dz)
			var center := Vector2((key.x + 0.5) * s, (key.y + 0.5) * s)
			var dist: float = maxf(center.distance_to(Vector2(viewer.x, viewer.z)) - s * 0.5, 0.0)
			if dist <= load_radius:
				out[key] = lod_for_distance(dist)
	return out


func mark_dirty(keys: Array) -> void:
	for k: Vector2i in keys:
		if _have.has(k):
			_dirty[k] = true


func is_idle() -> bool:
	return _jobs.is_empty() and _dirty.is_empty() and _missing_count() == 0


func _missing_count() -> int:
	var w: Dictionary = wanted()
	var c: int = 0
	for k: Vector2i in w:
		if not _have.has(k) or _have[k] != w[k]:
			c += 1
	return c


func _process(_delta: float) -> void:
	update_streaming()


func update_streaming() -> void:
	if source == null:
		return
	var w: Dictionary = wanted()
	# Drop chunks out of range.
	for key: Vector2i in _have.keys():
		if not w.has(key):
			_have.erase(key)
			_dirty.erase(key)
			if renderer != null:
				renderer.drop_chunk(key.x, key.y)
			if vegetation_drop.is_valid():
				vegetation_drop.call(key.x, key.y)
	# Collect finished jobs.
	for key: Vector2i in _jobs.keys():
		var job: Dictionary = _jobs[key]
		if not WorkerThreadPool.is_task_completed(int(job["task"])):
			continue
		WorkerThreadPool.wait_for_task_completion(int(job["task"]))
		_jobs.erase(key)
		if not w.has(key):
			continue
		var data: TerrainChunkData = job["out"]["data"]
		_have[key] = data.lod
		if renderer != null:
			renderer.submit_chunk(data)
		if vegetation_sink.is_valid() and job["out"].has("veg"):
			vegetation_sink.call(key.x, key.y, job["out"]["veg"])
		chunk_generated.emit(data)
	# Start new jobs, nearest first.
	if _jobs.size() >= max_jobs:
		return
	var todo: Array = []
	for key: Vector2i in w:
		if _jobs.has(key):
			continue
		if not _have.has(key) or _have[key] != w[key] or _dirty.has(key):
			todo.append(key)
	var vx: float = viewer.x / TerrainChunkData.CHUNK_SIZE_M
	var vz: float = viewer.z / TerrainChunkData.CHUNK_SIZE_M
	todo.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var pa: float = 0.0 if _dirty.has(a) else 1.0
		var pb: float = 0.0 if _dirty.has(b) else 1.0
		if pa != pb:
			return pa < pb
		return Vector2(a.x + 0.5 - vx, a.y + 0.5 - vz).length_squared() < Vector2(b.x + 0.5 - vx, b.y + 0.5 - vz).length_squared())
	for key: Vector2i in todo:
		if _jobs.size() >= max_jobs:
			break
		_dirty.erase(key)
		var lod: int = w[key]
		var ver: int = int(_version.get(key, 0)) + 1
		_version[key] = ver
		var out: Dictionary = {}
		var gen: Callable = vegetation_generator
		var src: LocalHeightfield = _snapshot_source()
		var task: int = WorkerThreadPool.add_task(func() -> void:
			var d: TerrainChunkData = src.generate(key.x, key.y, lod, ver)
			out["data"] = d
			if gen.is_valid():
				out["veg"] = gen.call(d), false, "local chunk")
		_jobs[key] = {"task": task, "lod": lod, "out": out}


## Copies the source so edits made while a job runs do not race with it.
func _snapshot_source() -> LocalHeightfield:
	var s := LocalHeightfield.new(source.seed)
	s.edits = source.edits.duplicate(true)
	return s
