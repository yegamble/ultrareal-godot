extends TestCase
## The joint-limit validator (HumanAnatomy) on synthetic poses: the angle
## convention on both sides of the body, the limit table, the error and
## warning levels, the injury allowance and the speed caps.

const A := preload("res://people/human_anatomy.gd")
const TOL_DEG: float = 1e-3        # skeleton maths is 32-bit
const TOL_RAD: float = 1e-4

var _rng := RandomNumberGenerator.new()


func _body(kind: String = "male") -> BodyParams:
	return BodyParams.from_identity(BodyParams.canonical(kind))


## Global bone transforms of a pose with these joint angles.
func _fk(p: BodyParams, q: HumanAnatomy.Angles, hips := Quaternion.IDENTITY) -> Array[Transform3D]:
	var pose := HumanPose.new(p)
	pose.hips_pos = Vector3(0.0, p.hip_y, 0.0)
	var r: Array[Quaternion] = A.rotations(p, q)
	for i: int in r.size():
		pose.rot[i] = r[i]
	pose.rot[HumanSkeleton.HIPS] = hips
	return pose.fk()


## Angles in degrees at one joint, zero elsewhere.
func _one(joint: int, flex: float, abd: float = 0.0, twist: float = 0.0) -> HumanAnatomy.Angles:
	var q := A.Angles.new()
	_put(q, joint, flex, abd, twist)
	return q


func _put(q: HumanAnatomy.Angles, joint: int, flex: float, abd: float = 0.0, twist: float = 0.0) -> void:
	q.put(joint, deg_to_rad(flex), deg_to_rad(abd), deg_to_rad(twist))


## Far outside any limit, every swing below 180 degrees so the split is unique.
func _wild() -> HumanAnatomy.Angles:
	var q := A.Angles.new()
	for j: int in A.JOINT_COUNT:
		_put(q, j, _rng.randf_range(-120, 120), _rng.randf_range(-120, 120), _rng.randf_range(-170, 170))
	return q


func _any_hips() -> Quaternion:
	return Quaternion.from_euler(Vector3(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-3, 3), _rng.randf_range(-3, 3)))


func _difference(a: HumanAnatomy.Angles, b: HumanAnatomy.Angles) -> float:
	var d: float = 0.0
	for i: int in a.a.size():
		d = maxf(d, absf(a.a[i] - b.a[i]))
	return d


## Validates a synthetic pose the way a real one is: through the skeleton.
func _judge(p: BodyParams, q: HumanAnatomy.Angles, inj: HumanAnatomy.Injuries = null, left := false, right := false) -> HumanAnatomy.Report:
	return A.validate(p, A.measure(p, _fk(p, q)), null, 0.0, inj, left, right)


func _expect(r: HumanAnatomy.Report, errors: int, warnings: int, what: String) -> void:
	check(r.errors == errors and r.warnings == warnings, "%s: %d errors and %d warnings, expected %d and %d\n%s" % [what, r.errors, r.warnings, errors, warnings, r.text])


func test_bones_match_joints() -> void:
	check_eq(A.JOINT_COUNT, HumanSkeleton.R_TOES, "one joint per body bone below the hips")
	var bones: PackedStringArray = ["Spine", "Chest", "Neck", "Head", "Shoulder", "UpperArm", "LowerArm", "Hand", "UpperLeg", "LowerLeg", "Foot", "Toes"]
	for j: int in A.JOINT_COUNT:
		var side: String = "" if A.SIDE[j] == 0 else ("Left" if A.SIDE[j] < 0 else "Right")
		check_eq(HumanSkeleton.NAMES[j + 1], side + bones[A.KIND[j]], "bone of joint %s" % A.joint_name(j))
		var ref: int = HumanSkeleton.CHEST if A.KIND[j] == A.Kind.SHOULDER else HumanSkeleton.PARENTS[j + 1]
		check_eq(A.reference_bone(j), ref, "reference of joint %s" % A.joint_name(j))


func test_round_trip() -> void:
	_rng.seed = 1
	var p: BodyParams = _body()
	for n: int in 100:
		var q: HumanAnatomy.Angles = _wild()
		var d: float = _difference(A.measure(p, _fk(p, q, _any_hips())), q)
		check(d < TOL_RAD, "wild pose %d: measured angles differ by %.6f rad" % [n, d])
	for n: int in 100:
		var left: bool = n & 1
		var right: bool = n & 2
		var hard: bool = n % 3 != 0
		var q: HumanAnatomy.Angles = A.limited(_wild(), hard, left, right)
		var m: HumanAnatomy.Angles = A.measure(p, _fk(p, q, _any_hips()))
		var d: float = _difference(m, q)
		check(d < TOL_RAD, "limited pose %d: measured angles differ by %.6f rad" % [n, d])
		var r: HumanAnatomy.Report = A.validate(p, m, null, 0.0, null, left, right)
		check(r.errors == 0, "limited pose %d: %d errors\n%s" % [n, r.errors, r.text])


