extends TestCase
## Sweeps the poses the game shows through HumanAnatomy: every activity and
## gait of HumanPose on the four canonical bodies, at 60 Hz. Findings and
## their causes: docs/reports/people-joint-limits.md.

const A := preload("res://people/human_anatomy.gd")
const DT: float = 1.0 / 60.0
const BODIES: PackedStringArray = ["male", "female", "child", "elder"]

## Errors in today's poses, "group|joint|axis|limit or speed": fix the pose,
## then delete the entry. An error missing here fails the sweep, and so does an
## entry that no longer occurs. Worst excess: degrees past the hard stop, or
## the speed as a multiple of the measured cap.
const KNOWN: PackedStringArray = [
	"bumped: stop|ankle|dorsiflexion|limit",      # 12.4 deg (child)
	"bumped: stop|ankle|dorsiflexion|speed",      # x1.28 of cap (child)
	"bumped: stop|elbow|sideways bend|limit",     # 26.1 deg (elder)
	"bumped: stumble|ankle|dorsiflexion|limit",   # 12.4 deg (child)
	"bumped: stumble|ankle|dorsiflexion|speed",   # x1.28 of cap (child)
	"bumped: stumble|elbow|sideways bend|limit",  # 26.1 deg (elder)
	"crouch walk|ankle|dorsiflexion|limit",       # 54.3 deg (child)
	"crouch walk|ankle|dorsiflexion|speed",       # x1.44 of cap (female)
	"crouch|ankle|dorsiflexion|limit",            # 4.4 deg (child)
	"crouch|elbow|sideways bend|limit",           # 8.8 deg (elder)
	"crowd walk|hip|swing|limit",                 # 1.0 deg (male)
	"distress|elbow|sideways bend|limit",         # 31.7 deg (elder)
	"distress|shoulder|swing|limit",              # 52.4 deg (child)
	"idle|elbow|sideways bend|limit",             # 28.9 deg (child)
	"jump|ankle|abduction|limit",                 # 62.4 deg (child)
	"jump|ankle|dorsiflexion|limit",              # 142.3 deg (child)
	"jump|ankle|dorsiflexion|speed",              # x7.26 of cap (child)
	"jump|ankle|inversion|limit",                 # 144.7 deg (elder)
	"jump|elbow|sideways bend|limit",             # 26.1 deg (elder)
	"jump|hip|external rotation|limit",           # 128.9 deg (child)
	"jump|hip|external rotation|speed",           # x8.92 of cap (female)
	"jump|hip|flexion|speed",                     # x3.65 of cap (female)
	"jump|hip|swing|limit",                       # 146.1 deg (elder)
	"jump|knee|flexion|limit",                    # 13.2 deg (male)
	"jump|knee|flexion|speed",                    # x2.85 of cap (child)
	"run|ankle|dorsiflexion|limit",               # 67.1 deg (child)
	"run|ankle|dorsiflexion|speed",               # x2.27 of cap (child)
	"run|elbow|sideways bend|limit",              # 6.9 deg (elder)
	"run|hip|flexion|speed",                      # x1.98 of cap (child)
	"run|hip|swing|limit",                        # 3.2 deg (child)
	"run|knee|flexion|speed",                     # x1.86 of cap (child)
	"sit|elbow|sideways bend|limit",              # 23.4 deg (male)
	"slope down|ankle|dorsiflexion|limit",        # 28.7 deg (child)
	"slope down|ankle|dorsiflexion|speed",        # x2.16 of cap (child)
	"slope down|elbow|sideways bend|limit",       # 26.1 deg (elder)
	"slope down|knee|flexion|speed",              # x1.60 of cap (child)
	"slope up|ankle|dorsiflexion|limit",          # 6.1 deg (child)
	"slope up|ankle|dorsiflexion|speed",          # x1.20 of cap (child)
	"slope up|elbow|sideways bend|limit",         # 26.1 deg (elder)
	"talk seated|elbow|sideways bend|limit",      # 0.9 deg (elder)
	"turn r=1.5 m|ankle|dorsiflexion|limit",      # 12.4 deg (child)
	"turn r=1.5 m|ankle|dorsiflexion|speed",      # x1.39 of cap (child)
	"turn r=1.5 m|elbow|sideways bend|limit",     # 26.1 deg (elder)
	"turn r=5 m|ankle|dorsiflexion|limit",        # 12.6 deg (child)
	"turn r=5 m|ankle|dorsiflexion|speed",        # x1.30 of cap (child)
	"turn r=5 m|elbow|sideways bend|limit",       # 26.1 deg (elder)
	"uneven ground|ankle|dorsiflexion|limit",     # 19.5 deg (elder)
	"uneven ground|ankle|dorsiflexion|speed",     # x1.83 of cap (child)
	"uneven ground|elbow|sideways bend|limit",    # 26.1 deg (elder)
	"uneven ground|knee|flexion|speed",           # x1.37 of cap (child)
	"walk start/stop|ankle|dorsiflexion|limit",   # 16.2 deg (female)
	"walk start/stop|ankle|dorsiflexion|speed",   # x1.27 of cap (child)
	"walk start/stop|elbow|sideways bend|limit",  # 26.1 deg (elder)
	"walk|ankle|dorsiflexion|limit",              # 12.4 deg (child)
	"walk|ankle|dorsiflexion|speed",              # x1.65 of cap (child)
	"walk|elbow|sideways bend|limit",             # 26.1 deg (elder)
	"walk|knee|flexion|speed",                    # x1.22 of cap (child)
]


