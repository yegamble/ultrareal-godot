class_name PlayerController
extends CharacterBody3D
## Player rig with four runtime-switchable camera modes:
##   FIRST_PERSON / THIRD_PERSON: CharacterBody3D capsule (walk/run/jump/crouch,
##     slopes via floor snapping, step-up, swimming hook);
##   FREE_FLIGHT: noclip flight carrying the body (adjustable speed);
##   SPECTATOR: detached, smoothed cinematic camera (body stays put).
## The camera is top-level with physics interpolation off and follows the
## body's interpolated transform each frame, so look input has no tick latency.

signal camera_mode_changed(mode: int)
signal swim_state_changed(swimming: bool)

enum CameraMode { FIRST_PERSON, THIRD_PERSON, FREE_FLIGHT, SPECTATOR }
const MODE_NAMES: PackedStringArray = ["First person", "Third person", "Free flight", "Spectator"]

@export var walk_speed: float = 1.6       # m/s, brisk walk ~1.4-1.8
@export var run_speed: float = 5.5        # m/s, jog/run
@export var crouch_speed: float = 1.0
@export var swim_speed: float = 1.2
@export var jump_velocity: float = 3.6    # m/s -> ~0.66 m jump
@export var accel_ground: float = 14.0
@export var accel_air: float = 2.5
@export var stand_height: float = 1.78
@export var crouch_height: float = 1.15
@export var radius: float = 0.3
@export var eye_offset: float = 0.12      # eye below top of capsule
@export var step_height: float = 0.35
@export var third_person_distance: float = 3.6
@export var fly_speed: float = 12.0
## Visible procedural body (third person, shadow in first person).
@export var show_body: bool = true

var mode: int = CameraMode.FIRST_PERSON
var yaw: float = 0.0
var pitch: float = 0.0
var crouching: bool = false
var swimming: bool = false
var world: WorldInteraction:
	set(v):
		world = v
		if tools != null:
			tools.world = v
var gravity_vec: Vector3 = Vector3(0, -9.80665, 0)

var camera: Camera3D
var tools: ToolBelt
var body: PlayerBody
## Physics or view state found non-finite and restored (verification-2
## finding 6): the body never keeps a NaN position into Jolt or the camera.
var stat_nonfinite_resets: int = 0
var _good_pos := Vector3.ZERO
var _good_yaw: float = 0.0
var _good_pitch: float = 0.0
var shape: CollisionShape3D
var capsule: CapsuleShape3D
var _spring_ray := PhysicsRayQueryParameters3D.new()
var _spec_pos: Vector3
var _spec_target: Vector3
var _spec_yaw: float
var _spec_pitch: float
var _settings: Node
var _height: float = 1.78


func _ready() -> void:
	InputSetup.register()
	_settings = get_node_or_null("/root/Settings")
	var g: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.80665))
	gravity_vec = Vector3(0.0, -g, 0.0)
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.45
	floor_constant_speed = true
	floor_stop_on_slope = true
	max_slides = 6
	collision_layer = 4
	collision_mask = 1 | 2 | 8 | 16
	capsule = CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = stand_height
	shape = CollisionShape3D.new()
	shape.shape = capsule
	shape.position.y = stand_height * 0.5
	add_child(shape)
	_height = stand_height
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.top_level = true
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.near = 0.05
	camera.far = 20000.0
	add_child(camera)
	tools = ToolBelt.new()
	tools.name = "ToolBelt"
	tools.view = camera
	tools.owner_body = self
	tools.world = world
	add_child(tools)
	if show_body:
		body = PlayerBody.new(self)
		body.name = "Body"
		add_child(body)
	yaw = rotation.y
	rotation = Vector3.ZERO
	_spring_ray.collision_mask = 1 | 2
	_spring_ray.exclude = [get_rid()]
	if _settings != null:
		_settings.changed.connect(_apply_settings)
	_apply_settings()
	_update_camera(0.0)


func _apply_settings() -> void:
	if _settings == null:
		return
	camera.fov = _settings.get_f("fov")
	camera.far = maxf(_settings.get_f("view_distance"), 500.0)


func eye_position() -> Vector3:
	return global_position + Vector3(0.0, _height - eye_offset, 0.0)


