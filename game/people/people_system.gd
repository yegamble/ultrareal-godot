class_name PeopleSystem
extends Node3D
## Renders the core's active residents (NpcIdentity 0x8E, NpcPlace 0x8F,
## NpcBatch 0x8D; docs/PROTOCOL.md "Population").
##
## Motion: every batch sample is stored with its local arrival time; people
## are drawn [member interp_delay] seconds in the past, interpolated between
## the two surrounding samples (heading along the shortest arc, then smoothed
## by the pose solver); "entered" places without interpolation; a late batch
## extrapolates along the heading for at most 0.25 s.
## Placement: outdoors the feet stand on the rendered terrain (not the core's
## walkway height, which may differ by up to 0.17 m); indoors on the floor of
## the person's storey (floor slab tops) or on the stair treads; sitting puts
## the pelvis on the reported seat surface, sleeping lies the body on the
## reported mattress top, head toward the bed's wall end.
## Tiers (per frame, by camera distance): near = pooled HumanRig (skinned mesh,
## 43-bone Skeleton3D, full procedural animation) for the closest
## [member near_count] within [member near_range]; crowd = one MultiMesh per
## body template with shader-animated limbs up to [member far_range]; beyond,
## or indoors beyond [member interior_range], culled. Meshes are built on
## WorkerThreadPool and cached per person.
## Physics: a kinematic capsule (PhysicsServer, layer [member collision_layer])
## per visible person within [member collision_range]; the player and props
## collide with people, which react client-side (stop / stumble) by holding
## their interpolation time, then catch up at 1.5x.

signal occupancy_changed(building_id: int)

const LAYER_PEOPLE: int = 16
## Limit extra partner scans to the closest crowd speakers. Everyone
## outside this budget keeps the individual turn clock used for gestures.
const CROWD_PARTNER_SCANS: int = 16
const PURPOSE_NAMES: PackedStringArray = ["at home", "sleeping", "commuting", "working", "school", "errand", "leisure", "visiting", "displaced", "away", "appointment"]
const WORKPLACES: Dictionary = {"office": "office worker", "shop": "shop assistant", "clinic": "clinic staff", "cafe": "cafe staff", "school": "school staff"}
const OCCUPATION_NAMES: PackedStringArray = ["young child", "pupil", "commuter", "works from home", "homemaker / carer", "retired", "not working", "student"]
const ROOM_NAMES: PackedStringArray = ["hall", "living room", "kitchen", "dining room", "bedroom", "master bedroom", "bathroom", "WC", "utility room", "study", "family room", "garage"]
## Per Settings preset (Low, Medium, High, Ultra, Experimental): near rigs,
## near range (m), crowd range (m), crowd shadows.
const QUALITY: Array[Array] = [[6, 16.0, 100.0, false], [10, 22.0, 130.0, true], [16, 28.0, 160.0, true], [24, 36.0, 220.0, true], [32, 45.0, 300.0, true]]

var world: SimWorld
var client: SimClient
var interp_delay: float = 0.24
var near_count: int = 10
var near_range: float = 22.0
var far_range: float = 130.0
var interior_range: float = 70.0
var collision_range: float = 45.0
var collision_layer: int = LAYER_PEOPLE
var max_mesh_jobs: int = 2
var mesh_cache_size: int = 24
## Camera override (tests); else the viewport camera.
var camera: Node3D

## ID to Person. Treat as read-only outside the protocol handlers.
var people: Dictionary = {}
# In insertion order for visibility and capsule scans. The dictionary
# remains the lookup by network ID. Only membership changes update this.
var _residents: Array[Person] = []
var crowd: CrowdRenderer
var contacts := SoleContacts.new()
var _use_contacts: bool = false
var stat_near: int = 0
var stat_crowd: int = 0
var stat_hidden: int = 0
var stat_bodies: int = 0
var stat_batches: int = 0
var stat_update_ms: float = 0.0
var stat_update_ms_max: float = 0.0
var stat_near_ms: float = 0.0
var stat_crowd_ms: float = 0.0
var stat_meshes_built: int = 0
var stat_reactions: int = 0
var stat_footsteps: int = 0

var _free_rigs: Array[HumanRig] = []
var _rig_count: int = 0
var _free_bodies: Array[RID] = []
var _body_person: Dictionary = {}  # body RID -> Person
var _mesh_cache: Dictionary = {}   # id -> [ArrayMesh, Skin, PackedVector3Array]
# Keep every network ID at full width while scanning the short recency list.
var _mesh_lru := PackedInt64Array()
var _jobs: Dictionary = {}         # id -> [task id, MeshJob]
var _floors: Dictionary = {}       # building id -> BuildingFloors
var _occ_dirty: Dictionary = {}    # building id -> true
var _occ: Dictionary = {}          # building id -> Array of occupant dicts
var _t_occ: float = 0.0
var _now: float = 0.0
var _talk_clock: float = 0.0
var _sight_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.FORWARD, 1)
var _frame: int = 0
var _settings: Node
var _order: Array[Person] = []
var _cand: Array[Person] = []
var _rank_keys := PackedVector2Array()
var _rank_tie := Vector2i(-1, -1)
var _rest: Array[Person] = []

class MeshJob:
	var params: BodyParams
	var mesh: ArrayMesh
	var skin: Skin
	var joints: PackedVector3Array

class BuildingFloors:
	var levels := PackedFloat32Array()   # floor tops, building-local y
	var stairs: Array[Transform3D] = []  # stair frames (building-local, scaled by size)
	var stair_steps := PackedInt32Array()
	var beds: Array[Transform3D] = []    # bed / sofa frames with size scale
	var bed_kinds := PackedInt32Array()


func _ready() -> void:
	_settings = get_node_or_null("/root/Settings")
	crowd = CrowdRenderer.new()
	crowd.setup(get_world_3d().scenario)
	SimBody.people_sink = self
	if _settings != null:
		_settings.changed.connect(_apply_settings)
	_apply_settings()


func _exit_tree() -> void:
	for id: int in _jobs.keys():
		WorkerThreadPool.wait_for_task_completion((_jobs[id] as Array)[0])
	_jobs.clear()
	for id: int in people.keys():
		_release(people[id])
	people.clear()
	_residents.clear()
	for b: RID in _free_bodies:
		var sh: RID = PhysicsServer3D.body_get_shape(b, 0)
		PhysicsServer3D.free_rid(b)
		PhysicsServer3D.free_rid(sh)
	_free_bodies.clear()
	if crowd != null:
		crowd.free_rids()
	if SimBody.people_sink == self:
		SimBody.people_sink = null


func _apply_settings() -> void:
	_use_contacts = _settings != null and not bool(_settings.get_value("ssao", true))
	if _use_contacts and contacts.spots.is_empty():
		contacts.setup(self)
	var preset: int = 1
	if _settings != null:
		preset = int(_settings.get_value("preset", 1))
	if preset < 0 or preset >= QUALITY.size():
		preset = 1
	var q: Array = QUALITY[preset]
	near_count = int(q[0])
	near_range = float(q[1])
	far_range = float(q[2])
	if crowd != null:
		crowd.set_shadows(bool(q[3]))


func setup(p_world: SimWorld, p_client: SimClient) -> void:
	world = p_world
	client = p_client
	client.npc_identity.connect(_on_identity)
	client.npc_place.connect(_on_place)
	client.npc_batch.connect(_on_batch)


