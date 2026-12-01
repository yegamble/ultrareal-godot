class_name HumanPose
extends RefCounted
## Procedural animation of one character, driven by where the person is (the
## interpolated support point from the core), which way they face, how fast
## they move and what they do (NpcBatch activity). Two evaluation modes:
##
## [method update] (near tier, player body): full pose for HumanRig. Feet are
##   planted in the world: a stance foot never moves (its anchor is fixed
##   until lift-off), the swing foot flies to a landing point predicted from
##   the travel direction, legs are solved with two-bone IK toward the feet,
##   the pelvis height is limited by what the stance legs can reach (this is
##   what produces the vertical "compass gait" bob) and the heel of a trailing
##   foot rises about the ball of the foot as far as needed to stay reachable.
##   The gait phase advances with the distance actually travelled, so the
##   walk cycle's cadence is speed / stride by construction.
## [method update_crowd] (mid tier): the same gait as an analytic sagittal
##   cycle (thigh/knee angles for the crowd shader), no world planting.
##
## Stride follows a dimensionless power law fitted to adult walking data
## (stride/leg = 2.55 (v / sqrt(g leg))^0.56: 1.1 m at 0.8 m/s, 1.5 m at
## 1.4 m/s for a 0.9 m leg), limited by leg reach; duty factor 0.62 walking,
## 0.3 running.

const ACT_IDLE: int = 0
const ACT_WALK: int = 1
const ACT_SIT: int = 2
const ACT_SLEEP: int = 3
const ACT_WORK: int = 4
const ACT_TALK: int = 5
const ACT_DISTRESS: int = 6
## Client-only activities of the player body.
const ACT_RUN: int = 20
const ACT_JUMP: int = 21
const ACT_CROUCH: int = 22
const ACT_SWIM: int = 23

const REACT_NONE: int = 0
const REACT_STOP: int = 1
const REACT_STUMBLE: int = 2

const ACTIVITY_NAMES: PackedStringArray = ["idle", "walking", "sitting", "sleeping", "working", "talking", "distressed"]
const G: float = 9.81

class Foot:
	var side: float = 1.0
	var planted: bool = true
	var anchor := Vector3.ZERO     # flat-foot ankle position (world-local)
	var yaw: float = 0.0
	var pitch: float = 0.0         # + heel up about the ball
	var swing_from := Vector3.ZERO
	var swing_from_yaw: float = 0.0
	var swing_from_pitch: float = 0.0
	var timed: bool = false        # settle step (time driven)
	var u: float = 0.0             # swing progress
	var ankle := Vector3.ZERO      # current ankle (world-local), output
	var target := Vector3.ZERO     # swing target (world-local)

var p: BodyParams
var off: PackedVector3Array
var joints: PackedVector3Array
var l_thigh: float
var l_shin: float
var leg_len: float
var ankle_h: float
var ball_vec := Vector3.ZERO      # ankle -> ball (rest, left foot frame)
var rest_thigh_dir: Array[Vector3] = [Vector3.DOWN, Vector3.DOWN]
var rest_shin_dir: Array[Vector3] = [Vector3.DOWN, Vector3.DOWN]

# --- outputs ---
var rot: Array[Quaternion] = []
var hips_pos := Vector3.ZERO
var root := Transform3D.IDENTITY
## Crowd outputs: thigh angle from vertical (forward +) and knee flexion per
## side, arm bias (shoulder flexion added to both arms).
var crowd_hip_l: float = 0.0
var crowd_knee_l: float = 0.0
var crowd_hip_r: float = 0.0
var crowd_knee_r: float = 0.0
var crowd_arm: float = 0.0
var crowd_root := Transform3D.IDENTITY

# --- inputs (set by the driver every frame) ---
var pos := Vector3.ZERO          # support point (feet / seat / mattress), world-local
var heading: float = 0.0
var activity: int = ACT_IDLE
var floor_y: float = 0.0         # floor or ground under the body
var seated_by_height: bool = false
var lie_yaw: float = 0.0         # direction the head points when lying (yaw of the head end)
var move_dir_override := Vector3.ZERO   # player: travel direction (else heading)
var look_at_dir := Vector3.ZERO  # optional world direction to look toward
var ground: Object               # foot_ground(x, z, y_hint) -> float
var crouch: float = 0.0          # player: 0..1
var airborne: bool = false       # player jumping / falling
var vertical_speed: float = 0.0

# --- state ---
var feet: Array[Foot] = []
var phase: float = 0.0
var stride: float = 1.2
var speed: float = 0.0
var travelled: float = 0.0
var w_sit: float = 0.0
var w_lie: float = 0.0
var w_walk: float = 0.0
var w_run: float = 0.0
var t: float = 0.0
var reaction: int = REACT_NONE
var react_t: float = 0.0
var react_dir := Vector3.ZERO
var stat_ik_clamped: int = 0
## Updates whose inputs or state were non-finite and that reset the pose
## (verification-2 finding 6; docs/reports/ui-robustness.md).
var stat_nonfinite_resets: int = 0
## Foot plants so far (the driver plays a footstep when it changes).
var steps: int = 0
var last_step := Vector3.ZERO
var _heading_s: float = 0.0
var _last_pos := Vector3.ZERO
var _has_last: bool = false
var _pelvis_h: float = 0.9
var _look_yaw: float = 0.0
var _look_target: float = 0.0
var _look_timer: float = 0.0
var _gest: float = 0.0
var _gest_target: float = 0.0
var _gest_side: float = 1.0
var _gest_timer: float = 0.0
var _seed_f: float = 0.0
var _settling: bool = false
var _was_airborne: bool = false
var _crowd_act: int = -1
var _crowd_y: float = 0.0
var _crowd_settled: bool = false
var _still_t: float = 0.0
var _lie_basis := Basis.IDENTITY
var _good_pos := Vector3.ZERO
var _has_good: bool = false
# smoothed pose scalars
var _s := PackedFloat32Array()
enum S { SPINE_P, CHEST_P, CHEST_Y, HEAD_P, ARM_L_P, ARM_R_P, ARM_L_R, ARM_R_R, ELB_L, ELB_R, LEAN, ARM_FWD, COUNT }


