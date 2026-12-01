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
## 21-bone Skeleton3D, full procedural animation) for the closest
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
const PURPOSE_NAMES: PackedStringArray = ["at home", "sleeping", "commuting", "working", "school", "errand", "leisure", "visiting", "displaced", "away"]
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

var people: Dictionary = {}       # id -> Person
var crowd: CrowdRenderer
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
var _mesh_lru: Array[int] = []
var _jobs: Dictionary = {}         # id -> [task id, MeshJob]
var _floors: Dictionary = {}       # building id -> BuildingFloors
var _occ_dirty: Dictionary = {}    # building id -> true
var _occ: Dictionary = {}          # building id -> Array of occupant dicts
var _t_occ: float = 0.0
var _now: float = 0.0
var _frame: int = 0
var _settings: Node
var _order: Array[Person] = []
var _cand: Array[Person] = []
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

func _on_identity(list: Array) -> void:
	for d: Variant in list:
		if not (d is Dictionary):
			continue
		var id: int = int((d as Dictionary).get("id", 0))
		var p: Person = people.get(id)
		if p == null:
			p = Person.new()
			p.id = id
			p.system = self
			people[id] = p
		p.set_identity(d)


func _on_place(list: Array) -> void:
	for d: Variant in list:
		if not (d is Dictionary):
			continue
		var id: int = int((d as Dictionary).get("id", 0))
		var p: Person = people.get(id)
		if p == null:
			p = Person.new()
			p.id = id
			p.system = self
			people[id] = p
		var old_b: int = int(p.place.get("building", 0))
		p.place = d
		p.lie_resolved = false
		_mark_occ(old_b)
		_mark_occ(int((d as Dictionary).get("building", 0)))


func _on_batch(m: Dictionary) -> void:
	stat_batches += 1
	var ids: PackedInt64Array = m.get("ids", PackedInt64Array())
	var pos: PackedFloat64Array = m.get("pos", PackedFloat64Array())
	var hd: PackedFloat32Array = m.get("heading", PackedFloat32Array())
	var spd: PackedFloat32Array = m.get("speed", PackedFloat32Array())
	var act: PackedByteArray = m.get("activity", PackedByteArray())
	var fl: PackedByteArray = m.get("flags", PackedByteArray())
	var now: float = float(Time.get_ticks_usec()) * 1e-6
	var seen: Dictionary = {}
	for i: int in ids.size():
		var id: int = ids[i]
		seen[id] = true
		var p: Person = people.get(id)
		if p == null:
			p = Person.new()
			p.id = id
			p.system = self
			people[id] = p
		if p.params == null:
			p.set_identity({"id": id, "appearance_seed": id})
		var lp: Vector3 = world.world_to_local(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2]) if world != null else Vector3(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2])
		var prev_act: int = p.act[p.newest()] if p.n > 0 else -1
		p.push(now, lp, hd[i], spd[i], act[i], fl[i])
		p.last_seen = now
		if (fl[i] & 2) != 0 or p.n == 1:
			p.extra_delay = 0.0
			p.hold = 0.0
			p.sample(now)
			_ground_person(p)
			p.pose.activity = p.activity
			p.pose.snap(p.pos, p.heading)
			p.lie_resolved = false
		if prev_act != act[i]:
			_mark_occ(int(p.place.get("building", 0)))
			if act[i] == HumanPose.ACT_SLEEP:
				p.lie_resolved = false
	for id: int in people.keys():
		if not seen.has(id):
			var p: Person = people[id]
			_mark_occ(int(p.place.get("building", 0)))
			_release(p)
			people.erase(id)


# --- frame ----------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"people_system.proc", t0)