# --- protocol in ---------------------------------------------------------------------------

func _add_resident(id: int) -> Person:
	var p := Person.new()
	p.id = id
	p.system = self
	people[id] = p
	_residents.append(p)
	return p


func _on_identity(list: Array) -> void:
	for d: Variant in list:
		if not (d is Dictionary):
			continue
		var id: int = int((d as Dictionary).get("id", 0))
		var p: Person = people.get(id)
		if p == null:
			p = _add_resident(id)
		p.set_identity(d)


func _on_place(list: Array) -> void:
	for d: Variant in list:
		if not (d is Dictionary):
			continue
		var id: int = int((d as Dictionary).get("id", 0))
		var p: Person = people.get(id)
		if p == null:
			p = _add_resident(id)
		var old_b: int = int(p.place.get("building", 0))
		var new_b: int = int((d as Dictionary).get("building", 0))
		p.place = d
		p.lie_resolved = false
		if old_b != new_b:
			p.floor_valid = false
		_mark_occ(old_b)
		_mark_occ(new_b)


func _on_batch(m: Dictionary) -> void:
	stat_batches += 1
	var ids: PackedInt64Array = m.get("ids", PackedInt64Array())
	var pos: PackedFloat64Array = m.get("pos", PackedFloat64Array())
	var hd: PackedFloat32Array = m.get("heading", PackedFloat32Array())
	var spd: PackedFloat32Array = m.get("speed", PackedFloat32Array())
	var act: PackedByteArray = m.get("activity", PackedByteArray())
	var fl: PackedByteArray = m.get("flags", PackedByteArray())
	var now: float = float(Time.get_ticks_usec()) * 1e-6
	# A batch shares one floating origin. Subtract in float64 before
	# converting to a local Vector3, as in SimWorld.world_to_local().
	var origin := world.origin if world != null else Vector3.ZERO
	var ox := origin.x
	var oy := origin.y
	var oz := origin.z
	var seen := 0
	for i: int in ids.size():
		var id: int = ids[i]
		var p: Person = people.get(id)
		if p == null:
			p = _add_resident(id)
		if p.params == null:
			p.set_identity({"id": id, "appearance_seed": id})
		var off := i * 3
		var lp := Vector3(pos[off] - ox, pos[off + 1] - oy, pos[off + 2] - oz)
		var flags := fl[i]
		var activity := act[i]
		var prev_act := p.push(now, lp, hd[i], spd[i], activity, flags)
		# More than one batch can arrive at the same clock tick. Stamp
		# each resident once even when an ID occurs twice in this batch.
		if p.last_batch != stat_batches:
			p.last_batch = stat_batches
			seen += 1
		if (flags & 2) != 0 or p.n == 1:
			p.extra_delay = 0.0
			p.hold = 0.0
			p.sample(now)
			p.ground_pose(self)
			p.pose.activity = p.activity
			p.pose.snap(p.pos, p.heading)
			p.lie_resolved = false
		if prev_act != activity:
			_mark_occ(int(p.place.get("building", 0)))
			if activity == HumanPose.ACT_SLEEP:
				p.lie_resolved = false
	# Each seen ID is now in people, even if the batch repeated an ID.
	if seen == people.size():
		return
	var kept := 0
	for p: Person in _residents:
		if p.last_batch == stat_batches:
			_residents[kept] = p
			kept += 1
		else:
			_mark_occ(int(p.place.get("building", 0)))
			_release(p)
			people.erase(p.id)
	_residents.resize(kept)


# --- frame ----------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"people_system.proc", t0)


