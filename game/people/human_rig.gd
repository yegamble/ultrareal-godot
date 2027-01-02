class_name HumanRig
extends Skeleton3D
## Near-tier character: a pooled Skeleton3D (43 bones, HumanSkeleton) with one
## skinned MeshInstance3D child. Re-targeted to another person by
## [method assign] (new rests, mesh, skin and look); posed every frame from a
## HumanPose ([method apply_pose]). Two nodes per rig, no per-frame allocation.

const SHADER: Shader = preload("res://people/human.gdshader")
static var _material: ShaderMaterial

var mesh_instance: MeshInstance3D
var person_id: int = 0
var params: BodyParams
var _outdoors: float = -1.0
var _speech := Vector2.ZERO
var _blink: float = 0.0
var _glance_release := 0.0
var _folds := Vector4.ZERO
var _hem_time := -1.0
var _hem_load := Vector2.ZERO
var _hem_hold := Vector2.ZERO
var _attention := Vector4.ZERO
var _pull := Vector3.ZERO
var _tail_position := Vector3.ZERO
var _hand_shape := Vector2.ZERO
var _inner := Vector4.ZERO


func _init() -> void:
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Body"
	add_child(mesh_instance)
	for i: int in HumanSkeleton.BONE_COUNT:
		add_bone(HumanSkeleton.NAMES[i])
	for i: int in HumanSkeleton.BONE_COUNT:
		if HumanSkeleton.PARENTS[i] >= 0:
			set_bone_parent(i, HumanSkeleton.PARENTS[i])
	mesh_instance.skeleton = NodePath("..")
	mesh_instance.material_override = material()
	mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## Switches this rig to another person.
func assign(id: int, p: BodyParams, mesh: ArrayMesh, skin: Skin, joints: PackedVector3Array) -> void:
	person_id = id
	params = p
	HumanSkeleton.apply_rest(self, joints)
	_tail_position = joints[HumanSkeleton.TAIL] - joints[HumanSkeleton.HEAD]
	_hem_time = -1.0
	_hem_load = Vector2.ZERO
	if _hem_hold != Vector2.ZERO:
		_hem_hold = Vector2.ZERO
		mesh_instance.set_instance_shader_parameter(&"hem_hold", _hem_hold)
	if _folds != Vector4.ZERO:
		_folds = Vector4.ZERO
		mesh_instance.set_instance_shader_parameter(&"folds", _folds)
	_hand_shape = Vector2.ZERO
	_inner = Vector4.ZERO
	if params.bag == BodyParams.Bag.SATCHEL or _pull != Vector3.ZERO:
		mesh_instance.set_instance_shader_parameter(&"satchel_travel", 0.0)
	_pull = Vector3.ZERO
	mesh_instance.mesh = mesh
	mesh_instance.skin = skin
	if _speech != Vector2.ZERO or _blink != 0.0 or _attention.w != 0.0:
		if _speech.y != 0.0:
			mesh_instance.set_instance_shader_parameter(&"lip_travel", Vector3.ZERO)
		_speech = Vector2.ZERO
		_blink = 0.0
		mesh_instance.set_instance_shader_parameter(&"speech", Vector4.ZERO)
	if _attention != Vector4.ZERO or _glance_release != 0.0:
		_attention = Vector4.ZERO
		_glance_release = 0.0
		mesh_instance.set_instance_shader_parameter(&"attention", _attention)
	_outdoors = -1.0
	apply_look(p, true)


## Stable resting mouth, brow and left/right bias. Keep these independent
## of skin and eye colour. The three colour alphas are unused by lighting.
static func resting_expression(seed_id: int) -> Vector3:
	var h := hash(seed_id)
	# Difference of two independent bytes clusters lip curvature near
	# neutral, with a short tail of clearly raised or lowered corners.
	var mouth := float(((h >> 16) & 255) - ((h >> 8) & 255)) / 255.0
	return Vector3(clampf(0.44 + 0.68 * mouth, 0.0, 1.0),
		float((h >> 24) & 255) / 255.0, float(h & 255) / 255.0)


