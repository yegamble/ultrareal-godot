class_name HumanAnatomy
extends RefCounted
## Checks a pose of the human rig against what living joints can do: how joint
## angles are measured, the limits they keep, how fast they can move, and a
## validator that reports every joint past them. Test tool, not used per frame.
##
## Numbers and coupling rules (C1..C12): the owner's R8 joint-limit research
## report, reproduced with its published sources in
## docs/reports/people-joint-limits.md. "assumed" marks a value the report has
## no row for.
##
## FRAMES. Neutral is standing with the arms hanging, thumbs forward, feet
## straight ahead. The rig rests with the arms slightly out and the spine
## joints offset, so each limb and spine bone gets a constant correction C (the
## shortest turn from hanging / upright to its rest direction) and its
## anatomical frame is G * C. A joint's rotation is reference^-1 * child, the
## identity at neutral. The reference is the parent bone, except that the upper
## arm is measured against the chest, as a goniometer measures it.
##
## The angle code works in anatomical axes (x forward, y up, z to the figure's
## right); the rig has +Z forward and +X left. _to_anatomical converts.
##
## ANGLES. R = swing * twist about the bone's long axis. The swing's rotation
## vector lies across the bone and gives two components. Radians; one sign
## table serves both sides (the left side uses mirrored axes):
##
##   joint      flex (+)         abd (+)               twist (+)
##   spine x 4  bend forward     bend to the right     turn to the left
##   clavicle   elevation        protraction           backward roll
##   shoulder   flexion          abduction             external rotation
##   elbow      flexion          varus (bow inward)    forearm pronation
##   wrist      palmar flexion   radial deviation      (none; kept near zero)
##   hip        flexion          abduction             external rotation
##   knee       flexion          varus                 external rotation
##   ankle      dorsiflexion     abduction (toe out)   inversion
##   toes       extension        (none)                (none)
##
## LEVELS. Past a hard stop is an error, past the normal range of a healthy
## adult a warning. An injury flag frees one direction of one joint, by at most
## INJURY_ALLOWANCE.

enum Kind { LUMBAR, THORACIC, NECK, HEAD, CLAVICLE, SHOULDER, ELBOW, WRIST, HIP, KNEE, ANKLE, TOES }

## Joint j joins bone j + 1 of HumanSkeleton to its reference.
const JOINT_COUNT: int = 20
const LUMBAR: int = 0
const THORACIC: int = 1
const NECK: int = 2
const HEAD: int = 3
const CLAVICLE_L: int = 4
const SHOULDER_L: int = 5
const ELBOW_L: int = 6
const WRIST_L: int = 7
const CLAVICLE_R: int = 8
const SHOULDER_R: int = 9
const ELBOW_R: int = 10
const WRIST_R: int = 11
const HIP_L: int = 12
const KNEE_L: int = 13
const ANKLE_L: int = 14
const TOES_L: int = 15
const HIP_R: int = 16
const KNEE_R: int = 17
const ANKLE_R: int = 18
const TOES_R: int = 19

const KIND: PackedInt32Array = [
	Kind.LUMBAR, Kind.THORACIC, Kind.NECK, Kind.HEAD,
	Kind.CLAVICLE, Kind.SHOULDER, Kind.ELBOW, Kind.WRIST, Kind.CLAVICLE, Kind.SHOULDER, Kind.ELBOW, Kind.WRIST,
	Kind.HIP, Kind.KNEE, Kind.ANKLE, Kind.TOES, Kind.HIP, Kind.KNEE, Kind.ANKLE, Kind.TOES,
]
## -1 left, +1 right, 0 midline.
const SIDE: PackedInt32Array = [0, 0, 0, 0, -1, -1, -1, -1, 1, 1, 1, 1, -1, -1, -1, -1, 1, 1, 1, 1]

const KIND_NAMES: PackedStringArray = ["lumbar", "thoracic", "neck", "head", "clavicle", "shoulder", "elbow", "wrist", "hip", "knee", "ankle", "toes"]
## Per kind: flex, abd, twist.
const AXIS_NAMES: PackedStringArray = [
	"flexion", "side bend", "twist",                      # lumbar
	"flexion", "side bend", "twist",                      # thoracic
	"flexion", "side bend", "twist",                      # neck
	"flexion", "side bend", "twist",                      # head
	"elevation", "protraction", "backward roll",          # clavicle
	"flexion", "abduction", "external rotation",          # shoulder
	"flexion", "sideways bend", "pronation",              # elbow
	"flexion", "radial deviation", "twist",               # wrist
	"flexion", "abduction", "external rotation",          # hip
	"flexion", "sideways bend", "external rotation",      # knee
	"dorsiflexion", "abduction", "inversion",             # ankle
	"extension", "sideways bend", "twist",                # toes
]