func _process_body(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	_now = float(t0) * 1e-6
	_talk_clock += delta
	_frame += 1
	var tc: int = FrameProbe.begin()
	_collect_meshes()
	FrameProbe.end(&"people.collect", tc)
	var cam: Node3D = camera if camera != null else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var cp: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	# Partition while sampling. Release hidden and out-of-range rigs
	# before any new assignment, including when the camera moves abruptly.
	var ts: int = FrameProbe.begin()
	var lim: float = near_range + 3.0
	_cand.clear()
	_rest.clear()
	stat_hidden = 0
	var rt := _now - interp_delay
	for p: Person in _residents:
		var shown := p.sample_visible(rt, cp, delta, far_range, interior_range)
		if shown and p.dist < lim:
			_cand.append(p)
			continue
		if p.tier == 2:
			var release_start := FrameProbe.begin()
			_rig_release(p)
			FrameProbe.end(&"people.visibility_release", release_start)
		if shown:
			_rest.append(p)
		else:
			p.tier = 0
			stat_hidden += 1
	FrameProbe.end(&"people.visibility", ts)
	# A closer resident can displace a visible talker. Resolve every
	# slot first so the incoming person can reuse that rig this frame.
	var tr: int = FrameProbe.begin()
	if _cand.size() > 1:
		_rank_candidates()
	var slots: int = near_count
	# Visibility already released rigs outside this list. After the
	# last holder and the last free slot, the rest can only join the crowd.
	var unvisited_rigs := _rig_count - _free_rigs.size()
	for p: Person in _cand:
		if slots <= 0 and unvisited_rigs == 0:
			break
		var held := p.tier == 2
		if held:
			unvisited_rigs -= 1
		if slots > 0 and (held or p.dist < near_range) and _ensure_mesh(p):
			p.wants_rig = true
			slots -= 1
		elif held:
			_rig_release(p)
	_order.clear()
	_order.append_array(_cand)
	_order.append_array(_rest)
	FrameProbe.end(&"people.rank", tr)
	var batch_start := FrameProbe.begin()
	contacts.begin()
	crowd.begin()
	stat_near = 0
	stat_crowd = 0
	var near_us: int = 0
	var crowd_us: int = 0
	var probe: bool = FrameProbe.enabled
	var drive_us: int = 0
	var pose_us: int = 0
	var longest_us: int = 0
	var buffer_us := 0
	var longest_write_us := 0
	var peak_write_start := 0
	var peak_write_ordinal := 0
	var peak_write_flags := 0
	var pose_end := 0
	var slow_start := 0
	var slow_ordinal := 0
	var slow_hidden := false
	var slow_query := false
	var slow_indoor := false
	var slow_snap := 0
	var snap_us := 0
	var slow_drive := 0
	var slow_pose := 0
	var slow_prep := 0
	var slow_write := 0
	var scans_left := CROWD_PARTNER_SCANS
	var loop_start := Time.get_ticks_usec() if probe else 0
	for p: Person in _order:
		var tp: int = Time.get_ticks_usec()
		var queried := p.drive_pose(self)
		var was_hidden: bool = p.tier == 0
		if was_hidden:
			# No recent motion or contact sample. Start at today's floor
			# and force a fresh crowd root even on a decimated frame.
			var snap_start := Time.get_ticks_usec() if probe and not p.wants_rig else 0
			p.pose.snap(p.pose.pos, p.pose.heading)
			if snap_start != 0:
				snap_us = Time.get_ticks_usec() - snap_start
			p.crowd_dt = 0.0
		if p.wants_rig:
			if probe:
				_record_drive(tp, Time.get_ticks_usec() - tp, stat_near + 1, was_hidden, queried)
			var pose: HumanPose = p.pose
			pose.look_at_dir = Vector3.ZERO
			pose.talk_phase = -1.0
			if p.activity == HumanPose.ACT_TALK:
				p.watch_until = 0.0
				var face_start: int = FrameProbe.begin()
				pose.talk_phase = _partner_turn(p)
				FrameProbe.end(&"people.near_partner", face_start)
			elif p.activity == HumanPose.ACT_IDLE:
				var watch_start: int = FrameProbe.begin()
				_watch_passing(p, world.traffic if world != null else null)
				FrameProbe.end(&"people.near_watch", watch_start)
			else:
				p.watch_until = 0.0
			var tn: int = FrameProbe.begin()
			_to_near(p)
			FrameProbe.end(&"people.to_near", tn)
			# A distant crowd update may have been decimated. Account for
			# unprocessed travel once, including its elapsed time.
			var solver_start: int = FrameProbe.begin()
			pose.update(delta + p.crowd_dt, probe)
			FrameProbe.end(&"people.near_pose", solver_start)
			var rig_start: int = FrameProbe.begin()
			p.crowd_dt = 0.0
			var rig: HumanRig = p.rig
			rig.global_transform = pose.root
			if probe:
				FrameProbe.record_peak(&"people.rig_transform", rig_start, Time.get_ticks_usec() - rig_start,
						&"rig_transform_start_us", &"rig_transform_max_us")
			rig.apply_pose(pose)
			var outdoors_start := Time.get_ticks_usec() if probe else 0
			rig.set_outdoors(not p.indoors)
			if probe:
				FrameProbe.end(&"people.rig_outdoors", outdoors_start)
				_record_rig(rig_start, Time.get_ticks_usec() - rig_start, stat_near + 1)
			if _use_contacts:
				var contact_start: int = FrameProbe.begin()
				contacts.add(pose, p.dist)
				FrameProbe.end(&"people.near_contacts", contact_start)
			if pose.steps != p.heard_steps:
				p.heard_steps = pose.steps
				var step_start: int = FrameProbe.begin()
				_footstep(p)
				FrameProbe.end(&"people.near_audio", step_start)
			stat_near += 1
			near_us += Time.get_ticks_usec() - tp
		else:
			var gait_start: int = Time.get_ticks_usec() if probe else 0
			# Far crowd: gait at 1/2 or 1/3 rate (travel accumulates), root every frame.
			var pose: HumanPose = p.pose
			var distance: float = p.dist
			if p.crowd_scale.y == 0.0:
				var template: BodyParams = crowd.templates[p.template]
				var sc: float = p.params.height / template.height
				var g: float = clampf(sqrt(p.params.girth / template.girth), 0.9, 1.15)
				p.crowd_scale = Vector3(sc * g, sc, sc * g)
				# The template also scales forward by girth. Cancel that stretch
				# on the foot path so planted toes stay in place.
				pose.crowd_stride_scale = 1.0 / g
			var dt: float = p.crowd_dt + delta
			if was_hidden or distance < 40.0 or (_frame + p.id) % (2 if distance < 80.0 else 3) == 0:
				var turn := -1.0
				if pose.activity == HumanPose.ACT_TALK and distance < lim and scans_left > 0:
					scans_left -= 1
					turn = _partner_turn(p)
				pose.update_crowd(dt, turn)
				if turn >= 0.0:
					pose.look_at_dir = Vector3.ZERO
				p.crowd_dt = 0.0
			else:
				p.crowd_dt = dt
				var dp: Vector3 = p.pos - p.root_pos
				pose.crowd_root.origin += Vector3(dp.x, pose.floor_y - p.root_floor, dp.z)
			p.tier = 1
			if probe:
				drive_us += gait_start - tp
				pose_end = Time.get_ticks_usec()
				pose_us += pose_end - gait_start
			p.root_pos = p.pos
			p.root_floor = pose.floor_y
			var write_start := Time.get_ticks_usec() if probe else 0
			pose.add_to_crowd(crowd, p.template, p.look, p.crowd_scale)
			stat_crowd += 1
			var elapsed: int = Time.get_ticks_usec() - tp
			crowd_us += elapsed
			if probe:
				# Subset of crowd_pack including cached basis scaling.
				var write_us := tp + elapsed - write_start
				buffer_us += write_us
				if stat_crowd == 1 or write_us > longest_write_us:
					longest_write_us = write_us
					peak_write_start = write_start
					peak_write_ordinal = stat_crowd
					peak_write_flags = crowd.last_write_flags
				# Keep one resident's split. The largest write can be someone else's.
				if elapsed > longest_us:
					longest_us = elapsed
					slow_start = tp
					slow_ordinal = stat_crowd
					slow_hidden = was_hidden
					slow_query = queried
					slow_indoor = p.indoors
					slow_snap = snap_us if was_hidden else 0
					slow_drive = gait_start - tp
					slow_pose = pose_end - gait_start
					slow_prep = write_start - pose_end
					slow_write = write_us
	if probe:
		var loop_end := Time.get_ticks_usec()
		# Partition the CPU loop. The slowest resident is a diagnostic,
		# already included in the three subtotals. Upload is separate.
		var fr: Dictionary = FrameProbe.frame
		fr[&"people.crowd_drive"] = int(fr.get(&"people.crowd_drive", 0)) + drive_us
		fr[&"people.crowd_pose"] = int(fr.get(&"people.crowd_pose", 0)) + pose_us
		fr[&"people.crowd_pack"] = int(fr.get(&"people.crowd_pack", 0)) + crowd_us - drive_us - pose_us
		fr[&"people.crowd_buffer"] = int(fr.get(&"people.crowd_buffer", 0)) + buffer_us
		var previous_write := int(fr.get(&"people.crowd_max_write", 0))
		fr[&"people.crowd_max_write"] = maxi(previous_write, longest_write_us)
		var previous := int(fr.get(&"people.crowd_slowest", 0))
		fr[&"people.crowd_slowest"] = maxi(previous, longest_us)
		# Reuse the visibility start. Two scans in one frame contribute a
		# combined duration, which cannot describe a single interval.
		var counts := FrameProbe.counts
		counts[&"visibility_start_us"] = -1 if counts.has(&"visibility_start_us") else ts
		counts[&"visibility_residents"] = _residents.size()
		counts[&"visibility_hidden"] = stat_hidden
		if stat_crowd > 0 and (longest_write_us > previous_write or not counts.has(&"crowd_write_start_us")):
			counts[&"crowd_write_start_us"] = peak_write_start
			counts[&"crowd_write_ordinal"] = peak_write_ordinal
			counts[&"crowd_write_flags"] = peak_write_flags
		if longest_us > previous:
			counts[&"crowd_slow_start_us"] = slow_start
			counts[&"crowd_slow_ordinal"] = slow_ordinal
			counts[&"crowd_slow_hidden"] = int(slow_hidden)
			counts[&"crowd_slow_query"] = int(slow_query)
			counts[&"crowd_slow_indoor"] = int(slow_indoor)
			counts[&"crowd_slow_snap_us"] = slow_snap
			counts[&"crowd_slow_drive_us"] = slow_drive
			counts[&"crowd_slow_pose_us"] = slow_pose
			counts[&"crowd_slow_prep_us"] = slow_prep
			counts[&"crowd_slow_write_us"] = slow_write
		# Attribute gaps without adding a clock read per resident. The
		# loop remainder includes iteration and per-resident accounting.
		var batch_end := Time.get_ticks_usec()
		var between := loop_end - loop_start - near_us - crowd_us
		FrameProbe.record_peak(&"people.batch_setup", batch_start, loop_start - batch_start,
				&"batch_setup_start_us", &"batch_setup_max_us")
		fr[&"people.batch_between"] = int(fr.get(&"people.batch_between", 0)) + between
		fr[&"people.batch_tail"] = int(fr.get(&"people.batch_tail", 0)) + batch_end - loop_end
		FrameProbe.count(&"people_batch_overhead_us", batch_end - batch_start - near_us - crowd_us)
	var finish_start := FrameProbe.begin()
	contacts.finish()
	FrameProbe.end(&"people.contact_finish", finish_start)
	var tcc: int = FrameProbe.begin()
	crowd.commit()
	FrameProbe.end(&"people.crowd_commit", tcc)
	if probe:
		FrameProbe.count(&"crowd_uploads", crowd.stat_uploads)
	stat_near_ms = float(near_us) * 0.001
	stat_crowd_ms = float(crowd_us) * 0.001
	_t_occ -= delta
	if _t_occ <= 0.0 and not _occ_dirty.is_empty():
		_t_occ = 0.5
		var to: int = FrameProbe.begin()
		_flush_occupancy()
		FrameProbe.end(&"people.occupancy", to)
	stat_update_ms = float(Time.get_ticks_usec() - t0) * 0.001
	stat_update_ms_max = maxf(stat_update_ms_max, stat_update_ms)


## One scan, relative to the start of a retained trace frame.
static func visibility_timing(probes: Dictionary, counts: Dictionary, frame_start_us: int) -> Dictionary:
	var start := int(counts.get(&"visibility_start_us", -1))
	if start < frame_start_us or not probes.has(&"people.visibility"):
		return {}
	return {"start_us": start - frame_start_us, "duration_us": int(probes[&"people.visibility"]),
			"residents": int(counts.visibility_residents), "hidden": int(counts.visibility_hidden)}


# Only setup has one contiguous interval before the first resident.
# The intervening gaps must not be treated as one scheduler sample.
static func batch_setup_timing(counts: Dictionary, frame_start_us: int) -> Dictionary:
	var start := int(counts.get(&"batch_setup_start_us", -1))
	var duration := int(counts.get(&"batch_setup_max_us", 0))
	if start < frame_start_us or duration <= 0:
		return {}
	return {"start_us": start - frame_start_us, "duration_us": duration}


# Include a returning resident's snap in the same interval as before.
# A fresh support lookup and the snap's foot samples are distinct work.
static func _record_drive(start: int, elapsed: int, ordinal: int, hidden: bool, queried: bool) -> void:
	var fr := FrameProbe.frame
	fr[&"people.near_drive"] = int(fr.get(&"people.near_drive", 0)) + elapsed
	var counts := FrameProbe.counts
	if elapsed > int(counts.get(&"near_drive_max_us", -1)):
		counts[&"near_drive_start_us"] = start
		counts[&"near_drive_max_us"] = elapsed
		counts[&"near_drive_ordinal"] = ordinal
		counts[&"near_drive_hidden"] = hidden
		counts[&"near_drive_queried"] = queried


static func drive_timing(counts: Dictionary, frame_start_us: int) -> Dictionary:
	var start := int(counts.get(&"near_drive_start_us", -1))
	if start < frame_start_us:
		return {}
	return {
		"ordinal": int(counts.near_drive_ordinal),
		"start_us": start - frame_start_us,
		"duration_us": int(counts.near_drive_max_us),
		"was_hidden": bool(counts.near_drive_hidden),
		"floor_query": bool(counts.near_drive_queried),
	}


# Keep the frame sum and the longest individual interval on one clock
# read. A sum across several rigs has no single scheduler window.
static func _record_rig(start: int, elapsed: int, ordinal: int) -> void:
	if FrameProbe.record_peak(&"people.near_rig", start, elapsed, &"near_rig_start_us", &"near_rig_max_us"):
		FrameProbe.counts[&"near_rig_ordinal"] = ordinal


static func rig_timing(counts: Dictionary, frame_start_us: int) -> Dictionary:
	var start := int(counts.get(&"near_rig_start_us", -1))
	if start < frame_start_us:
		return {}
	return {
		"ordinal": int(counts.near_rig_ordinal),
		"start_us": start - frame_start_us,
		"duration_us": int(counts.near_rig_max_us),
	}


## The longest CPU buffer write may belong to a different resident than
## the longest whole pose update. Preserve its own interval and cache path.
static func crowd_write_timing(probes: Dictionary, counts: Dictionary, frame_start_us: int) -> Dictionary:
	var start := int(counts.get(&"crowd_write_start_us", -1))
	if start < frame_start_us or not probes.has(&"people.crowd_max_write"):
		return {}
	var flags := int(counts.crowd_write_flags)
	return {
		"ordinal": int(counts.crowd_write_ordinal),
		"start_us": start - frame_start_us,
		"duration_us": int(probes[&"people.crowd_max_write"]),
		"basis": bool(flags & CrowdRenderer.WRITE_BASIS),
		"look": bool(flags & CrowdRenderer.WRITE_LOOK),
		"tilt": bool(flags & CrowdRenderer.WRITE_TILT),
		"frame_uploads": int(counts.get(&"crowd_uploads", 0)),
		"full": bool(flags & CrowdRenderer.WRITE_FULL),
	}


## Project one captured interval into its containing frame. Only trace
## readers call this, after the crowd update has completed.
static func crowd_timing(counts: Dictionary, frame_start_us: int) -> Dictionary:
	var start := int(counts.get(&"crowd_slow_start_us", -1))
	if start < frame_start_us:
		return {}
	return {
		"ordinal": int(counts.crowd_slow_ordinal),
		"was_hidden": bool(counts.crowd_slow_hidden),
		# Only drive_pose reports a floor query. The snap on re-entry
		# may ground feet separately and is already inside drive_us.
		"floor_query": bool(counts.crowd_slow_query),
		"indoors": bool(counts.crowd_slow_indoor),
		"snap_us": int(counts.crowd_slow_snap_us),
		"start_us": start - frame_start_us,
		"drive_us": int(counts.crowd_slow_drive_us),
		"pose_us": int(counts.crowd_slow_pose_us),
		"prep_us": int(counts.crowd_slow_prep_us),
		"write_us": int(counts.crowd_slow_write_us),
	}


func _physics_process(delta: float) -> void:
	if not FrameProbe.enabled:
		_physics_process_body(delta)
		return
	# Keep the longest callback separate from its catch-up neighbours.
	# Their combined writes can hide a slow tick with no writes at all.
	var counts := FrameProbe.counts
	var reused := int(counts.get(&"people_body_reused", 0))
	var writes := int(FrameProbe.frame.get(&"people.body_write", 0))
	var t0 := Time.get_ticks_usec()
	_physics_process_body(delta)
	var elapsed := Time.get_ticks_usec() - t0
	FrameProbe.count(&"people_physics_steps")
	if elapsed > int(counts.get(&"people_physics_max_us", -1)):
		counts[&"people_physics_max_us"] = elapsed
		counts[&"people_physics_start_us"] = t0
		counts[&"people_physics_write_us"] = int(FrameProbe.frame.get(&"people.body_write", 0)) - writes
		counts[&"people_physics_reused"] = int(counts.get(&"people_body_reused", 0)) - reused
		counts[&"people_physics_targets"] = stat_bodies
		counts[&"people_physics_residents"] = _residents.size()
	FrameProbe.end(&"people_system.phys", t0)


func _physics_process_body(_delta: float) -> void:
	var probe := FrameProbe.enabled
	var space: RID
	var cam: Node3D = camera if camera != null else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var cp: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var n: int = 0
	var reused := 0
	# Only fetch a pose for residents in range. Everyone else can
	# still have an old body to return, including after a camera cut.
	for p: Person in _residents:
		if p.visible and p.pos.distance_to(cp) < collision_range:
			var pose := p.pose
			if pose != null and pose.w_lie < 0.5:
				n += 1
				var c: Vector3
				var fit := Person.CapsuleFit.STANDING
				var sit: float = pose.w_sit
				if sit == 0.0:
					c = pose.root.origin + p.capsule_offset
				elif sit > 0.5:
					fit = Person.CapsuleFit.SEATED
					c = pose.root * (pose.hips_pos + p.seated_capsule_offset)
				else:
					c = pose.root.origin + Vector3(0.0, p.params.height * 0.5 * (1.0 - 0.3 * sit), 0.0)
				var active := p.body.is_valid()
				# A sitter can keep the same centre with a different height.
				# Resize in place before reusing the last kinematic target.
				if active and p.body_fit != fit:
					var resize_start := Time.get_ticks_usec() if probe else 0
					_fit_capsule(p, p.body, fit)
					if probe:
						FrameProbe.end(&"people.body_write", resize_start)
				if active and p.body_target == c:
					reused += 1
					continue
				p.body_target = c
				var target := Transform3D(Basis.IDENTITY, c)
				var body_start := Time.get_ticks_usec() if probe else 0
				if not active:
					if not space.is_valid():
						space = get_world_3d().space
					p.body = _body_acquire(p, space, target, fit)
					if probe:
						FrameProbe.end(&"people.body_acquire", body_start)
				else:
					PhysicsServer3D.body_set_state(p.body, PhysicsServer3D.BODY_STATE_TRANSFORM, target)
					if probe:
						FrameProbe.end(&"people.body_write", body_start)
				continue
		if p.body.is_valid():
			var release_start := Time.get_ticks_usec() if probe else 0
			_body_release(p)
			if probe:
				FrameProbe.end(&"people.body_release", release_start)
	if probe:
		FrameProbe.count(&"people_body_reused", reused)
		FrameProbe.count(&"people_body_targets", n)
	stat_bodies = n


# --- placement ------------------------------------------------------------------------------

## Floor height (local y) under (x, z) for this person: terrain outdoors,
## storey floor or stair tread indoors. [param hint] is a nearby height.
func floor_at(p: Person, x: float, z: float, hint: float) -> float:
	if world == null:
		return NAN
	var bid: int = int(p.place.get("building", 0)) if p.indoors else 0
	if bid != 0:
		var b: SimBuilding = world.buildings.get_building(bid)
		if b != null:
			var bf: BuildingFloors = _floors_of(b)
			var lp: Vector3 = _to_building(b, Vector3(x, hint, z))
			for si: int in bf.stairs.size():
				var sl: Vector3 = bf.stairs[si].affine_inverse() * lp
				if absf(sl.x) <= 0.5 and absf(sl.z) <= 0.5 and sl.y > -0.75 and sl.y < 1.0:
					var steps: int = maxi(bf.stair_steps[si], 1)
					var k: int = clampi(int(floor((sl.x + 0.5) * float(steps))), 0, steps - 1)
					var top_local := Vector3(sl.x, -0.5 + float(k + 1) / float(steps), sl.z)
					var tread_y: float = (bf.stairs[si] * top_local).y + float(b.oy - world.origin.y)
					# A hall route can also go underneath this flight. Never
					# pull feet onto a tread several metres above the walker.
					if absf(tread_y - hint) < 0.55:
						return tread_y
			var best: float = -INF
			for lv: float in bf.levels:
				if lv <= lp.y + 0.3 and lv > best:
					best = lv
			if best > -INF:
				return best + float(b.oy - world.origin.y)
		return hint
	var h: float = world.terrain.height_at(x, z)
	return hint if is_nan(h) else h


func _to_building(b: SimBuilding, local_p: Vector3) -> Vector3:
	var o := Vector3(float(b.ox - world.origin.x), float(b.oy - world.origin.y), float(b.oz - world.origin.z))
	return Basis(Vector3.UP, -b.yaw) * (local_p - o)


func _floors_of(b: SimBuilding) -> BuildingFloors:
	var bf: BuildingFloors = _floors.get(b.id)
	if bf != null:
		return bf
	bf = BuildingFloors.new()
	var lv := PackedFloat32Array([0.15])
	for i: int in b.count():
		var k: int = b.kind(i)
		if k == SimBuilding.KIND_FLOOR_SLAB or k == SimBuilding.KIND_FOUNDATION:
			var top: float = b.pos(i).y + b.size(i).y * 0.5
			var dup: bool = false
			for v: float in lv:
				if absf(v - top) < 0.05:
					dup = true
			if not dup:
				lv.append(top)
		elif k == SimBuilding.KIND_STAIR:
			bf.stairs.append(Transform3D(Basis(Vector3.UP, b.cyaw(i)) * Basis.from_scale(b.size(i)), b.pos(i)))
			bf.stair_steps.append(clampi(roundi(b.size(i).y / BuildingShapes.RISER_M), 2, 40))
		elif k == SimBuilding.KIND_BED or k == SimBuilding.KIND_SOFA:
			bf.beds.append(Transform3D(Basis(Vector3.UP, b.cyaw(i)) * Basis.from_scale(b.size(i)), b.pos(i)))
			bf.bed_kinds.append(k)
	lv.sort()
	bf.levels = lv
	_floors[b.id] = bf
	return bf


# Match only visible nearby speakers, using the existing camera shortlist.
# Neither the body heading nor the core activity is changed.
func _partner_turn(p: Person) -> float:
	var partner: Person
	const RADIUS := 3.0
	var best := RADIUS * RADIUS
	var facing := Vector3(sin(p.heading), 0.0, cos(p.heading))
	for other: Person in _cand:
		# Camera distance difference bounds separation from below. Once
		# past the best match, the sorted remainder cannot beat it.
		var gap := other.dist - p.dist
		if gap * gap > best + 0.0001:
			if gap > 0.0:
				break
			continue
		if other == p or other.activity != HumanPose.ACT_TALK or other.indoors != p.indoors:
			continue
		var d: Vector3 = other.pos - p.pos
		var dist: float = d.length_squared()
		if dist >= best or dist < 0.09 or facing.dot(d) < -0.05:
			continue
		if p.indoors and (other.place.get("building") != p.place.get("building")
				or other.place.get("storey") != p.place.get("storey")
				or other.place.get("room") != p.place.get("room")):
			continue
		partner = other
		best = dist
	if partner == null:
		return -1.0
	# Leave the first frame after demotion free of the old rig's target.
	if p.wants_rig or p.tier != 2:
		var line: Vector3 = partner.pos - p.pos
		line.y += _eye_offset(partner) - _eye_offset(p)
		p.pose.look_at_dir = line
	# Shared clock avoids both participants gesturing after a tier change.
	var offset: float = float(posmod(p.id ^ partner.id, 127)) / 127.0
	return fposmod(_talk_clock / (6.5 + 3.0 * offset) + offset + (0.5 if p.id > partner.id else 0.0), 1.0)


# Briefly follow one approaching passer. Search only on staggered ticks,
# then track the interpolated subject without rescanning the street.
func _watch_passing(p: Person, traffic: VehicleTraffic) -> void:
	if p.indoors or p.speed > 0.12 or p.pose.seated_by_height or p.pose.reaction != HumanPose.REACT_NONE:
		p.watch_until = 0.0
		return
	if _talk_clock >= p.watch_until and _talk_clock < p.watch_next:
		p.watch_car = null
		return
	var forward := Vector3(sin(p.heading), 0.0, cos(p.heading))
	if _talk_clock < p.watch_until:
		if not _track_passer(p, forward, false):
			p.watch_until = 0.0
			p.watch_car = null
		return
	var interest: float = float(posmod(p.params.seed, 101)) / 100.0
	p.watch_next = _talk_clock + 0.14 + 0.08 * interest
	# A screened neighbour must not monopolize every scan. Try one
	# alternative on acquisition only, never switch during a glance.
	if not _choose_passer(p, traffic, forward):
		p.watch_car = null
		p.watch_id = 0
		return
	p.watch_until = _talk_clock + (0.66 if p.watch_car != null else 0.91) + 0.47 * interest
	p.watch_next = p.watch_until + 1.35 + 1.1 * interest


func _choose_passer(p: Person, traffic: VehicleTraffic, forward: Vector3) -> bool:
	# Keep the two nearest during one scan. Test no more than two
	# sightlines in total, with walkers ahead of vehicles.
	p.watch_car = null
	p.watch_id = 0
	var alternate := 0
	var best := 5.76
	var second := best
	for other: Person in _cand:
		if other == p or other.indoors or other.activity != HumanPose.ACT_WALK or other.speed < 0.35:
			continue
		var d: Vector3 = other.pos - p.pos
		var r: float = d.length_squared()
		if r >= second or absf(d.y) > 0.7 or forward.dot(d) < 0.45:
			continue
		if d.x * sin(other.heading) + d.z * cos(other.heading) >= 0.0:
			continue
		if r < best:
			second = best
			alternate = p.watch_id
			best = r
			p.watch_id = other.id
		else:
			second = r
			alternate = other.id
	var tried_walker := p.watch_id != 0
	if tried_walker:
		if _track_passer(p, forward, true):
			return true
		p.watch_id = alternate
		if alternate != 0:
			return _track_passer(p, forward, true)
	if traffic == null:
		return false
	best = 42.25
	second = best
	var next_car: VehicleTraffic.Car
	for car: VehicleTraffic.Car in traffic._moving:
		if car.slot < 0 or absf(car.speed) < 1.0:
			continue
		var d: Vector3 = car.pose.origin - p.pos
		var r: float = d.length_squared()
		if r >= second or absf(d.y) >= 1.5 or forward.dot(d) <= 0.9 or d.dot(car.target - car.source) >= 0.0:
			continue
		if r < best:
			second = best
			next_car = p.watch_car
			best = r
			p.watch_car = car
		else:
			second = r
			next_car = car
	if p.watch_car != null and _track_passer(p, forward, true):
		return true
	if tried_walker or next_car == null:
		return false
	p.watch_car = next_car
	return _track_passer(p, forward, true)


func _track_passer(p: Person, forward: Vector3, acquiring: bool) -> bool:
	var line := Vector3.ZERO
	if p.watch_car != null:
		var car := p.watch_car
		if car.slot >= 0 and absf(car.speed) >= 1.0 and (car.phase == 1 or car.phase == 3):
			line = car.pose.origin - p.pos
			line.y += 1.1 - p.params.eye_y
	elif p.watch_id != 0:
		var other: Person = people.get(p.watch_id)
		if other != null and other.visible and not other.indoors and other.activity == HumanPose.ACT_WALK and other.speed > 0.1:
			line = other.pos - p.pos
			line.y += other.params.eye_y - p.params.eye_y
	if forward.dot(line) <= 0.12 or line.length_squared() > (64.0 if p.watch_car != null else 12.25):
		return false
	# Only test the chosen subject. World solids are layer 1, including
	# the target car itself. A hit on its own cabin counts as visible.
	if is_inside_tree() and (acquiring or _talk_clock >= p.sight_check):
		_sight_ray.from = p.pos + Vector3.UP * p.params.eye_y
		_sight_ray.to = _sight_ray.from + line
		var hit := get_world_3d().direct_space_state.intersect_ray(_sight_ray)
		if not hit.is_empty() and (p.watch_car == null or hit["rid"] != p.watch_car.body):
			return false
		p.sight_check = _talk_clock + 0.10
	p.pose.look_at_dir = line
	return true


static func _eye_offset(p: Person) -> float:
	var y: float = p.params.eye_y
	if p.pose.seated_by_height:
		y -= p.params.hip_y - 0.095 * p.params.height / 1.75
	return y


# Sort distance and source index in native code. Distances come directly
# from Vector3.distance_to, so Vector2 uses the same precision. On a tie,
# preserve the original comparator's exact priority for rigs and glances.
func _rank_candidates() -> void:
	var n := _cand.size()
	# A symmetric group can tie every frame. Recheck one previously tied
	# pair in the current list before building another set of keys.
	var tie := _rank_tie
	if n < 10 or (tie.x >= 0 and tie.y < n and _cand[tie.x].dist == _cand[tie.y].dist):
		_cand.sort_custom(_closer)
		return
	_rank_keys.resize(n)
	for i: int in n:
		var distance: float = _cand[i].dist
		var key := Vector2(distance, i)
		if not is_finite(distance) or key.x != distance or key.y != i:
			_cand.sort_custom(_closer)
			return
		_rank_keys[i] = key
	_rank_keys.sort()
	# Borrow the draw list until the full order is assembled by the caller.
	_order.clear()
	var previous := Vector2(-INF, -1)
	for key: Vector2 in _rank_keys:
		if key.x == previous.x:
			var a := int(previous.y)
			var b := int(key.y)
			_rank_tie = Vector2i(mini(a, b), maxi(a, b))
			_cand.sort_custom(_closer)
			return
		_order.append(_cand[int(key.y)])
		previous = key
	var source := _cand
	_cand = _order
	_order = source


static func _closer(a: Person, b: Person) -> bool:
	return a.dist < b.dist


## Sleeping: lie along the bed (or sofa) under the spot, head at the wall end.
func resolve_lie(p: Person) -> void:
	p.lie_resolved = true
	var pose: HumanPose = p.pose
	pose.lie_yaw = p.heading + PI
	var bid: int = int(p.place.get("building", 0))
	var b: SimBuilding = world.buildings.get_building(bid) if (world != null and bid != 0) else null
	if b == null:
		return
	var bf: BuildingFloors = _floors_of(b)
	var lp: Vector3 = _to_building(b, p.pos)
	var best: int = -1
	var bd: float = 2.5
	for i: int in bf.beds.size():
		var d: float = Vector2(bf.beds[i].origin.x - lp.x, bf.beds[i].origin.z - lp.z).length()
		if d < bd:
			bd = d
			best = i
	if best < 0:
		return
	var fr: Transform3D = bf.beds[best]
	var sx: float = fr.basis.x.length()
	var sz: float = fr.basis.z.length()
	var axis_l: Vector3 = (fr.basis.x / sx) if sx >= sz else (fr.basis.z / sz)
	var half: float = maxf(sx, sz) * 0.5
	var axis_w: Vector3 = Basis(Vector3.UP, b.yaw) * axis_l
	# The head end is the one closer to a wall (ray at pillow height).
	var head_dir: Vector3 = axis_w
	if is_inside_tree():
		var c: Vector3 = p.pos + Vector3(0.0, 0.35, 0.0)
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var d1: float = _ray_len(space, c, axis_w, half + 0.6)
		var d2: float = _ray_len(space, c, -axis_w, half + 0.6)
		head_dir = axis_w if d1 <= d2 else -axis_w
	elif (p.params.seed & 1) == 1:
		head_dir = -axis_w
	pose.lie_yaw = atan2(-head_dir.x, -head_dir.z)


static func _ray_len(space: PhysicsDirectSpaceState3D, from: Vector3, dir: Vector3, length: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * length, 1)
	var hit: Dictionary = space.intersect_ray(q)
	return length if hit.is_empty() else from.distance_to(hit["position"])


# --- tiers ----------------------------------------------------------------------------------

func _to_near(p: Person) -> void:
	if p.tier == 2 and p.rig != null:
		return
	var rig: HumanRig = _free_rigs.pop_back() if not _free_rigs.is_empty() else null
	if rig == null:
		rig = HumanRig.new()
		# The pose already samples our interpolation clock every render frame.
		rig.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		# Keep the body out of the contact projection on the ground layer.
		rig.mesh_instance.layers = 2
		rig.name = "Rig%d" % _rig_count
		_rig_count += 1
		add_child(rig)
	rig.visible = true
	var c: Array = _mesh_cache[p.id]
	rig.assign(p.id, p.params, c[0], c[1], c[2])
	p.pose.resume_near_face()
	p.rig = rig
	p.tier = 2


func _rig_release(p: Person) -> void:
	if p.rig != null:
		# Keep the opening through the switch. Resolve the partner again
		# from this frame's visible candidates, never from the old rig.
		p.pose.rest_face(p.activity == HumanPose.ACT_TALK)
		p.pose.talk_phase = -1.0
		p.watch_until = 0.0
		p.watch_car = null
		p.pose.rest_hands()
		p.pose.look_at_dir = Vector3.ZERO
		p.rig.visible = false
		p.rig.mesh_instance.mesh = null
		p.rig.person_id = 0
		_free_rigs.append(p.rig)
		p.rig = null


func _release(p: Person) -> void:
	_rig_release(p)
	_body_release(p)
	p.tier = 0
	if p.pose != null:
		p.pose.ground = null


## True when the near mesh is ready; starts a worker build otherwise.
func _ensure_mesh(p: Person) -> bool:
	var id := p.id
	if _mesh_cache.has(id):
		var slot := _mesh_lru.find(id)
		if slot >= 0:
			_mesh_lru.remove_at(slot)
		_mesh_lru.append(id)
		return true
	if not _jobs.has(id) and _jobs.size() < max_mesh_jobs:
		var job := MeshJob.new()
		job.params = p.params
		var task: int = ThreadGuard.task(PeopleSystem._build_job.bind(job), "person mesh")
		_jobs[id] = [task, job]
	return false


## Worker: arrays, ArrayMesh and Skin (resource creation is thread-safe; the
## main thread only takes the finished resources).
static func _build_job(job: MeshJob) -> void:
	job.mesh = HumanMesh.to_mesh(HumanMesh.build(job.params))
	job.joints = HumanSkeleton.joints(job.params)
	job.skin = HumanSkeleton.make_skin(job.joints)


## Finished worker builds become ArrayMeshes (main thread, one per frame).
func _collect_meshes() -> void:
	if not ThreadGuard.main("PeopleSystem._collect_meshes"):
		return
	for id: int in _jobs.keys():
		var e: Array = _jobs[id]
		if not WorkerThreadPool.is_task_completed(e[0]):
			continue
		WorkerThreadPool.wait_for_task_completion(e[0])
		_jobs.erase(id)
		var job: MeshJob = e[1]
		_mesh_cache[id] = [job.mesh, job.skin, job.joints]
		_mesh_lru.append(id)
		stat_meshes_built += 1
		while _mesh_lru.size() > mesh_cache_size:
			var old := _mesh_lru[0]
			_mesh_lru.remove_at(0)
			var op: Person = people.get(old)
			if op != null and op.tier == 2:
				_mesh_lru.append(old)
				if _mesh_lru.size() <= mesh_cache_size + near_count:
					break
				continue
			_mesh_cache.erase(old)
		return


## A near person's foot landed: footstep through the audio system (if any).
func _footstep(p: Person) -> void:
	if world == null or world.get(&"audio") == null:
		return
	var audio: Object = world.get(&"audio")
	if not audio.has_method(&"play_footstep"):
		return
	var at: Vector3 = p.pose.last_step
	var intensity: float = clampf(0.25 + 0.3 * p.pose.speed, 0.2, 1.0) * clampf(p.params.height / 1.75, 0.6, 1.1)
	stat_footsteps += 1
	audio.call(&"play_footstep", at, audio.call(&"surface_at", at), intensity)


# --- physics and reactions ------------------------------------------------------------------

func _capsule_radius(p: Person) -> float:
	return clampf(p.params.shoulder_half * 0.95 * sqrt(p.params.girth), 0.12, 0.34)


func _fit_capsule(p: Person, body: RID, fit: Person.CapsuleFit) -> void:
	var r := _capsule_radius(p)
	var h := p.params.height * (0.62 if fit == Person.CapsuleFit.SEATED else 1.0)
	PhysicsServer3D.shape_set_data(PhysicsServer3D.body_get_shape(body, 0), {"radius": r, "height": maxf(h, 2.0 * r + 0.01)})
	p.body_fit = fit


func _body_acquire(p: Person, space: RID, target: Transform3D, fit: Person.CapsuleFit) -> RID:
	var b: RID
	if not _free_bodies.is_empty():
		b = _free_bodies.pop_back()
	else:
		b = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_KINEMATIC)
		var shape: RID = PhysicsServer3D.capsule_shape_create()
		PhysicsServer3D.body_add_shape(b, shape)
		PhysicsServer3D.body_set_collision_layer(b, collision_layer)
		PhysicsServer3D.body_set_collision_mask(b, 0)
		PhysicsServer3D.body_attach_object_instance_id(b, get_instance_id())
	_fit_capsule(p, b, fit)
	# In space, Jolt treats a transform change as a kinematic move.
	# Spawn at the new owner instead of moving from the pooled location.
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	PhysicsServer3D.body_set_space(b, space)
	_body_person[b] = p
	return b