func _init(params: BodyParams) -> void:
	p = params
	joints = HumanSkeleton.joints(p)
	off = HumanSkeleton.rest_offsets(joints)
	rot.resize(HumanSkeleton.BONE_COUNT)
	for i: int in HumanSkeleton.BONE_COUNT:
		rot[i] = Quaternion.IDENTITY
	l_thigh = joints[HumanSkeleton.L_UPPER_LEG].distance_to(joints[HumanSkeleton.L_LOWER_LEG])
	l_shin = joints[HumanSkeleton.L_LOWER_LEG].distance_to(joints[HumanSkeleton.L_FOOT])
	leg_len = l_thigh + l_shin
	ankle_h = joints[HumanSkeleton.L_FOOT].y
	ball_vec = joints[HumanSkeleton.L_TOES] - joints[HumanSkeleton.L_FOOT]
	for side: int in 2:
		var b: int = HumanSkeleton.L_UPPER_LEG if side == 0 else HumanSkeleton.R_UPPER_LEG
		rest_thigh_dir[side] = (joints[b + 1] - joints[b]).normalized()
		rest_shin_dir[side] = (joints[b + 2] - joints[b + 1]).normalized()
	for side: int in 2:
		var f := Foot.new()
		f.side = 1.0 if side == 0 else -1.0
		feet.append(f)
	_s.resize(S.COUNT)
	_seed_f = float(p.seed % 1000) / 1000.0
	_pelvis_h = p.hip_y
	stride = leg_len * 1.4


## Places the character without any transition (entered / teleported).
func snap(world_pos: Vector3, yaw: float) -> void:
	pos = world_pos
	if world_pos.is_finite():
		_good_pos = world_pos
		_has_good = true
	heading = yaw
	_heading_s = yaw
	_last_pos = world_pos
	_has_last = true
	speed = 0.0
	var b := Basis(Vector3.UP, yaw)
	for f: Foot in feet:
		f.planted = true
		f.timed = false
		f.pitch = 0.0
		f.yaw = yaw
		var gy: float = _ground(world_pos + b * Vector3(f.side * p.hip_x, 0.0, 0.0), world_pos.y)
		f.anchor = Vector3(world_pos.x, gy + ankle_h, world_pos.z) + b * Vector3(f.side * p.hip_x * 1.05, 0.0, -0.01)
		f.ankle = f.anchor
	var sit: bool = _wants_sit()
	w_sit = 1.0 if sit else 0.0
	w_lie = 1.0 if activity == ACT_SLEEP else 0.0
	w_walk = 0.0
	_pelvis_h = p.hip_y
	_settling = true


func _ground(at: Vector3, hint: float) -> float:
	if ground != null:
		var g: float = ground.call(&"foot_ground", at.x, at.z, hint)
		if not is_nan(g):
			return g
	return floor_y


func _wants_sit() -> bool:
	return activity == ACT_SIT or activity == ACT_WORK or (activity == ACT_TALK and seated_by_height)


## Stride (m) for speed v (m/s), from the fitted power law, limited by reach.
func stride_for(v: float) -> float:
	var vh: float = v / sqrt(G * leg_len)
	var s: float = 2.55 * pow(maxf(vh, 0.05), 0.56) * leg_len
	var run: float = smoothstep(2.0, 3.2, v)
	# Running: cadence capped near 2.9 steps/s (1.45 cycles/s).
	s = lerpf(s, maxf(s, v / 1.45), run)
	var cap: float = leg_len * lerpf(1.7, 3.9, run)
	return clampf(s, leg_len * 0.5, cap)


static func duty_for(v: float) -> float:
	return lerpf(0.62, 0.27, smoothstep(2.0, 3.2, v))


func react(kind: int, from_dir: Vector3, duration: float = -1.0) -> void:
	if kind == REACT_STOP and reaction == REACT_STUMBLE and react_t > 0.3:
		return
	reaction = kind
	react_dir = Vector3(from_dir.x, 0.0, from_dir.z).normalized()
	react_t = duration if duration > 0.0 else (1.3 if kind == REACT_STUMBLE else 0.9)


func _smooth(i: int, target: float, rate: float, dt: float) -> void:
	_s[i] = lerpf(_s[i], target, 1.0 - exp(-rate * dt))


# --- near tier ------------------------------------------------------------------------------

func update(dt: float) -> void:
	if not _sanitize_inputs():
		return
	dt = clampf(dt, 0.0, 0.1) if is_finite(dt) else 0.0
	_update(dt)
	# Recovery guard: the pose carries state from frame to frame (feet,
	# pelvis height, smoothed angles, last position), so one non-finite value
	# would stay forever. Anything non-finite after an update resets it.
	if not is_finite_pose():
		stat_nonfinite_resets += 1
		if stat_nonfinite_resets == 1:
			push_warning("HumanPose: non-finite pose, reset (pos %s heading %f floor %f)" % [pos, heading, floor_y])
		_reset_state()
	_good_pos = pos
	_has_good = true


## Replaces non-finite inputs by the last good values (a non-finite position
## with no good one yet skips the frame). Returns false to skip.
func _sanitize_inputs() -> bool:
	if not pos.is_finite():
		if not _has_good:
			return false
		pos = _good_pos
	if not is_finite(heading):
		heading = _heading_s if is_finite(_heading_s) else 0.0
	if not is_finite(floor_y):
		floor_y = pos.y
	if not is_finite(crouch):
		crouch = 0.0
	if not is_finite(vertical_speed):
		vertical_speed = 0.0
	if not move_dir_override.is_finite():
		move_dir_override = Vector3.ZERO
	if not look_at_dir.is_finite():
		look_at_dir = Vector3.ZERO
	return true


## True when every output and all state carried to the next frame is finite.
func is_finite_pose() -> bool:
	if not (hips_pos.is_finite() and root.is_finite() and _last_pos.is_finite()):
		return false
	for q: Quaternion in rot:
		if not q.is_finite():
			return false
	for f: Foot in feet:
		if not (f.ankle.is_finite() and f.anchor.is_finite() and f.target.is_finite() and f.swing_from.is_finite()):
			return false
		if not (is_finite(f.yaw) and is_finite(f.pitch) and is_finite(f.u) and is_finite(f.swing_from_yaw) and is_finite(f.swing_from_pitch)):
			return false
	for v: float in [speed, stride, phase, w_sit, w_lie, w_walk, w_run, _pelvis_h, _heading_s, _look_yaw, _look_target, _gest, t, react_t]:
		if not is_finite(v):
			return false
	for v: float in _s:
		if not is_finite(v):
			return false
	return react_dir.is_finite()


## Back to a standing pose at the (finite) current position.
func _reset_state() -> void:
	if not pos.is_finite():
		pos = _good_pos if _has_good else Vector3.ZERO
	if not is_finite(heading):
		heading = 0.0
	if not is_finite(floor_y):
		floor_y = pos.y
	_s.fill(0.0)
	for i: int in rot.size():
		rot[i] = Quaternion.IDENTITY
	phase = 0.0
	stride = leg_len * 1.4
	w_run = 0.0
	_look_yaw = 0.0
	_look_target = 0.0
	_gest = 0.0
	_gest_target = 0.0
	t = 0.0 if not is_finite(t) else t
	reaction = REACT_NONE
	react_t = 0.0
	react_dir = Vector3.ZERO
	_was_airborne = false
	for f: Foot in feet:
		f.swing_from_yaw = 0.0
		f.swing_from_pitch = 0.0
		f.u = 0.0
		f.target = Vector3.ZERO
		f.swing_from = Vector3.ZERO
	snap(pos, heading)
	w_sit = 0.0
	hips_pos = Vector3(0.0, p.hip_y, 0.0)
	root = Transform3D(Basis(Vector3.UP, heading), Vector3(pos.x, floor_y, pos.z))