## Rotation axes (flex, abd, twist) of each kind in anatomical axes, right
## side of the body.
const AXES: Array[Vector3] = [
	Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0),    # lumbar
	Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0),    # thoracic
	Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0),    # neck
	Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0),    # head
	Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1),    # clavicle: its long axis runs sideways
	Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, -1, 0),   # shoulder
	Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0),     # elbow
	Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0),     # wrist: the palm faces the thigh
	Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, -1, 0),   # hip
	Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0),   # knee
	Vector3(0, 0, 1), Vector3(0, -1, 0), Vector3(1, 0, 0),    # ankle: the foot's long axis runs forward
	Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(1, 0, 0),     # toes
]

## Degrees. Per kind: flex, abd, twist, each normal min, normal max, hard min,
## hard max.
const TABLE: PackedFloat64Array = [
	-20, 60, -30, 80,     -25, 25, -35, 35,    -7, 7, -12, 12,         # lumbar
	-12, 20, -20, 30,     -15, 15, -28, 28,    -25, 25, -35, 35,       # thoracic
	-40, 33, -50, 50,     -36, 36, -48, 48,    -34, 34, -45, 45,       # neck
	-25, 9, -38, 15,      -8, 8, -12, 12,      -38, 38, -47, 47,       # head
	-5, 30, -10, 45,      -20, 20, -30, 30,    0, 30, -10, 45,         # clavicle: textbook values, unverified by the report
	-60, 170, -80, 190,   -30, 160, -45, 190,  -70, 65, -100, 95,      # shoulder: twist with the arm at the side
	0, 145, -15, 160,     0, 0, -5, 5,         -85, 80, -105, 95,      # elbow: sideways bend assumed equal to the knee's
	-70, 80, -95, 105,    -36, 22, -50, 40,    0, 0, -10, 10,          # wrist: twist assumed
	-15, 125, -30, 150,   -25, 40, -45, 55,    -35, 40, -55, 60,       # hip: flexion with the knee bent
	0, 140, -10, 160,     0, 0, -5, 5,         -15, 25, -25, 45,       # knee: twist from 30 degrees of flexion on
	-50, 10, -75, 20,     -10, 10, -20, 20,    -15, 30, -35, 50,       # ankle: unloaded, knee straight; abduction assumed
	-30, 60, -45, 90,     0, 0, -5, 5,         0, 0, -5, 5,            # toes: sideways bend and twist assumed
]
const SHOULDER_TWIST_ABDUCTED: PackedFloat64Array = [-65, 90, -95, 115]
const NECK_PLUS_HEAD: PackedFloat64Array = [-65, 42, -83, 65, -44, 44, -60, 60, -72, 72, -90, 90]
const TOES_LOADED_NORMAL: float = 60.0  # C12
const TOES_LOADED_HARD: float = 70.0    # assumed: the low end of "passive 70 to 90"

const HARD_SLACK: float = 0.5           # degrees past a hard stop before an error (rounding room)
const NORMAL_SLACK: float = 2.5         # degrees past normal before a warning; measured walking has the knee at -2.4
const INJURY_ALLOWANCE: float = 30.0    # degrees one injured joint direction may give
const SWING_MEASURABLE: float = 150.0   # degrees of swing above which the shoulder's twist is not judged
const SPEED_MARGIN: float = 1.10        # the report gives about 7 % uncertainty on measured speeds

