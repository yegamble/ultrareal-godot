class_name HumanPose
extends RefCounted
## Procedural animation of one character, driven by where the person is (the
## interpolated support point from the core), which way they face, how fast
## they move and what they do (NpcBatch activity). Two evaluation modes:
##
## [method update] (near tier, player body): full pose for HumanRig. Feet are
##   planted in the world: a stance foot never slides. It lands on the heel
##   with the toes up, rolls flat about the heel, and later rises about the
##   ball. The swinging foot follows the measured path of a human foot under
##   the moving body and is led to a heel strike planned on the ground. Legs
##   are solved with two-bone IK toward the feet. The pelvis follows a path
##   fitted to the measured joint angles and gives way when a foot would be
##   out of reach. The gait phase advances with the distance travelled, so
##   cadence is speed / stride by construction. In a jump the legs move in
##   joint space, each joint at a human speed.
## [method update_crowd] (mid tier): an older analytic sagittal cycle
##   (thigh/knee angles for the crowd shader), no world planting.
##
## The near tier takes stride, stance share, foot roll and leg angles from
## [GaitData] at the speed that matches this leg length (equal Froude number).
## Slower than 0.8 m/s steps get smaller, faster than 4.5 m/s longer.
## The crowd's stride follows a power law fitted to adult walking data
## (stride/leg = 2.55 (v / sqrt(g leg))^0.56), with a duty factor of 0.62
## walking and 0.27 running.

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
const WALK_MAX: float = 2.0
const MIN_WALK_CORRECTION := 0.12
const WALK_DUTY: float = 0.62
const WALK_REACH: float = 0.41
const RUN_MIN: float = 3.2
const RUN_DUTY: float = 0.27
const RUN_REACH: float = 0.5

class Foot:
	var side: float = 1.0
	var planted: bool = true
	var turn_lead := 0.0
	var yaw_limit := PI  # maximum steering adjustment this update
	var anchor := Vector3.ZERO     # flat-foot ankle position (world-local)
	var yaw: float = 0.0
	var pitch: float = 0.0         # + heel up about the ball, - toes up about the heel
	var stride_at: float = 0.0     # share of the stride since touchdown
	var roll: float = 0.0          # how far the measured roll of the sole applies while planted
	var lift: float = 0.0          # heel lift beyond it that the leg's reach asks for
	var floor_from: float = 0.0    # ground under the last contact
	var joined: float = 0.0        # swing progress at which the measured path was joined
	var gap := Vector3.ZERO        # ankle minus measured path at that moment
	var pitch_gap: float = 0.0
	var air := Vector3.ZERO        # thigh, knee and ankle flexion while in the air
	var toes_free: float = 0.0     # how far the toes have let go of the ground
	var air_side: float = 0.0      # ankle beside the hip joint while in the air
	var swing_from := Vector3.ZERO
	var swing_from_yaw: float = 0.0
	var swing_from_pitch: float = 0.0
	var timed: bool = false        # settle step (time driven)
	var u: float = 0.0             # swing progress
	var ankle := Vector3.ZERO      # current ankle (world-local), output
	var target := Vector3.ZERO     # swing target (world-local)
	# Preallocate the last seated or reclining solution. The fixed rest
	# frames belong to this pose. Reapply rotations in case the feet
	# moved or were reset between two identical targets.
	var rest_valid := false
	var rest_pelvis: Vector3
	var rest_hips: Quaternion
	var rest_clamped: int
	var rest_ankle: Vector3
	var rest_yaw: float
	var rest_pitch: float
	var rest_thigh_length: float
	var rest_shin_length: float
	var rest_thigh: Quaternion
	var rest_shin: Quaternion
	var rest_foot: Quaternion
	var rest_toe: Quaternion
	var rest_shank: float

var p: BodyParams
var off: PackedVector3Array
var joints: PackedVector3Array
var l_thigh: float
var l_shin: float
var leg_len: float
var _leg_diff_sq: float
var _stride_speed: float
var _stature_scale: float
var _hip_height: float
var _heel_pivot_distance: float
var ankle_h: float
var ball_vec := Vector3.ZERO      # ankle -> ball (rest, left foot frame)
var rest_thigh_dir: Array[Vector3] = [Vector3.DOWN, Vector3.DOWN]
# Joint positions and rest frames are fixed for the lifetime of this pose.
var _thigh_rest_inv: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var _shin_rest_inv: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]

# --- outputs ---
var rot: Array[Quaternion] = []
var hips_pos := Vector3.ZERO
var root := Transform3D.IDENTITY
## Near speech only. Opening and lip rounding (negative for spread).
var speech := Vector2.ZERO
## Near only. A brief easing of the cheek and lip corner toward the glance.
## Signed like head yaw, independent of articulation and jaw opening.
var glance_release: float = 0.0
## Pupil offset in face UV, brow response and paired flag. The head mesh
## measures UV in head heights, with +X to the character's left.
var attention := Vector4.ZERO
const EYE_RADIUS_UV: float = 0.012 / 0.23
## Crowd outputs: thigh angle from vertical (forward +) and knee flexion per
## side, packed shoulder and elbow angles (see _crowd_arms).
var crowd_hip_l: float = 0.0
var crowd_knee_l: float = 0.0
var crowd_hip_r: float = 0.0
var crowd_knee_r: float = 0.0
var crowd_stride_scale := 1.0
var _crowd_roll_l := 0
var _crowd_roll_r := 0
var crowd_arm: float = 0.0
## Same 0..1 opening as speech.x without the near face or jaw bone.
var crowd_jaw := 0.0
var crowd_load := 0.0
var crowd_yaw := 0.0
const CROWD_PITCH_LIMIT := 0.225  # Nine 1/40 radian steps about local +X.
var crowd_pitch := 0.0
var crowd_root := Transform3D.IDENTITY

# --- inputs (set by the driver every frame) ---
var pos := Vector3.ZERO          # support point (feet / seat / mattress), world-local
var heading: float = 0.0
var activity: int = ACT_IDLE
var reported_speed: float = 0.0  # path speed (m/s) from the last NPC sample
var floor_y: float = 0.0         # floor or ground under the body
var seated_by_height: bool = false
var outdoors: bool = false:
	set(value):
		if outdoors != value:
			outdoors = value
			_crowd_settled = false
var lie_yaw: float = 0.0         # direction the head points when lying (yaw of the head end)
var move_dir_override := Vector3.ZERO   # player: travel direction (else heading)
var look_at_dir := Vector3.ZERO  # optional world direction to look toward
var talk_phase: float = -1.0    # 0..1 for a pair, negative when unpaired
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
var _hair_anchor := Vector3.ZERO
var _hair_ready := false
var _tail_settle := 0.0
var _tail_pivot := Vector3.ZERO
var _tail_bent := false
var _hair_angle := Vector2.ZERO
var _hair_rate := Vector2.ZERO
var _last_pos := Vector3.ZERO
var _has_last: bool = false
var _pelvis_h: float = 0.9
var _drop: float = 0.0           # pelvis lowered so that both feet stay within reach
# Measured gait at the current speed (GaitData): table row, step size below
# the slowest measured walk, fitted contacts and pelvis path, running share.
var _row: float = 0.0
var _amp: float = 1.0
var _fit := PackedFloat32Array()
var _leg_run: float = 0.0
var _warp: float = 1.0           # measured over actual stance share, above the measured speeds
var _gait_v: float = -1.0        # speed that these belong to
var _gait_stride: float = 0.0
var _strike := Vector3.ZERO      # _leg_path at heel strike
var _path_at: float = -1.0       # last argument and result of _pelvis_path
var _path_v: float = -2.0
var _path := Vector2.ZERO
var _step_down: float = 0.0      # pelvis lowered ahead of a step onto lower ground
var _pelvis_tilt: float = 0.0
# Jump: time in the air, height at take-off, body below the player's capsule
# and its speed, the leg that lands first (0 for both).
var _air_t: float = 0.0
var _air_y: float = 0.0
var _sink: float = 0.0
var _sink_v: float = 0.0
var _fall: float = 0.0
var _push: bool = false
var _lead: float = 0.0
var _speed_scale: float
var _look_yaw: float = 0.0
const GAZE_RETURN_S: float = 0.65
var _gaze_return: float = 0.0
var turn_blink: float = 0.0
var _blink_elapsed: float = 1.0
var _look_target: float = 0.0
var _look_timer: float = 0.0
var _eye_lead := 0.0
var _look_index: int = 0
var _release_strength: float = 0.0
var _release_age: float = 0.0
var _swing: float = 0.0
var _swing_scale: float
var _breath_period: float
var _strap_reach: float
var _pocket_roll: float = 0.07
var _bias: float = 0.0
var _shoulder_rise: float
var _shoulder_slant: float
var _neck_flex: float
var _head_incline: float
var _elbow_ease: Vector2
enum Carriage { FREE, LOW, LEFT, RIGHT }
var _carriage: int = Carriage.FREE
var _street_carriage: int = Carriage.FREE
var _gest: float = 0.0
var _seed_f: float = 0.0
var _settling: bool = false
var _was_airborne: bool = false
# The crowd approximation advances phase and root without updating the
# full rig's world-space sole anchors. Reconstruct them once on promotion.
var _feet_stale: bool = false
var _crowd_act: int = -1
var _crowd_y: float = 0.0
var _crowd_settled: bool = false
var _still_t: float = 0.0
var _lie_basis := Basis.IDENTITY
var _good_pos := Vector3.ZERO
var _has_good: bool = false
# smoothed pose scalars
var _s := PackedFloat32Array()
# Left and right aperture relative to each person's relaxed hand.
var hand_shape := Vector2.ZERO
# Middle and ring flexion for the left hand (xy) and right hand (zw).
var inner_shape := Vector4.ZERO
var _walk_curl := Vector2.ZERO
var _satchel_pivot := Vector3.ZERO
var _satchel_room := 0.0
## Longest hip to ankle distance used, of the leg's length: a knee bent by 4.3 degrees.
const REACH: float = 0.9993
## Ankle dorsiflexion allowed under load, in the middle of a swing, and the
## other way, radians. Inside HumanAnatomy's normal ranges.
const ANKLE_LOADED: float = 0.58
const ANKLE_FREE: float = 0.2
const ANKLE_POINTED: float = 0.8
## Forward tilt of the pelvis at a run, shared with the trailing leg.
const RUN_PELVIS_TILT: float = 0.175
## Legs in a jump: thigh, knee and ankle flexion, radians.
const AIR_TUCK := Vector3(0.5, 1.0, -0.1)
const AIR_SINK: float = 0.035    # of 1.75 m: how far the knees are bent as they land
const AIR_POINT: float = 0.35    # heels up as the feet land
const AIR_LEAD := Vector3(0.75, 0.9, 0.0)
const AIR_TRAIL := Vector3(-0.1, 1.1, -0.15)
const AIR_RATE: float = 8.0      # fastest change of any of them, rad/s
const PUSH_REACH: float = 0.96  # of the leg, where the toes leave the ground
const PUSH_TIME: float = 0.42   # until the body has caught up with the capsule
const RUN_LOWER: float = 0.08
const RUN_EARLY: float = 2.0
const STEP_DOWN: float = 0.5     # share of the drop to a lower foothold the pelvis goes down early
var _satchel_wrist := Vector3.ZERO
# A hand without a strap to support sits beside the front pocket.
const POCKET_PITCH := -0.235
const POCKET_BEND := 0.72
const PACK_INWARD: float = 0.34
const SATCHEL_REACH_TIME: float = 0.25
const SATCHEL_SHIFT: float = 0.77
enum S { SPINE_P, CHEST_P, HEAD_P, ARM_L_P, ARM_R_P, ARM_L_R, ARM_R_R, ELB_L, ELB_R, LEAN, IN_L, IN_R, LOAD, PALM, WRIST, STRAP, TRAIL_L, TRAIL_R, LAP, SATCHEL_REACH, PASS_TURN, SATCHEL_HOLD, COUNT }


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
	_leg_diff_sq = l_thigh * l_thigh - l_shin * l_shin
	_stride_speed = sqrt(G * leg_len)
	_speed_scale = sqrt(GaitData.LEG / leg_len)
	_fit.resize(GaitData.Fit.COUNT)
	# As with the joint offsets these dimensions are fixed per resident.
	_stature_scale = p.height / 1.75
	if p.hair_style == BodyParams.HAIR_PONYTAIL and p.bag != BodyParams.Bag.PACK:
		_tail_settle = 0.058 * p.ponytail_room()
		_tail_pivot = HumanMesh.ponytail_pivot(p)
	_hip_height = p.hip_y
	_heel_pivot_distance = _heel_back()
	ankle_h = joints[HumanSkeleton.L_FOOT].y
	_read_gait(0.0)
	ball_vec = joints[HumanSkeleton.L_TOES] - joints[HumanSkeleton.L_FOOT]
	for side: int in 2:
		var b: int = HumanSkeleton.L_UPPER_LEG if side == 0 else HumanSkeleton.R_UPPER_LEG
		rest_thigh_dir[side] = (joints[b + 1] - joints[b]).normalized()
		_thigh_rest_inv[side] = _leg_rest_inverse(rest_thigh_dir[side])
		_shin_rest_inv[side] = _leg_rest_inverse((joints[b + 2] - joints[b + 1]).normalized())
	for side: int in 2:
		var f := Foot.new()
		f.side = 1.0 if side == 0 else -1.0
		feet.append(f)
	_s.resize(S.COUNT)
	_seed_f = float(posmod(p.seed, 1000)) / 1000.0
	# Independent traits, shared by the near rig and the crowd. Derive once.
	_swing_scale = 1.15 if p.age < 12.0 else (0.75 if p.age > 70.0 else 1.0)
	_breath_period = 3.6 if p.age > 12.0 else 2.4
	_strap_reach = 0.31 + 0.15 * p.build + p.bust * 1.8
	_swing = lerpf(0.255, 0.375, _seed_f)
	_bias = 2.0 * float(posmod(p.seed, 257)) / 256.0 - 1.0
	# Independent of handedness and stride. Separate adjacent resident seeds
	# without consuming any of the appearance or gait RNG streams.
	_shoulder_rise = 0.018 + 0.11 * float(posmod(p.seed, 101) * 37 % 101) / 100.0
	_shoulder_slant = 0.085 * (float(posmod(p.seed, 83) * 23 % 83) / 41.0 - 1.0)
	_neck_flex = 0.065 + 0.09 * float(posmod(p.seed, 97) * 29 % 97) / 96.0
	# A triangular distribution keeps most resting inclinations near level.
	_head_incline = 0.079 * (float(posmod(p.seed, 89) * 31 % 89) / 88.0 - float(posmod(p.seed, 79) * 17 % 79) / 78.0)
	var bend := 0.04 + 0.30 * float(posmod(p.seed, 103) * 47 % 103) / 102.0
	_elbow_ease = Vector2(bend, 0.0) if _bias > 0.0 else Vector2(0.0, bend)
	_look_timer = 0.35 + 2.5 * _seed_f
	var style: int = posmod(p.seed, 13)
	if p.age >= 13.0 and style <= Carriage.RIGHT:
		_carriage = style
	if _carriage == Carriage.LEFT or _carriage == Carriage.RIGHT:
		# Keep the palm outside the hip as shoulder width and the
		# preferred shoulder slope vary between residents.
		var room := (p.hip_half_w - p.shoulder_half) / p.elbow_drop
		_pocket_roll = maxf(0.03, 0.10 + 0.55 * room) + (0.042 if _carriage == Carriage.RIGHT else -0.042) * _bias
	_street_carriage = _carriage
	# A satchel crosses from right shoulder to left hip. Occasionally
	# steady the strap with the right hand. Packs have a strap each side.
	var steady: bool = posmod(p.seed * 3 + 1, 7) < 3
	if p.bag == BodyParams.Bag.SATCHEL:
		_satchel_pivot = p.satchel_center(1.0) - joints[HumanSkeleton.CHEST]
		_satchel_pivot.z += BodyParams.SATCHEL_STANDOFF * p.stoop * p.height / 1.75
		_satchel_room = clampf(0.10 + (p.hip_half_w - p.shoulder_half) / p.elbow_drop, 0.045, 0.16)
		_street_carriage = Carriage.RIGHT if steady else Carriage.FREE
		if steady:
			# The diagonal strap is shaded on the cloth. Allow for the
			# inset between open panels and the resting curl in HumanMesh.
			# Leave the thumb room over the thicker fabric at the side.
			var panel := p.top == BodyParams.Top.JACKET or p.top == BodyParams.Top.OVERSHIRT
			var extension := 0.0012 * (10 - posmod(p.seed, 11))
			var finger_depth := (0.071 - extension - (p.ease * 0.67 if panel else 0.0)) * _stature_scale + p.bust * 0.10
			var thumb_depth := 0.044 * _stature_scale + p.bust * 0.49
			_satchel_wrist = Vector3(-0.126, -0.044, p.ease) * _stature_scale
			# Smaller rigs have proportionally longer hands. Keep the
			# fingertips on the diagonal as that extra length grows.
			_satchel_wrist.x -= p.hand_len - 0.108 * p.height
			_satchel_wrist.z += p.chest_d * 0.52 + maxf(finger_depth, thumb_depth) - joints[HumanSkeleton.CHEST].z
	elif p.bag == BodyParams.Bag.PACK and steady:
		_street_carriage = Carriage.LEFT if _bias > 0.0 else Carriage.RIGHT
	_pelvis_h = p.hip_y
	stride = leg_len * 1.4


## Places the character without any transition (entered / teleported).
func snap(world_pos: Vector3, yaw: float) -> void:
	rest_face()
	rest_hands()
	_reset_hair()
	_s[S.LOAD] = 0.0
	pos = world_pos
	if world_pos.is_finite():
		_good_pos = world_pos
		_has_good = true
	heading = yaw
	_heading_s = yaw
	_last_pos = world_pos
	_has_last = true
	speed = 0.0
	w_run = 0.0
	_was_airborne = false
	_feet_stale = false
	_crowd_settled = false
	var b := Basis(Vector3.UP, yaw)
	for f: Foot in feet:
		_place_foot(f, world_pos + b * Vector3(f.side * p.hip_x * 1.05, 0.0, -0.01), yaw)
	var sit: bool = _wants_sit()
	w_sit = 1.0 if sit else 0.0
	_s[S.LAP] = w_sit if activity == ACT_SIT else 0.0
	w_lie = 1.0 if activity == ACT_SLEEP else 0.0
	w_walk = 0.0
	_pelvis_h = p.hip_y
	_drop = 0.0
	_step_down = 0.0
	_sink = 0.0
	_sink_v = 0.0
	_settling = true


## Establish one contact without firing a landing sound. A stale swing
## target or takeoff must never be reused across an invisible interval.
func _place_foot(f: Foot, at: Vector3, yaw: float) -> void:
	f.planted = true
	f.timed = false
	f.u = 0.0
	f.pitch = 0.0
	f.roll = 0.0
	f.lift = 0.0
	f.gap = Vector3.ZERO
	f.pitch_gap = 0.0
	f.yaw = yaw
	f.anchor = Vector3(at.x, _ground(at, pos.y) + ankle_h, at.z)
	f.ankle = f.anchor
	f.swing_from = f.anchor
	f.swing_from_pitch = 0.0
	f.swing_from_yaw = yaw
	f.target = f.anchor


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
	var vh: float = v / _stride_speed
	var s: float = 2.55 * pow(maxf(vh, 0.05), 0.56) * leg_len
	if v <= WALK_MAX:
		return clampf(s, leg_len * 0.5, leg_len * 1.7)
	var run: float = smoothstep(WALK_MAX, RUN_MIN, v)
	# Running: cadence capped near 2.9 steps/s (1.45 cycles/s).
	s = lerpf(s, maxf(s, v / 1.45), run)
	var cap: float = leg_len * lerpf(1.7, 3.9, run)
	return clampf(s, leg_len * 0.5, cap)


