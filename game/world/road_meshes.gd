class_name RoadMeshes
extends Node3D
## MESH sections (road markings, kerbs, driveway slabs ...): one RS mesh per
## chunk with a surface per section, positioned chunk-local; collidable
## sections become one concave (trimesh) shape on a per-chunk static body.
## A ChunkData with any MESH section replaces all meshes of that chunk.

var collision_layer: int = 1
var origin: Vector3 = Vector3.ZERO
var view_distance: float = 900.0

class MChunk:
	var key: Vector2i
	var mesh: RID
	var instance: RID
	var body: RID
	var shapes: Array[RID] = []
	var triangles: int = 0

var _chunks: Dictionary = {}   # Vector2i -> MChunk
static var _vc_material: StandardMaterial3D


func _exit_tree() -> void:
	for k: Vector2i in _chunks.keys():
		_free(_chunks[k])
	_chunks.clear()


func chunk_count() -> int:
	return _chunks.size()


func set_chunk(key: Vector2i, meshes: Array[Dictionary]) -> void:
	drop_chunk(key)
	if meshes.is_empty():
		return
	var c := MChunk.new()
	c.key = key
	c.mesh = RenderingServer.mesh_create()
	var faces := PackedVector3Array()
	for m: Dictionary in meshes:
		var pos: PackedVector3Array = m["pos"]
		var idx: PackedInt32Array = m["idx"]
		if pos.is_empty() or idx.is_empty():
			continue
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = pos
		arr[Mesh.ARRAY_NORMAL] = m["nrm"]
		if m.has("uv"):
			arr[Mesh.ARRAY_TEX_UV] = m["uv"]
		if m.has("col"):
			arr[Mesh.ARRAY_COLOR] = m["col"]
		arr[Mesh.ARRAY_INDEX] = idx
		RenderingServer.mesh_add_surface_from_arrays(c.mesh, RenderingServer.PRIMITIVE_TRIANGLES, arr)
		var surf: int = RenderingServer.mesh_get_surface_count(c.mesh) - 1
		var mid: int = int(m["material"])
		if mid == MaterialLibrary.Mat.CONCRETE:
			mid = MaterialLibrary.PAVING
		var mat: Material = _vertex_color_material() if m.has("col") else MaterialLibrary.render_material(mid)
		RenderingServer.mesh_surface_set_material(c.mesh, surf, mat.get_rid())
		c.triangles += idx.size() / 3
		if int(m["flags"]) & SimProto.MESH_COLLIDABLE:
			for i: int in idx.size():
				faces.append(pos[idx[i]])
	if RenderingServer.mesh_get_surface_count(c.mesh) == 0:
		RenderingServer.free_rid(c.mesh)
		return
	c.instance = RenderingServer.instance_create2(c.mesh, get_world_3d().scenario)
	RenderingServer.instance_geometry_set_visibility_range(c.instance, 0.0, view_distance, 0.0, 40.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
	if not faces.is_empty():
		var shape: RID = PhysicsServer3D.concave_polygon_shape_create()
		PhysicsServer3D.shape_set_data(shape, {"faces": faces, "backface_collision": false})
		c.shapes.append(shape)
		c.body = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(c.body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_add_shape(c.body, shape)
		PhysicsServer3D.body_set_collision_layer(c.body, collision_layer)
		PhysicsServer3D.body_set_collision_mask(c.body, 0)
		PhysicsServer3D.body_attach_object_instance_id(c.body, get_instance_id())
		PhysicsServer3D.body_set_space(c.body, get_world_3d().space)
	_chunks[key] = c
	_place(c)


func drop_chunk(key: Vector2i) -> void:
	var c: MChunk = _chunks.get(key)
	if c != null:
		_free(c)
		_chunks.erase(key)


func set_origin(o: Vector3) -> void:
	origin = o
	for k: Vector2i in _chunks:
		_place(_chunks[k])


func _place(c: MChunk) -> void:
	var xf := Transform3D(Basis.IDENTITY, Vector3(c.key.x * 64.0, 0.0, c.key.y * 64.0) - origin)
	RenderingServer.instance_set_transform(c.instance, xf)
	if c.body.is_valid():
		PhysicsServer3D.body_set_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM, xf)


func _free(c: MChunk) -> void:
	if c.instance.is_valid():
		RenderingServer.free_rid(c.instance)
	if c.mesh.is_valid():
		RenderingServer.free_rid(c.mesh)
	if c.body.is_valid():
		PhysicsServer3D.free_rid(c.body)
	for s: RID in c.shapes:
		PhysicsServer3D.free_rid(s)
	c.shapes.clear()


static func _vertex_color_material() -> StandardMaterial3D:
	if _vc_material == null:
		_vc_material = StandardMaterial3D.new()
		_vc_material.vertex_color_use_as_albedo = true
		_vc_material.vertex_color_is_srgb = true
		_vc_material.roughness = 0.75
	return _vc_material
