class_name VehicleTraffic
extends Node3D
## The core owns routes and parking. Only interpolate consecutive samples.
## Parked cars cost no process callback. All cars share three meshes, their
## automatic LODs and the six collision shapes with roadside parking.

const STEP: float = 0.2
const CAPACITY: int = 128

class Car:
	var kind: int
	var paint: Color
	var body: RID
	var source: Vector3
	var target: Vector3
	var from_yaw: float
	var yaw: float
	var travel: float
	var roll: float
	var speed: float
	var lights: int
	var phase: int
	var purpose: int
	var driver: int
	var building: int
	var slot: int = -1
	var pose: Transform3D
	var contact: Decal


var world: SimWorld
var cars: Dictionary[int, Car] = {}
var _groups: Dictionary[int, MultiMesh] = {}
var _moving: Array[Car] = []
var _elapsed: float = STEP
var _calendar: float = -INF
var _dirty: bool = false
var _car_chunks: Dictionary[Vector2i, bool] = {}
var _contact_texture: Texture2D
var _contacts: bool = false


func _ready() -> void:
	set_process(false)
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		settings.changed.connect(_apply_settings)
		_apply_settings()


func _apply_settings() -> void:
	var enabled: bool = not get_node("/root/Settings").get_value("ssao", true)
	if _contacts == enabled:
		return
	_contacts = enabled
	if not cars.is_empty():
		invalidate()


func _exit_tree() -> void:
	for car: Car in cars.values():
		_release(car)
	cars.clear()
	_moving.clear()


func _release_contact(car: Car) -> void:
	if car.contact != null:
		car.contact.visible = false
		car.contact.queue_free()
		car.contact = null


func _release(car: Car) -> void:
	_release_contact(car)
	if car.body.is_valid():
		PhysicsServer3D.free_rid(car.body)
		car.body = RID()
	car.slot = -1


func _group(kind: int) -> MultiMesh:
	if _groups.has(kind):
		return _groups[kind]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = world.furniture._mesh(kind)
	mm.instance_count = CAPACITY
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	# Samples are already interpolated here. Reassigning slots is instantaneous.
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.multimesh = mm
	add_child(node)
	_groups[kind] = mm
	return mm


func receive(calendar: float, rows: PackedByteArray) -> void:
	var dt: float = calendar - _calendar
	var seen: Dictionary[int, bool] = {}
	var blend: float = minf(1.0, _elapsed / STEP)
	_moving.clear()
	for i: int in range(0, rows.size(), SimProto.VEHICLE_BYTES):
		var id: int = rows.decode_u64(i)
		var kind: int = rows[i + 56]
		if not ParkedCar.is_car(kind) or seen.size() >= CAPACITY or seen.has(id):
			continue
		seen[id] = true
		var pos: Vector3 = world.world_to_local(rows.decode_double(i + 24), rows.decode_double(i + 32), rows.decode_double(i + 40))
		var yaw: float = rows.decode_float(i + 48)
		var speed: float = rows.decode_float(i + 52)
		var car: Car = cars.get(id)
		if car == null or kind != car.kind:
			if car != null:
				_release(car)
			car = Car.new()
			car.kind = kind
			car.paint = ParkedCar.paint(Vector2i(id & 0xffff, (id >> 16) & 0xffff), Vector3.ZERO)
			car.source = pos
			car.target = pos
			car.yaw = yaw
			car.from_yaw = yaw
			cars[id] = car
			_dirty = true
		elif world.chunk_of_local(car.target) != world.chunk_of_local(pos):
			_dirty = true
		elif car.phase == rows[i + 57] and (car.phase == 0 or car.phase == 2) and car.target == pos and car.yaw == yaw and car.driver == rows.decode_u64(i + 8) and car.purpose == rows[i + 58]:
			# A moving neighbour caused this batch. Don't refit parked cars.
			continue
		car.driver = rows.decode_u64(i + 8)
		car.building = rows.decode_u64(i + 16)
		car.phase = rows[i + 57]
		car.purpose = rows[i + 58]
		car.source = car.source.lerp(car.target, blend)
		car.from_yaw = lerp_angle(car.from_yaw, car.yaw, blend)
		car.roll = fposmod(car.roll + car.travel * blend, TAU)
		car.travel = 0.0
		# Never sweep across town on a time jump, load or fast forward.
		var gap: float = car.source.distance_to(pos)
		if car.phase == 0 or car.phase == 2 or dt <= 0.0 or dt > 1.2 or gap > 11.0 * dt + 0.75:
			car.source = pos
			car.from_yaw = yaw
			_dirty = true
		elif gap > 0.0001:
			car.travel = gap * signf(speed + car.speed) / ParkedCar.RADIUS[kind - ParkedCar.FIRST]
			_moving.append(car)
		var previous_lights: int = car.lights
		car.lights = 0
		if car.phase == 1 or car.phase == 3:
			car.lights = 1
			if absf(speed) + 0.08 < absf(car.speed) or absf(speed) < 0.05:
				car.lights |= 2
			if speed < -0.01:
				car.lights |= 4
		if previous_lights != car.lights and is_zero_approx(car.travel):
			_dirty = true
		car.speed = speed
		car.target = pos
		car.yaw = yaw
	for id: int in cars.keys():
		if not seen.has(id):
			_release(cars[id])
			cars.erase(id)
			_dirty = true
	_elapsed = 0.0
	_calendar = calendar
	set_process(_dirty or not _moving.is_empty())