static func duty_for(v: float) -> float:
	return lerpf(WALK_DUTY, RUN_DUTY, smoothstep(WALK_MAX, RUN_MIN, v))


## Measured stride for the near rig, and the rest of [member _fit]. The subjects'
## speeds are carried over to this leg length at equal Froude number.
func _read_gait(v: float) -> float:
	v *= _speed_scale
	if absf(v - _gait_v) < 1e-4:
		return _gait_stride
	_gait_v = v
	_row = GaitData.row_for(v)
	_leg_run = clampf(_row - 2.0, 0.0, 1.0)
	GaitData.fitted(_row, _fit)
	_amp = clampf(pow(v / 0.8, 0.56), 0.4, 1.0) if v < 0.8 else 1.0
	_warp = 1.0
	if v > 4.5:   # longer flight, not a quicker cadence
		var further: float = minf(v / 4.5, 1.4)
		_fit[GaitData.Fit.STRIDE] *= further
		_fit[GaitData.Fit.STANCE] /= pow(further, RUN_EARLY)   # leaves before the leg is straight
		_warp = further
		_fit[GaitData.Fit.H] -= RUN_LOWER * (further - 1.0)   # room to reach back quickly
	_strike = _leg_path(1.0)
	_gait_stride = _fit[GaitData.Fit.STRIDE] * _amp * leg_len
	return _gait_stride


## Point of the measured stride that matches [param at] of the actual one:
## above the measured speeds the stance is shorter.
func _measured_at(at: float) -> float:
	var stance: float = _fit[GaitData.Fit.STANCE]
	if at < stance:
		return at * _warp
	return 1.0 - (1.0 - at) * (1.0 - stance * _warp) / (1.0 - stance)


func react(kind: int, from_dir: Vector3, duration: float = -1.0) -> void:
	if kind == REACT_STOP and reaction == REACT_STUMBLE and react_t > 0.3:
		return
	reaction = kind
	react_dir = Vector3(from_dir.x, 0.0, from_dir.z).normalized()
	react_t = duration if duration > 0.0 else (1.3 if kind == REACT_STUMBLE else 0.9)


## The visible distance between two batches can include a long backlog.
## On large walking discontinuities, rebuild contacts at the destination,
## advancing just this frame of gait. Keep the authoritative root position.
## A real run, a long frame at ordinary speed and a short interpolation
## correction still use their full measured distance.
func _rebase_late_walk(dt: float) -> void:
	var dx: float = pos.x - _last_pos.x
	var dz: float = pos.z - _last_pos.z
	var limit: float = maxf(MIN_WALK_CORRECTION, dt * maxf(6.0, 3.0 * reported_speed))
	if dx * dx + dz * dz <= limit * limit:
		return
	speed = reported_speed if reported_speed > 0.0 and reported_speed <= 2.5 else clampf(speed, 0.9, 1.7)
	stride = stride_for(speed)
	_heading_s = heading
	_last_pos = pos - Vector3(sin(heading), 0.0, cos(heading)) * (speed * dt)
	w_run = 0.0
	_pelvis_h = p.hip_y
	_feet_stale = true
	_crowd_settled = false


# --- near tier ------------------------------------------------------------------------------

func update(dt: float, trace_near: bool = false) -> void:
	# Time the two guards once per update, outside any catch-up steps.
	var guard_start := Time.get_ticks_usec() if trace_near else 0
	if not _sanitize_inputs():
		if trace_near:
			FrameProbe.end(&"people.pose_prepare", guard_start)
		return
	dt = clampf(dt, 0.0, 0.5) if is_finite(dt) else 0.0
	if activity == ACT_WALK and _has_last and not airborne:
		_rebase_late_walk(dt)
	if trace_near:
		FrameProbe.end(&"people.pose_prepare", guard_start)
	# Integrate the complete displacement and its matching elapsed time.
	# A long frame can otherwise skip lift-off and leave the rear foot fixed
	# a whole stride behind. Cap work and let the teleport path handle jumps.
	if dt > 0.1 and _has_last and _last_pos.distance_squared_to(pos) <= 4.0:
		var start: Vector3 = _last_pos
		var end: Vector3 = pos
		var count: int = ceili(dt * 10.0)
		for k: int in count:
			pos = start.lerp(end, float(k + 1) / count)
			_update(dt / count, trace_near)
		pos = end
	else:
		_update(minf(dt, 0.1), trace_near)
	if trace_near:
		guard_start = Time.get_ticks_usec()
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
	if trace_near:
		FrameProbe.end(&"people.pose_validate", guard_start)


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
	if _hair_ready and not (_hair_anchor.is_finite() and _hair_angle.is_finite()
			and _hair_rate.is_finite() and off[HumanSkeleton.TAIL].is_finite()):
		return false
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
	# _pelvis_h carries the reach, step-down and landing offsets.
	# Check scalars directly, without allocating a list per rig per update.
	if not (is_finite(speed) and is_finite(stride) and is_finite(phase) and is_finite(w_sit)
			and is_finite(w_lie) and is_finite(w_walk) and is_finite(w_run) and is_finite(_pelvis_h)
			and is_finite(_heading_s) and is_finite(_look_yaw) and is_finite(_look_target)
			and is_finite(_gest) and is_finite(t) and is_finite(react_t)):
		return false
	for v: float in _s:
		if not is_finite(v):
			return false
	return react_dir.is_finite() and speech.is_finite() and attention.is_finite() and is_finite(turn_blink) and is_finite(glance_release) and hand_shape.is_finite() and inner_shape.is_finite() and _walk_curl.is_finite() and off[HumanSkeleton.WEBBING].is_finite()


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
	_eye_lead = 0.0
	_gest = 0.0
	talk_phase = -1.0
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
		f.stride_at = 0.0
		f.floor_from = 0.0
		f.joined = 0.0
	_drop = 0.0
	snap(pos, heading)
	w_sit = 0.0
	hips_pos = Vector3(0.0, p.hip_y, 0.0)
	root = Transform3D(Basis(Vector3.UP, heading), Vector3(pos.x, floor_y, pos.z))


func _update(dt: float, trace_near: bool = false) -> void:
	var phase_start: int = Time.get_ticks_usec() if trace_near else 0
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
	# Speed, running and the slower standing adjustments share a
	# quarter-second time constant. Recompute once per recovery step.
	var speed_blend := 1.0 - exp(-dt * 4.0)
	speed = lerpf(speed, inst_v, speed_blend) if dt > 0.0 else speed
	_heading_s = lerp_angle(_heading_s, heading, 1.0 - exp(-dt * 7.0) if speed > 0.3 else speed_blend)
	var sit_t: float = 1.0 if _wants_sit() else 0.0
	if activity == ACT_WALK or activity == ACT_IDLE:
		sit_t = clampf((pos.y - floor_y - 0.14) / 0.3, 0.0, 1.0) if not airborne else 0.0
	# Finish the reach while standing. Consume only the unused part of a
	# step on descent, including when a frame spans the end of the reach.
	var guide := (activity == ACT_SIT and outdoors and p.bag == BodyParams.Bag.SATCHEL
			and reaction == REACT_NONE and not airborne)
	var sit_dt := dt
	if guide and w_sit < 0.01:
		var wait := minf(dt, SATCHEL_REACH_TIME - _s[S.SATCHEL_REACH])
		_s[S.SATCHEL_REACH] += wait
		sit_dt -= wait
	elif not guide and _s[S.SATCHEL_REACH] != 0.0:
		_s[S.SATCHEL_REACH] = 0.0
	w_sit = lerpf(w_sit, sit_t, 1.0 - exp(-sit_dt * 3.5))
	w_lie = lerpf(w_lie, 1.0 if activity == ACT_SLEEP else 0.0, 1.0 - exp(-dt * 2.0))
	var moving: bool = speed > 0.12 and ds > 0.0
	w_walk = lerpf(w_walk, 1.0 if moving else 0.0, 1.0 - exp(-dt * 6.0))
	var run := smoothstep(WALK_MAX, RUN_MIN, speed)
	w_run = lerpf(w_run, run, speed_blend)
	stride = lerpf(stride, _read_gait(speed), 1.0 - exp(-dt * 3.0))
	if moving and not airborne:   # no scurrying while the smoothed speed catches up
		stride = maxf(stride, 0.5 * minf(inst_v, 1.6))
	var beta: float = _fit[GaitData.Fit.STANCE]
	var fwd: Vector3 = move_dir_override if move_dir_override.length_squared() > 0.01 else Vector3(sin(_heading_s), 0.0, cos(_heading_s))
	if ds > 1e-5:
		fwd = fwd.lerp(d / ds, 0.5).normalized()
	var body_b := Basis(Vector3.UP, _heading_s)
	# --- feet ---
	var recover: bool = _feet_stale
	if recover:
		_s[S.PASS_TURN] = 0.0
		_feet_stale = false
		_crowd_settled = false
		w_run = run
		_settling = not moving
		_still_t = 0.0
		_was_airborne = false
		# Keep the crowd walk's recovery through promotion. Contacts alone
		# go stale as the camera moves across the detail boundary.
		if not moving or speed > WALK_MAX or airborne:
			_pelvis_h = _hip_height
		# The measured pelvis path is higher than the crowd's at heel strike:
		# start from the height shown and rise to it.
		_drop = maxf(0.0, _pelvis_path(phase).y - _pelvis_h) if moving else 0.0
		if not moving or w_lie >= 0.5:
			for f: Foot in feet:
				_place_foot(f, pos + body_b * Vector3(f.side * p.hip_x * 1.05, 0.0, -0.01), _heading_s)
	if _was_airborne and not airborne:
		_touch_down(d, moving, beta)
	var below: float = 0.0   # next foothold, or the one just taken, under the floor here
	if airborne:
		if not _was_airborne:
			_take_off(fwd, moving)
		_fly(dt)
		_settling = true
	elif moving and w_lie < 0.5:
		if _settling:
			_settling = false
			# Resume: the foot further behind is the next to lift.
			var behind_l: float = (feet[0].anchor - pos).dot(fwd)
			var behind_r: float = (feet[1].anchor - pos).dot(fwd)
			phase = beta if behind_l < behind_r else beta - 0.5
			for f: Foot in feet:   # carry on with a step already in the air
				if not f.planted:
					phase = lerpf(beta, 1.0, f.u) + (0.0 if f.side > 0.0 else 0.5)
		_still_t = 0.0
		var prev_phase: float = phase
		var hip_ahead: float = _fit[GaitData.Fit.AHEAD] * _amp * leg_len
		# Take shorter, quicker steps around a corner. A planted shoe can
		# still point down the previous street even after the torso turns.
		var pace := 1.0
		if not recover and w_run < 0.001 and activity == ACT_WALK:
			for foot: Foot in feet:
				if foot.planted:
					var turn := absf(angle_difference(foot.yaw, heading))
					pace = maxf(pace, 1.0 + smoothstep(0.35, 1.15, turn))
		var advance := ds / maxf(stride, 0.2)
		if pace > 1.0:
			# Keep normal timing through the final fifth of swing, until the
			# heel is down. Otherwise a quick step can skip braking.
			var until_roll := 0.5 - fposmod(phase, 0.5) - 0.20 * (1.0 - beta)
			advance = clampf(until_roll, advance, pace * advance)
			hip_ahead /= pace
		phase += advance
		for f: Foot in feet:
			var off_ph: float = 0.0 if f.side > 0.0 else 0.5
			var psi_prev: float = fposmod(prev_phase + off_ph, 1.0)
			var psi: float = fposmod(phase + off_ph, 1.0)
			var wrapped: bool = psi < psi_prev or (psi_prev >= beta and psi < beta)
			var lat: Vector3 = body_b * Vector3(f.side * p.hip_x * 0.95, 0.0, 0.0)
			if recover:
				# Distance travelled since this foot's touchdown. In stance
				# this is the fixed contact. During swing it is the historical
				# takeoff point, and the phase below advances it to today.
				_place_foot(f, pos + lat + fwd * (hip_ahead - psi * stride), _heading_s + f.side * 0.06)
				f.roll = 1.0
			f.stride_at = psi
			if psi < beta:
				if not f.planted and (wrapped or f.u > 0.5):
					_land(f)
					f.roll = 1.0
				f.roll = minf(1.0, f.roll + 4.0 * dt)
				if psi < 0.25:
					below = maxf(below, floor_y + ankle_h - f.anchor.y)
			else:
				if f.planted:
					# At low frame rates the last sampled stance can be a
					# long way from toe-off. Reconstruct the heel roll at
					# that instant before starting the swing.
					var toe_off: Vector3 = pos + lat - fwd * ((psi - beta) * stride)
					var path: Vector2 = _pelvis_path(beta)
					f.stride_at = beta
					_stance_pose(f, toe_off + fwd * path.x + Vector3.UP * (floor_y - pos.y + path.y), dt)
					f.stride_at = psi
					_lift(f)
					_join_swing(f, toe_off, fwd, beta)
				var u: float = (psi - beta) / (1.0 - beta)
				if f.timed:   # from a step in place
					f.swing_from = f.ankle
					f.swing_from_yaw = f.yaw
					f.swing_from_pitch = f.pitch
					_join_swing(f, pos + lat, fwd, psi)
					f.joined = minf(u, 0.5)
				var remaining: float = (1.0 - psi) * stride / pace
				var tgt: Vector3 = pos + fwd * (remaining + hip_ahead) + lat
				# Aim the swinging foot into the turn ahead of the torso.
				# Ease off steering just before the heel touches down.
				# Sample near the end of the update to brake even on coarse steps.
				f.yaw_limit = PI
				f.turn_lead = 0.0
				if u > 0.3 and w_run < 0.001:
					var turn := clampf(angle_difference(_heading_s, heading), -0.85, 0.85)
					if absf(turn) > 0.01:
						f.turn_lead = turn * smoothstep(0.3, 0.70, u)
						tgt = pos + (tgt - pos).rotated(Vector3.UP, f.turn_lead)
				if f.u > 0.0 and not f.timed and w_run < 0.001:
					var approach := lerpf(f.u, u, 0.90)
					if approach > 0.82:
						var brake := 1.0 - smoothstep(0.82, 0.98, approach)
						var delta := tgt - f.target
						delta.y = 0.0
						tgt = f.target + delta.limit_length(3.5 * dt * brake)
						f.yaw_limit = 6.0 * dt * brake
				tgt.y = _ground(tgt, pos.y) + ankle_h
				f.target = tgt
				f.u = u
				f.timed = false
				if u > 0.15:
					below = maxf(below, floor_y + ankle_h - tgt.y)
				_swing_pose(f, fwd, lat, remaining)
	else:
		_still_t += dt
		if _still_t > 0.12:
			_settling = true
		for f: Foot in feet:
			f.roll = maxf(0.0, f.roll - 6.0 * dt)
		_settle_feet(dt, body_b)
		for f: Foot in feet:
			if not f.planted:
				_step_pose(f)
	if trace_near:
		FrameProbe.end(&"people.pose_gait", phase_start)
		phase_start = Time.get_ticks_usec()
	# --- pelvis and root ---
	var s: float = _stature_scale
	var stand_h: float = _hip_height - 0.004 * s
	var path: Vector2 = _pelvis_path(phase)
	var h_des: float = lerpf(stand_h, path.y, w_walk)
	h_des = lerpf(h_des, _hip_height * 0.62, crouch)
	if _sink != 0.0 and not airborne:   # knees give after a landing, then recover
		_sink_v -= (81.0 * _sink + 18.0 * _sink_v) * dt
		_sink += _sink_v * dt
		if absf(_sink) < 0.0005 and absf(_sink_v) < 0.01:
			_sink = 0.0
	if below > 0.002 or _step_down > 1e-4:
		_step_down = lerpf(_step_down, STEP_DOWN * below, 1.0 - exp(-dt * 8.0))
		h_des -= _step_down
	h_des -= _sink
	var support_y: float = pos.y if airborne else floor_y
	var stand_root := Transform3D(body_b, Vector3(pos.x, support_y, pos.z))
	# Pelvis offset (skeleton space) before reach limits.
	var sway: float = 0.0
	var pelvis_yaw: float = 0.0
	var pelvis_roll: float = 0.0
	if w_walk > 0.01:
		var c: float = cos(TAU * phase)
		var over: float = cos(TAU * (phase - beta * 0.5)) * w_walk * (1.0 - _leg_run)
		pelvis_yaw = -0.07 * c * w_walk * (1.0 - _leg_run * 0.5)
		pelvis_roll = 0.035 * over
		sway = 0.018 * s * over
	var idle: float = (1.0 - w_walk) * (1.0 - w_sit) * (1.0 - w_lie)
	var shift: float = 0.0
	# Wait until the last step or rise from a seat has settled.
	var waiting := activity == ACT_IDLE and outdoors and idle > 0.98 and crouch < 0.01 and sit_t == 0.0
	if (waiting or activity == ACT_TALK) and not moving and not airborne and not _wants_sit() and reaction == REACT_NONE and feet[0].planted and feet[1].planted:
		shift = _standing_load(waiting)
	if shift != 0.0 or _s[S.LOAD] != 0.0:
		_s[S.LOAD] = lerpf(_s[S.LOAD], shift, speed_blend if waiting else 1.0 - exp(-dt * 8.0))
		if shift == 0.0 and absf(_s[S.LOAD]) < 0.001:
			_s[S.LOAD] = 0.0
	if idle > 0.01:
		var ws: float = sin(TAU * t / (6.5 + 3.0 * _seed_f) + _seed_f * 9.0)
		var fast: float = 1.0 if activity == ACT_DISTRESS else 0.0
		ws = lerpf(ws, sin(TAU * t / 1.6), fast)
		# Keep some breathing over the supporting leg. Raise the loaded
		# hip and let the opposite knee flex against the fixed ankle.
		var load: float = _s[S.LOAD]
		ws *= 1.0 - 0.85 * absf(load)
		sway += (0.016 * s * ws + p.hip_x * 0.41 * load) * idle
		pelvis_roll += (-0.025 * ws + 0.036 * load) * idle
	var hp := Vector3(sway, h_des, lerpf(-0.005 * s, path.x, w_walk))
	var q_hips := Quaternion(Vector3.UP, pelvis_yaw) * Quaternion(Vector3.BACK, pelvis_roll)
	_pelvis_tilt = RUN_PELVIS_TILT * _leg_run * w_walk
	if _pelvis_tilt > 0.0:
		q_hips *= Quaternion(Vector3.RIGHT, _pelvis_tilt)
	var inv_root: Transform3D = stand_root.affine_inverse()
	var sitting: float = w_sit * (1.0 - w_lie)
	var over_reach := 0.0
	# Once the seat supports the pelvis, ankle reach no longer limits it.
	# Keep smoothing through the transition so standing resumes continuously.
	if sitting < 0.5:
		var stance := w_sit < 0.5 and w_lie < 0.5
		var flat_hip := Vector3(hp.x, 0.0, hp.z)
		var lr: float = leg_len * REACH
		var limit: float = INF
		for f: Foot in feet:
			# Raise a planted heel before evaluating that ankle's reach.
			# A swinging foot still limits the pelvis before touchdown.
			var leg_off := q_hips * off[HumanSkeleton.L_UPPER_LEG if f.side > 0.0 else HumanSkeleton.R_UPPER_LEG]
			if stance and f.planted:
				var joint: Vector3 = stand_root * (hp + leg_off)
				_stance_pose(f, joint, dt)
				if airborne and (not _push or _air_t > 0.25 or joint.distance_to(f.ankle) > leg_len * (PUSH_REACH if _air_t > 0.08 else REACH)):
					f.planted = false
			if airborne:
				if stance and not f.planted:
					_air_leg(f, stand_root, hp + leg_off, dt)
				continue
			var ak: Vector3 = inv_root * f.ankle
			var hj: Vector3 = flat_hip + leg_off
			var hz: float = Vector2(ak.x - hj.x, ak.z - hj.z).length()
			if hz < lr:
				limit = minf(limit, ak.y + sqrt(lr * lr - hz * hz) - hj.y)
		over_reach = maxf(0.0, hp.y - limit)
	_drop = maxf(over_reach, lerpf(_drop, over_reach, 1.0 - exp(-dt * 12.0)))
	hp.y -= _drop
	_pelvis_h = hp.y
	# Sitting: pelvis on the seat, slightly behind the seat point.
	var seat_h: float = pos.y - floor_y
	var sit_hp: Vector3
	hips_pos = hp
	if sitting > 0.0:
		sit_hp = Vector3(0.0, seat_h + 0.095 * s, -0.04 * s)
		hips_pos = hp.lerp(sit_hp, sitting)
		q_hips = q_hips.slerp(Quaternion(Vector3.RIGHT, -0.12), sitting)
	# Lying: whole body rotated onto its back, head toward lie_yaw.
	if w_lie > 0.001:
		var lie_b := Basis(Vector3.UP, lie_yaw) * Basis(Vector3.RIGHT, -PI * 0.5)
		var back_d: float = p.chest_d * 0.5 + 0.005
		var head_dir := Vector3(-sin(lie_yaw), 0.0, -cos(lie_yaw))
		var lie_origin: Vector3 = Vector3(pos.x, pos.y + back_d, pos.z) - head_dir * (p.height * 0.48)
		var lr := Transform3D(lie_b, lie_origin)
		root = Transform3D(Basis(stand_root.basis.get_rotation_quaternion().slerp(lr.basis.get_rotation_quaternion(), w_lie)), stand_root.origin.lerp(lr.origin, w_lie))
		hips_pos = hips_pos.lerp(Vector3(0.0, _hip_height, 0.0), w_lie)
		q_hips = q_hips.slerp(Quaternion.IDENTITY, w_lie)
	else:
		root = stand_root
	rot[HumanSkeleton.HIPS] = q_hips
	if trace_near:
		FrameProbe.end(&"people.pose_balance", phase_start)
		phase_start = Time.get_ticks_usec()
	# --- upper body ---
	_upper_body(dt, trace_near, recover)
	if p.hair_style == BodyParams.HAIR_LONG or p.hair_style == BodyParams.HAIR_PONYTAIL:
		var hair_start := Time.get_ticks_usec() if trace_near else 0
		_hair_motion(dt)
		if trace_near:
			FrameProbe.end(&"people.upper_hair", hair_start)
	var sub_start := 0
	if trace_near:
		# The slowest whole update can stall between its nested timers.
		# Preserve its true span, including pauses outside the gaze window.
		sub_start = Time.get_ticks_usec()
		FrameProbe.record_peak(&"people.pose_upper", phase_start, sub_start - phase_start,
				&"upper_start_us", &"upper_max_us")
		phase_start = Time.get_ticks_usec()
	# --- legs ---
	var inv: Transform3D = root.affine_inverse() if w_lie > 0.001 else inv_root
	# Wait for the long tail of the yaw blend before looking for
	# repeats. This only skips lookups. Never quantize the IK inputs.
	const SETTLED := 1.0 - 1e-12
	var resting := sitting > SETTLED or w_lie > SETTLED
	for side: int in 2:
		var f: Foot = feet[side]
		var ank_w: Vector3 = f.ankle
		var fyaw: float = f.yaw
		var fpitch: float = f.pitch
		var ank_s: Vector3 = inv * ank_w
		var sk_yaw: float = wrapf(fyaw - _heading_s, -PI, PI)
		if sitting > 0.001:
			# Seated feet: on the floor in front of the seat; raised (dangling)
			# when the legs cannot reach it.
			var seat_ank := Vector3(f.side * p.hip_x * 1.08, ankle_h, l_thigh * 0.85 + 0.02 * s)
			var hip_s: Vector3 = sit_hp + off[HumanSkeleton.L_UPPER_LEG if f.side > 0.0 else HumanSkeleton.R_UPPER_LEG]
			var reach: float = leg_len * 0.97
			var dz: float = seat_ank.z - hip_s.z
			if dz * dz + (hip_s.y - ankle_h) * (hip_s.y - ankle_h) > reach * reach:
				seat_ank.y = hip_s.y - sqrt(maxf(reach * reach - dz * dz, 0.0))
			ank_s = ank_s.lerp(seat_ank, sitting)
			sk_yaw = lerpf(sk_yaw, f.side * 0.12, sitting)
			fpitch = lerpf(fpitch, 0.0, sitting)
		if w_lie > 0.001:
			var lie_ank := Vector3(f.side * p.hip_x * 0.95, ankle_h, -0.01)
			ank_s = ank_s.lerp(lie_ank, w_lie)
			sk_yaw = lerpf(sk_yaw, f.side * 0.25, w_lie)
			fpitch = lerpf(fpitch, -0.35, w_lie)
		var release := 0.0
		if not f.planted and not airborne and not f.timed and fpitch > 0.0:
			release = smoothstep(0.03, 0.28, f.u)
		elif not f.planted and f.timed and not airborne:   # stopped with the heel kicked up
			release = smoothstep(0.9, 1.4, fpitch)
		elif airborne and not f.planted:
			release = move_toward(f.toes_free, 1.0, 10.0 * dt)
			if _lead == 0.0 or f.side == _lead or beta >= 0.5:   # about to land
				release = minf(release, 1.0 - _landing_share())
		f.toes_free = release
		var shank: float = _resting_leg(side, ank_s, sk_yaw, fpitch) if resting and release == 0.0 else _solve_leg(side, ank_s, sk_yaw, fpitch, release)
		if sitting < 0.001 and w_lie < 0.001 and not _ankle_at_ease(f, -f.pitch - shank):
			_ease_ankle(side, inv, shank, sk_yaw, release)
	if trace_near:
		var solve_us := Time.get_ticks_usec() - phase_start
		# Record the gap between the two phase clocks after timing IK.
		# A pause in probe bookkeeping belongs to neither solver.
		FrameProbe.record_peak(&"people.upper_leg_gap", sub_start, phase_start - sub_start,
				&"upper_leg_gap_start_us", &"upper_leg_gap_max_us")
		FrameProbe.count(&"leg_pair_us", solve_us)
		FrameProbe.counts[&"slowest_leg_pair_us"] = maxi(solve_us, int(FrameProbe.counts.get(&"slowest_leg_pair_us", 0)))
		sub_start = Time.get_ticks_usec()
	var has_satchel := p.bag == BodyParams.Bag.SATCHEL
	if has_satchel:
		var travel := 0.0
		if sitting == 0.0:
			# Clear the previous offset before adding this stride's swing.
			off[HumanSkeleton.WEBBING] = Vector3.ZERO
		else:
			# Clear the rising thigh before bringing the bag across the lap.
			var lift := 0.142 * s - clampf(seat_h - 0.44 * s, 0.0, 0.018 * s)
			travel = 1.0 - sitting
			travel = 1.0 - travel * travel * travel
			var across := lerpf(travel, smoothstep(0.22, 0.85, sitting), 0.55)
			off[HumanSkeleton.WEBBING] = Vector3(-SATCHEL_SHIFT * p.hip_half_w * across, lift * (2.0 - travel) * travel, (0.021 - BodyParams.SATCHEL_STANDOFF * p.stoop) * s * travel)
		# Swing the lower edge around the strap attachment as the thigh
		# comes forward. Measure in the bag's frame after leg IK.
		rot[HumanSkeleton.WEBBING] = Quaternion.IDENTITY
		if outdoors and w_walk > 0.001:
			var chest := rot[HumanSkeleton.SPINE] * rot[HumanSkeleton.CHEST]
			var thigh := chest.inverse() * (rot[HumanSkeleton.L_UPPER_LEG] * rest_thigh_dir[0])
			var rise := maxf(thigh.z - 0.24, 0.0) * w_walk * (1.0 - travel) * (1.0 - w_lie)
			if rise > 0.0:
				var tilt := Quaternion(Vector3.RIGHT, -0.65 * rise)
				rot[HumanSkeleton.WEBBING] = tilt
				off[HumanSkeleton.WEBBING] += _satchel_pivot - tilt * _satchel_pivot + Vector3.UP * (0.036 * s * rise)
	if trace_near:
		# This interval also includes the bag check on residents without one.
		if FrameProbe.record_peak(&"people.pose_webbing", sub_start, Time.get_ticks_usec() - sub_start,
				&"webbing_start_us", &"webbing_max_us"):
			FrameProbe.counts[&"webbing_peak_called"] = int(has_satchel)
		if has_satchel:
			FrameProbe.count(&"webbing_calls")
		sub_start = Time.get_ticks_usec()
	# Follow the solved thigh rather than guessing a seated arm angle.
	var lap: bool = (activity == ACT_SIT or activity == ACT_IDLE) and sitting > 0.35 and reaction == REACT_NONE and not airborne
	if lap or _s[S.LAP] > 0.0:
		var target: float = smoothstep(0.35, 0.85, sitting) if lap else 0.0
		_s[S.LAP] = lerpf(_s[S.LAP], target, 1.0 - exp(-dt * 13.0))
		if _s[S.LAP] < 0.001:
			_s[S.LAP] = 0.0
		else:
			_rest_on_lap(_s[S.LAP])
	if trace_near:
		FrameProbe.end(&"people.pose_lap", sub_start)
		sub_start = Time.get_ticks_usec()
	var guiding := guide and sitting < 0.96
	if guiding:
		var reach := smoothstep(0.0, SATCHEL_REACH_TIME, _s[S.SATCHEL_REACH]) if w_sit < 0.01 else 1.0
		_guide_satchel(reach * (1.0 - smoothstep(0.83, 0.96, sitting)))
	if trace_near:
		# Even a skipped reach can include a scheduling delay.
		if FrameProbe.record_peak(&"people.pose_guide", sub_start, Time.get_ticks_usec() - sub_start,
				&"guide_start_us", &"guide_max_us"):
			FrameProbe.counts[&"guide_peak_called"] = int(guiding)
		if guiding:
			FrameProbe.count(&"guide_calls")
		FrameProbe.end(&"people.pose_legs", phase_start)
		FrameProbe.count(&"near_steps")