## Degrees per second. Per kind: flex, abd, twist, each everyday (reference
## only), maximal, 1 when the maximum was measured or 0 for a placeholder.
## Maximal 0: no data, no test. The trunk rows apply to lumbar plus thoracic
## together, the neck rows to neck plus head together.
const SPEED: PackedFloat64Array = [
	105, 450, 1,    75, 320, 0,    60, 500, 0,      # lumbar
	105, 450, 1,    75, 320, 0,    60, 500, 0,      # thoracic
	140, 490, 0,    90, 410, 0,    350, 780, 1,     # neck
	140, 490, 0,    90, 410, 0,    350, 780, 1,     # head
	35, 200, 0,     35, 200, 0,    35, 200, 0,      # clavicle
	220, 1070, 1,   180, 800, 0,   130, 9000, 1,    # shoulder: 9000 is a trained overarm throw
	270, 1600, 1,   0, 0, 0,       310, 1300, 0,    # elbow
	280, 2870, 1,   110, 500, 0,   0, 0, 0,         # wrist
	210, 810, 1,    50, 350, 0,    50, 700, 1,      # hip
	430, 1630, 1,   0, 0, 0,       75, 290, 0,      # knee
	290, 730, 1,    0, 0, 0,       85, 450, 0,      # ankle
	430, 0, 0,      0, 0, 0,       0, 0, 0,         # toes
]


## Joint angles of one pose, radians: flex, abd, twist per joint.
class Angles:
	var a := PackedFloat64Array()

	func _init() -> void:
		a.resize(JOINT_COUNT * 3)

	func flex(j: int) -> float:
		return a[j * 3]

	func abd(j: int) -> float:
		return a[j * 3 + 1]

	func twist(j: int) -> float:
		return a[j * 3 + 2]

	func put(j: int, f: float, s: float, t: float) -> void:
		a[j * 3] = f
		a[j * 3 + 1] = s
		a[j * 3 + 2] = t


class Injuries:
	var joints: int = 0          # bit j: joint j has failed
	var passive: bool = false    # limp or thrown: the speed caps are muscle limits and do not apply

	func joint(j: int) -> bool:
		return (joints >> j) & 1 == 1


## Range of one joint in one pose, radians, indexed flex, abd, twist.
class Limits:
	var lo := PackedFloat64Array([0, 0, 0])
	var hi := PackedFloat64Array([0, 0, 0])
	var is_cone: bool = false


## One axis past a limit or speed cap.
class Finding:
	var joint: String      # kind name without side, "neck+head" or "trunk"
	var axis: String       # "swing" for the flex/abd cone of a ball joint
	var error: bool
	var speed: bool        # speed cap instead of a joint limit
	var past: float        # degrees past the limit; for speeds the fraction of the cap
	var angles: Vector3    # flex, abd, twist in degrees when found


class Report:
	const MAX_LINES: int = 12
	var errors: int = 0
	var warnings: int = 0
	var margin := PackedFloat64Array()   # degrees left before the hard stop; negative: past it
	var speed := PackedFloat64Array()    # fastest motion as a fraction of its cap
	var text: String = ""                # one line per counted finding, at most MAX_LINES
	var findings: Array[Finding] = []    # every axis past a limit; errors / warnings count one per joint

	func _init() -> void:
		margin.resize(JOINT_COUNT)
		speed.resize(JOINT_COUNT)

	func note(error: bool, line: String) -> void:
		if errors + warnings < MAX_LINES:
			text += ("error: " if error else "warning: ") + line + "\n"
		if error:
			errors += 1
		else:
			warnings += 1

	func find(joint: String, axis: String, error: bool, is_speed: bool, past: float, angles: Vector3) -> void:
		var f := Finding.new()
		f.joint = joint
		f.axis = axis
		f.error = error
		f.speed = is_speed
		f.past = past
		f.angles = angles
		findings.append(f)


## How far one joint is past its limits, degrees: the swing of a ball joint or
## the main angle of a hinge, a hinge's second axis, twist.
class Excess:
	var past := PackedFloat64Array([0, 0, 0])
	var room: float = 0.0

	func worst() -> int:
		if past[0] >= past[1] and past[0] >= past[2]:
			return 0
		return 1 if past[1] >= past[2] else 2

	func count(slack: float) -> int:
		return int(past[0] > slack) + int(past[1] > slack) + int(past[2] > slack)


static func joint_name(j: int) -> String:
	return KIND_NAMES[KIND[j]] + ("" if SIDE[j] == 0 else ("_L" if SIDE[j] < 0 else "_R"))


## The bone a joint's rotation is measured against.
static func reference_bone(j: int) -> int:
	return HumanSkeleton.CHEST if KIND[j] == Kind.SHOULDER else HumanSkeleton.PARENTS[j + 1]


# --- angles ---------------------------------------------------------------------------------