## The rig rests with its arms away from the body; anatomical neutral has them
## hanging. The rest pose must measure exactly that difference.
func test_rest_pose() -> void:
	for kind: String in ["male", "female", "child", "elder"]:
		var p: BodyParams = _body(kind)
		var pose := HumanPose.new(p)
		var q: HumanAnatomy.Angles = A.measure(p, pose.fk())
		for j: int in A.JOINT_COUNT:
			var shoulder: bool = A.KIND[j] == A.Kind.SHOULDER
			# Neck and skull rest along a line that leans forward from C7.
			var tol: float = 15.0 if A.KIND[j] == A.Kind.NECK or A.KIND[j] == A.Kind.HEAD else 6.0
			check_near(rad_to_deg(q.flex(j)), 0.0, tol, "%s rest %s flexion" % [kind, A.joint_name(j)])
			check_near(rad_to_deg(q.abd(j)), rad_to_deg(p.arm_out) if shoulder else 0.0, 2.0, "%s rest %s abduction" % [kind, A.joint_name(j)])
			# The clavicle frame is upright at rest, the chest line 2.2 degrees off.
			check_near(rad_to_deg(q.twist(j)), 0.0, 2.5, "%s rest %s twist" % [kind, A.joint_name(j)])
		_expect(A.validate(p, q, null, 0.0, null, true, true), 0, 0, "%s rest pose" % kind)


func test_mirrored() -> void:
	_rng.seed = 2
	var p: BodyParams = _body("female")
	for n: int in 60:
		var g: Array[Transform3D] = _fk(p, A.limited(_wild(), true, false, false), _any_hips())
		var m: Array[Transform3D] = []
		m.resize(g.size())
		for i: int in HumanSkeleton.R_TOES + 1:
			var b: Basis = g[i].basis
			var o: Vector3 = g[i].origin
			m[_mirror(i)] = Transform3D(Basis(Vector3(b.x.x, -b.x.y, -b.x.z), Vector3(-b.y.x, b.y.y, b.y.z), Vector3(-b.z.x, b.z.y, b.z.z)), Vector3(-o.x, o.y, o.z))
		var q: HumanAnatomy.Angles = A.measure(p, g)
		var qm: HumanAnatomy.Angles = A.measure(p, m)
		var worst: float = 0.0
		for j: int in A.JOINT_COUNT:
			var jm: int = _mirror(j + 1) - 1
			var s: float = -1.0 if A.SIDE[j] == 0 else 1.0   # midline joints bend and turn the other way
			worst = maxf(worst, absf(qm.flex(jm) - q.flex(j)))
			worst = maxf(worst, absf(qm.abd(jm) - s * q.abd(j)))
			worst = maxf(worst, absf(qm.twist(jm) - s * q.twist(j)))
		check(worst < TOL_RAD, "mirror %d: left and right differ by %.6f rad" % [n, worst])
		var r: HumanAnatomy.Report = A.validate(p, qm, null, 0.0, null, false, false)
		check(r.errors == 0, "mirror %d: %d errors\n%s" % [n, r.errors, r.text])


static func _mirror(bone: int) -> int:
	if bone < HumanSkeleton.L_SHOULDER:
		return bone
	return bone + 4 if A.SIDE[bone - 1] < 0 else bone - 4