func apply_look(p: BodyParams, outdoors: bool) -> void:
	var mi: MeshInstance3D = mesh_instance
	mi.set_instance_shader_parameter(&"skin_col", p.skin_color)
	# The palette leaves a gap in blue between blond and silver
	# even after tinting. Keep the warm cuts on the finer pattern.
	var tied := p.hair_style == BodyParams.HAIR_PONYTAIL
	var silver := p.hair_color.b > 0.40 and (tied or p.hair_style == BodyParams.HAIR_LONG)
	var lock_pattern := 1.0
	if p.hair_style == BodyParams.HAIR_SHORT:
		lock_pattern = 0.0
	elif p.hair_style == BodyParams.HAIR_BALD and p.hair_color.r < 0.25:
		# The three darkest palette entries stay below this sRGB red even after tinting.
		lock_pattern = 0.5
	elif silver or (tied and p.hair_color.r < 0.30):
		lock_pattern = 0.75
	mi.set_instance_shader_parameter(&"hair_col", Color(p.hair_color, lock_pattern))
	mi.set_instance_shader_parameter(&"top_col", p.top_color)
	mi.set_instance_shader_parameter(&"bottom_col", p.bottom_color)
	mi.set_instance_shader_parameter(&"shoe_col", p.shoe_color)
	var rest := resting_expression(p.seed)
	var frame := Color(0.05, 0.045, 0.04) if (p.seed & 4) == 0 else Color(0.55, 0.5, 0.42)
	mi.set_instance_shader_parameter(&"lip_col", Color(p.lip_tint, rest.x))
	mi.set_instance_shader_parameter(&"iris_col", Color(p.iris_color, rest.y))
	mi.set_instance_shader_parameter(&"frame_col", Color(frame, rest.z))
	mi.set_instance_shader_parameter(&"cloth", look_cloth(p))
	set_outdoors(outdoors)


func set_outdoors(outdoors: bool) -> void:
	var o: float = 1.0 if outdoors else 0.0
	if o == _outdoors or params == null:
		return
	_outdoors = o
	# Tied hair can use the spare chest-relative loose-hair joint.
	# Release the ends only when the pack disappears at the door.
	if params.bag == BodyParams.Bag.PACK and params.hair_style == BodyParams.HAIR_PONYTAIL:
		var offset := get_bone_rest(HumanSkeleton.LOOSE_HAIR).origin
		if not outdoors:
			offset += HumanMesh.ponytail_release(params)
		set_bone_pose_position(HumanSkeleton.LOOSE_HAIR, offset)
	var stubble: float = 1.0 if (params.sex == BodyParams.SEX_MALE and params.age >= 18.0 and not params.beard) else 0.0
	mesh_instance.set_instance_shader_parameter(&"misc", Vector4(stubble * (0.35 + 0.65 * float(posmod(params.seed, 5)) / 4.0), o, params.top, params.bag))


## Sleeve, hem, collar and waist band (trunk coordinate = y / H) for the shader.
static func look_cloth(p: BodyParams) -> Vector4:
	var raised: bool = p.top >= BodyParams.Top.SHIRT and p.top != BodyParams.Top.KNIT
	var collar: float = p.neck_y / p.height + (0.007 if raised else -p.neckline / p.height)
	return Vector4(p.sleeve, p.hem, collar, p.shirt_y / p.height)


## Local pitch measures compression even when the character is stationary.
## Smooth the half-angle response so straight legs do not flicker at rest.
static func fold_load(pose: HumanPose) -> Vector4:
	var r := pose.rot
	var waist: float = r[HumanSkeleton.SPINE].x
	return Vector4(
		smoothstep(-0.07, 0.46, waist - r[HumanSkeleton.L_UPPER_LEG].x),
		smoothstep(0.09, 0.66, r[HumanSkeleton.L_LOWER_LEG].x),
		smoothstep(-0.07, 0.46, waist - r[HumanSkeleton.R_UPPER_LEG].x),
		smoothstep(0.09, 0.66, r[HumanSkeleton.R_LOWER_LEG].x))


