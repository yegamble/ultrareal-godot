extends RefCounted
## R2 built sites and the country plan must coexist on the same live map.
## The tagged session owns the world and client. No 3D viewer is required.


static func run(tree: SceneTree, world: SimWorld, sites: Array[Dictionary], capture: String) -> bool:
	var view := MapView.new()
	tree.root.add_child(view)
	view.set_anchors_preset(Control.PRESET_TOP_LEFT)
	view.size = Vector2(BenchUtil.RENDER_SIZE)
	var feed := SimMapFeed.new()
	tree.root.add_child(feed)
	feed.setup(world, view)
	view.set_player(Vector2(world.spawn_world[0], world.spawn_world[2]), 0.0)
	var start: int = Time.get_ticks_msec()
	var ok: bool = await feed.request_overview(120000)
	var elapsed: int = Time.get_ticks_msec() - start
	if not ok:
		_fail("whole-world overview failed")
	elif not _check_roads(world, sites, view, feed.overview) or not _check_geography(view, feed.overview, str(world.config.seed)):
		ok = false
	else:
		var plan: Dictionary = feed.overview.geography
		var size: Vector2i = world.grass._paving.size
		print("REGION map seed=%s transport=%s sites=%d places=%d countries=%d provinces=%d polylines=%d paving=%dx%d overview_ms=%d" % [
			world.config.seed, world.client.transport_name, sites.size(), plan.places.size(), plan.countries.size(),
			plan.provinces.size(), view.roads.size(), size.x, size.y, elapsed])
		ok = await _toggle(tree, view, capture)
	feed.queue_free()
	view.queue_free()
	await tree.process_frame
	# Windowed setup may still be baking vegetation in temporary subviewports.
	# Let the world release them before disposal, even on a failed check.
	var deadline: int = Time.get_ticks_msec() + 120000
	while not world._species_ready:
		if Time.get_ticks_msec() >= deadline:
			return _fail("vegetation bake did not finish, window may be occluded")
		await tree.process_frame
	return ok


static func _check_roads(world: SimWorld, sites: Array[Dictionary], view: MapView, overview: Dictionary) -> bool:
	if sites.size() != 3 or view.markers.size() != 3 or overview.buildings.size() < 3:
		return _fail("missing built sites or homes")
	for i: int in sites.size():
		var marker: Dictionary = view.markers[i]
		var pos: Array = sites[i].center_xz_m
		if not marker.get("built", false) or marker.name != sites[i].name or marker.pos != Vector2(pos[0], pos[1]):
			return _fail("built site marker mismatch at " + str(i))
	var ground: ShaderMaterial = world.region_ground
	var paving := world.grass._paving
	if ground == null or ground != world.terrain.material or paving == null:
		return _fail("missing regional terrain or grass paving")
	var texture := ground.get_shader_parameter("region_paving") as Texture2D
	var uv: Vector4 = ground.get_shader_parameter("region_paving_uv")
	if texture == null or texture.get_size() != Vector2(paving.size) or paving.pixels.size() != 2 * paving.size.x * paving.size.y:
		return _fail("terrain and grass use different paving dimensions")
	var start: Vector2 = paving.start - Vector2(0.5, 0.5)
	if not uv.is_equal_approx(Vector4(start.x, start.y, 1.0 / paving.size.x, 1.0 / paving.size.y)):
		return _fail("paving texture alignment differs from grass exclusion")
	if view.roads.is_empty() or view.roads.size() != overview.roads.size() or view.road_widths.size() != view.roads.size():
		return _fail("missing regional road geometry")
	var offset := Vector2(overview.x0, overview.z0)
	var classes: int = 0
	for i: int in view.roads.size():
		var road: Dictionary = overview.roads[i]
		var line: PackedVector2Array = view.roads[i]
		if line.size() < 2 or line.size() * 2 != road.pts.size() or view.road_widths[i] != road.width_m:
			return _fail("road dimensions differ from overview")
		classes |= 1 << int(road["class"])
		for j: int in line.size():
			var p := offset + Vector2(road.pts[2 * j], road.pts[2 * j + 1])
			if line[j] != p or paving.fits(p.x, p.y, 1.0):
				return _fail("map or grass misses road %d point %d" % [i, j])
	return classes == 3 or _fail("expected both collector and local roads")


static func _check_geography(view: MapView, overview: Dictionary, seed_dec: String) -> bool:
	var plan: Dictionary = overview.get("geography", {})
	var layer: GeographyLayer = view.geography
	if layer == null or layer.size_m != 4096 or layer._samples != 1024 or plan.get("n") != 16:
		return _fail("missing geography or full-resolution water mask")
	if plan.countries.size() < 2 or plan.provinces.size() < plan.countries.size() or plan.places.size() < plan.provinces.size():
		return _fail("expected countries with provincial seats")
	for place: Dictionary in plan.places:
		if layer.province_at(layer.cell_center(place.cell)) != place.province:
			return _fail("wrong province under planned place " + place.name)
	# These are the actual junctions in coast, fields, hills order. The
	# second road crosses the planned border on 7. On 42 all three built
	# sites lie on the same side. Catch offsets between the two grids.
	var owners := PackedStringArray()
	for marker: Dictionary in view.markers:
		var province: int = layer.province_at(marker.pos)
		if province == 0:
			owners.append("unassigned")
		else:
			var country: int = plan.provinces[province - 1].country
			owners.append(plan.countries[country - 1].name)
	print("REGION built site countries ", owners)
	if seed_dec == "7" and owners != PackedStringArray(["Doleria", "Doleria", "Dolland"]):
		return _fail("unexpected territory along the seed 7 road")
	if seed_dec == "42" and owners != PackedStringArray(["Normark", "Normark", "Normark"]):
		return _fail("unexpected territory along the seed 42 road")
	return true


static func _toggle(tree: SceneTree, view: MapView, capture: String) -> bool:
	var button := view.get_node_or_null("Countries") as Button
	if button == null or not button.visible or button.disabled or view.geography_visible:
		return _fail("country toggle not ready on the local map")
	var local_center: Vector2 = view.center
	var local_scale: float = view.meters_per_px
	button.pressed.emit()
	if not view.geography_visible or view.follow_player:
		return _fail("country map did not open")
	view.geography.layout_sites(view)
	for marker: Dictionary in view.markers:
		if not view.geography.built_labels.has(marker.name):
			return _fail("whole map dropped built label " + marker.name)
	if not await _save(tree, capture, "countries"):
		return false
	var anchor: Vector2 = view.world_to_screen(view.markers[1].pos)
	view.zoom(0.45, anchor)
	if view.screen_to_world(anchor).distance_to(view.markers[1].pos) > 0.01:
		return _fail("zoom moved the selected built site")
	if not await _save(tree, capture, "zoom"):
		return false
	button.pressed.emit()
	if view.geography_visible or not view.follow_player or view.center != local_center or view.meters_per_px != local_scale:
		return _fail("local map navigation was not restored")
	return await _save(tree, capture, "local")


static func _save(tree: SceneTree, capture: String, label: String) -> bool:
	await tree.process_frame
	if capture.is_empty():
		return true
	var image: Image = await BenchUtil.capture(tree, 120.0)
	var path: String = capture.path_join(label + ".jpg")
	if image == null or image.get_size() != BenchUtil.RENDER_SIZE or image.save_jpg(path, 0.93) != OK:
		return _fail("could not capture " + path)
	print("REGION saved " + path)
	return true


static func _fail(reason: String) -> bool:
	print("REGION FAIL map: " + reason)
	return false
