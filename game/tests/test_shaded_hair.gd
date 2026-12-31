extends TestCase

const Profile = preload("res://devtools/people_hair_profile.gd")


func test_temple_edge_distinguishes_wisps_from_a_hook_or_a_cutout() -> void:
	const Street = preload("res://devtools/people_street_profile.gd")
	var crop := Image.create(320, 224, false, Image.FORMAT_RGB8)
	for profile: bool in [false, true]:
		var x := 143 if profile else 168
		for level: int in [80, 160]:
			var skin := Color8(level, level, level)
			var hair := skin * Color(0.5, 0.5, 0.5)
			crop.fill(skin)
			check(not Street.temple_edge_passes(Street.temple_edge(crop, profile)), "bare skin")
			crop.fill_rect(Rect2i(x, 82, 7, 7), hair)
			check(not Street.temple_edge_passes(Street.temple_edge(crop, profile)), "sharp vertical cut")
			crop.fill_rect(Rect2i(x, 82, 1, 7), skin.lerp(hair, 0.5))
			var edge := Street.temple_edge(crop, profile)
			check(Street.temple_edge_passes(edge), "gradual edge")
			check_near(edge.y, 0.5, 0.001, "half the transition in one pixel")
			crop.fill_rect(Rect2i(x - 1, 85, 2, 1), hair)
			edge = Street.temple_edge(crop, profile)
			check_near(edge.x, 1.5, 0.001, "one protruding row")
			check(not Street.temple_edge_passes(edge), "a soft average cannot hide a corner")
			crop.fill_rect(Rect2i(x, 82, 7, 7), skin.lerp(hair, 0.2))
			crop.fill_rect(Rect2i(x - 1, 82, 1, 7), skin.lerp(hair, 0.1))
			check(not Street.temple_edge_passes(Street.temple_edge(crop, profile)), "lost contrast")


func test_profile_seam_measures_the_gap_above_the_ear() -> void:
	const Street = preload("res://devtools/people_street_profile.gd")
	var crop := Image.create(320, 224, false, Image.FORMAT_RGB8)
	crop.fill(Color.BLACK)
	check(is_inf(Street.temple_seam(crop)), "blank hair cannot pass as seamless")
	crop.fill_rect(Rect2i(149, 86, 5, 3), Color8(70, 70, 70))
	crop.fill_rect(Rect2i(162, 86, 5, 3), Color8(90, 90, 90))
	crop.fill_rect(Rect2i(157, 86, 5, 3), Color.WHITE)
	for level: int in [72, 80, 88]:
		crop.fill_rect(Rect2i(154, 86, 3, 3), Color8(level, level, level))
		check_near(Street.temple_seam(crop), level / 80.0 - 1.0, 0.0001, "compare to both sides, ignoring ear")


func test_clipped_sides_keep_both_bands_distinct_from_skin_in_shade() -> void:
	const Street = preload("res://devtools/people_street_profile.gd")
	var crop := Image.create(320, 224, false, Image.FORMAT_RGB8)
	crop.fill(Color.BLACK)
	check(not Street.clipped_side_passes(crop), "missing temple reference")
	for level: int in [80, 160]:
		crop.fill(Color8(level, level, level))
		var shade := roundi(0.75 * level)
		var hair := Color8(shade, shade, shade)
		crop.fill_rect(Rect2i(161, 93, 5, 4), hair)
		check(not Street.clipped_side_passes(crop), "dark nape alone")
		crop.fill_rect(Rect2i(161, 83, 5, 4), hair)
		check(Street.clipped_side_passes(crop), "both patches follow exposure")
		crop.fill_rect(Rect2i(161, 93, 5, 4), Color.BLACK)
		check(not Street.clipped_side_passes(crop), "blocked shadow")


