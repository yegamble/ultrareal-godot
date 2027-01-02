extends TestCase


# The scalp, beard and skin can request unrelated heights in any order.
# Compare against the original cubic at knots and between sampled rings.
func test_skull_sections_keep_the_resident_profile() -> void:
	for kind: String in ["male", "child"]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var adult := clampf((m.p.age - 10.0) / 8.0, 0.0, 1.0)
		for v: float in [0.6, 0.173, 0.513, 0.0, 0.4, 0.087, 0.388, 0.242, 0.474, -0.05]:
			m._head_section(v)
			var t := v / 0.6
			var width := HumanMesh._cr(m._jaw_width, t) * (1.0 + m._jaw * (1.0 - smoothstep(0.09, 0.42, v)))
			width *= 1.0 - m._jaw_taper * (1.0 - smoothstep(0.08, 0.34, v))
			var shape := HumanMesh._cr(m._face_exp, t) + m._jaw_angle * (1.0 - smoothstep(0.18, 0.45, v))
			var front := HumanMesh._cr(m._face_depth, t)
			var rear := HumanMesh._cr(m._back_depth, t)
			check_eq(m._axis_x, width * m.p.head_w * 0.5, "jaw width")
			check_eq(m._front_exp, shape, "jaw curvature")
			check_eq(m._front_z, front * m.p.head_d * 0.5 * lerpf(0.91, 1.0, adult), "forehead depth")
			check_eq(m._rear_z, rear * m.p.head_d * 0.5, "individual nape depth")


# Measure where a shader landmark falls between two actual mesh vertices.
# Normalize to a 230 mm head to separate placement from overall stature.
func _span(m: HumanMesh, level: float, u: float) -> float:
	var start := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(level)
	for i: int in range(start + m._jaw_columns / 2, start, -1):
		if m._uv[i].x <= u and m._uv[i - 1].x >= u:
			var f := inverse_lerp(m._uv[i].x, m._uv[i - 1].x, u)
			return 460.0 * lerpf(m._v[i].x, m._v[i - 1].x, f) / m.p.head_h
	return 0.0


func _landmarks(p: BodyParams) -> Vector3:
	var m := HumanMesh.new()
	m.p = p
	m.j = HumanSkeleton.joints(p)
	m._trunk(52)
	var jaw := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.113)
	var setback := (m._v[jaw + 26].z - m._v[jaw + 20].z) * 230.0 / p.head_h
	return Vector3(_span(m, 0.503, 0.139), _span(m, 0.196, 0.106), setback)


func test_lid_roll_returns_to_the_brow() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in Capture.RESIDENTS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var normals := m._normals()
		var centre := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.521) + m._jaw_columns / 2
		for side: int in [-1, 1]:
			var at := centre + side * 5
			var roll := normals[at].y
			check(roll > 0.27 and roll < 0.42, "rounded upper lid where skin curves over the globe")
			check(roll > normals[at + m._jaw_columns].y + 0.28, "roll turns back under the brow")
			check(normals[at - side].y > 0.10, "curvature extends inward across the aperture")
			check(normals[centre + side * 2].y < 0.0, "inner crease stays recessed")
			# Follow the raised crease towards the temple at 9 mm above
			# eye height. Measure the exposed skin, then the fold above.
			var outer := at + side + m._jaw_columns
			check(normals[outer].y > normals[outer + m._jaw_columns].y + 0.04,
					"the outer lid turns towards the sky below the brow arch")
			check(normals[outer].y < roll, "the strongest roll stays over the globe")


func test_upper_lid_catches_light_beside_the_inner_crease() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in Capture.RESIDENTS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var normals := m._normals()
		for level: float in [0.540, 0.565]:
			var centre := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(level) + 26
			for side: int in [-1, 1]:
				var lid := normals[centre + side * 5]
				var inner := normals[centre + side * 2]
				check(lid.y > -0.21 and lid.y < 0.0, "the upper lid slopes gently downwards")
				check(inner.y < lid.y - 0.14, "preserve the deeper fold against the nose")


func test_landmark_variation_on_fixed_skull() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var low := Vector3.INF
	var high := -Vector3.INF
	for id: int in range(1, 17):
		p.seed = id
		var sample := _landmarks(p)
		low = low.min(sample)
		high = high.max(sample)
	print("    eye spacing, lip span and jaw setback in mm ", low, " to ", high)
	check(low.x > 57.0 and high.x < 71.0 and high.x - low.x > 7.0, "distinct eye spacing")
	check(low.y > 45.0 and high.y < 56.0 and high.y - low.y > 6.0, "distinct mouth width")
	check(high.z - low.z > 3.0, "distinct lower face planes")
	var before := _landmarks(p)
	p.top = BodyParams.Top.JACKET
	p.ease = 0.019
	check_eq(_landmarks(p), before, "clothing changes preserve the resident's face")


func test_nasal_profile_and_landmark_alignment() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var scale := 230.0 / p.head_h
	var low := Vector3.INF
	var high := -Vector3.INF
	for id: int in range(1, 17):
		p.seed = id
		var m := HumanMesh.new()
		m.p = p
		m.j = HumanSkeleton.joints(p)
		m._trunk(52)
		var front := m._jaw_start + m._jaw_columns / 2
		var lip := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.215)
		var seam := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.196)
		var lower := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.177)
		for row: int in range(HumanMesh.HEAD_LEVELS.find(0.113), HumanMesh.HEAD_LEVELS.find(0.26) + 1):
			var i := front + row * m._jaw_columns
			check(m._v[i].y > m._v[i - m._jaw_columns].y, "mouth rings stay ordered")
			check_near(m._uv[i].y, HumanMesh.HEAD_LEVELS[row] - 0.5, 0.00001, "lip shading follows the mesh")
		check_near((m._v[lip].y - m._v[lower].y) / p.head_h, 0.038, 0.00001, "both lips move together")
		check_near((m._v[lip].y - m._v[seam].y) / p.head_h, 0.019, 0.00001, "seam stays between the lips")
		var tip := lip
		for row: int in range(HumanMesh.HEAD_LEVELS.find(0.26), HumanMesh.HEAD_LEVELS.find(0.486)):
			var i := front + row * m._jaw_columns
			var prev := i - m._jaw_columns
			check(m._v[i].y > m._v[prev].y, "nasal rings stay ordered")
			check_near(m._uv[i].y, HumanMesh.HEAD_LEVELS[row] - 0.5, 0.00001, "nose shading follows the mesh")
			if m._v[i].z > m._v[tip].z:
				tip = i
		var profile := Vector3(p.eye_y - m._v[tip].y, m._v[tip].z - m._v[lip].z, m._v[seam].y - p.chin_y) * scale
		low = low.min(profile)
		high = high.max(profile)
	print("    nose tip below eyes, ahead of upper lip and mouth row above chin in mm ", low, " to ", high)
	check(low.x > 25.0 and high.x < 41.0 and high.x - low.x > 5.0, "varied nose length on a fixed skull")
	check(low.y > 8.0 and high.y < 21.0 and high.y - low.y > 4.0, "bounded variation of tip projection")
	check(low.z > 41.8 and high.z < 48.4 and high.z - low.z > 4.0, "varied mouth height on a fixed skull")


func test_mouth_profile_ahead_of_the_chin() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# The street profile used to run straight down from the upper lip to
	# the chin. Keep a second resident with a more prominent chin.
	for d: Dictionary in Capture.AGE_CAST + Capture.RESIDENTS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(d)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var front := m._jaw_start + m._jaw_columns / 2
		var chin := m._v[front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.085)].z
		var hollow := m._v[front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.139)].z
		var lower := m._v[front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.177)].z
		var seam := m._v[front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.196)].z
		var upper := m._v[front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.215)].z
		var lead := Vector2(upper - chin, lower - chin) * (230.0 / m.p.head_h)
		check(chin - hollow > 0.003 * m.p.head_h, "the pad leaves a hollow above the chin")
		check(seam < minf(upper, lower), "both lips stand clear of the contact line")
		if d == Capture.AGE_CAST[0]:
			check(lead.x > 3.0 and lead.x < 6.0 and lead.y > 1.5 and lead.y < 5.0, "rounded lips ahead of the chin")
		elif d == Capture.RESIDENTS[0]:
			check(lead.x < 1.0 and lead.y < 0.0, "a leading chin retains its shape")


func _outline_mm(m: HumanMesh, level: float, across: Vector3) -> float:
	var row := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(level)
	var edge := -INF
	for col: int in m._jaw_columns:
		edge = maxf(edge, m._v[row + col].dot(across))
	return 1000.0 * edge


func test_lower_cheek_rounds_into_narrow_jaws_on_a_turn() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# Check the exposed contour of the actual rings on both turns. A
	# straight slope from cheekbone to jaw makes the chin look pointed.
	var yaw := deg_to_rad(20.0)
	for index: int in [0, 1, 3]:
		var m := _profile_mesh(BodyParams.from_identity(Capture.RESIDENTS[index]), false)
		for side: int in [-1, 1]:
			var across := Vector3(side * cos(yaw), 0.0, sin(yaw))
			var arch := _outline_mm(m, 0.380, across)
			var cheek := _outline_mm(m, 0.260, across)
			var jaw := _outline_mm(m, 0.139, across)
			var bow := cheek - lerpf(jaw, arch, inverse_lerp(0.139, 0.380, 0.260))
			check(bow > 0.8 and bow < 3.5, "lower cheek stays just outside the chord in mm")
			check(arch > cheek and cheek > jaw, "keep the taper on both sides")


func test_chin_pad_turns_forward_above_the_throat() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# Sample the silver walker and a resident with a leading chin.
	for d: Dictionary in [Capture.AGE_CAST[0], Capture.RESIDENTS[0]]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(d)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var normals := m._normals()
		var front := m._jaw_start + m._jaw_columns / 2
		var lower := normals[front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.033)]
		var pad := normals[front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.085)]
		var tilt := rad_to_deg(atan2(pad.y, pad.z))
		print("    chin pad elevation %.1f degrees" % tilt)
		check(tilt > -18.0 and tilt < 6.0, "chin faces forward below the lip hollow")
		check(lower.z > 0.0 and lower.y < -0.5, "the underside still faces down")


func test_lower_lip_roll_preserves_the_chin_hollow() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(Capture.AGE_CAST[0])
	m.j = HumanSkeleton.joints(m.p)
	m._trunk(52)
	var chin := m._head_r(0.0, 1.0, 0.085, true)
	var hollow := m._head_r(0.0, 1.0, 0.139, true)
	var pad := m._mouth_pad
	m._mouth_pad = 0.0
	var scale := 0.23 / m.p.head_h
	var shift := (chin - m._head_r(0.0, 1.0, 0.085, true)) * scale
	var roll := (hollow - m._head_r(0.0, 1.0, 0.139, true)) * scale
	check(shift > 0.0003 and shift < 0.0005, "chin takes less than half a millimetre of the full pad")
	check_near(roll - shift, pad * smoothstep(0.108, 0.177, 0.139), 0.00001, "hollow keeps its depth")


func test_mouth_pad_carries_the_moustache() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(Capture.AGE_CAST[0])
	m.j = HumanSkeleton.joints(m.p)
	m._trunk(52)
	var first := m._v.size()
	m._beard(23)
	var count := m._v.size() - first
	var skin := m._face_r(0.0, 1.0, 0.212)
	m._mouth_pad = 0.0
	m._beard(23)
	var travel := skin - m._face_r(0.0, 1.0, 0.212)
	var columns := count / 23
	var lip := first + 11 * columns + columns / 2
	check(travel > 0.001, "the upper lip moves")
	check_near(m._v[lip].z - m._v[lip + count].z, travel, 0.00004, "moustache follows the pad")


