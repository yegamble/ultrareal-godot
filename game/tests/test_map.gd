extends TestCase
## The map shows what was streamed: terrain aux surface kinds (roads,
## sidewalks), building footprints and the player marker in world
## coordinates; tiles are built off the main thread.


## A synthetic chunk: flat, natural ground, one road row, one sidewalk row,
## water in a corner, and a 45° rotated footprint.
func test_rasterize_surface_kinds_and_footprints() -> void:
	var t := TerrainChunkData.new()
	t.allocate(65)
	for i: int in 65 * 65:
		t.normals[i * 3 + 1] = 127
		t.splat[i * 4] = 255
		t.heights[i] = 10.0
	for x: int in 65:
		t.aux[10 * 65 + x] = TerrainChunkData.AUX_ROAD
		t.aux[11 * 65 + x] = TerrainChunkData.AUX_SIDEWALK | TerrainChunkData.AUX_WET_BIT
		t.heights[60 * 65 + x] = 2.0
	var a: float = PI / 4.0
	var rects := PackedFloat32Array([40.0, 30.0, 5.0, 3.0, cos(a), sin(a)])
	var px: PackedByteArray = SimMapFeed.rasterize(65, t.heights, t.normals, t.splat, t.aux, 5.0, rects)
	var img: Image = Image.create_from_data(64, 64, false, Image.FORMAT_RGB8, px)
	check_eq(img.get_pixel(20, 10).to_rgba32(), SimMapFeed.ROAD.to_rgba32(), "asphalt sample -> road colour")
	check_eq(img.get_pixel(3, 11).to_rgba32(), SimMapFeed.SIDEWALK.to_rgba32(), "sidewalk (wet bit ignored)")
	check_eq(img.get_pixel(5, 60).to_rgba32(), SimMapFeed.WATER.to_rgba32(), "below the water level -> water")
	check_eq(img.get_pixel(40, 30).to_rgba32(), SimMapFeed.BUILDING.to_rgba32(), "footprint centre")
	# Rotated box: local +X axis maps to world (cos a, -sin a).
	check_eq(img.get_pixel(40 + 3, 30 - 3).to_rgba32(), SimMapFeed.BUILDING.to_rgba32(), "inside along the rotated long axis")
	check(img.get_pixel(40 + 4, 30 + 4).to_rgba32() != SimMapFeed.BUILDING.to_rgba32(), "outside across the short axis")
	var g: Color = img.get_pixel(30, 40)
	check(g.g > g.r and g.g > g.b, "natural grass is green (%s)" % str(g))


class SlowOverviewClient extends SimClient:
	# Expire the initial wait immediately. Real dispatch and retrieval
	# handle the delayed frame, without a three-minute sleep in CI.
	func wait_reply(req: int, timeout_ms: int = 10000) -> Dictionary:
		if timeout_ms > 0:
			return {}
		return await super.wait_reply(req, 0)


func test_crossing_consumes_late_overview_once() -> void:
	var client := SlowOverviewClient.new()
	add(client)
	client.state = SimClient.State.READY
	var world := SimWorld.new()
	world.client = client
	world.config = {"preset": "highland_crossing", "size_m": 8192.0}
	var view := MapView.new()
	view.visible = false
	add(view)
	var feed := SimMapFeed.new()
	add(feed)
	feed.setup(world, view)
	check(not await feed.request_overview(1), "explicit deadline respected")
	check_eq(feed._late_req, 0, "no callback after an explicit deadline")
	check(not await feed.request_overview(), "background call returns on time")
	var req: int = feed._late_req
	check(req > 0, "keep the original request ID")
	client._dispatch({"type": SimProto.OVERVIEW, "req": req + 1, "ok": false})
	check_eq(feed._late_req, req, "ignore unrelated replies")
	var zoom: float = 1.25
	view.meters_per_px = zoom
	client._dispatch({"type": SimProto.OVERVIEW, "req": req, "ok": true, "n": 2,
		"cell_m": 8192.0, "x0": -4096.0, "z0": -4096.0, "flags": PackedByteArray([0, 0, 0, 0]),
		"heights": PackedFloat32Array([0, 1, 2, 3]), "roads": [], "buildings": []})
	var start: int = Time.get_ticks_msec()
	while feed.overview_image == null and Time.get_ticks_msec() - start < 15000:
		await tree.process_frame
	check(feed.overview_image != null, "late reply installs the map")
	check_eq(view.meters_per_px, zoom, "late map preserves user zoom")
	check_eq(feed._late_req, 0, "stop listening for the request")
	check(not client._replies.has(req), "large reply removed from client queue")
	feed.world = null
	world.free()