## Every row of the sign table in human_anatomy.gd, both sides, judged by
## where the bones of the game's own rig go (+X is the character's left).
func test_directions() -> void:
	var p: BodyParams = _body()
	var n: Array[Transform3D] = _fk(p, A.Angles.new())
	var thigh: float = n[HumanSkeleton.L_UPPER_LEG].origin.distance_to(n[HumanSkeleton.L_LOWER_LEG].origin)
	var shin: float = n[HumanSkeleton.L_LOWER_LEG].origin.distance_to(n[HumanSkeleton.L_FOOT].origin)
	var arm: float = n[HumanSkeleton.L_UPPER_ARM].origin.distance_to(n[HumanSkeleton.L_LOWER_ARM].origin)
	var fore: float = n[HumanSkeleton.L_LOWER_ARM].origin.distance_to(n[HumanSkeleton.L_HAND].origin)
	for side: int in 2:
		var d: int = 4 * side
		var name: String = "left" if side == 0 else "right"
		var out: float = 1.0 if side == 0 else -1.0
		check(n[HumanSkeleton.L_HAND + d].origin.x * out > 0.0, "%s hand on its side" % name)
		var knee: int = HumanSkeleton.L_LOWER_LEG + d
		var foot: int = HumanSkeleton.L_FOOT + d
		var toes: int = HumanSkeleton.L_TOES + d
		var elbow: int = HumanSkeleton.L_LOWER_ARM + d
		var hand: int = HumanSkeleton.L_HAND + d
		# Displacement of a bone from the neutral pose: x outward, y up, z forward.
		var moved := func(q: HumanAnatomy.Angles, bone: int) -> Vector3:
			var v: Vector3 = _fk(p, q)[bone].origin - n[bone].origin
			return Vector3(v.x * out, v.y, v.z)
		# Where a bone's own forward / up / down axis points in the same frame.
		var axis := func(q: HumanAnatomy.Angles, bone: int, v: Vector3) -> Vector3:
			var w: Vector3 = _fk(p, q)[bone].basis * (n[bone].basis.transposed() * v)
			return Vector3(w.x * out, w.y, w.z)
		var fwd := Vector3.BACK
		check(moved.call(_one(A.HIP_L + d, 30), knee).z > 0.4 * thigh, "%s hip flexion moves the knee forward" % name)
		check(moved.call(_one(A.HIP_L + d, 0, 20), knee).x > 0.3 * thigh, "%s hip abduction moves the knee outward" % name)
		check(axis.call(_one(A.HIP_L + d, 0, 0, 20), foot, fwd).x > 0.3, "%s hip external rotation turns the toes outward" % name)
		check(moved.call(_one(A.KNEE_L + d, 30), foot).z < -0.4 * shin, "%s knee flexion moves the ankle back" % name)
		check(moved.call(_one(A.KNEE_L + d, 0, 5), foot).x < -0.05 * shin, "%s knee varus moves the ankle inward" % name)
		check(axis.call(_one(A.KNEE_L + d, 60, 0, 20), foot, fwd).x > axis.call(_one(A.KNEE_L + d, 60), foot, fwd).x + 0.1, "%s knee external rotation turns the toes outward" % name)
		check(moved.call(_one(A.ANKLE_L + d, 20), toes).y > 0.02 * p.height, "%s dorsiflexion raises the toes" % name)
		check(moved.call(_one(A.ANKLE_L + d, 0, 15), toes).x > 0.015 * p.height, "%s ankle abduction turns the toes outward" % name)
		check(axis.call(_one(A.ANKLE_L + d, 0, 0, 20), foot, Vector3.UP).x > 0.3, "%s inversion turns the sole inward" % name)
		check(axis.call(_one(A.TOES_L + d, 30), toes, fwd).y > 0.4, "%s toe extension raises the toe tips" % name)
		check(moved.call(_one(A.SHOULDER_L + d, 30), elbow).z > 0.4 * arm, "%s shoulder flexion moves the elbow forward" % name)
		check(moved.call(_one(A.SHOULDER_L + d, 0, 30), elbow).x > 0.4 * arm, "%s shoulder abduction moves the elbow outward" % name)
		var q: HumanAnatomy.Angles = _one(A.ELBOW_L + d, 90)
		check_vec_near(moved.call(q, hand), Vector3(0, fore, fore), 1e-4, "%s elbow flexion carries the wrist forward" % name)
		_put(q, A.SHOULDER_L + d, 0, 0, 30)
		check(moved.call(q, hand).x > 0.4 * fore, "%s shoulder external rotation swings the forearm outward" % name)
		check(axis.call(_one(A.ELBOW_L + d, 0, 0, 40), hand, fwd).x < -0.5, "%s pronation turns the thumb inward" % name)
		check(moved.call(_one(A.ELBOW_L + d, 0, 5), hand).x < -0.05 * fore, "%s elbow varus moves the wrist inward" % name)
		check(axis.call(_one(A.WRIST_L + d, 30), hand, Vector3.DOWN).x < -0.4, "%s wrist flexion moves the fingers to the palm side" % name)
		check(axis.call(_one(A.WRIST_L + d, 0, 20), hand, Vector3.DOWN).z > 0.3, "%s radial deviation moves the fingers forward" % name)
		var upper: int = HumanSkeleton.L_UPPER_ARM + d
		var clav: int = HumanSkeleton.L_SHOULDER + d
		var reach: float = absf(n[upper].origin.x - n[clav].origin.x)
		check(moved.call(_one(A.CLAVICLE_L + d, 20), upper).y > 0.2 * reach, "%s clavicle elevation raises the shoulder joint" % name)
		check_near(axis.call(_one(A.CLAVICLE_L + d, 20), upper, Vector3.UP).y, 1.0, 1e-5, "%s clavicle elevation leaves the upper arm's direction alone" % name)
		check(moved.call(_one(A.CLAVICLE_L + d, 0, 20), upper).z > 0.2 * reach, "%s clavicle protraction moves the shoulder joint forward" % name)
		check(axis.call(_one(A.CLAVICLE_L + d, 0, 0, 20), clav, Vector3.UP).z < -0.3, "%s clavicle backward roll carries its top backward" % name)
	for j: int in [A.LUMBAR, A.THORACIC, A.NECK, A.HEAD]:
		var turned := func(q: HumanAnatomy.Angles, v: Vector3) -> Vector3:
			return _fk(p, q)[j + 1].basis * (n[j + 1].basis.transposed() * v)
		check(turned.call(_one(j, 20), Vector3.UP).z > 0.3, "%s flexion bends forward" % A.joint_name(j))
		check(turned.call(_one(j, 0, 20), Vector3.UP).x < -0.3, "%s side bend goes to the right" % A.joint_name(j))
		check(turned.call(_one(j, 0, 0, 20), Vector3.BACK).x > 0.3, "%s twist turns to the left" % A.joint_name(j))