func test_lip_corner_bend_and_beard_alignment() -> void:
	var low := INF
	var high := -INF
	var strongest: HumanMesh
	var peak := 0.0
	for seed_id: int in range(1, 17):
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical("male"))
		m.p.seed = seed_id
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var n := m._jaw_columns
		var seam := m._jaw_start + n * HumanMesh.HEAD_LEVELS.find(0.196) + n / 2
		check_near(m._v[seam].y, m.p.chin_y + 0.196 * m.p.head_h + m._mouth_lift, 0.000001, "centre stays put")
		for side: int in [-1, 1]:
			var corner := seam + side * 4
			var bend := (m._v[corner].y - m._v[seam].y) / m.p.head_h
			low = minf(low, bend)
			high = maxf(high, bend)
			check(m._v[corner - n].y < m._v[corner].y and m._v[corner].y < m._v[corner + n].y, "lips stay ordered")
			if absf(bend) > absf(peak):
				strongest = m
				peak = bend
	print("    lip corner heights relative to centre in mm ", low * 230.0, " to ", high * 230.0)
	if not check(low < -0.004 and high > 0.004 and high - low > 0.011, "both raised and lowered corners"):
		return
	check(maxf(-low, high) < 0.0101, "at most 2.3 mm on a 230 mm head")
	# Columns 3 of 40 and 4 of 52 are within half a degree of each
	# other. Remove just the bend and compare motion at the moustache.
	var first := strongest._v.size()
	strongest._beard(23)
	var count := strongest._v.size() - first
	var columns := count / 23
	strongest._corner_lift = 0.0
	strongest._beard(23)
	for side: int in [-1, 1]:
		var corner := first + 11 * columns + columns / 2 + side * 3
		var travel := (strongest._v[corner].y - strongest._v[corner + count].y) / strongest.p.head_h
		check_near(travel, peak, 0.0015, "moustache follows the skin at the corner")
		check_eq(strongest._uv[corner], strongest._uv[corner + count], "rounded vowel samples the same lip pad")


func test_dark_beard_cheek_cuts_share_the_same_lip_and_jaw() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(Capture.RESIDENTS[4])
	m.j = HumanSkeleton.joints(m.p)
	m._trunk(52)
	# Keep the negative-seed resident's face fixed. Change just the cut.
	var first := m._v.size()
	m._beard(23)
	var count := m._v.size() - first
	var columns := count / 23
	m.p.seed = -1
	m._beard(23)
	m.p.seed = 1
	m._beard(23)
	var centre := first + 14 * columns + columns / 2
	for side: int in [-1, 1]:
		var cheek := centre + side * 8
		check_eq(m._v[cheek], m._v[cheek + 2 * count], "same cut for either seed sign")
		check(m._c0[4 * cheek + 3] < 0.52 and m._c0[4 * (cheek + count) + 3] > 0.88,
				"two distinct full beard outlines")
		# The sparse rim must enter the cheek, even where the raised
		# shell of the fuller style still catches light.
		var th := HumanMesh._theta(columns / 2 + side * 8, columns)
		var skin := m._face_r(cos(th), sin(th), m._c0[4 * cheek + 1])
		var axis := -0.012 * m.p.height / 1.75
		var point := m._v[cheek]
		var full := m._v[cheek + count]
		check(Vector2(point.x, point.z - axis).length() < skin, "bury the sparse edge in skin")
		check(Vector2(full.x, full.z - axis).length() > skin, "retain the fuller cheek")
		var jaw := cheek - 3 * columns
		check_eq(m._v[jaw], m._v[jaw + count], "keep the lower jaw")
		check(m._c0[4 * jaw + 3] > 0.85, "both cuts remain full below the rim")
	var lip := centre - 2 * columns
	check_eq(m._v[lip], m._v[lip + count], "moustache stays against the lip")


func test_full_beard_normals_follow_both_cheeks() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for cut: int in [-2, -1]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(Capture.RESIDENTS[4])
		m.p.seed = cut
		m.p.beard = true
		m.j = HumanSkeleton.joints(m.p)
		var normals: PackedVector3Array = m._build()[Mesh.ARRAY_NORMAL]
		var first := 0
		while first < normals.size() and m._c0[first * 4] != HumanMesh.PART_BEARD:
			first += 1
		if not check(first < normals.size(), "full beard present"):
			return
		# Compare the nearest skin ring (0.286) to the beard at 0.280
		# head heights. The old rim tipped up to 15 degrees away.
		var skin := m._jaw_start + 15 * m._jaw_columns + m._jaw_columns / 2
		var hair := first + 14 * HumanMesh.BEARD_COLUMNS + HumanMesh.BEARD_COLUMNS / 2
		for side: int in [-1, 1]:
			for col: int in range(7, 12):
				var cheek := skin + side * roundi(float(col * m._jaw_columns) / HumanMesh.BEARD_COLUMNS)
				var n := normals[hair + side * col]
				check(n.is_normalized(), "unit beard normal")
				check(n.angle_to(normals[cheek]) < deg_to_rad(6.0), "keep the cheek plane through the rim")


func test_full_silver_beard_turns_under_the_cheek() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(Capture.AGE_CAST[1])
	m.j = HumanSkeleton.joints(m.p)
	m._trunk(52)
	var first := m._v.size()
	m._beard(23)
	var count := m._v.size() - first
	m.p.hair_color = BodyParams.HAIR_COLORS[0]
	m._beard(23)
	# Compare the actual shell, including its highlight. Colour alone
	# can shift across the cheek without moving the lit edge.
	var columns := count / 23
	var centre := first + 15 * columns + columns / 2
	for side: int in [-1, 1]:
		var cheek := centre + side * 8
		check(m._v[cheek].distance_to(m._v[cheek + count]) > 0.001, "thin the bright rim on both cheeks")
		check(m._c0[4 * cheek + 3] < m._c0[4 * (cheek + count) + 3], "fewer fibres at the rim")
	var lip := centre - 2 * columns
	check_eq(m._v[lip], m._v[lip + count], "keep centre of moustache")
	check_eq(m._v[centre - 11 * columns], m._v[centre + count - 11 * columns], "keep lower shell")


func test_beard_follows_mouth_height() -> void:
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(BodyParams.canonical("male"))
	m.j = HumanSkeleton.joints(m.p)
	m._trunk(52)
	# Hold the shell depth and seed fixed while raising the mouth by 6 mm.
	var first := m._v.size()
	m._mouth_lift = -0.003
	m._beard(23)
	var count := m._v.size() - first
	m._mouth_lift = 0.003
	m._beard(23)
	var columns := count / 23
	var base := first + columns / 2
	var centre := base + 11 * columns  # v = 0.212 at the upper edge of the gap
	check_near(m._v[centre + count].y - m._v[centre].y, 0.006, 0.000001, "moustache follows the lips")
	check_eq(m._v[base + count], m._v[base], "beard base stays on the jaw")


func test_hairline_shade_tracks_cut() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var shades := PackedFloat32Array()
	for style: int in [BodyParams.HAIR_LONG, BodyParams.HAIR_SHORT, BodyParams.HAIR_BALD]:
		p.hair_style = style
		var m := HumanMesh.new()
		m.p = p
		m.j = HumanSkeleton.joints(p)
		m._build()
		var front := m._jaw_start + m._jaw_columns / 2
		var forehead := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.74)
		var bridge := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.54)
		check_eq(m._c0[bridge * 4 + 3], 1.0, "bridge clear of fringe")
		shades.append(m._c0[forehead * 4 + 3])
	print("    forehead occlusion factors ", shades)
	check(shades[0] < shades[1] and shades[1] < shades[2], "shade follows hairline height")
	check_eq(shades[2], 1.0, "unshaded bald forehead")


func test_sparse_roots_stay_off_the_crown_and_forehead() -> void:
	const Capture := preload("res://devtools/people_five_metres.gd")
	for index: int in [0, 1, 3]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(Capture.AGE_CAST[index])
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var row := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.74)
		var top := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.992)
		var front := row + m._jaw_columns / 2
		check_eq(m._c0[front * 4 + 3], 1.0, "forehead stays bare")
		for sign_x: int in [-1, 1]:
			var flank := m._c0[(front + sign_x * 17) * 4 + 3]
			var rear := m._c0[(front + sign_x * 22) * 4 + 3]
			check(0.70 < rear and rear < flank and flank < 1.0, "roots shelter both temples towards the back")
		for i: int in m._jaw_columns:
			check_eq(m._c0[(top + i) * 4 + 3], 1.0, "crown clear of sparse roots")


func test_recessed_ear_light() -> void:
	# The concha is in shade even when the temple is bare. Keep the
	# raised fold inside it distinct from both the bowl and the outer rim.
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	for style: int in [BodyParams.HAIR_BALD, BodyParams.HAIR_CURLY]:
		p.hair_style = style
		var m := HumanMesh.new()
		m.p = p
		m._ear(1.0)
		m._ear(-1.0)
		for ear: int in m._ear_roots:
			var rim := m._c0[4 * (ear + 24 + 5) + 3]
			var ridge := m._c0[4 * (ear + 48 + 5) + 3]
			var bowl := m._c0[4 * (ear + 48 + 10) + 3]
			var canal := m._c0[4 * (ear + 60) + 3]
			check(canal > 0.0 and canal < bowl and bowl < 0.25, "canal and inner bowl in shade")
			check(ridge > 1.5 * bowl and ridge < rim and rim == 1.0, "light reaches the raised folds")


func test_upper_ear_turns_in_toward_the_temple() -> void:
	for kind: String in ["child", "female", "male", "elder"]:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		for side: float in [-1.0, 1.0]:
			var m := HumanMesh.new()
			m.p = p
			m._ear(side)
			# Compare the upper and rear arc of the rolled outer rim,
			# scaled to a 230 mm head. Its widest part is below the tip.
			var rim := 24
			var top := side * m._v[rim + 3].x
			var upper := side * m._v[rim + 4].x
			var middle := side * m._v[rim + 5].x
			var back := side * m._v[rim + 6].x
			var mm := 230.0 / p.head_h
			check_near((maxf(middle, back) - top) * mm, 5.5, 2.0, "tip rolls toward the temple")
			check((middle - upper) * mm > 2.0, "upper rim curves inward")
			check(absf(middle - back) * mm < 1.0, "two samples form the broad rear arc")


func test_ear_bowl_and_tragus() -> void:
	for kind: String in ["child", "female", "male", "elder"]:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		# Millimetres on a 230 mm head. Ring four bounds the concha,
		# with its front sample at the tragus and the cap in the canal.
		var mm := 230.0 / p.head_h
		for side: float in [-1.0, 1.0]:
			var m := HumanMesh.new()
			m.p = p
			m._ear(side)
			if not check_eq(m._v.size(), 61, "five contours and a canal"):
				continue
			check_eq(m._idx.size(), 108 * 3, "unchanged ear triangle budget")
			var canal := m._v[60]
			var span := (canal.z - m._v[48 + 6].z) * mm
			check(span > 7.0 and span < 8.5, "posterior fold stays clear of the outer groove")
			var tragus := (m._v[48] - canal) * mm
			check(absf(tragus.y) < 1.0 and tragus.z > 3.0, "tragus in front of the opening")
			var axis := Vector3(side, -0.12, 0.37).normalized()
			var relief := axis.dot(m._v[48 + 8] - m._v[48 + 10]) * mm
			check(relief > 1.9 and relief < 3.1, "antitragus stands above the notch")
			# Check the last strip and its cap on both mirrored ears.
			var outward := Vector3(side, 0.0, 0.37)
			for i: int in range(3 * 24 * 3, m._idx.size(), 3):
				var a := m._v[m._idx[i]]
				var b := m._v[m._idx[i + 1]]
				var c := m._v[m._idx[i + 2]]
				check((c - a).cross(b - a).dot(outward) > 0.0, "bowl faces out")


func test_shadow_tracks_the_back_of_the_ear() -> void:
	for kind: String in ["child", "female", "male", "elder"]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var hs := m.p.head_h / 0.23
		var section := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.469)
		for root: int in m._ear_roots:
			var edge := m._v[root + 12 + 6]
			var trough := 1.0
			var depth := 0.0
			for i: int in range(section, section + m._jaw_columns):
				var v := m._v[i]
				if v.x * edge.x <= 0.0 or v.z > edge.z + 0.014 * hs:
					continue
				var light := m._c0[4 * i + 3]
				if v.z < edge.z - 0.022 * hs:
					check_eq(light, 1.0, "ear shadow clears the nape")
				if light < trough:
					trough = light
					depth = (v.z - edge.z) / hs
			check(trough >= 0.49 and trough < 0.80, "partial shelter behind each ear")
			check(absf(depth) < 0.012, "shelter follows the rolled edge")
			var underside := m._c0[4 * (root + 6) + 3]
			var lip := m._c0[4 * (root + 12 + 6) + 3]
			check(underside > 0.0 and underside < 0.6 * lip, "rim turns into shade at its root")