class Ground:
	var height: Callable   # (x, z) -> y

	func foot_ground(x: float, z: float, _y_hint: float) -> float:
		return height.call(x, z)


class Tally:
	var frames: int = 0
	var worst: float = 0.0
	var body: String = ""
	var bodies: Dictionary[String, bool] = {}
	var angles := Vector3.ZERO


var _tally: Dictionary[String, Tally] = {}   # "group|joint|axis|limit/speed|error/warning"
var _frames: Dictionary[String, int] = {}    # frames validated per group


func _note(key: String, frame_keys: Dictionary[String, bool], past: float, body: String, angles: Vector3) -> void:
	if not _tally.has(key):
		_tally[key] = Tally.new()
	var c: Tally = _tally[key]
	c.bodies[body] = true
	if not frame_keys.has(key):   # left and right on one frame count once
		frame_keys[key] = true
		c.frames += 1
	if past > c.worst:
		c.worst = past
		c.body = body
		c.angles = angles


## Runs [param drive](pose, frame) then the pose update for [param seconds] and
## validates every frame after [param warm_up] seconds.
func _run(group: String, kind: String, seconds: float, warm_up: float, start: Callable, drive: Callable) -> void:
	var p := BodyParams.from_identity(BodyParams.canonical(kind))
	var pose := HumanPose.new(p)
	start.call(pose)
	var before: HumanAnatomy.Angles = null
	var broken: String = ""
	for i: int in int((warm_up + seconds) / DT):
		drive.call(pose, i)
		pose.update(DT)
		if i < int(warm_up / DT) - 1:
			continue
		var g: Array[Transform3D] = pose.fk()
		var now: HumanAnatomy.Angles = A.measure(p, g)
		if before != null:
			if broken == "":
				broken = _skeleton_problem(pose, g)
			_frames[group] = _frames.get(group, 0) + 1
			var seen: Dictionary[String, bool] = {}
			# Lying keeps both feet flagged as planted; they carry no weight there.
			var upright: bool = pose.w_lie < 0.5
			for f: HumanAnatomy.Finding in A.validate(p, now, before, DT, null, upright and pose.feet[0].planted, upright and pose.feet[1].planted).findings:
				_note("%s|%s|%s|%s|%s" % [group, f.joint, f.axis, "speed" if f.speed else "limit", "error" if f.error else "warning"], seen, f.past, kind, f.angles)
		before = now
	check(broken == "", "%s, %s: %s" % [group, kind, broken])


## Finite transforms, each bone still attached at its rest distance.
static func _skeleton_problem(pose: HumanPose, g: Array[Transform3D]) -> String:
	for i: int in HumanSkeleton.R_TOES + 1:
		if not g[i].is_finite():
			return "non-finite bone %s" % HumanSkeleton.NAMES[i]
		if i > 0 and absf(g[i].origin.distance_to(g[HumanSkeleton.PARENTS[i]].origin) - pose.off[i].length()) > 1e-4:
			return "bone length broken at %s" % HumanSkeleton.NAMES[i]
	return ""


