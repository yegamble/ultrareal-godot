class_name Person
extends RefCounted
## One active resident as the client sees them: identity, place, a ring of
## NpcBatch samples (local arrival time, Godot-local position, heading,
## activity, flags), the interpolated render state, the pose solver and the
## render / physics resources currently assigned. Owned by PeopleSystem.

const RING: int = 16
enum CapsuleFit { UNSET, STANDING, SEATED }

var id: int = 0
var identity: Dictionary = {}
var place: Dictionary = {}
var params: BodyParams
var pose: HumanPose
var look := Vector3i.ZERO        # crowd colour words
var template: int = 0
var crowd_scale := Vector3.ZERO  # computed on first use of this identity
var system: Object               # PeopleSystem (foot_ground callback)

# sample ring (oldest .. newest), fixed capacity, no allocation per sample
var t := PackedFloat64Array()
var px := PackedVector3Array()
var hd := PackedFloat32Array()
var sp := PackedFloat32Array()
var act := PackedByteArray()
var fl := PackedByteArray()
var n: int = 0
var _last: int = RING - 1       # updated on batch arrival, read every frame
var head: int = 0                # index of the oldest sample

# Start of the identical stationary suffix. Older samples remain
# available for delayed reactions and rewinds.
var _steady_from: float = INF
var _steady_sampled: bool = false
# Hidden residents can sample or rewind without driving the pose.
var _steady_driven: bool = false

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
var watch_until: float = 0.0
var watch_next: float = 0.0
var sight_check: float = 0.0
var watch_id: int = 0
var watch_car: VehicleTraffic.Car
var last_batch: int = 0  # PeopleSystem batch number, independent of sample time

# assigned resources
var tier: int = 0                # 0 hidden, 1 crowd, 2 near
var wants_rig: bool = false      # selected for this frame, before reassigning rigs
var rig: HumanRig
var body: RID
var body_fit := CapsuleFit.UNSET
var capsule_offset := Vector3.ZERO
var seated_capsule_offset := Vector3.ZERO
var body_target := Vector3.ZERO  # Last kinematic target, valid only while body is assigned.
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
	body_fit = CapsuleFit.UNSET
	capsule_offset = Vector3(0.0, params.height * 0.5, 0.0)
	seated_capsule_offset = Vector3(0.0, 0.25 * params.height / 1.75, 0.0)
	pose = HumanPose.new(params)
	lie_resolved = false
	_steady_driven = false
	# Only residents attached to a PeopleSystem can query its floor.
	# That system clears the callback on release. Standalone poses use
	# floor_y directly and must not keep their owner alive.
	if system != null:
		pose.ground = self
	template = CrowdRenderer.template_for(params)
	crowd_scale = Vector3.ZERO
	look = CrowdRenderer.pack_look(params, clampf(float(d.get("skin", 100)) / 255.0, 0.0, 1.0))


## Appends a sample. The entered bit of [param flags] clears interpolation history.
## Returns the previous activity, including on re-entry, or -1 without history.
func push(time: float, p: Vector3, heading_rad: float, speed_ms: float, activity_id: int, flags: int) -> int:
	var prev := _last
	var previous_activity := act[prev] if n > 0 else -1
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
	_last = i
	t[i] = time
	px[i] = p
	hd[i] = heading_rad
	sp[i] = speed_ms
	act[i] = activity_id
	fl[i] = flags
	if n > 1 and sp[i] == 0.0 and sp[prev] == 0.0 and px[i] == px[prev] and hd[i] == hd[prev] and act[i] == act[prev] and fl[i] == fl[prev]:
		_steady_from = maxf(t[head], minf(_steady_from, t[prev]))
	else:
		_steady_from = INF
		_steady_sampled = false
		_steady_driven = false
	return previous_activity


func newest() -> int:
	return _last


## Evaluate every snapshot, including hidden residents. The camera and
## purpose can change independently of the interpolated position.
func sample_visible(rt: float, cp: Vector3, delta: float, far_range: float, interior_range: float) -> bool:
	wants_rig = false
	if n == 0 or params == null:
		visible = false
		return false
	if hold > 0.0:
		hold -= delta
		extra_delay = minf(extra_delay + delta, 1.6)
	elif extra_delay > 0.0:
		extra_delay = maxf(0.0, extra_delay - delta * 0.5)
	rt -= extra_delay
	# push() clamps the stationary suffix start to the oldest sample.
	# Only a tie at that start needs another lookup in the ring.
	if not _steady_sampled or (rt <= _steady_from and (rt < _steady_from or rt <= t[head])):
		sample(rt)
	dist = pos.distance_to(cp)
	visible = dist < far_range and not (indoors and dist > interior_range) and int(place.get("purpose", 0)) != 9
	return visible