func test_ear_lobe_shades_only_the_attachment() -> void:
	for kind: String in ["child", "female", "male", "elder"]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var row := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.320)
		check_eq(m._ear_roots.size(), 2, "both ears present")
		# The near shader uses the separate ear chart for transmission.
		if m._ear_roots.size() != 2:
			continue
		var correct_chart := true
		for i: int in m._v.size():
			if m._c0[4 * i] == HumanMesh.PART_HEAD:
				var ear_chart := m._c0[4 * i + 2] > 0.5
				correct_chart = correct_chart and ear_chart == (i >= m._ear_roots[0])
		check(correct_chart, "only ears transmit through the rim")
		for ear: int in m._ear_roots:
			# Find the skin sample just below the lowest point of the rim.
			var lobe := m._v[ear + 12 + 9]
			var nearest := row
			for i: int in range(row + 1, row + m._jaw_columns):
				if m._v[i].distance_squared_to(lobe) < m._v[nearest].distance_squared_to(lobe):
					nearest = i
			var contact := m._c0[nearest * 4 + 3]
			check(contact > 0.45 and contact < 0.80, "soft contact under lobe")
			check(m._c0[(nearest - m._jaw_columns) * 4 + 3] > contact, "shadow fades below ear")
			check(m._c0[(nearest - 3 * m._jaw_columns) * 4 + 3] > 0.95, "lower jaw stays clear")
			for offset: int in [-2, 2]:
				check(m._c0[(nearest + offset) * 4 + 3] > 0.95, "cheek and nape stay clear")


func test_profile_crease_rejects_a_shadow_slope() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(5, 7, false, Image.FORMAT_RGB8)
	var centre := Vector2i(2, 3)
	patch.fill(Color.BLACK)
	check_eq(Capture.profile_crease(patch, centre), Vector2.ZERO, "black control")
	patch.fill_rect(Rect2i(1, 0, 3, 4), Color8(120, 120, 120))
	patch.fill_rect(Rect2i(1, 4, 3, 3), Color8(80, 80, 80))
	var step := Capture.profile_crease(patch, centre)
	check_near(step.x, 0.20, 0.001, "one flank is brighter")
	check_eq(step.y, 0.0, "no lip below the step")
	patch.fill_rect(Rect2i(1, 2, 3, 1), Color8(60, 60, 60))
	var dip := Capture.profile_crease(patch, centre)
	check_near(dip.x, 0.40, 0.001, "crease one row above centre")
	check_near(dip.y, 0.25, 0.001, "crease below both flanks")


func test_profile_mouth_needs_a_crease_inside_the_silhouette() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	check(not Capture.profile_mouth_passes(0.076, 0.032), "faded closed mouth in the shaded walk")
	check(not Capture.profile_mouth_passes(0.16, 0.0), "background showing along the silhouette")
	check(Capture.profile_mouth_passes(0.14, 0.09), "short visible crease")
	check(not Capture.profile_mouth_passes(0.24, 0.24), "heavy stripe into the cheek")


func test_lip_crease_tracks_each_corner() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(11, 9, false, Image.FORMAT_RGB8)
	var centre := Vector2i(5, 4)
	patch.fill(Color8(160, 160, 160))
	check_eq(Capture.lip_crease(patch, centre), Vector3.ZERO, "no crease")
	patch.fill_rect(Rect2i(0, 4, 11, 1), Color8(100, 100, 100))
	check_eq(Capture.lip_crease(patch, centre), Vector3(60, 60, 60), "uniform bar")
	patch.fill(Color8(160, 160, 160))
	patch.fill_rect(Rect2i(0, 2, 3, 1), Color8(120, 120, 120))
	patch.fill_rect(Rect2i(4, 4, 3, 1), Color8(100, 100, 100))
	patch.set_pixel(10, 6, Color8(130, 130, 130))
	check_eq(Capture.lip_crease(patch, centre), Vector3(40, 60, 10), "independent rows and partial coverage")


func test_walking_lip_crease_keeps_both_tapered_corners() -> void:
	const Street = preload("res://devtools/people_street_profile.gd")
	for side: int in [0, 2]:
		var dip := Vector3(16, 27, 16)
		check(Street.walker_rest_passes(dip), "visible seam")
		check(not Street.walker_rest_passes(dip * 0.5), "faded lips")
		check(not Street.walker_rest_passes(dip * 2.0), "heavy seam")
		dip[side] = 12.5
		check(not Street.walker_rest_passes(dip), "pursed corner")
		dip[side] = 25.0
		check(not Street.walker_rest_passes(dip), "bar into cheek")


func test_nape_shadow_uses_crown_as_local_reference() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(32, 40, false, Image.FORMAT_RGB8)
	var origin := Vector2i(4, 26)
	image.fill(Color.BLACK)
	check_eq(Capture.nape_shadow(image, origin), 0.0, "missing crown cannot count as shelter")
	image.fill(Color8(160, 160, 160))
	check_eq(Capture.nape_shadow(image, origin), 0.0, "flat illumination")
	image.fill_rect(Rect2i(0, 20, 32, 20), Color8(120, 120, 120))
	check_eq(Capture.nape_shadow(image, origin), 0.25, "lower locks receive less light")
	image.set_pixelv(origin + Vector2i(-3, -3), Color.WHITE)
	check_eq(Capture.nape_shadow(image, origin), 0.25, "one bright corner cannot move the median")


func test_hair_sample_separates_brightness_from_blue_cast() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(5, 5, false, Image.FORMAT_RGB8)
	var centre := Vector2i(2, 2)
	patch.fill(Color.BLACK)
	check_eq(Capture.hair_sample(patch, centre), Vector2.ZERO, "unlit control")
	patch.fill(Color.RED)
	patch.fill_rect(Rect2i(1, 1, 3, 3), Color8(80, 80, 80))
	check(Capture.hair_sample(patch, centre).is_equal_approx(Vector2(0, 80)), "neutral shade")
	for level: int in [40, 80]:
		patch.fill_rect(Rect2i(1, 1, 3, 3), Color8(level, level * 2, level * 3))
		var sample := Capture.hair_sample(patch, centre)
		check_near(sample.x, 1.0 / 3, 0.001, "same cast at either exposure")
		check_near(sample.y, 1.815 * level, 0.01, "retain luma")
	patch.set_pixel(1, 1, Color8(240, 160, 80))
	check_near(Capture.hair_sample(patch, centre).x, 7.0 / 27, 0.001, "include the corner")


func test_glance_keeps_the_five_walkers_apart() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	check_eq(Capture.GLANCE_YAWS.size(), 5, "retain the full cast")
	check_eq(Capture.GLANCE_YAWS[0], 0.26, "retain the tracked path")
	var roots := PackedVector3Array()
	var steps := PackedVector3Array()
	for yaw: float in Capture.GLANCE_YAWS:
		roots.append(Vector3((roots.size() - 2) * Capture.WALK_SPACING, 0, 0))
		steps.append(Vector3(sin(yaw), 0, cos(yaw)) * Capture.WALK_SPEED / 60.0)
	var nearest := INF
	for tick: int in 120:
		for i: int in roots.size():
			roots[i] += steps[i]
			for j: int in i:
				nearest = minf(nearest, roots[i].distance_to(roots[j]))
	check(nearest >= 0.60, "allow 30 cm per walker throughout the glance, measured %.3f m" % nearest)


func test_lid_contrast_rejects_merged_shadows() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var strip := Image.create(3, 10, false, Image.FORMAT_RGB8)
	strip.fill(Color8(180, 180, 180))
	strip.fill_rect(Rect2i(0, 2, 3, 6), Color8(80, 80, 80))
	check(is_zero_approx(Capture.lid_contrast(strip, 1, 8)), "one shadow has no ridge")
	strip.fill_rect(Rect2i(0, 4, 3, 2), Color8(95, 95, 95))
	check(is_equal_approx(Capture.lid_contrast(strip, 1, 8), 15.0), "lit lid between lash and brow")


func test_temple_step_measures_brightness_and_tint_separately() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(6, 8, false, Image.FORMAT_RGB8)
	var patch := Rect2i(1, 1, 4, 6)
	image.fill(Color.WHITE)
	image.fill_rect(patch, Color8(70, 70, 70))
	check_eq(Capture.temple_step(image, patch), Vector2.ZERO, "ignore bright surroundings")
	image.set_pixel(1, 3, Color8(110, 110, 110))
	check_eq(Capture.temple_step(image, patch), Vector2(10, 0), "average within a row")
	image.fill_rect(patch, Color8(70, 70, 70))
	image.fill_rect(Rect2i(1, 4, 4, 2), Color8(76, 65, 80))
	check_eq(Capture.temple_step(image, patch), Vector2(0, 4), "tint seam with equal rounded brightness")
	image.fill_rect(Rect2i(1, 6, 4, 1), Color8(58, 58, 58))
	check_eq(Capture.temple_step(image, patch), Vector2(12, 4), "include the last row and dark edges")


func test_cheek_transition_separates_soft_light_from_flat_skin() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var strip := Image.create(8, 3, false, Image.FORMAT_RGB8)
	var start := Vector2i(0, 1)
	strip.fill(Color.BLACK)
	check_eq(Capture.cheek_transition(strip, start, 8), Vector2.ZERO, "black control")
	for value: int in [80, 200]:
		strip.fill(Color8(value, value, value))
		check_eq(Capture.cheek_transition(strip, start, 8), Vector2.ZERO, "no contrast")
		var half := value >> 1
		strip.fill_rect(Rect2i(4, 0, 4, 3), Color8(half, half, half))
		check_eq(Capture.cheek_transition(strip, start, 8), Vector2(0.5, 0.5), "hard edge")
		for x: int in range(2, 6):
			var level := value - (x - 1) * value / 10
			strip.fill_rect(Rect2i(x, 0, 1, 3), Color8(level, level, level))
		var soft := Capture.cheek_transition(strip, start, 8)
		check(soft.is_equal_approx(Vector2(0.2, 0.5)), "a soft edge retains the same overall contrast")


func test_nasal_planes_ignore_gradients() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(18, 4, false, Image.FORMAT_L8)
	var ridge := Vector2i(8, 0)
	image.fill(Color.BLACK)
	check_eq(Capture.nasal_planes(image, ridge), Vector2.ZERO, "unlit face")
	image.fill(Color8(122, 122, 122))
	image.fill_rect(Rect2i(4, 0, 10, 4), Color8(100, 100, 100))
	check_eq(Capture.nasal_planes(image, ridge), Vector2.ZERO, "a single shadow lacks a ridge")
	for i: int in 5:
		var n := 100 + 10 * i
		image.fill_rect(Rect2i(i * 4, 0, 2, 4), Color8(n, n, n))
	check_eq(Capture.nasal_planes(image, ridge), Vector2.ZERO, "linear falloff")
	image.fill_rect(Rect2i(4, 0, 2, 4), Color8(99, 99, 99))
	var left := Capture.nasal_planes(image, ridge)
	check(left.is_equal_approx(Vector2(0.1, 0.0)), "one visible wall")
	image.fill_rect(Rect2i(12, 0, 2, 4), Color8(104, 104, 104))
	check(Capture.nasal_planes(image, ridge).is_equal_approx(Vector2(0.1, 0.2)), "independent planes")


func test_under_tip_shadow_tracks_the_centre() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(16, 16, false, Image.FORMAT_RGB8)
	var centre := Vector2i(8, 8)
	image.fill(Color.BLACK)
	check_eq(Capture.tip_shadow(image, centre), 0.0, "unlit tip")
	image.fill(Color8(160, 160, 160))
	check_eq(Capture.tip_shadow(image, centre), 0.0, "flat tip")
	image.fill_rect(Rect2i(7, 8, 3, 2), Color8(120, 120, 120))
	check_eq(Capture.tip_shadow(image, centre), 0.25, "local shelter")
	image.fill_rect(Rect2i(5, 8, 2, 2), Color.BLACK)
	check_eq(Capture.tip_shadow(image, centre), 0.25, "exclude the wing")


func test_nose_separation_requires_two_shadows() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(6, 7, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 5)
	image.fill(Color.BLACK)
	check_eq(Capture.nose_separation(image, centre), 0.0, "unlit tip")
	for value: int in [80, 200]:
		var half := value >> 1
		var mid := value - (value >> 2)
		image.fill(Color8(value, value, value))
		image.fill_rect(Rect2i(0, 5, 6, 2), Color8(half, half, half))
		check_eq(Capture.nose_separation(image, centre), 0.0, "dark bar")
		image.fill_rect(Rect2i(2, 5, 2, 2), Color8(mid, mid, mid))
		check_eq(Capture.nose_separation(image, centre), 0.25, "lit septum between two wings")
		image.fill_rect(Rect2i(4, 5, 2, 2), Color8(value, value, value))
		check_eq(Capture.nose_separation(image, centre), 0.0, "one shadow cannot suggest a pair")


