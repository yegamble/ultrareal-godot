class_name WaterSystem
extends Node3D
## WATER sections (tag 8): sea, lake and river surfaces on the TERRAIN sample
## grid. Per chunk one RS mesh of the cells whose four corners have a level
## (rivers slope with their valley, lakes are flat, the sea is at 0), drawn
## with the water material; the terrain hides the parts below the banks.
## [method level_at] gives the bilinear surface height for swimming.
##
## The mesh arrays (a GDScript loop over every cell, up to ~60 ms for a sea
## chunk) are built on a worker; the levels are used at once ([method
## level_at]); the previous mesh of a chunk stays drawn until the new one is
## committed in _process.

var material: Material
var origin: Vector3 = Vector3.ZERO
var view_distance: float = 2500.0

class WChunk:
	var key: Vector2i
	var n: int = 0
	var levels: PackedFloat32Array
	var mesh: RID
	var instance: RID
	var cells: int = 0
	var task: int = -1
	var out: Array = []          # worker result: [mesh arrays]
	var old_mesh: RID            # drawn until the pending mesh replaces it
	var old_instance: RID

var _chunks: Dictionary = {}   # Vector2i -> WChunk
var _orphans: PackedInt64Array = PackedInt64Array()   # tasks of dropped chunks


func _exit_tree() -> void:
	for k: Vector2i in _chunks.keys():
		drop_chunk(k)
	for t: int in _orphans:
		WorkerThreadPool.wait_for_task_completion(t)
	_orphans.clear()


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"water_system.proc", t0)


func _process_body(_delta: float) -> void:
	for k: Vector2i in _chunks:
		var c: WChunk = _chunks[k]
		if c.task >= 0 and WorkerThreadPool.is_task_completed(c.task):
			WorkerThreadPool.wait_for_task_completion(c.task)
			c.task = -1
			_commit(c)
	for i: int in range(_orphans.size() - 1, -1, -1):
		if WorkerThreadPool.is_task_completed(_orphans[i]):
			WorkerThreadPool.wait_for_task_completion(_orphans[i])
			_orphans.remove_at(i)


## Chunks whose mesh is still being built.
func pending_count() -> int:
	var n: int = 0
	for k: Vector2i in _chunks:
		if (_chunks[k] as WChunk).task >= 0:
			n += 1
	return n


## Builds every pending mesh now (tests).
func flush() -> void:
	for k: Vector2i in _chunks:
		var c: WChunk = _chunks[k]
		if c.task >= 0:
			WorkerThreadPool.wait_for_task_completion(c.task)
			c.task = -1
			_commit(c)


func chunk_count() -> int:
	return _chunks.size()


## Cells drawn in chunk [param key] (tests).
func cell_count(key: Vector2i) -> int:
	var c: WChunk = _chunks.get(key)
	return c.cells if c != null else 0


func set_chunk(key: Vector2i, n: int, levels: PackedFloat32Array) -> void:
	var old_mesh := RID()
	var old_instance := RID()
	var prev: WChunk = _chunks.get(key)
	if prev != null:
		# keep the previous surface drawn until the new mesh is ready
		old_mesh = prev.mesh
		old_instance = prev.instance
		prev.mesh = RID()
		prev.instance = RID()
	drop_chunk(key)
	if n < 2 or levels.size() < n * n:
		_free_rids(old_mesh, old_instance)
		return
	var c := WChunk.new()
	c.key = key
	c.n = n
	c.levels = levels
	c.old_mesh = old_mesh
	c.old_instance = old_instance
	_chunks[key] = c
	c.out = []
	c.task = ThreadGuard.task(WaterSystem._build_job.bind(c.out, n, levels), "water chunk")


static func _build_job(out: Array, n: int, levels: PackedFloat32Array) -> void:
	out.append(build_arrays(n, levels))


static func _free_rids(mesh: RID, instance: RID) -> void:
	if instance.is_valid():
		RenderingServer.free_rid(instance)
	if mesh.is_valid():
		RenderingServer.free_rid(mesh)