func _body_release(p: Person) -> void:
	if not p.body.is_valid():
		return
	_body_person.erase(p.body)
	PhysicsServer3D.body_set_space(p.body, RID())
	_free_bodies.append(p.body)
	p.body = RID()


## A body touched a person's capsule (player slide collisions, SimBody
## contacts). Hard hits make them stumble; light touches by props stop them
## briefly. Client-side only: the core keeps its schedule, the person catches
## up afterwards. The player walking into someone causes no client reaction:
## the core makes residents walk around or wait for the player (Obstacles
## 0x0E, sent by [SimObstacleFeed]), and a client stop fought that.
func on_body_contact(rid: RID, by: Object, velocity: Vector3) -> void:
	var p: Person = _body_person.get(rid)
	if p == null or p.pose == null:
		return
	var from: Vector3 = (by as Node3D).global_position if by is Node3D else p.pos - velocity
	var dir: Vector3 = p.pos - from
	var v: float = velocity.length()
	var mass: float = (by as RigidBody3D).mass if by is RigidBody3D else 80.0
	var impulse: float = mass * v
	var kind: int = HumanPose.REACT_STUMBLE if (impulse > 12.0 and v > 2.0) or v > 4.0 else HumanPose.REACT_STOP
	if kind == HumanPose.REACT_STOP and (v < 0.3 or by is CharacterBody3D):
		return
	if p.pose.reaction != HumanPose.REACT_NONE and p.pose.react_t > 0.35:
		return
	p.pose.react(kind, -dir if dir.length_squared() > 1e-6 else Vector3.FORWARD)
	p.hold = 1.1 if kind == HumanPose.REACT_STUMBLE else 0.7
	p.stat_reactions += 1
	stat_reactions += 1