func test_nose_wing_and_lip_contours() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var low := Vector3.INF
	var high := -Vector3.INF
	for id: int in range(1, 17):
		p.seed = id
		var m := HumanMesh.new()
		m.p = p
		m.j = HumanSkeleton.joints(p)
		m._trunk(52)
		var n := m._normals()
		var front := m._jaw_start + m._jaw_columns / 2
		var tip := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.363)
		var wing := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.335)
		var base := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.320)
		var upper := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.215)
		var lower := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.177)
		var chin := front + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.085)
		# First lateral sample lies on the lip bow, second under the wing,
		# third on its outer edge where the underside turns into cheek.
		for side: int in [-1, 1]:
			check(n[base + 3 * side].y > -0.40, "underside shadow tapers before the cheek")
			var profile := Vector3(
				m._v[tip].z - m._v[wing + 2 * side].z,
				m._v[upper].z - m._v[upper + side].z,
				m._v[chin].z - m._v[lower].z
			) * (230.0 / p.head_h)
			low = low.min(profile)
			high = high.max(profile)
	print("    wing setback, upper lip roll and chin projection in mm ", low, " to ", high)
	check(low.x > 6.0 and high.x < 13.0, "both wings sit behind the rounded tip")
	check(low.y > 0.1 and high.y < 1.0, "upper lip curves out between the philtrum ridges")
	check(low.z < -2.0 and high.z > 1.0, "chin can lead or trail the lower lip")


func test_pan_tracks_a_moving_edge() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var previous := Image.create(5, 2, false, Image.FORMAT_RGB8)
	var current := Image.create(5, 2, false, Image.FORMAT_RGB8)
	previous.fill_rect(Rect2i(3, 0, 2, 2), Color.WHITE)
	current.fill_rect(Rect2i(2, 0, 3, 2), Color.WHITE)
	var patch := Rect2i(0, 0, 4, 2)
	check(Capture.pan_stats(previous, current, patch) == Vector2.ZERO, "one pixel of travel cancels")
	current.set_pixel(2, 1, Color8(252, 252, 252))
	current.set_pixel(1, 0, Color8(4, 4, 4))
	check_eq(Capture.pan_stats(previous, current, patch), Vector2(25, 4), "peak and sum of squares stay distinct")


func test_silver_beard_retains_colour_separation() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(5, 9, false, Image.FORMAT_RGB8)
	var patch := Rect2i(1, 1, 3, 7)
	image.fill(Color8(140, 120, 100))
	check_eq(Capture.silver_edge(image, patch), Vector2.ZERO, "bare skin")
	image.fill_rect(Rect2i(1, 4, 3, 4), Color8(170, 170, 170))
	check_eq(Capture.silver_edge(image, patch), Vector2(40, 40), "hard edge")
	for y: int in range(3, 6):
		image.fill_rect(Rect2i(1, y, 3, 1), Color8(140, 120, 100 + 10 * (y - 2)))
	check_eq(Capture.silver_edge(image, patch), Vector2(10, 40), "taper to lighter hair")
	image.fill_rect(Rect2i(1, 6, 3, 2), Color8(50, 50, 50))
	check_eq(Capture.silver_edge(image, patch), Vector2(10, 40), "shadow under the cheek")


func test_profile_corner_fades_into_the_cheek() -> void:
	const Profile = preload("res://devtools/people_hair_profile.gd")
	var image := Image.create(12, 12, false, Image.FORMAT_RGB8)
	var at := Vector2i(4, 3)
	image.fill(Color.BLACK)
	check(not Profile.corner_passes(Profile.profile_corner(image, at)), "missing cheek")
	for level: int in [60, 120]:
		image.fill(Color8(level, level, level))
		image.set_pixelv(at, Color.BLACK)
		check(not Profile.corner_passes(Profile.profile_corner(image, at)), "one dark pixel")
		image.fill_rect(Rect2i(at, Vector2i(3, 2)), Color.BLACK)
		check(not Profile.corner_passes(Profile.profile_corner(image, at)), "blocked corner")
		var shade := level * 3 / 4
		image.fill_rect(Rect2i(at, Vector2i(3, 2)), Color8(shade, shade, shade))
		var contrast := Profile.profile_corner(image, at)
		check_near(contrast, 0.25, 0.001, "same shade across exposure")
		check(Profile.corner_passes(contrast), "visible corner")


func test_profile_beard_needs_a_gradual_drop_and_density() -> void:
	const Profile = preload("res://devtools/people_hair_profile.gd")
	var image := Image.create(30, 24, false, Image.FORMAT_RGB8)
	var eye := Vector2i(2, 1)
	for width: int in [1, 4]:
		for x: int in 10:
			var v := 90 + mini(x, width) * 40 / width
			image.fill_rect(Rect2i(17 + x, 16, 1, 6), Color8(v, v, v))
		var edge := Profile.profile_beard(image, eye)
		check_eq(edge, Vector2(40 / width, 40), "scan from the bright right cheek")
		check_eq(Profile.beard_passes(edge), width == 4, "reject a single step")
	check(not Profile.beard_passes(Vector2(3, 12)), "reject washed-out hair")


func test_beard_edge_distinguishes_a_taper_from_missing_hair() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(6, 3, false, Image.FORMAT_RGB8)
	var patch := Rect2i(1, 1, 4, 2)
	image.fill_rect(patch, Color8(150, 150, 150))
	check_eq(Capture.beard_edge(image, patch), Vector2.ZERO, "missing hair loses all contrast")
	image.fill_rect(Rect2i(3, 1, 2, 2), Color8(90, 90, 90))
	check_eq(Capture.beard_edge(image, patch), Vector2(60, 60), "abrupt boundary")
	for y: int in range(1, 3):
		image.set_pixel(2, y, Color8(130, 130, 130))
		image.set_pixel(3, y, Color8(110, 110, 110))
		check_eq(Capture.beard_edge(image, patch), Vector2(60 - 20 * y, 60), "mean step falls at fixed contrast")


func test_gaze_contrast_needs_a_distinct_pair() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(6, 5, false, Image.FORMAT_RGB8)
	patch.fill(Color.BLACK)
	patch.fill_rect(Rect2i(0, 0, 6, 1), Color8(80, 80, 80))
	patch.fill_rect(Rect2i(1, 0, 2, 1), Color.BLACK)
	check_eq(Capture.gaze_contrast(patch, Vector2i.ZERO), 0.0, "unlit cheek")
	patch.fill_rect(Rect2i(0, 4, 6, 1), Color8(160, 160, 160))
	check_eq(Capture.gaze_contrast(patch, Vector2i.ZERO), 0.5, "off-centre pupil")
	patch.fill_rect(Rect2i(0, 0, 6, 1), Color8(80, 80, 80))
	check_eq(Capture.gaze_contrast(patch, Vector2i.ZERO), 0.0, "flat dark bar")
	patch.set_pixel(0, 0, Color.BLACK)
	patch.set_pixel(5, 0, Color.BLACK)
	check_eq(Capture.gaze_contrast(patch, Vector2i.ZERO), 0.125, "separate corners cannot form the pair")


func test_eye_shadow_distinguishes_taper_from_pupil_fade() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(11, 8, false, Image.FORMAT_RGB8)
	var centre := Vector2i(5, 2)
	for value: int in [80, 200]:
		patch.fill(Color8(value, value, value))
		check_eq(Capture.eye_shadow(patch, centre), Vector2.ZERO, "no shadow on a flat patch")
		patch.fill_rect(Rect2i(4, 2, 3, 1), Color.BLACK)
		check_eq(Capture.eye_shadow(patch, centre), Vector2(1, 0), "isolated pupil")
		var half := value >> 1
		patch.fill_rect(Rect2i(0, 0, 11, 1), Color8(half, half, half))
		check_eq(Capture.eye_shadow(patch, centre), Vector2(1, 0.5), "taper preserves the dark centre")
		patch.fill_rect(Rect2i(4, 2, 3, 1), Color8(half, half, half))
		check_eq(Capture.eye_shadow(patch, centre), Vector2(0.5, 1), "faded centre loses the gaze")


func test_lower_lid_shadow_uses_a_fixed_row_and_local_cheek() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(7, 8, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 1)
	patch.fill(Color.BLACK)
	check_eq(Capture.lower_lid_shadow(patch, centre), Vector2.ZERO, "no light")
	for value: int in [80, 200]:
		patch.fill(Color8(value, value, value))
		check_eq(Capture.lower_lid_shadow(patch, centre), Vector2.ZERO, "missing eye")
		var core := value >> 2
		var lid := value - core
		patch.fill_rect(Rect2i(0, 2, 7, 1), Color8(core, core, core))
		patch.fill_rect(Rect2i(0, 3, 7, 1), Color8(lid, lid, lid))
		var expected := Vector2(1.0 / 3.0, 0.75)
		check_eq(Capture.lower_lid_shadow(patch, centre), expected, "normalise to the eye and cheek")
		patch.fill_rect(Rect2i(0, 1, 7, 1), Color8(core, core, core))
		check_eq(Capture.lower_lid_shadow(patch, centre), expected, "tied lash rows leave the sample fixed")


func test_lower_lid_step_measures_the_return_to_skin() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(7, 7, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 1)
	patch.fill(Color.BLACK)
	check_eq(Capture.lower_lid_step(patch, centre), 0.0, "unlit cheek")
	for value: int in [80, 200]:
		patch.fill(Color8(value, value, value))
		var half := value >> 1
		patch.fill_rect(Rect2i(1, 2, 5, 2), Color8(half, half, half))
		check_eq(Capture.lower_lid_step(patch, centre), 0.5, "ignore the upper edge")
		var mid := value - (value >> 2)
		patch.fill_rect(Rect2i(1, 4, 5, 1), Color8(mid, mid, mid))
		check_eq(Capture.lower_lid_step(patch, centre), 0.25, "same iris with a softer transition")


func test_eye_band_needs_adjacent_rows_and_columns() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(7, 8, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 2)
	patch.fill(Color.BLACK)
	check_eq(Capture.eye_band(patch, centre), Vector2.ZERO, "unlit cheek")
	for value: int in [80, 200]:
		var skin := Color8(value, value, value)
		var half := value >> 1
		var shadow := Color8(half, half, half)
		patch.fill(skin)
		patch.fill_rect(Rect2i(2, 4, 3, 1), shadow)
		check_eq(Capture.eye_band(patch, centre), Vector2(0.25, 0), "one thin line fades across two rows")
		patch.fill_rect(Rect2i(2, 3, 3, 1), shadow)
		check_eq(Capture.eye_band(patch, centre), Vector2(0.5, 3), "stable moving eye")
		patch.fill_rect(Rect2i(0, 0, 7, 1), shadow)
		patch.fill_rect(Rect2i(0, 3, 1, 2), shadow)
		check_eq(Capture.eye_band(patch, centre), Vector2(0.5, 3), "ignore the brow and a separate dot")


func test_walker_brow_shades_only_the_inner_lid() -> void:
	const Capture = preload("res://devtools/people_street_profile.gd")
	var patch := Image.create(9, 9, false, Image.FORMAT_RGB8)
	var eye := Vector2i(4, 3)
	for side: int in [-1, 1]:
		patch.fill(Color8(200, 200, 200))
		patch.fill_rect(Rect2i(0, 0, 9, 2), Color8(180, 180, 180))
		patch.fill_rect(Rect2i(3, 2, 3, 3), Color8(100, 100, 100))
		check(not Capture.walker_eye_passes(patch, eye, side), "isolated dark pupil")
		var inner := Rect2i(3 + side * 3, 0, 3, 2)
		patch.fill_rect(inner, Color8(150, 150, 150))
		check(Capture.walker_eye_passes(patch, eye, side), "shadow toward the nose")
		check(not Capture.walker_eye_passes(patch, eye, -side), "wrong edge")
		patch.fill_rect(Rect2i(0, 0, 9, 2), Color8(150, 150, 150))
		check(not Capture.walker_eye_passes(patch, eye, side), "uniform dark band")
		patch.fill_rect(Rect2i(0, 0, 9, 2), Color8(180, 180, 180))
		patch.fill_rect(inner, Color8(150, 150, 150))
		patch.fill_rect(Rect2i(3, 2, 3, 3), Color8(200, 200, 200))
		check(not Capture.walker_eye_passes(patch, eye, side), "missing pupil")
	patch.fill(Color.BLACK)
	check(not Capture.walker_eye_passes(patch, eye, 1), "unlit cheek")