func _row(l: HumanAnatomy.Limits, axis: int, lo: float, hi: float, what: String) -> void:
	check_near(rad_to_deg(l.lo[axis]), lo, 1e-9, what + " minimum")
	check_near(rad_to_deg(l.hi[axis]), hi, 1e-9, what + " maximum")


## Spot values of the machine-readable block (docs/reports/people-joint-limits.md).
func test_limit_table() -> void:
	var z := A.Angles.new()
	_row(A.limits(A.LUMBAR, z, false), 0, -20, 60, "lumbar.flex_ext normal")
	_row(A.limits(A.LUMBAR, z, true), 2, -12, 12, "lumbar.twist hard")
	_row(A.limits(A.THORACIC, z, false), 2, -25, 25, "thoracic.twist normal")
	_row(A.limits(A.NECK, z, true), 1, -48, 48, "neck.sidebend hard")
	_row(A.limits(A.HEAD, z, false), 0, -25, 9, "head.flex_ext normal")
	_row(A.limits(A.CLAVICLE_L, z, false), 0, -5, 30, "clavicle.elev_depr normal")
	_row(A.limits(A.SHOULDER_R, z, false), 0, -60, 170, "shoulder.flex_ext normal")
	_row(A.limits(A.SHOULDER_R, z, true), 1, -45, 190, "shoulder.abd_add hard")
	_row(A.limits(A.ELBOW_L, z, false), 0, 0, 145, "elbow.flex_hyperext normal")
	_row(A.limits(A.ELBOW_L, z, true), 0, -15, 160, "elbow.flex_hyperext hard")
	_row(A.limits(A.ELBOW_R, z, false), 2, -85, 80, "forearm.pron_sup normal")
	_row(A.limits(A.WRIST_R, z, true), 0, -95, 105, "wrist.flex_ext hard")
	_row(A.limits(A.WRIST_L, z, false), 1, -36, 22, "wrist.radial_ulnar normal")
	_row(A.limits(A.HIP_L, z, true), 1, -45, 55, "hip.abd_add hard")
	_row(A.limits(A.KNEE_R, z, false), 0, 0, 140, "knee.flex_hyperext normal")
	_row(A.limits(A.KNEE_R, z, true), 0, -10, 160, "knee.flex_hyperext hard")
	_row(A.limits(A.ANKLE_L, z, true), 2, -35, 50, "ankle.inv_ev hard")
	_row(A.limits(A.TOES_R, z, false), 0, -30, 60, "toes.ext_flex normal")
	_row(A.limits(A.TOES_R, z, true), 0, -45, 90, "toes.ext_flex hard")
	# C1: the hamstrings stop a straight leg early.
	_row(A.limits(A.HIP_R, z, false), 0, -15, 70, "hip, knee straight, normal")
	_row(A.limits(A.HIP_R, z, true), 0, -30, 95, "hip, knee straight, hard")
	_row(A.limits(A.HIP_R, _one(A.KNEE_R, 30), false), 0, -15, 88, "hip, knee at 30, normal")
	_row(A.limits(A.HIP_R, _one(A.KNEE_R, 120), false), 0, -15, 125, "hip, knee bent, normal")
	_row(A.limits(A.HIP_L, _one(A.KNEE_L, 120), true), 0, -30, 150, "hip, knee bent, hard")
	_row(A.limits(A.HIP_L, _one(A.KNEE_R, 120), false), 0, -15, 70, "left hip does not read the right knee")
	# C11: less external rotation in a flexed hip.
	_row(A.limits(A.HIP_R, z, false), 2, -35, 40, "hip rotation normal")
	_row(A.limits(A.HIP_R, _one(A.HIP_R, 90), false), 2, -35, 31, "hip rotation at 90 of flexion")
	_row(A.limits(A.HIP_R, _one(A.HIP_R, 45), false), 2, -35, 35.5, "hip rotation at 45 of flexion")
	# C5: a straight knee does not twist.
	_row(A.limits(A.KNEE_L, z, false), 2, 0, 0, "straight knee rotation normal")
	_row(A.limits(A.KNEE_L, z, true), 2, 0, 0, "straight knee rotation hard")
	_row(A.limits(A.KNEE_L, _one(A.KNEE_L, 5), false), 2, -7.5, 12.5, "knee rotation at 5 of flexion")
	_row(A.limits(A.KNEE_L, _one(A.KNEE_L, 30), false), 2, -15, 25, "knee rotation at 30 of flexion")
	_row(A.limits(A.KNEE_L, _one(A.KNEE_L, 90), true), 2, -25, 45, "flexed knee rotation hard")
	# C2: calf muscles and load.
	_row(A.limits(A.ANKLE_R, z, false), 0, -50, 10, "ankle unloaded, knee straight, normal")
	_row(A.limits(A.ANKLE_R, z, true), 0, -75, 20, "ankle unloaded, knee straight, hard")
	_row(A.limits(A.ANKLE_R, _one(A.KNEE_R, 20), false), 0, -50, 20, "ankle unloaded, knee at 20, normal")
	_row(A.limits(A.ANKLE_R, _one(A.KNEE_R, 20), true), 0, -75, 35, "ankle unloaded, knee at 20, hard")
	_row(A.limits(A.ANKLE_R, z, false, true), 0, -50, 25, "ankle loaded, knee straight, normal")
	_row(A.limits(A.ANKLE_R, z, true, true), 0, -75, 40, "ankle loaded, knee straight, hard")
	_row(A.limits(A.ANKLE_L, _one(A.KNEE_L, 45), false, true), 0, -50, 38, "ankle loaded, knee bent, normal")
	_row(A.limits(A.ANKLE_L, _one(A.KNEE_L, 45), true, true), 0, -75, 52, "ankle loaded, knee bent, hard")
	_row(A.limits(A.ANKLE_L, _one(A.KNEE_L, 10), false, true), 0, -50, 31.5, "ankle loaded, knee at 10, normal")
	# C6: shoulder rotation range against elevation.
	_row(A.limits(A.SHOULDER_L, z, false), 2, -70, 65, "shoulder rotation, arm at side, normal")
	_row(A.limits(A.SHOULDER_L, z, true), 2, -100, 95, "shoulder rotation, arm at side, hard")
	_row(A.limits(A.SHOULDER_L, _one(A.SHOULDER_L, 0, 90), false), 2, -65, 90, "shoulder rotation, abducted 90, normal")
	_row(A.limits(A.SHOULDER_L, _one(A.SHOULDER_L, 0, 90), true), 2, -95, 115, "shoulder rotation, abducted 90, hard")
	_row(A.limits(A.SHOULDER_L, _one(A.SHOULDER_L, 45), false), 2, -67.5, 77.5, "shoulder rotation at 45 of elevation")
	_row(A.limits(A.SHOULDER_L, _one(A.SHOULDER_L, 0, 140), false), 2, -65, 90, "shoulder rotation above 90 of elevation")
	# C12 and C9.
	_row(A.limits(A.TOES_L, z, false, true), 0, -30, 60, "toes loaded normal")
	_row(A.limits(A.TOES_L, z, true, true), 0, -45, 70, "toes loaded hard")
	_row(A.neck_plus_head(false), 0, -65, 42, "neck plus head flexion normal")
	_row(A.neck_plus_head(true), 0, -83, 65, "neck plus head flexion hard")
	_row(A.neck_plus_head(false), 1, -44, 44, "neck plus head side bend normal")
	_row(A.neck_plus_head(true), 2, -90, 90, "neck plus head twist hard")
	check_eq(A.shoulder_twist_needed(deg_to_rad(80)), 0.0, "no shoulder rotation needed at 80")
	check_near(rad_to_deg(A.shoulder_twist_needed(deg_to_rad(135))), 17.5, 1e-9, "shoulder rotation needed at 135")
	# Ball joints: 70 % of both ranges at once is inside the cone, 80 % is not.
	for j: int in A.JOINT_COUNT:
		var l: HumanAnatomy.Limits = A.limits(j, z, false)
		check_eq(l.is_cone, not [A.Kind.ELBOW, A.Kind.KNEE, A.Kind.ANKLE, A.Kind.TOES].has(A.KIND[j]), "%s is a ball joint" % A.joint_name(j))
		if not l.is_cone:
			continue
		for sf: int in 2:
			for sa: int in 2:
				var f: float = l.hi[0] if sf == 1 else l.lo[0]
				var a: float = l.hi[1] if sa == 1 else l.lo[1]
				check(A.cone(0.7 * f, 0.7 * a, l) <= 1.0 and A.cone(0.8 * f, 0.8 * a, l) > 1.0, "%s cone, quadrant %d %d" % [A.joint_name(j), sf, sa])