# --- occupancy (lit windows) ----------------------------------------------------------------

func _mark_occ(bid: int) -> void:
	if bid != 0:
		_occ_dirty[bid] = true


func _flush_occupancy() -> void:
	var by_b: Dictionary = {}
	for id: int in people:
		var p: Person = people[id]
		var bid: int = int(p.place.get("building", 0))
		if bid == 0 or not _occ_dirty.has(bid):
			continue
		var list: Array = by_b.get(bid, [])
		list.append({"storey": int(p.place.get("storey", 0)), "room": int(p.place.get("room", 255)), "awake": p.activity != HumanPose.ACT_SLEEP and int(p.place.get("purpose", 0)) != 1})
		by_b[bid] = list
	for bid: int in _occ_dirty:
		var list: Array = by_b.get(bid, [])
		_occ[bid] = list
		if world != null and world.buildings != null and world.buildings.has_method(&"set_occupancy"):
			world.buildings.call(&"set_occupancy", bid, list)
		occupancy_changed.emit(bid)
	_occ_dirty.clear()


## Occupants of a building as last sent to the building system:
## [{storey, room, awake}].
func occupants(building_id: int) -> Array:
	return _occ.get(building_id, [])


## Recomputes occupancy now (tests).
func flush_occupancy() -> void:
	for id: int in people:
		_mark_occ(int((people[id] as Person).place.get("building", 0)))
	_flush_occupancy()