func test_crossing_route_uses_overview_collector_only() -> void:
	var cfg: Dictionary = {"preset": "highland_crossing", "size_m": 8192.0}
	check_eq(SimMapFeed.overview_timeout_ms(cfg), 180000, "large overview has the full cold-start budget")
	check_eq(SimMapFeed.overview_timeout_ms({"preset": "suburb"}), 60000, "ordinary overview keeps its budget")
	var street: Dictionary = {"class": 1, "pts": PackedFloat32Array([2000, 4100, 2000, 4190])}
	var data: Dictionary = {"x0": -4096.0, "z0": -4096.0, "roads": [street]}
	check(SimMapFeed.crossing_route(cfg, data).is_empty(), "no collector means no invented route")
	data["roads"].append({"class": 0, "pts": PackedFloat32Array([1296, 4084, 4096, 4096, 7246, 4104])})
	var expected := PackedVector2Array([Vector2(-2800, -12), Vector2.ZERO, Vector2(3150, 8)])
	check_eq(SimMapFeed.crossing_route(cfg, data), expected, "collector keeps its bends and world origin")
	cfg["size_m"] = 4096.0
	check(SimMapFeed.crossing_route(cfg, data).is_empty(), "resized preset gets no crossing labels")
	cfg["size_m"] = 8192.0
	cfg["preset"] = "custom"
	check(SimMapFeed.crossing_route(cfg, data).is_empty(), "ordinary 8 km world stays unchanged")


func test_crossing_labels_follow_the_map() -> void:
	var view := MapView.new()
	add(view)
	view.set_anchors_preset(Control.PRESET_TOP_LEFT)
	view.size = Vector2(800, 450)
	view.set_player(Vector2(-600, 8), 0.0)
	# Exercise setup without starting the simulation or streaming a world.
	var world := SimWorld.new()
	world.config = {"preset": "highland_crossing", "size_m": 8192.0}
	world.client = SimClient.new()
	world.add_child(world.client)
	var feed := SimMapFeed.new()
	world.add_child(feed)
	feed.setup(world, view)
	world.free()
	check(view.crossing_label_rects().is_empty(), "wait for the collector before labelling")
	view.set_tile(Vector2i.ZERO, ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGB8)))
	view.set_crossing_route(PackedVector2Array([Vector2(-2800, 12), Vector2.ZERO, Vector2(3150, -10)]))
	var labels: Dictionary = view.crossing_label_rects()
	var names: Array = ["West Forest", "Town", "Suburb", "City", "Foothills", "Mountain Pass", "East Desert"]
	check_eq(labels.keys(), names, "the opening zoom shows all seven areas in order")
	var taken: Array[Rect2] = [Rect2(16, 16, 120, 156), Rect2(744, 24, 40, 60), Rect2(384, 209, 32, 32)]
	var last_x: float = 0.0
	for area: String in labels:
		var box: Rect2 = labels[area]
		check(box.get_center().x > last_x, "%s lies east of the previous area" % area)
		last_x = box.get_center().x
		check(Rect2(0, 0, 800, 370).encloses(box), "%s fits above the controls" % area)
		for obstacle: Rect2 in taken:
			check(not obstacle.intersects(box), "%s clears labels, player and controls" % area)
		taken.append(box)
	view.meters_per_px = 1.0
	check_eq(view.crossing_label_rects().keys(), ["Suburb"], "street zoom culls distant labels")
	view.center = Vector2(250, 0)
	check_eq(view.crossing_label_rects().keys(), ["City"], "panning follows the route")
	view.center = Vector2(570, 145)
	check(view.crossing_label_rects().is_empty(), "hide labels between the top edge and the legend")
	view.center = Vector2.ZERO
	view.meters_per_px = 24.0
	check_eq(view.crossing_label_rects().keys(), ["Highland Crossing"], "distant overview has one name")
	view.meters_per_px = 8.0
	view.set_crossing_route(PackedVector2Array([Vector2(-900, 4), Vector2(600, -3)]))
	check_eq(view.crossing_label_rects().keys(), ["Suburb", "City"], "only label the span actually supplied")