func _update(dt: float) -> void:
	t += dt
	if reaction != REACT_NONE:
		react_t -= dt
		if react_t <= 0.0:
			reaction = REACT_NONE
	# Travel since the last frame drives the gait.
	var d := Vector3.ZERO
	if _has_last:
		d = Vector3(pos.x - _last_pos.x, 0.0, pos.z - _last_pos.z)
	_last_pos = pos
	_has_last = true
	var ds: float = d.length()
	if ds > 2.0:
		snap(pos, heading)
		ds = 0.0
	var inst_v: float = ds / maxf(dt, 1e-4)
	speed = lerpf(speed, inst_v, 1.0 - exp(-dt / 0.25)) if dt > 0.0 else speed
	_heading_s = lerp_angle(_heading_s, heading, 1.0 - exp(-dt * (7.0 if speed > 0.3 else 4.0)))
	var sit_t: float = 1.0 if _wants_sit() else 0.0
	if activity == ACT_WALK or activity == ACT_IDLE:
		sit_t = clampf((pos.y - floor_y - 0.14) / 0.3, 0.0, 1.0) if not airborne else 0.0
	w_sit = lerpf(w_sit, sit_t, 1.0 - exp(-dt * 3.5))
	w_lie = lerpf(w_lie, 1.0 if activity == ACT_SLEEP else 0.0, 1.0 - exp(-dt * 2.0))
	var moving: bool = speed > 0.12 and ds > 0.0
	w_walk = lerpf(w_walk, 1.0 if moving else 0.0, 1.0 - exp(-dt * 6.0))
	w_run = lerpf(w_run, smoothstep(2.0, 3.2, speed), 1.0 - exp(-dt * 4.0))
	var target_stride: float = stride_for(maxf(speed, 0.3))
	stride = lerpf(stride, target_stride, 1.0 - exp(-dt * 3.0))
	var beta: float = duty_for(speed)
	var fwd: Vector3 = move_dir_override if move_dir_override.length_squared() > 0.01 else Vector3(sin(_heading_s), 0.0, cos(_heading_s))
	if ds > 1e-5:
		fwd = fwd.lerp(d / ds, 0.5).normalized()
	var body_b := Basis(Vector3.UP, _heading_s)
	# --- feet ---
	if airborne:
		# Jumping / falling: legs tucked under the body, feet follow it.
		_was_airborne = true
		for f: Foot in feet:
			f.planted = false
			f.timed = false
			var tuck: float = clampf(0.08 + 0.04 * signf(vertical_speed), 0.04, 0.14) * p.height / 1.75
			f.ankle = pos + body_b * Vector3(f.side * p.hip_x, ankle_h + tuck, 0.06 * f.side + 0.02)
			f.yaw = _heading_s
			f.pitch = 0.15
			f.swing_from = f.ankle
			f.target = f.ankle
		_settling = true
	elif _was_airborne:
		_was_airborne = false
		for f: Foot in feet:
			f.target = Vector3(f.ankle.x, _ground(f.ankle, pos.y) + ankle_h, f.ankle.z)
			_land(f)
	elif moving and w_lie < 0.5:
		if _settling:
			_settling = false
			# Resume: the foot further behind is the next to lift.
			var behind_l: float = (feet[0].anchor - pos).dot(fwd)
			var behind_r: float = (feet[1].anchor - pos).dot(fwd)
			phase = beta if behind_l < behind_r else beta - 0.5
		_still_t = 0.0
		var prev_phase: float = phase
		phase += ds / maxf(stride, 0.2)
		for f: Foot in feet:
			var off_ph: float = 0.0 if f.side > 0.0 else 0.5
			var psi_prev: float = fposmod(prev_phase + off_ph, 1.0)
			var psi: float = fposmod(phase + off_ph, 1.0)
			var wrapped: bool = psi < psi_prev or (psi_prev >= beta and psi < beta)
			var lat: Vector3 = body_b * Vector3(f.side * p.hip_x * 0.95, 0.0, 0.0)
			var hip_ahead: float = beta * stride * 0.5
			if psi < beta:
				if not f.planted and (wrapped or f.u > 0.5):
					_land(f)
			else:
				if f.planted:
					_lift(f)
				var u: float = (psi - beta) / (1.0 - beta)
				var remaining: float = (1.0 - psi) * stride
				var tgt: Vector3 = pos + fwd * (remaining + hip_ahead) + lat
				tgt.y = _ground(tgt, pos.y) + ankle_h
				f.target = tgt
				f.u = u
				f.timed = false
	else:
		_still_t += dt
		if _still_t > 0.12:
			_settling = true
		_settle_feet(dt, body_b)
	for f: Foot in feet:
		if not f.planted and not airborne:
			_swing_pose(f, beta)
	# --- pelvis and root ---
	var s: float = p.height / 1.75
	var stand_h: float = p.hip_y - 0.004 * s
	var walk_h: float = p.hip_y * lerpf(0.985, 0.965, w_run)
	var h_des: float = lerpf(stand_h, walk_h, w_walk)
	h_des = lerpf(h_des, p.hip_y * 0.62, crouch)
	var support_y: float = floor_y
	var stand_root := Transform3D(body_b, Vector3(pos.x, support_y, pos.z))
	# Pelvis offset (skeleton space) before reach limits.
	var sway: float = 0.0
	var pelvis_yaw: float = 0.0
	var pelvis_roll: float = 0.0
	var bob: float = 0.0
	if w_walk > 0.01:
		var c: float = cos(TAU * phase)
		pelvis_yaw = -0.07 * c * w_walk * (1.0 - w_run * 0.5)
		pelvis_roll = 0.035 * cos(TAU * (phase - beta * 0.5) ) * w_walk * (1.0 - w_run)
		sway = 0.018 * s * cos(TAU * (phase - beta * 0.5)) * w_walk * (1.0 - w_run)
		if w_run > 0.01:
			bob = 0.05 * s * w_run * maxf(0.0, sin(TAU * 2.0 * (phase - beta * 0.5)))
	var idle: float = (1.0 - w_walk) * (1.0 - w_sit) * (1.0 - w_lie)
	if idle > 0.01:
		var ws: float = sin(TAU * t / (6.5 + 3.0 * _seed_f) + _seed_f * 9.0)
		var fast: float = 1.0 if activity == ACT_DISTRESS else 0.0
		ws = lerpf(ws, sin(TAU * t / 1.6), fast)
		sway += 0.022 * s * ws * idle
		pelvis_roll += -0.03 * ws * idle
	var hp := Vector3(sway, h_des + bob, -0.005 * s)
	var q_hips := Quaternion(Vector3.UP, pelvis_yaw) * Quaternion(Vector3.BACK, pelvis_roll)
	# Stance feet: heel rise about the ball as far as the leg needs to reach.
	if w_sit < 0.5 and w_lie < 0.5:
		for f: Foot in feet:
			if f.planted:
				var leg_off: Vector3 = off[HumanSkeleton.L_UPPER_LEG if f.side > 0.0 else HumanSkeleton.R_UPPER_LEG]
				_stance_pose(f, stand_root * (hp + q_hips * leg_off))
	# Reach limit from the stance feet (skeleton space).
	var inv_root: Transform3D = stand_root.affine_inverse()
	var limit: float = INF
	for f: Foot in feet:
		if not f.planted and f.u < 0.92:
			continue
		var ak: Vector3 = inv_root * f.ankle
		var hj: Vector3 = Vector3(hp.x, 0.0, hp.z) + q_hips * off[HumanSkeleton.L_UPPER_LEG if f.side > 0.0 else HumanSkeleton.R_UPPER_LEG]
		var hz: float = Vector2(ak.x - hj.x, ak.z - hj.z).length()
		var lr: float = leg_len * 0.997
		if hz < lr:
			limit = minf(limit, ak.y + sqrt(lr * lr - hz * hz) - (hj.y))
	var sitting: float = w_sit * (1.0 - w_lie)
	var hpy: float = minf(hp.y, limit) if sitting < 0.5 else hp.y
	_pelvis_h = lerpf(_pelvis_h, hpy, 1.0 - exp(-dt * 25.0))
	hp.y = minf(_pelvis_h, hpy if sitting < 0.5 else INF)
	if airborne:
		hp.y = h_des
	# Sitting: pelvis on the seat, slightly behind the seat point.
	var seat_h: float = pos.y - floor_y
	var sit_hp := Vector3(0.0, seat_h + 0.095 * s, -0.04 * s)
	hips_pos = hp.lerp(sit_hp, sitting)
	var q_sit_pelvis := Quaternion(Vector3.RIGHT, -0.12)
	q_hips = q_hips.slerp(q_sit_pelvis, sitting)
	# Lying: whole body rotated onto its back, head toward lie_yaw.
	var lie_b := Basis(Vector3.UP, lie_yaw) * Basis(Vector3.RIGHT, -PI * 0.5)
	var back_d: float = p.chest_d * 0.5 + 0.005
	var head_dir := Vector3(-sin(lie_yaw), 0.0, -cos(lie_yaw))
	var lie_origin: Vector3 = Vector3(pos.x, pos.y + back_d, pos.z) - head_dir * (p.height * 0.48)
	if w_lie > 0.001:
		var lr := Transform3D(lie_b, lie_origin)
		root = Transform3D(Basis(stand_root.basis.get_rotation_quaternion().slerp(lr.basis.get_rotation_quaternion(), w_lie)), stand_root.origin.lerp(lr.origin, w_lie))
		hips_pos = hips_pos.lerp(Vector3(0.0, p.hip_y, 0.0), w_lie)
		q_hips = q_hips.slerp(Quaternion.IDENTITY, w_lie)
	else:
		root = stand_root
	rot[HumanSkeleton.HIPS] = q_hips
	# --- upper body ---
	_upper_body(dt, beta)
	# --- legs ---
	var inv: Transform3D = root.affine_inverse()
	for side: int in 2:
		var f: Foot = feet[side]
		var ank_w: Vector3 = f.ankle
		var fyaw: float = f.yaw
		var fpitch: float = f.pitch
		# Seated feet: on the floor in front of the seat; raised (dangling)
		# when the legs cannot reach it.
		var seat_ank := Vector3(f.side * p.hip_x * 1.08, ankle_h, l_thigh * 0.85 + 0.02 * s)
		var hip_s: Vector3 = sit_hp + off[HumanSkeleton.L_UPPER_LEG if f.side > 0.0 else HumanSkeleton.R_UPPER_LEG]
		var reach: float = leg_len * 0.97
		var dz: float = seat_ank.z - hip_s.z
		if dz * dz + (hip_s.y - ankle_h) * (hip_s.y - ankle_h) > reach * reach:
			seat_ank.y = hip_s.y - sqrt(maxf(reach * reach - dz * dz, 0.0))
		var lie_ank := Vector3(f.side * p.hip_x * 0.95, ankle_h, -0.01)
		var ank_s: Vector3 = inv * ank_w
		var sk_yaw: float = wrapf(fyaw - _heading_s, -PI, PI)
		if sitting > 0.001:
			ank_s = ank_s.lerp(seat_ank, sitting)
			sk_yaw = lerpf(sk_yaw, f.side * 0.12, sitting)
			fpitch = lerpf(fpitch, 0.0, sitting)
		if w_lie > 0.001:
			ank_s = ank_s.lerp(lie_ank, w_lie)
			sk_yaw = lerpf(sk_yaw, f.side * 0.25, w_lie)
			fpitch = lerpf(fpitch, -0.35, w_lie)
		_solve_leg(side, ank_s, sk_yaw, fpitch)