func test_brow_shadow_uses_paired_rows_and_local_skin() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(3, 12, false, Image.FORMAT_RGB8)
	var eye := Vector2i(1, 11)
	patch.fill(Color.BLACK)
	check_eq(Capture.brow_shadow(patch, eye), 0.0, "black surround is safe")
	for value: int in [80, 200]:
		patch.fill(Color8(value, value, value))
		patch.fill_rect(Rect2i(0, 9, 3, 3), Color.BLACK)
		check_eq(Capture.brow_shadow(patch, eye), 0.0, "exclude the lashes")
		var half := value >> 1
		var shadow := Color8(half, half, half)
		patch.fill_rect(Rect2i(0, 7, 3, 1), shadow)
		check_eq(Capture.brow_shadow(patch, eye), 0.25, "single row cannot dominate")
		patch.fill_rect(Rect2i(0, 8, 3, 1), shadow)
		check_eq(Capture.brow_shadow(patch, eye), 0.5, "two rows under varying light")
		patch.fill_rect(Rect2i(0, 9, 3, 1), shadow)
		check_eq(Capture.brow_profile(patch, eye).y, 0.0, "inner shadow merges with lid")
		patch.fill_rect(Rect2i(0, 9, 3, 1), Color8(value, value, value))
		check_eq(Capture.brow_profile(patch, eye).y, 0.5, "exposed skin between brow and lid")


func test_outer_brow_tracks_the_weaker_side_during_a_pan() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(820, 284, false, Image.FORMAT_RGB8)
	patch.fill(Color8(160, 160, 160))
	# Frame six shifts both eyes to the left. The right eye sits
	# one pixel lower and has the shallower shadow at its outer end.
	patch.fill_rect(Rect2i(784, 278, 5, 2), Color8(80, 80, 80))
	patch.fill_rect(Rect2i(803, 279, 5, 2), Color8(120, 120, 120))
	check_eq(Capture._arch_minima(patch, 6), Vector2(0.25, 0.25), "both brows follow the pan")
	patch.fill_rect(Rect2i(786, 280, 3, 1), Color8(80, 80, 80))
	check_eq(Capture._arch_minima(patch, 6), Vector2(0.25, 0.0), "left brow touches the lid")
	patch.fill_rect(Rect2i(805, 279, 3, 2), Color8(160, 160, 160))
	check_eq(Capture._arch_minima(patch, 6).x, 0.0, "right outer arch lost")


func test_lid_contrast_normalizes_for_exposure() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(7, 16, false, Image.FORMAT_RGB8)
	patch.fill(Color.BLACK)
	check(is_zero_approx(Capture.relative_lid_contrast(patch, 3, 10)), "black surround is safe")
	for scale: int in [1, 2]:
		var skin := 100 * scale
		var lid := 70 * scale
		patch.fill(Color8(skin, skin, skin))
		patch.fill_rect(Rect2i(2, 2, 3, 10), Color8(60 * scale, 60 * scale, 60 * scale))
		patch.fill_rect(Rect2i(2, 5, 3, 1), Color8(lid, lid, lid))
		check(is_equal_approx(Capture.relative_lid_contrast(patch, 3, 10), 0.1), "ridge stays 10% of skin")


func test_facial_weights_follow_the_current_row() -> void:
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(BodyParams.canonical("elder"))
	m.j = HumanSkeleton.joints(m.p)
	m._trunk(52)
	for height: float in [0.196, 0.49, 0.215, 0.577, 0.177, 0.39]:
		var expected := m._head_r(0.28, 0.96, height, true)
		# A hair query can update the skull section without evaluating
		# any features. The next beard or skin sample must still agree.
		m._head_r(0.0, 1.0, 0.34, true)
		m._head_r(0.0, 1.0, height, false)
		check_eq(m._head_r(0.28, 0.96, height, true), expected, "skin after skull query")
		m._head_r(0.0, 1.0, 0.7, false)
		check_eq(m._head_r(0.28, 0.96, height, true), expected, "reuse after hair query")


func test_reused_head_radii_match_direct_profile() -> void:
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(BodyParams.canonical("male"))
	m.j = HumanSkeleton.joints(m.p)
	m._trunk(52)
	var centre_z := -0.012 * m.p.height / 1.75
	var worst := 0.0
	for row: int in HumanMesh.HEAD_LEVELS.size():
		var level: float = HumanMesh.HEAD_LEVELS[row]
		var start := m._jaw_start + row * m._jaw_columns
		for i: int in range(m._jaw_columns / 2 + 1, m._jaw_columns):
			var angle := HumanMesh._theta(i, m._jaw_columns)
			var expected := m._face_r(cos(angle), sin(angle), level)
			var point := m._v[start + i]
			var measured := Vector2(point.x, point.z - centre_z).length()
			worst = maxf(worst, absf(measured - expected))
	check(worst < 0.000001, "reused radii match the direct solve to a micrometre")


func test_diffuse_scalp_profile_rejects_a_flat_patch_or_seam() -> void:
	const Capture := preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(26, 11, false, Image.FORMAT_RGB8)
	var start := Vector2i.ONE
	patch.fill(Color.BLACK)
	check(not Capture.scalp_passes(Capture.scalp_profile(patch, start)), "blank frame")
	for x: int in 24:
		var value := 120 - x / 2
		patch.fill_rect(Rect2i(x + 1, 1, 1, 9), Color8(value, value, value))
	var profile := Capture.scalp_profile(patch, start)
	check_eq(profile, Vector4(118.5, 114.5, 110.5, 1.0), "three bands and steepest step")
	check(Capture.scalp_passes(profile), "gentle roll")
	check(not Capture.scalp_passes(Vector4(120, 120, 120, 0)), "uniform skin")
	check(not Capture.scalp_passes(Vector4(120, 119, 118, 1)), "negligible falloff")
	check(not Capture.scalp_passes(Vector4(120, 110, 100, 2)), "excess shade")
	patch.fill_rect(Rect2i(13, 1, 1, 9), Color8(108, 108, 108))
	check(not Capture.scalp_passes(Capture.scalp_profile(patch, start)), "seam inside a band")


func test_hairline_variation_ignores_gradients_and_isolated_strands() -> void:
	const Capture := preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(16, 7, false, Image.FORMAT_RGB8)
	for x: int in 16:
		var value := 80 + x
		patch.fill_rect(Rect2i(x, 0, 1, 7), Color8(value, value, value))
	check_eq(Capture.hairline_variation(patch, Vector2i.ZERO), 0.0, "skull falloff")
	for x: int in [4, 9]:
		patch.fill_rect(Rect2i(x, 0, 1, 3), Color.BLACK)
	check_eq(Capture.hairline_variation(patch, Vector2i.ZERO), 0.0, "three isolated rows")
	patch.set_pixel(4, 3, Color8(70, 70, 70))
	check_eq(Capture.hairline_variation(patch, Vector2i.ZERO), 26.0, "down thirteen levels and back")


func test_tied_bands_separate_grooves_from_sheen() -> void:
	const Capture := preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(22, 6, false, Image.FORMAT_RGB8)
	patch.fill(Color.BLACK)
	var start := Vector2i.ONE
	check_eq(Capture.tied_bands(patch, start), Vector2.ZERO, "unlit locks")
	for x: int in 20:
		var value := 80 + 2 * x
		patch.fill_rect(Rect2i(x + 1, 1, 1, 4), Color8(value, value, value))
	patch.fill_rect(Rect2i(1, 1, 20, 1), Color.WHITE)
	var slope := Capture.tied_bands(patch, start)
	check_eq(slope.x, 0.0, "ignore the light gradient")
	check_near(slope.y, 112.0 / 99.0 - 1.0, 0.0001, "ignore one bright row and the edges")
	for x: int in 20:
		var value := 120 if x % 2 == 0 else 80
		patch.fill_rect(Rect2i(x + 1, 1, 1, 4), Color8(value, value, value))
	var grooves := Capture.tied_bands(patch, start)
	check_near(grooves.x, 18.0 * 40.0 / 1900.0, 0.0001, "repeated highlights across locks")
	check_near(grooves.y, 0.2, 0.0001, "grooves can still have a bright crest")


func test_temple_bands_distinguish_stripes_from_short_tufts() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(12, 10, false, Image.FORMAT_RGB8)
	var start := Vector2i.ONE
	patch.fill(Color.BLACK)
	check_eq(Capture.temple_bands(patch, start), Vector2.ZERO, "black control")
	patch.fill_rect(Rect2i(1, 1, 10, 8), Color8(100, 100, 100))
	check_eq(Capture.temple_bands(patch, start), Vector2.ZERO, "ignore dark border")
	for halves: bool in [false, true]:
		for y: int in 8:
			for x: int in 10:
				var level := 110 if ((x + 1) % 4 < 2) != (halves and y >= 4) else 90
				patch.set_pixel(x + 1, y + 1, Color8(level, level, level))
		var bands := Capture.temple_bands(patch, start)
		check_near(bands.y, 0.2, 0.001, "texture remains")
		check_near(bands.x, 0.0 if halves else 0.2, 0.001, "only full stripes survive averaging")


func test_silver_temple_tapers_without_moving_the_cut() -> void:
	var cuts: Array[HumanMesh] = []
	for blue: float in [0.32, 0.39, 0.47]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical("elder"))
		m.p.hair_style = BodyParams.HAIR_SHORT
		m.p.hair_color = Color(0.50, 0.49, blue)
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		if not cuts.is_empty():
			check(m._v == cuts[0]._v, "the same cut retains its silhouette")
		cuts.append(m)
	# Between the forelock and each sideburn, negative UV.y reveals skin.
	for col: int in [5, 17]:
		var root := 44 + col
		var partial := -cuts[1]._uv[root].y
		var silver := -cuts[2]._uv[root].y
		check(cuts[0]._uv[root].y >= 0.0, "pigmented roots stay dense")
		check(0.05 < partial and partial < silver - 0.05, "silvering softens the roots gradually")
		check(silver > 0.30 and cuts[2]._uv[5 * 44 + col].y >= 0.0, "temple taper ends below the crown")


func test_dark_temple_thins_below_the_crown() -> void:
	for age: float in [30.0, 47.5, 65.0]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical("elder"))
		m.p.hair_style = BodyParams.HAIR_SHORT
		m.p.hair_color = BodyParams.HAIR_COLORS[0]
		m.p.age = age
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		for col: int in [5, 17]:
			var skin := maxf(0.0, -m._uv[44 + col].y)
			if age == 30.0:
				check(skin == 0.0, "young dark roots cover the temple")
			elif age == 47.5:
				check(skin > 0.14 and skin < 0.27, "some skin shows at middle age")
			else:
				check(skin > 0.31 and skin < 0.49, "dark tips still partially cover older temples")
			check(m._uv[5 * 44 + col].y >= 0.0, "full coverage above the temple")


func test_bald_temple_and_ear_profile() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	var widths: Array[float] = []
	for seed_id: int in [43, 52, 119, 442, 942]:
		p.seed = seed_id
		p.hair_style = BodyParams.HAIR_BALD
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		# Check the mid-band on both sides and at the nape. Negative
		# UV.y sets the minimum skin fraction on the balding scalp.
		var row := 3 * 44
		for i: int in [0, 22]:
			var temple := -m._uv[row + i].y
			check(temple > 0.65 and temple < 0.9, "skin shows above the ear")
		var nape := -m._uv[row + 33].y
		check(nape > 0.05 and nape < 0.25, "denser hair at the nape")
		var start := m._v.size()
		m._ear(1.0)
		var width := (m._v[start + 12].z - m._v[start + 18].z) * 230.0 / p.head_h
		widths.append(width)
	check(widths.min() > 27.0 and widths.max() < 33.0, "plausible ear width on a 230 mm head")
	check(widths.max() - widths.min() > 2.5, "ear outline varies on a fixed skull")


