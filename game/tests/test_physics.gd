extends TestCase
## Physics sanity under Jolt.

var root3d: Node3D


func _world() -> void:
	root3d = Node3D.new()
	add(root3d)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(50, 1, 50)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.position = Vector3(0, -0.5, 0)
	root3d.add_child(floor_body)


func _box(size: Vector3, pos: Vector3, mass: float) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.mass = mass
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	b.add_child(cs)
	b.position = pos
	root3d.add_child(b)
	return b


func test_engine_is_jolt() -> void:
	check_eq(str(ProjectSettings.get_setting("physics/3d/physics_engine")), "Jolt Physics", "project uses Jolt")
	check(bool(ProjectSettings.get_setting("physics/common/physics_interpolation")), "physics interpolation on")


func test_box_at_rest_stays_at_rest() -> void:
	_world()
	var b := _box(Vector3(1, 1, 1), Vector3(0, 0.5, 0), 100.0)
	var p0: Vector3 = b.global_position
	await physics_frames(120)
	check(b.global_position.distance_to(p0) < 0.002, "resting box drift %.5f m" % b.global_position.distance_to(p0))
	check(b.linear_velocity.length() < 0.01, "resting box velocity")


func test_stack_stable_for_10_seconds() -> void:
	_world()
	var boxes: Array[RigidBody3D] = []
	for i: int in 6:
		boxes.append(_box(Vector3(0.6, 0.6, 0.6), Vector3(0, 0.3 + i * 0.6, 0), 108.0))
	var top0: Vector3 = boxes[5].global_position
	var hz: int = Engine.physics_ticks_per_second
	await physics_frames(10 * hz) # 10 s simulated
	var drift: float = Vector2(boxes[5].global_position.x - top0.x, boxes[5].global_position.z - top0.z).length()
	check(drift < 0.02, "top of 6-box stack drifted %.4f m in 10 s" % drift)
	check_near(boxes[5].global_position.y, top0.y, 0.02, "stack height kept")
	var awake: int = 0
	for b: RigidBody3D in boxes:
		if not b.sleeping:
			awake += 1
	check_eq(awake, 0, "stack goes to sleep")


func test_fast_small_body_does_not_tunnel_with_ccd() -> void:
	_world()
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 0.05) # 5 cm thin wall
	cs.shape = box
	wall.add_child(cs)
	wall.position = Vector3(0, 2, -5)
	root3d.add_child(wall)
	var bullet := RigidBody3D.new()
	bullet.mass = 0.01
	bullet.continuous_cd = true
	bullet.gravity_scale = 0.0
	var bcs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.02
	bcs.shape = sph
	bullet.add_child(bcs)
	bullet.position = Vector3(0, 2, 0)
	root3d.add_child(bullet)
	await physics_frames(1)
	bullet.linear_velocity = Vector3(0, 0, -400) # 400 m/s: 6.7 m per 60 Hz tick
	await physics_frames(30)
	check(bullet.global_position.z > -5.0, "CCD body stopped in front of the wall (z = %.3f)" % bullet.global_position.z)


func test_jolt_heightmap_collision_with_rigid_body() -> void:
	# A crate dropped on streamed terrain lands on the height field surface.
	var r := TerrainRenderer.new()
	add(r)
	var d: TerrainChunkData = LocalHeightfield.new(4).generate(0, 0, 0)
	r.submit_chunk(d)
	r.flush()
	root3d = Node3D.new()
	add(root3d)
	var b := _box(Vector3(0.5, 0.5, 0.5), Vector3(20, d.height_at_local(20, 20) + 3.0, 20), 60.0)
	await physics_frames(180)
	var ground: float = d.height_at_local(b.global_position.x, b.global_position.z)
	check(b.global_position.y > ground, "crate above terrain")
	check(b.global_position.y < ground + 0.8, "crate landed on terrain (y %.2f, ground %.2f)" % [b.global_position.y, ground])