## Crowd tier: a walking step is asymmetric around the ankle. The forefoot
## pivot extends the trailing reach, while the leading heel approaches flat.
func _landing_offset(beta: float) -> float:
	return beta * stride * lerpf(WALK_REACH, RUN_REACH, smoothstep(WALK_MAX, RUN_MIN, speed))


func _strike_dip(ahead: float, walk: float) -> float:
	var strike := cos(TAU * (phase + 0.04))
	return _walk_dip(ahead + 0.021 * stride * walk) * strike * strike * w_walk * walk


## Fore-aft offset and height of the pelvis at a point of the stride.
func _pelvis_path(at: float) -> Vector2:
	at = fposmod(at, 0.5)   # the same for either leg
	if absf(at - _path_at) < 1e-6 and _path_v == _gait_v:
		return _path
	_path_at = at
	_path_v = _gait_v
	if _warp > 1.0:
		var stance: float = _fit[GaitData.Fit.STANCE]
		at = at * _warp if at < stance else 0.5 - (0.5 - at) * (0.5 - stance * _warp) / (0.5 - stance)
	var c: float = cos(2.0 * TAU * at)
	var sn: float = sin(2.0 * TAU * at)
	var h: float = _fit[GaitData.Fit.H] + _fit[GaitData.Fit.H_C] * c + _fit[GaitData.Fit.H_S] * sn \
			+ _fit[GaitData.Fit.H_C2] * (2.0 * c * c - 1.0) + _fit[GaitData.Fit.H_S2] * (2.0 * sn * c)
	const TOP: float = GaitData.REST_ANKLE + 0.998
	h = TOP - (TOP - h) * _amp * _amp - GaitData.REST_ANKLE
	_path = Vector2((_fit[GaitData.Fit.Z_C] * c + _fit[GaitData.Fit.Z_S] * sn) * _amp * leg_len, ankle_h + h * leg_len)
	return _path


func _walk_dip(lead: float) -> float:
	var reach: float = leg_len * 0.997
	return maxf(0.0, _hip_height * 0.985 - ankle_h - sqrt(maxf(0.0, reach * reach - lead * lead)))


func _land(f: Foot) -> void:
	var steered: bool = not f.timed and f.u > 0.75
	f.planted = true
	f.timed = false
	var tg: Vector3 = f.target if f.target != Vector3.ZERO else f.ankle
	f.anchor = Vector3(tg.x, _ground(tg, pos.y) + ankle_h, tg.z)
	if not steered:
		f.yaw = _heading_s + f.side * 0.06
	f.pitch = 0.0
	f.roll = 0.0
	f.lift = 0.0
	f.ankle = f.anchor
	steps += 1
	last_step = Vector3(f.anchor.x, f.anchor.y - ankle_h, f.anchor.z)


func _lift(f: Foot) -> void:
	f.planted = false
	f.swing_from = f.ankle
	f.swing_from_yaw = f.yaw
	f.swing_from_pitch = f.pitch
	f.floor_from = f.anchor.y - ankle_h
	f.u = 0.0


## Planted feet: heel rises about the ball when the trailing leg needs
## reach. Analytic: with w = hip - ball and u(a) = ball -> ankle pitched by a,
## |w - u(a)|^2 <= lr^2  <=>  cos(a - phi) >= k; the smallest a >= 0 is taken.
func _stance_pose(f: Foot, hip_world: Vector3, dt: float = 0.0) -> void:
	var b := Basis(Vector3.UP, f.yaw)
	var bv := Vector3(ball_vec.x * f.side, ball_vec.y, ball_vec.z)
	var offset := b * bv
	var ball: Vector3 = f.anchor + offset
	# After weight transfers to the other foot on a tight turn, the
	# raised heel can pivot about the planted ball. Keep both coordinates
	# fixed for flat feet and preserve ordinary toe-out on shallow turns.
	var pitch := f.pitch
	if pitch > 0.10 and feet[0].planted and feet[1].planted and activity == ACT_WALK:
		var diff: float = angle_difference(f.yaw, _heading_s + f.side * 0.06)
		var turn: float = diff - clampf(diff, -0.44, 0.44)
		if absf(turn) > 0.001:
			f.yaw += clampf(turn, -7.0 * dt, 7.0 * dt)
			b = Basis(Vector3.UP, f.yaw)
			f.anchor = ball - b * bv
	var rolled: float = 0.0
	if f.roll > 0.0:
		var flat: bool = f.stride_at * _warp >= _fit[GaitData.Fit.FLAT] and f.stride_at * _warp <= _fit[GaitData.Fit.RISE]
		rolled = 0.0 if flat else _sole_pitch(f.stride_at) * f.roll
		if rolled < 0.0:
			rolled *= 1.0 - crouch
		if rolled < 0.0:   # heel strike: the sole comes down about the heel
			f.lift = 0.0
			f.pitch = rolled
			f.ankle = _heel_pivot(f.anchor, f.yaw, rolled)
			return
	if rolled == 0.0:   # the whole pitch is heel lift
		f.lift = maxf(pitch, 0.0)
	var lr: float = leg_len * REACH
	var w: Vector3 = b.transposed() * (hip_world - ball)
	# Only a trailing foot can rise. A flat foot cannot have pivoted
	# above, so its original ball offset is still valid. Keep the
	# round trip through the ball for the same float32 rounding.
	if pitch == 0.0 and rolled == 0.0 and not airborne and w.z + bv.z <= 0.08 * leg_len:
		f.ankle = ball - offset
		return
	var ux: float = -bv.x
	var h: float = -bv.y
	var fz: float = bv.z
	var c0: float = w.x * ux
	var ca: float = w.y * h - w.z * fz
	var sa: float = w.y * fz + w.z * h
	var r: float = sqrt(ca * ca + sa * sa)
	var a: float = 0.0
	# The ball is a pivot only for the trailing foot. Rolling up on the
	# toes of the *leading* foot made the heel jump 10 cm on landing.
	if r > 1e-6 and w.z + fz > 0.08 * leg_len:
		var k: float = (w.length_squared() + ux * ux + h * h + fz * fz - lr * lr - 2.0 * c0) / (2.0 * r)
		var phi: float = atan2(sa, ca)
		if k > 1.0:
			a = 0.9
		elif cos(-phi) < k:
			a = clampf(phi - acos(k), 0.0, 0.9)
	if airborne:
		if _push:   # up on the toes before they leave the ground
			a = maxf(a, 0.5 * smoothstep(0.03, 0.15, _air_t))
		a = minf(a, f.lift + 11.0 * dt)
	if a < f.lift:
		a = maxf(lerpf(f.lift, a, 0.5), f.lift - (4.0 * dt if _sink != 0.0 else INF))
	f.lift = a
	f.pitch = maxf(f.lift, rolled)
	var cp: float = cos(f.pitch)
	var sp: float = sin(f.pitch)
	f.ankle = ball + b * Vector3(ux, h * cp + fz * sp, h * sp - fz * cp)


## Pitch of a planted sole (heel up +) as the body passes over it: down from
## heel strike, flat, then up about the ball as measured until toe-off.
func _sole_pitch(at: float) -> float:
	if _warp > 1.0:
		at = _measured_at(at)
	var flat: float = _fit[GaitData.Fit.FLAT]
	var rise: float = _fit[GaitData.Fit.RISE]
	if at >= flat and at <= rise:
		return 0.0
	var pitch: float = -GaitData.leg(_row, at).z * _amp
	if at < flat:
		return minf(pitch, 0.0) * (1.0 - smoothstep(0.0, flat, at))
	return maxf(pitch, 0.0) * smoothstep(rise, _fit[GaitData.Fit.ROLL], at)


## The measured ankle above flat ground (x ahead of the body, y above the flat
## foot's ankle) and foot pitch (z, heel up) at [param at] of the stride.
func _leg_path(at: float) -> Vector3:
	var leg: Vector3 = GaitData.leg(_row, _measured_at(at) if _warp > 1.0 else at)
	var hip: Vector2 = _pelvis_path(at)
	return Vector3(hip.x + leg.x * _amp * leg_len, hip.y - ankle_h - (1.0 - (1.0 - leg.y) * _amp * _amp) * leg_len, -leg.z * _amp)