# --- queries --------------------------------------------------------------------------------

func count() -> int:
	return people.size()


func person_ids() -> PackedInt64Array:
	var out := PackedInt64Array()
	for id: int in people:
		out.append(id)
	return out


func person(id: int) -> Person:
	return people.get(id)


func local_position(id: int) -> Vector3:
	var p: Person = people.get(id)
	return p.pos if p != null else Vector3(NAN, NAN, NAN)


## Godot-local positions and headings of the active people (map markers).
func marker_positions(out_pos: PackedVector3Array, out_heading: PackedFloat32Array) -> void:
	out_pos.resize(people.size())
	out_heading.resize(people.size())
	var i: int = 0
	for id: int in people:
		var p: Person = people[id]
		out_pos[i] = p.pos
		out_heading[i] = p.heading
		i += 1


## Nearest visible person hit by the segment [param from] -> [param to]
## (vertical capsule test); 0 when none.
func pick(from: Vector3, to: Vector3) -> int:
	var best: int = 0
	var bt: float = INF
	var d: Vector3 = to - from
	var len: float = d.length()
	if len < 1e-5:
		return 0
	var u: Vector3 = d / len
	for id: int in people:
		var p: Person = people[id]
		if not p.visible or p.params == null:
			continue
		var r: float = _capsule_radius(p) + 0.05
		var base: Vector3 = p.pose.root.origin if p.pose != null else p.pos
		var h: float = p.params.height
		var lying: bool = p.pose != null and p.pose.w_lie > 0.5
		var a: Vector3 = base
		var b: Vector3 = base + Vector3(0.0, h, 0.0)
		if lying:
			b = p.pose.root * Vector3(0.0, h, 0.0)
		var tt: float = _seg_seg_t(from, u, len, a, b, r)
		if tt < bt:
			bt = tt
			best = id
	return best