func test_crossing_overview_landscape() -> void:
	# A sloping plane with a dry east side. The tiny input deliberately
	# exercises interpolation and all four boundaries of the overview.
	var heights := PackedFloat32Array([10, 90, 50, 130])
	var flags := PackedByteArray([0, 31 << 3, TerrainChunkData.AUX_WET_BIT, (31 << 3) | TerrainChunkData.AUX_ROAD])
	var px: PackedByteArray = SimMapFeed.rasterize_overview(2, 8192.0, heights, flags, PackedFloat32Array())
	var img: Image = Image.create_from_data(2, 2, false, Image.FORMAT_RGB8, px)
	check(img.get_pixel(0, 0).g > img.get_pixel(0, 0).r, "west is meadow")
	check(img.get_pixel(1, 0).r > img.get_pixel(1, 0).g, "dry ground shows sand on the map")
	check_eq(img.get_pixel(1, 1).to_rgba32(), SimMapFeed.ROAD.to_rgba32(), "aridity preserves road flags")
	check_eq(img.get_pixel(0, 1).to_rgba32(), SimMapFeed.WATER.to_rgba32(), "wet bit preserved")
	var built: Dictionary = CrossingLandscape.build(2, heights, flags)
	var arrays: Array = built["arrays"]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var grid_size: int = 257 * 257
	check_eq(vertices.size(), grid_size + 4 * 257, "32 m grid and four horizon strips")
	check_eq(indices.size(), (256 * 256 + 4 * 256) * 6, "two triangles per cell and apron segment")
	check_eq(vertices[0], Vector3(-4096, 10, -4096), "northwest endpoint")
	check_eq(vertices[grid_size - 1], Vector3(4096, 130, 4096), "southeast endpoint")
	check_eq(vertices[-1], Vector3(4864, 6, 4864), "southeast apron slopes below the horizon plane")
	check_eq(colors[-1].r, 1.0, "sand continues past the eastern rim")
	var mid: int = grid_size / 2
	check_eq(vertices[mid], Vector3(0, 70, 0), "bilinear interpolation at world centre")
	check_vec_near(normals[mid], Vector3(-80, 8192, -40).normalized(), 0.0001, "slope normal")
	check_eq(colors[mid].a, 0.0, "a constant slope has open sky")
	check_eq(colors[-1].a, 0.0, "no crease in the outer apron")
	var relief: PackedVector3Array = vertices.duplicate()
	relief[mid].y += 12.0
	check_eq(CrossingLandscape.enclosure(relief, 128, 128), 0.0, "peaks remain exposed")
	relief[mid].y -= 24.0
	check(CrossingLandscape.enclosure(relief, 128, 128) > 0.9, "concave ravine receives less light")
	check_eq(colors[0].r, 0.0, "meadow weight")
	check_eq(colors[grid_size - 1].r, 1.0, "desert weight")
	check_eq(colors[grid_size - 257].g, 1.0, "wet weight")
	check_eq(built["min_height"], 10.0, "fallback plane can sit below the whole mesh")
	check(CrossingLandscape.build(2, heights, PackedByteArray()).is_empty(), "missing overview leaves fallback alone")
	var terrain := TerrainRenderer.new()
	var land := CrossingLandscape.new()
	land.setup(built, terrain)
	terrain.chunk_built.emit(Vector2i(-1, 2))
	check_eq(land._live.get_pixel(63, 66).r, 1.0, "committed terrain suppresses the corresponding far tile")
	terrain.chunk_dropped.emit(Vector2i(-1, 2))
	check_eq(land._live.get_pixel(63, 66).r, 0.0, "dropped terrain reveals its tile again")
	land.free()
	terrain.free()


func test_crossing_wear_follows_bends_and_breaks_at_street_mouths() -> void:
	var route := PackedVector2Array([Vector2(-100, -12), Vector2(0, 8), Vector2(100, 8)])
	var roads: Array = [
		{"class": 0, "width_m": 7.0},
		{"class": 1, "width_m": 6.0, "pts": PackedFloat32Array([142, 50, 142, 108])},
		{"class": 1, "width_m": 6.0, "pts": PackedFloat32Array([110, 50, 142, 50])},
	]
	var strip: PackedByteArray = CrossingLandscape.road_profile(route, roads, Vector2(-100, -100))
	check_eq(strip.size(), 8192 * 8, "one half-float RGBA sample per metre")
	var k: int = 4096 * 8
	check_near(strip.decode_half(k - 50 * 8), -1.9, 0.002, "sloped segment at -49.5 m")
	check_near(strip.decode_half(k - 50 * 8 + 2), 1.0 / sqrt(1.04), 0.001, "normal projects into the lane")
	check_near(strip.decode_half(k + 8), 8.0, 0.001, "flat segment")
	check_eq(strip.decode_half(k + 4), 3.5, "road half-width")
	check_eq(strip.decode_half(k + 42 * 8 + 6), 0.0, "side street joins at its last point")
	check_eq(strip.decode_half(k + 10 * 8 + 6), 1.0, "parallel street has no effect")
	check_eq(strip.decode_half(k + 110 * 8 + 6), 0.0, "no extension past road")
	check(CrossingLandscape.road_profile(route, [], Vector2.ZERO).is_empty(), "no invented width")
	route.reverse()
	check(CrossingLandscape.road_profile(route, roads, Vector2.ZERO).is_empty(), "unsupported bends leave material alone")