func set_mode(m: int) -> void:
	m = posmod(m, 4)
	if m == mode:
		return
	var prev: int = mode
	mode = m
	var noclip: bool = mode == CameraMode.FREE_FLIGHT or mode == CameraMode.SPECTATOR
	shape.disabled = noclip
	if mode == CameraMode.SPECTATOR:
		_spec_pos = camera.global_position
		_spec_target = _spec_pos
		_spec_yaw = yaw
		_spec_pitch = pitch
		velocity = Vector3.ZERO
	elif prev == CameraMode.SPECTATOR:
		yaw = _spec_yaw
		pitch = _spec_pitch
	camera_mode_changed.emit(mode)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cycle_camera"):
		set_mode(mode + 1)
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens: float = _settings.get_f("mouse_sensitivity") if _settings != null else 0.0025
		var inv: float = -1.0 if (_settings != null and _settings.get_b("invert_y")) else 1.0
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		_look(-rel.x * sens, -rel.y * sens * inv)
	if event.is_action_pressed("fly_speed_up"):
		fly_speed = clampf(fly_speed * 1.5, 1.0, 2000.0)
	elif event.is_action_pressed("fly_speed_down"):
		fly_speed = clampf(fly_speed / 1.5, 1.0, 2000.0)


func _look(dyaw: float, dpitch: float) -> void:
	if mode == CameraMode.SPECTATOR:
		_spec_yaw += dyaw
		_spec_pitch = clampf(_spec_pitch + dpitch, -1.55, 1.55)
	else:
		yaw += dyaw
		pitch = clampf(pitch + dpitch, -1.55, 1.55)


## Restores the last finite position / view angles and drops a non-finite
## velocity. Called before movement and before the camera update.
func _guard_finite() -> void:
	var before: int = stat_nonfinite_resets
	if not global_position.is_finite():
		stat_nonfinite_resets += 1
		global_position = _good_pos
		velocity = Vector3.ZERO
		reset_physics_interpolation()
	if not velocity.is_finite():
		stat_nonfinite_resets += 1
		velocity = Vector3.ZERO
	if not (is_finite(yaw) and is_finite(pitch)):
		stat_nonfinite_resets += 1
		yaw = _good_yaw
		pitch = _good_pitch
	if before == 0 and stat_nonfinite_resets > 0:
		push_warning("PlayerController: non-finite position, velocity or view restored")
	_good_pos = global_position
	_good_yaw = yaw
	_good_pitch = pitch


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"player_controller.proc", t0)


func _process_body(delta: float) -> void:
	_guard_finite()
	# Gamepad look (frame rate independent).
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look != Vector2.ZERO:
		var spd: float = _settings.get_f("gamepad_look_speed") if _settings != null else 2.6
		_look(-look.x * spd * delta, -look.y * spd * delta)
	if mode == CameraMode.SPECTATOR:
		_spectator_move(delta)
	_update_camera(delta)


func _move_input() -> Vector2:
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")


func _physics_process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_physics_process_body(delta)
	FrameProbe.end(&"player_controller.phys", t0)


func _physics_process_body(delta: float) -> void:
	_guard_finite()
	match mode:
		CameraMode.FREE_FLIGHT:
			_fly(delta)
		CameraMode.SPECTATOR:
			pass
		_:
			_walk(delta)


