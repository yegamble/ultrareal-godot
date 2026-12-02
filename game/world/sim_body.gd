class_name SimBody
extends RigidBody3D
## Pooled Jolt rigid body used for props, detached building components
## (debris) and temporary fragments/glass shards. Reports hard contacts with
## building components to [member impact_sink] (BuildingSystem) so energetic
## collisions damage buildings. One CollisionShape3D + one MeshInstance3D.

enum Role { NONE, PROP, DEBRIS, FRAGMENT }

## A hard contact with anything (terrain, buildings, other bodies), at most
## every [member hit_interval_ms]; [param impulse_ns] = mass * approach speed.
## Emitted only with [member emit_hits] (the pool owner forwards it to audio).
signal hit(body: SimBody, pos: Vector3, impulse_ns: float)

var role: int = Role.NONE
## Props: entity id. Debris: building id.
var entity_id: int = 0
var component: int = -1
var prop_kind: int = -1
var material_id: int = 0
var size: Vector3 = Vector3.ONE
var shape_id: int = 0
## Building system node: impacts with its static body are forwarded to it.
var impact_sink: Node
var impact_min_ns: float = 2.0
var impact_min_speed: float = 1.5
## Wall-clock spawn time: only orders bodies (oldest first), never times them.
var spawned_ms: int = 0
## Simulated (physics) seconds since spawn, awake since the last rest,
## resting (in contact, barely moving) without falling asleep, and asleep
## without interruption (-1 = awake). Advanced by the owner's
## _physics_process, so a slow machine that runs fewer physics steps per
## wall-clock second does not age bodies faster than it simulates them.
var age_s: float = 0.0
var awake_s: float = 0.0
var rest_s: float = 0.0
var asleep_s: float = -1.0
var reported_settled: bool = false
var last_report_ms: int = 0
var last_report_pos := Vector3(INF, INF, INF)
## Waiting for terrain collision below before simulating.
var waiting_for_ground: bool = false
## Debris created frozen because the simulation cap was full (DebrisSystem);
## the impulse it gets when it starts falling.
var waiting: bool = false
var pending_impulse := Vector3.ZERO
## Velocity a waiting debris body starts with (in flight when it was saved).
var pending_lin := Vector3.ZERO
var pending_ang := Vector3.ZERO
## Debris: contacts never damage buildings (MOVING_QUIET: repair of an old
## save); reported again with the flag while it is in flight.
var quiet: bool = false
## Debris: the transform and velocity it was spawned with (tests, diagnostics).
var spawn_xform := Transform3D.IDENTITY
var spawn_lin := Vector3.ZERO
var spawn_ang := Vector3.ZERO
var emit_hits: bool = false
var hit_min_speed: float = 0.9
var hit_interval_ms: int = 80
var _last_hit_ms: int = 0

var col: CollisionShape3D
var mesh: MeshInstance3D
var _last_impact_ms: Dictionary = {}
## People system (PeopleSystem): contacts with its capsules are forwarded to
## on_body_contact so people react to thrown / pushed objects.
static var people_sink: Object


func _init() -> void:
	col = CollisionShape3D.new()
	add_child(col)
	mesh = MeshInstance3D.new()
	add_child(mesh)
	contact_monitor = true
	max_contacts_reported = 4
	can_sleep = true


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if people_sink != null and is_instance_valid(people_sink):
		var pid: int = people_sink.get_instance_id()
		for i: int in state.get_contact_count():
			if state.get_contact_collider_id(i) == pid:
				people_sink.call(&"on_body_contact", state.get_contact_collider(i), self, state.linear_velocity)
	if impact_sink == null and not emit_hits:
		return
	var sink_id: int = impact_sink.get_instance_id() if impact_sink != null else 0
	var hit_j: float = 0.0
	var hit_pos := Vector3.ZERO
	for i: int in state.get_contact_count():
		# Hit strength from the approach speed along the contact normal (the
		# solver's per-step impulse also contains resting weight * dt).
		var v: Vector3 = state.get_contact_local_velocity_at_position(i)
		var approach: float = absf(v.dot(state.get_contact_local_normal(i)))
		if emit_hits and approach >= hit_min_speed and mass * approach > hit_j:
			hit_j = mass * approach
			hit_pos = state.get_contact_local_position(i)
		if impact_sink == null or state.get_contact_collider_id(i) != sink_id:
			continue
		if approach < impact_min_speed:
			continue
		var j: float = mass * approach
		if j < impact_min_ns:
			continue
		var shape_idx: int = state.get_contact_collider_shape(i)
		var rid: RID = state.get_contact_collider(i)
		var now: int = Time.get_ticks_msec()
		var key: int = rid.get_id() * 4096 + shape_idx
		if now - int(_last_impact_ms.get(key, -100000)) < 250:
			continue
		_last_impact_ms[key] = now
		impact_sink.call_deferred("report_impact", rid, shape_idx, j, self)
	if hit_j > 0.0:
		var t: int = Time.get_ticks_msec()
		if t - _last_hit_ms >= hit_interval_ms:
			_last_hit_ms = t
			call_deferred("emit_signal", "hit", self, hit_pos, hit_j)


## Resets the body for reuse (pool) with a new shape/size/mass.
func configure(p_role: int, p_shape: Shape3D, p_mesh: Mesh, mesh_scale: Vector3, mat: Material, p_mass: float, pm: PhysicsMaterial) -> void:
	role = p_role
	col.shape = p_shape
	mesh.mesh = p_mesh
	mesh.scale = mesh_scale
	mesh.material_override = mat
	mass = maxf(p_mass, 0.05)
	physics_material_override = pm
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze = false
	sleeping = false
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	collision_layer = 1
	collision_mask = 1 | 2 | 16
	spawned_ms = Time.get_ticks_msec()
	age_s = 0.0
	awake_s = 0.0
	rest_s = 0.0
	asleep_s = -1.0
	reported_settled = false
	last_report_ms = 0
	last_report_pos = Vector3(INF, INF, INF)
	waiting_for_ground = false
	waiting = false
	pending_impulse = Vector3.ZERO
	pending_lin = Vector3.ZERO
	pending_ang = Vector3.ZERO
	quiet = false
	_last_hit_ms = 0
	_last_impact_ms.clear()


## Parks the body in the pool (no physics, invisible).
func park() -> void:
	role = Role.NONE
	freeze = true
	visible = false
	collision_layer = 0
	collision_mask = 0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	process_mode = Node.PROCESS_MODE_DISABLED
	col.shape = null
	mesh.mesh = null
	impact_sink = null
