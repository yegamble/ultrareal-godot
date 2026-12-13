extends TestCase
## The pass is a saddle. The descending valley should not erase the
## enclosure contributed by the two flanking ridges.


func test_saddle_enclosure_follows_the_ridges_at_any_bearing() -> void:
	const GRID: int = CrossingLandscape.GRID
	const CENTRE: int = GRID / 2
	var vertices := PackedVector3Array()
	vertices.resize(GRID * GRID)
	# y = 2(x² - z²), rotated and tilted. The positive second difference
	# across the ridges is 4r² at both scales, the negative one is ignored.
	var expected: float = smoothstep(0.015, 0.35, 5.0 / CrossingLandscape.STEP)
	for bearing: float in [0.0, PI / 8.0, PI / 4.0, PI / 2.0]:
		for z: int in range(-4, 5):
			for x: int in range(-4, 5):
				var p: Vector2 = Vector2(x, z).rotated(bearing)
				var h: float = 32.0 + 3.0 * x - z + 2.0 * (p.x * p.x - p.y * p.y)
				vertices[(CENTRE + z) * GRID + CENTRE + x] = Vector3(x, h, z)
		var amount: float = CrossingLandscape.enclosure(vertices, CENTRE, CENTRE)
		check_near(amount, expected, 0.0001, "same shelter when turned %.2f radians" % bearing)
	check_eq(CrossingLandscape.enclosure(vertices, 0, 0), 0.0, "no neighbours beyond the horizon")


func test_streamed_and_overview_rock_and_sand_share_material_coordinates() -> void:
	# The headless renderer cannot compare pixels. Check that both materials
	# use the same detail functions in absolute metres, including mip choice.
	var terrain: String = FileAccess.get_file_as_string("res://materials/terrain.gdshader")
	for source: String in [terrain, CrossingLandscape.LAND_SHADER]:
		check(source.contains("ur_crossing_cliff(land_pos,"), "rock anchored to unwrapped land")
		check(source.contains("ur_land_lod(land_pos)"), "pixel footprint includes elevation")
		check(source.contains("ur_crossing_sand(n,"), "wind-facing sediment on both meshes")
	check_eq(NoiseLib.SIZE, 512, "cliff and ripple mip offsets correspond to the shared texture")