func rebase(shift: Vector3) -> void:
	for car: Car in cars.values():
		car.source -= shift
		car.target -= shift
	if not cars.is_empty():
		_refresh()


# A change can affect a tyre over a boundary or a car still moving
# towards its target. A single interpolation spans less than 15 m.
func terrain_changed(key: Vector2i) -> void:
	if _dirty or _car_chunks.is_empty():
		return
	for z: int in range(key.y - 1, key.y + 2):
		for x: int in range(key.x - 1, key.x + 2):
			if _car_chunks.has(Vector2i(x, z)):
				invalidate()
				return


func invalidate() -> void:
	_dirty = true
	set_process(true)


func _process(delta: float) -> void:
	var start: int = FrameProbe.begin()
	_elapsed = minf(_elapsed + delta, STEP)
	if _dirty:
		_refresh()
	else:
		for car: Car in _moving:
			_place(car)
	if _elapsed >= STEP or _moving.is_empty():
		_elapsed = STEP
		_moving.clear()
		set_process(false)
	FrameProbe.end(&"traffic.proc", start)


func _refresh() -> void:
	_dirty = false
	_car_chunks.clear()
	var counts := Vector3i.ZERO
	var bounds: Array[AABB] = [AABB(), AABB(), AABB()]
	for car: Car in cars.values():
		var key: Vector2i = world.chunk_of_local(car.target)
		# Include hidden cars so loading their terrain restores them.
		_car_chunks[key] = true
		if not world.terrain.has_chunk(key.x, key.y):
			_release(car)
			continue
		var k: int = car.kind - ParkedCar.FIRST
		# The first load can have zero visible slots while terrain is
		# streaming. Maintain a conservative bound per occupied chunk,
		# valid until the next crossing, terrain update or origin shift.
		var corner := Vector3(key.x * 64.0 - world.origin.x, car.target.y - 12.0, key.y * 64.0 - world.origin.z)
		var area := AABB(corner - Vector3(16, 0, 16), Vector3(96, 26, 96))
		bounds[k] = area if counts[k] == 0 else bounds[k].merge(area)
		car.slot = counts[k]
		counts[k] += 1
		if not car.body.is_valid():
			car.body = PhysicsServer3D.body_create()
			PhysicsServer3D.body_set_mode(car.body, PhysicsServer3D.BODY_MODE_KINEMATIC)
			world.furniture._car_collision(car.body, car.kind, Transform3D.IDENTITY)
			PhysicsServer3D.body_set_collision_layer(car.body, world.furniture.collision_layer)
			PhysicsServer3D.body_set_collision_mask(car.body, 0)
			PhysicsServer3D.body_attach_object_instance_id(car.body, get_instance_id())
			PhysicsServer3D.body_set_space(car.body, get_world_3d().space)
		_place(car)
	for kind: int in _groups:
		var k: int = kind - ParkedCar.FIRST
		_groups[kind].custom_aabb = bounds[k]
		_groups[kind].visible_instance_count = counts[k]