func _land(f: Foot) -> void:
	f.planted = true
	f.timed = false
	var tg: Vector3 = f.target if f.target != Vector3.ZERO else f.ankle
	f.anchor = Vector3(tg.x, _ground(tg, pos.y) + ankle_h, tg.z)
	f.yaw = _heading_s + f.side * 0.06
	f.pitch = 0.0
	f.ankle = f.anchor
	steps += 1
	last_step = Vector3(f.anchor.x, f.anchor.y - ankle_h, f.anchor.z)


func _lift(f: Foot) -> void:
	f.planted = false
	f.swing_from = f.ankle
	f.swing_from_yaw = f.yaw
	f.swing_from_pitch = f.pitch
	f.u = 0.0


## Planted feet: heel rises about the ball when the trailing leg needs
## reach. Analytic: with w = hip - ball and u(a) = ball -> ankle pitched by a,
## |w - u(a)|^2 <= lr^2  <=>  cos(a - phi) >= k; the smallest a >= 0 is taken.
func _stance_pose(f: Foot, hip_world: Vector3) -> void:
	var b := Basis(Vector3.UP, f.yaw)
	var bv := Vector3(ball_vec.x * f.side, ball_vec.y, ball_vec.z)
	var ball: Vector3 = f.anchor + b * bv
	var lr: float = leg_len * 0.996
	var w: Vector3 = b.transposed() * (hip_world - ball)
	var ux: float = -bv.x
	var h: float = -bv.y
	var fz: float = bv.z
	var c0: float = w.x * ux
	var ca: float = w.y * h - w.z * fz
	var sa: float = w.y * fz + w.z * h
	var r: float = sqrt(ca * ca + sa * sa)
	var a: float = 0.0
	if r > 1e-6:
		var k: float = (w.length_squared() + ux * ux + h * h + fz * fz - lr * lr - 2.0 * c0) / (2.0 * r)
		var phi: float = atan2(sa, ca)
		if k > 1.0:
			a = 0.9
		elif cos(-phi) < k:
			a = clampf(phi - acos(k), 0.0, 0.9)
	f.pitch = lerpf(f.pitch, a, 0.5) if a < f.pitch else a
	var cp: float = cos(f.pitch)
	var sp: float = sin(f.pitch)
	f.ankle = ball + b * Vector3(ux, h * cp + fz * sp, h * sp - fz * cp)


