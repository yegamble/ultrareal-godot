extends TestCase
## Inspect tool: readouts for building components (streamed from the core)
## and people (PeopleSystem.describe() dictionaries).


func test_person_readout_formatting() -> void:
	var d: Dictionary = {"name": "Ada Lovelace", "age": 36, "sex": "female", "occupation": "works_from_home",
		"activity": "sitting", "purpose": "at_home", "room": "living", "storey": 0, "building": 77, "home_building": 77, "indoors": true}
	var info: Dictionary = InspectFormat.person(d)
	check_eq(info["title"], "Ada Lovelace", "name is the title")
	var t: String = InspectFormat.text(info)
	check(t.contains("36 years, female, works from home"), "age, sex, occupation: " + t)
	check(t.contains("doing: sitting   purpose: at home"), "activity and purpose: " + t)
	check(t.contains("home: building 77"), "home building: " + t)
	check(t.contains("indoors, building 77 (home), ground floor, living"), "where: " + t)
	var out: Dictionary = InspectFormat.person({"name": "Bo", "age": 8, "sex": "male", "occupation": "pupil", "activity": "walking",
		"purpose": "school", "room": "outdoors", "storey": 0, "building": 0, "home_building": 12, "indoors": false})
	var t2: String = InspectFormat.text(out)
	check(t2.contains("outdoors") and not t2.contains("indoors"), "outdoors: " + t2)
	check(t2.contains("doing: walking   purpose: school"), "walking to school: " + t2)
	var upstairs: String = InspectFormat.text(InspectFormat.person({"name": "C", "indoors": true, "building": 5, "home_building": 9, "storey": 1, "room": "master_bedroom"}))
	check(upstairs.contains("building 5, storey 1, master bedroom"), "visiting upstairs: " + upstairs)
	check_eq(InspectFormat.person({})["title"], "Person", "unnamed person")


func test_tool_registered() -> void:
	var belt := ToolBelt.new()
	add(belt)
	await frames(1)
	var idx: int = -1
	for i: int in belt.tools.size():
		if belt.tools[i] is InspectTool:
			idx = i
	check(idx >= 0, "Inspect is on the tool belt")
	check(idx < 7, "reachable by a hotbar key (slot %d)" % (idx + 1))
	check(InputMap.has_action("inspect"), "inspect action (I)")
	check(not (belt.current() is InspectTool), "starts on another tool")
	var ev := InputEventAction.new()
	ev.action = "inspect"
	ev.pressed = true
	check(belt.select_from_event(ev), "I is a tool selection key")
	check(belt.current() is InspectTool, "I selects the Inspect tool")


func test_ipc_building_component_readout() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return
	check(await h.settle(90000), "streamed")
	var w: SimWorld = h.world
	var b: SimBuilding = w.buildings.nearest_building(h.local_spawn())
	if not check(b != null, "a building near the spawn"):
		await h.stop()
		return
	var wall: int = -1
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_WALL and not b.is_interior(i) and (b.cflags(i) & SimBuilding.FLAG_LOAD_BEARING) != 0 and b.states[i] == 0 and b.pos(i).y < 2.6:
			wall = i
			break
	if not check(wall >= 0, "a load-bearing exterior wall"):
		await h.stop()
		return
	var si := SimInteraction.new(w)
	# 1) Describe the exact physics hit of that component.
	var hit: Dictionary = w.buildings.hit_for(b.id, wall)
	var info: Dictionary = si.describe(hit, Vector3.ZERO, Vector3.ZERO)
	_check_component(info, b, wall, w)
	# 2) The tool: camera outside the wall looking at it through the crosshair.
	var centre: Vector3 = hit["position"]
	var sz: Vector3 = b.size(wall)
	var axis: Vector3 = Vector3(0, 0, 1) if sz.z <= sz.x else Vector3(1, 0, 0)
	var n: Vector3 = ((b.basis() * Basis(Vector3.UP, b.cyaw(wall))) * axis).normalized()
	# Outside = away from the building origin.
	var bo: Vector3 = b.to_relative(Vector3.ZERO, w.origin.x, w.origin.y, w.origin.z)
	if n.dot(centre - bo) < 0.0:
		n = -n
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.global_position = centre + n * 2.5
	cam.look_at(centre, Vector3.UP if absf(n.y) < 0.9 else Vector3.FORWARD)
	var belt := ToolBelt.new()
	belt.view = cam
	belt.world = si
	w.add_child(belt)
	await frames(1)
	var tool: InspectTool = null
	for t: PlayerTool in belt.tools:
		if t is InspectTool:
			tool = t
	belt.select(belt.tools.find(tool))
	await physics_frames(2)
	tool.refresh()
	var seen: Dictionary = h.ray(cam.global_position, cam.global_position - cam.global_basis.z * 80.0)
	var looked: Dictionary = w.buildings.lookup(seen.get("rid", RID()), int(seen.get("shape", -1))) if not seen.is_empty() else {}
	if check(not looked.is_empty(), "the crosshair ray hits a building component"):
		var lb: SimBuilding = looked["building"]
		_check_component(tool.info, lb, int(looked["component"]), w)
		check_eq(int(looked["component"]), wall, "the aimed wall is what the tool reports")
	check(tool.readout().begins_with("Wall\n"), "HUD text starts with the kind: " + tool.readout().left(40))
	check(tool.status().contains("Wall"), "status line names the target")
	# Pin keeps the readout while looking away.
	tool.primary(true)
	check(tool.pinned, "LMB pins")
	cam.look_at(cam.global_position + Vector3(0, 1, 0.001), Vector3.FORWARD)
	tool.frame_step(1.0)
	check_eq(int(tool.info.get("component", -1)), wall, "pinned readout kept")
	tool.primary(true)
	check(not tool.pinned, "LMB again releases")
	# Looking at the sky: nothing.
	check(tool.info.is_empty() or str(tool.info.get("kind", "")) != "component", "sky: no component readout")
	await h.stop()


func _check_component(info: Dictionary, b: SimBuilding, i: int, w: SimWorld) -> void:
	check_eq(int(info.get("building", -1)), b.id, "building id")
	check_eq(int(info.get("component", -1)), i, "component index")
	var t: String = InspectFormat.text(info)
	check(t.begins_with(b.kind_name(i).replace("_", " ").capitalize()), "kind name: " + t.left(30))
	check(t.contains("building %d   component %d" % [b.id, i]), "ids line")
	var mat: String = str(w.material_props(b.material(i)).get("name", InspectFormat.MATERIAL_NAMES[b.material(i)])).replace("_", " ")
	check(t.contains("material: " + mat), "material %s in: %s" % [mat, t])
	check(t.contains("state: %s   health %d%%" % [InspectFormat.STATE_NAMES[b.states[i]], roundi(b.health(i) * 100.0)]), "state and health in: " + t)
	check(t.contains("mass: " + InspectFormat.mass_text(b.mass(i))), "mass %.1f kg in: %s" % [b.mass(i), t])
	check(b.mass(i) > 1.0, "a wall has real mass (%.1f kg)" % b.mass(i))
	var lb: String = "yes" if (b.cflags(i) & SimBuilding.FLAG_LOAD_BEARING) != 0 else "no"
	check(t.contains("load-bearing: %s   interior: %s" % [lb, "yes" if b.is_interior(i) else "no"]), "flags in: " + t)
	check(t.contains("storey: "), "storey derived")