## The RenderingServer side of a finished mesh build (main thread).
func _commit(c: WChunk) -> void:
	var arr: Array = c.out[0] if not c.out.is_empty() else []
	c.out = []
	_free_rids(c.old_mesh, c.old_instance)
	c.old_mesh = RID()
	c.old_instance = RID()
	c.cells = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 6 if not arr.is_empty() else 0
	if c.cells == 0 or not is_inside_tree():
		return
	c.mesh = RenderingServer.mesh_create()
	RenderingServer.mesh_add_surface_from_arrays(c.mesh, RenderingServer.PRIMITIVE_TRIANGLES, arr)
	if material != null:
		RenderingServer.mesh_surface_set_material(c.mesh, 0, material.get_rid())
	c.instance = RenderingServer.instance_create2(c.mesh, get_world_3d().scenario)
	RenderingServer.instance_geometry_set_cast_shadows_setting(c.instance, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	RenderingServer.instance_geometry_set_visibility_range(c.instance, 0.0, view_distance, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
	_place(c)


## Mesh arrays (chunk-local) of the wet cells, or [] when there are none.
static func build_arrays(n: int, levels: PackedFloat32Array) -> Array:
	var cell: float = 64.0 / float(n - 1)
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var vid := PackedInt32Array()
	vid.resize(n * n)
	vid.fill(-1)
	for z: int in n - 1:
		for x: int in n - 1:
			var i00: int = z * n + x
			var i10: int = i00 + 1
			var i01: int = i00 + n
			var i11: int = i01 + 1
			if is_nan(levels[i00]) or is_nan(levels[i10]) or is_nan(levels[i01]) or is_nan(levels[i11]):
				continue
			for k: int in [i00, i10, i01, i11]:
				if vid[k] < 0:
					vid[k] = v.size()
					var p := Vector3(float(k % n) * cell, levels[k], float(k / n) * cell)
					v.append(p)
					nrm.append(Vector3.UP)
					uv.append(Vector2(p.x, p.z) / 64.0)
			# clockwise seen from above (Godot front faces)
			idx.append_array(PackedInt32Array([vid[i00], vid[i10], vid[i11], vid[i00], vid[i11], vid[i01]]))
	if idx.is_empty():
		return []
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	return arr


func drop_chunk(key: Vector2i) -> void:
	var c: WChunk = _chunks.get(key)
	if c == null:
		return
	if c.task >= 0:
		_orphans.append(c.task)   # waited once done; result dropped
		c.task = -1
	_free_rids(c.mesh, c.instance)
	_free_rids(c.old_mesh, c.old_instance)
	_chunks.erase(key)


func clear() -> void:
	for k: Vector2i in _chunks.keys():
		drop_chunk(k)


func set_origin(o: Vector3) -> void:
	origin = o
	for k: Vector2i in _chunks:
		_place(_chunks[k])


func _place(c: WChunk) -> void:
	var xf := Transform3D(Basis.IDENTITY, Vector3(c.key.x * 64.0, 0.0, c.key.y * 64.0) - origin)
	if c.instance.is_valid():
		RenderingServer.instance_set_transform(c.instance, xf)
	if c.old_instance.is_valid():
		RenderingServer.instance_set_transform(c.old_instance, xf)


## Water surface height (Godot local Y) at Godot-local (x, z): bilinear over
## the four samples of its cell, NaN where any of them has no water.
func level_at(local: Vector3) -> float:
	var wx: float = float(local.x) + origin.x
	var wz: float = float(local.z) + origin.z
	var key := Vector2i(floori(wx / 64.0), floori(wz / 64.0))
	var c: WChunk = _chunks.get(key)
	if c == null:
		return NAN
	var cell: float = 64.0 / float(c.n - 1)
	var fx: float = (wx - key.x * 64.0) / cell
	var fz: float = (wz - key.y * 64.0) / cell
	var x0: int = clampi(floori(fx), 0, c.n - 2)
	var z0: int = clampi(floori(fz), 0, c.n - 2)
	var tx: float = clampf(fx - x0, 0.0, 1.0)
	var tz: float = clampf(fz - z0, 0.0, 1.0)
	var a: float = c.levels[z0 * c.n + x0]
	var b: float = c.levels[z0 * c.n + x0 + 1]
	var d: float = c.levels[(z0 + 1) * c.n + x0]
	var e: float = c.levels[(z0 + 1) * c.n + x0 + 1]
	if is_nan(a) or is_nan(b) or is_nan(d) or is_nan(e):
		return NAN
	return lerpf(lerpf(a, b, tx), lerpf(d, e, tx), tz) - origin.y
