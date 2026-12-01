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