## Writes local bone rotations, hips position and material controls.
func apply_pose(pose: HumanPose) -> void:
	var trace := FrameProbe.enabled
	var start := Time.get_ticks_usec() if trace else 0
	set_bone_pose_position(HumanSkeleton.HIPS, pose.hips_pos)
	# Share the pose's typed array just for this update, including the hands.
	var rotations := pose.rot
	for i: int in HumanSkeleton.JAW:
		set_bone_pose_rotation(i, rotations[i])
	if params.hair_style == BodyParams.HAIR_LONG:
		set_bone_pose_rotation(HumanSkeleton.LOOSE_HAIR, rotations[HumanSkeleton.LOOSE_HAIR])
	elif params.hair_style == BodyParams.HAIR_PONYTAIL:
		set_bone_pose_rotation(HumanSkeleton.TAIL, rotations[HumanSkeleton.TAIL])
		if _tail_position != pose.off[HumanSkeleton.TAIL]:
			_tail_position = pose.off[HumanSkeleton.TAIL]
			set_bone_pose_position(HumanSkeleton.TAIL, _tail_position)
	# Only lateral travel across the lap changes the painted strap.
	var across_changed := false
	if _pull != pose.off[HumanSkeleton.WEBBING]:
		across_changed = _pull.x != pose.off[HumanSkeleton.WEBBING].x
		_pull = pose.off[HumanSkeleton.WEBBING]
		set_bone_pose_position(HumanSkeleton.WEBBING, _pull)
		if params.bag == BodyParams.Bag.SATCHEL:
			set_bone_pose_rotation(HumanSkeleton.WEBBING, rotations[HumanSkeleton.WEBBING])
	# Middle and ring fingers can keep moving after the rest of the hand
	# has settled. In that case only write the last four rotations.
	var hands: Vector2 = pose.hand_shape
	var fingers: Vector4 = pose.inner_shape
	if _hand_shape != hands or _inner != fingers:
		var left := _hand_shape.x != hands.x
		var right := _hand_shape.y != hands.y
		if left or _inner.x != fingers.x or _inner.y != fingers.y:
			var begin := HumanSkeleton.L_DIGITS if left else HumanSkeleton.L_DIGITS + HumanSkeleton.MIDDLE
			for bone: int in range(begin, HumanSkeleton.L_DIGITS + HumanSkeleton.DIGITS_PER_HAND):
				set_bone_pose_rotation(bone, rotations[bone])
		if right or _inner.z != fingers.z or _inner.w != fingers.w:
			var begin := HumanSkeleton.R_DIGITS if right else HumanSkeleton.R_DIGITS + HumanSkeleton.MIDDLE
			for bone: int in range(begin, HumanSkeleton.R_DIGITS + HumanSkeleton.DIGITS_PER_HAND):
				set_bone_pose_rotation(bone, rotations[bone])
		_hand_shape = hands
		_inner = fingers
	var speech_changed := _speech != pose.speech
	if speech_changed:
		_speech = pose.speech
		set_bone_pose_rotation(HumanSkeleton.JAW, rotations[HumanSkeleton.JAW])
	if trace:
		FrameProbe.end(&"people.rig_bones", start)
		start = Time.get_ticks_usec()
	var load_now := fold_load(pose)
	# Skip sub-perceptual changes on standing and seated rigs.
	if (_folds - load_now).length_squared() > 0.000016:
		_folds = load_now
		mesh_instance.set_instance_shader_parameter(&"folds", _folds)
	if params.top == BodyParams.Top.JACKET or params.top == BodyParams.Top.OVERSHIRT:
		_settle_hem(pose.t)
	if across_changed and params.bag == BodyParams.Bag.SATCHEL:
		mesh_instance.set_instance_shader_parameter(&"satchel_travel", -_pull.x / (HumanPose.SATCHEL_SHIFT * params.hip_half_w))
	# Track the head even while a rounded vowel holds its shape.
	if _speech.y != 0.0:
		var travel := _speech.y * (0.0038 if _speech.y > 0.0 else 0.0012) * params.head_h / 0.23
		mesh_instance.set_instance_shader_parameter(&"lip_travel", pose.head_rotation() * Vector3.BACK * travel)
	elif speech_changed:
		mesh_instance.set_instance_shader_parameter(&"lip_travel", Vector3.ZERO)
	# Keep the steady gaze weight with speech. The cheek usually changes
	# alongside the pupils, so send both with one material update.
	var previous_blink := absf(_blink)
	if speech_changed or previous_blink != pose.turn_blink or _attention.w != pose.attention.w:
		# Carry the direction through identical samples and speech updates.
		if previous_blink != pose.turn_blink:
			_blink = -pose.turn_blink if pose.turn_blink < previous_blink else pose.turn_blink
		mesh_instance.set_instance_shader_parameter(&"speech", Vector4(_speech.x, _speech.y, _blink, pose.attention.w))
	if _attention != pose.attention or _glance_release != pose.glance_release:
		_attention = pose.attention
		_glance_release = pose.glance_release
		var gaze := _attention
		gaze.w = _glance_release
		mesh_instance.set_instance_shader_parameter(&"attention", gaze)
	if trace:
		FrameProbe.end(&"people.rig_materials", start)


# Cloth follows contact immediately but falls back more slowly than the
# thigh. Hold only the residual so trouser creases still track the pose.
func _settle_hem(now: float) -> void:
	var hips := Vector2(_folds.x, _folds.z)
	var dt := now - _hem_time
	_hem_time = now
	if _hem_load == hips and _hem_hold == Vector2.ZERO:
		return
	if dt < 0.0 or dt > 0.5:
		_hem_load = hips
	else:
		_hem_load = hips.max(hips + (_hem_load - hips) * exp(-dt / 0.135))
	var hold := _hem_load - hips
	if hold.length_squared() < 0.000016:
		_hem_load = hips
		hold = Vector2.ZERO
	if hold != _hem_hold:
		_hem_hold = hold
		mesh_instance.set_instance_shader_parameter(&"hem_hold", hold)
