extends TestCase
## Highland Crossing ground cover shares the grass tile lifecycle, but is
## anchored to the absolute terrain tile and independent of grass bands.


func _chunk(weights: Vector4i) -> TerrainChunkData:
	var d := TerrainChunkData.new()
	d.allocate(65)
	for i: int in d.n * d.n:
		# Non-planar quads distinguish triangle heights from bilinear samples.
		d.heights[i] = 4.0 + 0.11 * (i % d.n) + 0.08 * (i % 2)
		for channel: int in 4:
			d.splat[i * 4 + channel] = weights[channel]
	return d


func _job(d: TerrainChunkData, origin: Vector3, band: int) -> GrassField.TileJob:
	var j := GrassField.TileJob.new()
	j.data = d
	j.origin = origin
	j.key = Vector2i(1, 1) - Vector2i(roundi(origin.x / GrassField.TILE), roundi(origin.z / GrassField.TILE))
	j.step = 0.5 / sqrt(GrassField.BANDS[band])
	j.band = band
	j.stone_seed = 73
	j.stone_density = 1.0
	GrassField.scatter(j)
	return j


func test_crossing_stones_are_anchored_across_bands_and_rebases() -> void:
	var d: TerrainChunkData = _chunk(Vector4i(0, 45, 0, 210))
	var near: GrassField.TileJob = _job(d, Vector3.ZERO, 0)
	var buf: PackedFloat32Array = near.stones
	check(buf.size() >= 16 * 20, "sand gets scattered clusters")
	check_eq(near.count, 0, "bare sand still has no grass")
	check_eq(buf, _job(d, Vector3.ZERO, 2).stones, "grass density bands do not move stones")
	check_eq(buf, _job(d, Vector3(-64, 0, 128), 1).stones, "same tile-local transforms after rebase")
	check(buf != GroundStones.scatter(d, near.key, GrassField.TILE, 74, 1.0), "the world seed changes the scatter")
	var smallest: float = INF
	var largest: float = 0.0
	for i: int in range(0, buf.size(), 16):
		var x: float = buf[i + 3]
		var z: float = buf[i + 11]
		check(x >= 0.0 and x < GrassField.TILE and z >= 0.0 and z < GrassField.TILE, "stone belongs to its tile")
		check_near(buf[i + 7], d.height_at_local(x + GrassField.TILE, z + GrassField.TILE), 0.00001, "exact terrain triangle")
		check(buf[i + 1] < 0.0 and buf[i + 5] > 0.0, "up axis leans against rising terrain")
		check_near(buf[i + 12], 1.0, 0.001, "warm sandstone")
		smallest = minf(smallest, buf[i + 14])
		largest = maxf(largest, buf[i + 14])
	check(largest > 3.0 * smallest and largest < 0.3, "pebbles and larger fragments")


func test_crossing_stones_follow_natural_dry_ground() -> void:
	var d: TerrainChunkData = _chunk(Vector4i(0, 45, 210, 0))
	var rock: PackedFloat32Array = _job(d, Vector3.ZERO, 0).stones
	var soil: PackedFloat32Array = _job(_chunk(Vector4i(0, 255, 0, 0)), Vector3.ZERO, 0).stones
	check(rock.size() > 16 * 100 and rock[12] == 0.0, "dense granite on exposed rock")
	check(not soil.is_empty() and soil.size() < rock.size() / 4, "sparse stones on bare soil")
	var grass: TerrainChunkData = _chunk(Vector4i(200, 55, 0, 0))
	check(_job(grass, Vector3.ZERO, 0).stones.is_empty(), "no stones in meadow grass")
	for aux: int in [TerrainChunkData.AUX_WET_BIT, TerrainChunkData.AUX_ROAD, TerrainChunkData.AUX_SIDEWALK, TerrainChunkData.AUX_LAWN]:
		d.aux.fill(aux)
		check(_job(d, Vector3.ZERO, 0).stones.is_empty(), "no stones on excluded ground %d" % aux)
	d.aux.fill(TerrainChunkData.AUX_NATURAL)
	d.water_level = 20.0
	check(_job(d, Vector3.ZERO, 0).stones.is_empty(), "no stones below the water plane")


func test_crossing_meadow_bleaches_before_dunes_go_bare() -> void:
	var green: GrassField.TileJob = _job(_chunk(Vector4i(190, 65, 0, 0)), Vector3.ZERO, 0)
	var slope: GrassField.TileJob = _job(_chunk(Vector4i(140, 65, 0, 50)), Vector3.ZERO, 0)
	var d: TerrainChunkData = _chunk(Vector4i(90, 65, 0, 100))
	var fringe: GrassField.TileJob = _job(d, Vector3.ZERO, 0)
	check(green.count > slope.count and slope.count > fringe.count and fringe.count > 0, "gradual thinning")
	check(green.buf[14] > 0.0 and slope.buf[14] < 0.0 and slope.buf[14] > -0.7, "partly dry transition")
	for i: int in range(14, fringe.buf.size(), 16):
		check(fringe.buf[i] < -0.76 and fringe.buf[i] >= -1.0, "dry at the dune edge")
	d.aux.fill(TerrainChunkData.AUX_LAWN)
	check(_job(d, Vector3.ZERO, 0).buf[14] > 0.0, "maintained grass stays green")
	check(_job(_chunk(Vector4i(0, 45, 0, 210)), Vector3.ZERO, 0).count == 0, "bare sand")


func test_crossing_stones_share_the_grass_tile_lifecycle() -> void:
	var r := TerrainRenderer.new()
	add(r)
	r.submit_chunk(_chunk(Vector4i(0, 255, 0, 0)))
	r.flush()
	var g := GrassField.new()
	g.terrain = r
	add(g)
	g.density = 1.0
	var key := Vector2i(1, 1)
	var old: GrassField.TileJob = g._make_job(key, Vector3.ZERO)
	GrassField.scatter(old)
	check(old.stones.is_empty(), "opt-in only")
	g.crossing_stones = true
	g.stone_seed = 73
	var j: GrassField.TileJob = g._make_job(key, Vector3.ZERO)
	GrassField.scatter(j)
	check(j.count > 0 and old.buf == j.buf, "the grass RNG and counts are unchanged")
	g._commit_tile(j)
	check(g._tiles.has(key) and g._tiles[key].has("rocks"), "stone instances committed with grass")
	check(GroundStones.mesh() == GroundStones.mesh() and GroundStones.mesh().get_surface_count() == 1, "single shared mesh and material")
	g.invalidate_chunk(0, 0)
	check(not g._tiles.has(key) and g.pending_count() == 1, "edited chunk queues both covers for replacement")
	g.clear()
	g._commit_tile(j)
	check_eq(g.tile_count(), 0, "old job cannot restore a cleared tile")