## A rotation of the rig's axes expressed in anatomical axes, and back.
static func _to_anatomical(q: Quaternion) -> Quaternion:
	return Quaternion(q.z, q.y, -q.x, q.w)


static func _to_rig(q: Quaternion) -> Quaternion:
	return Quaternion(-q.z, q.y, q.x, q.w)


## Per bone: turn from the neutral long axis to the rest direction. Hips, head,
## clavicles, feet and toes already rest in their neutral frame; the hand
## continues its forearm.
static func _corrections(p: BodyParams) -> Array[Quaternion]:
	var at: PackedVector3Array = HumanSkeleton.joints(p)
	var c: Array[Quaternion] = []
	c.resize(JOINT_COUNT + 1)
	c[HumanSkeleton.HIPS] = Quaternion.IDENTITY
	for j: int in JOINT_COUNT:
		var bone: int = j + 1
		match KIND[j]:
			Kind.LUMBAR, Kind.THORACIC, Kind.NECK:
				c[bone] = Quaternion(Vector3.UP, (at[bone + 1] - at[bone]).normalized())
			Kind.SHOULDER, Kind.ELBOW, Kind.HIP, Kind.KNEE:
				c[bone] = Quaternion(Vector3.DOWN, (at[bone + 1] - at[bone]).normalized())
			Kind.WRIST:
				c[bone] = c[bone - 1]
			_:
				c[bone] = Quaternion.IDENTITY
	return c


## Rotation axis [param i] of a joint in its reference frame. The mirror image
## of a rotation axis keeps its z part and flips the other two.
static func _axis(j: int, i: int) -> Vector3:
	var e: Vector3 = AXES[KIND[j] * 3 + i]
	return Vector3(-e.x, -e.y, e.z) if SIDE[j] < 0 else e


static func _turn(rotation_vector: Vector3) -> Quaternion:
	var angle: float = rotation_vector.length()
	return Quaternion(rotation_vector / angle, angle) if angle > 1e-12 else Quaternion.IDENTITY


static func _rotation_vector(q: Quaternion) -> Vector3:
	var v := Vector3(q.x, q.y, q.z) * (-1.0 if q.w < 0.0 else 1.0)
	var s: float = v.length()
	return v * (2.0 * atan2(s, absf(q.w)) / s) if s > 1e-12 else Vector3.ZERO


## Rotation of joint [param j] at these angles, anatomical axes.
static func _joint_rotation(j: int, q: Angles) -> Quaternion:
	return _turn(_axis(j, 0) * q.flex(j) + _axis(j, 1) * q.abd(j)) * _turn(_axis(j, 2) * q.twist(j))


static func _split(j: int, r: Quaternion, out: Angles) -> void:
	var flex: Vector3 = _axis(j, 0)
	var along: Vector3 = _axis(j, 2)
	var to: Vector3 = r * along
	var c: Vector3 = along.cross(to)
	var s: float = c.length()
	var w: Vector3 = (c / s if s > 1e-12 else flex) * atan2(s, along.dot(to))
	var u: Vector3 = _turn(w).inverse() * (r * flex)   # where the twist alone leaves the flexion axis
	out.put(j, w.dot(flex), w.dot(_axis(j, 1)), atan2(u.dot(along.cross(flex)), u.dot(flex)))


## Joint angles of a posed rig, from [method HumanPose.fk].
static func measure(p: BodyParams, g: Array[Transform3D]) -> Angles:
	var c: Array[Quaternion] = _corrections(p)
	var frame: Array[Quaternion] = []
	frame.resize(JOINT_COUNT + 1)
	for i: int in JOINT_COUNT + 1:
		frame[i] = g[i].basis.get_rotation_quaternion() * c[i]
	var q := Angles.new()
	for j: int in JOINT_COUNT:
		_split(j, _to_anatomical(frame[reference_bone(j)].inverse() * frame[j + 1]), q)
	return q


## The inverse of [method measure]: local bone rotations (hips first, identity).
static func rotations(p: BodyParams, q: Angles) -> Array[Quaternion]:
	var c: Array[Quaternion] = _corrections(p)
	var g: Array[Quaternion] = [Quaternion.IDENTITY]
	var local: Array[Quaternion] = [Quaternion.IDENTITY]
	for j: int in JOINT_COUNT:   # parents come before their children
		var ref: int = reference_bone(j)
		g.append((g[ref] * c[ref] * _to_rig(_joint_rotation(j, q)) * c[j + 1].inverse()).normalized())
		local.append((g[HumanSkeleton.PARENTS[j + 1]].inverse() * g[j + 1]).normalized())
	return local