func test_clipped_sides_rise_and_round_forward_above_the_ear() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in [Cast.RESIDENTS[4], Cast.AGE_CAST[3]]:
		for age: int in [35, 65]:
			var m := HumanMesh.new()
			m.p = BodyParams.from_identity(identity)
			m.p.age = age
			m._hair_shell(20, BodyParams.HAIR_BALD, HumanMesh.PART_HAIR)
			# The last opaque row used to end at 60% of head height.
			# Only the translucent tips reached the upper side of the skull.
			for col: int in [27, 28, 38, 39]:
				var upper := 5 * 44 + col
				var level := (m._v[upper].y - m.p.chin_y) / m.p.head_h
				check_eq(level > 0.64, age == 35, "upper fibres recede with age")
				check(level < 0.79 and m._c0[4 * upper + 3] > 0.5, "visible band below the crown")
			for side: int in [-1, 1]:
				var arc := 4 * 44 + 11 + side * 9
				check_eq(m._c0[4 * arc + 3] > 0.5, age == 35, "upper arc reaches past the sideburn")
				check(m._c0[4 * (arc + 44) + 3] < 0.5, "the next row retreats from the temple")
				check(m._c0[4 * (arc - 44) + 3] < 0.5, "lower sideburn stays near the ear")
				check(m._c0[4 * (arc - side) + 3] < 0.5, "no fringe over the forehead")


func test_dark_stubble_rounds_into_the_band_above_each_ear() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in [Cast.RESIDENTS[4], Cast.AGE_CAST[3]]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m._hair_shell(20, BodyParams.HAIR_BALD, HumanMesh.PART_HAIR)
		for side: int in [-1, 1]:
			# Two columns forward, coverage used to jump from 13% to 54%
			# in one row. Spread that rise without adding a visible fringe.
			var tip := 3 * 44 + 11 + side * 9
			var low := m._c0[4 * (tip - 44) + 3]
			var high := m._c0[4 * (tip + 44) + 3]
			check_near(m._c0[4 * tip + 3], 0.5 * (low + high), 0.07, "even advance above the sideburn")
			for row: int in [4, 5]:
				var end := row * 44 + 11 + side * 9
				var tip_skin := -m._uv[end].y
				var next_skin := -m._uv[end + side].y
				check(tip_skin > 0.84 and tip_skin > next_skin, "scalp shows through the leading tuft")
			var ear := 4 * 44 + 11 + side * 11
			var core := m._c0[4 * ear + 3]
			var upper := m._c0[4 * (ear + 44) + 3]
			check(core > m._c0[4 * (ear - 44) + 3] + 0.06, "denser above the ear than at the rim")
			check(upper > 0.63 and upper < core, "visible taper below the cutout")


func test_dark_hair_tapers_toward_the_exposed_crown() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in [Cast.RESIDENTS[4], Cast.AGE_CAST[3]]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m._hair_shell(20, BodyParams.HAIR_BALD, HumanMesh.PART_HAIR)
		for col: int in [27, 28, 38, 39]:
			# The middle, upper and tip rows of the 44-column shell
			# used to show 84% exposed scalp throughout this patch.
			var middle := 4 * 44 + col
			var core := -m._uv[middle].y
			var upper := -m._uv[middle + 44].y
			var tip := -m._uv[middle + 88].y
			check(upper - core > 0.10 and tip - upper > 0.05, "thin toward the crown across both rows")
			check(tip > 0.80 and m._c0[4 * (middle + 88) + 3] < 0.5, "leave the crown exposed")


func test_clipped_hair_tracks_the_shaded_profile() -> void:
	var image := Image.create(96, 96, false, Image.FORMAT_RGB8)
	var eye := Vector2i(42, 56)
	for bob: int in [0, 8]:
		var top := 24 + bob
		image.fill(Color.WHITE)
		check(not Profile.shaded_hair_passes(Profile.shaded_hair_contrast(image, eye)), "missing profile")
		image.fill_rect(Rect2i(20, top, 44, 52), Color8(20, 20, 20))
		check(not Profile.shaded_hair_passes(Profile.shaded_hair_contrast(image, eye)), "bare scalp")
		var cut := Rect2i(49, top + 20, 7, 4)
		image.fill_rect(cut, Color8(15, 15, 15))
		var contrast := Profile.shaded_hair_contrast(image, eye)
		check_near(contrast, 0.25, 0.001, "follow the hair through the stride")
		check(Profile.shaded_hair_passes(contrast), "visible clipped hair")
		image.fill_rect(cut, Color.BLACK)
		check(not Profile.shaded_hair_passes(Profile.shaded_hair_contrast(image, eye)), "blocked shadow")