# Cross each face ring at a fixed lateral distance, then interpolate
# between those crossings using their actual heights on a 230 mm head.
func _face_depth_mm(m: HumanMesh, x_mm: float, y_mm: float) -> float:
	var scale := 230.0 / m.p.head_h
	var x := x_mm / scale
	var y := m.p.eye_y + y_mm / scale
	var previous := Vector3.INF
	for row: int in HumanMesh.HEAD_LEVELS.size():
		var start := m._jaw_start + row * m._jaw_columns
		for i: int in range(start + m._jaw_columns / 2, start, -1):
			var a := m._v[i]
			var b := m._v[i - 1]
			if a.x <= x and x < b.x:
				var point := a.lerp(b, inverse_lerp(a.x, b.x, x))
				if previous.y <= y and y < point.y:
					return scale * lerpf(previous.z, point.z, inverse_lerp(previous.y, point.y, y))
				previous = point
				break
	return NAN


# At 44 mm on the 230 mm reference head the neutral hm08 outer lid
# faces slightly down. Permit a softer roll, without tipping the whole
# corner into the skylight. Sample the same rest UV on different heads.
func test_outer_lid_at_eye_height() -> void:
	const U := 44.0 / 230.0
	for kind: String in ["male", "female", "elder"]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var normals := m._normals()
		var start := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.503)
		var tilt := NAN
		for i: int in range(start + m._jaw_columns / 2, start, -1):
			if m._uv[i].x <= U and U < m._uv[i - 1].x:
				var t := inverse_lerp(m._uv[i].x, m._uv[i - 1].x, U)
				tilt = normals[i].lerp(normals[i - 1], t).normalized().y
				break
		check(absf(tilt) < 0.18, "%s outer lid normal y %.3f" % [kind, tilt])


func test_nasal_bridge_relief_into_the_brow() -> void:
	const SEEDS := [3228521558039840543, 119, 51, 442]
	var total := Vector3.ZERO
	for seed_id: int in SEEDS:
		var p := BodyParams.from_identity(BodyParams.canonical("male" if seed_id % 2 else "female"))
		p.seed = seed_id
		var younger := 0.0
		for age: int in [32, 68]:
			p.age = age
			var m := HumanMesh.new()
			m.p = p
			m.j = HumanSkeleton.joints(p)
			m._trunk(52)
			# From just off centre to the inner wall of the socket, on
			# a 230 mm head. Keep skull and nose identity fixed across ages.
			var root := _face_depth_mm(m, 1, 0) - _face_depth_mm(m, 12, 0)
			if age == 32:
				younger = root
				continue
			check(root - younger > 1.0 and root - younger < 3.5, "modest increase in root relief")
			total += Vector3(
				_face_depth_mm(m, 1, 10) - _face_depth_mm(m, 12, 10),
				root,
				_face_depth_mm(m, 1, -12) - _face_depth_mm(m, 12, -12))
	var mean := total / SEEDS.size()
	print("    nasal relief above, at and below the eye line in mm ", mean)
	check(mean.x > 2.0 and mean.x < 5.0, "the bridge blends into the brow")
	check(mean.y > 5.5 and mean.y < 9.0, "bridge projects between the eyes")
	check(mean.z > mean.y and mean.z < 12.0, "relief increases towards the tip")


func test_cheek_recedes_below_the_arch_with_age() -> void:
	var identity := BodyParams.canonical("male")
	var previous := 0.0
	for years: int in [22, 52, 72]:
		identity.age_years = years
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var front := m._jaw_start + 26
		var row := front + 52 * HumanMesh.HEAD_LEVELS.find(0.320)
		var crest := front + 52 * HumanMesh.HEAD_LEVELS.find(0.420)
		var angle := HumanMesh._theta(15, 52)
		var skull := m._head_r(cos(angle), sin(angle), 0.320, true)
		var inset := (skull - m._v[row - 11].x / cos(angle)) * 230.0 / m.p.head_h
		var shade := m._c0[4 * (row - 11) + 3]
		if years == 22:
			check_near(inset, 0.0, 0.001, "retain young cheek volume")
			check_near(shade, 1.0, 0.00001, "no hollow on the young cheek")
		else:
			check(inset > previous + 0.5 and inset < 3.0, "shallow hollow deepens with age")
			check(shade > 0.60 and shade < 0.94, "shelter the recessed skin")
		previous = inset
		for side: int in [-1, 1]:
			var i := row + side * 11
			check_near(absf(m._v[i].x), m._v[row - 11].x, 0.000001, "paired cheek profiles")
			check_near(m._c0[4 * i + 3], shade, 0.000001, "paired cheek shadows")
			if years == 72:
				check(m._c0[4 * (row + side * 13) + 3] < 0.93, "carry the hollow towards the ear")
			check(m._c0[4 * (crest + side * 11) + 3] > 0.96, "keep the cheekbone bright")
			check(m._c0[4 * (row + side * 6) + 3] > 0.98, "clear the nose and lip fold")


func test_temporal_hollow_above_the_outer_cheek() -> void:
	# Measure the actual side vertices relative to the unmodified head
	# section. The ear and the outer eyelid bracket the sampled ray.
	for kind: String in ["male", "female", "elder", "child"]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var scale := 230.0 / m.p.head_h
		for col: int in [8, 12, 15]:
			var angle := HumanMesh._theta(26 - col, 52)
			var relief := 0.0
			for level: float in [0.469, 0.540]:
				var front := m._jaw_start + 52 * HumanMesh.HEAD_LEVELS.find(level) + 26
				var x := m._v[front - col].x
				check_near(x, -m._v[front + col].x, 0.000001, "matching left and right arches")
				var skull := m._head_r(cos(angle), sin(angle), level, true)
				var change := scale * (x / cos(angle) - skull)
				var ao := m._c0[4 * (front - col) + 3]
				check_near(ao, m._c0[4 * (front + col) + 3], 0.000001, "even shade on the neutral mesh")
				if kind == "child" or col != 12:
					check_near(change, 0.0, 0.001, "ear, eye and young cheeks unchanged")
					check_near(ao, 1.0, 0.000001, "no extra shade outside the recess")
				elif level < 0.5:
					check(ao > 0.95, "the raised arch still catches light")
				else:
					check(ao > 0.81 and ao < 0.93, "the hollow is slightly sheltered")
				relief += change if level < 0.5 else -change
			if col == 12 and kind != "child":
				check(relief > 0.70 and relief < 2.1, "shallow transition from temple to cheekbone")


# Measure the silhouette of a horizontal ring. The near and crowd grids
# have different angular spacing and share only the last crown height.
func _vault_width(m: HumanMesh, level: float) -> float:
	var y := m.p.chin_y + level * m.p.head_h
	var left := 0.0
	var right := 0.0
	for vertex: Vector3 in m._v:
		if is_equal_approx(vertex.y, y):
			left = minf(left, vertex.x)
			right = maxf(right, vertex.x)
	return right - left


func test_crown_taper_above_the_temples() -> void:
	for kind: String in ["child", "female", "elder"]:
		var low := INF
		var high := 0.0
		for depth: float in [0.97, 1.03]:
			var m := HumanMesh.new()
			m.p = BodyParams.from_identity(BodyParams.canonical(kind))
			m.p.head_d = m.p.head_h * (0.90 if kind == "child" else 0.85) * depth
			m.j = HumanSkeleton.joints(m.p)
			m._trunk(52)
			var width := _vault_width(m, 0.660)
			check_near(_vault_width(m, 0.700) / m.p.head_w, 0.968, 0.002, "temple width preserved")
			var ratio := _vault_width(m, 0.900) / width
			if kind == "child":
				check_near(ratio, 0.669, 0.002, "preserve the rounder child head")
			else:
				# Neutral hm08 retains ~74% of the width at .660.
				check(ratio > 0.68 and ratio < 0.75, "adult vault retains breadth below the cap")
				low = minf(low, ratio)
				high = maxf(high, ratio)
				var back := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(0.900)
				var span := m._v[back + m._jaw_columns / 2].z - m._v[back].z
				check_near(span / m.p.head_d, 0.634, 0.002, "profile depth unchanged")
			var slope := 0.0
			for row: int in range(HumanMesh.HEAD_LEVELS.find(0.700), HumanMesh.HEAD_LEVELS.size()):
				var v := HumanMesh.HEAD_LEVELS[row]
				var next := _vault_width(m, v)
				var inward := (width - next) / (v - HumanMesh.HEAD_LEVELS[row - 1])
				check(inward > slope, "outline turns inward without a shelf")
				slope = inward
				width = next
			var far := HumanMesh.new()
			far.p = m.p
			far.j = m.j
			far.crowd = true
			far.detail = HumanMesh.DETAIL_CROWD
			far._trunk(14)
			check_near(_vault_width(far, 0.992), width, 0.0008, "matching crown at crowd detail")
		if kind != "child":
			check(high - low > 0.018, "adult crowns vary with the resident's head proportions")


func test_forehead_rounds_out_of_the_brow() -> void:
	# Compare the skull before adding the bridge and eyebrow relief.
	# Scale all depths to the same 230 mm head as the hm08 sections.
	var shallow := 0.0
	for depth: float in [0.97, 1.03]:
		var p := BodyParams.from_identity(BodyParams.canonical("female"))
		p.head_d = p.head_h * 0.85 * depth
		var m := _profile_mesh(p, false)
		var scale := 230.0 / p.head_h
		var brow := m._head_r(0.0, 1.0, 0.60, false)
		var setback := (brow - m._head_r(0.0, 1.0, 0.65, false)) * scale
		check_near(setback, 0.95, 0.50, "forehead recedes gently above the brow")
		check_near((brow - m._head_r(0.0, 1.0, 0.70, false)) * scale, 4.13, 0.65, "forehead turns back into the crown")
		if shallow == 0.0:
			shallow = setback
		else:
			check(shallow > setback + 0.35, "the deeper vault stays fuller above the brow")


func test_forward_cheek_normals() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var raw_peak := 0.0
	var peak := 0.0
	var across_peak := 0.0
	var start_row := HumanMesh.HEAD_LEVELS.find(0.286)
	var end_row := HumanMesh.HEAD_LEVELS.find(0.380)
	for identity: Dictionary in Capture.RESIDENTS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var raw := m._normal_sum.duplicate()
		var normals := m._normals()
		var stride := m._jaw_columns
		var front := m._jaw_start + stride / 2
		for side: int in [-1, 1]:
			# The two-row change in slope under the outer eye catches the
			# abrupt dark band cast by adjacent rings in overhead light.
			for col: int in range(5, 8):
				for row: int in range(start_row, end_row + 1):
					var i := front + row * stride + side * col
					raw_peak = maxf(raw_peak, absf(raw[i + stride].normalized().y - raw[i - stride].normalized().y))
					peak = maxf(peak, absf(normals[i + stride].y - normals[i - stride].y))
			# A second ridge can run down the side of the cheek. Compare
			# each normal with the midpoint of its two neighbours.
			for row: int in range(start_row, end_row + 2):
				for col: int in range(6, 12):
					var i := front + row * stride + side * col
					var deviation := normals[i].angle_to(normals[i - 1] + normals[i + 1])
					across_peak = maxf(across_peak, rad_to_deg(deviation))
			# Keep the crisp planes on the lip, projecting tip and eyelid.
			for sample: Vector2i in [Vector2i(11, 3), Vector2i(20, 2), Vector2i(27, 5)]:
				var i := front + sample.x * stride + side * sample.y
				check(normals[i].is_equal_approx(raw[i].normalized()), "feature normal unchanged")
	print("    forward cheek peak change in normal Y, raw %.3f, shaded %.3f" % [raw_peak, peak])
	print("    across cheek peak deviation %.3f degrees" % across_peak)
	check(across_peak < 1.0, "no vertical ridge in side light")
	check(peak < 0.80 * raw_peak and peak > 0.05, "cheek light rolls over the bone without flattening it")


