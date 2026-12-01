class_name ToolBelt
extends Node3D
## Hotbar of [PlayerTool]s. Routes input to the selected tool, steps tools in
## physics/frames, and provides the view ray. The world side is injected via
## [member world] (a [WorldInteraction]); tools never touch world logic.

signal tool_selected(index: int, tool: PlayerTool)
## Mirror of every tool's `used` signal.
signal tool_used(tool: PlayerTool, event: StringName, data: Dictionary)

var tools: Array[PlayerTool] = []
var selected: int = 0
var world: WorldInteraction:
	set(value):
		world = value
		for t: PlayerTool in tools:
			t.world = value
## Provides the view: a Camera3D (or any Node3D looking down -Z).
var view: Node3D
## Body excluded from view rays (the player).
var owner_body: CollisionObject3D
var input_enabled: bool = true


func _ready() -> void:
	if tools.is_empty():
		for t: PlayerTool in [GrabTool.new(), PushTool.new(), DestructionTool.new(), TerrainBrushTool.new(), PlaceTool.new(), RemoveTool.new(), InspectTool.new()]:
			add_tool(t)
	select(0)


func add_tool(t: PlayerTool) -> void:
	t.belt = self
	t.world = world
	t.used.connect(func(ev: StringName, data: Dictionary) -> void: tool_used.emit(t, ev, data))
	tools.append(t)


func current() -> PlayerTool:
	return tools[selected] if selected >= 0 and selected < tools.size() else null


func select(index: int) -> void:
	if tools.is_empty():
		return
	index = posmod(index, tools.size())
	var prev: PlayerTool = current()
	if prev != null and index != selected:
		prev.deactivated()
	selected = index
	current().activated()
	tool_selected.emit(selected, current())


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return
	if select_from_event(event):
		return
	var t: PlayerTool = current()
	if t == null:
		return
	var modifier: bool = Input.is_action_pressed("tool_modifier")
	if event.is_action_pressed("tool_next"):
		if modifier:
			t.adjust(-1)
		else:
			select(selected + 1)
		return
	if event.is_action_pressed("tool_prev"):
		if modifier:
			t.adjust(1)
		else:
			select(selected - 1)
		return
	if event.is_action("tool_primary") and not event.is_echo():
		if event.is_action_pressed("tool_primary") or event.is_action_released("tool_primary"):
			t.primary(event.is_action_pressed("tool_primary"))
	if event.is_action("tool_secondary") and not event.is_echo():
		if event.is_action_pressed("tool_secondary") or event.is_action_released("tool_secondary"):
			t.secondary(event.is_action_pressed("tool_secondary"))


## Hotbar keys 1-7 and I (Inspect). Returns true when the event selected a tool.
func select_from_event(event: InputEvent) -> bool:
	for i: int in 7:
		if event.is_action_pressed("hotbar_%d" % (i + 1)) and i < tools.size():
			select(i)
			return true
	if event.is_action_pressed("inspect"):
		for i: int in tools.size():
			if tools[i] is InspectTool:
				select(i)
				return true
	return false


func _physics_process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_physics_process_body(delta)
	FrameProbe.end(&"tool_belt.phys", t0)


func _physics_process_body(delta: float) -> void:
	var t: PlayerTool = current()
	if t != null:
		t.physics_step(delta)


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"tool_belt.proc", t0)


func _process_body(delta: float) -> void:
	var t: PlayerTool = current()
	if t != null:
		t.frame_step(delta)


# --- view helpers ---------------------------------------------------------------------

func view_origin() -> Vector3:
	return view.global_position if view != null else global_position


func view_forward() -> Vector3:
	return -(view.global_basis.z if view != null else global_basis.z).normalized()


func ray_from_view(max_dist: float, mask: int = 0xFFFFFFFF) -> Dictionary:
	var from: Vector3 = view_origin()
	var q := PhysicsRayQueryParameters3D.create(from, from + view_forward() * max_dist, mask)
	if owner_body != null:
		q.exclude = [owner_body.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


func add_body_exception(b: PhysicsBody3D) -> void:
	if owner_body is PhysicsBody3D:
		(owner_body as PhysicsBody3D).add_collision_exception_with(b)


func remove_body_exception(b: PhysicsBody3D) -> void:
	if owner_body is PhysicsBody3D and is_instance_valid(b):
		(owner_body as PhysicsBody3D).remove_collision_exception_with(b)