func test_crossing_horizon_keeps_east_after_rebase() -> void:
	var world := SimWorld.new()
	world.config = {"preset": "highland_crossing", "size_m": 8192.0}
	world._crossing_ground = MaterialLibrary.terrain_material().duplicate() as ShaderMaterial
	world._build_horizon()
	# The global origin wraps at 4096 m. The horizon needs the full offset
	# before the overview arrives, even after crossing that wrap boundary.
	for offset: float in [-4096.0, 0.0, 3072.0, 4096.0]:
		world.origin = Vector3(offset, 0, -128)
		world._place_horizon()
		check_eq(world._crossing_ground.get_shader_parameter("road_origin"), Vector2(offset, -128), "wear follows both unwrapped axes")
		for mat: ShaderMaterial in [world._horizon_mat, world._horizon_ring_mat]:
			check_eq(mat.get_shader_parameter("crossing_origin"), Vector2(offset, 1), "plane and ring use unwrapped east")
	world.free()


func _streamed(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return
	var view := MapView.new()
	view.size = Vector2(800, 600)
	view.visible = false
	add(view)
	var feed := SimMapFeed.new()
	add(feed)
	feed.setup(h.world, view)
	var worst_frame_ms: float = 0.0
	var t_end: int = Time.get_ticks_msec() + 90000
	var settled: bool = await h.settle(90000)
	check(settled, "streamed")
	# Tiles are built in the background while streaming; finish the rest.
	feed.flush()
	worst_frame_ms = feed.stat_commit_ms_max
	var w: SimWorld = h.world
	var keys: Array = w.terrain.loaded_keys()
	var missing: int = 0
	for k: Vector2i in keys:
		if not feed.has_tile(k):
			missing += 1
	check(keys.size() >= 9 and missing == 0, "a tile per streamed terrain chunk (%d chunks, %d missing)" % [keys.size(), missing])
	check(view.tiles.size() == feed.tile_count(), "map view has every tile")
	# Median, not max: on a loaded machine any frame can be preempted.
	check(feed.median_tile_ms() < 2.0, "tile upload on the main thread stays small (median %.3f ms, max job %.2f ms)" % [feed.median_tile_ms(), worst_frame_ms])
	# Roads: every asphalt sample of a full-detail chunk is a road pixel unless a footprint covers it.
	var road: int = 0
	var road_ok: int = 0
	var road_other: int = 0
	for k: Vector2i in keys:
		var t: TerrainChunkData = w.terrain.get_chunk_data(k.x, k.y)
		if t == null or t.n != 65 or not feed.has_tile(k):
			continue
		var img: Image = feed.tile_image(k)
		for iz: int in 64:
			for ix: int in 64:
				var c: int = img.get_pixel(ix, iz).to_rgba32()
				var is_road_px: bool = c == SimMapFeed.ROAD.to_rgba32()
				if (t.aux[iz * 65 + ix] & 3) == TerrainChunkData.AUX_ROAD:
					road += 1
					if is_road_px or c == SimMapFeed.BUILDING.to_rgba32() or c == SimMapFeed.BUILDING_EDGE.to_rgba32():
						road_ok += 1
				elif is_road_px:
					road_other += 1
	check(road > 200, "the suburb has streamed asphalt (%d samples)" % road)
	check_eq(road_ok, road, "asphalt samples drawn as road")
	check_eq(road_other, 0, "road colour only where the terrain says asphalt")
	# Buildings: the pixel at each building origin is a footprint pixel.
	var nb: int = 0
	var nb_ok: int = 0
	for b: SimBuilding in w.buildings.buildings():
		var k := Vector2i(floori(b.ox / 64.0), floori(b.oz / 64.0))
		if not feed.has_tile(k):
			continue
		nb += 1
		var c: Color = feed.color_at_world(b.ox, b.oz)
		if c.to_rgba32() == SimMapFeed.BUILDING.to_rgba32() or c.to_rgba32() == SimMapFeed.BUILDING_EDGE.to_rgba32():
			nb_ok += 1
	check(nb >= 3, "buildings on the map (%d)" % nb)
	check_eq(nb_ok, nb, "building pixels at building origins")
	print("    %s map: %d tiles, %d asphalt samples, %d building origins, tile upload median %.3f ms, max job %.2f ms" % [transport, feed.tile_count(), road, nb, feed.median_tile_ms(), worst_frame_ms])
	# Player marker: the viewer's world position, centred while following.
	view.visible = true
	h.viewer.rotation.y = 0.7
	feed.update_markers()
	var wp: PackedFloat64Array = w.local_to_world(h.viewer.global_position)
	check(view.player_pos.distance_to(Vector2(wp[0], wp[2])) < 0.01, "player marker at the viewer's world XZ (%s vs %.1f, %.1f)" % [str(view.player_pos), wp[0], wp[2]])
	check_near(view.player_heading, 0.7, 1e-4, "player heading")
	check(view.world_to_screen(view.player_pos).distance_to(view.size * 0.5) < 0.5, "following: player at the view centre")
	var sp: PackedFloat64Array = w.spawn_world
	var sc: Color = feed.color_at_world(sp[0], sp[2])
	check(sc.to_rgba32() == SimMapFeed.SIDEWALK.to_rgba32() or sc.a > 0.0, "spawn (a sidewalk) is mapped")
	check(view.world_size_m == 1000.0, "bounded world shows its bounds (%.0f m)" % view.world_size_m)
	# People: positions from SimWorld.people when the PeopleSystem exists.
	if w.get("people") != null:
		var pp := PackedVector3Array()
		var ph := PackedFloat32Array()
		w.get("people").call("marker_positions", pp, ph)
		check_eq(view.people_pos.size(), pp.size(), "people markers")
	# Overview (GetOverview -> Overview): the base layer for the whole world.
	var got: bool = await feed.request_overview()
	if check(got, "overview received"):
		var ov: Dictionary = feed.overview
		var n: int = int(ov["n"])
		var cell: float = float(ov["cell_m"])
		check(n >= 256 and view.map_texture != null, "overview is the map's base layer (%d x %d, %.2f m cells)" % [n, n, cell])
		check_near(view.map_rect.size.x, n * cell, 0.01, "overview covers the world")
		var img: Image = feed.overview_image
		var flags: PackedByteArray = ov["flags"]
		var heights: PackedFloat32Array = ov["heights"]
		var oroad: int = 0
		var oroad_ok: int = 0
		var diffs := PackedFloat32Array()
		for j: int in n:
			for i: int in n:
				if (flags[j * n + i] & 3) == TerrainChunkData.AUX_ROAD:
					oroad += 1
					var c: int = img.get_pixel(i, j).to_rgba32()
					if c == SimMapFeed.ROAD.to_rgba32() or c == SimMapFeed.BUILDING.to_rgba32():
						oroad_ok += 1
				if i % 5 == 0 and j % 5 == 0:
					var wx: float = float(ov["x0"]) + i * cell
					var wz: float = float(ov["z0"]) + j * cell
					var k := Vector2i(floori(wx / 64.0), floori(wz / 64.0))
					var t: TerrainChunkData = w.terrain.get_chunk_data(k.x, k.y)
					if t != null and t.n == 65:
						diffs.append(absf(t.height_at_local(wx - k.x * 64.0, wz - k.y * 64.0) - heights[j * n + i]))
		check(oroad > 100, "overview has roads (%d samples)" % oroad)
		check_eq(oroad_ok, oroad, "overview road samples drawn as road")
		diffs.sort()
		var hcmp: int = diffs.size()
		# Overview samples fall between TERRAIN samples: compare with the
		# bilinear surface (kerbs make single points differ by up to ~0.2 m).
		check(hcmp > 100 and diffs[hcmp / 2] < 0.02 and diffs[int(hcmp * 0.95)] < 0.25, "overview heights match streamed LOD 0 terrain (%d points, median %.3f m, p95 %.3f m)" % [hcmp, diffs[hcmp / 2] if hcmp > 0 else -1.0, diffs[int(hcmp * 0.95)] if hcmp > 0 else -1.0])
		var ids: Dictionary = {}
		for b: Dictionary in ov["buildings"]:
			ids[int(b["id"])] = b
		var missing_b: int = 0
		var obld_ok: int = 0
		for b: SimBuilding in w.buildings.buildings():
			if not ids.has(b.id):
				missing_b += 1
				continue
			var ob: Dictionary = ids[b.id]
			var pos: Vector2 = ob["pos"]
			check(absf(float(ov["x0"]) + pos.x - b.ox) < 0.05 and absf(float(ov["z0"]) + pos.y - b.oz) < 0.05, "overview footprint centre = building origin (%d)" % b.id)
			var pi: int = roundi(pos.x / cell)
			var pj: int = roundi(pos.y / cell)
			if img.get_pixel(clampi(pi, 0, n - 1), clampi(pj, 0, n - 1)).to_rgba32() == SimMapFeed.BUILDING.to_rgba32():
				obld_ok += 1
		check_eq(missing_b, 0, "every streamed building is in the overview")
		check_eq(obld_ok, w.buildings.buildings().size(), "overview building pixels at building origins")
		print("    %s overview: %d x %d, %.2f m cells, %d road samples, %d buildings, %d heights compared" % [transport, n, n, cell, oroad, (ov["buildings"] as Array).size(), hcmp])
	# Zoom keeps the point under the cursor; pan moves the centre.
	var before: Vector2 = view.screen_to_world(Vector2(100, 100))
	view.zoom(0.5, Vector2(100, 100))
	check(view.screen_to_world(Vector2(100, 100)).distance_to(before) < 0.01, "zoom about the cursor")
	await h.stop()
	if Time.get_ticks_msec() > t_end:
		print("    map test exceeded its time budget")


func test_ipc_map_from_streamed_world() -> void:
	await _streamed("ipc")


func test_native_map_from_streamed_world() -> void:
	await _streamed("native")


func test_regional_road_overlay_uses_overview_origin_once() -> void:
	var view := MapView.new()
	add(view)
	var overview: Dictionary = {"x0": -2048.0, "z0": -2048.0, "roads": [
		{"width_m": 7.0, "pts": PackedFloat32Array([2240, 3648, 1600, 2880])},
		{"width_m": 6.0, "pts": PackedFloat32Array([1600, 2880, 1536, 2847.5])}]}
	for i: int in 2:
		SimMapFeed._set_region_roads(view, overview)
		check_eq(view.roads.size(), 2, "refresh replaces polylines")
		check_eq(view.roads[0][0], Vector2(192, 1600), "first junction")
		check_eq(view.roads[1][0], Vector2(-448, 832), "negative world X")
		check_eq(view.roads[0][1], view.roads[1][0], "local road meets collector")
		check_eq(view.road_widths, PackedFloat32Array([7, 6]), "actual carriageway widths")


# Reconstruct the texture's linear lookup at the exact world position used
# by the terrain shader. The same UV must work across chunks and after
# rebasing, regardless of the spacing of their terrain vertices.
func _road_distances(img: Image, uv: Vector4, point: Vector2, origin: Vector2) -> Vector2:
	var periodic := Vector2(fposmod(origin.x, 4096.0), fposmod(origin.y, 4096.0))
	var pos: Vector2 = point - origin + periodic
	var q := (pos - periodic + origin - Vector2(uv.x, uv.y)) * Vector2(uv.z, uv.w)
	q = q * Vector2(img.get_size()) - Vector2(0.5, 0.5)
	var ix: int = floori(q.x)
	var iz: int = floori(q.y)
	var top: Color = img.get_pixel(ix, iz).lerp(img.get_pixel(ix + 1, iz), q.x - ix)
	var bottom: Color = img.get_pixel(ix, iz + 1).lerp(img.get_pixel(ix + 1, iz + 1), q.x - ix)
	var value: Color = top.lerp(bottom, q.y - iz)
	return Vector2(value.r, value.g) * (255.0 / 25.0)


# The shared edge of chunks (0,0) and (1,0), at Z=56 m.
func _border_point(chunk_x: int, lod: int) -> Vector2:
	var data: TerrainChunkData = LocalHeightfield.new(3).generate(chunk_x, 0, lod)
	var arrays: Array = TerrainMeshBuilder.build_arrays(data).arrays
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var row: int = roundi(56.0 / data.cell_size())
	var col: int = data.n - 1 if chunk_x == 0 else 0
	var q: Vector3 = vertices[row * data.n + col]
	return Vector2(data.cx * TerrainChunkData.CHUNK_SIZE_M + q.x, q.z)


func test_regional_paving_diagonal_junction_and_rebase() -> void:
	# A collector spanning the negative and positive world quadrants.
	# A local joins at right angles precisely at a four-chunk seam.
	var roads: Array = [
		{"class": 0, "width_m": 7.0, "pts": PackedFloat32Array([1936, 1936, 2048, 2048, 2160, 2160])},
		{"class": 1, "width_m": 6.0, "bulb_r": 9.0, "pts": PackedFloat32Array([2048, 2048, 2100, 1996])}]
	var atlas := SimMapFeed.paving_atlas(roads)
	var size: Vector2i = atlas.size
	var img := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RG8, atlas.pixels)
	var legacy: ShaderMaterial = MaterialLibrary.terrain_material()
	var mat := legacy.duplicate() as ShaderMaterial
	SimMapFeed._apply_paving(mat, atlas, Vector2(-2048, -2048))
	check(legacy.get_shader_parameter("region_paving") == null, "legacy shader material remains shared and unmodified")
	var uv: Vector4 = mat.get_shader_parameter("region_paving_uv")
	var normal := Vector2(1.0, -1.0).normalized()
	var tangent := Vector2(1.0, 1.0).normalized()
	var w := SimWorld.new()
	add(w)
	w.region_ground = mat
	w.terrain.material = mat
	w.grass.set_region_paving(atlas, Vector2(-2048, -2048))
	var mask := w.grass._paving
	var along_local := normal * 24.0
	for distance: float in [2.5, 3.2, 4.5, 5.7]:
		var q := along_local + tangent * distance
		check(not mask.fits(q.x, q.y, 0.35), "local road and sidewalk exclude card at %s" % q)
	var lawn := along_local + tangent * 3.5
	check(mask.fits(lawn.x, lawn.y, 0.35), "short turf fits local verge")
	check(not mask.fits(61.0, -52.0, 0.35), "turning circle excludes turf")
	check(mask.fits(1500.0, -1700.0, 1.3), "no exclusion outside the cropped atlas")
	for shift: Vector2 in [Vector2(-128, 64), Vector2(0, -64)]:
		w.set_origin_world(shift.x, shift.y)
		var origin: Vector2 = mat.get_shader_parameter("region_origin")
		check_eq(origin, shift, "atlas follows the unwrapped world origin")
		var junction := _road_distances(img, uv, Vector2.ZERO, origin)
		check(junction.length() < 0.01, "collector and local share the T")
		# Both asphalt edges and both borders of each sidewalk, swept
		# across the terrain triangles at sub-cell spacing.
		for i: int in range(-16, 17):
			var along: float = i * 0.125
			for d: float in [3.5, 5.0, 6.8]:
				var p := tangent * along - normal * d
				check_near(_road_distances(img, uv, p, origin).x, d, 0.022, "continuous collector edge")
			for d: float in [3.0, 4.0, 5.5]:
				var p := normal * (16.0 + along) + tangent * d
				check_near(_road_distances(img, uv, p, origin).y, d, 0.022, "continuous local edge")
		var bulb := Vector2(52, -52)
		for d: float in [9.0, 10.0, 11.5]:
			var p := bulb + Vector2.RIGHT * d
			check_near(_road_distances(img, uv, p, origin).y, d - 6.0, 0.022, "bulb asphalt, verge and walk")
		var west := _border_point(0, 0)
		check_eq(west, Vector2(64, 56), "west chunk reaches seam")
		for lod: int in range(1, 4):
			var east := _border_point(1, lod)
			var distal := _road_distances(img, uv, east, origin)
			check_eq(distal, _road_distances(img, uv, west, origin), "mixed LOD border")
			check_near(distal.x, sqrt(32.0), 0.021, "diagonal crosses chunk edge")
			check_near(distal.y, 10.2, 0.001, "no local road coverage outside its strip")


