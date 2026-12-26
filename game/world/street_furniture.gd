class_name StreetFurniture
extends Node3D
## POINTS sections: streetlights, utility poles, hydrants, mailboxes, signs and parked cars.
## One MultiMesh per (chunk, kind), one static body per chunk with shared
## collision shapes. Streetlight heads glow when it is dark (shader reads the
## `ur_daylight` global) and a small pool of real SpotLights is moved to the
## nearest lamps at night ([member light_pool_size]); no node per item.

const KIND_STREETLIGHT: int = 0
const KIND_UTILITY_POLE: int = 1
const KIND_HYDRANT: int = 2
const KIND_MAILBOX: int = 3
const KIND_SIGN: int = 4
const LAMP_HEIGHT: float = 6.0
const ARM_LENGTH: float = 1.4
## Daylight (0..1) below which streetlights are on.
const LIGHTS_ON_BELOW: float = 0.22

var env: EnvSystem
var origin: Vector3 = Vector3.ZERO
var collision_layer: int = 1
var light_pool_size: int = 12
var light_radius: float = 150.0
var view_distance: float = 700.0

class PChunk:
	var key: Vector2i
	var kinds: PackedInt32Array
	var pos: PackedVector3Array   # chunk-local
	var yaw: PackedFloat32Array
	var has_cars: bool = false
	var ground: TerrainChunkData
	var rids: Array[RID] = []     # instances (even) + multimeshes (odd)
	var body: RID

var _chunks: Dictionary = {}
var _meshes: Dictionary = {}       # kind -> ArrayMesh
var _shapes: Dictionary = {}   # kind -> RID
var _lights: Array[SpotLight3D] = []
var _lamp_material: ShaderMaterial
var _t_lights: float = 0.0
var lights_on: bool = false


func _ready() -> void:
	for i: int in light_pool_size:
		var l := SpotLight3D.new()
		l.spot_range = 16.0
		l.spot_angle = 62.0
		l.spot_attenuation = 0.9
		l.light_energy = 6.0
		l.light_color = Color(1.0, 0.82, 0.6)
		l.shadow_enabled = false
		l.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		l.visible = false
		add_child(l)
		_lights.append(l)


func _exit_tree() -> void:
	for k: Vector2i in _chunks.keys():
		_free(_chunks[k])
	_chunks.clear()
	for k: int in _shapes:
		PhysicsServer3D.free_rid(_shapes[k])
	_shapes.clear()


func chunk_count() -> int:
	return _chunks.size()


func item_count() -> int:
	var n: int = 0
	for k: Vector2i in _chunks:
		n += (_chunks[k] as PChunk).kinds.size()
	return n


func set_chunk(key: Vector2i, kinds: PackedInt32Array, pos: PackedVector3Array, yaw: PackedFloat32Array, ground: TerrainChunkData = null) -> void:
	drop_chunk(key)
	if kinds.is_empty():
		return
	var c := PChunk.new()
	c.key = key
	c.kinds = kinds
	c.pos = pos
	c.yaw = yaw
	var by_kind: Dictionary = {}
	for i: int in kinds.size():
		var k: int = kinds[i]
		if not by_kind.has(k):
			by_kind[k] = PackedInt32Array()
		var a: PackedInt32Array = by_kind[k]
		a.append(i)
		by_kind[k] = a
	var scenario: RID = get_world_3d().scenario
	c.body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(c.body, PhysicsServer3D.BODY_MODE_STATIC)
	for k: int in by_kind:
		var idx: PackedInt32Array = by_kind[k]
		var buf := PackedFloat32Array()
		var car: bool = ParkedCar.is_car(k)
		if car:
			c.has_cars = true
			c.ground = ground
		var stride: int = 16 if car else 12
		buf.resize(idx.size() * stride)
		var o: int = 0
		for i: int in idx:
			var b := Basis(Vector3.UP, yaw[i])
			var p: Vector3 = pos[i]
			if car:
				var xf: Transform3D = ParkedCar.placement(k, p, yaw[i], ground)
				var paint: Color = ParkedCar.paint(key, p)
				buf[o+12] = paint.r
				buf[o+13] = paint.g
				buf[o+14] = paint.b
				buf[o+15] = paint.a
				p = xf.origin
				b = xf.basis
				_car_collision(c.body, k, xf)
			else:
				var center: Vector3 = p + Vector3.UP * _height(k) * 0.5
				PhysicsServer3D.body_add_shape(c.body, _cyl_shape(k), Transform3D(Basis.IDENTITY, center))
			buf[o] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = p.x
			buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = p.y
			buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = p.z
			o += stride
		var mm: RID = RenderingServer.multimesh_create()
		RenderingServer.multimesh_set_mesh(mm, _mesh(k).get_rid())
		RenderingServer.multimesh_allocate_data(mm, idx.size(), RenderingServer.MULTIMESH_TRANSFORM_3D, false, car)
		RenderingServer.multimesh_set_buffer(mm, buf)
		var inst: RID = RenderingServer.instance_create2(mm, scenario)
		RenderingServer.instance_geometry_set_visibility_range(inst, 0.0, view_distance if k <= KIND_UTILITY_POLE or car else view_distance * 0.3, 0.0, 20.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
		c.rids.append(inst)
		c.rids.append(mm)
	PhysicsServer3D.body_set_collision_layer(c.body, collision_layer)
	PhysicsServer3D.body_set_collision_mask(c.body, 0)
	PhysicsServer3D.body_attach_object_instance_id(c.body, get_instance_id())
	PhysicsServer3D.body_set_space(c.body, get_world_3d().space)
	_chunks[key] = c
	_place(c)


## Terrain edits and terrain LOD changes need not include a new POINTS
## section. Match the new collision surface once its mesh is installed.
func refresh_terrain(key: Vector2i, ground: TerrainChunkData) -> void:
	var c: PChunk = _chunks.get(key)
	if c != null and c.has_cars and c.ground != ground:
		set_chunk(key, c.kinds, c.pos, c.yaw, ground)


func drop_chunk(key: Vector2i) -> void:
	var c: PChunk = _chunks.get(key)
	if c != null:
		_free(c)
		_chunks.erase(key)


func set_origin(o: Vector3) -> void:
	origin = o
	for k: Vector2i in _chunks:
		_place(_chunks[k])
	_t_lights = 1.0


func _place(c: PChunk) -> void:
	var xf := Transform3D(Basis.IDENTITY, Vector3(c.key.x * 64.0, 0.0, c.key.y * 64.0) - origin)
	for i: int in range(0, c.rids.size(), 2):
		RenderingServer.instance_set_transform(c.rids[i], xf)
	if c.body.is_valid():
		PhysicsServer3D.body_set_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM, xf)


