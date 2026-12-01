extends TestCase
## The map shows the active people and the Inspect tool reads a person, on
## the real core with SimWorld.people (PeopleSystem).


func test_ipc_people_on_map_and_inspect() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return
	var w: SimWorld = h.world
	w.people.camera = h.viewer
	check(await h.settle(90000), "streamed")
	# Morning: people leave for work and school (outdoors, visible).
	h.client.env_control({"set_time_of_day_h": 7.9, "time_scale": 1.0})
	var ps: PeopleSystem = w.people
	var any_visible := func() -> bool:
		for id: int in ps.people:
			if (ps.people[id] as Person).visible:
				return true
		return false
	await SimHarness.wait_until(self, func() -> bool: return ps.count() > 3 and any_visible.call(), 15000)
	if not check(ps.count() > 3, "people active near the viewer (%d)" % ps.count()):
		await h.stop()
		return
	# Map: one marker per active person, in world coordinates.
	var view := MapView.new()
	view.size = Vector2(800, 600)
	add(view)
	var feed := SimMapFeed.new()
	add(feed)
	feed.setup(w, view)
	feed.update_markers()
	check_eq(view.people_pos.size(), ps.count(), "a map marker per active person")
	var pp := PackedVector3Array()
	var ph := PackedFloat32Array()
	ps.marker_positions(pp, ph)
	if pp.size() > 0 and view.people_pos.size() == pp.size():
		var wp: PackedFloat64Array = w.local_to_world(pp[0])
		check(view.people_pos[0].distance_to(Vector2(wp[0], wp[2])) < 0.01, "marker at the person's world XZ")
		check_near(view.people_heading[0], ph[0], 1e-5, "marker heading")
	# Inspect: aim at a visible person from 3 m.
	var target: Person = null
	for id: int in ps.people:
		var p: Person = ps.people[id]
		if p.visible:
			target = p
			break
	if check(target != null, "a visible person"):
		var aim: Vector3 = target.pos + Vector3(0, 1.0, 0)
		var from: Vector3 = aim + Vector3(0, 0.3, 3.0)
		var to: Vector3 = from + (aim - from).normalized() * 6.0
		var info: Dictionary = SimInteraction.new(w).describe({}, from, to)
		check_eq(str(info.get("kind", "")), "person", "Inspect reads a person")
		var pid: int = ps.pick(from, to)
		var d: Dictionary = ps.describe(pid)
		check_eq(str(info.get("title", "")), str(d.get("name", "Person")) if str(d.get("name", "")) != "" else "Person", "readout title is the person's name")
		var t: String = InspectFormat.text(info)
		check(t.contains("%d years" % int(d.get("age", 0))) and t.contains(str(d.get("occupation", "")).replace("_", " ")), "age and occupation: " + t)
		check(t.contains("home: "), "home building: " + t)
		check(t.contains("outdoors") or t.contains("indoors"), "where: " + t)
		print("    inspect: " + t.replace("\n", " | "))
	await h.stop()