## Interpolated state at local time [param rt] (snapshot interpolation; short
## extrapolation along the heading when the next batch is late).
func sample(rt: float) -> void:
	if n == 0:
		return
	# A repeated stationary snapshot has already populated every output.
	# Rewinds must still resample history. Origin shifts move pos and px together.
	if rt >= _steady_from and rt > t[head]:
		if _steady_sampled:
			return
		_steady_sampled = true
	elif _steady_sampled:
		_steady_sampled = false
		_steady_driven = false
	var first: int = head
	var last: int = _last
	if _steady_sampled or n == 1 or rt <= t[first]:
		var k: int = first if rt <= t[first] else last
		pos = px[k]
		heading = hd[k]
		speed = sp[k]
		activity = act[k]
		indoors = (fl[k] & 1) != 0
		return
	if rt >= t[last]:
		var hh: float = hd[last]
		pos = px[last]
		if sp[last] != 0.0:
			var ahead: float = minf(rt - t[last], 0.25)
			pos += Vector3(sin(hh), 0.0, cos(hh)) * (sp[last] * ahead)
		heading = hh
		speed = sp[last]
		activity = act[last]
		indoors = (fl[last] & 1) != 0
		return
	# At 5 Hz the usual 240 ms render delay puts the target in one of
	# the last two intervals. Walk back through older samples only on holds.
	# Walk from the newest pair. Packed arrays accept negative indices,
	# so the oldest pair still wraps without reducing each index modulo RING.
	for a: int in range(last - 1, last - n, -1):
		var ta := t[a]
		if ta <= rt:
			var b := a + 1
			var f := clampf((rt - ta) / maxf(t[b] - ta, 1e-4), 0.0, 1.0)
			pos = px[a].lerp(px[b], f)
			heading = lerp_angle(hd[a], hd[b], f)
			speed = lerpf(sp[a], sp[b], f)
			var k2 := a if f < 0.5 else b
			activity = act[k2]
			indoors = (fl[k2] & 1) != 0
			return


func shift(d: Vector3) -> void:
	for k: int in RING:
		px[k] -= d
	pos -= d
	root_pos -= d
	floor_valid = false
	_steady_driven = false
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
			f.floor_from -= d.y


## Read the current sample and its floor cache locally for both tiers.
## Report only a fresh support query, before any foot sampling in snap().
func drive_pose(floors: PeopleSystem) -> bool:
	var queried := false
	# Reuse the inputs only. Both tiers still animate at their usual rate.
	if not _steady_driven or not floor_valid or pose.floor_y != floor_cache:
		pose.heading = heading
		pose.activity = activity
		pose.reported_speed = speed
		pose.outdoors = not indoors
		queried = ground_pose(floors)
		_steady_driven = _steady_sampled and pos.is_finite() and is_finite(heading) and is_finite(floor_cache)
	# A place update can require a new bed direction between snapshots.
	if activity == HumanPose.ACT_SLEEP and not lie_resolved:
		floors.resolve_lie(self)
	return queried


## Entry also needs the floor and seat before the pose is snapped.
func ground_pose(floors: PeopleSystem) -> bool:
	# Measure from the last floor query, so even small steps accumulate.
	var cached := (floor_valid and floor_indoor == indoors and absf(pos.x - floor_at_pos.x) < 0.02
			and absf(pos.z - floor_at_pos.z) < 0.02 and absf(pos.y - floor_at_pos.y) < 0.02)
	if not cached:
		floor_cache = floors.floor_at(self, pos.x, pos.z, pos.y)
		if is_nan(floor_cache):
			floor_cache = pos.y
		floor_at_pos = pos
		floor_valid = true
		floor_indoor = indoors
	var above := pos.y - floor_cache
	pose.floor_y = floor_cache
	pose.seated_by_height = above > 0.3
	# Follow rendered ground when standing. Preserve the sampled position
	# for interpolation, seat height and movement on decimated frames.
	var support := pos
	if above < 0.2 and (activity == HumanPose.ACT_WALK or activity == HumanPose.ACT_IDLE or activity == HumanPose.ACT_DISTRESS):
		support.y = floor_cache
	pose.pos = support
	return not cached


## HumanPose ground callback: floor / terrain height under a foot.
func foot_ground(x: float, z: float, hint: float) -> float:
	if system == null:
		return NAN
	return system.call(&"floor_at", self, x, z, hint)