func _free(c: PChunk) -> void:
	for r: RID in c.rids:
		RenderingServer.free_rid(r)
	c.rids.clear()
	if c.body.is_valid():
		PhysicsServer3D.free_rid(c.body)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"street_furniture.proc", t0)


func _process_body(delta: float) -> void:
	_t_lights += delta
	if _t_lights < 0.5:
		return
	_t_lights = 0.0
	update_lights()


## Moves the light pool to the nearest streetlights when it is dark.
func update_lights() -> void:
	var daylight: float = float(env.last_globals.get(&"ur_daylight", 1.0)) if env != null else 1.0
	lights_on = daylight < LIGHTS_ON_BELOW
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var used: int = 0
	if lights_on and cam != null:
		var cp: Vector3 = cam.global_position
		var cand: Array = []
		for k: Vector2i in _chunks:
			var c: PChunk = _chunks[k]
			var base := Vector3(k.x * 64.0, 0.0, k.y * 64.0) - origin
			for i: int in c.kinds.size():
				if c.kinds[i] != KIND_STREETLIGHT:
					continue
				var head: Vector3 = base + c.pos[i] + Basis(Vector3.UP, c.yaw[i]) * Vector3(0.0, LAMP_HEIGHT - 0.2, ARM_LENGTH)
				var d: float = head.distance_squared_to(cp)
				if d < light_radius * light_radius:
					cand.append([d, head])
		cand.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		for e: Array in cand:
			if used >= _lights.size():
				break
			_lights[used].position = e[1]
			_lights[used].visible = true
			used += 1
	for i: int in range(used, _lights.size()):
		_lights[i].visible = false


func active_lights() -> int:
	var n: int = 0
	for l: SpotLight3D in _lights:
		if l.visible:
			n += 1
	return n


static func _height(kind: int) -> float:
	match kind:
		KIND_STREETLIGHT: return LAMP_HEIGHT
		KIND_UTILITY_POLE: return 9.0
		KIND_HYDRANT: return 0.75
		KIND_MAILBOX: return 1.2
		KIND_SIGN: return 2.6
	return 1.0


func _cyl_shape(kind: int) -> RID:
	if _shapes.has(kind):
		return _shapes[kind]
	var r: float = {KIND_STREETLIGHT: 0.09, KIND_UTILITY_POLE: 0.15, KIND_HYDRANT: 0.14, KIND_MAILBOX: 0.15, KIND_SIGN: 0.05}.get(kind, 0.1)
	var s: RID = PhysicsServer3D.cylinder_shape_create()
	PhysicsServer3D.shape_set_data(s, {"radius": r, "height": _height(kind)})
	_shapes[kind] = s
	return s