func _swing_pose(f: Foot, beta: float) -> void:
	var u: float = clampf(f.u, 0.0, 1.0)
	var hs: float = smoothstep(0.0, 1.0, u)
	var s: float = p.height / 1.75
	var clear: float = lerpf(0.075, 0.3, w_run) * s
	# Running: the heel kicks up early in the swing.
	var ue: float = lerpf(u, pow(u, 0.7), w_run)
	var lift: float = clear * pow(sin(PI * clampf(ue * 1.08, 0.0, 1.0)), lerpf(0.9, 0.6, w_run))
	var a: Vector3 = f.swing_from.lerp(f.target, hs)
	a.y = lerpf(f.swing_from.y, f.target.y, hs) + lift
	f.ankle = a
	f.yaw = lerp_angle(f.swing_from_yaw, _heading_s + f.side * 0.06, hs)
	# Toes trail early in the swing, rise before contact.
	f.pitch = lerpf(f.swing_from_pitch, 0.0, smoothstep(0.0, 0.4, u)) - 0.22 * smoothstep(0.55, 0.85, u) * (1.0 - smoothstep(0.9, 1.0, u))


## Standing still: step feet that drifted from a comfortable stance.
func _settle_feet(dt: float, body_b: Basis) -> void:
	for f: Foot in feet:
		if not f.planted and f.timed:
			f.u += dt / 0.36
			if f.u >= 1.0:
				_land(f)
	var any_swing: bool = not feet[0].planted or not feet[1].planted
	if any_swing:
		# A walking swing foot that lost its phase: finish it as a settle step.
		for f: Foot in feet:
			if not f.planted and not f.timed:
				f.timed = true
				f.swing_from = f.ankle
				f.swing_from_yaw = f.yaw
				f.swing_from_pitch = f.pitch
				f.u = 0.0
				f.target = _idle_spot(f, body_b)
		return
	if w_sit > 0.5 or w_lie > 0.5 or airborne:
		return
	var worst: Foot = null
	var worst_d: float = 0.0
	for f: Foot in feet:
		var spot: Vector3 = _idle_spot(f, body_b)
		var dd: float = Vector2(spot.x - f.anchor.x, spot.z - f.anchor.z).length() + absf(wrapf(f.yaw - _heading_s, -PI, PI)) * 0.25
		if dd > worst_d:
			worst_d = dd
			worst = f
	if worst != null and worst_d > 0.14:
		_lift(worst)
		worst.timed = true
		worst.target = _idle_spot(worst, body_b)


func _idle_spot(f: Foot, body_b: Basis) -> Vector3:
	var spot: Vector3 = pos + body_b * Vector3(f.side * p.hip_x * 1.12, 0.0, -0.015)
	spot.y = _ground(spot, pos.y) + ankle_h
	return spot