# A shared, bilaterally symmetric occlusion texture for the undertray and
# the four tyres. Normalise to a 1.8 x 4.4 m car and scale with the body.
static func _contact_map() -> Image:
	var image := Image.create(64, 128, false, Image.FORMAT_RGBA8)
	for j: int in 64:
		var z: float = (63.5 - j) * 3.08 / 64.0
		for i: int in 32:
			var x: float = (31.5 - i) * 1.44 / 32.0
			var edge := Vector2(maxf(x - 0.53, 0.0), maxf(z - 1.62, 0.0))
			var shade: float = 0.78 * (1.0 - smoothstep(0.0, 0.90, edge.length()))
			var tyre := Vector2((x - 0.79) / 0.33, (z - 1.32) / 0.45)
			var rubber: float = 0.94 * (1.0 - smoothstep(0.1, 1.0, tyre.length()))
			var c := Color(0, 0, 0, maxf(shade, rubber))
			image.set_pixel(i, j, c)
			image.set_pixel(63 - i, j, c)
			image.set_pixel(i, 127 - j, c)
			image.set_pixel(63 - i, 127 - j, c)
	image.generate_mipmaps()
	return image


func _make_contact(k: int) -> Decal:
	if _contact_texture == null:
		_contact_texture = ImageTexture.create_from_image(_contact_map())
	var stamp := Decal.new()
	stamp.texture_albedo = _contact_texture
	stamp.cull_mask = 1
	stamp.size = Vector3(ParkedCar.WIDTH[k] * 1.60, 0.40, ParkedCar.LENGTH[k] * 1.40)
	stamp.normal_fade = 0.65
	stamp.distance_fade_enabled = true
	stamp.distance_fade_begin = 19.0
	stamp.distance_fade_length = 9.0
	stamp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(stamp)
	return stamp


func _place(car: Car) -> void:
	if car.slot < 0:
		return
	var u: float = _elapsed / STEP
	var p: Vector3 = car.source.lerp(car.target, u)
	var b := Basis(Vector3.UP, lerp_angle(car.from_yaw, car.yaw, u))
	# Cross-chunk contact at all four tyres, including edited terrain.
	var k: int = car.kind - ParkedCar.FIRST
	var track: float = ParkedCar.WIDTH[k] * 0.5 - 0.114
	var axle: float = ParkedCar.AXLE[k]
	var y: float = 0.0
	var dx: float = 0.0
	var dz: float = 0.0
	for i: int in 4:
		var x: float = track if i & 1 else -track
		var z: float = axle if i & 2 else -axle
		var pt: Vector3 = p + b * Vector3(x, 0, z)
		var h: float = world.terrain.height_at(pt.x, pt.z)
		if not is_finite(h):
			h = p.y
		y += h
		dx += h / x
		dz += h / z
	p.y = y * 0.25 + 0.025
	var normal := Vector3(-dx * 0.25, 1, -dz * 0.25).normalized()
	car.pose = Transform3D(b * Basis(Quaternion(Vector3.UP, normal)), p)
	if _contacts:
		if car.contact == null:
			car.contact = _make_contact(k)
		car.contact.transform = car.pose
	elif car.contact != null:
		_release_contact(car)
	var paint: Color = car.paint
	paint.a = 2.0 + roundf(paint.a * 255.0) + float(car.lights * 256) + fposmod(car.roll + car.travel * u, TAU) / TAU * 0.9998
	_group(car.kind).set_instance_custom_data(car.slot, paint)
	_groups[car.kind].set_instance_transform(car.slot, car.pose)
	PhysicsServer3D.body_set_state(car.body, PhysicsServer3D.BODY_STATE_TRANSFORM, car.pose)