# --- limits ---------------------------------------------------------------------------------

static func neck_plus_head(hard: bool) -> Limits:
	var l := Limits.new()
	l.is_cone = true
	_fill(l, NECK_PLUS_HEAD, 0, hard)
	return l


## Ball joints limit flex and abd together (a cone), hinges axis by axis.
static func _is_ball(kind: int) -> bool:
	return kind != Kind.ELBOW and kind != Kind.KNEE and kind != Kind.ANKLE and kind != Kind.TOES


static func _fill(l: Limits, rows: PackedFloat64Array, at: int, hard: bool) -> void:
	var o: int = at + (2 if hard else 0)
	for i: int in 3:
		l.lo[i] = deg_to_rad(rows[o + 4 * i])
		l.hi[i] = deg_to_rad(rows[o + 4 * i + 1])


## The limits of one joint in the pose [param q]: its table row with the
## coupling rules applied. [param loaded]: the foot on that side carries weight.
static func limits(joint: int, q: Angles, hard: bool, loaded: bool = false) -> Limits:
	var kind: int = KIND[joint]
	var l := Limits.new()
	l.is_cone = _is_ball(kind)
	_fill(l, TABLE, kind * 12, hard)
	match kind:
		Kind.SHOULDER:   # C6: the rotation range moves with elevation, linear between the two rows
			var u: float = clampf(rad_to_deg(_elevation(joint, q)) / 90.0, 0.0, 1.0)
			var o: int = 2 if hard else 0
			l.lo[2] = lerpf(l.lo[2], deg_to_rad(SHOULDER_TWIST_ABDUCTED[o]), u)
			l.hi[2] = lerpf(l.hi[2], deg_to_rad(SHOULDER_TWIST_ABDUCTED[o + 1]), u)
		Kind.HIP:   # C1: hamstrings. C11: 9 degrees less external rotation at 90 of flexion (both levels)
			var knee: float = maxf(0.0, rad_to_deg(q.flex(joint + 1)))
			l.hi[0] = deg_to_rad(minf(150.0, 95.0 + 0.6 * knee) if hard else minf(125.0, 70.0 + 0.6 * knee))
			l.hi[2] -= deg_to_rad(9.0 * clampf(rad_to_deg(q.flex(joint)) / 90.0, 0.0, 1.0))
		Kind.KNEE:   # C5: a straight knee does not twist
			var knee: float = maxf(0.0, rad_to_deg(q.flex(joint)))
			var scale: float = 0.1 * knee if knee < 5.0 else minf(1.0, 0.5 + 0.02 * (knee - 5.0))
			l.lo[2] *= scale
			l.hi[2] *= scale
		Kind.ANKLE:   # C2: calf muscles and load
			var g: float = clampf(rad_to_deg(q.flex(joint - 1)) / 20.0, 0.0, 1.0)
			if hard:
				l.hi[0] = deg_to_rad(40.0 + 12.0 * g if loaded else 20.0 + 15.0 * g)
			else:
				l.hi[0] = deg_to_rad(25.0 + 13.0 * g if loaded else 10.0 + 10.0 * g)
		Kind.TOES:
			if loaded:
				l.hi[0] = deg_to_rad(TOES_LOADED_HARD if hard else TOES_LOADED_NORMAL)
	return l


static func _elevation(joint: int, q: Angles) -> float:
	return sqrt(q.flex(joint) * q.flex(joint) + q.abd(joint) * q.abd(joint))


## Elliptical swing cone of a ball joint: 1 on the boundary, less inside.
static func cone(flex: float, abd: float, l: Limits) -> float:
	var f: float = l.hi[0] if flex >= 0.0 else -l.lo[0]
	var a: float = l.hi[1] if abd >= 0.0 else -l.lo[1]
	var x: float = flex / f if f > 0.0 else (0.0 if flex == 0.0 else 1e9)
	var y: float = abd / a if a > 0.0 else (0.0 if abd == 0.0 else 1e9)
	return x * x + y * y