func _upper_body(dt: float, beta: float) -> void:
	var s: float = p.height / 1.75
	var walk: float = w_walk * (1.0 - w_sit)
	var c: float = cos(TAU * phase)
	var amp: float = clampf(speed / 1.4, 0.0, 1.0) * 0.42 * (1.0 + 0.5 * w_run) * (1.15 if p.age < 12.0 else 1.0) * (0.75 if p.age > 70.0 else 1.0)
	var sitting: bool = _wants_sit() or w_sit > 0.5
	# Targets.
	var spine_p: float = 0.02 + 0.06 * w_run * walk + p.stoop * 0.12
	var chest_p: float = 0.0 + p.stoop * 0.16
	var head_p: float = -p.stoop * 0.2
	var arm_l: float = -amp * c * walk
	var arm_r: float = amp * c * walk
	var roll_l: float = 0.05
	var roll_r: float = 0.05
	var elb_l: float = 0.18 + 0.3 * maxf(arm_l, 0.0) + 1.1 * w_run
	var elb_r: float = 0.18 + 0.3 * maxf(arm_r, 0.0) + 1.1 * w_run
	var lean: float = 0.0
	# Breathing.
	var br: float = sin(TAU * t / (3.6 if p.age > 12.0 else 2.4) + _seed_f * 5.0)
	chest_p -= 0.012 * br * (2.0 if activity == ACT_SLEEP else 1.0)
	if sitting:
		spine_p = -0.05
		chest_p = 0.1 + p.stoop * 0.1
		arm_l = 0.42
		arm_r = 0.42
		elb_l = 0.75
		elb_r = 0.75
		roll_l = 0.12
		roll_r = 0.12
	match activity:
		ACT_WORK:
			spine_p = 0.06
			chest_p = 0.14
			head_p = 0.22
			var typing: float = 0.04 * sin(t * 9.0 + _seed_f * 3.0)
			arm_l = 0.62 + typing
			arm_r = 0.62 - typing
			elb_l = 1.25
			elb_r = 1.25
			roll_l = 0.18
			roll_r = 0.18
		ACT_TALK:
			_gesture(dt)
			if _gest_side > 0.0:
				arm_l += _gest * 0.75
				elb_l += _gest * 1.1
			else:
				arm_r += _gest * 0.75
				elb_r += _gest * 1.1
			head_p += 0.05 * sin(t * 2.3 + _seed_f * 7.0)
		ACT_DISTRESS:
			# Hands to the head, then arms crossed, alternating.
			var cyc: float = sin(TAU * t / 9.0 + _seed_f * 4.0)
			var up: float = smoothstep(-0.2, 0.4, cyc)
			arm_l = lerpf(0.9, 2.5, up)
			arm_r = lerpf(0.9, 2.5, up)
			elb_l = lerpf(1.9, 2.3, up)
			elb_r = lerpf(1.9, 2.3, up)
			roll_l = lerpf(-0.25, 0.65, up)
			roll_r = lerpf(-0.25, 0.65, up)
			head_p = 0.25 * (1.0 - up) + 0.05 * sin(t * 5.0)
			chest_p += 0.08
		ACT_SLEEP:
			arm_l = 0.0
			arm_r = 0.0
			elb_l = 0.25
			elb_r = 0.25
			roll_l = 0.18
			roll_r = 0.18
			head_p = 0.0
			spine_p = 0.0
			chest_p = -0.012 * br
	if crouch > 0.01:
		spine_p += 0.35 * crouch
		arm_l += 0.25 * crouch
		arm_r += 0.25 * crouch
	if airborne:
		arm_l = 0.5
		arm_r = 0.5
		roll_l = 0.35
		roll_r = 0.35
		elb_l = 0.9
		elb_r = 0.9
	# Reactions override the upper body.
	var react_w: float = 0.0
	var react_lean: float = 0.0
	if reaction != REACT_NONE:
		var dur: float = 1.3 if reaction == REACT_STUMBLE else 0.9
		var tt: float = 1.0 - react_t / dur
		react_w = smoothstep(0.0, 0.12, tt) * (1.0 - smoothstep(0.65, 1.0, tt))
		if reaction == REACT_STUMBLE:
			react_lean = 0.35 * react_w
			roll_l = lerpf(roll_l, 0.9, react_w)
			roll_r = lerpf(roll_r, 0.9, react_w)
			arm_l = lerpf(arm_l, 0.6, react_w)
			arm_r = lerpf(arm_r, 0.4, react_w)
			elb_l = lerpf(elb_l, 0.6, react_w)
			elb_r = lerpf(elb_r, 0.6, react_w)
		else:
			react_lean = 0.1 * react_w
			arm_l = lerpf(arm_l, 0.35, react_w * 0.6)
			arm_r = lerpf(arm_r, 0.35, react_w * 0.6)
	var rate: float = 6.0
	_smooth(S.SPINE_P, spine_p, rate, dt)
	_smooth(S.CHEST_P, chest_p, rate, dt)
	_smooth(S.HEAD_P, head_p, rate, dt)
	_smooth(S.ARM_L_P, arm_l, 14.0 if walk > 0.5 else rate, dt)
	_smooth(S.ARM_R_P, arm_r, 14.0 if walk > 0.5 else rate, dt)
	_smooth(S.ARM_L_R, roll_l, rate, dt)
	_smooth(S.ARM_R_R, roll_r, rate, dt)
	_smooth(S.ELB_L, elb_l, rate, dt)
	_smooth(S.ELB_R, elb_r, rate, dt)
	_smooth(S.LEAN, react_lean, 10.0, dt)
	# Look around (idle / sitting / talking), toward a direction when given.
	_look_timer -= dt
	if _look_timer <= 0.0:
		_look_timer = 2.0 + 5.0 * fposmod(sin(t * 12.9898 + _seed_f * 78.233) * 43758.5453, 1.0)
		var r: float = fposmod(sin(t * 4.1414 + _seed_f * 17.0) * 9631.17, 1.0) * 2.0 - 1.0
		_look_target = r * (0.7 if w_walk < 0.5 else 0.25)
	var look: float = _look_target
	if look_at_dir.length_squared() > 0.01:
		look = clampf(wrapf(atan2(look_at_dir.x, look_at_dir.z) - _heading_s, -PI, PI), -1.1, 1.1)
	if reaction != REACT_NONE and react_dir.length_squared() > 0.01:
		look = clampf(wrapf(atan2(-react_dir.x, -react_dir.z) - _heading_s, -PI, PI), -1.2, 1.2)
	if w_lie > 0.5:
		look = 0.25 * signf(_seed_f - 0.5)
	_look_yaw = lerpf(_look_yaw, look, 1.0 - exp(-dt * 3.0))
	# Pelvis yaw is in HIPS; the spine counter-rotates it with the gait.
	var q_hips: Quaternion = rot[HumanSkeleton.HIPS]
	var pelvis_yaw: float = q_hips.get_euler().y
	var lean_axis := Vector3.RIGHT
	var lean_amt: float = _s[S.LEAN]
	if react_dir.length_squared() > 0.01 and lean_amt > 0.001:
		# Lean away from the hit (in body space).
		var away: Vector3 = Basis(Vector3.UP, -_heading_s) * (-react_dir)
		lean_axis = Vector3(away.z, 0.0, -away.x).normalized() if away.length_squared() > 0.01 else Vector3.RIGHT
		lean_amt = -lean_amt
	rot[HumanSkeleton.SPINE] = Quaternion(Vector3.UP, -pelvis_yaw * 0.8) * Quaternion(Vector3.RIGHT, _s[S.SPINE_P]) * Quaternion(lean_axis, lean_amt * 0.5)
	rot[HumanSkeleton.CHEST] = Quaternion(Vector3.UP, -pelvis_yaw * 0.9 + _look_yaw * 0.2) * Quaternion(Vector3.RIGHT, _s[S.CHEST_P]) * Quaternion(lean_axis, lean_amt * 0.5)
	rot[HumanSkeleton.NECK] = Quaternion(Vector3.UP, _look_yaw * 0.3) * Quaternion(Vector3.RIGHT, -(_s[S.SPINE_P] + _s[S.CHEST_P]) * 0.4 + _s[S.HEAD_P] * 0.4)
	rot[HumanSkeleton.HEAD] = Quaternion(Vector3.UP, _look_yaw * 0.5) * Quaternion(Vector3.RIGHT, -(_s[S.SPINE_P] + _s[S.CHEST_P]) * 0.5 + _s[S.HEAD_P] * 0.6)
	# Arms: flexion about X (forward = -X rotation of the down-pointing arm
	# moves the hand to +Z), abduction about Z.
	var breathe_sh: float = 0.01 * br
	rot[HumanSkeleton.L_SHOULDER] = Quaternion(Vector3.BACK, breathe_sh)
	rot[HumanSkeleton.R_SHOULDER] = Quaternion(Vector3.BACK, -breathe_sh)
	rot[HumanSkeleton.L_UPPER_ARM] = Quaternion(Vector3.BACK, _s[S.ARM_L_R] - p.arm_out * 0.3) * Quaternion(Vector3.RIGHT, -_s[S.ARM_L_P])
	rot[HumanSkeleton.R_UPPER_ARM] = Quaternion(Vector3.BACK, -_s[S.ARM_R_R] + p.arm_out * 0.3) * Quaternion(Vector3.RIGHT, -_s[S.ARM_R_P])
	rot[HumanSkeleton.L_LOWER_ARM] = Quaternion(Vector3.RIGHT, -_s[S.ELB_L]) * Quaternion(Vector3.UP, -0.4)
	rot[HumanSkeleton.R_LOWER_ARM] = Quaternion(Vector3.RIGHT, -_s[S.ELB_R]) * Quaternion(Vector3.UP, 0.4)
	rot[HumanSkeleton.L_HAND] = Quaternion(Vector3.RIGHT, -0.1)
	rot[HumanSkeleton.R_HAND] = Quaternion(Vector3.RIGHT, -0.1)


