class_name TerrainRenderer
extends Node3D
## Streams terrain chunks into the RenderingServer and PhysicsServer3D.
##
## Feed it [TerrainChunkData] (decoded TERRAIN sections) with
## [method submit_chunk]; remove with [method drop_chunk]. Mesh arrays are
## built on WorkerThreadPool threads; RS/physics objects are created on the
## main thread within [member budget_ms] per frame. No nodes per chunk: every
## chunk is an RS instance (+ optional water instance) and, for detailed LODs,
## a static PhysicsServer3D body with a HeightMapShape3D.
##
## Floating origin: chunk transforms are relative to [member origin]; call
## [method set_origin] to rebase. Shaders get the offset via the `ur_origin` global.

signal chunk_built(key: Vector2i)
signal chunk_dropped(key: Vector2i)

## Terrain material (terrain.gdshader) and optional per-chunk water material.
var material: Material
var water_material: Material
## Main-thread time budget (ms) for committing built chunks each frame.
var budget_ms: float = 3.0
## Chunks with lod <= this get collision.
var collision_max_lod: int = 1
var max_concurrent_builds: int = 4
## Collision layer bits for terrain bodies.
var collision_layer: int = 1
## Focus point (local space) used to prioritise the build queue.
var focus: Vector3 = Vector3.ZERO
var origin: Vector3 = Vector3.ZERO
var cast_shadows: bool = true

class Chunk:
	var data: TerrainChunkData
	var mesh: RID
	var instance: RID
	var body: RID
	var shape: Shape3D
	var water_mesh: RID
	var water_instance: RID

var _chunks: Dictionary = {}       # Vector2i -> Chunk
var _pending: Dictionary = {}      # Vector2i -> TerrainChunkData (latest wins)
var _building: Dictionary = {}     # Vector2i -> {"task": int, "data": TerrainChunkData, "out": Dictionary}
var _water_quad: Array = []
var stats_built: int = 0
var stats_last_commit_ms: float = 0.0


func _exit_tree() -> void:
	for key: Vector2i in _building.keys():
		WorkerThreadPool.wait_for_task_completion(int(_building[key]["task"]))
	_building.clear()
	for key: Vector2i in _chunks.keys():
		_free_chunk(_chunks[key])
	_chunks.clear()


# --- API -------------------------------------------------------------------------

func submit_chunk(data: TerrainChunkData) -> void:
	_pending[data.key()] = data


func drop_chunk(cx: int, cz: int) -> void:
	var key := Vector2i(cx, cz)
	_pending.erase(key)
	if _chunks.has(key):
		_free_chunk(_chunks[key])
		_chunks.erase(key)
		chunk_dropped.emit(key)


func has_chunk(cx: int, cz: int) -> bool:
	return _chunks.has(Vector2i(cx, cz))


func get_chunk_data(cx: int, cz: int) -> TerrainChunkData:
	var c: Chunk = _chunks.get(Vector2i(cx, cz))
	return c.data if c != null else null


func loaded_keys() -> Array:
	return _chunks.keys()


func pending_count() -> int:
	return _pending.size() + _building.size()


## Height at a local-space (x, z) position, NAN if the chunk is not loaded.
func height_at(x: float, z: float) -> float:
	var wx: float = x + origin.x
	var wz: float = z + origin.z
	var cx: int = floori(wx / TerrainChunkData.CHUNK_SIZE_M)
	var cz: int = floori(wz / TerrainChunkData.CHUNK_SIZE_M)
	var c: Chunk = _chunks.get(Vector2i(cx, cz))
	if c == null:
		return NAN
	return c.data.height_at_local(wx - cx * TerrainChunkData.CHUNK_SIZE_M, wz - cz * TerrainChunkData.CHUNK_SIZE_M)


func set_origin(new_origin: Vector3) -> void:
	origin = new_origin
	RenderingServer.global_shader_parameter_set(&"ur_origin", Vector3(fposmod(origin.x, 4096.0), origin.y, fposmod(origin.z, 4096.0)))
	for key: Vector2i in _chunks:
		_place(_chunks[key])


# --- frame work --------------------------------------------------------------------

func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"terrain_renderer.proc", t0)


func _process_body(_delta: float) -> void:
	pump(budget_ms)


## Starts builds and commits finished ones within [param ms]. Returns commits done.
func pump(ms: float) -> int:
	var t0: int = Time.get_ticks_usec()
	_start_builds()
	var done: int = 0
	for key: Vector2i in _building.keys():
		var job: Dictionary = _building[key]
		if not WorkerThreadPool.is_task_completed(int(job["task"])):
			continue
		_finish(key)
		done += 1
		if float(Time.get_ticks_usec() - t0) * 0.001 > ms:
			break
	stats_last_commit_ms = float(Time.get_ticks_usec() - t0) * 0.001
	return done


## Synchronously builds everything pending (tests, loading screens).
func flush() -> void:
	while not _pending.is_empty() or not _building.is_empty():
		_start_builds()
		for key: Vector2i in _building.keys():
			_finish(key)


## Waits for (normally: collects) a finished build and commits it. Each task id
## is waited exactly once (WorkerThreadPool forgets ids after the wait).
func _finish(key: Vector2i) -> void:
	var job: Dictionary = _building[key]
	WorkerThreadPool.wait_for_task_completion(int(job["task"]))
	_building.erase(key)
	_commit(job["data"], job["out"])


