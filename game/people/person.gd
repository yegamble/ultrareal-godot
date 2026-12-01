class_name Person
extends RefCounted
## One active resident as the client sees them: identity, place, a ring of
## NpcBatch samples (local arrival time, Godot-local position, heading,
## activity, flags), the interpolated render state, the pose solver and the
## render / physics resources currently assigned. Owned by PeopleSystem.

const RING: int = 16

var id: int = 0
var identity: Dictionary = {}
var place: Dictionary = {}
var params: BodyParams
var pose: HumanPose
var look := Vector3i.ZERO        # crowd colour words
var template: int = 0
var system: Object               # PeopleSystem (foot_ground callback)

# sample ring (oldest .. newest), fixed capacity, no allocation per sample
var t := PackedFloat64Array()
var px := PackedVector3Array()
var hd := PackedFloat32Array()
var sp := PackedFloat32Array()
var act := PackedByteArray()
var fl := PackedByteArray()
var n: int = 0
var head: int = 0                # index of the oldest sample

# render state (interpolated)
var pos := Vector3.ZERO
var heading: float = 0.0
var speed: float = 0.0
var activity: int = 0
var indoors: bool = false
var visible: bool = false
var dist: float = 1e9
## Extra interpolation delay accumulated while a reaction holds the person.
var extra_delay: float = 0.0
var hold: float = 0.0
var last_seen: float = 0.0

# assigned resources
var tier: int = 0                # 0 hidden, 1 crowd, 2 near
var rig: HumanRig
var body: RID
var mesh_state: int = 0          # 0 none, 1 building, 2 ready
var lie_resolved: bool = false
var crowd_dt: float = 0.0
var heard_steps: int = 0
var floor_valid: bool = false
var floor_indoor: bool = false
var floor_cache: float = 0.0
var floor_at_pos := Vector3.ZERO
var root_pos := Vector3.ZERO
var root_floor: float = 0.0
var stat_reactions: int = 0


func _init() -> void:
	t.resize(RING)
	px.resize(RING)
	hd.resize(RING)
	sp.resize(RING)
	act.resize(RING)
	fl.resize(RING)


func set_identity(d: Dictionary) -> void:
	identity = d
	params = BodyParams.from_identity(d)
	pose = HumanPose.new(params)
	pose.ground = self
	template = CrowdRenderer.template_for(params)
	look = CrowdRenderer.pack_look(params, clampf(float(d.get("skin", 100)) / 255.0, 0.0, 1.0))


## Appends a batch sample; [param entered] clears the history (no interpolation).
func push(time: float, p: Vector3, heading_rad: float, speed_ms: float, activity_id: int, flags: int) -> void:
	if (flags & 2) != 0:
		n = 0
		head = 0
	var i: int
	if n < RING:
		i = (head + n) % RING
		n += 1
	else:
		i = head
		head = (head + 1) % RING
	t[i] = time
	px[i] = p
	hd[i] = heading_rad
	sp[i] = speed_ms
	act[i] = activity_id
	fl[i] = flags


func newest() -> int:
	return (head + n - 1) % RING


## Interpolated state at local time [param rt] (snapshot interpolation; short
## extrapolation along the heading when the next batch is late).
func sample(rt: float) -> void:
	if n == 0:
		return
	var first: int = head
	var last: int = newest()
	if n == 1 or rt <= t[first]:
		var k: int = first if rt <= t[first] else last
		pos = px[k]
		heading = hd[k]
		speed = sp[k]
		activity = act[k]
		indoors = (fl[k] & 1) != 0
		return
	if rt >= t[last]:
		var ahead: float = minf(rt - t[last], 0.25)
		var hh: float = hd[last]
		pos = px[last] + Vector3(sin(hh), 0.0, cos(hh)) * (sp[last] * ahead)
		heading = hh
		speed = sp[last]
		activity = act[last]
		indoors = (fl[last] & 1) != 0
		return
	for j: int in n - 1:
		var a: int = (head + j) % RING
		var b: int = (a + 1) % RING
		if rt < t[b]:
			var f: float = clampf((rt - t[a]) / maxf(t[b] - t[a], 1e-4), 0.0, 1.0)
			pos = px[a].lerp(px[b], f)
			heading = lerp_angle(hd[a], hd[b], f)
			speed = lerpf(sp[a], sp[b], f)
			var k2: int = a if f < 0.5 else b
			activity = act[k2]
			indoors = (fl[k2] & 1) != 0
			return


func shift(d: Vector3) -> void:
	for k: int in RING:
		px[k] -= d
	pos -= d
	root_pos -= d
	floor_valid = false
	if pose != null:
		pose.crowd_root.origin -= d
		pose.root.origin -= d
		pose.pos -= d
		pose._last_pos -= d
		for f: HumanPose.Foot in pose.feet:
			f.anchor -= d
			f.ankle -= d
			f.swing_from -= d
			f.target -= d


## HumanPose ground callback: floor / terrain height under a foot.
func foot_ground(x: float, z: float, hint: float) -> float:
	if system == null:
		return NAN
	return system.call(&"floor_at", self, x, z, hint)
