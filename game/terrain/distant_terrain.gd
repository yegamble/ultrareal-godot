class_name DistantTerrain
extends MultiMeshInstance3D
## One coarse, visual-only tile per 64 m chunk, including the landscape
## beyond a bounded world's playable square. Overview samples line up with
## TERRAIN at every fourth LOD 2 sample (every other sample at LOD 3).
## The map's own overview stays independent, with its finer spacing.

signal height_range_changed(minimum: float)

const CHUNKS: int = 64
const CELL_M: float = 16.0
const SIDE_M: float = CHUNKS * TerrainChunkData.CHUNK_SIZE_M
const N: int = int(SIDE_M / CELL_M) + 1

var _terrain: TerrainRenderer
var _client: SimClient
var _material: ShaderMaterial
var _corner: Vector2i     # global chunk key of the first tile
var _requesting: bool = false
var _task: int = -1
var _coverage: Image
var _mask: ImageTexture
var _dirty: bool = false


func setup(client: SimClient, terrain: TerrainRenderer, horizon: ShaderMaterial) -> void:
	_client = client
	_terrain = terrain
	_material = horizon.duplicate()
	_material.set_shader_parameter("relief", true)
	_material.set_shader_parameter("tiles", CHUNKS)
	_material.set_shader_parameter("cell_m", CELL_M)
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_terrain.chunk_built.connect(_set_covered.bind(true))
	_terrain.chunk_dropped.connect(_set_covered.bind(false))
	rebase()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


## Refresh only on origin shifts. Keep the previous patch in world space
## until the replacement arrives, with at most one request in flight.
func rebase() -> void:
	var origin: Vector3 = _terrain.origin
	if multimesh != null:
		position = Vector3(_corner.x, 0.0, _corner.y) * TerrainChunkData.CHUNK_SIZE_M - origin
	if _requesting or not _client.is_ready():
		return
	_requesting = true
	var x0: float = origin.x - SIDE_M * 0.5
	var z0: float = origin.z - SIDE_M * 0.5
	var req: int = _client.next_req()
	_client.send_frame(SimProto.encode_get_overview(req, x0, z0, SIDE_M, N))
	# First-use shader compilation can stall the main thread past a timeout
	# before the client gets to poll. Keep waiting for the same overview.
	var reply: Dictionary = {}
	for attempt: int in 3:
		reply = await _client.wait_reply(req, 60000)
		if not is_inside_tree() or not is_instance_valid(_client) or not _client.is_ready():
			_requesting = false
			return
		if not reply.is_empty():
			break
	var prepared: Dictionary = {}
	# Failed or incomplete replies leave the plane / previous patch intact.
	if reply.get("ok", false) and not reply.has("decode_error") and reply.get("n") == N \
			and reply.get("cell_m") == CELL_M and reply.get("x0") == x0 and reply.get("z0") == z0:
		_task = ThreadGuard.task(DistantTerrain._prepare.bind(reply["heights"], multimesh == null, prepared), "distant terrain")
		while not WorkerThreadPool.is_task_completed(_task):
			await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	_requesting = false
	if not is_inside_tree() or not _client.is_ready():
		return
	if origin != _terrain.origin:
		rebase()
	elif not prepared.is_empty():
		_corner = Vector2i(roundi(x0 / TerrainChunkData.CHUNK_SIZE_M), roundi(z0 / TerrainChunkData.CHUNK_SIZE_M))
		position = Vector3(-SIDE_M * 0.5, 0.0, -SIDE_M * 0.5)
		_install(reply, prepared)


## Keep the full-grid scan and the instance buffer build off the main thread.
static func _prepare(heights: PackedFloat32Array, first: bool, out: Dictionary) -> void:
	var low: float = INF
	var high: float = -INF
	for h: float in heights:
		low = minf(low, h)
		high = maxf(high, h)
	out["bounds"] = Vector2(low, high)
	if not first:
		return
	var buffer := PackedFloat32Array()
	buffer.resize(CHUNKS * CHUNKS * 12)
	for z: int in CHUNKS:
		for x: int in CHUNKS:
			var i: int = (z * CHUNKS + x) * 12
			buffer[i] = 1.0
			buffer[i + 5] = 1.0
			buffer[i + 10] = 1.0
			buffer[i + 3] = (x + 0.5) * TerrainChunkData.CHUNK_SIZE_M
			buffer[i + 11] = (z + 0.5) * TerrainChunkData.CHUNK_SIZE_M
	out["buffer"] = buffer


func _install(reply: Dictionary, prepared: Dictionary) -> void:
	# Direct upload of the row-major grids, no mesh rebuild on travel.
	var heights: PackedFloat32Array = reply["heights"]
	var image := Image.create_from_data(N, N, false, Image.FORMAT_RF, heights.to_byte_array())
	var flags := Image.create_from_data(N, N, false, Image.FORMAT_R8, reply["flags"])
	_material.set_shader_parameter("heights", ImageTexture.create_from_image(image))
	_material.set_shader_parameter("flags", ImageTexture.create_from_image(flags))
	if multimesh == null:
		var tile := PlaneMesh.new()
		tile.size = Vector2.ONE * TerrainChunkData.CHUNK_SIZE_M
		tile.subdivide_width = int(TerrainChunkData.CHUNK_SIZE_M / CELL_M) - 1
		tile.subdivide_depth = tile.subdivide_width
		multimesh = MultiMesh.new()
		multimesh.mesh = tile
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.instance_count = CHUNKS * CHUNKS
		multimesh.buffer = prepared["buffer"]
	_coverage = Image.create(CHUNKS, CHUNKS, false, Image.FORMAT_R8)
	for key: Vector2i in _terrain.loaded_keys():
		_set_covered(key, true)
	_mask = ImageTexture.create_from_image(_coverage)
	_material.set_shader_parameter("coverage", _mask)
	_dirty = false
	var bounds: Vector2 = prepared["bounds"]
	multimesh.custom_aabb = AABB(Vector3(0, bounds.x - 4.0, 0), Vector3(SIDE_M, bounds.y - bounds.x + 4.0, SIDE_M))
	height_range_changed.emit(bounds.x)


## Hide the coarse tile only after the real mesh is committed, including
## edits. Update a 4 KiB mask, never read back the MultiMesh buffer.
func _set_covered(key: Vector2i, covered: bool) -> void:
	var p: Vector2i = key - _corner
	if _coverage != null and p.x >= 0 and p.x < CHUNKS and p.y >= 0 and p.y < CHUNKS:
		_coverage.set_pixelv(p, Color.WHITE if covered else Color.BLACK)
		_dirty = true


func _process(_delta: float) -> void:
	if _dirty:
		_mask.update(_coverage)
		_dirty = false


func set_floor_height(h: float) -> void:
	_material.set_shader_parameter("floor_y", h)


func set_land_color(c: Color, mottle: float) -> void:
	_material.set_shader_parameter("land_color", Vector3(c.r, c.g, c.b))
	_material.set_shader_parameter("mottle", mottle)