## Remembers how far the foot is from the measured path as it leaves the
## ground at [param at] of the stride, with the body at [param body].
func _join_swing(f: Foot, body: Vector3, fwd: Vector3, at: float) -> void:
	var path: Vector3 = _leg_path(at)
	f.gap = f.swing_from - (body + fwd * path.x)
	f.gap.y = f.swing_from.y - (f.floor_from + ankle_h + path.y)
	f.pitch_gap = f.swing_from_pitch - path.z
	f.joined = 0.0


## The swinging foot follows the measured path under the moving body. Its
## offset from that path at toe-off dies out early in the swing. Late in the
## swing it is led to the heel strike planned on the ground.
func _swing_pose(f: Foot, fwd: Vector3, lat: Vector3, remaining: float) -> void:
	var u: float = clampf(f.u, 0.0, 1.0)
	var path: Vector3 = _leg_path(f.stride_at)
	var strike: Vector3 = _strike
	var toes_up: float = minf(strike.z, 0.0) * (1.0 - crouch)
	var steer := smoothstep(0.65, 0.89, u)
	var yaw_to: float = _heading_s + f.side * 0.06
	var yaw := lerp_angle(f.swing_from_yaw, yaw_to, smoothstep(0.0, 1.0, u))
	if steer > 0.0:
		yaw = lerp_angle(yaw, rotate_toward(f.yaw, yaw_to + f.turn_lead, f.yaw_limit), steer)
	f.yaw = yaw
	var leave: float = 1.0 - smoothstep(f.joined, f.joined + 0.45, u)
	var land: float = smoothstep(0.5, 1.0, u)
	var from_y: float = f.floor_from + ankle_h
	var a: Vector3 = pos + fwd * path.x + lat + f.gap * leave
	a.y = lerpf(from_y, f.target.y, smoothstep(0.0, 1.0, u)) + path.y + f.gap.y * leave
	if _leg_run > 0.0 and u < 0.36:   # the runners' own path would drag the toes
		var clear: float = sin(PI * u / 0.36)
		a.y += 0.05 * leg_len * _leg_run * clear * clear
	if land > 0.0:
		var heel: Vector3 = _heel_pivot(f.target, yaw, toes_up)
		var due: Vector3 = pos + fwd * (remaining + strike.x) + lat
		a.x += (heel.x - due.x) * land
		a.y += (heel.y - f.target.y - strike.y) * land
		a.z += (heel.z - due.z) * land
	f.ankle = a
	f.pitch = path.z + f.pitch_gap * leave + (toes_up - strike.z) * land


## Leaves the ground. From a stand both legs crouch and push; on the move the
## leg already ahead leads.
func _take_off(fwd: Vector3, moving: bool) -> void:
	_was_airborne = true
	_air_t = 0.0
	_air_y = floor_y
	_push = vertical_speed > 1.0 and not moving
	_lead = 0.0
	if moving:
		var ahead: float = (feet[0].ankle - feet[1].ankle).dot(fwd) + 0.2 * leg_len * (float(feet[1].planted) - float(feet[0].planted))
		_lead = 1.0 if ahead >= 0.0 else -1.0
	for f: Foot in feet:
		if not f.planted:
			_read_leg(f)
		f.timed = false
		f.roll = 0.0
	_drop = 0.0


## In the air. The capsule leaves at full speed at once, so the visible body
## dips and pushes for a moment and catches up on the way to the top. It lags
## a little again just above the ground, to land on bent knees.
func _fly(dt: float) -> void:
	for f: Foot in feet:
		if f.planted:
			_read_leg(f)
	_air_t += dt
	_fall = vertical_speed
	var s: float = p.height / 1.75
	var behind: float = 0.0
	if _push or _lead != 0.0:
		behind = maxf(0.0, pos.y - _air_y) * (1.0 - smoothstep(0.05 if _push else 0.0, PUSH_TIME if _push else 0.15, _air_t))
	if _push and _air_t < 0.16:
		behind += 0.09 * s * pow(sin(PI * _air_t / 0.16), 2.0)
	_sink = behind + AIR_SINK * s * _landing_share()
	_sink_v = 0.0
	if _lead != 0.0:   # the pelvis turns to where the landing step starts
		var goal: float = 0.0 if _lead > 0.0 else 0.5
		phase += (fposmod(goal - phase + 0.5, 1.0) - 0.5) * (1.0 - exp(-dt * 8.0))


## How far the legs have opened for the ground below, 0 to 1.
func _landing_share() -> float:
	return 1.0 - smoothstep(0.0, 0.4, pos.y - floor_y) if vertical_speed < 0.0 else 0.0


## Thigh, knee and ankle flexion of the last pose.
func _read_leg(f: Foot) -> void:
	var hip: Vector3 = hips_pos + rot[HumanSkeleton.HIPS] * off[HumanSkeleton.L_UPPER_LEG if f.side > 0.0 else HumanSkeleton.R_UPPER_LEG]
	var to: Vector3 = root.affine_inverse() * f.ankle - hip
	f.air_side = to.x
	f.air = _leg_angles(to.z, to.y, f.pitch)


## Thigh, knee and ankle flexion for an ankle [param z] ahead of and
## [param y] above the hip joint, with the heel raised by [param pitch].
func _leg_angles(z: float, y: float, pitch: float) -> Vector3:
	var far: float = clampf(sqrt(z * z + y * y), absf(l_thigh - l_shin) + 0.01, leg_len * 0.9999)
	var thigh: float = atan2(z, -y) + acos(clampf((far * far + _leg_diff_sq) / (2.0 * l_thigh * far), -1.0, 1.0))
	var knee: float = PI - acos(clampf((l_thigh * l_thigh + l_shin * l_shin - far * far) / (2.0 * l_thigh * l_shin), -1.0, 1.0))
	return Vector3(thigh, knee, knee - thigh - pitch)


## Moves a free leg toward its place in the jump, each joint at a human speed.
func _air_leg(f: Foot, frame: Transform3D, hip: Vector3, dt: float) -> void:
	var goal: Vector3 = AIR_TUCK
	var share: float = _landing_share()
	var ready: Vector3
	if _lead != 0.0:
		var first: bool = f.side == _lead
		goal = AIR_LEAD if first else AIR_TRAIL
		var step: Vector3 = _leg_path(0.0 if first else 0.5)
		var path: Vector2 = _pelvis_path(0.0)
		ready = _leg_angles(step.x - path.x, step.y + ankle_h - path.y + _sink, step.z)
	else:
		var toe: float = ankle_h + ball_vec.y - ball_vec.y * cos(AIR_POINT) + ball_vec.z * sin(AIR_POINT)
		ready = _leg_angles(0.0, toe - hip.y - _sink + AIR_SINK * p.height / 1.75, AIR_POINT)
	goal = goal.lerp(ready, share)
	var most: float = AIR_RATE * dt
	var by: Vector3 = (goal - f.air) * (1.0 - exp(-dt * lerpf(12.0, 30.0, share)))
	f.air += by.clamp(Vector3.ONE * -most, Vector3.ONE * most)
	f.air_side = lerpf(f.air_side, 0.0, 1.0 - exp(-dt * 6.0))
	var shank: float = f.air.x - f.air.y
	var at := Vector3(f.air_side, -l_thigh * cos(f.air.x) - l_shin * cos(shank), l_thigh * sin(f.air.x) + l_shin * sin(shank))
	f.ankle = frame * (hip + at)
	f.yaw = lerp_angle(f.yaw, _heading_s + f.side * 0.06, 1.0 - exp(-dt * 10.0))
	f.pitch = -shank - f.air.z
	if share > 0.0 or _push:
		f.ankle.y += maxf(0.0, floor_y - _sole_low(f.ankle.y, f.pitch, 1.0 - share))


## Lands where the feet are: both together from a stand, else into a step.
func _touch_down(d: Vector3, moving: bool, beta: float) -> void:
	_was_airborne = false
	_sink_v = 0.35 * clampf(-_fall, 0.0, 6.0) * p.height / 1.75
	var stepping: bool = moving and _lead != 0.0
	for f: Foot in feet:
		if stepping and f.side != _lead and beta < 0.5:   # still swinging
			f.ankle += d
			f.floor_from = floor_y
			f.timed = true
			continue
		if not f.planted:
			f.ankle += d
			var b := Basis(Vector3.UP, f.yaw)
			var pitch: float = f.pitch
			if pitch >= 0.0:
				var bv := Vector3(ball_vec.x * f.side, ball_vec.y, ball_vec.z)
				f.target = f.ankle + b * (Basis(Vector3.RIGHT, pitch) * bv - bv)
			else:
				f.target = f.ankle - _heel_pivot(Vector3.ZERO, f.yaw, pitch)
			f.u = 1.0
			f.timed = false
			_land(f)
			f.lift = maxf(0.0, pitch)
			f.pitch = pitch
		f.roll = 1.0 if stepping else 0.0
	if stepping:
		phase = 0.0 if _lead > 0.0 else 0.5
		_settling = false


## A step taken in place, driven by time.
func _step_pose(f: Foot) -> void:
	var u: float = clampf(f.u, 0.0, 1.0)
	var hs: float = smoothstep(0.0, 1.0, u)
	var a: Vector3 = f.swing_from.lerp(f.target, hs)
	a.y += 0.075 * p.height / 1.75 * pow(sin(PI * u), 0.9)
	f.ankle = a
	f.yaw = lerp_angle(f.swing_from_yaw, _heading_s + f.side * 0.06, hs)
	f.pitch = f.swing_from_pitch * (1.0 - smoothstep(0.0, 0.6, u))


func _heel_angle(u: float) -> float:
	return -0.20 * smoothstep(0.55, 0.82, u) * (1.0 - smoothstep(0.85, 1.0, u))


func _heel_back() -> float:
	return p.heel_back + 0.008 * p.foot_len / 0.26


func _heel_pivot(target: Vector3, yaw: float, angle: float) -> Vector3:
	var back := _heel_pivot_distance
	var sn := sin(angle)
	var dc := cos(angle) - 1.0
	var dz := back * dc + ankle_h * sn
	var dy := ankle_h * dc - back * sn
	return target + Vector3(sin(yaw) * dz, dy, cos(yaw) * dz)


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
		# Only horizontal drift and yaw decide whether to step. Query
		# the floor once a foot has a target, never to rank candidates.
		var spot := _idle_candidate(f, body_b)
		var dd: float = Vector2(spot.x - f.anchor.x, spot.z - f.anchor.z).length() + absf(wrapf(f.yaw - _heading_s, -PI, PI)) * 0.25
		if dd > worst_d:
			worst_d = dd
			worst = f
	if worst != null and worst_d > 0.14:
		_lift(worst)
		worst.timed = true
		worst.target = _idle_spot(worst, body_b)


func _idle_candidate(f: Foot, body_b: Basis) -> Vector3:
	return pos + body_b * Vector3(f.side * p.hip_x * 1.12, 0.0, -0.015)


func _idle_spot(f: Foot, body_b: Basis) -> Vector3:
	var spot := _idle_candidate(f, body_b)
	spot.y = _ground(spot, pos.y) + ankle_h
	return spot


# A transfer takes about one second. Dwell longer on the preferred
# side, with a different pause each time. Partners have separate clocks.
func _standing_load(waiting: bool) -> float:
	var period: float = (7.9 if waiting else 6.7) + 2.5 * _seed_f
	var clock: float = t / period + _seed_f * 3.7
	var u: float = (clock - floorf(clock)) * period
	var start: float = 0.55 + 0.27 * sin(2.4 * floorf(clock) + _seed_f)
	var back: float = period * (0.58 + 0.09 * _bias)
	if waiting:
		# Smaller shifts and uneven holds when there is no speaking turn.
		back += 0.52 * sin(1.7 * floorf(clock) + _bias)
		return lerpf(-0.70, 0.81, smoothstep(start, start + 1.22, u) - smoothstep(back, back + 1.13, u)) * (1.0 if _bias > 0.0 else -1.0)
	var transfer: float = smoothstep(start, start + 1.12, u) - smoothstep(back, back + 0.94, u)
	return lerpf(-0.88, 0.98, transfer) * (1.0 if _bias > 0.0 else -1.0)


func _reset_hair() -> void:
	_hair_ready = false
	_hair_angle = Vector2.ZERO
	_hair_rate = Vector2.ZERO
	rot[HumanSkeleton.LOOSE_HAIR] = Quaternion.IDENTITY
	rot[HumanSkeleton.TAIL] = Quaternion.IDENTITY
	if _tail_bent:
		_release_tail()


func _release_tail() -> void:
	_tail_bent = false
	off[HumanSkeleton.TAIL] = joints[HumanSkeleton.TAIL] - joints[HumanSkeleton.HEAD]


# Follow the movement of the attachment, independent of world origin.
# The tied style swings freely, loose hair loses more energy to clothing.
func _hair_motion(dt: float) -> void:
	var tied: bool = p.hair_style == BodyParams.HAIR_PONYTAIL
	var anchor := Vector3(hips_pos.x, hips_pos.y, _heading_s + _look_yaw)
	if not _hair_ready or dt <= 0.0:
		_hair_anchor = anchor
		_hair_ready = true
		return
	var yaw: float = angle_difference(_hair_anchor.z, anchor.z)
	var travel := Vector2(_hair_anchor.x - anchor.x, anchor.y - _hair_anchor.y) * (1.75 / p.height)
	_hair_anchor = anchor
	# Yaw pulls the back of the head opposite the direction of the turn.
	# The free ends initially lag. Vertical gait travel flicks them outward.
	var change := Vector2(yaw * 0.38 + travel.x * 5.0, travel.y * 3.0)
	if not tied:
		change *= 0.64
	# Exact damped oscillator step with the anchor displacement split
	# across the interval. Stable even during the 100 ms recovery steps.
	var decay: float = 4.8 if tied else 7.5
	var frequency: float = (10.0 if tied else 12.0) + 2.0 * _seed_f
	var damp: float = exp(-decay * dt)
	var c: float = cos(frequency * dt)
	var sn: float = sin(frequency * dt) / frequency
	var half_change := change * 0.5
	var start: Vector2 = _hair_angle + half_change
	_hair_angle = damp * (start * (c + decay * sn) + _hair_rate * sn) + half_change
	_hair_rate = damp * (_hair_rate * (c - decay * sn) - start * ((frequency * frequency + decay * decay) * sn))
	_hair_angle = _hair_angle.limit_length(0.28 if tied else 0.17)
	var swing: Vector2 = _hair_angle * (1.0 - w_lie)
	if not tied:
		swing.x -= 0.16 * _look_yaw
		if p.bag == BodyParams.Bag.PACK:
			swing *= 0.72
	# Limit inward travel at the back and lift slightly at a lateral extreme.
	var pitch: float = maxf(swing.y, -0.024) + 0.4 * swing.x * swing.x
	var bend := 0.0
	if tied:
		# Let the ends hang below the tie as the head tips. The neck
		# and head cancel 90% of the torso pitch. Reuse those smoothed
		# angles and keep small nods so the hair can ride over a hood.
		var nod := _s[S.HEAD_P] + 0.1 * (_s[S.SPINE_P] + _s[S.CHEST_P])
		var follow := clampf(nod, -0.024, 0.10)
		pitch -= clampf(nod - follow, -0.42, 0.27) * (1.0 - w_lie)
		# Let the free length settle against the moving shoulders at
		# walking pace. Keep the outward lift as the gait opens into a run.
		pitch -= _tail_settle * w_walk * (1.0 - w_run)
		# At the end of a wide glance the tie swings over the shoulder.
		# Let the ends ride over the fabric and the higher edge of a pack.
		var shoulder := absf(_s[S.PASS_TURN])
		if shoulder > 0.0:
			var lift := shoulder * (1.25 if p.bag == BodyParams.Bag.PACK else 1.0)
			lift *= smoothstep(0.82, 1.07, absf(_look_yaw))
			pitch += lift
			if p.bag != BodyParams.Bag.PACK:
				bend = 1.25 * lift
	var hair := Quaternion(Vector3.BACK, swing.x) * Quaternion(Vector3.RIGHT, pitch)
	if bend > 0.0:
		# Let the free end fall more vertically around its lifted tip.
		# The tie has no tail weight. The rising weights below it bow
		# the middle out while the tip keeps its shoulder clearance.
		var fall := Quaternion(Vector3.RIGHT, -bend)
		_tail_bent = true
		var rest := joints[HumanSkeleton.TAIL] - joints[HumanSkeleton.HEAD]
		off[HumanSkeleton.TAIL] = rest + hair * (_tail_pivot - fall * _tail_pivot)
		hair *= fall
	elif _tail_bent:
		_release_tail()
	rot[HumanSkeleton.TAIL if tied else HumanSkeleton.LOOSE_HAIR] = hair


func _walking_look(dt: float, walk: float) -> float:
	# Brief glances separated by forward attention. Sample by event index
	# so the same person does not change behaviour with render frame rate.
	_look_timer -= dt
	if _look_timer <= 0.0:
		_look_index += 1
		if activity == ACT_WALK:
			_eye_lead = 0.05
		var r: float = fposmod(sin(_look_index * 12.9898 + _seed_f * 78.233) * 43758.5453, 1.0)
		if _look_index % 2 == 1:
			_look_timer += 0.55 + 1.15 * r
			_look_target = 2.0 * r - 1.0
		else:
			_look_timer += 1.8 + 4.0 * r
			_look_target = 0.0
	var look: float = _look_target * lerpf(0.64, 0.37, walk)
	# Look into a turn before the trailing body catches up.
	look += clampf(angle_difference(_heading_s, heading), -0.75, 0.75) * walk
	return look


# Let the eyes acquire and release a spontaneous target before the neck.
# Consume the delay in seconds so low-rate crowd updates still catch up.
func _head_dt(dt: float) -> float:
	if activity != ACT_WALK or reaction != REACT_NONE or look_at_dir.length_squared() > 0.01:
		_eye_lead = 0.0
	var held := minf(dt, _eye_lead)
	_eye_lead -= held
	return dt - held


func _walk_eyes(target: float, dt: float) -> void:
	var offset := clampf((target - _look_yaw) * EYE_RADIUS_UV, -0.025, 0.025)
	attention = Vector4(move_toward(attention.x, offset, 0.36 * dt), 0, 0, 1)


func _walk_cheek(dt: float, previous_timer: float) -> void:
	# Only start on spontaneous looks acquired while near. Preserve the
	# fraction of the step after acquisition across different frame rates.
	if previous_timer <= dt:
		glance_release = 0.0
		var response := smoothstep(30.0, 98.0, float(posmod(p.seed, 107) * 47 % 107))
		_release_strength = response * signf(_look_target) * smoothstep(0.33, 0.90, absf(_look_target))
		_release_age = -previous_timer
	if _release_strength == 0.0:
		return
	_release_age += dt
	# Let the eyes and neck move first. Settle before even a short glance ends.
	var ease := smoothstep(0.09, 0.30, _release_age) * (1.0 - smoothstep(0.36, 0.69, _release_age))
	glance_release = _release_strength * ease * smoothstep(0.0, 0.21, _look_timer)
	# Steering can turn the neck against a spontaneous look. Fade the
	# response over the last three degrees before the head crosses centre.
	glance_release *= smoothstep(0.0, 0.052, signf(_release_strength) * _look_yaw)
	if _release_age >= 0.69:
		_release_strength = 0.0