## Ray parameter (distance) where the ray comes within [param r] of segment a-b, INF if never.
static func _seg_seg_t(o: Vector3, u: Vector3, len: float, a: Vector3, b: Vector3, r: float) -> float:
	var steps: int = 48
	for k: int in steps + 1:
		var s: float = len * float(k) / float(steps)
		var q: Vector3 = o + u * s
		var ab: Vector3 = b - a
		var tt: float = clampf((q - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		if q.distance_to(a + ab * tt) <= r:
			return s
	return INF


## Readout for the inspect tool: name, age, sex, occupation, activity,
## purpose, room, storey, building, home_building, indoors.
func describe(id: int) -> Dictionary:
	var p: Person = people.get(id)
	if p == null:
		return {}
	var d: Dictionary = p.identity
	var occ: int = int(d.get("occupation", -1))
	var purpose: int = int(p.place.get("purpose", -1))
	var room: int = int(p.place.get("room", 255))
	var bld: int = int(p.place.get("building", 0))
	var role: String = world.buildings.building_role(bld) if bld != 0 and world != null and world.buildings != null else ""
	var occupation: String = OCCUPATION_NAMES[occ] if occ >= 0 and occ < OCCUPATION_NAMES.size() else "unknown"
	var location: String = ROOM_NAMES[room] if room < ROOM_NAMES.size() else "outdoors"
	if WORKPLACES.has(role):
		# The converted rooms keep their original residential floor plan.
		location = role
		if purpose == 3 and occ == 2:
			occupation = str(WORKPLACES[role])
	return {
		"id": id,
		"name": str(d.get("name", "")),
		"age": int(d.get("age_years", 0)),
		"sex": "female" if int(d.get("sex", 0)) == 0 else "male",
		"occupation": occupation,
		"activity": HumanPose.ACTIVITY_NAMES[p.activity] if p.activity < HumanPose.ACTIVITY_NAMES.size() else "unknown",
		"purpose": PURPOSE_NAMES[purpose] if purpose >= 0 and purpose < PURPOSE_NAMES.size() else "unknown",
		"room": location,
		"storey": int(p.place.get("storey", 0)),
		"building": bld,
		"home_building": int(d.get("home_building", 0)),
		"indoors": p.indoors,
	}


## Floating-origin rebase.
func rebase(shift: Vector3) -> void:
	for id: int in people:
		(people[id] as Person).shift(shift)
	for r: HumanRig in _free_rigs:
		r.global_position -= shift


## Near rig node count + free rigs (tests: no growth after churn).
func rig_nodes() -> int:
	return _rig_count


func body_count() -> int:
	return _body_person.size() + _free_bodies.size()