func _walk(delta: float) -> void:
	_update_crouch()
	_update_swim()
	var input: Vector2 = _move_input()
	var basis_yaw := Basis(Vector3.UP, yaw)
	var wish: Vector3 = basis_yaw * Vector3(input.x, 0.0, input.y)
	var speed: float = walk_speed
	if crouching:
		speed = crouch_speed
	elif Input.is_action_pressed("sprint"):
		speed = run_speed
	if swimming:
		speed = swim_speed * (1.6 if Input.is_action_pressed("sprint") else 1.0)
	var target_h: Vector3 = wish * speed
	var on_floor: bool = is_on_floor()
	var accel: float = accel_ground if on_floor or swimming else accel_air
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	hv = hv.move_toward(target_h, accel * speed * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if swimming:
		# Buoyancy roughly cancels gravity; jump = swim up, crouch = dive.
		var up: float = 0.0
		if Input.is_action_pressed("jump"):
			up = 1.0
		elif Input.is_action_pressed("crouch"):
			up = -1.0
		velocity.y = move_toward(velocity.y, up * swim_speed, 4.0 * delta)
	else:
		if not on_floor:
			velocity += gravity_vec * delta
		elif Input.is_action_just_pressed("jump") and not crouching:
			velocity.y = jump_velocity
	if on_floor and hv.length() > 0.05:
		_try_step_up(hv * delta)
	move_and_slide()
	_guard_finite()
	# Tell what we walked into (people react to being bumped).
	for i: int in get_slide_collision_count():
		var c: KinematicCollision3D = get_slide_collision(i)
		var col: Object = c.get_collider()
		if col != null and col.has_method(&"on_body_contact"):
			col.call(&"on_body_contact", c.get_collider_rid(), self, velocity if velocity.length() > 0.05 else -c.get_normal() * 0.5)


## Climbs ledges up to [member step_height] when walking into them.
func _try_step_up(motion: Vector3) -> void:
	var probe: Vector3 = motion.normalized() * maxf(motion.length(), radius * 0.5)
	var col := KinematicCollision3D.new()
	if not test_move(global_transform, probe, col):
		return
	if col.get_normal().y > cos(floor_max_angle):
		return # it is a walkable slope, not a step
	var up := Vector3(0.0, step_height, 0.0)
	var xf: Transform3D = global_transform
	if test_move(xf, up):
		return
	xf.origin += up
	if test_move(xf, probe):
		return
	xf.origin += probe
	var down := KinematicCollision3D.new()
	if test_move(xf, -up, down):
		if down.get_normal().y < cos(floor_max_angle):
			return
		xf.origin += down.get_travel()
		global_position.y = xf.origin.y
		apply_floor_snap()


func _update_crouch() -> void:
	var want: bool = Input.is_action_pressed("crouch") and not swimming
	if want == crouching:
		return
	if not want:
		# Only stand up if there is headroom.
		var test := global_transform
		var params := PhysicsTestMotionParameters3D.new()
		params.from = test
		params.motion = Vector3(0.0, stand_height - crouch_height, 0.0)
		if PhysicsServer3D.body_test_motion(get_rid(), params):
			return
	crouching = want
	_height = crouch_height if crouching else stand_height
	capsule.height = _height
	shape.position.y = _height * 0.5


func _update_swim() -> void:
	var water: float = world.water_height_at(global_position) if world != null else NAN
	var now: bool = not is_nan(water) and eye_position().y - 0.35 < water
	if now != swimming:
		swimming = now
		swim_state_changed.emit(swimming)


func _fly(delta: float) -> void:
	var input: Vector2 = _move_input()
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var v: Vector3 = b * Vector3(input.x, 0.0, input.y)
	if Input.is_action_pressed("fly_up") or Input.is_action_pressed("jump"):
		v.y += 1.0
	if Input.is_action_pressed("fly_down"):
		v.y -= 1.0
	var spd: float = fly_speed * (4.0 if Input.is_action_pressed("sprint") else 1.0)
	velocity = v.limit_length(1.0) * spd
	global_position += velocity * delta


func _spectator_move(delta: float) -> void:
	var input: Vector2 = _move_input()
	var b := Basis(Vector3.UP, _spec_yaw) * Basis(Vector3.RIGHT, _spec_pitch)
	var v: Vector3 = b * Vector3(input.x, 0.0, input.y)
	if Input.is_action_pressed("fly_up"):
		v.y += 1.0
	if Input.is_action_pressed("fly_down"):
		v.y -= 1.0
	var spd: float = fly_speed * (4.0 if Input.is_action_pressed("sprint") else 1.0)
	_spec_target += v.limit_length(1.0) * spd * delta
	# Critically damped follow: cinematic easing of position and rotation.
	var k: float = 1.0 - exp(-delta * 3.0)
	_spec_pos = _spec_pos.lerp(_spec_target, k)


func _update_camera(delta: float) -> void:
	if camera == null:
		return
	match mode:
		CameraMode.SPECTATOR:
			var kr: float = 1.0 - exp(-maxf(delta, 0.0) * 5.0)
			var target_b := Basis(Vector3.UP, _spec_yaw) * Basis(Vector3.RIGHT, _spec_pitch)
			var cur := Quaternion(camera.global_basis.orthonormalized())
			var q: Quaternion = cur.slerp(Quaternion(target_b), kr) if delta > 0.0 else Quaternion(target_b)
			camera.global_transform = Transform3D(Basis(q), _spec_pos)
		_:
			var body_xf: Transform3D = get_global_transform_interpolated() if is_inside_tree() else global_transform
			var eye: Vector3 = body_xf.origin + Vector3(0.0, _height - eye_offset, 0.0)
			var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
			if mode == CameraMode.THIRD_PERSON:
				var back: Vector3 = b.z * third_person_distance + Vector3(0.0, 0.35, 0.0)
				var dist: float = 1.0
				if is_inside_tree():
					_spring_ray.from = eye
					_spring_ray.to = eye + back
					var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(_spring_ray)
					if not hit.is_empty():
						dist = clampf(eye.distance_to(hit["position"]) / back.length() - 0.08, 0.05, 1.0)
				camera.global_transform = Transform3D(b, eye + back * dist)
			else:
				camera.global_transform = Transform3D(b, eye)


## Teleports (e.g. spawn, load) and resets the camera smoothing.
func teleport(pos: Vector3, new_yaw: float = NAN) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	if not is_nan(new_yaw):
		yaw = new_yaw
	reset_physics_interpolation()
	_spec_pos = eye_position()
	_spec_target = _spec_pos
	_update_camera(0.0)
	if body != null and body.is_inside_tree():
		body.snap()


## Floating-origin rebase: shifts the rig by -[param shift] keeping its motion.
func rebase(shift: Vector3) -> void:
	global_position -= shift
	if body != null:
		body.shift(shift)
	_spec_pos -= shift
	_spec_target -= shift
	reset_physics_interpolation()
	_update_camera(0.0)