func _upper_body(dt: float, trace_near: bool = false, recover: bool = false) -> void:
	var upper_start := Time.get_ticks_usec() if trace_near else 0
	var has_target := look_at_dir.length_squared() > 0.01
	var stoop := p.stoop
	var bag := p.bag
	var walk: float = w_walk * (1.0 - w_sit)
	var c: float = cos(TAU * phase)
	var amp: float = clampf(speed / 1.4, 0.0, 1.0) * lerpf(_swing, 0.62, w_run) * _swing_scale
	var sitting: bool = _wants_sit() or w_sit > 0.5
	# Targets.
	var spine_p: float = 0.02 + 0.06 * w_run * walk + stoop * 0.12
	var chest_p: float = 0.0 + stoop * 0.16
	# The neck and skull already counter 90% of the spine and chest pitch
	# below. A second correction here lifts the chin as the back rounds.
	var head_p: float = 0.0
	# Arm swing follows opposite heel strike. A soft elbow at rest lets
	# the upper arm hang slightly behind the side seam. The forearm follows
	# through the reversal, with stronger flexion at higher speeds.
	var swing: float = amp * c * walk
	var back: float = 0.08 + 0.14 * w_run
	var arm_l: float = -back - swing * (1.0 + 0.15 * _bias)
	var arm_r: float = -back + swing * (1.0 - 0.15 * _bias)
	var roll_l: float = 0.05 + 0.025 * _bias
	var roll_r: float = 0.05 - 0.025 * _bias
	var flex: float = 0.21 + 0.09 * walk + 1.02 * w_run
	var elb_l: float = flex + 0.07 * _bias - swing * 0.56
	var elb_r: float = flex - 0.07 * _bias + swing * 0.56
	# Some walkers keep hands low by the hips or carry one forearm
	# against the torso while the other is free. Release before a run.
	var glance: float = 0.0
	var turn: float = -1.0
	var palm: float = 0.0
	var wrist: float = 0.0
	var strap: float = 0.0
	var satchel_hold := 0.0
	var inward_l: float = 0.0
	var inward_r: float = 0.0
	var carriage: int = _street_carriage if outdoors else _carriage
	if outdoors and bag == BodyParams.Bag.SATCHEL:
		roll_l += 0.145  # swing outside the bag
		if activity == ACT_WALK and not sitting and not airborne and reaction == REACT_NONE:
			# Open the elbow out as the sleeve comes alongside the bag.
			# Wider hips need a little more room below the shoulder.
			var ease := walk * (1.0 - w_run) * (1.0 - crouch)
			var forward := 1.0 - smoothstep(-0.55, 0.90, c)
			roll_l += _satchel_room * forward * ease
			# Let the upper arm trail the hand through the forward arc.
			var bend := (0.10 + 0.14 * forward) * ease
			arm_l -= 0.32 * bend
			elb_l += bend
		# The crowd stores arm pitch and elbow bend only. On recovery
		# the bag is already at the hip, so start with its clearance.
		if recover and activity == ACT_WALK:
			_s[S.ARM_L_R] = maxf(_s[S.ARM_L_R], roll_l)
	# Some walkers lead slightly with one forearm. Let the elbow clear
	# the ribs and the hand turn inward. Exclude all supported poses.
	if carriage == Carriage.FREE and activity == ACT_WALK and not airborne and (not outdoors or bag == BodyParams.Bag.NONE):
		var ease := _elbow_ease * (walk * (1.0 - w_run) * (1.0 - crouch))
		elb_l += ease.x
		elb_r += ease.y
		roll_l += 0.15 * ease.x
		roll_r += 0.15 * ease.y
		inward_l = 0.60 * ease.x
		inward_r = 0.60 * ease.y
	if carriage != Carriage.FREE and not sitting and not airborne and (activity == ACT_IDLE or activity == ACT_WALK):
		var hold: float = (1.0 - w_run) * (1.0 - crouch)
		var pack: bool = outdoors and bag == BodyParams.Bag.PACK
		var empty := not outdoors or bag == BodyParams.Bag.NONE
		# Direct the elbow around the clothed torso. Open the hinge by
		# the same amount so the palm continues to face the strap.
		var reach := POCKET_PITCH if empty else _strap_reach
		var fold := POCKET_BEND if empty else (2.68 if pack else 2.61) - reach
		var across := 0.15 if empty else (0.63 if pack else 0.78)
		var outward := _pocket_roll if empty else 0.105
		match carriage:
			Carriage.LOW:
				arm_l = lerpf(arm_l, -0.36 - 0.12 * swing, hold)
				arm_r = lerpf(arm_r, -0.36 + 0.12 * swing, hold)
				elb_l = lerpf(elb_l, 1.17, hold)
				elb_r = lerpf(elb_r, 1.17, hold)
				roll_l = lerpf(roll_l, 0.045, hold)
				roll_r = lerpf(roll_r, 0.045, hold)
				inward_l = 0.055 * hold
				inward_r = 0.055 * hold
			Carriage.LEFT:
				arm_l = lerpf(arm_l, reach - 0.07 * swing, hold)
				elb_l = lerpf(elb_l, fold, hold)
				roll_l += outward * hold
				inward_l = across * hold
			Carriage.RIGHT:
				arm_r = lerpf(arm_r, reach + 0.07 * swing, hold)
				elb_r = lerpf(elb_r, fold, hold)
				roll_r += outward * hold
				inward_r = across * hold
				if outdoors and _satchel_wrist != Vector3.ZERO and reaction == REACT_NONE:
					satchel_hold = hold
	# As weight settles, relax one forearm forward. Let the elbow
	# clear the hip first. Existing arm smoothing trails the pelvis.
	if activity == ACT_IDLE and outdoors and not sitting and not airborne and reaction == REACT_NONE and carriage != Carriage.LOW:
		var left: bool = carriage == Carriage.RIGHT or (carriage == Carriage.FREE and _bias > 0.0)
		var support: float = _s[S.LOAD] if left else -_s[S.LOAD]
		var settle: float = smoothstep(-0.38, 0.72, support) * (1.0 - crouch) * (1.0 - walk)
		# Allow the elbow to release during a hold. These two rhythms
		# run independently of the planted stance and its preferred side.
		var ease: float = sin(t * 0.39 + _seed_f * 15.0) + 0.61 * sin(t * 1.07 + _seed_f * 17.0)
		settle *= 0.22 + 0.78 * smoothstep(-0.85, 0.65, ease)
		var open: float = 0.085 * settle * (2.0 - settle)
		var bend: float = (0.38 + 0.16 * _seed_f) * settle
		if left:
			roll_l += open
			elb_l += bend
			arm_l -= 0.075 * settle
			if bag != BodyParams.Bag.SATCHEL:
				inward_l += 0.36 * settle
		else:
			roll_r += open
			elb_r += bend
			arm_r -= 0.075 * settle
			inward_r += 0.36 * settle
	# Breathing.
	var br: float = sin(TAU * t / _breath_period + _seed_f * 5.0)
	chest_p -= 0.012 * br * (2.0 if activity == ACT_SLEEP else 1.0)
	if sitting:
		spine_p = -0.05
		chest_p = 0.1 + stoop * 0.1
		arm_l = 0.42
		arm_r = 0.42
		elb_l = 0.75
		elb_r = 0.75
		roll_l = 0.12
		roll_r = 0.12
		if outdoors and bag == BodyParams.Bag.SATCHEL and activity == ACT_SIT:
			roll_l += 0.185
			roll_r += 0.06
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
			# One speaker at a time, with a smaller answering nod late in
			# the listening turn. Seated forearms already rest above the lap.
			turn = _talk_turn()
			_articulate(turn, dt)
			_gest = lerpf(_gest, _talk_beat(turn), 1.0 - exp(-dt * 9.0))
			var lift: float = _gest * (0.55 if sitting else 1.0)
			# The elbow leads. Open the palm on the first emphasis, then
			# give the second a shorter outward sweep and a looser wrist.
			var open: float = smoothstep(0.042, 0.102 + 0.018 * _seed_f, turn) * (1.0 - smoothstep(0.15, 0.202, turn))
			var sweep: float = smoothstep(0.246, 0.307, turn) * (1.0 - smoothstep(0.341, 0.4, turn))
			open *= 0.69 + 0.41 * _seed_f
			sweep *= 1.19 - 0.61 * _seed_f
			palm = 1.32 * open + 0.49 * sweep
			wrist = -0.20 * open + 0.27 * sweep
			var rest_pitch: float = 0.0
			var rest_flex: float = 0.0
			var rest_inward: float = 0.0
			var rest_roll: float = 0.0
			var lead_roll: float = 0.0
			if not sitting:
				# The other arm stays close during the reply. Someone with
				# a pack can reach up to steady it and linger at the strap.
				var hold: float = smoothstep(0.46, 0.61, turn) * (1.0 - smoothstep(0.81, 0.97, turn))
				var rest: float = 0.14 + hold * (0.48 + 0.36 * _seed_f)
				# Room for the hip and sleeve on both sides, even when the torso turns.
				var clearance: float = 0.16 * maxf(p.build - 0.4, 0.0)
				roll_l += clearance
				roll_r += clearance
				rest_roll = 0.16 + 0.025 * maxf(-_bias, 0.0)
				lead_roll = 0.12 * (1.0 - smoothstep(0.0, 0.55, lift))
				rest_pitch = -0.16 * rest
				rest_flex = 1.04 * rest
				rest_inward = 0.56 * rest
				if outdoors and bag == BodyParams.Bag.PACK:
					strap = hold
					rest_pitch = (_strap_reach + 0.08) * hold
					var fold: float = 2.15 + 0.07 * absf(_bias) - 0.42 * clearance
					# Stop short of the extra fabric over the chest.
					fold -= (p.ease - 0.02) * 2.8
					if p.age < 13.0:
						fold -= 0.083
					rest_flex = fold * hold
					rest_inward = PACK_INWARD * hold
					rest_roll = lerpf(rest_roll, 0.19, hold)
				if outdoors and bag == BodyParams.Bag.SATCHEL:
					roll_l += 0.145
					if _bias <= 0.0:
						rest_inward *= 0.25
						rest_roll = 0.0
					else:
						lead_roll = 0.0
				spine_p += 0.036 * lift
				chest_p += 0.018 * hold
			if _bias > 0.0:
				arm_l += lift * 0.58 + 0.13 * sweep
				elb_l += lift * 1.28 + 0.18 * open
				roll_l += lead_roll + lift * 0.17 + 0.12 * sweep
				inward_l = lift * 0.46 - 0.16 * sweep
				arm_r += rest_pitch
				elb_r += rest_flex
				roll_r += rest_roll
				inward_r = rest_inward
			else:
				arm_r += lift * 0.58 + 0.13 * sweep
				elb_r += lift * 1.28 + 0.18 * open
				roll_r += lead_roll + lift * 0.17 + 0.12 * sweep
				inward_r = lift * 0.46 - 0.16 * sweep
				arm_l += rest_pitch
				elb_l += rest_flex
				roll_l += rest_roll
				inward_l = rest_inward
			var nod: float = sin(PI * smoothstep(0.76, 0.85, turn))
			head_p += 0.12 * nod - 0.045 * _gest
			spine_p += 0.04 * _gest + 0.026 * nod
			if has_target:
				# Briefly glance aside when finding the next phrase.
				glance = smoothstep(0.13, 0.19, turn) * (1.0 - smoothstep(0.25, 0.31, turn))
				head_p += 0.08 * glance
				# Start with the crowd's eye share. Limit it to keep deep
				# bows and leave upward travel for the listening nod.
				var elevation := atan2(look_at_dir.y, Vector2(look_at_dir.x, look_at_dir.z).length())
				var reserve := clampf(elevation * (0.40 - 0.25 * _seed_f), -0.045, 0.022)
				# During the first gesture the chin lifts just as the
				# eyes break contact down and sideways. For a shorter
				# partner, let the neck take the tilt and soften that
				# lift until the eyes are on their way back.
				if reserve < 0.0:
					var accent := smoothstep(0.0, 0.08, turn) * (1.0 - smoothstep(0.14, 0.24, turn))
					reserve = lerpf(reserve, minf(-reserve, 0.015) * _gest, accent)
				head_p -= clampf(elevation - reserve, -0.45, 0.45)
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
	if activity != ACT_TALK:
		_gest = 0.0
		if speech != Vector2.ZERO:
			_articulate(1.0, dt)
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
	var waiting := activity == ACT_IDLE and outdoors and reaction == REACT_NONE and talk_phase < 0.0
	var tracking := waiting and has_target
	if tracking:
		# A small height difference stays in the eyes. Ease the neck
		# in before the eyes reach their vertical limit (~12 degrees)
		# and stop short of a deep bow for a passing glance.
		var elevation := atan2(look_at_dir.y, Vector2(look_at_dir.x, look_at_dir.z).length())
		var pitch := clampf(elevation * (0.60 + 0.25 * _seed_f), -0.25, 0.25)
		head_p = -pitch * smoothstep(0.16, 0.30, absf(elevation))
	# Apply the same time constant to related joints. Reuse their
	# exponential weights, computed once per update.
	var blend: float = 1.0 - exp(-6.0 * dt)
	var arms: float = 1.0 - exp(-14.0 * dt) if walk > 0.5 else blend
	_s[S.SPINE_P] = lerpf(_s[S.SPINE_P], spine_p, blend)
	_s[S.CHEST_P] = lerpf(_s[S.CHEST_P], chest_p, blend)
	_s[S.ARM_L_P] = lerpf(_s[S.ARM_L_P], arm_l, arms)
	_s[S.ARM_R_P] = lerpf(_s[S.ARM_R_P], arm_r, arms)
	_s[S.ARM_L_R] = lerpf(_s[S.ARM_L_R], roll_l, blend)
	_s[S.ARM_R_R] = lerpf(_s[S.ARM_R_R], roll_r, blend)
	_s[S.ELB_L] = lerpf(_s[S.ELB_L], elb_l, blend)
	_s[S.ELB_R] = lerpf(_s[S.ELB_R], elb_r, blend)
	_s[S.LEAN] = lerpf(_s[S.LEAN], react_lean, 1.0 - exp(-10.0 * dt))
	_s[S.IN_L] = lerpf(_s[S.IN_L], inward_l * (1.0 - react_w), blend)
	_s[S.IN_R] = lerpf(_s[S.IN_R], inward_r * (1.0 - react_w), blend)
	if trace_near:
		FrameProbe.end(&"people.upper_targets", upper_start)
		upper_start = Time.get_ticks_usec()
	var previous_timer := _look_timer
	var look := _walking_look(dt, walk)
	if activity == ACT_WORK:
		look *= 0.18
	if has_target:
		look = clampf(wrapf(atan2(look_at_dir.x, look_at_dir.z) - _heading_s, -PI, PI), -1.1, 1.1)
		if activity == ACT_TALK:
			look = clampf(look + _look_target * 0.12 + glance * (0.34 if _bias > 0.0 else -0.34), -1.1, 1.1)
	if reaction != REACT_NONE and react_dir.length_squared() > 0.01:
		look = clampf(wrapf(atan2(-react_dir.x, -react_dir.z) - _heading_s, -PI, PI), -1.2, 1.2)
	if w_lie > 0.5:
		look = 0.25 * signf(_seed_f - 0.5)
	var pitch_blend := blend
	var next_yaw: float = lerpf(_look_yaw, look, 1.0 - exp(-_head_dt(dt) * 6.5))
	# Eyes reach an unexpected passer before the head can reverse course.
	if tracking:
		_gaze_return = GAZE_RETURN_S
		_look_yaw = move_toward(_look_yaw, next_yaw, 3.2 * dt)
	elif waiting and _gaze_return > 0.0:
		# The old target can vanish in one tick. Let the eyes redirect
		# first and accelerate the neck into the new line of sight.
		# A large redirection can briefly close the lids as the eyes lead.
		# Trigger once on release, even if another passer arrives mid-blink.
		if _gaze_return == GAZE_RETURN_S and _blink_elapsed >= 1.0 and absf(look - _look_yaw) > 0.65 + 0.50 * _seed_f:
			_blink_elapsed = 0.0
		_gaze_return = maxf(0.0, _gaze_return - dt)
		var ramp := smoothstep(0.0, 0.10, GAZE_RETURN_S - _gaze_return)
		# Give the eyes the same lead vertically. Otherwise the chin
		# lifts fastest on the first tick while yaw is barely moving.
		pitch_blend *= ramp
		_look_yaw = move_toward(_look_yaw, next_yaw, 3.2 * dt * ramp)
	else:
		_gaze_return = 0.0
		_look_yaw = next_yaw
	_s[S.HEAD_P] = lerpf(_s[S.HEAD_P], head_p, pitch_blend)
	if _blink_elapsed < 1.0 and dt > 0.0:
		var prior := _blink_elapsed
		_blink_elapsed += dt
		if _blink_elapsed < 0.22 or turn_blink > 0.0:
			var duration := 0.16 + 0.05 * _seed_f
			var blink_phase := _blink_elapsed / duration
			# A slow update can skip the whole hold. Close on the
			# nearest sample, or on landing across it after a jump in dt.
			# Never replay a blink that's already ending.
			var missed := dt > 1.0 / 60.0 and prior < 0.46 * duration and blink_phase < 0.85
			if missed and turn_blink < 1.0 and _blink_elapsed + 0.5 * dt >= 0.5 * duration:
				turn_blink = 1.0
			elif turn_blink < 1.0 or blink_phase > 0.55:
				# Stay closed if the next frame arrives early.
				turn_blink = minf(1.0, blink_phase / 0.46) * (1.0 - smoothstep(0.55, 1.0, blink_phase))
	var spine_start := Time.get_ticks_usec() if trace_near else 0
	# Pelvis yaw is in HIPS; the spine counter-rotates it with the gait.
	var q_hips: Quaternion = rot[HumanSkeleton.HIPS]
	var angles: Vector3 = q_hips.get_euler()
	var pelvis_yaw: float = angles.y
	# Balance over the planted side. Carrying the entire pelvis roll up the
	# spine used to cancel the head's lateral transfer at each step.
	var balance: float = -angles.z * 1.18
	var spine := Quaternion(Vector3.BACK, balance) * Quaternion(Vector3.UP, -pelvis_yaw * 0.8) * Quaternion(Vector3.RIGHT, _s[S.SPINE_P] - _pelvis_tilt)
	var chest := Quaternion(Vector3.UP, -pelvis_yaw * 0.9 + _look_yaw * 0.2) * Quaternion(Vector3.RIGHT, _s[S.CHEST_P])
	# Spine and chest share the same reaction, including the easing
	# after impact. Outside that motion both rotations are complete.
	var lean_amt: float = _s[S.LEAN]
	if lean_amt != 0.0:
		var lean_axis := Vector3.RIGHT
		if lean_amt > 0.001 and react_dir.length_squared() > 0.01:
			var away: Vector3 = Basis(Vector3.UP, -_heading_s) * (-react_dir)
			lean_axis = Vector3(away.z, 0.0, -away.x).normalized() if away.length_squared() > 0.01 else Vector3.RIGHT
			lean_amt = -lean_amt
		var lean := Quaternion(lean_axis, lean_amt * 0.5)
		spine *= lean
		chest *= lean
	# Let the shoulders follow a wide glance once the head has turned.
	# A new subject across the street can reverse the aim before the head.
	var pass_turn := _s[S.PASS_TURN]
	if tracking or pass_turn != 0.0:
		var follow_yaw := 0.0
		if (tracking and not seated_by_height and not airborne and crouch < 0.01
				and speed <= 0.12 and w_walk + w_sit + w_lie < 0.02):
			var side := signf(look)
			var shared_yaw := minf(absf(look), side * _look_yaw)
			var limit := 0.135 if bag == BodyParams.Bag.NONE else 0.108
			follow_yaw = side * limit * smoothstep(0.32, 0.98, shared_yaw)
		# Share the neck's release ramp, then settle even on interruption.
		pass_turn = lerpf(pass_turn, follow_yaw, pitch_blend)
		if follow_yaw == 0.0 and absf(pass_turn) < 0.0005 and dt > 0.0:
			pass_turn = 0.0
		_s[S.PASS_TURN] = pass_turn
		if pass_turn != 0.0:
			# Turn the arms and straps together. Cancel this local yaw
			# at the neck before any flexion to preserve the gaze.
			chest *= Quaternion(Vector3.UP, pass_turn)
	rot[HumanSkeleton.SPINE] = spine
	rot[HumanSkeleton.CHEST] = chest
	# A slight lower-neck flexion carries the chin forward. Counter at the
	# skull before applying its yaw so a glance stays on the same target.
	var upright := (1.0 - w_sit) * (1.0 - w_lie) * (1.0 - react_w) * (1.0 - crouch)
	var neck := _neck_flex * upright
	var torso_pitch := _s[S.SPINE_P] + _s[S.CHEST_P]
	rot[HumanSkeleton.NECK] = Quaternion(Vector3.UP, _look_yaw * 0.3 - pass_turn) * Quaternion(Vector3.RIGHT, -torso_pitch * 0.4 + _s[S.HEAD_P] * 0.4 + neck)
	rot[HumanSkeleton.HEAD] = Quaternion(Vector3.RIGHT, -neck) * Quaternion(Vector3.UP, _look_yaw * 0.5) * Quaternion(Vector3.RIGHT, -torso_pitch * 0.5 + _s[S.HEAD_P] * 0.6)
	# Roll about the final line of sight, leaving its direction unchanged.
	# Settle closer to level at speed and as a glance becomes a full turn.
	var incline := _head_incline * upright * (1.0 - 0.65 * w_run) * (1.0 - 0.42 * absf(_look_yaw))
	rot[HumanSkeleton.HEAD] *= Quaternion(Vector3.BACK, incline)
	var eyes_start := Time.get_ticks_usec() if trace_near else 0
	var walking_glance := activity == ACT_WALK and reaction == REACT_NONE and not has_target
	if previous_timer <= dt or _release_strength != 0.0:
		if walking_glance and speech == Vector2.ZERO and not airborne and walk > 0.5:
			_walk_cheek(dt, previous_timer)
		else:
			_release_strength = 0.0
	# If a stop or new target interrupts the glance, settle without replaying
	# it when walking resumes. Speech takes over the corner immediately.
	if _release_strength == 0.0 and glance_release != 0.0:
		glance_release = 0.0 if activity == ACT_TALK else move_toward(glance_release, 0.0, 7.0 * dt)
	if turn >= 0.0 and reaction == REACT_NONE and has_target:
		_follow_partner(turn, dt)
	elif tracking:
		_track_eyes(look_at_dir, 0.0, dt)
	elif _gaze_return > 0.0:
		_track_eyes(root.basis * Vector3(sin(look), 0.0, cos(look)), 0.0, dt)
		attention.w = smoothstep(0.0, 0.12, _gaze_return)
	elif walking_glance:
		_walk_eyes(look, dt)
	else:
		attention = Vector4.ZERO
	if trace_near:
		# Keep contiguous boundaries from the same step, never three
		# independent maxima that might describe different people.
		if FrameProbe.record_peak(&"people.upper_gaze_spine", upper_start, Time.get_ticks_usec() - upper_start,
				&"gaze_start_us", &"gaze_max_us"):
			FrameProbe.counts[&"spine_start_us"] = spine_start
			FrameProbe.counts[&"eyes_start_us"] = eyes_start
		upper_start = Time.get_ticks_usec()
	# Arms: flexion about X (forward = -X rotation of the down-pointing arm
	# moves the hand to +Z), abduction about Z.
	var breathe_sh: float = 0.01 * br
	var tilt: float = 0.035 * _bias * (1.0 - w_lie)
	# Let the shoulder over the loaded hip settle. The forward swinging
	# arm brings its clavicle around the ribcage and up a little. A bag
	# braces the shoulder on the strap side, leaving the other side free.
	var slope := _shoulder_slant - 0.055 * _s[S.LOAD] - 0.095 * swing
	var left := upright
	var right := upright
	if bag != BodyParams.Bag.NONE:
		right *= 0.25
		if bag == BodyParams.Bag.PACK:
			left *= 0.25
	var l_roll := (_shoulder_rise + slope) * left
	var r_roll := (-_shoulder_rise + slope) * right
	var l_yaw := Quaternion(Vector3.UP, (-0.067 + 0.15 * swing) * left)
	var r_yaw := Quaternion(Vector3.UP, (0.067 + 0.15 * swing) * right)
	rot[HumanSkeleton.L_SHOULDER] = Quaternion(Vector3.BACK, breathe_sh + tilt + l_roll) * l_yaw
	rot[HumanSkeleton.R_SHOULDER] = Quaternion(Vector3.BACK, -breathe_sh + tilt + r_roll) * r_yaw
	# Cancel the additional rotation at the socket. Only the pivot travels,
	# preserving the elbow bend and wrist orientation through each stride.
	var arm_out := p.arm_out * 0.3
	rot[HumanSkeleton.L_UPPER_ARM] = l_yaw.inverse() * Quaternion(Vector3.BACK, _s[S.ARM_L_R] - arm_out - l_roll) * Quaternion(Vector3.RIGHT, -_s[S.ARM_L_P]) * Quaternion(Vector3.UP, -_s[S.IN_L])
	rot[HumanSkeleton.R_UPPER_ARM] = r_yaw.inverse() * Quaternion(Vector3.BACK, -_s[S.ARM_R_R] + arm_out - r_roll) * Quaternion(Vector3.RIGHT, -_s[S.ARM_R_P]) * Quaternion(Vector3.UP, _s[S.IN_R])
	rot[HumanSkeleton.L_LOWER_ARM] = Quaternion(Vector3.RIGHT, -_s[S.ELB_L]) * Quaternion(Vector3.UP, -0.4)
	rot[HumanSkeleton.R_LOWER_ARM] = Quaternion(Vector3.RIGHT, -_s[S.ELB_R]) * Quaternion(Vector3.UP, 0.4)
	# A relaxed hand trails the moving forearm. The gap to the smoothed
	# arm target is proportional to angular speed and changes sign at
	# reversal. Keep a supported hand locked to its existing pose.
	var trail: float = 0.0
	if activity == ACT_WALK and not sitting and not airborne and carriage != Carriage.LOW:
		trail = walk * (1.0 - w_run) * (1.0 - react_w) * (1.0 - crouch)
	var lag_l: float = 0.0 if carriage == Carriage.LEFT else trail * clampf(arm_l - _s[S.ARM_L_P], -0.12, 0.12)
	var lag_r: float = 0.0 if carriage == Carriage.RIGHT else trail * clampf(arm_r - _s[S.ARM_R_P], -0.12, 0.12)
	# Ease out through stops and changes of activity.
	_s[S.TRAIL_L] = lerpf(_s[S.TRAIL_L], lag_l, arms)
	_s[S.TRAIL_R] = lerpf(_s[S.TRAIL_R], lag_r, arms)
	rot[HumanSkeleton.L_HAND] = Quaternion(Vector3.RIGHT, -0.1 + clampf((_s[S.ELB_L] - 0.22) * 0.55, -0.12, 0.42) - _s[S.IN_L] * 0.87 + _s[S.TRAIL_L])
	rot[HumanSkeleton.R_HAND] = Quaternion(Vector3.RIGHT, -0.1 + clampf((_s[S.ELB_R] - 0.22) * 0.55, -0.12, 0.42) - _s[S.IN_R] * 0.87 + _s[S.TRAIL_R])
	if satchel_hold != 0.0 or _s[S.SATCHEL_HOLD] > 0.0:
		var weight := lerpf(_s[S.SATCHEL_HOLD], satchel_hold, arms)
		if satchel_hold == 0.0 and weight < 0.001:
			weight = 0.0
		_s[S.SATCHEL_HOLD] = weight
		if weight > 0.16:
			_steady_satchel(smoothstep(0.16, 0.90, weight))
	# Ease the fingers open on the forward swing. Use the arm's actual
	# bend so a short step doesn't produce a full grasp. The hand follows
	# the elbow with a delay and the smaller fingers curl further.
	if trail > 0.0 or _walk_curl != Vector2.ZERO:
		var target := Vector2.ZERO
		if trail > 0.0:
			var rest: float = 0.26 + 0.12 * _seed_f
			if carriage != Carriage.LEFT:
				target.x = trail * clampf(0.85 * (_s[S.ARM_L_P] + back) - rest, -0.58, 0.0)
			if carriage != Carriage.RIGHT:
				target.y = trail * clampf(0.85 * (_s[S.ARM_R_P] + back) - rest, -0.58, 0.0)
		_walk_curl = _walk_curl.lerp(target, 1.0 - exp(-10.0 * dt))
		if trail == 0.0 and _walk_curl.length_squared() < 0.000001:
			_walk_curl = Vector2.ZERO
		# The left arm swings wide of the satchel. Let the thumb turn
		# forward as the fingers gather on the backswing. Roll about
		# the forearm so the wrist keeps its clearance over the bag.
		if outdoors and bag == BodyParams.Bag.SATCHEL and _walk_curl.x < 0.0:
			var relax := 0.12 * smoothstep(0.0, 0.12, -_walk_curl.x) - 0.24 * _walk_curl.x
			rot[HumanSkeleton.L_LOWER_ARM] *= Quaternion(off[HumanSkeleton.L_HAND].normalized(), -relax)
	if turn >= 0.0 or _s[S.PALM] != 0.0 or _s[S.WRIST] != 0.0 or _s[S.STRAP] != 0.0:
		# Twist around the elbow-to-wrist line so turning the palm never
		# pulls the wrist out of its arc. Ease out on a change of activity.
		var hand: int = HumanSkeleton.L_HAND if _bias > 0.0 else HumanSkeleton.R_HAND
		var forearm: int = HumanSkeleton.PARENTS[hand]
		var side: float = 1.0 if _bias > 0.0 else -1.0
		var release: float = (1.0 - react_w) * (1.0 - w_walk) * (1.0 - w_lie)
		var follow: float = 1.0 - exp(-dt * 13.0)
		_s[S.PALM] = lerpf(_s[S.PALM], palm * release, follow)
		_s[S.WRIST] = lerpf(_s[S.WRIST], wrist * release, follow)
		if turn < 0.0 and absf(_s[S.PALM]) + absf(_s[S.WRIST]) < 0.001:
			_s[S.PALM] = 0.0
			_s[S.WRIST] = 0.0
		rot[forearm] *= Quaternion(off[hand].normalized(), -side * _s[S.PALM])
		rot[hand] *= Quaternion(Vector3.RIGHT, _s[S.WRIST])
		if strap != 0.0 or _s[S.STRAP] != 0.0:
			var support: int = HumanSkeleton.R_HAND if _bias > 0.0 else HumanSkeleton.L_HAND
			_s[S.STRAP] = lerpf(_s[S.STRAP], strap * release, follow)
			if strap == 0.0 and _s[S.STRAP] < 0.001:
				_s[S.STRAP] = 0.0
			rot[HumanSkeleton.PARENTS[support]] *= Quaternion(off[support].normalized(), side * 0.775 * _s[S.STRAP])
			rot[support] *= Quaternion(Vector3.RIGHT, -0.51 * _s[S.STRAP]) * Quaternion(Vector3.BACK, side * 0.59 * _s[S.STRAP])

		# Unfold as the palm turns up. The second sweep has a softer curl.
		# Gather the supporting fingers only at the end of a pack reach.
		var lead: float = smoothstep(0.24, 1.24, _s[S.PALM]) - 0.48 * smoothstep(0.04, 0.26, _s[S.WRIST])
		var other: float = 0.0
		if _s[S.STRAP] > 0.0:
			var reach: float = _s[S.IN_R] if _bias > 0.0 else _s[S.IN_L]
			other = -smoothstep(0.76, 0.985, minf(reach / PACK_INWARD, _s[S.STRAP]))
		off[HumanSkeleton.WEBBING] = Vector3.ZERO
		if other < -0.5:
			_pull_strap(HumanSkeleton.R_HAND if _bias > 0.0 else HumanSkeleton.L_HAND, smoothstep(0.5, 1.0, -other))
		var gesture := Vector2(lead, other) if _bias > 0.0 else Vector2(other, lead)
		_hand_shapes((gesture + _walk_curl).max(-Vector2.ONE), dt)
	elif hand_shape != _walk_curl or inner_shape != Vector4.ZERO:
		_hand_shapes(_walk_curl, dt)
	if trace_near:
		FrameProbe.end(&"people.upper_arms", upper_start)


