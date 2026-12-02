extends TestCase
## Ground cover and forest floor: the scanned ground assets (manifest,
## licences, mips), the canopy raster (deterministic per seed / plant list),
## what grows where (lawn vs meadow vs forest), density bands and seasons.


func _tree_table() -> Dictionary:
	# id -> [crown radius, height, conifer]
	return {1: PackedFloat32Array([5.0, 22.0, 0.0]), 2: PackedFloat32Array([3.5, 30.0, 1.0]), 3: PackedFloat32Array([0.3, 0.5, 0.0])}


func _plants(n: int, seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var sp := PackedInt32Array()
	var st := PackedByteArray()
	var pos := PackedVector3Array()
	var sc := PackedFloat32Array()
	for i: int in n:
		sp.append(1 + rng.randi() % 3)
		st.append(0)
		pos.append(Vector3(rng.randf() * 64.0, 0.0, rng.randf() * 64.0))
		sc.append(rng.randf_range(0.8, 1.2))
	return {"species": sp, "state": st, "positions": pos, "scale": sc, "yaw": PackedFloat32Array()}


func test_ground_assets_manifest_and_licences() -> void:
	var doc: Dictionary = GroundAssets.doc()
	check(not doc.is_empty(), "ground.json loads")
	var lic: String = FileAccess.get_file_as_string("res://assets/LICENSES.md")
	var files: PackedStringArray = GroundAssets.files()
	check_eq(files.size(), 7, "cover albedo green + dry; turf albedo; 2 litters x albedo + normal")
	for f: String in files:
		var tex: Texture2D = GroundAssets.texture(f)
		check(tex != null, "%s loads" % f)
		if tex != null:
			var img: Image = tex.get_image()
			check(img.has_mipmaps(), "%s has mipmaps" % f)
			check_eq(img.get_width(), 1024, "%s is 1024 px" % f)
		var line: String = ""
		for l: String in lic.split("\n"):
			if l.contains("`" + f + "`"):
				line = l
		check(line != "" and line.contains("CC0") and line.contains("https://"), "%s listed in LICENSES.md with a CC0 source URL" % f)
	var c: Dictionary = GroundAssets.cover()
	check_eq((c["cells"] as Array).size(), GroundAssets.CELLS, "8 atlas cells")
	check_eq((c["outline_uv"] as Array).size(), 6, "hexagonal card outline")
	for cell: Variant in c["cells"]:
		check(float(cell["coverage"]) > 0.02, "cell %s has content" % cell["name"])
		check(float(cell["height_m"]) > 0.1 and float(cell["height_m"]) <= GroundAssets.card_m().y, "cell %s fits the card" % cell["name"])
	var total: int = 0
	for f: String in DirAccess.get_files_at("res://assets/ground"):
		total += FileAccess.get_file_as_bytes("res://assets/ground/" + f).size()
	check(total < 15 * 1024 * 1024, "ground assets under 15 MB (%.1f MB)" % (total / 1048576.0))


func test_card_mesh_is_tight_and_leans_up() -> void:
	var a: Array = GroundCover.card_arrays()
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	check_eq(idx.size() / 3, 8, "two hexagon cards, 8 triangles")
	for n: Vector3 in a[Mesh.ARRAY_NORMAL]:
		check(n.y > 0.95, "card normals lean up (%.2f)" % n.y)
	# The hexagon covers less than the full cell rectangle.
	var o: Array = GroundAssets.cover()["outline_uv"]
	var area: float = 0.0
	for i: int in o.size():
		var p: Array = o[i]
		var q: Array = o[(i + 1) % o.size()]
		area += float(p[0]) * float(q[1]) - float(q[0]) * float(p[1])
	check(absf(area) * 0.5 < 0.85, "outline is %.2f of the cell" % (absf(area) * 0.5))


func test_canopy_raster_deterministic() -> void:
	var p: Dictionary = _plants(400, 7)
	var a: PackedByteArray = CanopyMap.rasterize(p["species"], p["state"], p["positions"], p["scale"], _tree_table())
	var b: PackedByteArray = CanopyMap.rasterize(p["species"], p["state"], p["positions"], p["scale"], _tree_table())
	check_eq(a.size(), CanopyMap.RES * CanopyMap.RES * CanopyMap.CH, "RES x RES x (cover, conifer, stand)")
	check_eq(a, b, "same plants, same raster")
	check_eq(hash(a), hash(CanopyMap.rasterize(p["species"], p["state"], p["positions"], p["scale"], _tree_table())), "stable hash")
	var dense: float = 0.0
	for k: int in CanopyMap.RES * CanopyMap.RES:
		dense += a[k * CanopyMap.CH] / 255.0
	check(dense / (CanopyMap.RES * CanopyMap.RES) > 0.8, "400 trees on a chunk close the canopy (%.2f)" % (dense / 256.0))
	check(CanopyMap.cover_at(a, 32, 32, 2) > 0.8, "inside a closed stand the stand cover is high")
	var q: Dictionary = _plants(400, 8)
	check(a != CanopyMap.rasterize(q["species"], q["state"], q["positions"], q["scale"], _tree_table()), "other plants, other raster")


func test_canopy_raster_trees_only_and_destroyed() -> void:
	var sp := PackedInt32Array([1, 3, 2])
	var st := PackedByteArray([0, 0, 0])
	var pos := PackedVector3Array([Vector3(10, 0, 10), Vector3(40, 0, 40), Vector3(50, 0, 12)])
	var sc := PackedFloat32Array([1.0, 1.0, 1.0])
	var r: PackedByteArray = CanopyMap.rasterize(sp, st, pos, sc, _tree_table())
	check(CanopyMap.cover_at(r, 10, 10) > 0.8, "under the oak: covered")
	check(CanopyMap.cover_at(r, 10, 10, 1) < 0.05, "under the oak: broadleaf")
	check(CanopyMap.cover_at(r, 50, 12, 1) > 0.9, "under the spruce: conifer")
	check(CanopyMap.cover_at(r, 40, 40) < 0.02, "grass clumps make no canopy")
	check(CanopyMap.cover_at(r, 30, 55) < 0.02, "open ground is open")
	check(CanopyMap.cover_at(r, 10, 10, 2) < CanopyMap.cover_at(r, 10, 10) * 0.75, "a lone tree is no stand (stand %.2f, cover %.2f)" % [CanopyMap.cover_at(r, 10, 10, 2), CanopyMap.cover_at(r, 10, 10)])
	st[0] = 1
	var r2: PackedByteArray = CanopyMap.rasterize(sp, st, pos, sc, _tree_table())
	check(CanopyMap.cover_at(r2, 10, 10) < 0.02, "a felled tree no longer shades")
	check_eq(CanopyMap.cover_at(PackedByteArray(), 10, 10), 0.0, "no raster: open")


func test_canopy_map_node_streams_chunks() -> void:
	var m := CanopyMap.new()
	add(m)
	m.table = _tree_table()
	var p: Dictionary = _plants(300, 3)
	m.set_chunk(-2, 5, p)
	m.flush()
	check_eq(m.stat_built, 1, "one chunk rasterised on a worker")
	check_eq(m.chunk_raster(-2, 5), CanopyMap.rasterize(p["species"], p["state"], p["positions"], p["scale"], _tree_table()), "node raster = pure raster")
	# Toroidal texel of the chunk (negative chunk coordinates wrap).
	var px: int = posmod(-2 * CanopyMap.RES, CanopyMap.TEX)
	var pz: int = posmod(5 * CanopyMap.RES, CanopyMap.TEX)
	check_near(m._image.get_pixel(px, pz).r8, m.chunk_raster(-2, 5)[0], 0.5, "written at world position mod span")
	m.destroy_instance(-2, 5, 0)
	m.flush()
	check_eq(m.stat_built, 2, "a destroyed plant re-rasterises its chunk")
	m.drop_chunk(-2, 5)
	check(m.chunk_raster(-2, 5).is_empty(), "dropped")
	check_eq(m._image.get_pixel(px, pz).r8, 0, "dropped chunk cleared in the texture")
	check(ThreadGuard.violations().is_empty(), "no thread violations")


func test_lawn_meadow_forest_selection() -> void:
	var lawn := {}
	var meadow := {}
	var forest := {}
	var lawn_h := 0.0
	var meadow_h := 0.0
	var n: int = 4000
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var counts := [0, 0, 0]
	for i: int in n:
		var r1: float = rng.randf()
		var r2: float = rng.randf()
		var r3: float = rng.randf()
		var a: Vector3 = GroundCover.pick(TerrainChunkData.AUX_LAWN, 1.0, 0.0, r1, r2, r3)
		var b: Vector3 = GroundCover.pick(TerrainChunkData.AUX_NATURAL, 1.0, 0.0, r1, r2, r3, GroundCover.patch_at(rng.randf() * 2000.0, rng.randf() * 2000.0, 7))
		var c: Vector3 = GroundCover.pick(TerrainChunkData.AUX_NATURAL, 1.0, 0.95, r1, r2, r3)
		for pair: Array in [[a, lawn, 0], [b, meadow, 1], [c, forest, 2]]:
			var v: Vector3 = pair[0]
			if v.x >= 0:
				(pair[1] as Dictionary)[int(v.x)] = int((pair[1] as Dictionary).get(int(v.x), 0)) + 1
				counts[int(pair[2])] += 1
		if a.x >= 0:
			lawn_h += a.z
		if b.x >= 0:
			meadow_h += b.z
		check(GroundCover.pick(TerrainChunkData.AUX_ROAD, 1.0, 0.0, r1, r2, r3).x < 0, "nothing on roads")
		check(GroundCover.pick(TerrainChunkData.AUX_SIDEWALK, 1.0, 0.0, r1, r2, r3).x < 0, "nothing on sidewalks")
	check(counts[0] > n * 0.6 and counts[1] > n * 0.8, "lawn and meadow are dense (%d, %d of %d)" % [counts[0], counts[1], n])
	check(lawn_h / counts[0] < 0.4 and meadow_h / counts[1] > 0.9, "lawn is short (%.2f), meadow knee-high (%.2f)" % [lawn_h / counts[0], meadow_h / counts[1]])
	check(not lawn.has(GroundAssets.CELL_FERN) and not lawn.has(GroundAssets.CELL_YELLOW), "no ferns or tall flowers on lawns")
	var flowers: float = float(int(meadow.get(GroundAssets.CELL_DAISIES, 0)) + int(meadow.get(GroundAssets.CELL_YELLOW, 0)) + int(meadow.get(GroundAssets.CELL_HERBS, 0))) / counts[1]
	check(flowers > 0.06 and flowers < 0.2, "a few percent flowers and herbs in the meadow (%.3f)" % flowers)
	check(counts[2] < counts[1] * 0.2, "closed forest is mostly bare litter (%d vs %d)" % [counts[2], counts[1]])
	check(int(forest.get(GroundAssets.CELL_FERN, 0)) > counts[2] * 0.3, "ferns dominate the forest floor")


func test_flowers_grow_in_drifts() -> void:
	# Along a 400 m line: flower share per 8 m segment varies strongly
	# (drifts), the overall share stays a few percent.
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var shares := PackedFloat32Array()
	var total: int = 0
	var flowers: int = 0
	for seg: int in 50:
		var n: int = 0
		var f: int = 0
		for i: int in 300:
			var x: float = seg * 8.0 + rng.randf() * 8.0
			var v: Vector3 = GroundCover.pick(TerrainChunkData.AUX_NATURAL, 1.0, 0.0, rng.randf(), rng.randf(), rng.randf(), GroundCover.patch_at(x, 17.0, 7))
			if v.x >= 0:
				n += 1
				if int(v.x) == GroundAssets.CELL_DAISIES or int(v.x) == GroundAssets.CELL_YELLOW:
					f += 1
		shares.append(float(f) / maxf(n, 1))
		total += n
		flowers += f
	shares.sort()
	check(shares[shares.size() - 3] > shares[2] * 6.0, "flower drifts: top segments %.3f vs sparse %.3f" % [shares[shares.size() - 3], shares[2]])
	check(float(flowers) / total > 0.02 and float(flowers) / total < 0.15, "overall flower share %.3f" % (float(flowers) / total))
	check_eq(GroundCover.patch_at(123.4, -56.7, 7), GroundCover.patch_at(123.4, -56.7, 7), "patch field deterministic")
	check(GroundCover.patch_at(123.4, -56.7, 7) != GroundCover.patch_at(123.4, -56.7, 8), "patch field depends on the seed")


func test_far_grass_matches_cards() -> void:
	var m := MaterialLibrary.terrain_material()
	var tint: Color = (m.get_shader_parameter("meadow_tint") as Color).srgb_to_linear()
	var turf: Color = (m.get_shader_parameter("meadow_mean") as Color).srgb_to_linear()
	var far := Color(turf.r * tint.r, turf.g * tint.g, turf.b * tint.b)
	var card: Color = GroundCover.card_mean_linear()
	check_near(far.r, card.r, 0.005, "far meadow red = grass cards")
	check_near(far.g, card.g, 0.005, "far meadow green = grass cards")
	check_near(far.b, card.b, 0.005, "far meadow blue = grass cards")
	check(card.g > card.r and card.g > card.b, "meadow reads green (%s)" % card)


func test_density_bands_fall_with_distance() -> void:
	var g := GrassField.new()
	g.radius = 55.0
	check_eq(g.band_for(0.0), 0, "near the camera: full band")
	check_eq(g.band_for(20.0), 0, "20 m: full band")
	check_eq(g.band_for(40.0), 1, "mid distance: middle band")
	check_eq(g.band_for(54.0), 2, "at the edge: far band")
	var prev: float = 2.0
	for d: int in range(0, 56, 5):
		var w: float = GroundCover.wanted_density(d, 55.0)
		check(w <= prev + 1e-6, "density never rises with distance")
		check(GrassField.BANDS[g.band_for(d)] >= w - 1e-4, "tile band holds the wanted density at %d m" % d)
		prev = w
	check_near(GroundCover.wanted_density(55.0, 55.0), GroundCover.FAR_DENSITY, 1e-4, "far density at the radius")
	g.free()


func test_seasons_keep_working() -> void:
	var sh: String = FileAccess.get_file_as_string("res://materials/foliage_inc.gdshaderinc")
	check(sh.contains("cover_albedo_dry") and sh.contains("ur_grass_dry"), "grass blends the dry atlas by season")
	check(sh.contains("ur_snow_cover"), "snow still settles on ground cover")
	check(sh.contains("ur_wind"), "ground cover sways in the wind")
	var t: String = FileAccess.get_file_as_string("res://materials/terrain.gdshader")
	check(t.contains("ur_grass_dry") and t.contains("ur_snow_cover") and t.contains("ur_canopy_at"), "terrain: dry grass, snow, canopy")
	var dry: Texture2D = GroundAssets.texture(str(GroundAssets.cover()["albedo_dry"]))
	var green: Texture2D = GroundAssets.texture(str(GroundAssets.cover()["albedo"]))
	var dg: Color = _mean(dry.get_image())
	var gg: Color = _mean(green.get_image())
	check(dg.r - dg.g > gg.r - gg.g + 0.05, "dry atlas is straw coloured (dry r-g %.2f, green r-g %.2f)" % [dg.r - dg.g, gg.r - gg.g])


func _mean(img: Image) -> Color:
	var im: Image = img.duplicate()
	if im.is_compressed():
		im.decompress()
	var acc := Color(0, 0, 0, 0)
	var n: int = 0
	for y: int in range(0, im.get_height(), 8):
		for x: int in range(0, im.get_width(), 8):
			var c: Color = im.get_pixel(x, y)
			if c.a > 0.5:
				acc += c
				n += 1
	return acc / maxf(n, 1)


func test_horizon_land_follows_tree_cover() -> void:
	var open: Color = SimWorld.horizon_land_color(0.0)
	var forest: Color = SimWorld.horizon_land_color(0.9)
	check(forest.get_luminance() < open.get_luminance() * 0.8, "forested land reads darker than open grass beyond the loaded range")
	check(forest.g > forest.r and forest.g > forest.b, "forest carpet is green")
	var m := CanopyMap.new()
	check_eq(m.mean_cover(), 0.0, "no chunks: open")
	m.table = _tree_table()
	add(m)
	var p: Dictionary = _plants(400, 5)
	m.set_chunk(0, 0, p)
	m.set_chunk(1, 0, {"species": PackedInt32Array(), "state": PackedByteArray(), "positions": PackedVector3Array(), "scale": PackedFloat32Array()})
	m.flush()
	check(m.mean_cover() > 0.35 and m.mean_cover() < 0.55, "half the land forested: %.2f" % m.mean_cover())
	m.drop_chunk(0, 0)
	check_near(m.mean_cover(), 0.0, 1e-4, "dropped forest chunk leaves open land")


func test_settlement_keeps_grass_under_trees() -> void:
	var d := TerrainChunkData.new()
	d.allocate(65)
	for k: int in d.n * d.n:
		# West half natural (a wood), east half lawns and a road (a settlement).
		d.aux[k] = TerrainChunkData.AUX_NATURAL if (k % d.n) < 32 else (TerrainChunkData.AUX_ROAD if (k / d.n) % 16 == 0 else TerrainChunkData.AUX_LAWN)
	var s: PackedByteArray = CanopyMap.settled_raster(d)
	check_eq(s.size(), CanopyMap.RES * CanopyMap.RES, "one value per cell")
	check_eq(s[5 * CanopyMap.RES + 1], 0, "deep in the wood: not settled")
	check(s[5 * CanopyMap.RES + 14] > 200, "among lawns: settled (%d)" % s[5 * CanopyMap.RES + 14])
	check_eq(CanopyMap.settled_raster(null), CanopyMap.settled_raster(null), "no terrain: zeros")
	var m := CanopyMap.new()
	add(m)
	m.table = _tree_table()
	var p: Dictionary = _plants(500, 9)
	m.set_terrain(d)
	m.set_chunk(0, 0, p)
	m.flush()
	var r: PackedByteArray = m.chunk_raster(0, 0)
	check(CanopyMap.cover_at(r, 56, 20, 3) > 0.8 and CanopyMap.cover_at(r, 56, 20) > 0.8, "settled yard under closed crowns")
	# The grass field's rule: no forest floor in the settled half.
	var d2: TerrainChunkData = d
	var j := GrassField.TileJob.new()
	j.key = Vector2i(3, 1)   # x 48-64: the settled half
	j.data = d2
	j.step = 0.42
	j.seed = 7
	j.canopy = r
	GrassField.scatter(j)
	var ferns: int = 0
	for i: int in j.count:
		if int(j.buf[i * 16 + 15]) - 1 == GroundAssets.CELL_FERN:
			ferns += 1
	check(j.count > 300 and ferns == 0, "lawns under street trees: turf, no ferns (%d clumps, %d ferns)" % [j.count, ferns])