func _car_collision(body: RID, kind: int, xf: Transform3D) -> void:
	var i: int = kind - ParkedCar.FIRST
	var height: float = ParkedCar.HEIGHT[i]
	var width: float = ParkedCar.WIDTH[i]
	var length: float = ParkedCar.LENGTH[i]
	var belt: float = 1.0 if i == 2 else 0.88
	for cabin: bool in [false, true]:
		var key: int = -kind if cabin else kind
		if not _shapes.has(key):
			var box: RID = PhysicsServer3D.box_shape_create()
			var size := Vector3(width, belt - 0.08, length)
			if cabin:
				size = Vector3(width * 0.84, height - belt, length * (0.46 if i == 0 else 0.58))
			PhysicsServer3D.shape_set_data(box, size * 0.5)
			_shapes[key] = box
		var offset := Vector3(0, (height + belt) * 0.5, -0.35) if cabin else Vector3.UP * (belt + 0.08) * 0.5
		PhysicsServer3D.body_add_shape(body, _shapes[key], xf.translated_local(offset))


func _mesh(kind: int) -> ArrayMesh:
	if _meshes.has(kind):
		return _meshes[kind]
	if ParkedCar.is_car(kind):
		_meshes[kind] = ParkedCar.new().build(kind)
		return _meshes[kind]
	var m := ArrayMesh.new()
	var metal: Material = MaterialLibrary.building_material(MaterialLibrary.Mat.STEEL)
	match kind:
		KIND_STREETLIGHT:
			_add(m, _cyl(0.09, 0.07, LAMP_HEIGHT, Vector3.ZERO), metal)
			_add(m, _box(Vector3(0.08, 0.08, ARM_LENGTH), Vector3(0.0, LAMP_HEIGHT - 0.05, ARM_LENGTH * 0.5)), metal)
			_add(m, _box(Vector3(0.32, 0.12, 0.55), Vector3(0.0, LAMP_HEIGHT - 0.12, ARM_LENGTH)), _lamp())
		KIND_UTILITY_POLE:
			var wood: Material = MaterialLibrary.building_material(MaterialLibrary.Mat.TIMBER)
			_add(m, _cyl(0.15, 0.12, 9.0, Vector3.ZERO), wood)
			_add(m, _box(Vector3(2.2, 0.12, 0.12), Vector3(0.0, 8.4, 0.0)), wood)
		KIND_HYDRANT:
			var red := StandardMaterial3D.new()
			red.albedo_color = Color(0.62, 0.08, 0.05)
			red.roughness = 0.5
			_add(m, _cyl(0.12, 0.12, 0.6, Vector3.ZERO), red)
			_add(m, _cyl(0.09, 0.05, 0.15, Vector3(0.0, 0.6, 0.0)), red)
		KIND_MAILBOX:
			_add(m, _box(Vector3(0.08, 1.0, 0.08), Vector3(0.0, 0.5, 0.0)), MaterialLibrary.building_material(MaterialLibrary.Mat.TIMBER))
			_add(m, _box(Vector3(0.25, 0.25, 0.5), Vector3(0.0, 1.1, 0.0)), metal)
		KIND_SIGN:
			_add(m, _cyl(0.035, 0.035, 2.6, Vector3.ZERO), metal)
			var plate := StandardMaterial3D.new()
			plate.albedo_color = Color(0.1, 0.38, 0.18)
			plate.roughness = 0.4
			_add(m, _box(Vector3(0.7, 0.18, 0.02), Vector3(0.0, 2.45, 0.0)), plate)
		_:
			_add(m, _box(Vector3(0.3, 1.0, 0.3), Vector3(0.0, 0.5, 0.0)), metal)
	_meshes[kind] = m
	return m


static func _add(m: ArrayMesh, arrays: Array, mat: Material) -> void:
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(m.get_surface_count() - 1, mat)


static func _box(size: Vector3, center: Vector3) -> Array:
	var bm := BoxMesh.new()
	bm.size = size
	var a: Array = bm.get_mesh_arrays()
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	for i: int in v.size():
		v[i] += center
	a[Mesh.ARRAY_VERTEX] = v
	return a


static func _cyl(r_bottom: float, r_top: float, h: float, base: Vector3) -> Array:
	var cm := CylinderMesh.new()
	cm.bottom_radius = r_bottom
	cm.top_radius = r_top
	cm.height = h
	cm.radial_segments = 10
	cm.rings = 1
	var a: Array = cm.get_mesh_arrays()
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	for i: int in v.size():
		v[i] += base + Vector3(0.0, h * 0.5, 0.0)
	a[Mesh.ARRAY_VERTEX] = v
	return a


func _lamp() -> ShaderMaterial:
	if _lamp_material == null:
		var sh := Shader.new()
		sh.code = """shader_type spatial;
global uniform float ur_daylight;
void fragment() {
	float on = 1.0 - smoothstep(0.12, 0.3, ur_daylight);
	ALBEDO = vec3(0.85, 0.83, 0.78);
	ROUGHNESS = 0.3;
	EMISSION = vec3(1.0, 0.78, 0.5) * 14.0 * on;
}
"""
		_lamp_material = ShaderMaterial.new()
		_lamp_material.shader = sh
	return _lamp_material