## C6: external rotation an arm needs once raised above shoulder height.
static func shoulder_twist_needed(elevation: float) -> float:
	return deg_to_rad(35.0) * (elevation - PI / 2.0) / (PI / 2.0) if elevation > PI / 2.0 else 0.0


## The same angles pulled back inside the limits. Injured joints are left alone.
static func limited(q: Angles, hard: bool, loaded_left: bool, loaded_right: bool, inj: Injuries = null) -> Angles:
	var out := Angles.new()
	out.a = q.a.duplicate()
	if inj == null:
		inj = Injuries.new()
	for j: int in [KNEE_L, KNEE_R]:   # hips and ankles depend on the knees
		_pull(j, out, hard, loaded_left, loaded_right, inj)
	for j: int in JOINT_COUNT:
		if KIND[j] != Kind.KNEE:
			_pull(j, out, hard, loaded_left, loaded_right, inj)
	if not inj.joint(NECK) and not inj.joint(HEAD):   # C9: the neck gives way
		var l: Limits = neck_plus_head(hard)
		var f: float = out.flex(NECK) + out.flex(HEAD)
		var s: float = out.abd(NECK) + out.abd(HEAD)
		var k: float = 1.0 / sqrt(maxf(1.0, cone(f, s, l)))
		var t: float = clampf(out.twist(NECK) + out.twist(HEAD), l.lo[2], l.hi[2])
		out.put(NECK, f * k - out.flex(HEAD), s * k - out.abd(HEAD), t - out.twist(HEAD))
	return out


static func _pull(j: int, q: Angles, hard: bool, loaded_left: bool, loaded_right: bool, inj: Injuries) -> void:
	if inj.joint(j):
		return
	var loaded: bool = loaded_left if SIDE[j] < 0 else loaded_right
	var l: Limits = limits(j, q, hard, loaded)
	var f: float = q.flex(j)
	var s: float = q.abd(j)
	if l.is_cone:
		var k: float = 1.0 / sqrt(maxf(1.0, cone(f, s, l)))
		f *= k
		s *= k
	else:
		f = clampf(f, l.lo[0], l.hi[0])
		s = clampf(s, l.lo[1], l.hi[1])
	q.put(j, f, s, q.twist(j))
	l = limits(j, q, hard, loaded)   # the twist range depends on the swing just set
	q.put(j, f, s, clampf(q.twist(j), l.lo[2], l.hi[2]))


# --- validator ------------------------------------------------------------------------------

static func _beyond(x: float, lo: float, hi: float) -> float:
	return maxf(0.0, maxf(lo - x, x - hi))


static func _swing_excess(flex: float, abd: float, twist: float, l: Limits, long_way: bool, judge_twist: bool) -> Excess:
	var e := Excess.new()
	var swing: float = sqrt(flex * flex + abd * abd)
	var c: float = cone(flex, abd, l)
	if long_way and swing > 0.0:   # the same pose as a turn the other way round, for limits past 180 degrees
		var k: float = -(TAU - swing) / swing
		var c2: float = cone(flex * k, abd * k, l)
		if c2 < c:
			c = c2
			swing = TAU - swing
	var rho: float = sqrt(c)
	e.past[0] = rad_to_deg(swing * (1.0 - 1.0 / rho)) if rho > 1.0 else 0.0
	if rho > 1e-9:
		e.room = rad_to_deg(swing * (1.0 / rho - 1.0))
	else:
		e.room = rad_to_deg(minf(minf(-l.lo[0], l.hi[0]), minf(-l.lo[1], l.hi[1])))
	if judge_twist:
		e.past[2] = rad_to_deg(_beyond(twist, l.lo[2], l.hi[2]))
	return e


static func _excess(j: int, q: Angles, hard: bool, loaded: bool) -> Excess:
	var l: Limits = limits(j, q, hard, loaded)
	if l.is_cone:
		var shoulder: bool = KIND[j] == Kind.SHOULDER
		return _swing_excess(q.flex(j), q.abd(j), q.twist(j), l, shoulder, not shoulder or _elevation(j, q) <= deg_to_rad(SWING_MEASURABLE))
	var e := Excess.new()
	for i: int in 3:
		e.past[i] = rad_to_deg(_beyond(q.a[j * 3 + i], l.lo[i], l.hi[i]))
	e.room = rad_to_deg(minf(q.flex(j) - l.lo[0], l.hi[0] - q.flex(j)))
	return e


