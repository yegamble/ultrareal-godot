extends TestCase
## Player tools emit their signals and call the injected interface (no world logic).

class RecordingWorld:
	extends WorldInteraction
	var calls: Array[String] = []
	func terrain_edit(_p: Vector3, _r: float, _d: float) -> void: calls.append("terrain_edit")
	func destroy(_h: Dictionary, _i: Vector3) -> void: calls.append("destroy")
	func place_object(_k: int, _x: Transform3D) -> void: calls.append("place_object")
	func remove_object(_c: Object, _r: RID, _s: int) -> void: calls.append("remove_object")
	func place_kind_names() -> PackedStringArray: return PackedStringArray(["a", "b"])


var belt: ToolBelt
var world: RecordingWorld
var root3d: Node3D


func _setup() -> void:
	root3d = Node3D.new()
	add(root3d)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.position = Vector3(0, -0.5, 0)
	root3d.add_child(floor_body)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.6, 4)
	root3d.add_child(cam)
	cam.look_at(Vector3(0, 0.5, 0))
	world = RecordingWorld.new()
	belt = ToolBelt.new()
	belt.view = cam
	belt.world = world
	root3d.add_child(belt)
	await physics_frames(2)


func _box(pos: Vector3, mass: float) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.mass = mass
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = Vector3(0.6, 0.6, 0.6)
	cs.shape = s
	b.add_child(cs)
	b.position = pos
	root3d.add_child(b)
	return b


func test_destruction_emits_hit_and_impulse() -> void:
	await _setup()
	var target := _box(Vector3(0, 0.5, 0), 20.0)
	await physics_frames(2)
	var t: DestructionTool = belt.tools[2]
	belt.select(2)
	var got: Array = []
	t.destruction_requested.connect(func(hit: Dictionary, imp: Vector3) -> void: got.append([hit, imp]))
	t.primary(true)
	check_eq(got.size(), 1, "destruction_requested emitted once")
	if got.size() == 1:
		check(got[0][0].get("collider") == target, "reports the hit collider")
		check((got[0][1] as Vector3).length() > 0.0, "reports an impulse")
		check((got[0][1] as Vector3).normalized().dot(belt.view_forward()) > 0.99, "impulse along the view ray")
	check(world.calls.has("destroy"), "calls WorldInteraction.destroy")


func test_terrain_brush_emits_edits() -> void:
	await _setup()
	var t: TerrainBrushTool = belt.tools[3]
	belt.select(3)
	var edits: Array = []
	t.terrain_edit_requested.connect(func(p: Vector3, r: float, d: float) -> void: edits.append([p, r, d]))
	t.primary(true)
	await physics_frames(20)
	t.primary(false)
	check(edits.size() >= 2, "periodic raise edits while held (%d)" % edits.size())
	if not edits.is_empty():
		check(float(edits[0][2]) > 0.0, "raise has positive delta")
		check_near(float(edits[0][1]), t.radius, 1e-6, "radius reported")
	edits.clear()
	t.secondary(true)
	await physics_frames(12)
	t.secondary(false)
	check(not edits.is_empty() and float(edits[0][2]) < 0.0, "lower has negative delta")
	check(world.calls.has("terrain_edit"), "calls WorldInteraction.terrain_edit")


func test_grab_carry_throw() -> void:
	await _setup()
	var b := _box(Vector3(0, 0.3, 0), 8.0)
	await physics_frames(10)
	var t: GrabTool = belt.tools[0]
	t.reach = 10.0
	belt.select(0)
	var ev: Array[String] = []
	t.grabbed.connect(func(_b: RigidBody3D) -> void: ev.append("grabbed"))
	t.thrown.connect(func(_b: RigidBody3D, _i: Vector3) -> void: ev.append("thrown"))
	t.primary(true)
	check(t.held == b, "holding the body")
	var y0: float = b.global_position.y
	await physics_frames(60)
	check(b.global_position.y > y0 + 0.2, "spring lifts a light object (%.2f -> %.2f)" % [y0, b.global_position.y])
	t.secondary(true)
	check(ev == ["grabbed", "thrown"], "grab then throw signals: %s" % str(ev))
	check(t.held == null, "released on throw")


func test_grab_is_mass_aware() -> void:
	var g := Vector3(0, -9.80665, 0)
	var light: Vector3 = GrabTool.spring_force(5.0, Vector3.ZERO, Vector3.ZERO, Vector3(0, 0.5, 0), 80.0, 16.0, g, 900.0)
	check(light.y > 5.0 * 9.80665, "light object: force exceeds its weight")
	var heavy: Vector3 = GrabTool.spring_force(500.0, Vector3.ZERO, Vector3.ZERO, Vector3(0, 0.5, 0), 80.0, 16.0, g, 900.0)
	check_near(heavy.length(), 900.0, 1e-3, "heavy object: force capped at max_force")
	check(heavy.y < 500.0 * 9.80665, "cannot lift 500 kg")


func test_push_place_remove_signals() -> void:
	await _setup()
	var b := _box(Vector3(0, 0.3, 0), 10.0)
	await physics_frames(5)
	var push: PushTool = belt.tools[1]
	var pushed: Array = []
	push.pushed.connect(func(c: Object, _p: Vector3, i: Vector3) -> void: pushed.append([c, i]))
	push.primary(true)
	check(pushed.size() == 1 and pushed[0][0] == b, "push reports the body")
	await physics_frames(3)
	check(b.linear_velocity.length() > 0.1, "push applies an impulse")
	var place: PlaceTool = belt.tools[4]
	var placed: Array = []
	place.place_requested.connect(func(k: int, x: Transform3D) -> void: placed.append([k, x]))
	place.secondary(true)
	check_eq(place.kind, 1, "RMB cycles kind")
	place.primary(true)
	check_eq(placed.size(), 1, "place_requested emitted")
	check(world.calls.has("place_object"), "calls place_object")
	var rem: RemoveTool = belt.tools[5]
	var removed: Array = []
	rem.remove_requested.connect(func(c: Object, _r: RID, _s: int) -> void: removed.append(c))
	rem.primary(true)
	check_eq(removed.size(), 1, "remove_requested emitted")
	check(world.calls.has("remove_object"), "calls remove_object")
	var mirrored: Array = []
	belt.tool_used.connect(func(_t: PlayerTool, e: StringName, _d: Dictionary) -> void: mirrored.append(e))
	push.primary(true)
	check(mirrored.has(&"pushed"), "ToolBelt mirrors tool events")


func test_input_actions_registered() -> void:
	InputSetup.register()
	for a: String in ["move_forward", "jump", "crouch", "sprint", "tool_primary", "tool_secondary", "cycle_camera", "pause", "toggle_map", "toggle_diagnostics", "hotbar_1"]:
		check(InputMap.has_action(a), "action " + a)
	var has_pad: bool = false
	for e: InputEvent in InputMap.action_get_events("jump"):
		if e is InputEventJoypadButton:
			has_pad = true
	check(has_pad, "gamepad binding for jump")
