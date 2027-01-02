extends TestCase
## The walk against measured human gait (GaitData): key points of a stride at
## 1.3 m/s, the data at 0.8 and 1.8 m/s, symmetry, contacts that hold still.

const A := preload("res://people/human_anatomy.gd")
const FINE: float = 1.0 / 1000.0
## Knee, foot pitch and ankle against the data at 0.8 and 1.8 m/s, degrees.
## The subjects' own spread is about 5 to 6 degrees at these joints, and a
## rigid sole and leg cannot repeat all three angles at once.
const TOLERANCE: float = 6.0


## One stride of the left leg, sampled every FINE seconds from its footfall.
class Stride:
	var knee := PackedFloat32Array()
	var ankle := PackedFloat32Array()
	var pitch := PackedFloat32Array()   # toes up
	var other := PackedFloat32Array()   # knee of the right leg
	var planted := PackedByteArray()
	var slip: float = 0.0
	var bone: float = 0.0

	func at(x: PackedFloat32Array, percent: float) -> float:
		return x[clampi(roundi(percent * 0.01 * x.size()), 0, x.size() - 1)]

	## Extreme value and where it is, per cent of the stride.
	func peak(x: PackedFloat32Array, from: float, to: float, highest: bool) -> Vector2:
		var best := Vector2(-INF if highest else INF, 0.0)
		for i: int in range(int(from * 0.01 * x.size()), int(to * 0.01 * x.size())):
			if (x[i] > best.x) == highest:
				best = Vector2(x[i], 100.0 * i / x.size())
		return best


func _walker(kind: String, speed: float) -> HumanPose:
	var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical(kind)))
	pose.activity = HumanPose.ACT_WALK
	pose.snap(Vector3.ZERO, 0.0)
	for i: int in 300:
		_advance(pose, speed, 1.0 / 60.0)
	return pose


func _advance(pose: HumanPose, speed: float, dt: float) -> void:
	pose.pos.z += speed * dt
	pose.update(dt)


## The planted foot's fixed point: the heel while the toes are up, else the ball.
static func _contact(pose: HumanPose, side: int) -> Vector3:
	if pose.feet[side].pitch >= 0.0:
		return pose.ball_world(side)
	var f: HumanPose.Foot = pose.feet[side]
	var back: float = pose.p.heel_back + 0.008 * pose.p.foot_len / 0.26
	return f.ankle + Basis(Vector3.UP, f.yaw) * (Basis(Vector3.RIGHT, f.pitch) * Vector3(0.0, -pose.ankle_h, -back))


func _stride(kind: String, speed: float) -> Stride:
	var pose: HumanPose = _walker(kind, speed)
	var out := Stride.new()
	var was: bool = true
	var started: bool = false
	var held := Vector3.INF
	var toes_up: bool = false
	for i: int in 4000:
		_advance(pose, speed, FINE)
		var f: HumanPose.Foot = pose.feet[0]
		if f.planted and not was:
			if started:
				return out
			started = true
			held = Vector3.INF
		was = f.planted
		if not started:
			continue
		var g: Array[Transform3D] = pose.fk()
		var q: HumanAnatomy.Angles = A.measure(pose.p, g)
		out.knee.append(rad_to_deg(q.flex(A.KNEE_L)))
		out.other.append(rad_to_deg(q.flex(A.KNEE_R)))
		out.ankle.append(rad_to_deg(q.flex(A.KNEE_L + 1)))
		out.pitch.append(-rad_to_deg(f.pitch))
		out.planted.append(1 if f.planted else 0)
		for b: int in [HumanSkeleton.L_LOWER_LEG, HumanSkeleton.L_FOOT, HumanSkeleton.R_LOWER_LEG, HumanSkeleton.R_FOOT]:
			out.bone = maxf(out.bone, absf(g[b].origin.distance_to(g[HumanSkeleton.PARENTS[b]].origin) - pose.off[b].length()))
		if f.planted:
			var c: Vector3 = _contact(pose, 0)
			if held.is_finite() and toes_up == (f.pitch < 0.0):
				out.slip = maxf(out.slip, c.distance_to(held))
			else:   # the contact moves from the heel to the ball while the sole is flat
				held = c
				toes_up = f.pitch < 0.0
	check(false, "%s at %.1f m/s: no complete stride" % [kind, speed])
	return out


func _within(who: String, what: String, x: float, lo: float, hi: float) -> void:
	print("    %s: %s %.1f (%.0f to %.0f)" % [who, what, x, lo, hi])
	check(x >= lo and x <= hi, "%s: %s %.1f, expected %.0f to %.0f" % [who, what, x, lo, hi])


