extends TestCase
## Player rig: walking, jumping, step-up, crouch, camera modes, swimming hook.

class WaterWorld:
	extends WorldInteraction
	var level: float = NAN
	func water_height_at(_p: Vector3) -> float: return level


var root3d: Node3D
var player: PlayerController


func _setup(spawn: Vector3 = Vector3(0, 0.05, 0)) -> void:
	InputSetup.register()
	root3d = Node3D.new()
	add(root3d)
	_static_box(Vector3(60, 1, 60), Vector3(0, -0.5, 0))
	player = PlayerController.new()
	root3d.add_child(player)
	player.teleport(spawn, 0.0)
	await physics_frames(10)


func _static_box(size: Vector3, pos: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	b.add_child(cs)
	b.position = pos
	root3d.add_child(b)
	return b


func _release_all() -> void:
	for a: String in ["move_forward", "move_back", "move_left", "move_right", "jump", "sprint", "crouch", "fly_up", "fly_down"]:
		Input.action_release(a)


func test_walk_and_run_speeds() -> void:
	await _setup()
	check(player.is_on_floor(), "standing on the floor")
	var z0: float = player.global_position.z
	Input.action_press("move_forward")
	await physics_frames(60)
	var walked: float = z0 - player.global_position.z
	check(walked > 1.0 and walked < 2.2, "walks ~1.6 m/s forward (-Z) (%.2f m in 1 s)" % walked)
	Input.action_press("sprint")
	var z1: float = player.global_position.z
	await physics_frames(60)
	var ran: float = z1 - player.global_position.z
	check(ran > 4.0 and ran < 6.0, "runs ~5.5 m/s (%.2f m in 1 s)" % ran)
	_release_all()


func test_jump() -> void:
	await _setup()
	var y0: float = player.global_position.y
	Input.action_press("jump")
	await physics_frames(2)
	Input.action_release("jump")
	var peak: float = y0
	for i: int in 60:
		await tree.physics_frame
		peak = maxf(peak, player.global_position.y)
	check_near(peak - y0, 3.6 * 3.6 / (2.0 * 9.80665), 0.12, "jump apex height from v^2/2g")
	check(player.is_on_floor(), "lands again")
	_release_all()


func test_step_up_and_blocked_by_wall() -> void:
	await _setup()
	_static_box(Vector3(4, 0.25, 4), Vector3(0, 0.125, -3.0)) # 25 cm step
	_static_box(Vector3(4, 1.2, 0.5), Vector3(0, 0.6, 4.0))   # 1.2 m wall behind
	Input.action_press("move_forward")
	await physics_frames(150)
	_release_all()
	check(player.global_position.y > 0.2, "climbed the 25 cm step (y %.2f)" % player.global_position.y)
	await _setup()
	_static_box(Vector3(4, 1.2, 0.5), Vector3(0, 0.6, -2.0))
	Input.action_press("move_forward")
	await physics_frames(120)
	_release_all()
	check(player.global_position.z > -2.0 + 0.2, "a 1.2 m wall blocks walking (z %.2f)" % player.global_position.z)
	check(player.global_position.y < 0.3, "and is not climbed")


func test_crouch_lowers_capsule_and_eye() -> void:
	await _setup()
	var eye0: float = player.eye_position().y
	Input.action_press("crouch")
	await physics_frames(5)
	check(player.crouching, "crouching")
	check(player.eye_position().y < eye0 - 0.4, "eye lowered")
	Input.action_release("crouch")
	await physics_frames(5)
	check(not player.crouching, "stands up with headroom")
	_release_all()


func test_camera_modes() -> void:
	await _setup()
	var modes: Array[int] = []
	player.camera_mode_changed.connect(func(m: int) -> void: modes.append(m))
	player.set_mode(PlayerController.CameraMode.THIRD_PERSON)
	await frames(2)
	var eye: Vector3 = player.eye_position()
	check(player.camera.global_position.distance_to(eye) > 2.0, "third person camera behind the player")
	player.set_mode(PlayerController.CameraMode.FREE_FLIGHT)
	check(player.shape.disabled, "free flight is noclip")
	var p0: Vector3 = player.global_position
	Input.action_press("fly_up")
	await physics_frames(30)
	_release_all()
	check(player.global_position.y > p0.y + 3.0, "flies up")
	player.set_mode(PlayerController.CameraMode.SPECTATOR)
	var body_pos: Vector3 = player.global_position
	var camera_start: Vector3 = player.camera.global_position
	Input.action_press("move_forward")
	# Spectator smoothing integrates process delta. Forty uncapped headless
	# frames can finish before the camera has travelled a metre.
	await tree.create_timer(0.5).timeout
	_release_all()
	check(player.global_position.distance_to(body_pos) < 0.01, "spectator leaves the body in place")
	check(player.camera.global_position.distance_to(player.eye_position()) > 1.0, "spectator camera moved (smoothed)")
	check(camera_start.z - player.camera.global_position.z > 1.0, "camera advances along the view independently of vertical interpolation")
	player.set_mode(PlayerController.CameraMode.FIRST_PERSON)
	check(not player.shape.disabled, "collision back on")
	check_eq(modes, [1, 2, 3, 0] as Array[int], "mode change signals")


func test_swimming_hook() -> void:
	await _setup()
	var w := WaterWorld.new()
	player.world = w
	var states: Array[bool] = []
	player.swim_state_changed.connect(func(s: bool) -> void: states.append(s))
	w.level = 3.0 # water above the head
	await physics_frames(3)
	check(player.swimming, "swimming when the eye is under the surface")
	Input.action_press("jump")
	await physics_frames(30)
	_release_all()
	check(player.velocity.y > 0.0 or player.global_position.y > 0.1, "jump swims up")
	w.level = NAN
	await physics_frames(3)
	check(not player.swimming, "leaves the water")
	check_eq(states, [true, false] as Array[bool], "swim state signals")