func _process_body(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	_now = float(t0) * 1e-6
	_frame += 1
	var tc: int = FrameProbe.begin()
	_collect_meshes()
	FrameProbe.end(&"people.collect", tc)
	var cam: Node3D = camera if camera != null else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var cp: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	# Interpolate everyone, then rank by distance for the near slots.
	_order.clear()
	for id: int in people:
		var p: Person = people[id]
		if p.n == 0 or p.params == null:
			p.visible = false
			continue
		if p.hold > 0.0:
			p.hold -= delta
			p.extra_delay = minf(p.extra_delay + delta, 1.6)
		elif p.extra_delay > 0.0:
			p.extra_delay = maxf(0.0, p.extra_delay - delta * 0.5)
		p.sample(_now - interp_delay - p.extra_delay)
		p.dist = p.pos.distance_to(cp)
		var vis: bool = p.dist < far_range and not (p.indoors and p.dist > interior_range)
		vis = vis and int(p.place.get("purpose", 0)) != 9
		p.visible = vis
		if vis:
			_order.append(p)
	# Only the near candidates need ranking (a lambda sort of everyone costs
	# ~1 ms of GDScript per frame at 100 people): move them to the front.
	var cand: Array[Person] = _cand
	cand.clear()
	var rest: Array[Person] = _rest
	rest.clear()
	var lim: float = near_range + 3.0
	for p: Person in _order:
		if p.dist < lim:
			cand.append(p)
		else:
			rest.append(p)
	if cand.size() > 1:
		cand.sort_custom(_closer)
	_order.clear()
	_order.append_array(cand)
	_order.append_array(rest)
	crowd.begin()
	var near_used: int = 0
	stat_near = 0
	stat_crowd = 0
	stat_hidden = 0
	var near_us: int = 0
	var crowd_us: int = 0
	for p: Person in _order:
		var tp: int = Time.get_ticks_usec()
		var want_near: bool = near_used < near_count and p.dist < (near_range + (3.0 if p.tier == 2 else 0.0))
		if want_near and not _ensure_mesh(p):
			want_near = false
		_drive_pose(p)
		if want_near:
			near_used += 1
			var tn: int = FrameProbe.begin()
			_to_near(p)
			FrameProbe.end(&"people.to_near", tn)
			p.pose.update(delta)
			p.rig.global_transform = p.pose.root
			p.rig.apply_pose(p.pose)
			p.rig.set_outdoors(not p.indoors)
			if p.pose.steps != p.heard_steps:
				p.heard_steps = p.pose.steps
				_footstep(p)
			stat_near += 1
			near_us += Time.get_ticks_usec() - tp
		else:
			_to_crowd(p)
			# Far crowd: gait at 1/2 or 1/3 rate (travel accumulates), root every frame.
			var every: int = 1 if p.dist < 40.0 else (2 if p.dist < 80.0 else 3)
			p.crowd_dt += delta
			if every == 1 or (_frame + p.id) % every == 0:
				p.pose.update_crowd(p.crowd_dt)
				p.crowd_dt = 0.0
			else:
				var dp: Vector3 = p.pos - p.root_pos
				p.pose.crowd_root.origin += Vector3(dp.x, p.pose.floor_y - p.root_floor, dp.z)
			p.root_pos = p.pos
			p.root_floor = p.pose.floor_y
			var sc: float = p.params.height / crowd.templates[p.template].height
			var g: float = clampf(sqrt(p.params.girth / crowd.templates[p.template].girth), 0.9, 1.15)
			var xf := Transform3D(p.pose.crowd_root.basis * Basis.from_scale(Vector3(sc * g, sc, sc * g)), p.pose.crowd_root.origin)
			crowd.add(p.template, xf, p.look, not p.indoors, p.pose.crowd_arm, p.pose.crowd_hip_l, p.pose.crowd_knee_l, p.pose.crowd_hip_r, p.pose.crowd_knee_r)
			stat_crowd += 1
			crowd_us += Time.get_ticks_usec() - tp
	for id: int in people:
		var p: Person = people[id]
		if not p.visible:
			if p.tier == 2:
				_rig_release(p)
			p.tier = 0
			stat_hidden += 1
	var tcc: int = FrameProbe.begin()
	crowd.commit()
	FrameProbe.end(&"people.crowd_commit", tcc)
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


func _physics_process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_physics_process_body(delta)
	FrameProbe.end(&"people_system.phys", t0)


func _physics_process_body(_delta: float) -> void:
	var space: RID = get_world_3d().space
	var cam: Node3D = camera if camera != null else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var cp: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var n: int = 0
	for id: int in people:
		var p: Person = people[id]
		var want: bool = p.visible and p.pos.distance_to(cp) < collision_range and p.pose != null and p.pose.w_lie < 0.5
		if want and not p.body.is_valid():
			p.body = _body_acquire(p, space)
		elif not want and p.body.is_valid():
			_body_release(p)
		if p.body.is_valid():
			n += 1
			var c: Vector3 = p.pose.root.origin + Vector3(0.0, p.params.height * 0.5 * (1.0 - 0.3 * p.pose.w_sit), 0.0)
			if p.pose.w_sit > 0.5:
				c = p.pose.root * (p.pose.hips_pos + Vector3(0.0, 0.25 * p.params.height / 1.75, 0.0))
			PhysicsServer3D.body_set_state(p.body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, c))
	stat_bodies = n