## Name of a limit's axis: a ball joint's flex and abd are judged together.
static func _limit_name(kind: int, i: int, is_cone: bool) -> String:
	return "swing" if is_cone and i == 0 else AXIS_NAMES[kind * 3 + i]


static func _angles_text(at: Vector3) -> String:
	return "(flex %.1f, abd %.1f, twist %.1f)" % [at.x, at.y, at.z]


## Records every axis past a limit, at the level it is past.
static func _find_axes(r: Report, who: String, kind: int, is_cone: bool, hard: Excess, normal: Excess, at: Vector3) -> void:
	for i: int in 3:
		var axis: String = _limit_name(kind, i, is_cone)
		if hard.past[i] > HARD_SLACK:
			r.find(who, axis, true, false, hard.past[i], at)
		elif normal.past[i] > NORMAL_SLACK:
			r.find(who, axis, false, false, normal.past[i], at)


## Checks one pose, and its motion since [param before] (null: no speeds) over
## [param dt] seconds. [param loaded_left] / [param loaded_right]: that foot
## carries body weight (raises the ankle's range, lowers the toes').
static func validate(_p: BodyParams, now: Angles, before: Angles, dt: float, inj: Injuries, loaded_left: bool, loaded_right: bool) -> Report:
	var r := Report.new()
	if inj == null:
		inj = Injuries.new()
	for x: float in now.a:
		if not is_finite(x):   # NaN fails every comparison below, so it would pass
			r.note(true, "the pose has a non-finite angle")
			r.find("pose", "non-finite", true, false, INF, Vector3.ZERO)
			return r
	for j: int in JOINT_COUNT:
		var loaded: bool = loaded_left if SIDE[j] < 0 else loaded_right
		var hard: Excess = _excess(j, now, true, loaded)
		var normal: Excess = _excess(j, now, false, loaded)
		var kind: int = KIND[j]
		var is_cone: bool = _is_ball(kind)
		var at := Vector3(rad_to_deg(now.flex(j)), rad_to_deg(now.abd(j)), rad_to_deg(now.twist(j)))
		var w: int = hard.worst()
		var n: int = normal.worst()
		# The straight knee's twist range is zero: ignore 32-bit rounding there.
		r.margin[j] = -hard.past[w] if hard.past[w] > 1e-3 else hard.room
		if inj.joint(j):
			if hard.count(HARD_SLACK) > 1:
				r.note(true, "%s: injured, but past its hard stops in %d directions; an injury frees one %s" % [joint_name(j), hard.count(HARD_SLACK), _angles_text(at)])
				_find_axes(r, KIND_NAMES[kind], kind, is_cone, hard, normal, at)
			elif hard.past[w] > INJURY_ALLOWANCE + HARD_SLACK:
				r.note(true, "%s: injured, but %s is %.1f deg past the hard stop; an injury allows 30 %s" % [joint_name(j), _limit_name(kind, w, is_cone), hard.past[w], _angles_text(at)])
				_find_axes(r, KIND_NAMES[kind], kind, is_cone, hard, normal, at)
			continue
		_find_axes(r, KIND_NAMES[kind], kind, is_cone, hard, normal, at)
		if hard.past[w] > HARD_SLACK:
			r.note(true, "%s: %s is %.1f deg past its hard stop %s" % [joint_name(j), _limit_name(kind, w, is_cone), hard.past[w], _angles_text(at)])
		elif normal.past[n] > NORMAL_SLACK:
			r.note(false, "%s: %s is %.1f deg outside the normal range %s" % [joint_name(j), _limit_name(kind, n, is_cone), normal.past[n], _angles_text(at)])
		elif kind == Kind.SHOULDER:   # C6, a warning only: the amount depends on how the twist is measured
			var raised: float = _elevation(j, now)
			var needed: float = shoulder_twist_needed(raised)
			var missing: float = rad_to_deg(needed - now.twist(j))
			if needed > 0.0 and raised <= deg_to_rad(SWING_MEASURABLE) and missing > NORMAL_SLACK:
				r.note(false, "%s: raised %.0f deg, which needs %.0f deg of external rotation %s" % [joint_name(j), rad_to_deg(raised), rad_to_deg(needed), _angles_text(at)])
				r.find("shoulder", "rotation when raised", false, false, missing, at)
	if not inj.joint(NECK) and not inj.joint(HEAD):   # C9
		_check_neck_sum(r, now)
	if before != null and dt > 0.0 and not inj.passive:
		_check_speeds(r, now, before, dt, inj)
	return r