func test_regional_paving_bounds() -> void:
	check(SimMapFeed.paving_atlas([]).is_empty(), "empty roads")
	var road := {"class": 0, "width_m": 7.0, "pts": PackedFloat32Array([4096, 0, 4096, 16])}
	var edge := SimMapFeed.paving_atlas([road])
	check_eq(edge.left, Vector2i(4086, 0), "crop starts inside the world")
	check_eq(edge.size, Vector2i(11, 27), "includes boundary samples and clips padding")
	road.pts = PackedFloat32Array([4096, 0, 4097, 16])
	check(SimMapFeed.paving_atlas([road]).is_empty(), "no out-of-world texture allocations")
	road.pts = PackedFloat32Array([0, NAN, 12, 16])
	check(SimMapFeed.paving_atlas([road]).is_empty(), "reject invalid coordinates")


func test_regional_paving_overview_worker() -> void:
	var pts := PackedFloat32Array()
	for i: int in 2000:
		pts.append(48.0 + 2.0 * i)
		pts.append(512.0 + i)
	var roads: Array = [{"class": 0, "width_m": 7.0, "pts": pts}]
	var out: Array = [null, {}, PackedByteArray(), {}]
	var data := {"n": 2, "cell_m": 4096.0, "heights": PackedFloat32Array([0, 0, 0, 0]), "flags": PackedByteArray([0, 0, 0, 0])}
	var start: int = Time.get_ticks_usec()
	var job: int = ThreadGuard.task(SimMapFeed._overview_job.bind(out, data, PackedFloat32Array(), false,
			PackedVector2Array(), roads), "test regional overview")
	while not WorkerThreadPool.is_task_completed(job):
		await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(job)
	var elapsed: int = Time.get_ticks_usec() - start
	var atlas: Dictionary = out[3]
	check(not atlas.is_empty(), "worker built the paving atlas")
	check_eq(atlas.size, Vector2i(4019, 2020), "full span uses a cropped atlas")
	var nbytes: int = atlas.pixels.size()
	check_eq(nbytes, 4019 * 2020 * 2, "bounded two-channel atlas")
	var mat := MaterialLibrary.terrain_material().duplicate() as ShaderMaterial
	start = Time.get_ticks_usec()
	SimMapFeed._apply_paving(mat, atlas, Vector2(-2048, -2048))
	var commit: int = Time.get_ticks_usec() - start
	print("    regional overview 2000 points: worker wait %.3f ms, texture setup %.3f ms, %d bytes" % [elapsed / 1000.0, commit / 1000.0, nbytes])


