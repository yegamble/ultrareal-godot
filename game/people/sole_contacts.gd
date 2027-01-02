class_name SoleContacts
extends RefCounted
## Short range occlusion when screen-space AO is off. Decals follow the
## receiving surface on gradients and steps, with no extra terrain queries.
## A single texture, at most six pairs. The caller supplies nearest first.

const PAIRS: int = 6
const RANGE: float = 13.0
var spots: Array[Decal] = []
var used: int = 0
var _last: int = 0


func setup(parent: Node3D) -> void:
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, 0.29, 0.63, 1.0])
	falloff.colors = PackedColorArray([Color(0, 0, 0, 0.74), Color(0, 0, 0, 0.58), Color(0, 0, 0, 0.18), Color(0, 0, 0, 0)])
	var texture := GradientTexture2D.new()
	texture.gradient = falloff
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	for i: int in 2 * PAIRS:
		var spot := Decal.new()
		spot.visible = false
		spot.cull_mask = 1
		spot.texture_albedo = texture
		spot.normal_fade = 0.65
		spot.size = Vector3(0.36, 0.26, 0.60)
		spot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		parent.add_child(spot)
		spots.append(spot)


func begin() -> void:
	used = 0


func add(pose: HumanPose, distance: float) -> void:
	if distance >= RANGE or used >= spots.size() or pose.airborne or pose.w_lie > 0.1 or pose.w_sit > 0.1:
		return
	var body := pose.p
	var length := body.foot_len
	var size := length / 0.26
	var flat_centre := length * 0.29
	var ball := body.ball_fwd
	var ankle_y := -pose.ankle_h
	var lift := 0.014 * size
	var tint := Color(1, 1, 1, 1.0 - smoothstep(8.0, RANGE, distance))
	for f: HumanPose.Foot in pose.feet:
		# During push-off transfer the contact towards the ball of the
		# foot, then let projection depth fade the lifted sole.
		var pitch := f.pitch
		var roll: float = smoothstep(0.0, 0.45, pitch)
		var yaw := Basis(Vector3.UP, f.yaw)
		var along: float = lerpf(flat_centre, ball, roll)
		if pitch < 0.0:   # heel strike: under the heel until the sole is flat
			along = lerpf(along, -body.heel_back, smoothstep(0.0, 0.25, -pitch))
		var base := Vector3(0.0, ankle_y, along)
		var at: Vector3 = f.ankle + yaw * (Basis(Vector3.RIGHT, pitch) * base)
		at.y += lift
		var spot: Decal = spots[used]
		spot.global_transform = Transform3D(yaw.scaled_local(Vector3(size, size, size * (1.0 - 0.37 * roll))), at)
		spot.modulate = tint
		if used >= _last:
			spot.visible = true
		used += 1


func finish() -> void:
	for i: int in range(used, _last):
		spots[i].visible = false
	_last = used
