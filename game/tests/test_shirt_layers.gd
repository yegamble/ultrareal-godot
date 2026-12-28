extends TestCase


func test_open_shirt_and_button_down() -> void:
	# The same two walkers appear in people_five_metres.gd.
	for open: bool in [false, true]:
		var d := BodyParams.canonical("female" if open else "male")
		d.appearance_seed = 442 if open else 43
		var p := BodyParams.from_identity(d)
		var cut := BodyParams.Top.JACKET if open else BodyParams.Top.SHIRT
		check_eq(p.top, cut, "looser shirt has an exposed tee")
		var words := CrowdRenderer.pack_look(p, 0.5)
		check_eq((words.z >> 18) & 7, cut, "open shirt persists in crowd")
		check_eq(words.x & 65535, CrowdRenderer.pack565(p.top_color), "preserve derived shirt colour in both tiers")
		var pose := HumanPose.new(p)
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var spread := 1.0
		var opening := 0.0
		for i: int in uv.size():
			if tags[i * 4] == HumanMesh.PART_COLLAR:
				spread = minf(spread, tags[i * 4 + 2] * TAU)
			var y := tags[i * 4 + 1] * p.height
			if tags[i * 4] == HumanMesh.PART_TRUNK and uv[i].y > 0.0 and y > p.shirt_y and y < p.neck_y:
				opening = maxf(opening, 1.0 - tags[i * 4 + 3])
		print("    open %s collar angle %.2f rad, panel %.1f mm" % [open, spread, 1000.0 * opening])
		check(spread > 0.6 if open else spread < 0.4, "points stay to the sides of the opening")
		check(opening > 0.055 if open else opening == 0.0, "only split the open shirt")
		var rig := HumanRig.new()
		rig.assign(p.id, p, HumanMesh.to_mesh(mesh), HumanSkeleton.make_skin(pose.joints), pose.joints)
		pose.rot[HumanSkeleton.L_UPPER_LEG] = Quaternion(Vector3.RIGHT, -1.1)
		rig.apply_pose(pose)
		pose.rot[HumanSkeleton.L_UPPER_LEG] = Quaternion(Vector3.RIGHT, 0.3)
		pose.t += 1.0 / 60.0
		rig.apply_pose(pose)
		check(rig._hem_hold.x > 0.8 if open else rig._hem_hold.x == 0.0, "open front follows hip release")
		rig.free()


func test_knit_border_varies_by_fit() -> void:
	var d := BodyParams.canonical("female")
	d.appearance_seed = 51
	var p := BodyParams.from_identity(d)
	check_eq(p.top, BodyParams.Top.KNIT, "knit preview fixture")
	for loose: bool in [false, true]:
		p.ease = 0.017 if loose else 0.009
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var border := 1.0
		for i: int in (tags.size() / 4):
			if tags[i * 4] == HumanMesh.PART_TRUNK and tags[i * 4 + 1] > p.shirt_y / p.height and tags[i * 4 + 1] < p.neck_y / p.height:
				border = minf(border, tags[i * 4 + 3])
		check(border > 0.9 and (border < 0.97) == loose, "vary knitted trim without occlusion")


func test_jacket_collar_separation() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.ease = 0.029
	for cut: int in [BodyParams.Top.JACKET, BodyParams.Top.OVERSHIRT]:
		p.top = cut
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var opening := INF
		for i: int in v.size():
			if tags[i * 4] == HumanMesh.PART_COLLAR and is_equal_approx(tags[i * 4 + 1], 2.0 / 3.0) and v[i].z > 0:
				opening = minf(opening, absf(v[i].x))
		print("    cut %d collar tip gap %.1f mm" % [cut, opening * 2000.0])
		check(opening > 0.055 and opening < 0.090, "collar points frame the exposed tee")


func test_hood_seam_wraps_the_nape() -> void:
	const STRIDE := 52
	for kind: String in ["male", "female", "child"]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.p.top = BodyParams.Top.HOODIE
		m.j = HumanSkeleton.joints(m.p)
		var s := m.p.height / 1.75
		m.p.neckline = 0.025 * s
		m._trunk(STRIDE)
		var back := m._jaw_start - STRIDE
		var front := back + STRIDE / 2
		var lift := m._v[back].y - m._c0[4 * back + 1] * m.p.height
		check(lift > 0.012 * s and lift < 0.042 * s, "rear fabric coordinate rises under the hood")
		check_near(m._c0[4 * front + 1] * m.p.height, m._v[front].y, 0.00001, "zip stays open")
		for i: int in range(back, 0, -STRIDE):
			if m._v[i].y < m.p.neck_y - 0.10 * s:
				break
			check(m._c0[4 * i + 1] > m._c0[4 * (i - STRIDE) + 1], "no reversal below the hood")