func test_limited() -> void:
	var q: HumanAnatomy.Angles = _one(A.KNEE_R, -20)
	_put(q, A.ANKLE_R, 30)
	_put(q, A.ELBOW_L, 170, 20, 120)
	_put(q, A.NECK, -50)
	_put(q, A.HEAD, -38)
	var h: HumanAnatomy.Angles = A.limited(q, true, false, false)
	var n: HumanAnatomy.Angles = A.limited(q, false, false, true)
	check_near(rad_to_deg(h.flex(A.KNEE_R)), -10, 1e-9, "knee, hard")
	check_near(rad_to_deg(n.flex(A.KNEE_R)), 0, 1e-9, "knee, normal")
	check_near(rad_to_deg(h.flex(A.ANKLE_R)), 20, 1e-9, "ankle, hard, unloaded")
	check_near(rad_to_deg(n.flex(A.ANKLE_R)), 25, 1e-9, "ankle, normal, loaded")
	check_near(rad_to_deg(h.flex(A.ELBOW_L)), 160, 1e-9, "elbow flexion")
	check_near(rad_to_deg(h.abd(A.ELBOW_L)), 5, 1e-9, "elbow side")
	check_near(rad_to_deg(h.twist(A.ELBOW_L)), 95, 1e-9, "elbow twist")
	check_near(rad_to_deg(h.flex(A.NECK) + h.flex(A.HEAD)), -83, 1e-9, "neck plus head")
	check_near(rad_to_deg(h.flex(A.HEAD)), -38, 1e-9, "the neck gives way, not the head")
	check_near(rad_to_deg(q.flex(A.KNEE_R)), -20, 1e-9, "the input is left alone")
	var inj := A.Injuries.new()
	inj.joints = 1 << A.KNEE_R
	check_near(rad_to_deg(A.limited(q, true, false, false, inj).flex(A.KNEE_R)), -20, 1e-9, "an injured joint is left alone")