# The pinch point lies between the opposed thumb and curled index.
# Follow just the shoulder-to-hand chain in chest space while holding.
func _pull_strap(hand: int, weight: float) -> void:
	var side: float = -1.0 if hand == HumanSkeleton.R_HAND else 1.0
	var point := Vector3(-side * 0.019, -0.0938, 0.0371) * (p.hand_len / 0.19)
	for k: int in 4:
		point = off[hand - k] + rot[hand - k] * point
	var target: Vector3 = point + joints[HumanSkeleton.CHEST]
	off[HumanSkeleton.WEBBING] = weight * (target - p.strap_center(side))


## Two-link reach in pelvis space. Preserve both arm lengths and let the
## elbow fall outside the torso. No scene queries or full skeleton traversal.
func _rest_on_lap(weight: float) -> void:
	var spine: Quaternion = rot[HumanSkeleton.SPINE]
	var chest: Quaternion = spine * rot[HumanSkeleton.CHEST]
	var origin: Vector3 = off[HumanSkeleton.SPINE] + spine * off[HumanSkeleton.CHEST]
	var scale_m: float = p.height / 1.75
	var height: float = 0.023 + 0.074 * p.limb_girth * (1.07 if p.sex == BodyParams.SEX_FEMALE else 1.0)
	for side: int in 2:
		var sg: float = 1.0 if side == 0 else -1.0
		var leg: int = HumanSkeleton.L_UPPER_LEG if side == 0 else HumanSkeleton.R_UPPER_LEG
		var arm: int = HumanSkeleton.L_UPPER_ARM if side == 0 else HumanSkeleton.R_UPPER_ARM
		var parent: Quaternion = chest * rot[arm - 1]
		var shoulder: Vector3 = origin + chest * off[arm - 1] + parent * off[arm]
		var thigh: Vector3 = rot[leg] * off[leg + 1]
		var direction := thigh.normalized()
		var up: Vector3 = Vector3.UP.slide(direction)
		if up.length_squared() < 0.01:
			continue
		up = up.normalized()
		var outside := Vector3(sg, 0.0, 0.0)
		var upper: float = off[arm + 1].length()
		var lower: float = off[arm + 2].length()
		# On a high seat shorter arms may only reach the upper thigh.
		# Intersect the wrist track with the sphere of reachable points.
		var thigh_length := thigh.length()
		var track: Vector3 = off[leg] + (up * height + outside * 0.035) * scale_m - shoulder
		var projection := track.dot(direction)
		var radius := upper + lower - 0.003
		var limit := sqrt(maxf(0.0, radius * radius - track.length_squared() + projection * projection)) - projection
		# The upper thigh is thicker toward the hip.
		track += up * (0.016 * scale_m * (1.0 - smoothstep(0.29, 0.54, limit / thigh_length)))
		var reach := track + direction * clampf(limit, 0.0, thigh_length * (0.56 + 0.045 * sg * _bias))
		var flare := 0.55
		if outdoors and p.bag == BodyParams.Bag.SATCHEL:
			flare = 1.65 if side == 0 else 0.95
		var forward: Vector3 = (direction - outside * 0.22 + up * 0.065).normalized()
		var lateral: Vector3 = up.slide(forward).normalized() * sg
		_reach_arm(arm, parent, reach, outside * flare + Vector3.FORWARD, forward, lateral, upper, lower, weight)


# The left palm follows the front panel in chest space before releasing to the thigh.
func _guide_satchel(weight: float) -> void:
	var arm := HumanSkeleton.L_UPPER_ARM
	var parent := rot[HumanSkeleton.L_SHOULDER]
	var shoulder := off[HumanSkeleton.L_SHOULDER] + parent * off[arm]
	var s := p.height / 1.75
	var normal := rot[HumanSkeleton.WEBBING] * Vector3.BACK.rotated(Vector3.UP, 0.59)
	var across := rot[HumanSkeleton.WEBBING] * Vector3.RIGHT.rotated(Vector3.UP, 0.59)
	var center := Vector3(0.76 * p.hip_half_w, p.hip_y + 0.085 * s, 0.43 * p.hip_d + (0.042 + BodyParams.SATCHEL_STANDOFF * p.stoop) * s + p.belly * 0.6)
	var wrist := rot[HumanSkeleton.WEBBING] * (center - joints[HumanSkeleton.CHEST]) + off[HumanSkeleton.WEBBING]
	wrist += (across * 0.105 + normal * (0.065 + 0.15 * (1.0 - weight))) * s
	var fingers := (-across + Vector3.DOWN * 0.35 + normal * 0.21).normalized()
	_reach_arm(arm, parent, wrist - shoulder, Vector3(1.0, -1.0, -0.3), fingers, normal.slide(fingers).normalized(), off[arm + 1].length(), off[arm + 2].length(), weight)


func _reach_arm(arm: int, parent: Quaternion, reach: Vector3, bend: Vector3, forward: Vector3, lateral: Vector3, upper: float, lower: float, weight: float) -> void:
	var axis: Vector3 = reach.normalized()
	var dist: float = clampf(reach.length(), absf(upper - lower) + 0.001, upper + lower - 0.001)
	var along: float = (upper * upper - lower * lower + dist * dist) / (2.0 * dist)
	var pole: Vector3 = bend.slide(axis).normalized()
	var elbow: Vector3 = axis * along + pole * sqrt(maxf(0.0, upper * upper - along * along))
	var upper_q := Quaternion(off[arm + 1].normalized(), elbow.normalized())
	var hand_q: Quaternion = Basis(lateral, -forward, forward.cross(lateral)).get_rotation_quaternion()
	hand_q *= Quaternion(off[arm + 2].normalized(), Vector3.DOWN)
	var lower_q: Quaternion = Quaternion(forward, (axis * dist - elbow).normalized()) * hand_q
	# Share palm roll with the upper arm. Transport the forearm frame
	# onto the same shoulder-elbow axis so only twist changes.
	var aligned := Quaternion(lower_q * off[arm + 1].normalized(), elbow.normalized()) * lower_q
	upper_q = upper_q.slerp(aligned, 0.6)
	rot[arm] = rot[arm].slerp(parent.inverse() * upper_q, weight)
	rot[arm + 1] = rot[arm + 1].slerp(upper_q.inverse() * lower_q, weight)
	rot[arm + 2] = rot[arm + 2].slerp(lower_q.inverse() * hand_q, weight)