static func _check_neck_sum(r: Report, q: Angles) -> void:
	var f: float = q.flex(NECK) + q.flex(HEAD)
	var s: float = q.abd(NECK) + q.abd(HEAD)
	var t: float = q.twist(NECK) + q.twist(HEAD)
	var hard: Excess = _swing_excess(f, s, t, neck_plus_head(true), false, true)
	var normal: Excess = _swing_excess(f, s, t, neck_plus_head(false), false, true)
	_find_axes(r, "neck+head", Kind.NECK, true, hard, normal, Vector3(rad_to_deg(f), rad_to_deg(s), rad_to_deg(t)))
	var w: int = hard.worst()
	var n: int = normal.worst()
	if hard.past[w] > HARD_SLACK:
		r.note(true, "neck plus head: %s is %.1f deg past the whole-neck hard stop" % ["swing" if w == 0 else "twist", hard.past[w]])
		r.margin[NECK] = minf(r.margin[NECK], -hard.past[w])
		r.margin[HEAD] = minf(r.margin[HEAD], -hard.past[w])
	elif normal.past[n] > NORMAL_SLACK:
		r.note(false, "neck plus head: %s is %.1f deg outside the whole-neck normal range" % ["swing" if n == 0 else "twist", normal.past[n]])


## The rates come from the angular velocity between the two poses, not from
## differences of the angles: twist is the bone's spin about its own long axis,
## flex and side the two parts across it.
static func _check_speeds(r: Report, now: Angles, before: Angles, dt: float, inj: Injuries) -> void:
	var rate := PackedFloat64Array()   # deg/s
	rate.resize(JOINT_COUNT * 3)
	for j: int in JOINT_COUNT:
		var r1: Quaternion = _joint_rotation(j, now)
		var w: Vector3 = _rotation_vector(r1 * _joint_rotation(j, before).inverse()) / dt
		var along: Vector3 = r1 * _axis(j, 2)
		var tw: float = w.dot(along)
		var ws: Vector3 = w - along * tw
		var fl: float = ws.dot(_axis(j, 0))
		rate[j * 3] = rad_to_deg(fl)
		rate[j * 3 + 1] = rad_to_deg(sqrt(maxf(0.0, ws.length_squared() - fl * fl)))
		rate[j * 3 + 2] = rad_to_deg(tw)
	_check_rates(r, now, "trunk", rate, LUMBAR, THORACIC, inj)
	_check_rates(r, now, "neck+head", rate, NECK, HEAD, inj)
	for j: int in range(HEAD + 1, JOINT_COUNT):
		_check_rates(r, now, "", rate, j, j, inj)


## Caps of one joint, or of two joints (j0 != j1) that share one set of caps.
static func _check_rates(r: Report, q: Angles, who: String, rate: PackedFloat64Array, j0: int, j1: int, inj: Injuries) -> void:
	if inj.joint(j0) or inj.joint(j1):
		return
	var kind: int = KIND[j0]
	for i: int in 3:
		var maximal: float = SPEED[kind * 9 + i * 3 + 1]
		if maximal <= 0.0:
			continue
		var measured: bool = SPEED[kind * 9 + i * 3 + 2] > 0.0
		var v: float = absf(rate[j0 * 3 + i] + (rate[j1 * 3 + i] if j1 != j0 else 0.0))
		var part: float = v / maximal
		r.speed[j0] = maxf(r.speed[j0], part)
		r.speed[j1] = maxf(r.speed[j1], part)
		if part > SPEED_MARGIN:
			r.note(measured, "%s: %s moves at %.0f deg/s; the %s cap is %.0f" % [joint_name(j0) if who == "" else who, AXIS_NAMES[kind * 3 + i], v, "measured" if measured else "placeholder", maximal])
			r.find(KIND_NAMES[kind] if who == "" else who, AXIS_NAMES[kind * 3 + i], measured, true, part, Vector3(rad_to_deg(q.flex(j0)), rad_to_deg(q.abd(j0)), rad_to_deg(q.twist(j0))))