func test_brow_and_cheek_relief() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var cast: Array[Dictionary] = Capture.RESIDENTS.duplicate()
	for i: int in 5:
		var d := BodyParams.canonical(["male", "female", "male", "female", "elder"][i])
		d.appearance_seed = [52, 51, 43, 442, 119][i]
		cast.append(d)
	var total := Vector2.ZERO
	var low := Vector2.INF
	var high := -Vector2.INF
	for identity: Dictionary in cast:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		# At both the cheekbone and the hollow, falling back to trunk
		# height would shade even the youngest face as an older adult.
		for level: float in [0.260, 0.363]:
			var front := m._jaw_start + m._jaw_columns * HumanMesh.HEAD_LEVELS.find(level) + m._jaw_columns / 2
			for side: int in [-1, 1]:
				var age := m._c0[4 * (front + 6 * side) + 1]
				check_near(age, float(identity.age_years) * 0.01, 0.00001, "cheek carries resident age")
		var relief := Vector2(
			_face_depth_mm(m, 32, 20) - _face_depth_mm(m, 32, 9),
			_face_depth_mm(m, 44, -24) - _face_depth_mm(m, 44, -10))
		if not check(relief.is_finite(), "mesh spans the brow and cheek samples"):
			return
		total += relief
		low = low.min(relief)
		high = high.max(relief)
	var mean := total / cast.size()
	print("    brow and cheek relief in mm, mean ", mean, ", range ", low, " to ", high)
	check(mean.x > 1.5 and mean.x < 6.0, "shallow crease below a distinct brow")
	check(mean.y > 2.0 and mean.y < 5.0, "cheek rises below the lower lid")
	check(high.x - low.x > 0.5 and high.y - low.y > 0.5, "both contours vary across residents")


func test_stubble_tracks_the_weaker_cheek_across_the_pan() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(36, 16, false, Image.FORMAT_RGB8)
	for frame: int in [0, 8]:
		var mouth := Vector2i(22 - frame, 13)
		image.fill(Color.BLACK)
		check_eq(Capture.stubble_level(image, mouth), 0.0, "no light")
		for side: int in [-1, 1]:
			var x := mouth.x + 11 * side
			var scale := 1 if side < 0 else 2
			var skin := 100 * scale
			var shade := 90 * scale
			image.fill_rect(Rect2i(x - 1, 1, 3, 3), Color8(skin, skin, skin))
			image.fill_rect(Rect2i(x - 1, 12, 3, 3), Color8(shade, shade, shade))
		check_near(Capture.stubble_level(image, mouth), 0.90, 0.001, "different light on each cheek")
		for side: int in [-1, 1]:
			var x := mouth.x + 11 * side
			var scale := 1 if side < 0 else 2
			var strip := Rect2i(x - 1, 12, 1, 3)
			var dark := 60 * scale
			var shade := 90 * scale
			image.fill_rect(strip, Color8(dark, dark, dark))
			check_near(Capture.stubble_level(image, mouth), 0.80, 0.001, "a dark edge on either cheek")
			image.fill_rect(strip, Color8(shade, shade, shade))


func test_speaking_profile_samples_both_lip_rims() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(3, 9, false, Image.FORMAT_RGB8)
	var centre := Vector2i(1, 4)
	image.fill(Color8(50, 50, 50))
	image.fill_rect(Rect2i(0, 3, 3, 1), Color8(41, 41, 41))
	image.fill_rect(Rect2i(0, 4, 3, 1), Color8(29, 29, 29))
	image.fill_rect(Rect2i(0, 5, 3, 1), Color8(27, 27, 27))
	image.fill_rect(Rect2i(0, 6, 3, 1), Color8(45, 45, 45))
	check_near(Capture.speaking_lip_levels(image, centre, 1, true).x, 56.0 / 86.0, 0.001, "two dark rows between the rims")
	check_near(Capture.speaking_lip_levels(image, centre, 1, false).x, 29.0 / 50.0, 0.001, "clean skin outside the lips")
	image.fill_rect(Rect2i(0, 4, 3, 2), Color8(40, 40, 40))
	check(Capture.speaking_lip_levels(image, centre, 1, true).x > 0.82, "washed out opening still fails")
	image.fill_rect(Rect2i(0, 4, 3, 1), Color.BLACK)
	var seam := Capture.speaking_lip_levels(image, centre, 1, true)
	check(seam.x > 0.30 and seam.y < 0.22, "a black seam fails even with a plausible mean")


func test_jaw_shadow_separates_shelter_from_light_gradient() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(17, 17, false, Image.FORMAT_RGB8)
	var centre := Vector2i(8, 8)
	var axis := Vector2i(5, 5)
	check_eq(Capture.jaw_dip(image, centre, axis), 0.0, "no light")
	for y: int in 17:
		var value := 64 + 8 * y
		image.fill_rect(Rect2i(0, y, 17, 1), Color8(value, value, value))
	check_near(Capture.jaw_dip(image, centre, axis), 0.0, 0.001, "sloping light alone")
	image.fill_rect(Rect2i(7, 7, 3, 3), Color8(112, 112, 112))
	check_near(Capture.jaw_dip(image, centre, axis), 0.125, 0.001, "shadow relative to both flanks")
	check_near(Capture.jaw_dip(image, centre, -axis), 0.125, 0.001, "opposite direction")


# Follow the skin below the short cut, including the columns that
# become the outline as the head turns. The nape should flare gently
# towards the shoulders, without a shelf where the trunk loft begins.
func _check_nape_profile(m: HumanMesh) -> void:
	var stride := m._jaw_columns
	for column: int in [0, 2, stride - 2]:
		var base := m._jaw_start + column
		var low := m._v[base + stride * HumanMesh.HEAD_LEVELS.find(0.033)]
		var mid := m._v[base + stride * HumanMesh.HEAD_LEVELS.find(0.113)]
		var high := m._v[base + stride * HumanMesh.HEAD_LEVELS.find(0.196)]
		var run := (high.z - low.z) * 230.0 / m.p.head_h
		check(run > 1.4 and run < 5.5, "visible nape tapers by a few millimetres")
		var upper := (high.z - mid.z) / (high.y - mid.y)
		var lower := (mid.z - low.z) / (mid.y - low.y)
		check(upper > 0.0 and lower > upper, "curve steepens towards the collar")
		check(m._v[base - stride].z < m._v[base].z and m._v[base].z < low.z, "no ledge at the trunk join")


func test_scalp_ridge_tracks_the_silhouette_and_depth() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(21, 25, false, Image.FORMAT_RGB8)
	var start := Vector2i(10, 0)
	image.fill(Color.WHITE)
	check(is_inf(Capture.scalp_ridge(image, start, 12)), "missing scalp")
	image.fill(Color.BLACK)
	check(is_inf(Capture.scalp_ridge(image, start, 12)), "missing sky")
	for x: int in 21:
		image.fill_rect(Rect2i(x, 0, 1, 1 + absi(x - 10)), Color.WHITE)
	check_eq(Capture.scalp_ridge(image, start, 12), 0.0, "clean curved edge")
	for depth: int in [3, 6, 11]:
		for x: int in 21:
			image.set_pixel(x, 1 + absi(x - 10) + depth, Color8(8, 8, 8))
		check_eq(Capture.scalp_ridge(image, start, 12), 8.0, "bright ridge at depth %d" % depth)
		for x: int in 21:
			image.set_pixel(x, 1 + absi(x - 10) + depth, Color.BLACK)


func test_beard_shadow_counts_the_low_band() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(17, 15, false, Image.FORMAT_RGB8)
	var centre := Vector2i(8, 7)
	image.fill(Color.BLACK)
	check_eq(Capture.beard_shadow(image, centre), Vector2(195, 0), "missing light is flat")
	image.fill(Color8(150, 150, 150))
	image.fill_rect(Rect2i(0, 5, 17, 3), Color8(50, 50, 50))
	image.set_pixelv(centre, Color.BLACK)
	var band := Capture.beard_shadow(image, centre)
	check_eq(band.x, 45.0, "three dark rows despite one black pixel")
	check_near(band.y, 1.0 / 3.0, 0.001, "preserve shadow contrast")


func test_neck_curves_forward_below_the_chin() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for d: Dictionary in Capture.AGE_CAST + Capture.RESIDENTS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(d)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		_check_nape_profile(m)
		var i := m._jaw_start + m._jaw_columns / 2
		# The long collar triangles used to tip the lowest throat
		# normal up, creating a 60–72 degree jump in under 8 mm.
		# Include the collar row so the break cannot move down.
		var normals := m._normals()
		var peak := 0.0
		for column: int in range(i - 3, i + 4):
			for row: int in range(-1, 2):
				var at := column + row * m._jaw_columns
				var turn := normals[at].angle_to(normals[at + m._jaw_columns])
				peak = maxf(peak, rad_to_deg(turn))
		check(peak < 50.0, "throat normals follow the turn into the jaw")
		# Sample the three upper throat rings from collar towards chin.
		var bottom := m._c0[4 * i + 3]
		var middle := m._c0[4 * (i + m._jaw_columns) + 3]
		var top := m._c0[4 * (i + 2 * m._jaw_columns) + 3]
		check(bottom > middle and middle > top, "shelter fades down the neck")
		# The angular grid is denser in front. At 52 columns the
		# twelfth column either side of centre is about 62 degrees.
		for side: int in [-1, 1]:
			var flank := m._c0[4 * (i + side * 12) + 3]
			check(flank > bottom + 0.05, "light wraps around the sides above the collar")
		var segment := m._v[i + m._jaw_columns] - m._v[i]
		var advance := segment.z * 230.0 / m.p.head_h
		check(advance > 1.0 and advance < 5.0, "the throat turns forward into the chin")
		for row: int in range(2, 5):
			i += m._jaw_columns
			var next := m._v[i + m._jaw_columns] - m._v[i]
			check(rad_to_deg(segment.angle_to(next)) < 60.0, "no sharp turn under the jaw")
			segment = next


func test_throat_step_follows_the_neck_across_the_pan() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(9, 6, false, Image.FORMAT_RGB8)
	var start := Vector2i(2, 1)
	image.fill(Color8(100, 100, 100))
	check_eq(Capture.throat_step(image, start), 0.0, "uniform neck")
	image.fill_rect(Rect2i(2, 4, 6, 1), Color8(85, 85, 85))
	check_near(Capture.throat_step(image, start), -15.0, 0.01, "sheltered throat")
	image.set_pixel(2, 4, Color8(235, 235, 235))
	check_near(Capture.throat_step(image, start), 10.0, 0.01, "bright strip")
	check_near(Capture.throat_step(image, start + Vector2i.RIGHT), -12.5, 0.01, "one pixel later")


func test_collar_step_checks_the_width_of_the_throat() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(14, 16, false, Image.FORMAT_RGB8)
	image.fill(Color8(80, 80, 80))
	var start := Vector2i(1, 1)
	check_eq(Capture.collar_step(image, start), 0.0, "flat")
	image.fill_rect(Rect2i(1, 14, 6, 1), Color8(114, 114, 114))
	check_near(Capture.collar_step(image, start), 17.0, 0.01, "one side")
	image.fill_rect(Rect2i(7, 14, 6, 1), Color8(114, 114, 114))
	check_near(Capture.collar_step(image, start), 34.0, 0.01, "band across the neck")


func test_chin_shadow_spreads_below_the_pad() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var patch := Image.create(5, 7, false, Image.FORMAT_RGB8)
	var top := Vector2i(2, 0)
	patch.fill(Color.WHITE)
	check_eq(Capture.chin_step_share(patch, top), 0.0, "missing contour")
	patch.fill_rect(Rect2i(0, 4, 5, 3), Color.BLACK)
	check_eq(Capture.chin_step_share(patch, top), 1.0, "hard band")
	for y: int in 7:
		var level := 120 - 10 * y
		patch.fill_rect(Rect2i(0, y, 5, 1), Color8(level, level, level))
	check_near(Capture.chin_step_share(patch, top), 1.0 / 3.0, 0.001, "even roll")


# Trace both sides of the skull in profile, leaving out the centre fan.
func _crown_outline(m: HumanMesh, front: bool) -> PackedVector2Array:
	var line := PackedVector2Array()
	for v: Vector3 in m._v:
		var level := (v.y - m.p.chin_y) / m.p.head_h
		if level < 0.63 or level > 0.994 or absf(v.x) > 0.00001:
			continue
		if (v.z > 0.0) == front:
			line.append(Vector2(v.z, v.y))
	return line


func test_crowd_crown_follows_the_detailed_profile() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var near := HumanMesh.new()
		near.p = BodyParams.from_identity(BodyParams.canonical(kind))
		near.j = HumanSkeleton.joints(near.p)
		near._trunk(52)
		var far := HumanMesh.new()
		far.p = near.p
		far.j = near.j
		far.crowd = true
		far.detail = HumanMesh.DETAIL_CROWD
		far._trunk(14)
		for front: bool in [true, false]:
			var profile := _crown_outline(far, front)
			var samples := _crown_outline(near, front)
			check_eq(profile.size(), 4, "four existing rows above the brow")
			check_eq(samples.size(), 11, "detailed reference samples")
			var worst := 0.0
			for point: Vector2 in samples:
				var distance := INF
				for i: int in range(1, profile.size()):
					var closest := Geometry2D.get_closest_point_to_segment(point, profile[i - 1], profile[i])
					distance = minf(distance, closest.distance_to(point))
				worst = maxf(worst, distance)
			print("    %s front=%s peak %.2f mm" % [kind, front, worst * 1000.0])
			check(worst < 0.013 * near.p.head_h, kind + " crown follows detailed outline")