func test_receding_sideburns_reach_the_temple_without_covering_the_crown() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in [Cast.RESIDENTS[4], Cast.AGE_CAST[3]]:
		for age: int in [35, 65]:
			var m := HumanMesh.new()
			m.p = BodyParams.from_identity(identity)
			m.p.age = age
			m._hair_shell(20, BodyParams.HAIR_BALD, HumanMesh.PART_HAIR)
			for side: int in [-1, 1]:
				# One column in front of each ear used to lie below
				# the cutout for all ages, even on the younger profile.
				var col := 11 + side * 10
				var root := 3 * 44 + col
				var cover := m._c0[4 * root + 3]
				check_eq(cover > 0.5, age == 35, "the sideburn recedes with age")
				if age == 35:
					var exposed := -m._uv[root].y
					var arc := -m._uv[root + side].y
					check(arc > 0.63 and arc < 0.75, "fine stubble over the ear")
					check(exposed >= arc and exposed < 0.78, "a wispy tip without a dark hook")
					# Follow the upper edge behind the ear. A local peak in
					# scalp exposure here separates the temple from the nape.
					var at := 5 * 44 + 33 + side * 8
					var flank := -m._uv[at].y
					var adjacent := maxf(-m._uv[at - 1].y, -m._uv[at + 1].y)
					check(flank <= adjacent and flank < 0.75, "continuous taper above either ear")
				check(m._c0[4 * (root - side) + 3] < 0.5, "keep the forehead bare")
				check(m._c0[4 * (7 * 44 + col) + 3] == 0.0, "leave the crown exposed")


func test_a_receding_sideburn_shelters_the_ear_fold_but_leaves_the_rim_lit() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for sign_x: float in [-1.0, 1.0]:
		var values := PackedVector3Array()
		for age: int in [35, 65]:
			var m := HumanMesh.new()
			m.p = BodyParams.from_identity(Cast.RESIDENTS[4])
			m.p.age = age
			m._ear(sign_x)
			# Upper fold, rolled rim and lower lobe in the twelve-sided ear.
			values.append(Vector3(m._c0[4 * (48 + 3) + 3], m._c0[4 * (24 + 3) + 3],
				m._c0[4 * (12 + 9) + 3]))
		check(values[0].x > 0.0 and values[0].x < values[1].x, "short hair shelters the fold")
		check_eq(values[0].y, values[1].y, "the rim still catches sky")
		check_eq(values[0].z, values[1].z, "the lobe falls clear of the cut")


func test_shaded_side_step_finds_a_hard_upper_edge() -> void:
	const Street = preload("res://devtools/people_street_profile.gd")
	var crop := Image.create(320, 224, false, Image.FORMAT_RGB8)
	crop.fill(Color.BLACK)
	check(is_inf(Street.upper_step(crop, 140, 149)), "missing exposure reference")
	for y: int in range(78, 86):
		# Darken the skin and hair together halfway through the strip.
		var value := 200 if y < 82 else 100
		crop.fill_rect(Rect2i(136, y, 17, 1), Color8(value, value, value))
		var level := value - (y - 78) * (8 if y < 82 else 4)
		crop.fill_rect(Rect2i(146, y, 7, 1), Color8(level, level, level))
	check_near(Street.upper_step(crop, 140, 149), 0.04, 0.001, "smooth taper through shade")
	crop.fill_rect(Rect2i(150, 85, 3, 1), Color8(60, 60, 60))
	check_near(Street.upper_step(crop, 140, 149), 0.16, 0.001, "abrupt rise two pixels behind the centre")


func test_sparse_tips_clear_the_band_above_both_ears() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for age: int in [35, 65]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(Cast.RESIDENTS[4])
		m.p.age = age
		m._hair_shell(20, BodyParams.HAIR_BALD, HumanMesh.PART_HAIR)
		for col: int in [23, 43]:
			var k := 4 * 44 + col
			var dark := (m._v[k + 44].y - m._v[k].y) / m.p.head_h
			var tip := (m._v[k + 88].y - m._v[k].y) / m.p.head_h
			check_eq(dark > 0.085, age == 35, "last dense row lifts on younger cuts")
			check_eq(tip > 0.130, age == 35, "sparse fibres spread above the dark side")
			check(m._c0[4 * (k + 44) + 3] > 0.5 and m._c0[4 * (k + 88) + 3] < 0.5, "coverage thins out")