func _gesture(dt: float) -> void:
	_gest_timer -= dt
	if _gest_timer <= 0.0:
		var r: float = fposmod(sin(t * 7.77 + _seed_f * 31.0) * 4375.85, 1.0)
		_gest_timer = 0.8 + 2.2 * r
		_gest_target = 0.0 if r < 0.35 else (0.4 + 0.6 * r)
		_gest_side = 1.0 if r > 0.6 else -1.0
	_gest = lerpf(_gest, _gest_target + 0.08 * sin(t * 6.0), 1.0 - exp(-dt * 4.0))


## Two-bone IK of leg [param side] toward ankle [param ank] (skeleton space),
## knee toward the foot's forward direction; sets thigh, shin, foot, toes.
func _solve_leg(side: int, ank: Vector3, foot_yaw: float, foot_pitch: float) -> void:
	var ul: int = HumanSkeleton.L_UPPER_LEG if side == 0 else HumanSkeleton.R_UPPER_LEG
	var q_hips: Quaternion = rot[HumanSkeleton.HIPS]
	var hip: Vector3 = hips_pos + q_hips * off[ul]
	var d: Vector3 = ank - hip
	var dist: float = d.length()
	var maxd: float = (l_thigh + l_shin) * 0.9995
	if dist > maxd:
		stat_ik_clamped += 1
	dist = clampf(dist, 0.05, maxd)
	var dir: Vector3 = d.normalized() if d.length() > 1e-5 else Vector3.DOWN
	var cos_a: float = clampf((l_thigh * l_thigh + dist * dist - l_shin * l_shin) / (2.0 * l_thigh * dist), -1.0, 1.0)
	var sin_a: float = sqrt(1.0 - cos_a * cos_a)
	var pole := Vector3(sin(foot_yaw), 0.0, cos(foot_yaw))
	pole = (pole + q_hips * Vector3.BACK).normalized()
	var bend: Vector3 = pole - dir * pole.dot(dir)
	if bend.length_squared() < 1e-6:
		# The leg points along the pole (e.g. straight ahead, level, foot
		# forward): bend toward the pelvis' front, else its up. (The old
		# fallback BACK - dir * dir.z is zero for a leg along Z.)
		for alt: Vector3 in [q_hips * Vector3.BACK, q_hips * Vector3.UP]:
			bend = alt - dir * alt.dot(dir)
			if bend.length_squared() >= 1e-6:
				break
	bend = bend.normalized()
	var knee: Vector3 = hip + dir * (l_thigh * cos_a) + bend * (l_thigh * sin_a)
	var u1: Vector3 = (knee - hip).normalized()
	var u2: Vector3 = (hip + dir * dist - knee).normalized()
	# Each bone's front (kneecap side) is the knee hinge crossed with the
	# bone: unit and perpendicular to the bone for every flexion. Projecting
	# [code]bend[/code] instead gave zero (a singular basis) when the thigh
	# or shin was perpendicular to the hip-ankle line, and flipped the bone
	# 180 degrees about itself past that point.
	var hinge: Vector3 = dir.cross(bend)
	var g1: Basis = _bone_basis(rest_thigh_dir[side], u1, hinge.cross(u1))
	var g2: Basis = _bone_basis(rest_shin_dir[side], u2, hinge.cross(u2))
	var g_hips := Basis(q_hips)
	rot[ul] = (g_hips.inverse() * g1).get_rotation_quaternion()
	rot[ul + 1] = (g1.inverse() * g2).get_rotation_quaternion()
	var g3 := Basis(Vector3.UP, foot_yaw) * Basis(Vector3.RIGHT, foot_pitch)
	rot[ul + 2] = (g2.inverse() * g3).get_rotation_quaternion()
	var g4 := Basis(Vector3.UP, foot_yaw) * Basis(Vector3.RIGHT, minf(foot_pitch, 0.0) * 0.3)
	rot[ul + 3] = (g3.inverse() * g4).get_rotation_quaternion()


## Global rotation taking a bone that points along [param rest_dir] (with its
## front toward +Z) to point along [param dir] with its front toward [param front].
static func _bone_basis(rest_dir: Vector3, dir: Vector3, front: Vector3) -> Basis:
	var y_r: Vector3 = -rest_dir
	var z_r: Vector3 = (Vector3.BACK - y_r * y_r.z).normalized()
	var x_r: Vector3 = y_r.cross(z_r)
	var y_t: Vector3 = -dir
	var z_t: Vector3 = (front - y_t * front.dot(y_t)).normalized()
	var x_t: Vector3 = y_t.cross(z_t)
	var br := Basis(x_r, y_r, z_r)
	var bt := Basis(x_t, y_t, z_t)
	return bt * br.inverse()


# --- crowd tier -----------------------------------------------------------------------------