# Compare in chin-relative metres so a taller resident cannot disguise a
# flattened tip. Both meshes include the resident's own vertical nose offset.
func _profile_mesh(p: BodyParams, crowd: bool) -> HumanMesh:
	var m := HumanMesh.new()
	m.p = p
	m.j = HumanSkeleton.joints(p)
	m.crowd = crowd
	m.detail = HumanMesh.DETAIL_CROWD if crowd else HumanMesh.DETAIL_NEAR
	m._trunk(14 if crowd else 52)
	return m


# Column zero follows the back of the head. Compare differences so the
# neck offset drops out, scaled to the 230 mm chin-to-crown reference.
func _rear_depth_mm(m: HumanMesh, level: float) -> float:
	var row := HumanMesh.HEAD_LEVELS.find(level)
	return -m._v[m._jaw_start + row * m._jaw_columns].z * 230.0 / m.p.head_h


func test_occiput_rounds_into_the_crown() -> void:
	for depth: float in [0.97, 1.03]:
		var p := BodyParams.from_identity(BodyParams.canonical("female"))
		p.head_d = p.head_h * 0.85 * depth
		var m := _profile_mesh(p, false)
		var lower := _rear_depth_mm(m, 0.469)
		var peak := _rear_depth_mm(m, 0.590)
		# Neutral hm08 gains 14.44 mm up to .469, then just 1.70 mm
		# to .590. The last .050 of that rise adds only 0.15 mm.
		check_near(lower - _rear_depth_mm(m, 0.335), 14.44, 1.5, "preserve the rise behind the ear")
		check(peak - lower > 1.0 and peak - lower < 3.6, "ease into the back of the skull")
		var upper := _rear_depth_mm(m, 0.540)
		var mid := _rear_depth_mm(m, 0.565)
		check(upper < mid and mid < peak and peak - upper < 0.65, "almost vertical before the crown")
		var turn := _rear_depth_mm(m, 0.622)
		check(peak > turn and turn > _rear_depth_mm(m, 0.660), "single rounded peak")
		var far := _profile_mesh(p, true)
		check_near(far._head_r(0.0, -1.0, 0.60, false) / p.head_d, 0.515, 0.0001, "shared skull unchanged")


func _profile_tip(p: BodyParams, crowd: bool) -> Vector2:
	var m := _profile_mesh(p, crowd)
	var peak := Vector2.ZERO
	for v: Vector3 in m._v:
		var y := v.y - p.chin_y
		if absf(v.x) < 0.00001 and y > 0.26 * p.head_h and y < 0.46 * p.head_h and v.z > peak.x:
			peak = Vector2(v.z, y)
	return peak


func test_crowd_nose_tip_follows_the_detailed_profile() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var near := _profile_tip(p, false)
		var crowd := _profile_tip(p, true)
		var gap := (near - crowd).abs() * 1000.0
		print("    %s nose depth %.2f mm height %.2f mm" % [kind, gap.x, gap.y])
		check(near.x > 0.0 and crowd.x > 0.0, kind + " both profiles have a tip")
		check(gap.x < 1.0 and gap.y < 1.0, kind + " tip stays within a millimetre")


# Intersect the centre line at fixed anatomical heights. This compares
# the actual triangles even where the two meshes use different rows.
func _profile_depth_mm(m: HumanMesh, level: float) -> float:
	var y := m.p.chin_y + level * m.p.head_h
	var prev := Vector3.INF
	for point: Vector3 in m._v:
		if point.z <= 0.0 or absf(point.x) > 0.00001:
			continue
		if prev.y <= y and point.y > y:
			return 1000.0 * lerpf(prev.z, point.z, inverse_lerp(prev.y, point.y, y))
		prev = point
	return NAN


func test_crowd_lip_projection_between_chin_and_nose() -> void:
	for kind: String in ["male", "female"]:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var near := _profile_mesh(p, false)
		var shared := _profile_mesh(p, true)
		var total := 0.0
		for row: int in range(4, 37):
			var level := 0.01 * row
			total += absf(_profile_depth_mm(near, level) - _profile_depth_mm(shared, level))
		var relief := _profile_depth_mm(shared, 0.21) - _profile_depth_mm(shared, 0.26)
		print("    %s mean profile error %.2f mm, lip relief %.2f mm" % [kind, total / 33, relief])
		check(total / 33 < 1.0, kind + " profile stays close to the detailed outline")
		check(relief > 2.0 and relief < 6.0, kind + " upper lip projects ahead of the philtrum")


func test_crowd_mandible_follows_detailed_cheek() -> void:
	for kind: String in ["male", "female"]:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var near := _profile_mesh(p, false)
		var shared := _profile_mesh(p, true)
		var target := near._normals()
		var normals := shared._normals()
		var error := 0.0
		var centre := shared._crowd_face_start + 2 * 14 + 7
		# The lateral samples at 17.4% of head height fall between two
		# detailed rows. Interpolate their normals at the same bearing.
		var stride := near._jaw_columns
		var start := near._jaw_start + HumanMesh.HEAD_LEVELS.find(0.160) * stride
		for offset: int in [-3, -2, -1, 1, 2, 3]:
			var angle := HumanMesh._theta(7 + offset, 14)
			var j := 0
			while HumanMesh._theta(j + 1, stride) < angle:
				j += 1
			var t := inverse_lerp(HumanMesh._theta(j, stride), HumanMesh._theta(j + 1, stride), angle)
			var i := start + j
			var lo := target[i].lerp(target[i + 1], t)
			var hi := target[i + stride].lerp(target[i + stride + 1], t)
			var level := shared._uv[centre + offset].y + 0.5
			var u := inverse_lerp(0.160, 0.177, level)
			check(u >= 0.0 and u <= 1.0, "bracket the jaw without extrapolating")
			var gap := rad_to_deg(normals[centre + offset].angle_to(lo.lerp(hi, u)))
			check(gap < 9.0, kind + " cheek remains close on both sides")
			error += gap
		print("    %s mean jaw deviation %.2f degrees" % [kind, error / 6.0])
		check(error / 6.0 < 4.0, kind + " follow the jaw into the mouth corner")


func test_crowd_cheek_and_socket_slopes() -> void:
	# Independent 8 mm differences on hm08. Normal Y turns up at
	# the cheekbone between the lower cheek and the orbital recess.
	const CREST := [Vector3(1.03, 2.02, 8.0), Vector3(5.85, 1.39, 8.0)]
	const SOCKET := [Vector3(-0.59, -1.13, 8.0), Vector3(6.46, -0.51, 8.0)]
	for kind: String in CrowdRenderer.KINDS:
		var mesh := HumanMesh.new()
		mesh.p = BodyParams.from_identity(BodyParams.canonical(kind))
		mesh.j = HumanSkeleton.joints(mesh.p)
		mesh.crowd = true
		mesh.detail = HumanMesh.DETAIL_CROWD
		mesh._trunk(14)
		var raw := mesh._normal_sum.duplicate()
		var normals := mesh._normals()
		var before := 0.0
		var after := 0.0
		var changed := 0
		var lateral := 0
		var tips := 0
		var chin := 0
		var jaw := 0
		var raw_turn := 0.0
		var turn := 0.0
		for i: int in normals.size():
			var original := raw[i].normalized()
			if original.is_equal_approx(normals[i]):
				continue
			var mm := mesh._uv[i] * 230.0
			var around := mesh._c0[i * 4 + 2]
			var column := absi(i - (mesh._crowd_face_start + 2 * 14 + 7))
			if mesh._crowd_face_start >= 0 and column >= 1 and column <= 3:
				jaw += 1
				check_near(normals[i].length(), 1.0, 0.00001, "unit jaw normal")
				continue
			if mesh._c0[i * 4] == HumanMesh.PART_HEAD and around > 0.19 and absf(mm.y + 102.0) < 2.0:
				chin += 1
				# Let the chin turn forward below the lower lip without
				# flattening the underside or changing the lateral curve.
				var pad := normals[i]
				var old_pitch := atan2(original.y, original.z)
				var pitch := atan2(pad.y, pad.z)
				check(pitch > old_pitch + deg_to_rad(4.0) and pitch < deg_to_rad(-15.0), kind + " chin pad tilt")
				check_near(atan2(pad.x, pad.z), atan2(original.x, original.z), 0.00001, "preserve jaw heading")
				check_near(pad.length(), 1.0, 0.00001, "unit chin normal")
				continue
			if mesh._c0[i * 4] == HumanMesh.PART_HEAD and around > 0.24 and absf(mm.y + 32.0) < 2.0:
				tips += 1
				# The tip should turn towards the upper slope without
				# erasing the break between the bridge and the nostrils.
				var ridge := (mesh._v[i + 14] - mesh._v[i]).normalized()
				var old_dot := original.dot(ridge)
				var new_dot := normals[i].dot(ridge)
				check(old_dot < 0.0 and new_dot > 0.7 * old_dot and new_dot < 0.1 * old_dot, kind + " rounded nose tip")
				check_near(normals[i].length(), 1.0, 0.00001, "unit tip normal")
				continue
			if mesh._c0[i * 4] == HumanMesh.PART_HEAD and around > 0.0 and around < 0.125:
				lateral += 1
				check(absf(mm.y + 48.0) < 4.0 or absf(mm.y + 21.0) < 4.0, "keep the turn below the eye")
				check_near(normals[i].length(), 1.0, 0.00001, "unit side normal")
				if around < 0.06:
					check(original.angle_to(normals[i]) < deg_to_rad(9.0), "retain the plane by the ear")
					continue
				# Start at the fitted cheek. Include the last interval past
				# the join so a steep change simply moved back still counts.
				var step := -1 if mm.x > 0.0 else 1
				var inner := normals[i - step]
				var outer := normals[i + 2 * step]
				var side := raw[i + step].normalized()
				raw_turn += maxf(inner.angle_to(original), maxf(original.angle_to(side), side.angle_to(outer)))
				side = normals[i + step]
				turn += maxf(inner.angle_to(normals[i]), maxf(normals[i].angle_to(side), side.angle_to(outer)))
				continue
			changed += 1
			check(mesh._c0[i * 4] == HumanMesh.PART_HEAD and absf(mm.x) > 12.0 and absf(mm.x) < 64.0, "only the frontal patch changes")
			var col := 1 if absf(mm.x) > 36.0 else 0
			var target := Vector3(6.04, -2.27, 8.0)
			if absf(mm.y + 20.0) < 4.0:
				target = CREST[col]
			elif absf(mm.y - 4.0) < 4.0:
				target = SOCKET[col]
			else:
				check(col == 1 and absf(mm.y + 48.0) < 4.0, "lower cheek stays clear of the nose")
			check_near(mesh._c0[i * 4 + 3], 1.0, 0.001, "leave the cheek gradient to dynamic lighting")
			target.x *= signf(mm.x)
			before += original.angle_to(target)
			after += normals[i].angle_to(target)
			check_near(normals[i].length(), 1.0, 0.00001, "unit surface normal")
		check_eq(chin, 0 if mesh.p.age < 18.0 else 3, kind + " fit only the adult chin pad")
		check_eq(jaw, 0 if mesh.p.age < 18.0 else 6, kind + " only the six lateral adult jaw samples")
		check_eq(tips, 0 if mesh.p.age < 18.0 else 1, kind + " fit only the adult nose tip")
		check_eq(lateral, 0 if mesh.p.age < 18.0 else 8, kind + " only adults round both cheek rows")
		if mesh.p.age < 18.0:
			check_eq(changed, 0, kind + " keeps its own profile")
			continue
		check(turn < raw_turn * 0.95, kind + " soften the sharpest turn across the cheek")
		check_eq(changed, 10, kind + " fits five points on each cheek")
		print("    %s mean orbit deviation %.2f -> %.2f degrees" % [kind, rad_to_deg(before / 10.0), rad_to_deg(after / 10.0)])
		check(after < 0.65 * before and after > 0.2 * before, "approach the measured slopes while retaining template shape")