func test_overview_layers_are_independent() -> void:
	var collector := {"class": 0, "width_m": 7.0, "pts": PackedFloat32Array([0, 1, 2, 1])}
	var heights := PackedFloat32Array([0, 0, 0, 0])
	var flags := PackedByteArray([4, 0, 0, 0])
	var data := {"n": 2, "cell_m": 2.0, "heights": heights, "flags": flags}
	var expected: PackedByteArray = SimMapFeed.rasterize_overview(2, 2.0, heights, flags, PackedFloat32Array())
	for paving: bool in [false, true]:
		for countries: bool in [false, true]:
			var out: Array = [null, {}, PackedByteArray(), {}]
			if countries:
				out[2].resize(8)
			SimMapFeed._overview_job(out, data, PackedFloat32Array(), false, PackedVector2Array(), [collector] if paving else [])
			check_eq(out[0], expected, "optional layers preserve the terrain map")
			check_eq(not (out[3] as Dictionary).is_empty(), paving, "only trial roads need paving")
			check_eq((out[2] as PackedByteArray).size(), 8 if countries else 0, "only country maps need a water mask")


func test_regional_grass_clears_diagonal_paving_after_rebase() -> void:
	# Deliberately use a coarsely sampled lawn across the whole chunk.
	# This fails if pavement exclusion only looks at the nearest AUX.
	var data := TerrainChunkData.new()
	data.allocate(9)
	data.lod = 3
	data.aux.fill(TerrainChunkData.AUX_LAWN)
	var terrain := TerrainRenderer.new()
	add(terrain)
	terrain.submit_chunk(data)
	terrain.flush()
	var grass := GrassField.new()
	grass.terrain = terrain
	add(grass)
	grass.set_process(false)
	var key := Vector2i(1, 1)
	var camera := Vector3(24, 2, 24)
	var before := grass._make_job(key, camera)
	GrassField.scatter(before)
	grass._commit_tile(before)
	check(before.count > 0 and grass.tile_count() == 1, "lawn tile committed before overview")
	# The next tile's old job may still be running at atlas arrival.
	var queued := Vector2i(2, 2)
	grass._queue.append(queued)
	grass._start_jobs(camera)
	var roads: Array = [{"class": 0, "width_m": 7.0, "pts": PackedFloat32Array([2016, 2016, 2144, 2144])}]
	grass.set_region_paving(SimMapFeed.paving_atlas(roads), Vector2(-2048, -2048))
	check_eq(grass.tile_count(), 0, "already visible tiles invalidated")
	grass._queue.append(queued)
	grass._start_jobs(camera)
	for i: int in 200:
		grass._collect(10.0)
		grass._start_jobs(camera)
		if grass.pending_count() == 0:
			break
		await frames(1)
	check(grass._tiles.has(queued) and grass.stat_built == 2, "stale job discarded and tile replaced once")
	var first := PackedVector2Array()
	for shift: Vector3 in [Vector3.ZERO, Vector3(-64, 0, 128)]:
		terrain.set_origin(shift)
		grass.clear()
		var local_key := key - Vector2i(roundi(shift.x / GrassField.TILE), roundi(shift.z / GrassField.TILE))
		var j := grass._make_job(local_key, camera - shift)
		var job: int = ThreadGuard.task(GrassField.scatter.bind(j), "regional grass")
		while not WorkerThreadPool.is_task_completed(job):
			await frames(1)
		WorkerThreadPool.wait_for_task_completion(job)
		var points := PackedVector2Array()
		var verge: int = 0
		var outside: int = 0
		for i: int in range(0, j.buf.size(), 16):
			var world := Vector2(j.buf[i + 3] + shift.x, j.buf[i + 11] + shift.z)
			points.append(world)
			var half: float = GroundAssets.card_m().x * 0.5 * j.buf[i + 14] * GroundCover.FAR_GROWTH
			var d: float = absf(world.x - world.y) / sqrt(2.0)
			check(d - half > 3.5 and (d + half < 5.0 or d - half > 6.8), "card clear of collector and sidewalk at %s" % world)
			if d < 5.0:
				verge += 1
			else:
				outside += 1
		check(verge > 0 and outside > 0 and j.count < before.count, "mown verge and roadside cover survive")
		if shift == Vector3.ZERO:
			first = points
		else:
			check_eq(points.size(), first.size(), "same number of cards after rebase")
			for i: int in mini(points.size(), first.size()):
				check(points[i].distance_to(first[i]) < 0.0001, "stable card location on rebase")
