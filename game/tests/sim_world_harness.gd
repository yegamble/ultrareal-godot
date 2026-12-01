class_name SimWorldHarness
extends RefCounted
## A SimClient + SimWorld + viewer camera wired like the game scene (no UI),
## for end-to-end tests against the real core.

var tc: TestCase
var client: SimClient
var world: SimWorld
var viewer: Camera3D
var info: Dictionary = {}
var world_info_msg: Dictionary = {}


func _init(p_tc: TestCase) -> void:
	tc = p_tc


## Connects over [param transport], opens the world and wires the runtime.
## Returns false (with failures recorded or the test skipped) on failure.
func start(transport: String, mode: int, save_dir: String, cfg_json: String, load_radius: float = 256.0) -> bool:
	client = await SimHarness.connect_client(tc, transport)
	if client == null:
		return false
	var req: int = client.open_world(mode, save_dir, cfg_json)
	world_info_msg = await client.wait_reply(req, 60000)
	if not tc.check(bool(world_info_msg.get("ok", false)), "OpenWorld ok: %s" % str(world_info_msg.get("error", "no reply"))):
		return false
	info = JSON.parse_string(str(world_info_msg["info_json"]))
	world = SimWorld.new()
	world.name = "SimWorld"
	tc.add(world)
	viewer = Camera3D.new()
	viewer.far = 4000.0
	world.add_child(viewer)
	viewer.current = true
	var cfg: Variant = JSON.parse_string(str(world_info_msg["config_json"]))
	world.setup(client, info, cfg if cfg is Dictionary else {})
	world.load_radius = load_radius
	world.viewer = viewer
	var sp: PackedFloat64Array = world.start_position()
	viewer.global_position = world.world_to_local(sp[0], sp[1] + 1.7, sp[2])
	return true


## Pumps frames until the area around the viewer is streamed, built and
## applied (or the timeout passes). Returns true when settled.
func settle(timeout_ms: int = 60000, min_chunks: int = 9) -> bool:
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	var stable: int = 0
	var last: int = -1
	while Time.get_ticks_msec() < deadline:
		await tc.tree.process_frame
		var n: int = world.terrain.loaded_keys().size()
		var busy: bool = world.terrain.pending_count() > 0 or world.buildings.pending_count() > 0 or world._queue.size() > 0 or client.stat_inbox > 0
		if n == last and not busy and n >= min_chunks:
			stable += 1
			if stable >= 20:
				return true
		else:
			stable = 0
		last = n
	return false


func local_spawn() -> Vector3:
	var sp: PackedFloat64Array = world.spawn_world
	return world.world_to_local(sp[0], sp[1], sp[2])


func ray(from: Vector3, to: Vector3, mask: int = 0xFFFFFFFF) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	return world.get_world_3d().direct_space_state.intersect_ray(q)


func stop() -> void:
	if client != null:
		await client.shutdown_and_close()