func test_validator_levels() -> void:
	for kind: String in ["male", "female", "child", "elder"]:
		var r0: HumanAnatomy.Report = _judge(_body(kind), A.Angles.new())
		_expect(r0, 0, 0, "%s neutral" % kind)
		check_near(r0.margin[A.KNEE_R], 10, TOL_DEG, "neutral knee margin")
		check_near(r0.margin[A.ELBOW_L], 15, TOL_DEG, "neutral elbow margin")
	var p: BodyParams = _body()
	# Past a hard stop is an error; past normal by more than 2.5 degrees a warning.
	var r: HumanAnatomy.Report = _judge(p, _one(A.KNEE_L, -20))
	_expect(r, 1, 0, "knee bent 20 backwards")
	check_near(r.margin[A.KNEE_L], -10, TOL_DEG, "margin of a knee 10 past its stop")
	check_eq(r.findings.size(), 1, "one finding")
	check(r.findings[0].joint == "knee" and r.findings[0].axis == "flexion" and r.findings[0].error, "the finding names the joint and axis")
	check_near(r.findings[0].past, 10, TOL_DEG, "the finding's excess")
	_expect(_judge(p, _one(A.KNEE_L, -10.4)), 0, 1, "knee at its hard stop")
	_expect(_judge(p, _one(A.KNEE_L, -2.4)), 0, 0, "knee at -2.4 (measured in walking)")
	_expect(_judge(p, _one(A.ELBOW_R, 150)), 0, 1, "elbow 5 past normal")
	_expect(_judge(p, _one(A.ELBOW_R, 147)), 0, 0, "elbow 2 past normal")
	_expect(_judge(p, _one(A.ELBOW_R, 165)), 1, 0, "elbow 5 past hard")
	_expect(_judge(p, _one(A.KNEE_R, 0, 8)), 1, 0, "knee bent 8 sideways")
	_expect(_judge(p, _one(A.KNEE_R, 0, 0, 15)), 1, 0, "straight knee twisted 15")
	_expect(_judge(p, _one(A.KNEE_R, 60, 0, 15)), 0, 0, "flexed knee twisted 15")
	_expect(_judge(p, _one(A.HIP_L, 80)), 0, 1, "straight leg raised 80")
	_expect(_judge(p, _one(A.HIP_L, 100)), 1, 0, "straight leg raised 100")
	var q: HumanAnatomy.Angles = _one(A.HIP_L, 100)
	_put(q, A.KNEE_L, 90)
	_expect(_judge(p, q), 0, 0, "thigh raised 100 with the knee bent")
	_expect(_judge(p, _one(A.HIP_R, 0.7 * 70, 0.7 * 40)), 0, 0, "hip at 70 % of flexion and abduction")
	_expect(_judge(p, _one(A.HIP_R, 0.8 * 70, 0.8 * 40)), 0, 1, "hip at 80 % of flexion and abduction")
	# C2: load on the foot.
	_expect(_judge(p, _one(A.ANKLE_R, 30)), 1, 0, "ankle dorsiflexed 30, unloaded")
	_expect(_judge(p, _one(A.ANKLE_R, 30), null, false, true), 0, 1, "ankle dorsiflexed 30, loaded")
	_expect(_judge(p, _one(A.ANKLE_R, 30), null, true, false), 1, 0, "ankle dorsiflexed 30, the other foot loaded")
	_expect(_judge(p, _one(A.TOES_L, 80)), 0, 1, "toes extended 80, unloaded")
	_expect(_judge(p, _one(A.TOES_L, 80), null, true, false), 1, 0, "toes extended 80, loaded")
	# The shoulder passes 180 degrees.
	_expect(_judge(p, _one(A.SHOULDER_L, 185)), 0, 1, "shoulder flexed 185")
	_expect(_judge(p, _one(A.SHOULDER_L, 200)), 1, 0, "shoulder flexed 200")
	_expect(_judge(p, _one(A.SHOULDER_L, -70)), 0, 1, "shoulder extended 70")
	_expect(_judge(p, _one(A.SHOULDER_R, 0, 148)), 0, 1, "arm raised 148 without external rotation (C6)")
	_expect(_judge(p, _one(A.SHOULDER_R, 0, 148, 25)), 0, 0, "arm raised 148 with external rotation")
	# C9: each inside its own hard stop, the two together past the whole neck's.
	q = _one(A.NECK, -48)
	_put(q, A.HEAD, -37)
	r = _judge(p, q)
	check(r.errors == 1 and r.text.contains("neck plus head"), "neck -48 plus head -37: %d errors\n%s" % [r.errors, r.text])
	q = _one(A.NECK, 0, 0, 40)
	_put(q, A.HEAD, 0, 0, 40)
	_expect(_judge(p, q), 0, 2, "neck and head each turned 40")
	# Injury: one direction of one flagged joint, by at most 30 degrees.
	var knee := A.Injuries.new()
	knee.joints = 1 << A.KNEE_L
	_expect(_judge(p, _one(A.KNEE_L, -20), knee), 0, 0, "flagged knee bent 20 backwards")
	_expect(_judge(p, _one(A.KNEE_R, -20), knee), 1, 0, "the other knee bent 20 backwards")
	_expect(_judge(p, _one(A.KNEE_L, -39), knee), 0, 0, "flagged knee 29 past its stop")
	_expect(_judge(p, _one(A.KNEE_L, -50), knee), 1, 0, "flagged knee 40 past its stop")
	_expect(_judge(p, _one(A.KNEE_L, -20, 15), knee), 1, 0, "flagged knee past its stops in two directions")
	_expect(_judge(p, _one(A.KNEE_L, 0, 30), knee), 0, 0, "flagged knee bent 30 sideways")
	# The text stays short however bad the pose, and NaN never passes.
	_rng.seed = 3
	r = _judge(p, _wild())
	check(r.errors > A.Report.MAX_LINES and r.text.count("\n") == A.Report.MAX_LINES, "a wild pose: %d errors, %d lines" % [r.errors, r.text.count("\n")])
	check(A.validate(p, _one(A.KNEE_L, NAN), null, 0.0, null, false, false).errors > 0, "a non-finite angle is an error")