## Walks (or runs: the player's body also uses ACT_WALK at a run) at
## [param speed] over the ground, turning on [param radius] when not zero.
func _move(pose: HumanPose, speed: float, radius: float = 0.0) -> void:
	pose.activity = HumanPose.ACT_WALK if speed > 0.0 else HumanPose.ACT_IDLE
	if radius > 0.0:
		pose.heading += speed * DT / radius
	pose.pos += Vector3(sin(pose.heading), 0.0, cos(pose.heading)) * speed * DT
	pose.pos.y = pose.ground.call(&"foot_ground", pose.pos.x, pose.pos.z, 0.0) if pose.ground != null else 0.0
	pose.floor_y = pose.pos.y


func _stand(pose: HumanPose) -> void:
	pose.snap(Vector3.ZERO, 0.0)


func _on_ground(height: Callable) -> Callable:
	return func(pose: HumanPose) -> void:
		var ground := Ground.new()
		ground.height = height
		pose.ground = ground
		pose.floor_y = height.call(0.0, 0.0)
		pose.snap(Vector3(0.0, pose.floor_y, 0.0), 0.0)


## Starts in an activity on a support [param seat] above the floor.
func _activity(activity: int, seat: float = 0.0) -> Callable:
	return func(pose: HumanPose) -> void:
		pose.activity = activity
		pose.seated_by_height = seat > 0.0
		pose.snap(Vector3(0.0, seat, 0.0), 0.0)


func _sweep(kind: String) -> void:
	var still := func(_pose: HumanPose, _i: int) -> void: pass
	_run("idle", kind, 6.0, 0.5, _stand, still)
	_run("idle", kind, 10.0, 0.5, func(pose: HumanPose) -> void:
		pose.outdoors = true   # shifts weight from leg to leg
		_stand(pose), still)
	for v: float in [0.6, 0.9, 1.3, 1.7]:
		_run("walk", kind, 4.0, 2.0, _stand, func(pose: HumanPose, _i: int) -> void: _move(pose, v))
	_run("walk start/stop", kind, 6.0, 0.5, _stand, func(pose: HumanPose, i: int) -> void:
		_move(pose, 1.3 if i > 60 and i < 240 else 0.0))
	_run("turn r=5 m", kind, 5.0, 2.0, _stand, func(pose: HumanPose, _i: int) -> void: _move(pose, 1.3, 5.0))
	_run("turn r=1.5 m", kind, 5.0, 2.0, _stand, func(pose: HumanPose, _i: int) -> void: _move(pose, 1.3, 1.5))
	for v: float in [2.5, 3.5, 5.0]:
		_run("run", kind, 3.0, 2.0, _stand, func(pose: HumanPose, _i: int) -> void: _move(pose, v))
	for sg: float in [1.0, -1.0]:
		_run("slope up" if sg > 0.0 else "slope down", kind, 4.0, 2.0,
			_on_ground(func(_x: float, z: float) -> float: return sg * z * tan(deg_to_rad(15.0))),
			func(pose: HumanPose, _i: int) -> void: _move(pose, 1.3))
	_run("uneven ground", kind, 5.0, 2.0,
		_on_ground(func(x: float, z: float) -> float: return 0.04 * sin(3.1 * x + 0.4) + 0.06 * sin(2.3 * z)),
		func(pose: HumanPose, _i: int) -> void: _move(pose, 1.3))
	_run("sit", kind, 3.0, 0.5, _activity(HumanPose.ACT_SIT, 0.45), still)
	_run("work", kind, 3.0, 0.5, _activity(HumanPose.ACT_WORK, 0.45), still)
	_run("talk seated", kind, 10.0, 0.5, _activity(HumanPose.ACT_TALK, 0.45), still)
	_run("talk standing", kind, 10.0, 0.5, _activity(HumanPose.ACT_TALK), still)
	_run("sleep", kind, 3.0, 0.5, _activity(HumanPose.ACT_SLEEP, 0.55), still)
	_run("distress", kind, 10.0, 0.5, _activity(HumanPose.ACT_DISTRESS), still)
	_run("crouch", kind, 4.0, 0.5, _stand, func(pose: HumanPose, i: int) -> void:
		pose.crouch = clampf(i / 120.0, 0.0, 1.0))
	_run("crouch walk", kind, 4.0, 2.0, _stand, func(pose: HumanPose, _i: int) -> void:
		pose.crouch = 1.0
		_move(pose, 0.9))
	for v: float in [0.0, 3.5]:
		_run("jump", kind, 3.0, 1.0, _stand, func(pose: HumanPose, i: int) -> void:
			var t: float = (i - 90) * DT
			var y: float = 3.6 * t - 0.5 * HumanPose.G * t * t   # PlayerController.jump_velocity
			_move(pose, v)
			# The player's body passes the ground below as the floor.
			pose.airborne = t > 0.0 and y > 0.0
			pose.vertical_speed = 3.6 - HumanPose.G * t if pose.airborne else 0.0
			pose.pos.y = y if pose.airborne else 0.0)
	for from: Vector3 in [Vector3.BACK, Vector3.FORWARD, Vector3.RIGHT]:
		for reaction: int in [HumanPose.REACT_STOP, HumanPose.REACT_STUMBLE]:
			_run("bumped: stop" if reaction == HumanPose.REACT_STOP else "bumped: stumble", kind, 2.5, 2.0, _stand, func(pose: HumanPose, i: int) -> void:
				if i == 140:
					pose.react(reaction, from)
				_move(pose, 1.3))