# Rest the right fingertips across the diagonal on the shirt. Work in
# chest space so the wrist follows a turn with the cloth. Allow room for
# the sleeve under the bent arm and for the depth of the fabric.
func _steady_satchel(weight: float) -> void:
	var arm := HumanSkeleton.R_UPPER_ARM
	var parent := rot[HumanSkeleton.R_SHOULDER]
	var shoulder := off[HumanSkeleton.R_SHOULDER] + parent * off[arm]
	var fingers := Vector3(0.65, 0.77, -0.14).normalized()
	var palm := Vector3.FORWARD.slide(fingers).normalized()
	var bend := Vector3(-0.64 - 0.20 * smoothstep(0.65, 1.0, p.build), -1.0, 0.0)
	_reach_arm(arm, parent, _satchel_wrist - shoulder, bend, fingers, palm, off[arm + 1].length(), off[arm + 2].length(), weight)


func rest_hands() -> void:
	_s[S.SATCHEL_HOLD] = 0.0
	_s[S.SATCHEL_REACH] = 0.0
	_s[S.LAP] = 0.0
	_walk_curl = Vector2.ZERO
	rot[HumanSkeleton.WEBBING] = Quaternion.IDENTITY
	off[HumanSkeleton.WEBBING] = Vector3.ZERO
	_hand_shapes(Vector2.ZERO, 0.0, true)
	_s[S.PALM] = 0.0
	_s[S.WRIST] = 0.0
	_s[S.STRAP] = 0.0
	_s[S.TRAIL_L] = 0.0
	_s[S.TRAIL_R] = 0.0


func _hand_shapes(shape: Vector2, dt: float, reset: bool = false) -> void:
	# The middle finger leads extension, the ring leads flexion. Response
	# times depend on direction, so reversing a gesture reverses the order
	# without running a separate periodic animation on the fingers.
	var next := Vector4.ZERO
	if not reset and (shape != Vector2.ZERO or inner_shape != Vector4.ZERO):
		var fast: float = 1.0 - exp(-24.0 * dt)
		var slow: float = 1.0 - exp(-10.0 * dt)
		next.x = lerpf(inner_shape.x, shape.x, fast if shape.x > inner_shape.x else slow)
		next.y = lerpf(inner_shape.y, shape.x, slow if shape.x > inner_shape.y else fast)
		next.z = lerpf(inner_shape.z, shape.y, fast if shape.y > inner_shape.z else slow)
		next.w = lerpf(inner_shape.w, shape.y, slow if shape.y > inner_shape.w else fast)
		if shape.x == 0.0 and absf(next.x) + absf(next.y) < 0.001:
			next.x = 0.0
			next.y = 0.0
		if shape.y == 0.0 and absf(next.z) + absf(next.w) < 0.001:
			next.z = 0.0
			next.w = 0.0
	if shape.x != hand_shape.x:
		_shape_fingers(HumanSkeleton.L_DIGITS, 1.0, shape.x)
	if shape.y != hand_shape.y:
		_shape_fingers(HumanSkeleton.R_DIGITS, -1.0, shape.y)
	if next.x != inner_shape.x or next.y != inner_shape.y:
		_inner_fingers(HumanSkeleton.L_DIGITS, 1.0, next.x, next.y)
	if next.z != inner_shape.z or next.w != inner_shape.w:
		_inner_fingers(HumanSkeleton.R_DIGITS, -1.0, next.z, next.w)
	inner_shape = next
	hand_shape = shape


func _inner_fingers(first: int, side: float, middle: float, ring: float) -> void:
	var m: int = first + HumanSkeleton.MIDDLE
	var r: int = first + HumanSkeleton.RING
	rot[m] = Quaternion(Vector3.BACK, side * middle * (0.35 if middle < 0.0 else 0.17))
	rot[m + 1] = Quaternion(Vector3.BACK, side * middle * (0.66 if middle < 0.0 else 0.37))
	rot[r] = Quaternion(Vector3.BACK, side * ring * (0.42 if ring < 0.0 else 0.20))
	rot[r + 1] = Quaternion(Vector3.BACK, side * ring * (0.76 if ring < 0.0 else 0.41))
	if middle > 0.0:
		rot[m] = Quaternion(Vector3.LEFT, 0.032 * middle) * rot[m]
	if ring > 0.0:
		rot[r] = Quaternion(Vector3.RIGHT, 0.058 * ring) * rot[r]


func _shape_fingers(first: int, side: float, shape: float) -> void:
	# At rest the mesh already curls more at the little finger than
	# the index. Extend against that curve, then fan from the knuckles.
	var spread: float = maxf(0.0, shape)
	var curl: float = minf(0.0, shape)
	var base: float = side * (spread * 0.16 + curl * 0.34)
	var bend: float = side * (spread * 0.35 + curl * 0.65)
	rot[first] = Quaternion(Vector3.BACK, base)
	rot[first + 1] = Quaternion(Vector3.BACK, bend)
	rot[first + 2] = Quaternion(Vector3.BACK, base * 1.35)
	if spread > 0.0:
		rot[first] = Quaternion(Vector3.LEFT, 0.12 * spread) * rot[first]
		rot[first + 2] = Quaternion(Vector3.RIGHT, 0.15 * spread) * rot[first + 2]
	rot[first + 3] = Quaternion(Vector3.BACK, bend * 1.25)
	rot[first + 4] = Quaternion(Vector3.LEFT, 0.37 * spread + 0.18 * curl) * Quaternion(Vector3.BACK, side * (0.14 * spread + 0.26 * curl))


# The eyes leave and reacquire the partner just ahead of the slower head.
# During the reply the listener glances at the mouth, looks back up and
# lifts the brows slightly before nodding.
func _follow_partner(turn: float, dt: float) -> void:
	var target: Vector3 = look_at_dir
	var aside: float = smoothstep(0.12, 0.135, turn) * (1.0 - smoothstep(0.239, 0.254, turn))
	if aside > 0.0:
		target = target.rotated(Vector3.UP, aside * (0.44 if _bias > 0.0 else -0.44))
		target.y -= 0.11 * aside * target.length()
	var down: float = 0.58 + 0.045 * _seed_f
	target.y -= 0.065 * smoothstep(down, down + 0.012, turn) * (1.0 - smoothstep(0.702, 0.714, turn))
	var lift: float = smoothstep(0.737, 0.775, turn) * (1.0 - smoothstep(0.782, 0.842, turn))
	_track_eyes(target, lift * (0.65 + 0.35 * _seed_f) - 0.28 * aside, dt)


func head_rotation() -> Quaternion:
	return rot[HumanSkeleton.HIPS] * rot[HumanSkeleton.SPINE] * rot[HumanSkeleton.CHEST] * rot[HumanSkeleton.NECK] * rot[HumanSkeleton.HEAD]


func _track_eyes(target: Vector3, brow: float, dt: float) -> void:
	# Project the residual after pelvis, spine, breath, nod and roll.
	# Compose just the head chain here, avoiding a full FK array per rig.
	var head := head_rotation()
	var ray: Vector3 = head.inverse() * (root.basis.transposed() * target.normalized())
	var shift := Vector2(ray.x, ray.y) * EYE_RADIUS_UV
	shift = shift.clamp(Vector2(-0.025, -0.011), Vector2(0.025, 0.011))
	# Limit sudden changes of partner, including promotion from the crowd.
	shift = Vector2(attention.x, attention.y).move_toward(shift, 0.36 * dt)
	attention = Vector4(shift.x, shift.y, brow, 1.0)


func _talk_turn() -> float:
	if talk_phase >= 0.0 and talk_phase < 1.0:
		return talk_phase
	return fposmod(t / (6.2 + 3.5 * _seed_f) + _seed_f, 1.0)


# A visual vocabulary for silent conversations. Adjacent open shapes
# sustain a vowel, rounded lips can precede a wider opening, and the
# closed pairs briefly seal the lips. Time advances through the pauses
# so the next turn doesn't start with the same shapes.
const SPEECH_KEYS: Array[Vector2] = [
	Vector2.ZERO, Vector2(0.38, 0.78), Vector2(0.81, 0.22), Vector2(0.14, -0.15),
	Vector2(0.66, -0.71), Vector2(0.43, -0.58), Vector2.ZERO, Vector2.ZERO,
	Vector2(0.46, -0.43), Vector2(0.09, 0.16), Vector2(0.58, 0.84), Vector2(0.32, 0.63),
	Vector2(0.92, -0.12), Vector2(0.73, -0.33), Vector2(0.12, -0.29), Vector2(0.41, 0.08),
	Vector2.ZERO, Vector2(0.23, 0.82), Vector2(0.59, 0.72), Vector2(0.18, 0.05),
	Vector2(0.75, -0.56), Vector2(0.31, -0.49), Vector2(0.52, -0.82), Vector2.ZERO,
	Vector2.ZERO, Vector2(0.82, -0.36), Vector2(0.27, -0.26), Vector2(0.18, 0.61),
	Vector2(0.66, 0.67), Vector2(0.35, 0.27), Vector2(0.51, -0.60), Vector2.ZERO,
]
const JAW_OPEN_RAD: float = 0.081
const JAW_RATE: float = 10.0


## Transfer the current opening and neck inclination, never the target.
func resume_near_face() -> void:
	if activity == ACT_TALK:
		speech.x = crowd_jaw
		_s[S.HEAD_P] = crowd_pitch
	crowd_jaw = 0.0
	crowd_pitch = 0.0


func rest_face(keep_conversation: bool = false) -> void:
	crowd_jaw = speech.x if keep_conversation else 0.0
	crowd_pitch = clampf(_s[S.HEAD_P], -CROWD_PITCH_LIMIT, CROWD_PITCH_LIMIT) if keep_conversation and talk_phase >= 0.0 else 0.0
	_s[S.HEAD_P] = 0.0
	_release_strength = 0.0
	glance_release = 0.0
	turn_blink = 0.0
	_blink_elapsed = 1.0
	_gaze_return = 0.0
	_s[S.PASS_TURN] = 0.0
	attention = Vector4.ZERO
	speech = Vector2.ZERO
	rot[HumanSkeleton.JAW] = Quaternion.IDENTITY


func _speech_target(turn: float) -> Vector2:
	if turn < 0.47:
		var weight: float = smoothstep(0.012, 0.044, turn) * (1.0 - smoothstep(0.42, 0.47, turn))
		# Leave a breath between the two hand emphases.
		weight *= 1.0 - smoothstep(0.157, 0.188, turn) * (1.0 - smoothstep(0.213, 0.249, turn))
		var key: float = t * (8.0 + _seed_f * 2.1) + _seed_f * SPEECH_KEYS.size()
		var i: int = floori(key) % SPEECH_KEYS.size()
		var u: float = smoothstep(0.0, 1.0, key - floorf(key))
		return SPEECH_KEYS[i].lerp(SPEECH_KEYS[(i + 1) % SPEECH_KEYS.size()], u) * weight
	return Vector2.ZERO


func _articulate(turn: float, dt: float) -> void:
	var target := _speech_target(turn)
	# Bound the velocity even if a partner changes or an activity ends.
	speech.x = move_toward(speech.x, target.x, dt * JAW_RATE)
	speech.y = move_toward(speech.y, target.y, dt * 14.0)
	rot[HumanSkeleton.JAW] = Quaternion(Vector3.RIGHT, speech.x * JAW_OPEN_RAD)


# Two separate emphases within one utterance. Drop the hand between turns.
func _talk_beat(turn: float) -> float:
	if turn >= 0.48:
		return 0.0
	var first: float = smoothstep(0.0, 0.10, turn) * (1.0 - smoothstep(0.14, 0.26, turn))
	var second: float = smoothstep(0.19, 0.30, turn) * (1.0 - smoothstep(0.33, 0.48, turn))
	return first * (0.75 + 0.25 * _seed_f) + second * (0.86 - 0.55 * _seed_f)


# Compare the inputs after placement. Do not round targets or yaw.
func _resting_leg(side: int, ank: Vector3, foot_yaw: float, foot_pitch: float) -> float:
	var ul: int = HumanSkeleton.L_UPPER_LEG if side == 0 else HumanSkeleton.R_UPPER_LEG
	var q_hips: Quaternion = rot[HumanSkeleton.HIPS]
	var foot: Foot = feet[side]
	if (foot.rest_valid and foot.rest_pelvis == hips_pos and foot.rest_hips == q_hips
			and foot.rest_ankle == ank and foot.rest_yaw == foot_yaw and foot.rest_pitch == foot_pitch
			and foot.rest_thigh_length == l_thigh and foot.rest_shin_length == l_shin):
		rot[ul] = foot.rest_thigh
		rot[ul + 1] = foot.rest_shin
		rot[ul + 2] = foot.rest_foot
		rot[ul + 3] = foot.rest_toe
		stat_ik_clamped += foot.rest_clamped
		return foot.rest_shank
	var before := stat_ik_clamped
	foot.rest_shank = _solve_leg(side, ank, foot_yaw, foot_pitch)
	foot.rest_valid = true
	foot.rest_clamped = stat_ik_clamped - before
	foot.rest_pelvis = hips_pos
	foot.rest_hips = q_hips
	foot.rest_ankle = ank
	foot.rest_yaw = foot_yaw
	foot.rest_pitch = foot_pitch
	foot.rest_thigh_length = l_thigh
	foot.rest_shin_length = l_shin
	foot.rest_thigh = rot[ul]
	foot.rest_shin = rot[ul + 1]
	foot.rest_foot = rot[ul + 2]
	foot.rest_toe = rot[ul + 3]
	return foot.rest_shank


## Two-bone IK of leg [param side] toward ankle [param ank] (skeleton space),
## knee toward the foot's forward direction; sets thigh, shin, foot, toes.
## Returns the shank's angle from the vertical along the foot, positive with
## the ankle ahead of the knee.
func _solve_leg(side: int, ank: Vector3, foot_yaw: float, foot_pitch: float, release: float = 0.0) -> float:
	var ul: int = HumanSkeleton.L_UPPER_LEG if side == 0 else HumanSkeleton.R_UPPER_LEG
	var q_hips: Quaternion = rot[HumanSkeleton.HIPS]
	var hip: Vector3 = hips_pos + q_hips * off[ul]
	var d: Vector3 = ank - hip
	var dist: float = d.length()
	var maxd: float = (l_thigh + l_shin) * 0.9995
	if dist > maxd:
		stat_ik_clamped += 1
	var dir: Vector3 = d / dist if dist > 1e-5 else Vector3.DOWN
	dist = clampf(dist, 0.05, maxd)
	var cos_a: float = clampf((l_thigh * l_thigh + dist * dist - l_shin * l_shin) / (2.0 * l_thigh * dist), -1.0, 1.0)
	var sin_a: float = sqrt(1.0 - cos_a * cos_a)
	var along := Vector3(sin(foot_yaw), 0.0, cos(foot_yaw))
	var pole: Vector3 = (along + q_hips * Vector3.BACK).normalized()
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
	var u1: Vector3 = dir * cos_a + bend * sin_a
	var u2: Vector3 = (dir * dist - u1 * l_thigh).normalized()
	# Each bone's front (kneecap side) is the knee hinge crossed with the
	# bone: unit and perpendicular to the bone for every flexion. Projecting
	# [code]bend[/code] instead gave zero (a singular basis) when the thigh
	# or shin was perpendicular to the hip-ankle line, and flipped the bone
	# 180 degrees about itself past that point.
	var hinge: Vector3 = dir.cross(bend)
	# The hinge is square to both bones and of unit length.
	var g1: Basis = Basis(-hinge, -u1, hinge.cross(u1)) * _thigh_rest_inv[side]
	var g2: Basis = Basis(-hinge, -u2, hinge.cross(u2)) * _shin_rest_inv[side]
	var q1: Quaternion = g1.get_rotation_quaternion()
	var q2: Quaternion = g2.get_rotation_quaternion()
	rot[ul] = q_hips.inverse() * q1
	rot[ul + 1] = q1.inverse() * q2
	rot[ul + 2] = q2.inverse() * Quaternion(Vector3.UP, foot_yaw) * Quaternion(Vector3.RIGHT, foot_pitch)
	# Yaw cancels in toe-local space. Unbend the shoe after push-off,
	# keeping the ball flat under load and retaining late swing toe lift.
	var toe_pitch := foot_pitch * release if foot_pitch > 0.0 else foot_pitch * 0.3
	rot[ul + 3] = Quaternion(Vector3.RIGHT, toe_pitch - foot_pitch)
	return atan2(u2.dot(along), -u2.y)


## Whether [method _ease_ankle] would change nothing: dorsiflexion
## [param bend] in range and the whole sole clear of the ground.
func _ankle_at_ease(f: Foot, bend: float) -> bool:
	if f.planted:
		return bend <= ANKLE_LOADED
	if airborne or bend > ANKLE_FREE or bend < -ANKLE_POINTED:
		return false
	var front: float = p.foot_len - p.heel_back if f.pitch > 0.0 else _heel_pivot_distance
	return f.ankle.y - ankle_h * cos(f.pitch) - front * absf(sin(f.pitch)) >= maxf(f.floor_from, f.target.y - ankle_h)


## Keeps the solved ankle inside its range. A loaded foot that would fold
## further lifts its heel. A swinging foot turns with the shin, and rises if
## its heel, ball or toes would then scuff the ground.
func _ease_ankle(side: int, inv: Transform3D, shank: float, foot_yaw: float, release: float) -> void:
	var f: Foot = feet[side]
	var bend: float = -f.pitch - shank   # dorsiflexion
	if f.planted:
		var b := Basis(Vector3.UP, f.yaw)
		var bv := Vector3(ball_vec.x * f.side, ball_vec.y, ball_vec.z)
		var ball: Vector3 = f.anchor + b * bv
		var pitch: float = f.pitch
		for k: int in 4:
			pitch = clampf(pitch + bend - ANKLE_LOADED, 0.0, 1.04)
			f.ankle = ball - b * (Basis(Vector3.RIGHT, pitch) * bv)
			shank = _solve_leg(side, inv * f.ankle, foot_yaw, pitch, release)
			bend = -pitch - shank
			if absf(bend - ANKLE_LOADED) < 0.01:
				break
		f.pitch = pitch
		return
	var pitch: float = f.pitch
	if not airborne:
		var most: float = lerpf(ANKLE_LOADED, ANKLE_FREE, smoothstep(0.0, 0.35, f.u) * (1.0 - smoothstep(0.75, 1.0, f.u)))
		pitch = clampf(pitch, -shank - most, -shank + ANKLE_POINTED)
	var rise: float = 0.0
	if not airborne:
		var ground_y: float = lerpf(f.floor_from, f.target.y - ankle_h, smoothstep(0.0, 1.0, f.u))
		if f.ankle.y - ground_y < ankle_h + p.foot_len * absf(pitch):   # else no part of the sole reaches it
			rise = maxf(0.0, ground_y - _sole_low(f.ankle.y, pitch, release))
	if pitch == f.pitch and rise < 3e-4:
		return
	if rise < 3e-4:   # turn the foot alone
		var foot: int = HumanSkeleton.L_FOOT if side == 0 else HumanSkeleton.R_FOOT
		rot[foot] *= Quaternion(Vector3.RIGHT, pitch - f.pitch)
		rot[foot + 1] = Quaternion(Vector3.RIGHT, (pitch * release if pitch > 0.0 else pitch * 0.3) - pitch)
		f.pitch = pitch
		return
	f.pitch = pitch
	f.ankle.y += rise
	_solve_leg(side, inv * f.ankle, foot_yaw, pitch, release)


