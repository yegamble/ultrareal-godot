extends TestCase
## A real appointment in the default suburb, including the handoff between
## a moving vehicle and an individual pedestrian. Test against both bridges.


func test_ipc_clinic_arrival() -> void:
	await _arrival("ipc")


func test_native_clinic_arrival() -> void:
	var settings := tree.root.get_node("Settings")
	var previous: bool = settings.get_b("ssao")
	settings.values["ssao"] = false
	await _arrival("native")
	settings.values["ssao"] = previous


func test_contact_falloff() -> void:
	var image := VehicleTraffic._contact_map()
	check(image.has_mipmaps(), "filter at distance")
	for y: int in [36, 91]:
		for x: int in [14, 49]:
			check(image.get_pixel(x, y).a > 0.90, "tyre contact")
			check(image.get_pixel(x, y).a > image.get_pixel(x, 63).a, "stronger under tyres")
	check_near(image.get_pixel(0, 63).a, 0.0, 0.01, "soft side boundary")
	check_near(image.get_pixel(31, 127).a, 0.0, 0.01, "soft end boundary")


func _arrival(transport: String) -> void:
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7"), 144.0):
		await h.stop()
		return
	var w: SimWorld = h.world
	var traffic: VehicleTraffic = w.traffic
	h.viewer.position = w.world_to_local(-158.0, 13.0, -268.0)
	# Day 120. The first patient arrives at the driver door at 09:44:45.
	h.client.env_control({"set_day_of_year": 120.0, "set_time_of_day_h": 35076.0 / 3600.0, "time_scale": 0.0, "weather": "clear"})
	if not check(await h.settle(), "clinic loaded"):
		await h.stop()
		return
	var car: VehicleTraffic.Car
	for c: VehicleTraffic.Car in traffic.cars.values():
		if c.purpose == 10 and c.phase == 1:
			car = c
			break
	if not check(car != null, "patient approaching, %d cars at %.2f" % [traffic.cars.size(), traffic._calendar]):
		await h.stop()
		return
	var driver: int = car.driver
	var destination: int = car.building
	check(not w.people.people.has(driver), "driver is not walking simultaneously")
	check(car.slot >= 0 and car.body.is_valid(), "real collision body on visible vehicle")
	var initial: Vector3 = car.pose.origin
	var contact: Decal = car.contact
	if transport == "native" and check(contact != null, "contact active without SSAO"):
		check_vec_near(contact.position, initial, 0.005, "contact under approaching car")
		check(contact.distance_fade_enabled, "limit projection distance")
	h.client.env_control({"time_scale": 1.5})
	var parked: bool = false
	var walked: bool = false
	var inside: bool = false
	var opened: int = -1
	var clinic: SimBuilding = w.buildings.get_building(destination)
	var leaves := PackedInt32Array()
	for i: int in clinic.count():
		if clinic.kind(i) == SimBuilding.KIND_DOOR and not clinic.is_interior(i):
			leaves.append(i)
	var deadline: int = Time.get_ticks_msec() + 35000
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if car.phase != 2:
			continue
		parked = true
		var person: Person = w.people.person(driver)
		if person == null:
			continue
		if not person.indoors and person.pos.distance_to(car.pose.origin) < 3.0:
			walked = true
		for i: int in leaves:
			if w.buildings.is_door_open(destination, i):
				opened = i
		if int(person.place.get("building", 0)) == destination and person.indoors:
			inside = true
			if person.activity != HumanPose.ACT_WALK:
				break
	check(parked and initial.distance_to(car.pose.origin) > 2.0, "approach and park")
	check(walked, "same person exits at driver door")
	check(opened >= 0, "entrance swings clear for the arriving patient")
	check(inside, "person reaches appointment inside building")
	check_eq(w.buildings.building_role(destination), "clinic", "real clinic")
	check_near(car.speed, 0.0, 0.001, "stationary")
	check_near(car.pose.origin.x + w.origin.x, -152.647, 0.1, "parked in assigned driveway")
	check(traffic._groups.size() <= 3, "fleet render budget")
	var parked_at: Vector3 = car.pose.origin
	if contact != null:
		check(contact == car.contact and contact.transform.is_equal_approx(car.pose), "reuse contact as car parks")
	var mesh: MultiMesh = traffic._groups[car.kind]
	check(car.slot >= 0 and car.slot < mesh.visible_instance_count, "occupied parking space has a visible mesh")
	check(mesh.custom_aabb.has_point(parked_at), "parked car inside its render bounds")
	# Dummy rendering discards all instance buffers and returns identity
	# for every slot. The render capture also checks the real GPU buffer.
	if RenderingServer.get_video_adapter_name() != "":
		check_vec_near(mesh.get_instance_transform(car.slot).origin, parked_at, 0.005, "parked mesh matches vehicle position")
	var hit: Dictionary = h.ray(parked_at + Vector3.UP * 2.3, parked_at + Vector3.UP * 0.25)
	check_eq(hit.get("rid", RID()), car.body, "parked collision matches rendering")
	# Skip the three-minute check-in. The clinician's purpose stays work,
	# but both people must use the conversational pose in the other room.
	h.client.env_control({"set_time_of_day_h": 9.86, "time_scale": 6.0})
	var meeting: bool = false
	var clinician_id: int = -1
	deadline = Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline and not meeting:
		await tree.process_frame
		var patient: Person = w.people.person(driver)
		if patient == null or patient.activity != HumanPose.ACT_TALK or not patient.indoors:
			continue
		for staff: Person in w.people.people.values():
			if staff.activity == HumanPose.ACT_TALK and int(staff.place.get("building", 0)) == destination and int(staff.place.get("purpose", 0)) == 3:
				meeting = absf(staff.pos.distance_to(patient.pos) - 1.2) < 0.1
				clinician_id = staff.id
				break
	if not meeting:
		for actor: Person in w.people.people.values():
			if actor.id == driver or int(actor.place.get("building", 0)) == destination:
				print("clinic ", actor.id, " ", actor.activity, " ", actor.place, " ", actor.pos)
	check(not w.buildings.is_door_open(destination, opened) and w.buildings.stat_events_door == 0, "entrance closes without changing the save")
	check(meeting, "clinician and patient meet face to face")
	if meeting:
		# Let the final step and the turn finish at real-time speed.
		h.client.env_control({"time_scale": 1.0})
		await tree.create_timer(1.8).timeout
		var visitor: Person = w.people.person(driver)
		if check(visitor != null and visitor.tier == 2, "near rig at the consultation"):
			var pose: HumanPose = visitor.pose
			var clinician: Person = w.people.person(clinician_id)
			if check(clinician != null and clinician.tier == 2, "clinician has a near rig"):
				check(visitor.rig._attention.w == 1.0 and clinician.rig._attention.w == 1.0, "both faces track the consultation")
				var line: Vector3 = clinician.pos - visitor.pos
				line.y += PeopleSystem._eye_offset(clinician) - PeopleSystem._eye_offset(visitor)
				check_vec_near(pose.look_at_dir, line, 0.025, "patient targets the clinician")
				check_vec_near(clinician.pose.look_at_dir, -line, 0.025, "clinician targets the patient")
			for foot: HumanPose.Foot in pose.feet:
				check(foot.planted, "both feet settle during conversation")
				check_near(foot.ankle.y - pose.ankle_h, pose.floor_y, 0.012, "patient standing on clinic floor")
	check_vec_near(car.pose.origin, parked_at, 0.005, "car stays parked during appointment")
	w.set_origin_world(w.origin.x + 64.0, w.origin.z)
	check_vec_near(car.pose.origin, parked_at - Vector3.RIGHT * 64.0, 0.005, "origin shift")
	check(mesh.custom_aabb.has_point(car.pose.origin), "render bounds follow origin")
	if transport == "native" and contact != null:
		check(contact.transform.is_equal_approx(car.pose), "contact follows origin shift")
		var settings := tree.root.get_node("Settings")
		settings.values["ssao"] = true
		settings.changed.emit()
		await frames(3)
		check(car.contact == null and not is_instance_valid(contact), "no duplicate occlusion after preset switch")
	await h.stop()


func test_traffic_terrain_changes() -> void:
	var w := SimWorld.new()
	w.terrain = TerrainRenderer.new()
	w.origin = Vector3(128, 0, -64)
	var traffic := VehicleTraffic.new()
	traffic.world = w
	var car := VehicleTraffic.Car.new()
	car.target = Vector3(-0.2, 0, 63.8)
	traffic.cars[1] = car
	traffic._refresh()
	check_eq(car.slot, -1, "car waits for unloaded terrain")
	traffic.terrain_changed(Vector2i(3, 0))
	check(not traffic._dirty, "unrelated terrain leaves fleet alone")
	traffic.terrain_changed(Vector2i(1, -1))
	check(traffic._dirty, "reload restores hidden car")
	traffic._refresh()
	traffic.terrain_changed(Vector2i(2, 0))
	check(traffic._dirty, "diagonal neighbour may support a tyre")
	traffic.cars.clear()
	traffic._refresh()
	traffic.terrain_changed(Vector2i(1, -1))
	check(not traffic._dirty, "removed cars leave no stale chunk subscriptions")
	traffic.free()
	w.terrain.free()
	w.free()