## The crowd shader gets a thigh angle and a knee angle per leg. The trunk is
## upright there, so the thigh angle is the hip's flexion.
func _sweep_crowd(kind: String) -> void:
	for v: float in [0.6, 0.9, 1.3, 1.7]:
		var pose := HumanPose.new(BodyParams.from_identity(BodyParams.canonical(kind)))
		_stand(pose)
		for i: int in 360:
			_move(pose, v)
			pose.update_crowd(DT)
			if i < 120:
				continue
			_frames["crowd walk"] = _frames.get("crowd walk", 0) + 1
			var q := A.Angles.new()
			q.put(A.HIP_L, pose.crowd_hip_l, 0.0, 0.0)
			q.put(A.KNEE_L, pose.crowd_knee_l, 0.0, 0.0)
			q.put(A.HIP_R, pose.crowd_hip_r, 0.0, 0.0)
			q.put(A.KNEE_R, pose.crowd_knee_r, 0.0, 0.0)
			var seen: Dictionary[String, bool] = {}
			for f: HumanAnatomy.Finding in A.validate(pose.p, q, null, 0.0, null, false, false).findings:
				_note("crowd walk|%s|%s|limit|%s" % [f.joint, f.axis, "error" if f.error else "warning"], seen, f.past, kind, f.angles)


func test_poses_stay_within_joint_limits() -> void:
	for kind: String in BODIES:
		_sweep(kind)
		_sweep_crowd(kind)
	var keys: Array = _tally.keys()
	keys.sort()
	var lines := PackedStringArray(["| Group | Joint | Axis | Level | Worst | Frames | Bodies | Worst case flex / abd / twist |", "|---|---|---|---|---|---|---|---|"])
	for level: String in ["error", "warning"]:
		for key: String in keys:
			if not key.ends_with("|" + level):
				continue
			var c: Tally = _tally[key]
			var f: PackedStringArray = key.split("|")
			var past: String = "x%.2f cap" % c.worst if f[3] == "speed" else "%.1f deg" % c.worst
			var bodies: String = "all" if c.bodies.size() == BODIES.size() else ", ".join(PackedStringArray(c.bodies.keys()))
			lines.append("| %s | %s | %s | %s %s | %s (%s) | %d of %d | %s | %.0f / %.0f / %.0f |" % [f[0], f[1], f[2], f[3], level, past, c.body, c.frames, _frames[f[0]], bodies, c.angles.x, c.angles.y, c.angles.z])
			if level == "error":
				check(KNOWN.has(key.trim_suffix("|error")), "%s past by %s (%s)" % [key, past, c.body])
	print("    " + "\n    ".join(lines))
	for known: String in KNOWN:
		check(_tally.has(known + "|error"), "%s no longer fails: delete it from KNOWN" % known)