## Cheap analytic update for the crowd shader (no world planting).
func update_crowd(dt: float) -> void:
	dt = clampf(dt, 0.0, 0.25)
	t += dt
	if reaction != REACT_NONE:
		react_t -= dt
		if react_t <= 0.0:
			reaction = REACT_NONE
	var ds: float = 0.0
	if _has_last:
		ds = Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length()
	_last_pos = pos
	_has_last = true
	if ds > 2.0:
		ds = 0.0
	# Settled and not moving: keep the last leg angles (most crowd people sit,
	# sleep or stand); only the time-driven arm bias is refreshed.
	if ds < 0.002 and activity == _crowd_act and w_walk < 0.005 and absf(pos.y - _crowd_y) < 0.002 and _crowd_settled:
		speed = 0.0
		if activity == ACT_DISTRESS:
			crowd_arm = 0.9 + 0.6 * sin(t * 1.4 + _seed_f * 6.0)
		elif activity == ACT_TALK:
			crowd_arm = 0.25 + 0.25 * sin(t * 2.1 + _seed_f * 6.0)
		return
	_crowd_act = activity
	_crowd_y = pos.y
	speed = lerpf(speed, ds / maxf(dt, 1e-4), 1.0 - exp(-dt / 0.25))
	_heading_s = lerp_angle(_heading_s, heading, 1.0 - exp(-dt * 6.0))
	var sit_t: float = 1.0 if _wants_sit() else 0.0
	if activity == ACT_WALK or activity == ACT_IDLE:
		sit_t = clampf((pos.y - floor_y - 0.14) / 0.3, 0.0, 1.0)
	w_sit = lerpf(w_sit, sit_t, 1.0 - exp(-dt * 3.5))
	w_lie = lerpf(w_lie, 1.0 if activity == ACT_SLEEP else 0.0, 1.0 - exp(-dt * 2.0))
	var moving: bool = speed > 0.12 and ds > 0.0
	w_walk = lerpf(w_walk, 1.0 if moving else 0.0, 1.0 - exp(-dt * 6.0))
	_crowd_settled = not moving and absf(w_sit - sit_t) < 0.003 and absf(w_lie - (1.0 if activity == ACT_SLEEP else 0.0)) < 0.003 and w_walk < 0.005
	stride = lerpf(stride, stride_for(maxf(speed, 0.3)), 1.0 - exp(-dt * 3.0))
	var beta: float = duty_for(speed)
	phase += ds / maxf(stride, 0.2)
	var s: float = p.height / 1.75
	var h_des: float = lerpf(p.hip_y, p.hip_y * 0.985, w_walk)
	var lr: float = leg_len * 0.997
	var z_l: float = 0.0
	var y_l: float = ankle_h
	var z_r: float = 0.0
	var y_r: float = ankle_h
	var limit: float = h_des
	if w_walk > 0.01:
		var half: float = beta * stride * 0.5
		for side: int in 2:
			var psi: float = fposmod(phase + (0.0 if side == 0 else 0.5), 1.0)
			var z: float
			var y: float
			if psi < beta:
				z = half - psi * stride
				# Heel rise toward the end of stance.
				var a: float = 0.7 * smoothstep(0.5 * beta, beta, psi)
				y = ankle_h * cos(a) + ball_vec.z * sin(a)
				z += ball_vec.z * (1.0 - cos(a))
				var hz: float = absf(z)
				if hz < lr:
					limit = minf(limit, y + sqrt(lr * lr - hz * hz))
			else:
				var u: float = (psi - beta) / (1.0 - beta)
				z = lerpf(-half, half, smoothstep(0.0, 1.0, u))
				y = ankle_h + 0.075 * s * sin(PI * u)
			z *= w_walk
			if side == 0:
				z_l = z
				y_l = y
			else:
				z_r = z
				y_r = y
	var h: float = minf(h_des, limit)
	var hip_l: float = _sagittal_hip(z_l, h - y_l)
	var knee_l: float = _sagittal_knee(z_l, h - y_l)
	var hip_r: float = _sagittal_hip(z_r, h - y_r)
	var knee_r: float = _sagittal_knee(z_r, h - y_r)
	var sitting: float = w_sit * (1.0 - w_lie)
	crowd_hip_l = lerpf(hip_l, PI * 0.5, sitting)
	crowd_knee_l = lerpf(knee_l, PI * 0.5, sitting)
	crowd_hip_r = lerpf(hip_r, PI * 0.5, sitting)
	crowd_knee_r = lerpf(knee_r, PI * 0.5, sitting)
	crowd_arm = 0.4 * sitting
	if activity == ACT_WORK:
		crowd_arm = 0.7
	elif activity == ACT_DISTRESS:
		crowd_arm = 0.9 + 0.6 * sin(t * 1.4 + _seed_f * 6.0)
	elif activity == ACT_TALK:
		crowd_arm = 0.25 + 0.25 * sin(t * 2.1 + _seed_f * 6.0)
	var body_b := Basis(Vector3.UP, _heading_s)
	var y0: float = floor_y + (h - p.hip_y)
	var sit_y: float = pos.y + 0.095 * s - p.hip_y
	var stand := Transform3D(body_b, Vector3(pos.x, lerpf(y0, sit_y, sitting), pos.z) + body_b * Vector3(0.0, 0.0, -0.04 * s * sitting))
	if w_lie > 0.001:
		var lie_b := Basis(Vector3.UP, lie_yaw) * Basis(Vector3.RIGHT, -PI * 0.5)
		var head_dir := Vector3(-sin(lie_yaw), 0.0, -cos(lie_yaw))
		var lo: Vector3 = Vector3(pos.x, pos.y + p.chest_d * 0.5, pos.z) - head_dir * (p.height * 0.48)
		crowd_root = Transform3D(Basis(stand.basis.get_rotation_quaternion().slerp(lie_b.get_rotation_quaternion(), w_lie)), stand.origin.lerp(lo, w_lie))
	else:
		crowd_root = stand
	root = crowd_root


## Thigh angle from vertical (forward +) reaching an ankle [param dz] ahead
## and [param dy] below the hip (two-bone IK in the sagittal plane).
func _sagittal_hip(dz: float, dy: float) -> float:
	var dist: float = clampf(sqrt(dz * dz + dy * dy), 0.05, (l_thigh + l_shin) * 0.9995)
	var a1: float = acos(clampf((l_thigh * l_thigh + dist * dist - l_shin * l_shin) / (2.0 * l_thigh * dist), -1.0, 1.0))
	return atan2(dz, dy) + a1


func _sagittal_knee(dz: float, dy: float) -> float:
	var dist: float = clampf(sqrt(dz * dz + dy * dy), 0.05, (l_thigh + l_shin) * 0.9995)
	var a1: float = acos(clampf((l_thigh * l_thigh + dist * dist - l_shin * l_shin) / (2.0 * l_thigh * dist), -1.0, 1.0))
	var a2: float = acos(clampf((l_shin * l_shin + dist * dist - l_thigh * l_thigh) / (2.0 * l_shin * dist), -1.0, 1.0))
	return a1 + a2


# --- queries --------------------------------------------------------------------------------

## World position of the ball of foot [param side] (contact point; tests).
func ball_world(side: int) -> Vector3:
	var f: Foot = feet[side]
	var b := Basis(Vector3.UP, f.yaw)
	var bv := Vector3(ball_vec.x * f.side, ball_vec.y, ball_vec.z)
	return f.ankle + b * (Basis(Vector3.RIGHT, f.pitch) * bv)


## Forward kinematics of the current pose: global (skeleton-space) transform
## of every bone (tests, debugging).
func fk() -> Array[Transform3D]:
	var g: Array[Transform3D] = []
	g.resize(HumanSkeleton.BONE_COUNT)
	for i: int in HumanSkeleton.BONE_COUNT:
		var local := Transform3D(Basis(rot[i]), hips_pos if i == HumanSkeleton.HIPS else off[i])
		var par: int = HumanSkeleton.PARENTS[i]
		g[i] = local if par < 0 else g[par] * local
	return g