func _move(p: BodyParams, from: HumanAnatomy.Angles, to: HumanAnatomy.Angles, dt: float, inj: HumanAnatomy.Injuries = null) -> HumanAnatomy.Report:
	return A.validate(p, A.measure(p, _fk(p, to)), A.measure(p, _fk(p, from)), dt, inj, false, false)


func test_speeds() -> void:
	var p: BodyParams = _body()
	var dt: float = 1.0 / 24.0
	var cap: float = 1630.0 * dt   # degrees per frame at the knee's measured cap
	var a: HumanAnatomy.Angles = _one(A.KNEE_R, 20)
	var c: HumanAnatomy.Angles = _one(A.KNEE_R, 20 + 1.2 * cap)
	var r: HumanAnatomy.Report = _move(p, a, c, dt)
	_expect(r, 1, 0, "knee at 1.2 x cap")
	check_near(r.speed[A.KNEE_R], 1.2, 1e-4, "right knee speed fraction")
	check_near(r.speed[A.KNEE_L], 0.0, 1e-4, "left knee speed fraction")
	_expect(_move(p, a, _one(A.KNEE_R, 20 + 0.9 * cap), dt), 0, 0, "knee at 0.9 x cap")
	_expect(_move(p, c, a, dt), 1, 0, "knee extending at 1.2 x cap")
	# A placeholder cap gives a warning: knee rotation, 290 deg/s.
	_expect(_move(p, _one(A.KNEE_L, 60, 0, -10), _one(A.KNEE_L, 60, 0, 10), 20.0 / 400), 0, 1, "knee rotating at 400 deg/s")
	_expect(_move(p, _one(A.KNEE_L, 60, 0, -10), _one(A.KNEE_L, 60, 0, 10), 20.0 / 250), 0, 0, "knee rotating at 250 deg/s")
	# No data, no test: the elbow's sideways bend has no cap.
	_expect(_move(p, _one(A.ELBOW_L, 0, -2), _one(A.ELBOW_L, 0, 2), 4.0 / 2000), 0, 0, "elbow sideways rate has no cap")
	# Twist speed is spin about the bone's axis, so a bent elbow swept sideways spins.
	r = _move(p, _one(A.ELBOW_L, 30, -2), _one(A.ELBOW_L, 30, 2), 4.0 / 20000)
	check(r.errors == 0 and r.warnings == 1 and r.text.contains("pronation"), "bent elbow swept sideways: %d warnings\n%s" % [r.warnings, r.text])
	# Lumbar and thoracic share the trunk's caps: 250 deg/s each is 500 together.
	var bent: HumanAnatomy.Angles = _one(A.LUMBAR, 10)
	_put(bent, A.THORACIC, 10)
	_expect(_move(p, A.Angles.new(), bent, 10.0 / 250), 1, 0, "trunk flexing at 500 deg/s")
	_expect(_move(p, A.Angles.new(), _one(A.LUMBAR, 10), 10.0 / 250), 0, 0, "lumbar alone at 250 deg/s")
	_expect(_move(p, _one(A.HIP_R, 0), _one(A.HIP_R, 20), 20.0 / 1000), 1, 0, "hip flexing at 1000 deg/s")
	_expect(_move(p, _one(A.HIP_R, 0), _one(A.HIP_R, 20), 20.0 / 700), 0, 0, "hip flexing at 700 deg/s")
	_expect(_move(p, _one(A.SHOULDER_L, 0, 20), _one(A.SHOULDER_L, 0, 40), 20.0 / 1000), 0, 1, "shoulder abducting at 1000 deg/s")
	# The caps are muscle limits: a passive body or a failed joint is not judged.
	var limp := A.Injuries.new()
	limp.passive = true
	_expect(_move(p, a, c, dt, limp), 0, 0, "passive body")
	var knee := A.Injuries.new()
	knee.joints = 1 << A.KNEE_R
	_expect(_move(p, a, c, dt, knee), 0, 0, "failed knee")
	var other := A.Injuries.new()
	other.joints = 1 << A.KNEE_L
	_expect(_move(p, a, c, dt, other), 1, 0, "the other knee's flag does not excuse this one")