func test_hood_roll_follows_shoulders() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	const N := 21
	for identity: Dictionary in [Capture.AGE_CAST[0], BodyParams.canonical("female"), BodyParams.canonical("child")]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.p.top = BodyParams.Top.HOODIE
		m._collar()
		if not check_eq(m._v.size(), 4 * N, "reuse the four collar rows"):
			return
		check_eq(m._idx.size(), 124 * 3, "keep the closed ends and collar budget")
		var s := m.p.height / 1.75
		var lower := m._v[N + 10]
		var rim := m._v[2 * N + 10]
		var inset := (rim.z - lower.z) / s
		var fall := (rim.y - lower.y) / s
		var rise := -INF
		for i: int in N:
			rise = maxf(rise, (m._v[2 * N + i].y - m.p.neck_y) / s)
		print("    hood inset %.1f mm, rear fall %.1f mm, crest %.1f mm at adult scale" % [
			1000.0 * inset, 1000.0 * fall, 1000.0 * rise])
		check(inset > 0.012 and inset < 0.032, "rim turns in above the back")
		check(fall > 0.038 and fall < 0.063, "retain a hanging roll")
		check(rise > -0.005 and rise < 0.007, "no raised points at the shoulder")
		check_near(m._v[3 * N + 10].y, m.p.neck_y - 0.054 * s, 0.00001, "nape seam stays anchored")
		for end: int in [0, N - 1]:
			var tip := m._v[2 * N + end]
			var base := m._v[N + end]
			check(tip.z < 0.30 * m.p.chest_d + 0.020 * s and base.z > tip.z, "hood ends lie against the chest")
			check(absf(tip.x) > 0.015 * s, "tips leave room for the zip")


func test_fabric_tone_survives_crowd_packing() -> void:
	var d := BodyParams.canonical("male")
	d.top_rgb = Color8(60, 120, 190)
	d.bottom_rgb = Color8(90, 80, 70)
	var tops := {}
	var bottoms := {}
	for i: int in range(-32, 32):
		d.appearance_seed = i
		var p := BodyParams.from_identity(d)
		var repeat := BodyParams.from_identity(d)
		check_eq(repeat.top_color, p.top_color, "same identity keeps its dye")
		check_eq(repeat.bottom_color, p.bottom_color, "same identity keeps its wear")
		check(p.top_color.b > p.top_color.g and p.top_color.g > p.top_color.r, "preserve blue shirt")
		var words := CrowdRenderer.pack_look(p, 0.5)
		check_eq(words.x & 65535, CrowdRenderer.pack565(p.top_color), "shirt matches across tiers")
		check_eq(words.y & 65535, CrowdRenderer.pack565(p.bottom_color), "trousers match across tiers")
		tops[words.x & 65535] = true
		bottoms[words.y & 65535] = true
	check(tops.size() >= 6 and bottoms.size() >= 6, "dye variation survives RGB565")
	check_eq(d.top_rgb, Color8(60, 120, 190), "preserve source shirt")
	check_eq(d.bottom_rgb, Color8(90, 80, 70), "preserve source trousers")


func test_crew_neckline_wrap() -> void:
	# Check the skin boundary sampled by the near shader. A deeper
	# front opening must leave the cloth over the shoulder ridge.
	for cut: int in [BodyParams.Top.TEE, BodyParams.Top.STRIPE, BodyParams.Top.KNIT]:
		var p := BodyParams.from_identity(BodyParams.canonical("female" if cut == BodyParams.Top.TEE else "male"))
		p.top = cut
		var s := p.height / 1.75
		p.neckline = 0.023 * s
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var collar := HumanRig.look_cloth(p).z
		var width := 0.0
		var front := INF
		var nape := INF
		for i: int in v.size():
			if tags[4 * i] != HumanMesh.PART_TRUNK:
				continue
			var throat := smoothstep(-0.035, 0.035, uv[i].y) * (1.0 - smoothstep(0.0, 0.085, absf(uv[i].x)))
			if tags[4 * i + 1] <= collar - 0.021 * throat:
				continue
			width = maxf(width, absf(v[i].x))
			if throat > 0.95:
				front = minf(front, v[i].y - p.neck_y)
			if uv[i].y < -0.04:
				nape = minf(nape, v[i].y - p.neck_y)
		print("    cut %d width %.2f neck radii, opening %.1f mm below nape" % [cut, width / p.neck_r, (nape - front) * 1000.0])
		check(width > p.neck_r * 0.85 and width < p.neck_r * 1.32, "skin stays inside shoulder slope")
		check(nape > 0.0 and nape < 0.04 * s, "binding wraps the base of the neck")
		check(front < -0.025 * s and front > -0.065 * s, "opening remains lower in front")