# --- placement ------------------------------------------------------------------------------

## Floor height (local y) under (x, z) for this person: terrain outdoors,
## storey floor or stair tread indoors. [param hint] is a nearby height.
func floor_at(p: Person, x: float, z: float, hint: float) -> float:
	if world == null:
		return NAN
	var bid: int = int(p.place.get("building", 0))
	if p.indoors and bid != 0:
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
					return (bf.stairs[si] * top_local).y + float(b.oy - world.origin.y)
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


## Body support height for the person this frame, and pose inputs.
func _drive_pose(p: Person) -> void:
	var pose: HumanPose = p.pose
	pose.pos = p.pos
	pose.heading = p.heading
	pose.activity = p.activity
	_ground_person(p)
	if p.activity == HumanPose.ACT_SLEEP and not p.lie_resolved:
		_resolve_lie(p)


static func _closer(a: Person, b: Person) -> bool:
	return a.dist < b.dist


func _ground_person(p: Person) -> void:
	# Re-evaluated only when the person moved (floors / terrain are static per frame).
	var f: float
	if p.floor_valid and p.floor_indoor == p.indoors and absf(p.pos.x - p.floor_at_pos.x) < 0.02 and absf(p.pos.z - p.floor_at_pos.z) < 0.02 and absf(p.pos.y - p.floor_at_pos.y) < 0.02:
		f = p.floor_cache
	else:
		f = floor_at(p, p.pos.x, p.pos.z, p.pos.y)
		if is_nan(f):
			f = p.pos.y
		p.floor_cache = f
		p.floor_at_pos = p.pos
		p.floor_valid = true
		p.floor_indoor = p.indoors
	var pose: HumanPose = p.pose
	pose.floor_y = f
	pose.seated_by_height = p.pos.y - f > 0.3
	# Walking / standing: the feet follow the rendered ground, not the core's
	# walkway height.
	if (p.activity == HumanPose.ACT_WALK or p.activity == HumanPose.ACT_IDLE or p.activity == HumanPose.ACT_DISTRESS) and p.pos.y - f < 0.2:
		pose.pos.y = f


## Sleeping: lie along the bed (or sofa) under the spot, head at the wall end.
func _resolve_lie(p: Person) -> void:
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
		rig.name = "Rig%d" % _rig_count
		_rig_count += 1
		add_child(rig)
	rig.visible = true
	var c: Array = _mesh_cache[p.id]
	rig.assign(p.id, p.params, c[0], c[1], c[2])
	p.rig = rig
	p.tier = 2


func _to_crowd(p: Person) -> void:
	if p.tier == 2:
		_rig_release(p)
	p.tier = 1


func _rig_release(p: Person) -> void:
	if p.rig != null:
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
	if _mesh_cache.has(p.id):
		_mesh_lru.erase(p.id)
		_mesh_lru.append(p.id)
		return true
	if not _jobs.has(p.id) and _jobs.size() < max_mesh_jobs:
		var job := MeshJob.new()
		job.params = p.params
		var task: int = ThreadGuard.task(PeopleSystem._build_job.bind(job), "person mesh")
		_jobs[p.id] = [task, job]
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
			var old: int = _mesh_lru.pop_front()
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


func _body_acquire(p: Person, space: RID) -> RID:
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
	var r: float = _capsule_radius(p)
	var h: float = p.params.height * (0.62 if p.pose.w_sit > 0.5 else 1.0)
	PhysicsServer3D.shape_set_data(PhysicsServer3D.body_get_shape(b, 0), {"radius": r, "height": maxf(h, 2.0 * r + 0.01)})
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
	return {
		"id": id,
		"name": str(d.get("name", "")),
		"age": int(d.get("age_years", 0)),
		"sex": "female" if int(d.get("sex", 0)) == 0 else "male",
		"occupation": OCCUPATION_NAMES[occ] if occ >= 0 and occ < OCCUPATION_NAMES.size() else "unknown",
		"activity": HumanPose.ACTIVITY_NAMES[p.activity] if p.activity < HumanPose.ACTIVITY_NAMES.size() else "unknown",
		"purpose": PURPOSE_NAMES[purpose] if purpose >= 0 and purpose < PURPOSE_NAMES.size() else "unknown",
		"room": ROOM_NAMES[room] if room < ROOM_NAMES.size() else "outdoors",
		"storey": int(p.place.get("storey", 0)),
		"building": int(p.place.get("building", 0)),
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
