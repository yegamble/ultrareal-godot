extends TestCase
## World gravity is a creation setting (Config.gravity): the player, props,
## debris and every other Jolt body in the game scene fall with it
## (verification-2 finding 13, open since verification-1).

const G_TEST: float = 3.71   # Mars, far from the 9.81 project default
const DROP_M: float = 5.0


## Physics frames until [param node] has fallen [param drop] metres below
## its position when the count starts (-1 on timeout).
func _frames_to_fall(pos_of: Callable, drop: float, max_frames: int) -> int:
	var y0: float = (pos_of.call() as Vector3).y
	for i: int in max_frames:
		await tree.physics_frame
		if (pos_of.call() as Vector3).y <= y0 - drop:
			return i + 1
	return -1


## Expected time to fall [param s] metres from rest: s = g t^2 / 2.
static func fall_time(s: float, g: float) -> float:
	return sqrt(2.0 * s / g)


func test_game_world_uses_config_gravity() -> void:
	var why: String = SimHarness.unavailable("native")
	if why != "" and SimHarness.unavailable("ipc") != "" and skip(why):
		return
	var cfg := WorldConfig.from_preset("small", "7")
	cfg.data["gravity"] = G_TEST
	cfg.data["persistence"] = 0
	GameSession.pending_config = cfg
	GameSession.pending_name = "gravity_%d" % OS.get_process_id()
	GameSession.pending_save = ""
	var s: GameWorldScene = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	add(s)
	var ok: bool = await SimHarness.wait_until(self, func() -> bool: return not s.loading, 120000)
	if not check(ok and s.error_text == "", "game scene ready: %s" % s.error_text):
		return
	var hz: float = float(Engine.physics_ticks_per_second)
	var expect: float = fall_time(DROP_M, G_TEST)
	var space: RID = s.get_world_3d().space
	check_near(float(PhysicsServer3D.area_get_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY)), G_TEST, 1e-4, "world space gravity")
	var sp: Vector3 = s.player.global_position
	# A prop: lifted 40 m, released at rest (no damping: this measures gravity).
	var w: SimWorld = s.world
	# Props arrive with their chunks and wait for ground collision first.
	await SimHarness.wait_until(self, func() -> bool: return w.props.find_pushable(sp, sp + Vector3(1000, 0, 0), 0.0) != null, 30000)
	var prop: SimBody = w.props.find_pushable(sp, sp + Vector3(1000, 0, 0), 0.0)
	if check(prop != null, "a prop in the world"):
		prop.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		prop.linear_damp = 0.0
		prop.global_position = prop.global_position + Vector3(0, 40, 0)
		prop.linear_velocity = Vector3.ZERO
		prop.angular_velocity = Vector3.ZERO
		prop.sleeping = false
		await tree.physics_frame
		prop.linear_velocity = Vector3.ZERO
		var n: int = await _frames_to_fall(func() -> Vector3: return prop.global_position, DROP_M, 600)
		check(n > 0, "prop fell %.1f m" % DROP_M)
		check_near(n / hz, expect, expect * 0.03, "prop: fall time for %.1f m at g = %.2f (s = g t^2 / 2)" % [DROP_M, G_TEST])
	# A body like the debris and fragments (same pool class, same space).
	var deb := SimBody.new()
	deb.role = SimBody.Role.DEBRIS
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.5, 0.2, 0.5)
	deb.col.shape = bs
	deb.mass = 40.0
	deb.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	deb.linear_damp = 0.0
	s.add_child(deb)
	deb.global_position = sp + Vector3(3, 60, 3)
	await tree.physics_frame
	var nd: int = await _frames_to_fall(func() -> Vector3: return deb.global_position, DROP_M, 600)
	check_near(nd / hz, expect, expect * 0.03, "debris body: fall time")
	# (get_gravity() reads 0 until the body's first integrated step; read it
	# once it is falling.)
	check_near(deb.get_gravity().y, -G_TEST, 1e-3, "debris body gravity")
	deb.queue_free()
	# The player.
	var p: PlayerController = s.player
	p.teleport(sp + Vector3(0, 60, 0))
	await tree.physics_frame
	var np: int = await _frames_to_fall(func() -> Vector3: return p.global_position, DROP_M, 600)
	check_near(np / hz, expect, expect * 0.03, "player: fall time")
	await s._shutdown()
	s.queue_free()
	await frames(2)
	# Leaving the world restores the project default for whatever runs next.
	check_near(float(PhysicsServer3D.area_get_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY)), float(ProjectSettings.get_setting("physics/3d/default_gravity")), 1e-4, "default gravity restored")
	GameSession.pending_config = null
	GameSession.pending_name = ""


## The local presentation scene (no core) applies and restores it too.
func test_sandbox_scene_uses_config_gravity() -> void:
	var cfg := WorldConfig.from_preset("small", "3")
	cfg.data["gravity"] = G_TEST
	GameSession.pending_config = cfg
	GameSession.pending_name = ""
	GameSession.pending_save = ""
	var s: Node3D = (load("res://scenes/sandbox_local.tscn") as PackedScene).instantiate()
	add(s)
	await frames(2)
	var space: RID = s.get_world_3d().space
	check_near(float(PhysicsServer3D.area_get_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY)), G_TEST, 1e-4, "sandbox space gravity")
	check_near((s.get("player") as PlayerController).gravity_vec.y, -G_TEST, 1e-4, "sandbox player gravity")
	s.queue_free()
	await frames(2)
	check_near(float(PhysicsServer3D.area_get_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY)), WorldGravity.project_default(), 1e-4, "default restored after the sandbox")
	GameSession.pending_config = null