func test_key_points_at_normal_speed() -> void:
	for kind: String in ["male", "female"]:
		var s: Stride = _stride(kind, 1.3)
		if s.knee.is_empty():
			continue
		_within(kind, "knee at heel strike", s.knee[0], 0.0, 6.0)
		var x: Vector2 = s.peak(s.knee, 0.0, 30.0, true)
		_within(kind, "stance knee peak", x.x, 10.0, 20.0)
		_within(kind, "stance knee peak at %", x.y, 10.0, 18.0)
		_within(kind, "late-stance knee minimum", s.peak(s.knee, 25.0, 55.0, false).x, 0.0, 8.0)
		x = s.peak(s.knee, 60.0, 90.0, true)
		_within(kind, "swing knee peak", x.x, 55.0, 68.0)
		_within(kind, "swing knee peak at %", x.y, 68.0, 78.0)
		x = s.peak(s.ankle, 30.0, 60.0, true)
		_within(kind, "ankle dorsiflexion peak", x.x, 9.0, 17.0)
		_within(kind, "ankle dorsiflexion peak at %", x.y, 40.0, 50.0)
		_within(kind, "foot pitch at heel strike", s.pitch[0], 15.0, 25.0)
		_within(kind, "toe-off at %", 100.0 * s.planted.find(0) / s.planted.size(), 60.0, 64.0)


func test_slow_and_fast_walk_follow_the_data() -> void:
	for kind: String in ["male", "female"]:
		for speed: float in [0.8, 1.8]:
			var s: Stride = _stride(kind, speed)
			if s.knee.is_empty():
				continue
			for percent: float in [0.0, 16.0, 60.0]:
				var got := Vector3(s.at(s.knee, percent), s.at(s.pitch, percent), s.at(s.ankle, percent))
				var data := Vector3(GaitData.walk(GaitData.Walk.KNEE, speed, percent * 0.01),
						GaitData.walk(GaitData.Walk.FOOT_PITCH, speed, percent * 0.01), GaitData.walk(GaitData.Walk.ANKLE, speed, percent * 0.01))
				var off: Vector3 = (got - data).abs()
				var line: String = "%s %.1f m/s at %.0f %%: knee %.1f (data %.1f), foot pitch %.1f (%.1f), ankle %.1f (%.1f)" % [kind, speed, percent, got.x, data.x, got.y, data.y, got.z, data.z]
				print("    " + line)
				check(off[off.max_axis_index()] <= TOLERANCE, line)


func test_contacts_hold_and_bones_keep_their_length() -> void:
	for kind: String in ["male", "female", "child", "elder"]:
		var s: Stride = _stride(kind, 1.3)
		check(s.slip < 0.001, "%s: planted contact moves %.2f mm" % [kind, s.slip * 1000.0])
		check(s.bone < 1e-4, "%s: leg bones change length by %.3f mm" % [kind, s.bone * 1000.0])


## Half a stride later the right leg repeats the left one.
func test_left_and_right_mirror() -> void:
	for kind: String in ["male", "female", "child", "elder"]:
		var s: Stride = _stride(kind, 1.3)
		var worst: float = 0.0
		for i: int in s.knee.size():
			worst = maxf(worst, absf(s.at(s.knee, 100.0 * i / s.knee.size()) - s.at(s.other, fposmod(100.0 * i / s.knee.size() + 50.0, 100.0))))
		check(worst < 2.0, "%s: left and right knee differ by %.2f deg half a stride apart" % [kind, worst])


func test_same_walker_same_pose() -> void:
	var a: HumanPose = _walker("female", 1.3)
	var b: HumanPose = _walker("female", 1.3)
	var same: bool = a.hips_pos == b.hips_pos
	for i: int in a.rot.size():
		same = same and a.rot[i] == b.rot[i]
	check(same, "two walkers built alike pose identically")


## The fitted curves keep to the measured table they stand for.
func test_curves_at_the_measured_speeds() -> void:
	for row: Array in [[0.0, GaitData.Walk.THIGH, 16.7, 19.4, 22.6], [0.6, GaitData.Walk.THIGH, -14.6, -14.9, -16.8],
			[0.16, GaitData.Walk.KNEE, 4.5, 14.3, 19.9], [0.6, GaitData.Walk.KNEE, 21.3, 29.4, 33.8],
			[0.0, GaitData.Walk.FOOT_PITCH, 18.7, 22.9, 26.9], [0.6, GaitData.Walk.FOOT_PITCH, -30.2, -48.3, -61.7],
			[0.16, GaitData.Walk.ANKLE, 0.3, 3.4, 5.1], [0.6, GaitData.Walk.ANKLE, 2.3, -7.1, -13.1]]:
		for k: int in 3:
			check_near(GaitData.walk(row[1], GaitData.WALK_SPEED[k], row[0]), row[2 + k], 1.7, "signal %d at %.2f of the stride, %.1f m/s" % [row[1], row[0], GaitData.WALK_SPEED[k]])