func _start_builds() -> void:
	if _pending.is_empty():
		return
	var free_slots: int = max_concurrent_builds - _building.size()
	if free_slots <= 0:
		return
	var keys: Array = _pending.keys()
	var fx: float = (focus.x + origin.x) / TerrainChunkData.CHUNK_SIZE_M
	var fz: float = (focus.z + origin.z) / TerrainChunkData.CHUNK_SIZE_M
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a.x + 0.5 - fx, a.y + 0.5 - fz).length_squared() < Vector2(b.x + 0.5 - fx, b.y + 0.5 - fz).length_squared())
	for key: Vector2i in keys:
		if free_slots <= 0:
			break
		if _building.has(key):
			continue # wait for the running build; the newer data stays pending
		var data: TerrainChunkData = _pending[key]
		_pending.erase(key)
		var out: Dictionary = {}
		var task: int = ThreadGuard.task(TerrainRenderer._build_task.bind(data, out), "terrain chunk")
		_building[key] = {"task": task, "data": data, "out": out}
		free_slots -= 1


static func _build_task(data: TerrainChunkData, out: Dictionary) -> void:
	var r: Dictionary = TerrainMeshBuilder.build_arrays(data)
	out["arrays"] = r["arrays"]
	out["aabb"] = r["aabb"]
	out["format"] = r["format"]


func _commit(data: TerrainChunkData, built: Dictionary) -> void:
	if not ThreadGuard.main("TerrainRenderer._commit"):
		return
	var key: Vector2i = data.key()
	var old: Chunk = _chunks.get(key)
	var c := Chunk.new()
	c.data = data
	c.mesh = RenderingServer.mesh_create()
	RenderingServer.mesh_add_surface_from_arrays(c.mesh, RenderingServer.PRIMITIVE_TRIANGLES, built["arrays"], [], {}, int(built["format"]))
	if material != null:
		RenderingServer.mesh_surface_set_material(c.mesh, 0, material.get_rid())
	RenderingServer.mesh_set_custom_aabb(c.mesh, built["aabb"])
	c.instance = RenderingServer.instance_create2(c.mesh, get_world_3d().scenario)
	RenderingServer.instance_geometry_set_cast_shadows_setting(c.instance, RenderingServer.SHADOW_CASTING_SETTING_ON if cast_shadows else RenderingServer.SHADOW_CASTING_SETTING_OFF)
	if data.lod <= collision_max_lod:
		var col: Dictionary = TerrainMeshBuilder.build_collision(data)
		c.shape = col["shape"]
		c.body = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(c.body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_add_shape(c.body, c.shape.get_rid(), col["transform"])
		PhysicsServer3D.body_set_collision_layer(c.body, collision_layer)
		PhysicsServer3D.body_set_collision_mask(c.body, 0)
		PhysicsServer3D.body_attach_object_instance_id(c.body, get_instance_id())
		PhysicsServer3D.body_set_space(c.body, get_world_3d().space)
	if not is_nan(data.water_level) and water_material != null:
		c.water_mesh = RenderingServer.mesh_create()
		RenderingServer.mesh_add_surface_from_arrays(c.water_mesh, RenderingServer.PRIMITIVE_TRIANGLES, _water_arrays())
		RenderingServer.mesh_surface_set_material(c.water_mesh, 0, water_material.get_rid())
		c.water_instance = RenderingServer.instance_create2(c.water_mesh, get_world_3d().scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(c.water_instance, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	_chunks[key] = c
	_place(c)
	if old != null:
		_free_chunk(old)
	stats_built += 1
	chunk_built.emit(key)


func _place(c: Chunk) -> void:
	var size: float = TerrainChunkData.CHUNK_SIZE_M
	var pos := Vector3(c.data.cx * size, 0.0, c.data.cz * size) - origin
	var xf := Transform3D(Basis.IDENTITY, pos)
	RenderingServer.instance_set_transform(c.instance, xf)
	if c.body.is_valid():
		PhysicsServer3D.body_set_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	if c.water_instance.is_valid():
		RenderingServer.instance_set_transform(c.water_instance, Transform3D(Basis.IDENTITY, pos + Vector3(0.0, c.data.water_level, 0.0)))


func _free_chunk(c: Chunk) -> void:
	if c.instance.is_valid():
		RenderingServer.free_rid(c.instance)
	if c.mesh.is_valid():
		RenderingServer.free_rid(c.mesh)
	if c.water_instance.is_valid():
		RenderingServer.free_rid(c.water_instance)
	if c.water_mesh.is_valid():
		RenderingServer.free_rid(c.water_mesh)
	if c.body.is_valid():
		PhysicsServer3D.free_rid(c.body)
	c.shape = null


## A 64 m water quad subdivided so vertex waves have something to move.
func _water_arrays() -> Array:
	if _water_quad.is_empty():
		var pm := PlaneMesh.new()
		pm.size = Vector2(TerrainChunkData.CHUNK_SIZE_M, TerrainChunkData.CHUNK_SIZE_M)
		pm.center_offset = Vector3(TerrainChunkData.CHUNK_SIZE_M * 0.5, 0.0, TerrainChunkData.CHUNK_SIZE_M * 0.5)
		pm.subdivide_width = 31
		pm.subdivide_depth = 31
		_water_quad = pm.get_mesh_arrays()
	return _water_quad


## Collision body RID of a chunk (tests / tools).
func get_body(cx: int, cz: int) -> RID:
	var c: Chunk = _chunks.get(Vector2i(cx, cz))
	return c.body if c != null else RID()