## Lowest point of a sole pitched by [param pitch] with its ankle at [param y].
func _sole_low(y: float, pitch: float, release: float) -> float:
	var c: float = cos(pitch)
	var sn: float = sin(pitch)
	var heel: float = y - ankle_h * c + _heel_pivot_distance * sn
	var toes: float = pitch * release if pitch > 0.0 else pitch * 0.3
	var ball: float = y + ball_vec.y * c - ball_vec.z * sn
	var under: float = ankle_h + ball_vec.y
	return minf(heel, ball - under * cos(toes) - maxf(0.0, (p.foot_len - p.heel_back - p.ball_fwd) * sin(toes)))


static func _leg_rest_inverse(rest_dir: Vector3) -> Basis:
	var y_r: Vector3 = -rest_dir
	var z_r: Vector3 = (Vector3.BACK - y_r * y_r.z).normalized()
	return Basis(y_r.cross(z_r), y_r, z_r).inverse()


# --- crowd tier -----------------------------------------------------------------------------

## Cheap analytic update for the crowd shader (no world planting).
func update_crowd(dt: float, paired_turn: float = -1.0) -> void:
	if _release_strength != 0.0 or glance_release != 0.0:
		_release_strength = 0.0
		glance_release = 0.0
	# Stagger walkers arriving in a batch. Never restart a near rig's
	# ongoing glance or change the timing of a seated gesture.
	if t == 0.0 and activity == ACT_WALK:
		_look_timer = 0.35 + 2.5 * fposmod(_seed_f * 237.0, 1.0)
	if _hair_ready:
		_reset_hair()
	_feet_stale = true
	dt = clampf(dt, 0.0, 0.5)
	t += dt
	if reaction != REACT_NONE:
		react_t -= dt
		if react_t <= 0.0:
			reaction = REACT_NONE
	# Settled legs can outlast a glance or a final syllable. Reuse the
	# whole pose only once both have finished and the sample is unchanged.
	if (activity != ACT_WALK and activity < ACT_TALK and _crowd_settled
			and activity == _crowd_act and pos == _last_pos and pos.y == _crowd_y
			and heading == _heading_s and absf(_look_yaw) < 0.005
			and crowd_pitch == 0.0 and crowd_jaw == 0.0):
		attention = Vector4.ZERO
		_eye_lead = 0.0
		crowd_yaw = _look_yaw
		speed = 0.0
		return
	var ds: float = 0.0
	if _has_last:
		ds = Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length()
		# Reuse gait distance for small steps. Leave a millimetre
		# for Vector2 rounding, then check in double precision.
		# A correction changes the previous position.
		if activity == ACT_WALK and ds >= MIN_WALK_CORRECTION - 0.001:
			_rebase_late_walk(dt)
			ds = Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length()
	_last_pos = pos
	_has_last = true
	if ds > 2.0:
		ds = 0.0
	# A nearby speaker or listener shifts their gaze first. Leave some
	# of the turn to the eyes once the neck has caught up.
	var paired := paired_turn >= 0.0 and activity == ACT_TALK and reaction == REACT_NONE and look_at_dir.length_squared() > 0.01
	if paired:
		var aim := angle_difference(_heading_s, atan2(look_at_dir.x, look_at_dir.z))
		var target := clampf(0.75 * aim, -0.45, 0.45)
		if attention.w == 0.0 or _crowd_act != ACT_TALK:
			_eye_lead = 0.05
		var held := minf(dt, _eye_lead)
		_eye_lead -= held
		var neck_dt := dt - held
		# The eye delay is shared, but the speed of a turn and the share
		# taken by the neck vary independently between people.
		var follow := 1.0 - exp(-(6.45 + 0.65 * _bias) * neck_dt)
		var yaw := lerpf(_look_yaw, target, follow)
		_look_yaw = move_toward(_look_yaw, yaw, 3.2 * neck_dt)
		# Local +Z is forward, so a higher partner needs negative pitch.
		# The pupils compensate while the neck catches up or reaches its stop.
		var elevation := atan2(look_at_dir.y, Vector2(look_at_dir.x, look_at_dir.z).length())
		# A smaller version of the rig's listening nod, on the same beat.
		var nod := 0.0
		if paired_turn > 0.76 and paired_turn < 0.85:
			nod = 0.04 * sin(PI * smoothstep(0.76, 0.85, paired_turn))
		var pitch := clampf(nod - elevation * (0.60 + 0.25 * _seed_f), -CROWD_PITCH_LIMIT, CROWD_PITCH_LIMIT)
		crowd_pitch = lerpf(crowd_pitch, pitch, follow)
		var eye_y := move_toward(attention.y, clampf((elevation + crowd_pitch) * EYE_RADIUS_UV, -0.011, 0.011), 0.36 * dt)
		_walk_eyes(aim, dt)
		attention.y = eye_y
	# Keep the same glance schedule and smoothed yaw across tier changes.
	# Once stopped, release the last turn even if the legs are cached.
	elif activity == ACT_WALK or absf(_look_yaw) >= 0.005:
		var target := 0.0
		if activity == ACT_WALK:
			target = clampf(_walking_look(dt, w_walk), -0.48, 0.48)
		var neck_dt := dt if _eye_lead == 0.0 else _head_dt(dt)
		_look_yaw = lerpf(_look_yaw, target, 1.0 - exp(-6.5 * neck_dt))
		if activity == ACT_WALK:
			_walk_eyes(target, dt)
	if activity != ACT_WALK and not paired:
		attention = Vector4.ZERO
		_eye_lead = 0.0
	if not paired and crowd_pitch != 0.0:
		crowd_pitch *= exp(-6.5 * dt)
		if absf(crowd_pitch) < 0.005:
			crowd_pitch = 0.0
	crowd_yaw = clampf(_look_yaw, -0.48, 0.48)
	# The hands and jaw follow one turn even when the legs are cached.
	# Keep the near rig's rate limit through interruptions and breaths.
	var turn := paired_turn
	if activity == ACT_TALK:
		if turn < 0.0:
			turn = _talk_turn()
		crowd_jaw = move_toward(crowd_jaw, _speech_target(turn).x, dt * JAW_RATE)
	elif crowd_jaw > 0.0:
		crowd_jaw = move_toward(crowd_jaw, 0.0, dt * JAW_RATE)
	# Settled and not moving: keep the last leg angles (most crowd people sit,
	# sleep or stand); only time-driven gestures are refreshed.
	if ds < 0.002 and activity == _crowd_act and w_walk < 0.005 and absf(pos.y - _crowd_y) < 0.002 and _crowd_settled and absf(angle_difference(_heading_s, heading)) < 0.003:
		speed = 0.0
		if activity == ACT_DISTRESS or activity == ACT_TALK:
			crowd_arm = _crowd_arms(w_sit, turn)
		return
	_crowd_act = activity
	_crowd_y = pos.y
	speed = lerpf(speed, ds / maxf(dt, 1e-4), 1.0 - exp(-dt / 0.25))
	var follow: float = 1.0 - exp(-dt * 6.0)
	_heading_s = lerp_angle(_heading_s, heading, follow)
	var sit_t: float
	if activity == ACT_WALK or activity == ACT_IDLE:
		sit_t = clampf((pos.y - floor_y - 0.14) / 0.3, 0.0, 1.0)
	else:
		sit_t = 1.0 if _wants_sit() else 0.0
	if sit_t != w_sit:
		w_sit = lerpf(w_sit, sit_t, 1.0 - exp(-dt * 3.5))
	var lie_t: float = 1.0 if activity == ACT_SLEEP else 0.0
	if lie_t != w_lie:
		w_lie = lerpf(w_lie, lie_t, 1.0 - exp(-dt * 2.0))
	var moving: bool = speed > 0.12 and ds > 0.0
	w_walk = lerpf(w_walk, 1.0 if moving else 0.0, follow)
	_crowd_settled = not moving and absf(w_sit - sit_t) < 0.003 and absf(w_lie - lie_t) < 0.003 and w_walk < 0.005
	stride = lerpf(stride, stride_for(maxf(speed, 0.3)), 1.0 - exp(-dt * 3.0))
	phase += ds / maxf(stride, 0.2)
	var s: float = _stature_scale
	var h_des: float = lerpf(_hip_height, _hip_height * 0.985, w_walk)
	var lr: float = leg_len * 0.997
	var z_l: float = 0.0
	var y_l: float = ankle_h
	var z_r: float = 0.0
	var y_r: float = ankle_h
	var limit: float = h_des
	var roll := 0.0
	var pace_scale := 1.0
	_crowd_roll_l = 0
	_crowd_roll_r = 0
	crowd_load = 0.0
	if w_walk > 0.01:
		# The duty and reach curves share one transition. At walking
		# speed its weight is exactly zero.
		# Keep the same multiplication order as _landing_offset.
		var beta: float
		var ahead: float
		if speed <= WALK_MAX:
			beta = WALK_DUTY
			ahead = beta * stride * WALK_REACH
		else:
			var run := smoothstep(WALK_MAX, RUN_MIN, speed)
			beta = lerpf(WALK_DUTY, RUN_DUTY, run)
			ahead = beta * stride * lerpf(WALK_REACH, RUN_REACH, run)
		# Match the near heel strike only while both feet can share
		# support. Fade out by the first flight phase (duty below 0.5).
		var heel_start := 0.5 * beta
		if beta > 0.5 and not airborne and (activity == ACT_WALK or activity == ACT_IDLE) and w_sit < 0.001 and w_lie < 0.001:
			var walk := 1.0 if speed <= WALK_MAX else smoothstep(0.5, WALK_DUTY, beta)
			h_des -= _strike_dip(ahead, walk)
			# Start rolling over the toes as the opposite heel takes load.
			heel_start = lerpf(heel_start, 0.5, walk)
			# Activity can switch to idle before the last foot has landed.
			# Finish the roll with the same walk weight as the leg.
			roll = walk
			pace_scale = lerpf(1.0, crowd_stride_scale, walk)
		# Same mid-stance transfer as the near hips. Fade it out in flight.
		crowd_load = cos(TAU * (phase - beta * 0.5)) * w_walk * (1.0 - w_sit) * (1.0 - w_lie) * (beta - 0.27) / 0.35
		for side: int in 2:
			var psi: float = fposmod(phase + (0.0 if side == 0 else 0.5), 1.0)
			var z: float
			var y: float
			var a := 0.0
			if psi < beta:
				z = ahead - psi * stride
				y = ankle_h
				if psi > heel_start:
					a = 0.7 * smoothstep(heel_start, beta, psi)
			else:
				var u: float = (psi - beta) / (1.0 - beta)
				z = lerpf(ahead - beta * stride, ahead, smoothstep(0.0, 1.0, u))
				y = ankle_h + 0.075 * s * sin(PI * u) * (w_walk if roll > 0.0 else 1.0)
				# Carry the raised ankle through toe-off and release the pitch
				# over the first half of swing, as on the near rig.
				if roll > 0.0:
					if u < 0.49:
						a = 0.7 * (1.0 - smoothstep(0.0, 0.49, u))
					elif u > 0.55:
						a = _heel_angle(u)
			z *= pace_scale
			if a != 0.0:
				if roll > 0.0:
					# Fade the ankle and sole together on starting and stopping.
					# Retain the original stance lift as the run takes over.
					var pitch := a * roll * w_walk
					var step := roundi(128.0 * pitch)
					if side == 0:
						_crowd_roll_l = step
					else:
						_crowd_roll_r = step
					a = pitch + (a * (1.0 - roll) if psi < beta else 0.0)
				# The ankle traces an arc about the ball on push-off, then
				# about the back of the sole as the toes lift before contact.
				var pivot := ball_vec.z if a > 0.0 else -_heel_pivot_distance
				var dc := cos(a) - 1.0
				var sa := sin(a)
				y += ankle_h * dc + pivot * sa
				z += roll * ankle_h * sa - pivot * dc
			if psi < beta:
				# Limit reach using the fading step, not a full stride when stopped.
				var hz: float = absf(z * w_walk if roll > 0.0 else z)
				if hz < lr:
					limit = minf(limit, y + sqrt(lr * lr - hz * hz))
			z *= w_walk
			if side == 0:
				z_l = z
				y_l = y
			else:
				z_r = z
				y_r = y
	var h: float = minf(h_des, limit)
	if roll > 0.0:
		# Ease up from contact before solving both knees. Lowering the
		# root after the solve would push the planted shoe underground.
		_pelvis_h = lerpf(_pelvis_h, h, 1.0 - exp(-dt * 25.0))
		h = minf(_pelvis_h, h)
	else:
		_pelvis_h = _hip_height
	var left: Vector2 = _sagittal_angles(z_l, h - y_l)
	# Both ankles have the same rest target below the gait threshold.
	var right := left if w_walk <= 0.01 else _sagittal_angles(z_r, h - y_r)
	var sitting: float = w_sit * (1.0 - w_lie)
	crowd_arm = _crowd_arms(sitting, turn)
	var body_b := Basis(Vector3.UP, _heading_s)
	var y0: float = floor_y + (h - _hip_height)
	if sitting == 0.0 and w_lie <= 0.001:
		# Upright walkers need neither chair offsets nor joint blending.
		crowd_hip_l = left.x
		crowd_knee_l = left.y
		crowd_hip_r = right.x
		crowd_knee_r = right.y
		crowd_root = Transform3D(body_b, Vector3(pos.x, y0, pos.z))
		root = crowd_root
		return
	crowd_hip_l = lerpf(left.x, PI * 0.5, sitting)
	crowd_knee_l = lerpf(left.y, PI * 0.5, sitting)
	crowd_hip_r = lerpf(right.x, PI * 0.5, sitting)
	crowd_knee_r = lerpf(right.y, PI * 0.5, sitting)
	var sit_y: float = pos.y + 0.095 * s - _hip_height
	var stand := Transform3D(body_b, Vector3(pos.x, lerpf(y0, sit_y, sitting), pos.z) + body_b * Vector3(0.0, 0.0, -0.04 * s * sitting))
	if w_lie > 0.001:
		var lie_b := Basis(Vector3.UP, lie_yaw) * Basis(Vector3.RIGHT, -PI * 0.5)
		var head_dir := Vector3(-sin(lie_yaw), 0.0, -cos(lie_yaw))
		var lo: Vector3 = Vector3(pos.x, pos.y + p.chest_d * 0.5, pos.z) - head_dir * (p.height * 0.48)
		crowd_root = Transform3D(Basis(stand.basis.get_rotation_quaternion().slerp(lie_b.get_rotation_quaternion(), w_lie)), stand.origin.lerp(lo, w_lie))
	else:
		crowd_root = stand
	root = crowd_root


## Write the current gait straight from the pose, including on ticks
## that only move the root. The renderer still owns slot packing.
func add_to_crowd(renderer: CrowdRenderer, kind: int, look: Vector3i, body_scale: Vector3) -> bool:
	# Signed thigh angles fit inside (-4, 4). Carry the shoe pitch in
	# whole eight-radian steps without another instance attribute.
	return renderer.add(kind, crowd_root, look, outdoors, crowd_arm,
			crowd_hip_l + 8.0 * _crowd_roll_l, crowd_knee_l,
			crowd_hip_r + 8.0 * _crowd_roll_r, crowd_knee_r, crowd_load, crowd_yaw,
			attention.x, body_scale, crowd_jaw, crowd_pitch, attention.y)


# One exact float32 word per resident, same buffer and draw count as
# before. Four 6-bit angles at 1/24 rad (~1.2 degrees max rounding error).
# Encode once on the CPU, decode in human_crowd.gdshader.
static func _pack_arms(left: float, el: float, right: float, er: float) -> float:
	var angles := Vector4(left + 1.0, el, right + 1.0, er)
	var q := Vector4i((angles * 24.0).round().clampf(0.0, 63.0))
	return float(q.x | q.y << 6 | q.z << 12 | q.w << 18)


func _crowd_arms(sitting: float, turn: float = -1.0) -> float:
	if activity == ACT_WORK:
		return _pack_arms(0.62, 1.25, 0.62, 1.25)
	if activity == ACT_DISTRESS:
		var up: float = 0.9 + 0.6 * sin(t * 1.4 + _seed_f * 6.0)
		return _pack_arms(up, 0.2 + up * 1.45, up, 0.2 + up * 1.45)
	var sh: float = lerpf(-0.08, 0.42, sitting)
	var el: float = lerpf(0.21, 0.75, sitting)
	if activity == ACT_TALK:
		var lift: float = _talk_beat(turn if turn >= 0.0 else _talk_turn()) * (1.0 - 0.45 * sitting)
		if _bias > 0.0:
			return _pack_arms(sh + lift * 0.58, el + lift * 1.28, sh, el)
		return _pack_arms(sh, el, sh + lift * 0.58, el + lift * 1.28)
	if activity != ACT_IDLE and activity != ACT_WALK:
		return _pack_arms(sh, el, sh, el)
	# Match the opposing heel strike and arm use of the near rig.
	var swing: float = _swing * cos(TAU * phase - 0.35) * w_walk * minf(speed / 1.4, 1.0)
	var l: float = sh - swing * (1.0 + 0.15 * _bias)
	var r: float = sh + swing * (1.0 - 0.15 * _bias)
	var flex: float = el + 0.09 * w_walk
	if speed < 2.5 and sitting < 0.5:
		match _street_carriage if outdoors else _carriage:
			Carriage.LOW:
				return _pack_arms(-0.36, 1.17, -0.36, 1.17)
			Carriage.LEFT:
				if not outdoors or p.bag == BodyParams.Bag.NONE:
					return _pack_arms(POCKET_PITCH, POCKET_BEND, r, flex + swing * 0.4)
				return _pack_arms(0.08, 2.37, r, flex + swing * 0.4)
			Carriage.RIGHT:
				if not outdoors or p.bag == BodyParams.Bag.NONE:
					return _pack_arms(l, flex - swing * 0.4, POCKET_PITCH, POCKET_BEND)
				return _pack_arms(l, flex - swing * 0.4, 0.08, 2.37)
			Carriage.FREE:
				if activity == ACT_WALK and (not outdoors or p.bag == BodyParams.Bag.NONE):
					return _pack_arms(l, flex - swing * 0.4 + _elbow_ease.x * w_walk, r, flex + swing * 0.4 + _elbow_ease.y * w_walk)
	return _pack_arms(l, flex - swing * 0.4, r, flex + swing * 0.4)


## Thigh angle from vertical (forward +) and knee flexion. The joint
## angles share the hip-to-ankle distance and the thigh angle to that line.
func _sagittal_angles(dz: float, dy: float) -> Vector2:
	var dist: float = clampf(sqrt(dz * dz + dy * dy), 0.05, leg_len * 0.9995)
	var d2: float = dist * dist
	var a1: float = acos(clampf((d2 + _leg_diff_sq) / (2.0 * l_thigh * dist), -1.0, 1.0))
	var a2: float = acos(clampf((d2 - _leg_diff_sq) / (2.0 * l_shin * dist), -1.0, 1.0))
	return Vector2(atan2(dz, dy) + a1, a1 + a2)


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
