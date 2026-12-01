class_name PlayerBody
extends Node
## The player's visible body: the same procedural character as the residents
## (HumanRig + HumanPose), driven by the rig's interpolated motion: walk / run
## (stride and cadence from the actual speed), crouch, jump / fall, idle.
## Visible in third person and spectator mode; in first person it only casts
## its shadow; hidden in free flight.

var player: PlayerController
var rig: HumanRig
var pose: HumanPose
var params: BodyParams
var identity: Dictionary = {}
var _ray := PhysicsRayQueryParameters3D.new()
var _crouch: float = 0.0


func _init(p_player: PlayerController, ident: Dictionary = {}) -> void:
	player = p_player
	identity = ident if not ident.is_empty() else BodyParams.canonical("male")
	identity["height_m"] = float(identity.get("height_m", player.stand_height))


func _ready() -> void:
	params = BodyParams.from_identity(identity)
	var j: PackedVector3Array = HumanSkeleton.joints(params)
	rig = HumanRig.new()
	rig.name = "PlayerRig"
	rig.top_level = true
	add_child(rig)
	rig.assign(-1, params, HumanMesh.to_mesh(HumanMesh.build(params)), HumanSkeleton.make_skin(j), j)
	pose = HumanPose.new(params)
	pose.ground = self
	_ray.collision_mask = 1 | 2
	_ray.exclude = [player.get_rid()]
	var t: Transform3D = player.global_transform
	pose.floor_y = t.origin.y
	pose.snap(t.origin, player.yaw)
	_apply_visibility()
	player.camera_mode_changed.connect(func(_m: int) -> void: _apply_visibility())


func _exit_tree() -> void:
	if pose != null:
		pose.ground = null


func _apply_visibility() -> void:
	var mi: MeshInstance3D = rig.mesh_instance
	match player.mode:
		PlayerController.CameraMode.FIRST_PERSON:
			rig.visible = true
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		PlayerController.CameraMode.FREE_FLIGHT:
			rig.visible = false
		_:
			rig.visible = true
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## HumanPose ground callback: what is under a foot.
func foot_ground(x: float, z: float, hint: float) -> float:
	if not player.is_inside_tree():
		return NAN
	_ray.from = Vector3(x, hint + 0.6, z)
	_ray.to = Vector3(x, hint - 1.2, z)
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(_ray)
	return NAN if hit.is_empty() else (hit["position"] as Vector3).y


func _process(delta: float) -> void:
	if player == null or not rig.visible:
		return
	var t: Transform3D = player.get_global_transform_interpolated() if player.is_inside_tree() else player.global_transform
	var v: Vector3 = player.velocity
	var hv := Vector3(v.x, 0.0, v.z)
	var on_floor: bool = player.is_on_floor() or player.swimming
	var flying: bool = player.mode == PlayerController.CameraMode.FREE_FLIGHT
	pose.pos = t.origin
	pose.airborne = not on_floor and not flying
	pose.vertical_speed = v.y
	if on_floor:
		pose.floor_y = t.origin.y
	else:
		var g: float = foot_ground(t.origin.x, t.origin.z, t.origin.y)
		pose.floor_y = g if not is_nan(g) else t.origin.y
	# Face the travel direction when moving, the view direction otherwise.
	if hv.length() > 0.3:
		pose.heading = atan2(hv.x, hv.z)
		pose.move_dir_override = hv.normalized()
	else:
		pose.heading = player.yaw + PI
		pose.move_dir_override = Vector3.ZERO
	pose.activity = HumanPose.ACT_WALK if hv.length() > 0.15 else HumanPose.ACT_IDLE
	_crouch = lerpf(_crouch, 1.0 if player.crouching else 0.0, 1.0 - exp(-delta * 10.0))
	pose.crouch = _crouch
	pose.update(delta)
	rig.global_transform = pose.root
	rig.apply_pose(pose)


## Floating-origin rebase / teleport: keeps planted feet consistent.
func shift(d: Vector3) -> void:
	if pose == null:
		return
	pose.pos -= d
	pose._last_pos -= d
	pose.root.origin -= d
	for f: HumanPose.Foot in pose.feet:
		f.anchor -= d
		f.ankle -= d
		f.swing_from -= d
		f.target -= d


func snap() -> void:
	if pose != null:
		pose.floor_y = player.global_position.y
		pose.snap(player.global_position, player.yaw + PI)
