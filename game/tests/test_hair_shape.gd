extends TestCase


func test_dark_hair_tracks_the_pan() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(860, 480, false, Image.FORMAT_RGB8)
	image.fill(Color.BLACK)
	# Only the last frame has both locks and the forehead in place.
	image.fill_rect(Rect2i(790, 442, 4, 4), Color8(24, 24, 24))
	image.fill_rect(Rect2i(803, 442, 4, 4), Color8(16, 16, 16))
	image.fill_rect(Rect2i(790, 453, 4, 4), Color8(100, 100, 100))
	check_near(Capture.dark_hair_patches(image, false, 8).x, 0.20, 0.001, "follow the crown and temple")
	image.fill_rect(Rect2i(803, 442, 2, 2), Color8(24, 24, 24))
	var patches := Capture.dark_hair_patches(image, false, 8)
	check_eq(patches.y, 0.0, "crown remains flat")
	check(patches.z > 0.065, "only the temple carries texture")
	image.fill(Color.BLACK)
	check_eq(Capture.dark_hair_patches(image, true, 0).x, 0.0, "a black frame has no usable detail")


func test_tied_crown_in_shade_separates_brightness_from_texture() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(580, 330, false, Image.FORMAT_RGB8)
	image.fill(Color.BLACK)
	image.fill_rect(Rect2i(566, 311, 12, 4), Color8(20, 20, 20))
	check_eq(Capture.shaded_tied_crown(image), Vector2.ZERO, "missing forehead reference")
	for scale: int in [1, 2]:
		var skin := Color8(100 * scale, 100 * scale, 100 * scale)
		image.fill_rect(Rect2i(566, 321, 4, 4), skin)
		var flat := Color8(20 * scale, 20 * scale, 20 * scale)
		image.fill_rect(Rect2i(566, 311, 12, 4), flat)
		var plain := Capture.shaded_tied_crown(image)
		check_near(plain.x, 0.20, 0.001, "crown follows exposure")
		check_eq(plain.y, 0.0, "a flat cap has no texture")
		for i: int in 3:
			var value := (26 if i == 1 else 17) * scale
			image.fill_rect(Rect2i(566 + 4 * i, 311, 4, 4), Color8(value, value, value))
		var textured := Capture.shaded_tied_crown(image)
		check_near(textured.x, plain.x, 0.001, "same brightness across locks")
		check(textured.y > 0.15 and textured.y < 0.23, "broad highlight remains visible")


func test_tied_hair_above_the_ear_in_shade() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(596, 330, false, Image.FORMAT_RGB8)
	for scale: int in [1, 2]:
		image.fill(Color.WHITE)
		image.fill_rect(Rect2i(566, 321, 4, 4), Color.BLACK)
		check_eq(Capture.shaded_tied_side(image), 0.0, "missing forehead reference")
		var skin := Color8(100 * scale, 100 * scale, 100 * scale)
		var hair := Color8(16 * scale, 16 * scale, 16 * scale)
		var dark := Color8(10 * scale, 10 * scale, 10 * scale)
		image.fill_rect(Rect2i(566, 321, 4, 4), skin)
		image.fill_rect(Rect2i(582, 318, 8, 4), hair)
		check_near(Capture.shaded_tied_side(image), 0.16, 0.001, "exclude the bright edges")
		for x: int in [582, 586]:
			var patch := Rect2i(x, 318, 4, 4)
			image.fill_rect(patch, dark)
			check_near(Capture.shaded_tied_side(image), 0.10, 0.001, "each half must retain light")
			image.fill_rect(patch, hair)


func test_ponytail_in_shade_follows_the_length_above_the_collar() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(596, 360, false, Image.FORMAT_RGB8)
	image.fill(Color.WHITE)
	image.fill_rect(Rect2i(566, 321, 4, 4), Color.BLACK)
	check_eq(Capture.shaded_ponytail(image), Vector2.ZERO, "reject a missing forehead")
	image.fill_rect(Rect2i(566, 321, 4, 4), Color8(100, 100, 100))
	image.fill_rect(Rect2i(589, 348, 4, 4), Color8(10, 10, 10))
	image.fill_rect(Rect2i(590, 352, 4, 4), Color8(18, 18, 18))
	var levels := Capture.shaded_ponytail(image)
	check_near(levels.x, 0.10, 0.001, "the lit middle cannot hide a black upper tail")
	check_near(levels.y, 0.18, 0.001, "exclude the bright background as the tail curves")


func test_lock_contrast_removes_skull_lighting() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(4, 4, false, Image.FORMAT_RGB8)
	var at := Vector2i(2, 2)
	image.fill(Color.BLACK)
	check_eq(Capture.lock_profile(image, at).y, 0.0, "unlit patch")
	for scale: int in [1, 2]:
		for amplitude: int in [0, 8]:
			for y: int in 4:
				for x: int in 4:
					var luma := 80 + 6 * x - 6 * y + (amplitude if (x + y) % 2 else -amplitude)
					luma *= scale
					image.set_pixel(x, y, Color8(luma, luma, luma))
			check_near(Capture.lock_profile(image, at).y, amplitude / 80.0, 0.0001, "recover texture across a ramp")


func test_trim_width_follows_ramp() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(16, 9, false, Image.FORMAT_RGB8)
	var at := Vector2i(8, 4)
	image.fill(Color.BLACK)
	check_eq(Capture.trim_width(image, at), 0.0, "no transition")
	image.fill_rect(Rect2i(0, 5, 16, 4), Color8(240, 240, 240))
	check_near(Capture.trim_width(image, at), 0.6, 0.001, "single step")
	image.fill_rect(Rect2i(0, 4, 16, 1), Color8(120, 120, 120))
	check_near(Capture.trim_width(image, at), 1.2, 0.001, "two-pixel ramp")
	image.fill_rect(Rect2i(0, 4, 7, 1), Color.BLACK)
	check_near(Capture.trim_width(image, at), 1.2, 0.001, "median resists isolated locks")
	image.fill_rect(Rect2i(0, 0, 1, 9), Color.BLACK)
	check_eq(Capture.trim_width(image, at), 0.0, "a missing column invalidates the sample")


func test_temple_texture_distinguishes_bands_and_blur() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	const AT := Vector2i(8, 8)
	var image := Image.create(17, 17, false, Image.FORMAT_RGB8)
	for layers: int in 3:
		for y: int in 17:
			for x: int in 17:
				var level := 60 + x + 2 * y
				if layers >= 1 and x % 4 < 2:
					level += 20
				if layers == 2 and y % 4 < 2:
					level += 20
				image.set_pixel(x, y, Color8(level, level, level))
		var texture := Capture.temple_texture(image, AT)
		if layers == 0:
			check_eq(texture, Vector2.ZERO, "a smooth light gradient supplies no detail")
		elif layers == 1:
			check_near(texture.x, 1.0, 0.001, "all lines follow the same direction")
			check_near(texture.y, 10.0, 0.1, "keep the local contrast")
		else:
			check(texture.x < 0.2 and texture.y > 12.0, "crossing lines break the bands without blurring")


func test_forelock_step() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(6, 12, false, Image.FORMAT_RGB8)
	var patch := Rect2i(1, 1, 4, 10)
	var skin := Color8(170, 130, 113)
	image.fill(Color.GRAY)
	image.fill_rect(Rect2i(1, 4, 4, 7), skin)
	check_eq(Capture.forelock_step(image, patch), 0, "level fringe")
	image.fill_rect(Rect2i(2, 4, 1, 4), Color.GRAY)
	check_eq(Capture.forelock_step(image, patch), 4, "one recessed column")
	image.fill_rect(Rect2i(3, 4, 1, 7), Color.GRAY)
	check_eq(Capture.forelock_step(image, patch), patch.size.y, "missing skin invalidates the sample")
	image.fill_rect(patch, skin)
	check_eq(Capture.forelock_step(image, patch), patch.size.y, "missing hair invalidates the sample")


func test_forelock_depth_and_flat_tips() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(21, 12, false, Image.FORMAT_RGB8)
	var patch := Rect2i(0, 0, 21, 12)
	var edge: Array[float] = []
	image.fill(Color.GRAY)
	image.fill_rect(Rect2i(0, 3, 21, 9), Color8(170, 130, 113))
	for span: int in [3, 13]:
		image.fill_rect(Rect2i(10 - span / 2, 3, span, 4), Color.GRAY)
		check_eq(Capture.forelock_step(image, patch, edge), 4, "equal steps")
		check_eq(Capture.forelock_profile(edge, 10), Vector3(4, span, 4), "same depth with different tip widths")
	for x: int in [6, 14]:
		edge[x] = 9.25
		check_eq(Capture.forelock_profile(edge, 10), Vector3(4, 1, 6.25), "a low lock outside the centre three columns")
		edge[x] = 7.0


func test_short_fringe_shows_scalp_only_at_the_tips() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_SHORT
	for age: int in [30, 48, 65]:
		p.age = age
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		for col: int in [10, 11, 12]:
			var tip := m._uv[44 + col].y
			var root := m._uv[4 * 44 + col].y
			if age == 30:
				check(tip > 0.0 and root > 0.0, "dense fringe retains full colour")
			else:
				check(tip >= -0.86 and tip < root and root < 0.0, "scalp fades along the lock")
			check(m._uv[5 * 44 + col].y > 0.0, "the crown retains full colour")
		# Through the middle of a thinning fringe, skin is still
		# visible on the third row without replacing all the fibres.
		if age == 65:
			var scalp := -m._uv[3 * 44 + 11].y
			check(scalp > 0.50 and scalp < 0.70, "soften the centre without a bald patch")


func test_short_lock_image_gradients() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(12, 10, false, Image.FORMAT_RGB8)
	var start := Vector2i.ONE
	image.fill(Color.GRAY)
	check_eq(Capture.lock_gradients(image, start), Vector2.ZERO, "flat scalp lacks texture")
	for y: int in 10:
		for x: int in 12:
			var v := 10 * (x + y)
			image.set_pixel(x, y, Color8(v, v, v))
	var stripes := Capture.lock_gradients(image, start)
	check(absf(stripes.x - sqrt(200.0)) < 0.01 and stripes.y > 0.99, "diagonal band has one direction")
	for y: int in 10:
		for x: int in 12:
			var v := 10 * (x + absi(y - 5))
			image.set_pixel(x, y, Color8(v, v, v))
	var bend := Capture.lock_gradients(image, start)
	check(bend.x > 10.0 and bend.y < 0.25, "two directions retain contrast")


func test_hair_bundles_follow_scalp() -> void:
	for style: int in [BodyParams.HAIR_SHORT, BodyParams.HAIR_LONG, BodyParams.HAIR_CURLY, BodyParams.HAIR_PONYTAIL]:
		var p := BodyParams.from_identity(BodyParams.canonical("female"))
		p.seed = 442 + style
		p.hair_style = style
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = mesh[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = mesh[Mesh.ARRAY_WEIGHTS]
		var shell := PackedVector3Array()
		var locks := PackedInt32Array()
		for i: int in points.size():
			if tags[4 * i] != HumanMesh.PART_HAIR:
				continue
			if shell.size() < 44 * 20 + 1:
				shell.append(points[i])
			else:
				locks.append(i)
				check(bones[4 * i] == HumanSkeleton.HEAD and weights[4 * i] == 1.0, "root and tip follow the head")
		check(shell.size() + locks.size() < 1000, "keep scalp within existing vertex limit")
		check_eq(locks.size(), 15 * 7, "tapered fringe and crown bundles")
		if locks.size() != 105:
			continue
		var spread: Array[float] = []
		var centre_z := -0.012 * p.height / 1.75
		for k: int in 15:
			var a := locks[k * 7]
			var anchor := points[a].lerp(points[a + 1], 0.5)
			var tip := points[a + 6]
			var base_gap := INF
			var tip_gap := INF
			for v: Vector3 in shell:
				base_gap = minf(base_gap, anchor.distance_squared_to(v))
				tip_gap = minf(tip_gap, tip.distance_squared_to(v))
			check(base_gap < 1e-10, "bundle starts on the hair shell")
			check(points[a].distance_to(points[a + 1]) > points[a + 4].distance_to(points[a + 5]), "bundle tapers toward tip")
			if k < 8:
				check(tip.y > p.eye_y + p.head_h * 0.10, "fringe clears the brow")
			else:
				check(tip_gap < 0.002 * 0.002, "swept tip returns within 2 mm of the crown")
				var root_dir := Vector2(anchor.x, anchor.z - centre_z)
				var tip_dir := Vector2(tip.x, tip.z - centre_z)
				spread.append(rad_to_deg(absf(root_dir.angle_to(tip_dir))))
				check(anchor.y - tip.y > 0.035 * p.head_h, "crown lock descends toward the temple")
		check(spread.min() > 12.0 and spread.max() < 55.0, "locks sweep gently across the scalp")
		check(spread.max() - spread.min() > 10.0, "vary the angular span of overlapping locks")


func test_crowd_hair_budget() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	var mesh := HumanMesh.build(p, true)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var count := 0
	for i: int in range(0, tags.size(), 4):
		if tags[i] == HumanMesh.PART_HAIR:
			count += 1
	check_eq(count, 14 * 8 + 1, "no extra scalp vertices on the crowd template")


func test_crowd_temples_clear_ear_rims() -> void:
	var shallowest := INF
	var steepest := 0.0
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p, true)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var data: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM1]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var rim := PackedVector3Array()
		var first := -1
		for i: int in points.size():
			var k := 4 * i
			if tags[k] == HumanMesh.PART_HEAD and tags[k + 2] == 0.75 and tags[k + 3] > 0.98:
				rim.append(points[i] * 1000.0)
			if first < 0 and tags[k] == HumanMesh.PART_HAIR:
				first = i
		if not check(first >= 0 and rim.size() == 12, kind + " scalp and both ear rims"):
			continue
		# A broad helix above the eye avoids a single pointed corner.
		for side: float in [-1.0, 1.0]:
			var front := -INF
			var back := INF
			for point: Vector3 in rim:
				if point.x * side > 0.0 and point.y > (p.eye_y + 0.05 * p.head_h) * 1000.0:
					front = maxf(front, point.z)
					back = minf(back, point.z)
			check((front - back) * 0.001 > 0.05 * p.head_h, kind + " upper ear breadth")
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		for cut: int in [BodyParams.HAIR_SHORT, BodyParams.HAIR_CURLY, BodyParams.HAIR_PONYTAIL]:
			var posed := points.duplicate()
			for i: int in range(first, first + 14 * 8 + 1):
				var k := 4 * i
				var delta := Vector3(data[k], data[k + 1], data[k + 2])
				if cut == BodyParams.HAIR_CURLY:
					posed[i] += delta
				elif cut == BodyParams.HAIR_PONYTAIL and delta.x == 0.0:
					var brow := absf(tags[k + 2] - 0.25) < 0.15
					posed[i] -= delta * (Vector3(0.0, 0.5, 0.2) if brow else Vector3(0.0, 0.9, 0.58))
				posed[i] *= 1000.0
			# Short and long cuts use the same scalp. The sideburns
			# above the ears stay fixed when the front locks reverse.
			var scale := p.head_h / 0.23
			for part: float in [-1.0, 1.0]:
				var parted := posed.duplicate()
				for i: int in range(first, first + 28):
					if data[4 * i] == 0.0 and data[4 * i + 1] != 0.0:
						var held := cut == BodyParams.HAIR_PONYTAIL and absf(tags[4 * i + 2] - 0.25) < 0.15
						var sweep := part * (0.45 if held else 1.0)
						parted[i] += Vector3(0.0, uv[i].x, uv[i].y) * (sweep * 1000.0)
				var hits := _rim_crossings(parted, mesh[Mesh.ARRAY_INDEX], tags, rim, HumanMesh.PART_HAIR)
				check_eq(hits, 0, "%s temple clears ear rims, cut %d part %d" % [kind, cut, part])
				var edges := PackedVector3Array()
				for col: int in range(2, 6):
					var i := first + col
					var a := parted[i]
					var b := parted[i + 14]
					check(b.y > a.y and parted[i + 28].y > b.y, "%s cut %d roots in order" % [kind, cut])
					var t := inverse_lerp(tags[4 * i + 3], tags[4 * (i + 14) + 3], 0.5)
					var edge := a.lerp(b, t)
					edges.append(edge)
					check(_touches_forehead(mesh, edge, 5.0 * scale),
						"%s cut %d part %d root %d meets forehead" % [kind, cut, part, col])
				var slope := part * (edges[1].y - edges[2].y) / scale
				shallowest = minf(shallowest, slope)
				steepest = maxf(steepest, slope)
				check(slope > 3.0 and slope < 21.0, "%s cut %d part %d fall %.2f mm" % [kind, cut, part, slope])
				for col: int in [0, 7]:
					# In profile the half-coverage edge should meet the ear
					# near eye level, then climb towards the forelock.
					var i := first + col
					var j := i + (1 if col == 0 else -1)
					var t := inverse_lerp(tags[4 * i + 3], tags[4 * (i + 14) + 3], 0.5)
					var u := inverse_lerp(tags[4 * j + 3], tags[4 * (j + 14) + 3], 0.5)
					var tip := parted[i].lerp(parted[i + 14], t)
					var corner := parted[j].lerp(parted[j + 14], u)
					var rise := corner - tip
					check(absf(tip.y * 0.001 - p.eye_y) < 0.05 * p.head_h, kind + " sideburn height")
					check(rise.z > 0.25 * rise.y and rise.z < 0.90 * rise.y, kind + " temple slope %.2f" % (rise.z / rise.y))
					var shift := (corner - posed[j].lerp(posed[j + 14], u)) * signf(tip.x) / (part * scale)
					check(shift.y > 3.5 and shift.y < 6.0 and shift.z < 0.0, kind + " sweep lifts and retreats at temple")
	print("    fall across the fringe %.2f to %.2f mm on a 230 mm head" % [shallowest, steepest])


# The half-coverage boundary can show a narrow fringe but cannot float
# a centimetre ahead of the face. Test the actual forehead triangles in mm.
func _touches_forehead(mesh: Array, edge: Vector3, tolerance: float) -> bool:
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var reach := Vector3.BACK * tolerance
	for j: int in range(0, indices.size(), 3):
		var a := indices[j]
		if tags[4 * a] != HumanMesh.PART_HEAD:
			continue
		if Geometry3D.segment_intersects_triangle(edge + reach, edge - reach, points[a] * 1000.0,
				points[indices[j + 1]] * 1000.0, points[indices[j + 2]] * 1000.0) != null:
			return true
	return false


func test_crowd_curl_offsets_follow_the_skull() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p, true)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var data: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM1]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var span := Vector2.ZERO
		var curls := Vector2.ZERO
		var count := 0
		var slope := 0.0
		for i: int in points.size():
			var k := 4 * i
			if tags[k] != HumanMesh.PART_HAIR:
				continue
			var offset := Vector3(data[k], data[k + 1], data[k + 2])
			# The shader rounds X and Y to segment indices before applying
			# the offset. A nonzero index would bind a lock to a leg.
			check(int(offset.x + 0.5) == 0 and int(offset.y + 0.5) == 0, kind + " rigid curl")
			check(offset.length() < 0.15 * p.head_h, kind + " bounded volume")
			# The tied style shares only the two YZ-only root rings.
			if count < 28:
				check(offset.x == 0.0, kind + " root can pull back for the ponytail")
				var col := count % 14
				if col < 1 or col > 6:
					check(uv[i] == Vector2.ZERO, kind + " part leaves ears and nape fixed")
				# The shader thins all eight front columns. Only the inner
				# six move as the part changes direction.
				check((absf(tags[k + 2] - 0.25) < 0.23) == (col <= 7), kind + " temple fade includes tips")
				check((offset.y != 0.0) == (col >= 1 and col <= 6), kind + " fringe carries the root flag")
				if absf(sin(tags[k + 2] * TAU)) < 0.40:
					check(offset.is_zero_approx(), kind + " closed root above ear")
			elif offset.x == 0.0:
				check(offset.is_zero_approx(), kind + " tied crown stays in place")
			if tags[k + 1] > 0.68 and tags[k + 1] < 0.90:
				var side := 0 if points[i].x < 0.0 else 1
				span[side] = maxf(span[side], absf(points[i].x))
				curls[side] = maxf(curls[side], absf(points[i].x + offset.x))
			slope = maxf(slope, uv[i].length())
			count += 1
		for side: int in 2:
			check(curls[side] > span[side] + 0.024 * p.head_h, kind + " curl fills out temple")
		check(slope > 0.05 and slope < 0.50, kind + " bounded curl normal tilt")


func test_crowd_receding_scalp_coverage() -> void:
	# The shared template keeps its receding cut on the head. Only the
	# balding instance uses this mask when its regular shell is hidden.
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p, true)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var segments: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM1]
		var nape := 0.0
		var temples := Vector2.ZERO
		var spill := 0
		for i: int in points.size():
			var k := 4 * i
			var coverage := segments[k + 3]
			if coverage == 0.0:
				continue
			var v := (points[i].y - p.chin_y) / p.head_h
			var depth := (points[i].z + 0.012 * p.height / 1.75) / p.head_h
			if tags[k] != HumanMesh.PART_HEAD or tags[k + 2] == 0.75 or v <= 0.05 or v >= 0.9 or depth > 0.12:
				spill += 1
			check(coverage > 0.0 and coverage <= 1.0, kind + " bounded hair blend")
			if v < 0.40 and depth < -0.25:
				nape = maxf(nape, coverage)
			if v > 0.50 and v < 0.70 and absf(depth) < 0.09:
				var side := 0 if points[i].x > 0.0 else 1
				temples[side] = maxf(temples[side], coverage)
		check_eq(spill, 0, kind + " bare forehead, crown, ears and neck")
		check(nape > 0.75, kind + " dense at the nape")
		for side: int in 2:
			check(temples[side] > 0.10 and temples[side] < 0.55, kind + " sparse above each ear")


func test_partial_parting_and_wisp_width() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	for seed_id: int in [51, 52, 442, 445]:
		p.seed = seed_id
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var first := -1
		for i: int in points.size():
			if tags[4 * i] == HumanMesh.PART_HAIR:
				first = i
				break
		if not check(first >= 0, "scalp present"):
			return
		# Skip the feathered hairline. A narrow part reveals a few
		# softer roots on one side without exposing the entire scalp.
		var soft := 0
		for row: int in range(5, 12):
			for col: int in 44:
				var opacity := tags[4 * (first + row * 44 + col) + 3]
				if opacity < 0.94:
					soft += 1
					check(opacity > 0.4 and col >= 6 and col <= 16, "roots confined to the front parting")
		check(soft >= 2 and soft < 24, "a narrow, visible parting")
		# At five metres and 42 degrees vertical FOV, one 900p pixel
		# covers 4.3 mm. Keep a readable root as the end tapers.
		var start := first + 44 * 20 + 1
		var visible := 0
		for k: int in 15:
			var i := start + 7 * k
			if points[i].distance_to(points[i + 1]) > 0.0086:
				visible += 1
		print("    seed %d soft part samples %d, bundles over 8.6 mm %d/15" % [seed_id, soft, visible])
		check(visible >= 9, "most bundles span two source pixels before projection")


func test_lock_flow_across_part() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_LONG
	for seed_id: int in [51, 52, 442, 445]:
		p.seed = seed_id
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var first := -1
		for i: int in range(0, tags.size(), 4):
			if tags[i] == HumanMesh.PART_HAIR:
				first = i / 4
				break
		check(first >= 0, "scalp present")
		if first < 0:
			return
		# Compare flow from the hairline toward the crown on two
		# mirrored meridians. Parallel grooves give almost no change.
		var arc := PackedFloat32Array()
		for col: int in [7, 15]:
			var root := first + 44 * 2 + col
			var upper := first + 44 * 11 + col
			arc.append(360.0 * (tags[upper * 4 + 2] - tags[root * 4 + 2]))
		var spread := absf(arc[0] - arc[1])
		print("    seed %d flow spread %.1f degrees" % [seed_id, spread])
		check(spread > 7.0 and spread < 35.0, "lock flow diverges gently on opposite sides")


func test_tied_sideburn_tapers_without_thinning_the_temples() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for id: Dictionary in [Capture.RESIDENTS[1], Capture.AGE_CAST[4]]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(id)
		m._hair_shell(20, BodyParams.HAIR_PONYTAIL, HumanMesh.PART_HAIR)
		# The two narrow tips extend below the neighbouring hairline.
		# UV.y below zero blends skin into those fibres in the near shader.
		for col: int in [1, 21]:
			var tip := -m._uv[44 + col].y
			var mid := -m._uv[88 + col].y
			var top := -m._uv[132 + col].y
			check(tip > 0.45 and tip < 0.90, "skin shows through the end of the lock")
			check(tip > mid and mid > top and top < 0.30, "progressively denser toward the scalp")
			for neighbour: int in [col - 1, col + 1]:
				check(-m._uv[44 + neighbour].y < 0.30, "retain coverage above and beside the ear")


func test_tied_roots_rise_at_front_and_trail_on_heavy_side() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var p := BodyParams.from_identity(Capture.RESIDENTS[1])
	# Keep the walker's head and reverse the part with an odd seed.
	for seed_id: int in [p.seed, 51]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, BodyParams.HAIR_PONYTAIL, HumanMesh.PART_HAIR)
		# Negative UV.y lets the skin show through the sparse roots.
		# Both sides should fill in before reaching the crown.
		for col: int in [4, 18]:
			var edge := m._uv[44 * 2 + col].y
			check(edge < -0.10 and edge > -0.35, "partial coverage just above the temple")
			check(absf(m._uv[44 * 4 + col].y) < 0.025, "dense swept roots")
			check(m._uv[44 * 5 + col].y > 0.0, "full coverage above the temple")
		check_eq(m._uv[44 * 2 + 11].y, 0.0, "forehead remains dense")
		# Follow the visible edge at mean strand noise across the two
		# temples and forehead. Measure height relative to the chin.
		var heights: Array[float] = []
		for col: int in [5, 11, 17]:
			for row: int in range(1, 6):
				var i := 44 * row + col
				var a := m._c0[4 * (i - 44) + 3]
				var b := m._c0[4 * i + 3]
				if a < 0.5 and b >= 0.5:
					var y := lerpf(m._v[i - 44].y, m._v[i].y, inverse_lerp(a, b, 0.5))
					heights.append((y - p.chin_y) / p.head_h)
					break
		if not check(heights.size() == 3, "visible roots on both temples and forehead"):
			continue
		var heavy := 2 if seed_id & 1 else 0
		# From just above the ear toward the forehead, the longer
		# sweep used to jump up and flatten into a horizontal shelf.
		for k: int in range(2, 6):
			var col := k if heavy == 0 else 22 - k
			var next_col := col + 1 if heavy == 0 else col - 1
			var rise := (m._v[next_col].y - m._v[col].y) / p.head_h
			check(rise > 0.01 and rise < 0.09, "gradual rise across the heavier temple")
		for col: int in [2, 3, 18, 19]:
			for row: int in 2:
				var at := (row * 44 + col) * 6
				check(m._idx[at + 2] == m._idx[at + 4], "tied roots do not fold back at either temple")
		var front := heights[1]
		print("    tied roots %d temple, front, temple " % seed_id, heights)
		check(front > 0.79 and front < 0.88, "tied roots lift clear of a loose fringe")
		check(absf(heights[2 - heavy] - front) < 0.06, "part side stays high")
		check(front - heights[heavy] > 0.065 and front - heights[heavy] < 0.18, "heavy side trails toward the ear")


func test_ponytail_spreads_below_the_tie() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in Capture.RESIDENTS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.p.hair_style = BodyParams.HAIR_PONYTAIL
		m._ponytail()
		# 102 vertices for the main bundle and at most 48 for loose locks.
		if not check(m._v.size() >= 102 and m._v.size() <= 150, "near tail vertex budget"):
			continue
		var mm := 230.0 / m.p.head_h
		var spans: Array[Vector2] = []
		var offset := 0.0
		for row: int in 10:
			var i := 10 * row
			var low := Vector3.INF
			var high := -Vector3.INF
			for col: int in 10:
				low = low.min(m._v[i + col])
				high = high.max(m._v[i + col])
			spans.append(Vector2(high.x - low.x, high.z - low.z) * mm)
			if row >= 3 and row <= 5:
				# Opposite pairs share a midpoint on any ellipse. Let the
				# free locks break that symmetry by a few millimetres.
				var a := m._v[i].lerp(m._v[i + 5], 0.5)
				var b := m._v[i + 2].lerp(m._v[i + 7], 0.5)
				offset = maxf(offset, a.distance_to(b) * mm)
		var middle := (spans[3] + spans[4] + spans[5]) / 3.0
		print("    ponytail width and depth in mm ", middle, ", midpoint offset ", offset)
		check(absf(spans[1].x - 42.0) < 0.2 and absf(spans[1].y - 40.0) < 0.2, "tie stays round")
		check(middle.x > 1.3 * spans[1].x and middle.x < 1.9 * spans[1].x, "fan opens below the tie")
		check(middle.y > 0.60 * middle.x and middle.y < 0.89 * middle.x, "profile retains depth")
		check(offset > 2.0 and offset < 10.0, "asymmetric lengths stay together")
		check(spans[9].x < 0.55 * middle.x and spans[9].y < 0.55 * middle.y, "tips taper in both views")


func test_ponytail_falls_toward_the_back_below_the_tie() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	# Use the same length and head on a thin layer and a raised hood.
	# At angle zero the ring vertex is on the centre plane in depth.
	var p := BodyParams.from_identity(Cast.RESIDENTS[1])
	var mm := 1750.0 / p.height
	p.top = BodyParams.Top.SHIRT
	p.ease = 0.012
	var shirt := HumanMesh.new()
	shirt.p = p
	shirt._ponytail()
	p.top = BodyParams.Top.HOODIE
	p.ease = 0.030
	var hood := HumanMesh.new()
	hood.p = p
	hood._ponytail()
	p.top = BodyParams.Top.SHIRT
	p.chest_d = 0.29 * p.height / 1.75
	p.ease = 0.012
	var broad := HumanMesh.new()
	broad.p = p
	broad._ponytail()
	var shoulder_lift := (shirt._v[80].z - broad._v[80].z) * mm
	check(shoulder_lift > 8.0 and shoulder_lift < 14.0, "make room for a broader back")
	var middle := (shirt._v[0].z - shirt._v[60].z) * mm
	var lower := (shirt._v[0].z - shirt._v[80].z) * mm
	check(middle > 60.0 and middle < 64.0, "keep the fan near the shoulder")
	check(lower > 73.0 and lower < 79.0, "bring the taper back toward the shirt")
	var below_tie := (shirt._v[0].z - shirt._v[30].z) * mm
	var hood_lift := (shirt._v[80].z - hood._v[80].z) * mm
	check(below_tie > 35.0 and below_tie < 46.0, "narrow gap behind the nape")
	check(hood_lift > 29.0 and hood_lift < 38.0, "give the hood extra clearance")


func test_crowd_ponytail_length_flag() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_PONYTAIL
	p.glasses = true
	p.seed = 12  # Short, oval brass frames.
	var short := CrowdRenderer.pack_look(p, 0.4)
	p.seed = 36  # Same frames, long.
	# Different seeds can change the five resting expression bits.
	var longer := CrowdRenderer.pack_look(p, 0.4)
	check_eq(longer.x, short.x - (1 << 24), "only the length flag changes in the shirt word")
	check_eq(longer.y, short.y, "skin and frame shape unchanged")
	check(short.z < 0 and longer.z < 0, "both frames stay brass")
	check_eq(absi(longer.z) & 0xffffff, absi(short.z) & 0xffffff, "preserve hair, outfit and frames")
	for phase: int in 43:
		p.seed = phase - 43
		var look := CrowdRenderer.pack_look(p, 0.4)
		var length := 0.235 + 0.064 * cos(TAU * phase / 43.0)
		check_eq(look.x < 0, length > 0.235, "nearest length for phase %d" % phase)
		# Mimic the outdoor and signed gaze bits set after packing.
		var flags := (1 << 20) | (7 << 21)
		var red := PackedFloat32Array([look.x | flags])[0]
		check_eq(int(red) & 0xffffff, short.x | flags, "preserve shirt, hair class and gaze")


func test_crowd_ponytail_profile() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.crowd = true
		m.detail = HumanMesh.DETAIL_CROWD
		m._ponytail()
		if not check_eq(m._v.size(), 27, kind + " five rings and two caps"):
			continue
		var s := m.p.height / 1.75
		var hs := m.p.head_h / 0.23
		var root := m._v[25] - Vector3.UP * 0.006
		check_eq(m._uv[25], Vector2.ZERO, kind + " tie stays fixed")
		check_eq(m._uv[26], m._uv[20], kind + " tip follows final ring")
		var span: Array[Vector2] = []
		for row: int in 5:
			var start := 5 * row
			var low := Vector3.INF
			var high := -Vector3.INF
			var adjust := m._uv[start]
			var centre_y := 0.0
			for i: int in range(start, start + 5):
				check_eq(m._uv[i], adjust, kind + " one offset per section")
				low = low.min(m._v[i])
				high = high.max(m._v[i])
				centre_y += m._v[i].y * 0.2
			span.append(Vector2(high.x - low.x, high.z - low.z) / hs)
			var u := m._c0[4 * start + 1]
			# Use the centroid to ignore the two staggered ends.
			var drop := root.y - centre_y
			check_near(drop / s, 0.194 * u, 0.0001, kind + " short fall")
			check_near((drop + adjust.y) / s, 0.276 * u, 0.0001, kind + " long fall")
			# The extremes of the pentagon are symmetric in depth.
			var sweep := root.z - 0.5 * (low.z + high.z)
			var hood := 0.072 * (1.0 - pow(1.0 - u, 2.4))
			check(adjust.x >= 0.0, kind + " never pull the ends into the hood")
			check_near((sweep + adjust.x) / s, maxf(sweep / s, hood), 0.0001, kind + " clear the shared hood")
			if row == 4:
				check(high.y - low.y > 0.015 * hs, kind + " ends fall at different heights")
			if row >= 3:
				check(sweep > 0.035 * hs, kind + " no hook back into the collar")
		check(span[2].x > 1.4 * span[1].x, kind + " fan opens under the tie")
		check(span[2].y > 0.60 * span[2].x and span[2].y < 0.90 * span[2].x, kind + " oval profile")
		check(span[4].length() < 0.50 * span[2].length(), kind + " taper towards the end")


func test_tail_locks_follow_the_bundle() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.top = BodyParams.Top.HOODIE
	# Check every possible phase, including both orders of the tips.
	for phase: int in 43:
		p.seed = phase
		var m := HumanMesh.new()
		m.p = p
		m._ponytail()
		if not check(m._v.size() > 102, "loose tips on the near tail"):
			return
		var section := PackedVector2Array()
		for i: int in range(30, 40):
			section.append(Vector2(m._v[i].x, m._v[i].z))
		var tips := PackedFloat32Array()
		for i: int in range(102, m._v.size()):
			var u := m._uv[i].y
			var row := roundi(u * 9.0)
			var bundle := row * 10
			if row == 3:
				var point := Vector2(m._v[i].x, m._v[i].z)
				check(Geometry2D.is_point_in_polygon(point, section), "lock starts inside the bundle")
			# Skinning must keep the lock attached through turns.
			check_eq(m._bones.slice(i * 4, i * 4 + 4), m._bones.slice(bundle * 4, bundle * 4 + 4), "same joints")
			check_eq(m._w.slice(i * 4, i * 4 + 4), m._w.slice(bundle * 4, bundle * 4 + 4), "same weights")
			var near_mm := INF
			for col: int in [6, 9]:
				near_mm = minf(near_mm, m._v[i].distance_to(m._v[bundle + col]) * 230.0 / p.head_h)
			check(near_mm < 28.0, "no detached loops")
			# Each lock ends at a single point before the next root.
			if i == m._v.size() - 1 or m._v[i].y < m._v[i + 1].y:
				tips.append(m._v[i].y)
		if check_eq(tips.size(), 2, "two distinct ends"):
			check(absf(tips[0] - tips[1]) > 0.01, "ends staggered in height")
	var far := HumanMesh.new()
	far.p = p
	far.crowd = true
	far.detail = HumanMesh.DETAIL_CROWD
	far._ponytail()
	check_eq(far._v.size(), 27, "crowd keeps five rings and two caps")


func test_ponytail_ends_separate_in_profile() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_PONYTAIL
	for phase: int in 43:
		var m := HumanMesh.new()
		p.seed = phase
		m.p = p
		m._ponytail()
		if not check_eq(m._v.size(), 148, "same ten rings, two caps and two loose locks"):
			return
		# Find the longer lock, whichever side carries it. The four
		# vertices before its tip share the bundle's penultimate row.
		var tip := -1
		var short_tip := -1
		for i: int in range(102, m._v.size()):
			if m._uv[i].y == 1.0:
				tip = i
			elif i + 1 == m._v.size() or m._uv[i + 1].y < m._uv[i].y:
				short_tip = i
		if not check(tip >= 106, "loose lock reaches the last row"):
			return
		if not check(short_tip >= 106, "short lock ends on the other side"):
			return
		# Even when swept past the previous ring, the tip must have
		# four outward faces. The last ring runs from +X toward +Z.
		var sides := 0
		for at: int in range(0, m._idx.size(), 3):
			if m._idx[at + 1] == tip:
				sides += 1
		check_eq(sides, 4, "consistent winding around the swept tip")
		var edge := INF
		for i: int in range(80, 90):
			edge = minf(edge, m._v[i].z)
		var mm := 230.0 / p.head_h
		# Compare depth near the ends to the middle before the trailing
		# lock projects over the bundle in profile.
		var depth: Array[float] = []
		for row: int in range(4, 9):
			var front := -INF
			var back := INF
			for col: int in 10:
				var z := m._v[row * 10 + col].z
				front = maxf(front, z)
				back = minf(back, z)
			depth.append(front - back)
		# Widening only the last two rows still leaves a thin strip in profile.
		check(depth[1] > 0.95 * depth[0] and depth[1] < 1.15 * depth[0], "open gradually below the tie")
		check(depth[2] > 0.85 * depth[0] and depth[2] < 1.15 * depth[0], "keep depth through the middle")
		check(depth[3] > 0.75 * depth[0] and depth[3] < depth[0], "keep the fan open above the tips")
		check(depth[4] > 0.54 * depth[0] and depth[4] < 0.76 * depth[0], "soft taper before the tips")
		var gap := (edge - m._v[tip - 3].z) * mm
		# Compare depths at the same height. The shorter tip crosses
		# the opening without filling the entire gap in profile.
		var short := m._v[short_tip]
		var inner := m._v[tip - 3]
		var t := inverse_lerp(inner.y, m._v[tip].y, short.y)
		check(t > 0.15 and t < 0.55, "overlap near the top of the exposed lock")
		check(absf(short.z - lerpf(inner.z, m._v[tip].z, t)) * mm < 4.3, "tips overlap within a pixel in profile")
		var above := INF
		for i: int in range(70, 80):
			above = minf(above, m._v[i].z)
		check((above - m._v[tip - 7].z) * mm < 4.3, "no long fork above the last two rows")
		var width := (m._v[tip - 3].z - m._v[tip - 1].z) * mm
		var trail := (m._v[101].y - m._v[tip].y) * mm
		# A 900p pixel spans 4.3 mm at 5 m and 42 degrees. Keep a
		# small break in profile and avoid a second floating bundle.
		check(gap > 7.0 and gap < 13.0, "visible break before the tip")
		check(width > 6.0 and width < 10.0, "a tapered lock survives downsampling")
		check(trail > 3.0 and trail < 15.0, "loose tip ends below the central cap")
		# At 5 m the last ring should narrow to about two pixels.
		# Check the strand separately so it cannot hook towards the neck
		# as the solid part thins. A pack can push it farther out.
		var stagger := (m._v[82].y - m._v[87].y) * mm
		check(stagger > 3.5 and stagger < 8.0, "shirt side tapers before the rear edge")
		var end_min := INF
		var end_max := -INF
		var end_y := 0.0
		for i: int in range(90, 100):
			end_y += m._v[i].y
			end_min = minf(end_min, m._v[i].z)
			end_max = maxf(end_max, m._v[i].z)
		var end_mm := (end_max - end_min) * mm
		var drop := (end_y / 10.0 - m._v[101].y) * mm
		check(drop > 2.0 and drop < 4.3, "round off the core within one pixel")
		var centre := 0.5 * (m._v[tip - 3].z + m._v[tip - 1].z)
		check(end_mm > 6.0 and end_mm < 11.0, "thin without losing the last ring")
		check((m._v[tip].z - centre) * mm < 4.3, "less than one pixel of inward curl")
		# In the descending strip both triangles must share the same
		# diagonal in opposite directions, even at the uneven ends.
		for at: int in range(7 * 60, 9 * 60, 6):
			check_eq(m._idx[at + 1], m._idx[at + 5], "consistent winding at the taper")


func test_short_front_and_curly_outline() -> void:
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(BodyParams.canonical("male"))
	m.p.age = 32
	var peaks: Array[float] = []
	# Hold age, head and part constant while varying the resident's cut.
	for seed_id: int in [43, 52]:
		m.p.seed = seed_id
		var c := m._hairline(BodyParams.HAIR_SHORT, 0, 1, 0.3)
		var z := sqrt(1.0 - 0.45 * 0.45)
		var left := m._hairline(BodyParams.HAIR_SHORT, -0.45, z, 0.3)
		var right := m._hairline(BodyParams.HAIR_SHORT, 0.45, z, 0.3)
		peaks.append((left + right) * 0.5 - c)
	check(peaks.min() < 0.0 and peaks.max() > 0.03, "both a lifted centre and a peaked fringe")
	m.p.hair_style = BodyParams.HAIR_CURLY
	var mesh := HumanMesh.build(m.p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var centre := Vector3(0, m.p.eye_y, -0.012 * m.p.height / 1.75)
	# Measure neighbouring radial differences around the upper shell.
	for i: int in points.size():
		if tags[4 * i] != HumanMesh.PART_HAIR:
			continue
		var first := i + 44 * 15
		var relief := 0.0
		for j: int in 44:
			var r := points[first + j].distance_to(centre)
			relief += absf(r - points[first + (j + 1) % 44].distance_to(centre))
		relief *= 1000.0 / 44
		print("    curly crown mean step %.1f mm" % relief)
		check(relief > 4.0 and relief < 9.0, "distinct curls below the crown")
		return
	check(false, "curly scalp present")


func test_curly_crown_rounds_off() -> void:
	# The high points of the outer curls used to form a flat shelf.
	# Compare their height to the centre on a 230 mm head.
	const SEEDS := [52, 51, 43, 442, 119]
	const KINDS := ["male", "female", "male", "female", "elder"]
	const CAP := 44 * 20
	var heights: Array[float] = []
	for k: int in SEEDS.size():
		var d := BodyParams.canonical(KINDS[k])
		d.appearance_seed = SEEDS[k]
		d.hair_style = BodyParams.HAIR_CURLY
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(d)
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		if not check_eq(m._v.size(), CAP + 1 + 15 * 7, "same scalp and lock budget"):
			continue
		var scale := 230.0 / m.p.head_h
		var apex := m._v[CAP]
		heights.append((apex.y - m.p.height) * scale)
		var drop := INF
		var coverage := 1.0
		for i: int in CAP:
			var offset := (m._v[i] - apex) * scale
			var radius := Vector2(offset.x, offset.z).length()
			if radius >= 48.0 and radius <= 66.0:
				drop = minf(drop, -offset.y)
			if m._c0[4 * i + 1] >= 0.90:
				coverage = minf(coverage, m._c0[4 * i + 3])
		print("    seed %d crown drop %.1f mm" % [SEEDS[k], drop])
		check(drop > 6.0 and drop < 14.0, "outer curls below a rounded crown")
		check(coverage > 0.90, "dense coverage at the crown")
	check(heights.size() == SEEDS.size() and heights.max() - heights.min() > 4.0, "vary the height of the curls")


func test_curly_fringe_contour() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_CURLY
	p.age = 38
	# Include the red curls in the five-metre view and both part directions.
	for seed_id: int in [2701165020404226016, 43, 119, 442, 445]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		check_eq(m._v.size(), 44 * 20 + 1 + 15 * 7, "same shell and fifteen tapered locks")
		# Follow the cutout boundary at mean strand noise. Interpolate
		# rest height along each lock, in mm on a 230 mm head.
		var heights: Array[float] = []
		for col: int in range(7, 16):
			for row: int in range(1, 6):
				var i := 4 * (44 * row + col)
				var prev := i - 4 * 44
				var a := m._c0[prev + 3]
				var b := m._c0[i + 3]
				if a < 0.5 and b >= 0.5:
					var t := inverse_lerp(a, b, 0.5)
					heights.append(230.0 * lerpf(m._c0[prev + 1], m._c0[i + 1], t))
					break
		if not check(heights.size() == 9, "fringe grows from sparse to opaque across the forehead"):
			continue
		# Compare each root with its neighbours so a broad sweep
		# survives while single-column spikes count against the cut.
		var error := 0.0
		for col: int in range(1, 8):
			var delta := heights[col] - 0.5 * (heights[col - 1] + heights[col + 1])
			error += delta * delta
		var rms := sqrt(error / 7.0)
		var span: float = heights.max() - heights.min()
		print("    curly fringe %d local RMS %.1f mm, span %.1f mm" % [seed_id, rms, span])
		check(rms > 1.0 and rms < 5.5 and span > 20.0, "soft irregular roots retain the swept fringe")


func test_curly_fringe_normals_face_outward() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var p := BodyParams.from_identity(Capture.RESIDENTS[0])
	var centre := Vector3(0.0, p.chin_y + 0.5 * p.head_h, -0.012 * p.height / 1.75)
	# The red curls and a reversed part. Steep ribbon ends used to read
	# as dark holes above the brow. Keep some tilt for individual curls.
	for seed_id: int in [p.seed, 51]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, BodyParams.HAIR_CURLY, HumanMesh.PART_HAIR)
		var normals := m._normals()
		var first := m._v.size() - 15 * 7
		var worst := 1.0
		for i: int in range(first, first + 8 * 7):
			var radial := (m._v[i] - centre).normalized()
			worst = minf(worst, normals[i].dot(radial))
		print("    curly fringe %d minimum outward cosine %.3f" % [seed_id, worst])
		check(worst > 0.74 and worst < 0.999, "fringe follows the scalp without flattening every curl")
		var shell := 1.0
		for row: int in 5:
			for col: int in range(6, 17):
				var index := row * 44 + col
				var radial := (m._v[index] - centre).normalized()
				shell = minf(shell, normals[index].dot(radial))
		print("    curly roots minimum outward cosine %.3f" % shell)
		check(shell > 0.80 and shell < 0.999, "light spreads across raised roots while retaining relief")


func test_curly_sideburn_spans_two_roots() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_CURLY
	var drops: Array[float] = []
	for seed_id: int in [52, 51, 43, 442, 119]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		# Ring zero is discarded. On the first covered ring, check the
		# drop ahead of the ear and the turn back towards the forehead.
		for ear: int in [44, 66]:
			var step := 1 if ear == 44 else -1
			var tip := m._v[ear + step].y
			var drop := (m._v[ear].y - tip) / p.head_h
			var rise := (m._v[ear + 2 * step].y - tip) / p.head_h
			drops.append(drop)
			check(drop > 0.0 and drop < 0.060, "a short curl hangs ahead of each ear")
			check(rise > 0.0 and rise < 0.035, "the next root turns up gently")
		# Both outward triangles of each rising strip should traverse
		# their shared diagonal in opposite directions. A fold makes
		# _strip reverse one face and pinches the highlight.
		for col: int in [2, 19]:
			for row: int in 2:
				var at := (row * 44 + col) * 6
				check(m._idx[at + 2] == m._idx[at + 4], "consistent winding up the temple")
	check(drops.max() - drops.min() > 0.015, "length varies across the cast")


func test_curly_temple_tapers_ahead_of_the_ear() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_CURLY
	var centre := Vector3(0.0, p.chin_y + 0.5 * p.head_h, -0.012 * p.height / 1.75)
	for seed_id: int in [52, 51, 43, 442, 119]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		# Compare average lift in front of each ear to the fuller curls
		# just behind it, excluding fringe wisps and the crown.
		var total := Vector2.ZERO
		var counts := Vector2.ZERO
		for i: int in 44 * 20:
			var h := m._c0[4 * i + 1]
			if h < 0.53 or h > 0.72:
				continue
			var theta := m._uv[i].x * TAU
			var z := sin(theta)
			if not ((z > 0.08 and z < 0.36) or (z < -0.15 and z > -0.50)):
				continue
			var k := 0 if z > 0.0 else 1
			var radius := m._head_r(cos(theta), z, h, false)
			var scalp := centre + Vector3(radius * cos(theta), (h - 0.5) * p.head_h, radius * z)
			total[k] += m._v[i].distance_to(scalp)
			counts[k] += 1
		if not check(counts.x > 0.0 and counts.y > 0.0, "both sides of the ear sampled"):
			continue
		var lift := total / counts
		check(lift.x > 0.55 * lift.y and lift.x < 0.86 * lift.y, "taper curls without baring the ear")


func test_long_hair_edge_coverage() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_LONG
	for seed_id: int in [436, 445]:
		p.seed = seed_id
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var hair := PackedInt32Array()
		for i: int in range(0, tags.size(), 4):
			if tags[i] == HumanMesh.PART_HAIR_LONG:
				hair.append(i)
		if not check_eq(hair.size(), 98 + 28 * 24, "two cheek locks and the original curtain budget"):
			return
		var thin := 0
		for row: int in 28:
			for col: int in 12:
				var start := 98 + row * 24
				var front := hair[start + col]
				var back := hair[start + 23 - col]
				var density := tags[front + 3]
				check_eq(tags[front + 2], tags[back + 2], "both sides follow the same strands")
				check_eq(density, tags[back + 3], "cutouts pass through both layers")
				# The near shader varies coverage by at most 0.44 before
				# a 0.5 cutout. The central mass must stay fully opaque.
				if density < 0.94:
					thin += 1
					check(row >= 20 or (row >= 8 and (col < 3 or col > 8)), "only free edges can separate")
		print("    seed %d sparse edge samples %d/336" % [seed_id, thin])
		check(thin > 40 and thin < 160, "sparse edges around a dense centre")


func test_loose_lock_tapers_below_the_ear() -> void:
	# The profile walker and a cut parted on the other side. The two
	# locks end the shell, each with eight hexagonal rings and a cap.
	for seed_id: int in [51, 442]:
		var d := BodyParams.canonical("female")
		d.appearance_seed = seed_id
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(d)
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		m._hair_shell(20, BodyParams.HAIR_LONG, HumanMesh.PART_HAIR)
		var first := m._v.size() - 98
		var loose := first if m._v[first + 48].y < m._v[first + 97].y else first + 49
		# A loose tip below the jaw reappears under the chin in profile.
		var tip := (m._v[loose + 48].y - m.p.chin_y) / m.p.head_h
		check(tip >= 0.0 and tip < 0.06, "free end stops at the jaw")
		for lock: int in [first, first + 49]:
			var previous := INF
			var last_depth := INF
			for ring: int in 8:
				var start := lock + ring * 6
				var depth := m._v[start + 1].z - m._v[start + 5].z
				var width := m._v[start].x - m._v[start + 3].x
				var aspect := depth / width
				if lock == loose:
					check(depth < last_depth, "no mid-cheek bulge")
					if ring == 3:
						check(depth < 0.065 * m.p.head_h, "keep the cheek visible in profile")
					last_depth = depth
				if lock != loose or ring <= 3:
					check(aspect > 1.5 and aspect < 1.6, "retain the tucked side and upper lock")
				else:
					check(aspect < previous, "progressively narrow the profile below the lobe")
				previous = aspect
			if lock == loose:
				check(previous > 0.75 and previous < 1.0, "free end retains breadth without a deep profile")


func test_long_layers_overlap_behind_the_ear() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in Capture.RESIDENTS:
		var p := BodyParams.from_identity(identity)
		p.hair_style = BodyParams.HAIR_LONG
		var m := HumanMesh.new()
		m.p = p
		m.detail = HumanMesh.DETAIL_NEAR
		m._hair_curtain(28, HumanMesh.PART_HAIR_LONG)
		var axis := Vector2(0.0, -0.012 * p.height / 1.75)
		var emergence := 0
		# The two columns at either end follow the ears. Between them
		# the hanging layer starts inside the skull and must emerge
		# before the cap rolls under the back of the head.
		for row: int in 9:
			for col: int in range(2, 10):
				var point := m._v[row * 24 + col]
				var height := (point.y - p.chin_y) / p.head_h
				var radial := Vector2(point.x, point.z) - axis
				var dir := radial.normalized()
				var gap := (radial.length() - m._head_r(dir.x, dir.y, height, false)) / p.head_h
				if row == 0:
					check(gap < -0.02, "roots start under the crown")
				elif height > 0.25 and height < 0.36:
					emergence += 1
					check(gap > 0.01, "locks cover the nape without patches of scalp")
		check(emergence >= 8, "sample a full arc behind the ears")


func test_long_forehead_roots_show_skin_between_dense_locks() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in Capture.RESIDENTS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.p.hair_style = BodyParams.HAIR_LONG
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		for col: int in range(7, 16):
			var outer := -m._uv[44 + col].y
			var inner := -m._uv[3 * 44 + col].y
			check(outer > inner and outer < 0.7 and inner > 0.0, "scalp fades beneath the forelock")
			check(m._uv[5 * 44 + col].y > 0.0, "full coverage returns before the crown")


func test_long_fringe_shares_light_with_the_temple() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in Capture.RESIDENTS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.p.hair_style = BodyParams.HAIR_LONG
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		var normals := m._normals()
		var head := Vector3(0.0, m.p.chin_y + 0.5 * m.p.head_h, -0.012 * m.p.height / 1.75)
		var relief := 0.0
		for row: int in 5:
			for col: int in range(2, 21):
				var at := row * 44 + col
				relief = maxf(relief, normals[at].angle_to(m._v[at] - head))
		check(relief < deg_to_rad(26.0), "swept roots avoid a black stripe in grazing sun")
		check(relief > deg_to_rad(8.0), "locks still turn away from the scalp")


func test_short_fringe_sweep() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	const SHELL := 44 * 20 + 1
	# Hold the grey walker's head fixed and reverse the part.
	var p := BodyParams.from_identity(Capture.AGE_CAST[2])
	for seed_id: int in [51, 52, 43, 119]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		if not check_eq(m._v.size(), SHELL + 15 * 7, "same short shell and wisp budget"):
			continue
		# Measure local scalloping on the lowest ring independently
		# of the broad sweep. Distances use a 230 mm reference head.
		var error := 0.0
		for col: int in range(8, 15):
			var i := 4 * col + 1
			var delta := m._c0[i] - 0.5 * (m._c0[i - 4] + m._c0[i + 4])
			error += delta * delta
			for row: int in range(1, 6):
				i += 4 * 44
				check(m._c0[i] > m._c0[i - 4 * 44], "fringe rows rise without folding back")
		var rms := 230.0 * sqrt(error / 7.0)
		var widths: Array[float] = []
		for k: int in 8:
			var start := SHELL + 7 * k
			widths.append(230.0 * m._v[start].distance_to(m._v[start + 1]) / p.head_h)
		var spread: float = widths.max() - widths.min()
		print("    short fringe %d local RMS %.2f mm, width spread %.2f mm" % [seed_id, rms, spread])
		check(rms < 3.5, "avoid single-column scallops across the short fringe")
		check(spread > 7.0 and widths.min() > 6.0 and widths.max() < 16.0, "mix wisps with broader sections")


func test_receding_locks_thin_before_the_tip() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	const SHELL := 44 * 20 + 1
	var p := BodyParams.from_identity(Capture.AGE_CAST[0])
	p.hair_style = BodyParams.HAIR_SHORT
	for seed_id: int in [p.seed, 51, 52]:
		p.seed = seed_id
		for age: float in [25.0, 49.0, 61.0]:
			p.age = age
			var m := HumanMesh.new()
			m.p = p
			m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
			if not check_eq(m._v.size(), SHELL + 15 * 7, "keep the short hair budget"):
				return
			# Compare the last full span with the root. The two central
			# locks should separate earlier as the hairline recedes.
			for k: int in [3, 4, 9]:
				var i := SHELL + 7 * k
				var width := m._v[i].distance_to(m._v[i + 1])
				var end := m._v[i + 4].distance_to(m._v[i + 5])
				var ratio := end / width
				if k == 9 or age == 25.0:
					check_near(ratio, 5.0 / 9.0, 0.001, "keep crown and full fringe widths")
				elif age == 49.0:
					check(ratio > 0.30 and ratio < 0.48, "gradual separation")
				else:
					check(ratio > 0.15 and ratio < 0.28, "keep a narrow visible tip")


func test_receding_forelock_taper() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# Hold the street walker's head fixed. The two receding corners
	# can crowd several rows into a single column in front view.
	var p := BodyParams.from_identity(Capture.AGE_CAST[0])
	p.hair_style = BodyParams.HAIR_SHORT
	var peaks: Array[float] = []
	for seed_id: int in [p.seed, 51, 52, 73, 119]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		# The first two rings are mostly discarded. Follow the next
		# ring from temple to temple, allowing one loose tip at a time.
		const START := 2 * 44 + 7
		var steepest := 0.0
		var lowest := INF
		for i: int in range(START, START + 7):
			var delta := m._v[i] - m._v[i + 2]
			check(delta.x > 0.0, "columns stay ordered across the forehead")
			steepest = maxf(steepest, absf(delta.y) / maxf(delta.x, 0.0001))
			lowest = minf(lowest, m._v[i + 1].y)
		var temple := minf(m._v[START].y, m._v[START + 8].y)
		peaks.append((temple - lowest) / p.head_h)
		check(steepest < 1.75, "forelock tapers toward both temples")
	check(peaks[0] > 0.055 and peaks.min() < 0.025, "retain both peaked and flatter cuts")


func test_receding_fringe_rounds_into_the_temple() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var p := BodyParams.from_identity(Capture.AGE_CAST[0])
	p.hair_style = BodyParams.HAIR_SHORT
	# Both part directions, including a naturally flatter crop. Measure
	# the local point on the heavy side apart from the central sweep.
	for seed_id: int in [p.seed, 51, 52, 73, 442]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		var column := 16 if seed_id & 1 else 6
		var i := 4 * (2 * 44 + column) + 1
		var point := m._c0[i] - 0.5 * (m._c0[i - 4] + m._c0[i + 4])
		check(absf(point) < 0.018, "no spike or notch on the first visible ring at the temple")
		for row: int in 4:
			check(m._c0[i + 4 * 44] > m._c0[i], "locks rise toward the crown")
			i += 4 * 44


func test_short_locks_stay_below_crest_and_separate() -> void:
	# Include the short blond cut from the five-metre resident capture.
	for seed_id: int in [-221004274964534385, 43, 52, 119]:
		var d := BodyParams.canonical("male")
		d.appearance_seed = seed_id
		var p := BodyParams.from_identity(d)
		p.hair_style = BodyParams.HAIR_SHORT
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var hair := PackedVector3Array()
		for i: int in points.size():
			if tags[4 * i] == HumanMesh.PART_HAIR:
				hair.append(points[i])
		const SHELL := 44 * 20 + 1
		if not check_eq(hair.size(), SHELL + 15 * 7, "keep the short scalp and lock budget"):
			return
		var crown := -INF
		var lock := -INF
		for i: int in SHELL:
			crown = maxf(crown, hair[i].y)
		for i: int in range(SHELL, hair.size()):
			lock = maxf(lock, hair[i].y)
		# A single high ribbon forms a visible point above a smooth cap.
		check(lock - crown < p.head_h * 0.008, "no isolated ridge above the short crown")
		var gap := INF
		for k: int in 7:
			var tip := SHELL + 7 * k + 6
			gap = minf(gap, hair[tip].x - hair[tip + 7].x)
		print("    seed %d lock above crest %.1f mm, smallest fringe separation %.1f mm" % [seed_id, 1000 * (lock - crown), 1000 * gap])
		check(gap > p.head_h * 0.015, "short fringe tips stay distinct in front view")


func test_crown_silhouette() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	const CENTRE := Vector2i(16, 7)
	for laptop: bool in [true, false]:
		var image := Image.create(33, 19, false, Image.FORMAT_RGB8)
		var sky := Color8(200, 200, 200) if laptop else Color8(20, 20, 20)
		var hair := Color8(70, 70, 70) if laptop else Color8(120, 120, 120)
		image.fill(sky)
		check_eq(Capture.crown_silhouette(image, CENTRE, laptop), Vector2.ZERO, "no hair in crop")
		image.fill_rect(Rect2i(4, 7, 13, 12), hair)
		image.fill_rect(Rect2i(20, 7, 8, 12), hair)
		image.set_pixel(8, 3, hair)
		if not laptop:
			# The Medium backdrop can reach 61 above the forehead.
			image.fill_rect(Rect2i(10, 0, 4, 2), Color8(61, 61, 61))
		var result := Capture.crown_silhouette(image, CENTRE, laptop)
		check_eq(result.x, 11.0, "the longest lock spans eleven complete triples")
		check_near(result.y, 6.5, 0.001, "interpolate the edge below a stray pixel")
		image.fill_rect(Rect2i(0, 7, 4, 12), hair)
		check_eq(Capture.crown_silhouette(image, CENTRE, laptop), Vector2.ZERO, "clipped at side")
		image.fill(sky)
		image.fill_rect(Rect2i(10, 0, 13, 19), hair)
		check_eq(Capture.crown_silhouette(image, CENTRE, laptop), Vector2.ZERO, "clipped at top")


func test_short_crown_profile_span() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# At five metres the upper 1.8% of an adult head is about one
	# output pixel. Include the loose locks in the profile silhouette.
	for identity: Dictionary in Capture.AGE_CAST:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.p.hair_style = BodyParams.HAIR_SHORT
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		var peak := -INF
		for point: Vector3 in m._v:
			peak = maxf(peak, point.y)
		var rear := INF
		var front := -INF
		var forelock := -INF
		for point: Vector3 in m._v:
			if point.y >= peak - 0.018 * m.p.head_h:
				rear = minf(rear, point.z)
				front = maxf(front, point.z)
			if point.z >= 0.18 * m.p.head_h:
				forelock = maxf(forelock, point.y)
		var span := (front - rear) / m.p.head_h
		print("    age %d short crown profile span %.3f head heights" % [m.p.age, span])
		check(span > 0.14 and span < 0.30, "round the crown without a spike or a flat shelf")
		# A narrow apex can still sit above a square ledge. At the front
		# of the sweep leave at least 2.5 output pixels of fall at five metres.
		var fall := (peak - forelock) / m.p.head_h
		check(fall > 0.045 and fall < 0.16, "roll the upper locks down toward the brow")


func test_short_cut_follows_back_of_ear() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var falls: Array[float] = []
	for square: bool in [false, true]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(Capture.AGE_CAST[0])
		m.p.hair_style = BodyParams.HAIR_SHORT
		# Keep the same face, part and sweep phase across the two trims.
		if square:
			m.p.seed += 254
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		for step: int in [-1, 1]:
			# First visible ring, descending behind the left and right ear.
			var col := 44 + (42 if step < 0 else 24)
			var top := m._c0[4 * col + 1]
			var bend := m._c0[4 * (col + step) + 1]
			var base := m._c0[4 * (col + 2 * step) + 1]
			check(top > bend and bend > base, "continuous descent into the nape")
			if not square:
				falls.append(top - bend)
				check(top - bend > bend - base, "steeper behind the ear than at the neck")
			else:
				var gain := falls[0 if step < 0 else 1] - (top - bend)
				check(gain > 0.035 and gain < 0.09, "roughly two to five pixels more fall at five metres")


func test_short_nape_root_coverage() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# Rear resident, older street walker and one square-cut control.
	for slot: int in 3:
		var d := Capture.RESIDENTS[2].duplicate() if slot == 0 else Capture.AGE_CAST[slot - 1].duplicate()
		if slot == 0:
			d.hair_color = 2
		var p := BodyParams.from_identity(d)
		p.hair_style = BodyParams.HAIR_SHORT
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		if not check_eq(m._v.size(), 44 * 20 + 1 + 15 * 7, "same shell and wisp budget"):
			continue
		var centre_z := -0.012 * p.height / 1.75
		for col: int in range(31, 36):
			var tip := m._c0[4 * col + 3]
			var i := 44 + col
			var coverage := m._c0[4 * i + 3]
			if slot == 2:
				check(tip < 0.01 and coverage > 0.99, "a sharp barber trim remains possible")
				continue
			# Even maximum strand noise adds only 0.305 at the loose ends.
			check(tip > 0.05 and tip + 0.305 < 0.5, "root tips taper below the cutout")
			check(coverage > 0.78 and coverage < 0.92, "expose some scalp without holes")
			check(m._c0[4 * (i + 44) + 3] > 0.99, "dense locks above the transition")
			if slot == 0:
				check(m._uv[i].y < 0.0 and m._uv[i + 44].y > 0.0, "only the lowest dark roots show scalp")
			else:
				check(m._uv[i].y > m._c0[4 * i + 1], "retain shelter on silver hair")
			# A soft mask buried inside the neck still renders as a hard line.
			var angle := m._uv[i].x * TAU
			var skin := m._face_r(cos(angle), sin(angle), m._c0[4 * i + 1])
			var radius := Vector2(m._v[i].x, m._v[i].z - centre_z).length()
			check(radius > skin + 0.0003, "visible transition clears the nape")


func test_short_nape_contact_shade() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for slot: int in 4:
		var m := HumanMesh.new()
		var d := Capture.AGE_CAST[1 if slot == 1 else 0].duplicate()
		if slot == 3:
			d.hair_color = 1
		m.p = BodyParams.from_identity(d)
		m.p.hair_style = BodyParams.HAIR_MEDIUM if slot == 2 else BodyParams.HAIR_SHORT
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var first := m._v.size()
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		# Check the centre and both sides across the head's rear seam.
		# Column zero on the head corresponds to hair column 33.
		for col: int in [0, 2, m._jaw_columns - 2]:
			var angle := HumanMesh._theta(col, m._jaw_columns)
			var u := (angle + TAU if angle < 0.0 else angle) * 44.0 / TAU
			var left := 4 * (first + int(u)) + 1
			var root_y := lerpf(m._c0[left], m._c0[left + 4], u - int(u)) + 0.024
			var near_row := HumanMesh.HEAD_LEVELS.bsearch(root_y - 0.030)
			var far_row := HumanMesh.HEAD_LEVELS.bsearch(root_y - 0.075)
			var index := m._jaw_start + col
			var near_light := m._c0[4 * (index + m._jaw_columns * near_row) + 3]
			var far_light := m._c0[4 * (index + m._jaw_columns * far_row) + 3]
			if slot == 0:
				check(near_light > 0.78 and near_light < 0.90, "skin stays partly lit under the cut")
				check(far_light > near_light + 0.045 and far_light < 1.0, "shade fades down the neck")
			elif slot == 3:
				check(near_light > 0.90 and near_light < 1.0, "dark roots keep their softer gradient")
			else:
				check_eq(near_light, 1.0, "leave square trims and longer styles alone")
			check_eq(m._c0[4 * (index + 4 * m._jaw_columns) + 3], 1.0, "lower neck stays clear")


func test_short_nape_shelter() -> void:
	for seed_id: int in [3228521558039840543, 119, 442]:
		var d := BodyParams.canonical("male")
		d.appearance_seed = seed_id
		d.hair_color = 6
		var p := BodyParams.from_identity(d)
		p.hair_style = BodyParams.HAIR_SHORT
		for far: bool in [false, true]:
			var m := HumanMesh.new()
			m.p = p
			m.crowd = far
			m._hair_shell(8 if far else 20, p.hair_style, HumanMesh.PART_HAIR)
			var lower := 0
			var upper := 0
			var spill := 0.0
			for i: int in m._v.size():
				var height := m._c0[4 * i + 1]
				var shelter := m._uv[i].y - height
				var rear := -sin(m._uv[i].x * TAU)
				if far or i >= 44 * 20 or rear < 0.001 or height >= 0.70:
					spill = maxf(spill, shelter)
				elif rear > 0.66 and m._c0[4 * i + 3] > 0.95:
					# Compare dense visible hair, clear of the cutout at the roots.
					if height >= 0.36 and height <= 0.49:
						check(shelter > 0.15 and shelter < 0.25, "lower nape remains partly lit")
						lower += 1
					elif height >= 0.57 and height <= 0.65:
						check(shelter > 0.0 and shelter < 0.10, "shelter eases towards the crown")
						upper += 1
			check(spill < 0.00001, "no shelter on crowd, front, ears, crown or wisps")
			if not far:
				check(lower > 10 and upper > 10, "sample both levels across the nape")


func test_crown_contrast_excludes_single_fibres() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(6, 4, false, Image.FORMAT_RGB8)
	var patch := Rect2i(1, 1, 4, 2)
	image.fill(Color.BLACK)
	check_eq(Capture.crown_contrast(image, patch), 0.0, "black crop")
	for y: int in range(1, 3):
		for x: int in range(1, 5):
			image.set_pixel(x, y, Color.WHITE if x % 2 == 0 else Color.BLACK)
	check_eq(Capture.crown_contrast(image, patch), 0.0, "alternating strands average out")
	image.fill_rect(Rect2i(1, 1, 2, 2), Color.BLACK)
	image.fill_rect(Rect2i(3, 1, 2, 2), Color.WHITE)
	check_near(Capture.crown_contrast(image, patch), sqrt(2.0 / 3.0), 0.0001, "a broad stripe persists")


# The near silver cut redirects fibres over each ear. Only four of the
# fifteen ribbons are rooted there. They inherit the turn at the anchor.
func _check_silver_flow(dark: HumanMesh, pale: HumanMesh) -> void:
	const ROOTS := {0: 5 * 44 + 4, 7: 5 * 44 + 18, 8: 12 * 44 + 2, 14: 12 * 44 + 20}
	var changed := [0, 0]
	for i: int in pale._v.size():
		var start := 4 * i
		for channel: int in [0, 1, 3]:
			check_eq(pale._c0[start + channel], dark._c0[start + channel], "part, height and coverage")
		check_eq(pale._uv[i].x, dark._uv[i].x, "angular position")
		var turn := pale._c0[start + 2] - dark._c0[start + 2]
		if i > 44 * 20:
			var lock := floori((i - 44 * 20 - 1) / 7.0)
			if ROOTS.has(lock):
				var root := 4 * int(ROOTS[lock]) + 2
				check_near(turn, pale._c0[root] - dark._c0[root], 0.000001, "ribbon tracks its root")
				continue
		elif i < 44 * 15 and absf(sin(TAU * pale._uv[i].x)) < 0.55:
			check(absf(turn) <= 0.19 / TAU, "bounded comb turn over the ear")
			if turn != 0.0:
				changed[0 if cos(TAU * pale._uv[i].x) < 0.0 else 1] += 1
			continue
		check_eq(turn, 0.0, "unchanged fibre direction outside the side locks")
	check(mini(changed[0], changed[1]) > 50, "redirect the locks over both ears")


func test_short_silver_crown() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for style: int in [BodyParams.HAIR_SHORT, BodyParams.HAIR_MEDIUM]:
		for far: bool in [false, true]:
			var pair: Array[HumanMesh] = []
			for shade: int in [1, 6]:
				var d := Capture.AGE_CAST[0].duplicate()
				d.hair_color = shade
				var m := HumanMesh.new()
				m.p = BodyParams.from_identity(d)
				m.p.hair_style = style
				m.crowd = far
				m._hair_shell(8 if far else 20, style, HumanMesh.PART_HAIR)
				pair.append(m)
			var dark := pair[0]
			var pale := pair[1]
			check(pale._v == dark._v and pale._idx == dark._idx, "keep shape and triangulation")
			check(pale._w == dark._w and pale._bones == dark._bones, "keep skinning weights and bones")
			if far or style != BodyParams.HAIR_SHORT:
				check(pale._uv == dark._uv and pale._c0 == dark._c0, "leave crowd and other cuts alone")
				continue
			_check_silver_flow(dark, pale)
			var samples := 0
			for i: int in pale._v.size():
				var height := pale._c0[4 * i + 1]
				var tint := pale._uv[i].y
				# On this cut the two temple strips span columns 3–7 and
				# 15–19. The first row turns away one column earlier.
				var column := mini(i % 44, 22 - i % 44)
				if i < 44 * 5 and column >= (4 if i < 44 else 3) and column <= 7:
					check(tint < dark._uv[i].y and tint >= -0.98, "more skin between silver roots")
				elif i >= 44 * 20 or i % 44 <= 22:
					check(tint == dark._uv[i].y, "preserve the forelock, sideburn tips and wisps")
				elif height < 0.70:
					check(tint >= height, "the silver nape retains shelter")
				elif height > 0.84 and absi(i % 44 - 33) <= 4:
					check(dark._uv[i].y == height, "dark locks retain full contrast")
					check(tint > 0.38 and height - tint > 0.12 and height - tint < 0.35, "soften only coarse silver locks")
					samples += 1
			check(samples > 20, "sample the rear crown across multiple rows")


func test_short_crown_follows_palette_brightness() -> void:
	var weights: Array[float] = []
	for shade: int in BodyParams.HAIR_COLORS.size():
		var d := BodyParams.canonical("male")
		d.hair_color = shade
		d.hair_style = BodyParams.HAIR_SHORT
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(d)
		m._hair_shell(20, BodyParams.HAIR_SHORT, HumanMesh.PART_HAIR)
		var weight := 0.0
		for row: int in range(10, 20):
			var i := row * 44 + 33  # Back centre, away from the lower roots.
			weight = maxf(weight, m._c0[4 * i + 1] - m._uv[i].y)
		weights.append(weight)
	for shade: int in [0, 1, 2]:
		check_near(weights[shade], 0.0, 0.0001, "preserve dark hair")
	for shade: int in [3, 5]:
		check(weights[shade] > 0.0 and weights[shade] < weights[6], "partial blend on lighter brown and red")
	for shade: int in [4, 6, 7]:
		check_near(weights[shade], 0.24, 0.0001, "bound the blend on blond, grey and white hair")


func test_short_nape_preserves_dark_fibres() -> void:
	var d := BodyParams.canonical("male")
	var peaks: Array[float] = []
	for shade: int in [0, 1, 2, 5, 6]:
		d.hair_color = shade
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(d)
		m._hair_shell(20, BodyParams.HAIR_SHORT, HumanMesh.PART_HAIR)
		var peak := 0.0
		for i: int in m._v.size():
			peak = maxf(peak, m._uv[i].y - m._c0[4 * i + 1])
		peaks.append(peak)
	check(peaks[0] < 0.00001 and peaks[1] < 0.00001 and peaks[2] < 0.00001, "avoid clipping dark hair in shade")
	check(peaks[3] > 0.0 and peaks[3] < peaks[4], "red retains some shelter, less than silver")


func test_temple_contour_and_coverage() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_SHORT
	var levels: Array[float] = []
	for seed_id: int in [43, 52, 119, 442]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		for ear: int in [0, 22]:
			var step := 1 if ear == 0 else -1
			var tip := ear + step
			var temple := ear + 4 * step
			levels.append(0.5 * (m._v[tip].y + m._v[tip + step].y))
			# Measure the curl relative to each column above the taper.
			var forward := m._uv[tip].x - m._uv[tip + 5 * 44].x
			var back := m._uv[temple].x - m._uv[temple + 5 * 44].x
			check(step * forward > 0.004 and step * back < -0.004, "tips curve forward below the temple")
			for col: int in [tip, tip + step]:
				var coverage := m._c0[4 * (2 * 44 + col) + 3]
				# Bound the lowest possible alpha in human_common's strand noise.
				var fringe := 1.0 - smoothstep(0.62, 0.95, coverage)
				var minimum := coverage - 0.5 * (0.33 + 0.28 * fringe)
				check(coverage < 0.9 and minimum > 0.5, "soft roots stay above the discard threshold")
	check(levels.max() - levels.min() > 0.006, "the cut varies in length between residents")


func test_short_sideburn_length_and_skin_transition() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_SHORT
	# Two similar heads at opposite ends of the trim range.
	for seed_id: int in [62, 31]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		for ear: int in [0, 22]:
			var step := 1 if ear == 0 else -1
			var tip := ear + step
			var y := 0.5 * (m._v[tip].y + m._v[tip + step].y)
			var depth := (m._v[ear].y - y) / p.head_h
			if seed_id == 62:
				check(depth > 0.0 and depth < 0.06, "close trim stops near the top of the ear")
			else:
				check(depth > 0.10, "longer cut reaches the cheek")
			for col: int in [tip, tip + step]:
				for row: int in range(5):
					var at := col + row * 44
					check(m._v[at].y < m._v[at + 44].y, "no folds in the taper")
				var skin := -m._uv[col + 44].y
				if seed_id == 62:
					check(skin > 0.40 and skin > -m._uv[col + 88].y, "short tips reveal more skin at the edge")
				else:
					check(skin < 0.20, "retain dense sideburns on the longer cut")


func test_hair_contact_at_ear() -> void:
	# Same head as the profile walker. Compare the exposed ear against
	# locks falling over it without changing the head or the lighting.
	var d := BodyParams.canonical("female")
	d.appearance_seed = 51
	var p := BodyParams.from_identity(d)
	for style: int in [BodyParams.HAIR_SHORT, BodyParams.HAIR_LONG]:
		p.hair_style = style
		var m := HumanMesh.new()
		m.p = p
		m.j = HumanSkeleton.joints(p)
		m._trunk(52)
		var start := m._v.size()
		m._hair_shell(20, style, HumanMesh.PART_HAIR)
		check_eq(m._ear_roots.size(), 2, "check both ears")
		for ear: int in m._ear_roots:
			# On the first visible contour, compare the upper recess
			# with the exposed lobe. The next contour is the raised rim.
			var upper := m._c0[4 * (ear + 12 + 3) + 3]
			var lobe := m._c0[4 * (ear + 12 + 9) + 3]
			check(lobe > 0.8 and m._c0[4 * (ear + 24 + 3) + 3] == 1.0, "preserve the lobe and rolled rim")
			if style == BodyParams.HAIR_LONG:
				check(upper > 0.1 and upper < 0.6 * lobe, "overhanging hair shades the recess")
			else:
				check_eq(upper, lobe, "cut above ear leaves the recess clear")
		for col: int in [1, 21]:
			var tip := start + 2 * 44 + col
			var skin := -m._uv[tip].y
			var coverage := m._c0[4 * tip + 3]
			if style == BodyParams.HAIR_LONG:
				check(skin > 0.2 and skin < 0.45, "skin tint remains in the sparse sideburn")
				check(coverage > 0.12 and coverage < 0.4, "gaps beside the long lock")
				var transition := m._c0[4 * (tip + 44) + 3]
				check(transition > coverage and transition < 0.8, "partial coverage blends the tip into the roots")
			else:
				check(skin > 0.10 and skin < 0.20, "denser short sideburn")
				check(coverage > 0.8, "keep the cropped roots dense")
			check(m._uv[start + col].y < 0.0, "carry the skin tint to the lower edge")
			var rear := 43 if col == 1 else 23
			check(m._uv[start + 2 * 44 + rear].y > 0.0, "no skin patch behind the ear")
			check(m._uv[start + 5 * 44 + col].y > 0.0, "full hair colour above the taper")


# Cross the upper cutout at median strand coverage, in head heights.
func _bald_edge(m: HumanMesh, col: int) -> float:
	for row: int in range(6, -1, -1):
		var i := row * 44 + col
		var coverage := m._c0[4 * i + 3]
		if coverage >= 0.5:
			var t := inverse_lerp(coverage, m._c0[4 * (i + 44) + 3], 0.5)
			return (lerpf(m._v[i].y, m._v[i + 44].y, t) - m.p.chin_y) / m.p.head_h
	return 0.0


func test_balding_hair_wraps_behind_both_ears() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_BALD
	for seed_id: int in [3228521558039840543, 119, 72, 442]:
		p.seed = seed_id
		var younger := Vector2.ZERO
		for age: int in [30, 65]:
			p.age = age
			var m := HumanMesh.new()
			m.p = p
			m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
			if not check_eq(m._v.size(), 44 * 8, "same balding shell budget"):
				continue
			var back := _bald_edge(m, 33)
			for side: int in 2:
				var col := 41 if side == 0 else 25
				var step := -1 if side == 0 else 1
				# The two middle rows immediately above the ear must still
				# span a visible band where the upper and lower fades meet.
				var flank := col - 2 * step
				var lo := 2 * 44 + flank
				var hi := 4 * 44 + flank
				var width := (m._v[hi].y - m._v[lo].y) / p.head_h
				check(width > 0.025 and width < 0.060, "narrow band above ear without a pinched tip")
				check(minf(m._c0[4 * lo + 3], m._c0[4 * hi + 3]) > 0.5, "temple core survives both fades")
				# At the lower edge, follow the ear before turning back
				# towards the neck. A straight diagonal reads as a wedge.
				var behind_ear := (m._v[col - step].y - m._v[col].y) / p.head_h
				var toward_nape := (m._v[col].y - m._v[col + step].y) / p.head_h
				check(toward_nape > 0.0 and behind_ear > toward_nape + 0.04, "rounded hairline behind ear")
				var edge := _bald_edge(m, col)
				check(edge > 0.53 and back - edge > 0.035, "hair rises from behind the ear")
				var flow := m._c0[4 * (5 * 44 + col) + 2] - m._c0[4 * (2 * 44 + col) + 2]
				check((flow if side == 1 else -flow) > 0.008, "short fibres sweep back on both sides")
				if age == 30:
					younger[side] = edge
				else:
					check(younger[side] - edge > 0.02, "recession exposes more scalp with age")


# Interpolate the first half-covered point on a clipped lock. The first
# row is buried, and over the ear even row one can be below half coverage.
func _clipped_lower_edge(m: HumanMesh, col: int) -> float:
	var at := 44 + col
	var a := m._c0[at * 4 + 3]
	var other := at + 44 if a < 0.5 else at - 44
	var b := m._c0[other * 4 + 3]
	check(minf(a, b) <= 0.5 and maxf(a, b) >= 0.5, "a visible lower edge")
	var y := lerpf(m._v[at].y, m._v[other].y, inverse_lerp(a, b, 0.5))
	return (y - m.p.chin_y) / m.p.head_h


func test_clipped_nape_tapers_without_points_or_notches() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	var least := INF
	var most := -INF
	for identity: Dictionary in [Cast.RESIDENTS[4], Cast.AGE_CAST[0], Cast.AGE_CAST[1], Cast.AGE_CAST[3]]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m._hair_shell(20, BodyParams.HAIR_BALD, HumanMesh.PART_HAIR)
		var centre := _clipped_lower_edge(m, 33)
		for side: int in [-1, 1]:
			var ear := _clipped_lower_edge(m, 33 + 7 * side)
			check(ear > centre + 0.04, "the cut rises behind each ear")
			# At five metres 0.05 head heights is roughly 2.6 pixels.
			# Guard against a dangling point and the opposite fault,
			# a high notch cut into the back of a flatter style.
			var deepest := -INF
			for span: int in range(3, 7):
				var edge := _clipped_lower_edge(m, 33 + span * side)
				var drop := lerpf(centre, ear, float(span) / 7.0) - edge
				check(drop > -0.015 and drop < 0.05, "smooth taper toward the neck")
				deepest = maxf(deepest, drop)
			least = minf(least, deepest)
			most = maxf(most, deepest)
	check(most - least > 0.015, "preserve differences between flatter and rounder cuts")


func test_receding_cut_follows_the_nape() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for index: int in [0, 1, 3]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(Capture.AGE_CAST[index])
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		var low := INF
		var high := -INF
		# The first visible row crosses the neck. The next bends back
		# towards the skull and must retain a dense band of hair.
		for col: int in range(30, 37):
			var edge := 44 + col
			var above := edge + 44
			var level := m._c0[4 * edge + 1]
			low = minf(low, level)
			high = maxf(high, level)
			check(absf(m._normal_sum[edge].normalized().y) < 0.10, "roots lie against the neck")
			check(m._normal_sum[above].normalized().y < -0.15, "follow the skull above the neck")
			check(-m._uv[edge].y > 0.8 and -m._uv[above].y < 0.5, "taper to skin only at the edge")
			check(m._c0[4 * above + 3] > 0.95, "preserve coverage above the edge")
		check(high - low > 0.03 and high - low < 0.09, "broken edge without deep notches")
		# Follow the lower edge onto both sides of the neck behind the ears.
		for col: int in [27, 39]:
			var edge := 44 + col
			var above := edge + 44
			var root_y := m._normal_sum[edge].normalized().y
			var skull_y := m._normal_sum[above].normalized().y
			check(absf(root_y) + 0.04 < -skull_y, "roots lie flatter against the neck than the hair above")
			var skin := -m._uv[edge].y
			var core := -m._uv[above].y
			check(skin > core + 0.42 and core < 0.5, "show more skin at the roots and keep the darker band above")


func test_dark_receding_hair_turns_toward_both_ears() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in [Capture.RESIDENTS[4], Capture.AGE_CAST[3]]:
		var dark := HumanMesh.new()
		dark.p = BodyParams.from_identity(identity)
		dark._hair_shell(20, dark.p.hair_style, HumanMesh.PART_HAIR)
		var silver := HumanMesh.new()
		silver.p = BodyParams.from_identity(identity)
		silver.p.hair_color = BodyParams.HAIR_COLORS[6]
		silver._hair_shell(20, silver.p.hair_style, HumanMesh.PART_HAIR)
		check_eq(dark._v, silver._v, "shading preserves the haircut")
		for col: int in [27, 39]:
			for row: int in range(2, 5):
				var i := row * 44 + col
				var a := dark._normal_sum[i].normalized()
				var b := silver._normal_sum[i].normalized()
				check(a.z < 0.0 and absf(a.x) > absf(b.x) + 0.05, "turn outwards while facing back")
			for row: int in [1, 6]:
				var i := row * 44 + col
				check_eq(dark._normal_sum[i], silver._normal_sum[i], "preserve contact and crown")
		for col: int in [24, 33, 42]:
			var i := 4 * 44 + col
			check_eq(dark._normal_sum[i], silver._normal_sum[i], "preserve temples and central nape")


func test_receding_temple_follows_the_flatter_side_of_the_skull() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# Silver and dark cuts from the five-metre profile.
	for index: int in [0, 3]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(Capture.AGE_CAST[index])
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		var centre := Vector3(0.0, m.p.chin_y + 0.5 * m.p.head_h, -0.012 * m.p.height / 1.75)
		# The upper fibres above either ear face more sideways than up.
		# On the rounded back of the head they still follow the vault.
		for col: int in [24, 42, 33]:
			var rear := col == 33
			var at := (6 if rear else 5) * 44 + col
			var radial := (m._v[at] - centre).normalized()
			var level := Vector3(radial.x, 0.0, radial.z).normalized()
			var normal := m._normal_sum[at].normalized()
			check(normal.y > 0.0 and normal.dot(level) > 0.0, "upper hair faces up and out")
			check_eq(normal.dot(radial) > normal.dot(level), rear, "rounded back and flatter temples")


func test_receding_hair_lies_close_above_the_ear_and_thins_above_the_nape() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for index: int in [0, 1, 3]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(Capture.AGE_CAST[index])
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		var hs := m.p.head_h / 0.23
		var centre := Vector3(0.0, m.p.chin_y + 0.5 * m.p.head_h, -0.012 * m.p.height / 1.75)
		for col: int in [25, 33, 41]:
			# At the same row of the cut the clipped sides lie close
			# above each ear, while the rear stays clear of the scalp.
			var at := 4 * 44 + col
			var angle := TAU * col / 44.0
			var v := m._c0[4 * at + 1]
			var r := m._head_r(cos(angle), sin(angle), v, false)
			var skin := centre + Vector3(r * cos(angle), (v - 0.5) * m.p.head_h, r * sin(angle))
			var gap := m._v[at].distance_to(skin) / hs
			if col == 33:
				check(gap > 0.005 and gap < 0.007, "retain the depth of the nape in motion")
				check(-m._uv[at].y > 0.50 and -m._uv[at - 44].y < 0.25, "exposed scalp above a darker core")
			else:
				check(gap > 0.002 and gap < 0.0035, "short fibres follow the helix")
				check(-m._uv[at].y > 0.75, "fine stubble reveals the temple")


func test_balding_tufts_change_direction_along_the_cut() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# The shader samples 48 groups per unit of flow. Measure three
	# columns behind each ear on two grey cuts and a younger dark cut.
	const GROUPS := 48.0
	for index: int in [0, 1, 3]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(Capture.AGE_CAST[index])
		m._hair_shell(20, m.p.hair_style, HumanMesh.PART_HAIR)
		for side: int in [-1, 1]:
			var centre := 33 + side * 6
			var sweep := 0.0
			var change := 0.0
			for col: int in range(centre - 1, centre + 2):
				var previous := 0.0
				for row: int in range(2, 6):
					var i := 4 * (44 * row + col) + 2
					var step := side * GROUPS * (m._c0[i - 4 * 44] - m._c0[i])
					sweep += step
					if row > 2:
						change += absf(step - previous)
					previous = step
			# Short changes in direction break up the vertical grooves.
			# Compressing too many groups into one pixel filters them away.
			check(sweep / 3.0 > 6.0 and sweep / 3.0 < 11.0, "tufts sweep back without disappearing")
			check(change / 9.0 > 1.0, "tufts change slope by at least one group on average")


func test_short_rear_locks_diverge_without_reversing() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_style = BodyParams.HAIR_SHORT
	for seed_id: int in [0, 31, 62, 94, 126]:
		p.seed = seed_id
		var m := HumanMesh.new()
		m.p = p
		m._hair_shell(20, p.hair_style, HumanMesh.PART_HAIR)
		var narrow := INF
		var wide := -INF
		for row: int in range(3, 19):
			for col: int in range(26, 40):
				var i := 4 * (row * 44 + col) + 2
				# One unit is the regular angular spacing of two columns.
				var gap := 44.0 * (m._c0[i] - m._c0[i - 4])
				narrow = minf(narrow, gap)
				wide = maxf(wide, gap)
		check(narrow > 0.1 and wide < 2.0, "locks neither fold nor jump over a column")
		check(narrow < 0.45 and wide > 1.5, "the rear sweep separates and regroups")


func test_nape_transition_width() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(14, 8, false, Image.FORMAT_RGB8)
	var centre := Vector2i(7, 4)
	image.fill(Color.GRAY)
	check_eq(Capture.nape_width(image, centre), 0.0, "missing edge")
	for reverse: bool in [false, true]:
		var hair := Color.WHITE if reverse else Color.BLACK
		var skin := Color.BLACK if reverse else Color.WHITE
		image.fill(hair)
		image.fill_rect(Rect2i(0, 4, 14, 4), skin)
		check_near(Capture.nape_width(image, centre), 0.6, 0.001, "sharp edge")
		image.fill_rect(Rect2i(0, 3, 14, 1), Color8(204, 204, 204) if reverse else Color8(51, 51, 51))
		image.fill_rect(Rect2i(0, 4, 14, 1), Color8(51, 51, 51) if reverse else Color8(204, 204, 204))
		check_near(Capture.nape_width(image, centre), 1.0, 0.001, "two intermediate rows")


func test_rear_lock_detail() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var image := Image.create(18, 16, false, Image.FORMAT_RGB8)
	var patch := Rect2i(2, 2, 14, 12)
	image.fill(Color.BLACK)
	check_eq(Capture.rear_detail(image, patch), Vector2.ZERO, "solid cap")
	image.fill(Color.WHITE)
	image.fill_rect(Rect2i(2, 7, 14, 7), Color.BLACK)
	check_eq(Capture.rear_detail(image, patch).x, 0.0, "plain edge has only one bright flank")
	image.fill_rect(Rect2i(2, 9, 14, 5), Color.WHITE)
	check_eq(Capture.rear_detail(image, patch).x, 14.0, "continuous groove")
	image.fill_rect(Rect2i(6, 7, 2, 2), Color.WHITE)
	var broken := Capture.rear_detail(image, patch)
	check_eq(broken.x, 8.0, "only count the longest section")
	check(broken.y > 0.045, "retain contrast against neighbouring pixels")


func test_long_hair_follows_the_shoulders_without_folding() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in Capture.RESIDENTS:
		var p := BodyParams.from_identity(identity)
		p.hair_style = BodyParams.HAIR_LONG
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var hair := PackedVector3Array()
		for i: int in vertices.size():
			if tags[4 * i] == HumanMesh.PART_HAIR_LONG:
				hair.append(vertices[i])
		if not check_eq(hair.size(), 98 + 28 * 24, "two cheek locks and the full curtain"):
			continue

		# The tucked edge must round the ear before falling towards
		# the jaw. Either layer can expose a square corner in profile.
		var tucked := 0 if p.seed & 1 else 11
		for col: int in [tucked, 23 - tucked]:
			var lobe := -INF
			var jaw := -INF
			for row: int in 28:
				var point := hair[98 + 24 * row + col]
				var height := (point.y - p.chin_y) / p.head_h
				if height >= 0.33 and height <= 0.46:
					lobe = maxf(lobe, point.z)
				if height >= 0.08 and height <= 0.17:
					jaw = maxf(jaw, point.z)
			check(is_finite(lobe) and lobe < 0.015 * p.head_h, "tucked edge stays behind ear")
			check(jaw - lobe > 0.025 * p.head_h, "hair sweeps forward below lobe")

		# Measure the last eight rings relative to the back, including
		# the bend above the hem. A hooked tip alone can hide a large gap.
		var scale := p.height / 1.75
		var clearance := 0.0
		var length := 0.0
		var drop := INF
		var thickness := INF
		for row: int in range(20, 28):
			var start := 98 + row * 24
			for col: int in 24:
				var point := hair[start + col]
				drop = minf(drop, hair[start + col - 24].y - point.y)
				if col < 12:
					clearance = maxf(clearance, -point.z - 0.5 * p.chest_d)
					length = maxf(length, p.shoulder_y - point.y)
					if row == 27:
						thickness = minf(thickness, hair[start + 23 - col].z - point.z)
		var label := "resident %d " % identity.id
		check(clearance > 0.017 * scale and clearance < 0.065 * scale, label + "follows the garment")
		check(length > 0.028 * scale, label + "tips fall below the shoulder")
		check(drop > 0.001 * scale, label + "both layers descend to the hem")
		check(thickness > 0.003 * scale, label + "tips keep an inner and outer layer")


func test_narrow_hair_tips_keep_their_order() -> void:
	var d := BodyParams.canonical("female")
	d.build = 0
	var p := BodyParams.from_identity(d)
	p.hair_style = BodyParams.HAIR_LONG
	var spacing := INF
	var stagger := INF
	# All 37 starting phases of the waves, on the narrowest adult cut.
	for phase: int in 37:
		p.seed = phase
		var m := HumanMesh.new()
		m.p = p
		m.detail = HumanMesh.DETAIL_NEAR
		m._hair_curtain(28, HumanMesh.PART_HAIR_LONG)
		var hem := 27 * 24
		for col: int in 11:
			var outer := hem + col
			var inner := hem + 23 - col
			spacing = minf(spacing, m._v[outer].x - m._v[outer + 1].x)
			spacing = minf(spacing, m._v[inner].x - m._v[inner - 1].x)
		# The longer inner ends define the silhouette. Compare the
		# rise between neighbouring tips to the rise a few locks away.
		# A repeating cut gives nearly identical slopes along the hem.
		for period: int in [2, 3, 4]:
			var difference := 0.0
			for col: int in range(11 - period):
				var a := hem + 23 - col
				var b := a - period
				var rise := m._v[a].y - m._v[a - 1].y
				var next_rise := m._v[b].y - m._v[b - 1].y
				difference += absf(rise - next_rise)
			stagger = minf(stagger, difference / (11 - period))
	check(spacing > 0.0, "waves keep adjacent tips in order on both layers")
	# About three pixels for an adult at five metres, 900p, 42°.
	check(stagger > 0.05 * p.head_h, "the ends do not repeat in short groups")


func test_short_layers_turn_gradually_over_the_hood() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	for identity: Dictionary in [Capture.RESIDENTS[3], Capture.AGE_CAST[0]]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(identity)
		m.p.top = BodyParams.Top.HOODIE
		m.p.hair_style = BodyParams.HAIR_LONG
		m.detail = HumanMesh.DETAIL_NEAR
		m._hair_curtain(28, HumanMesh.PART_HAIR_LONG)
		var normals := m._normals()
		# A sharp turn across a whole row creates a horizontal band in sun.
		# Measure the ten outer locks between the side seams, above the hem.
		var peak := 0.0
		var relief := INF
		for row: int in range(12, 25):
			var along := 0.0
			var across := 0.0
			for col: int in range(1, 11):
				var i := row * 24 + col
				along += normals[i].angle_to(normals[i + 24])
				if col < 10:
					across += normals[i].angle_to(normals[i + 1])
			peak = maxf(peak, along / 10.0)
			relief = minf(relief, across / 9.0)
		check(peak < deg_to_rad(8.0), "gradual roll along the hair (%.2f degrees)" % rad_to_deg(peak))
		check(relief > deg_to_rad(10.0), "separate locks across the back (%.2f degrees)" % rad_to_deg(relief))


func test_short_layers_rise_over_a_hood_but_not_a_flat_knit() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	var p := BodyParams.from_identity(Capture.AGE_CAST[0])
	p.hair_style = BodyParams.HAIR_LONG
	var knit := HumanMesh.new()
	knit.p = p
	knit.detail = HumanMesh.DETAIL_NEAR
	p.top = BodyParams.Top.KNIT
	knit._hair_curtain(28, HumanMesh.PART_HAIR_LONG)
	var hood := HumanMesh.new()
	hood.p = p
	hood.detail = HumanMesh.DETAIL_NEAR
	p.top = BodyParams.Top.HOODIE
	hood._hair_curtain(28, HumanMesh.PART_HAIR_LONG)
	var scale := p.height / 1.75
	var stride := 24
	var lift := hood._v[16 * stride + 3].y - knit._v[16 * stride + 3].y
	check(lift > 0.009 * scale and lift < 0.020 * scale, "the hair rises over the hood before turning down")
	check(hood._v[27 * stride + 3].y < knit._v[27 * stride + 3].y - 0.006 * scale, "the ends hang over the roll")
	var step := INF
	for i: int in range(stride, 28 * stride):
		step = minf(step, hood._v[i - stride].y - hood._v[i].y)
	check(step > 0.001 * scale, "the rise must not fold the surface back on itself")


func test_short_hair_waves_clear_the_shoulder_line() -> void:
	const Capture = preload("res://devtools/people_five_metres.gd")
	# At this phase, a high wave and the outside stagger coincide.
	var p := BodyParams.from_identity(Capture.AGE_CAST[0])
	p.hair_style = BodyParams.HAIR_LONG
	var mesh := HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var parts: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var idx: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var hem := -1
	for i: int in points.size():
		if parts[4 * i] == HumanMesh.PART_HAIR_LONG:
			hem = i - 23
	if not check(p.top == BodyParams.Top.HOODIE and hem >= 0, "short layers over a rolled hood"):
		return
	var drop := INF
	var stagger := INF
	var closest := INF
	var farthest := 0.0
	for col: int in 12:
		var outer := points[hem + col]
		var inner := points[hem + 23 - col]
		drop = minf(drop, p.shoulder_y - outer.y)
		stagger = minf(stagger, outer.y - inner.y)
		# Probe the actual garment in millimetres. A chest plane
		# misses both the raised hood and the slope of the shoulders.
		var tip := inner * 1000.0
		var gap := INF
		for t: int in range(0, idx.size(), 3):
			var a := idx[t]
			if parts[4 * a] != HumanMesh.PART_TRUNK and parts[4 * a] != HumanMesh.PART_COLLAR:
				continue
			if absf(points[a].y - inner.y) > 0.16:
				continue
			var hit: Variant = Geometry3D.segment_intersects_triangle(Vector3(tip.x, tip.y, -400.0),
					Vector3(tip.x, tip.y, 0.0), points[a] * 1000.0,
					points[idx[t + 1]] * 1000.0, points[idx[t + 2]] * 1000.0)
			if hit != null:
				gap = minf(gap, hit.z - tip.z)
		closest = minf(closest, gap)
		farthest = maxf(farthest, gap)
	var s := p.height / 1.75
	print("    short hem gap %.2f .. %.2f mm" % [closest, farthest])
	check(drop > 0.004 * s, "even the shortest ends hang below the shoulder")
	check(stagger > 0.02 * p.head_h, "the inner lengths still show beneath the outer ends")
	check(closest > 0.0 and farthest < 55.0 * s, "ends follow the garment without cutting through it")


func test_short_curtain_still_descends_below_the_shoulders() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("toddler"))
	p.hair_style = BodyParams.HAIR_LONG
	var drop := INF
	for phase: int in [28, 29]:
		p.seed = phase
		var m := HumanMesh.new()
		m.p = p
		m.detail = HumanMesh.DETAIL_NEAR
		m._hair_curtain(28, HumanMesh.PART_HAIR_LONG)
		for i: int in range(20 * 24, 28 * 24):
			drop = minf(drop, m._v[i - 24].y - m._v[i].y)
	check(drop > 0.001 * p.height / 1.75, "short lengths leave both layers room to taper")


func test_crowd_long_hair_rests_on_the_back() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p, true)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var tips := PackedVector3Array()
		for i: int in points.size():
			if tags[4 * i] == HumanMesh.PART_HAIR_LONG and tags[4 * i + 1] == 1.0 and uv[i].x == 0.0:
				tips.append(points[i])
		if not check_eq(tips.size(), 10, kind + " five paired ends behind the shoulders"):
			continue
		# The outer and inner arcs run in opposite directions. The
		# outside layer ends first, leaving a thin, closed lower edge.
		for i: int in 5:
			var offset := tips[i] - tips[9 - i]
			var thickness := Vector2(offset.x, offset.z).length() / p.head_h
			check(thickness > 0.01 and thickness < 0.04, kind + " tapered ends")
			check(offset.y > 0.01 * p.head_h, kind + " staggered layers")
		var clearance := -tips[2].z - 0.5 * p.chest_d
		check(clearance > 0.01 * p.height and clearance < 0.025 * p.height, kind + " centre follows the back")
		check(tips[2].y > minf(tips[1].y, tips[3].y) - 0.06 * p.head_h, kind + " no single long centre point")


func test_crowd_lock_follows_cheek() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p, true)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var lock := PackedVector3Array()
		for i: int in points.size():
			if tags[4 * i] == HumanMesh.PART_HAIR_LONG and uv[i].x != 0.0:
				lock.append(points[i] * 1000.0)
		if not check_eq(lock.size(), 20, kind + " five loose sections"):
			continue
		# Opposite vertices 1 and 3 measure the front-to-back axis of
		# each section. Vertex 0 faces the skin on the unmirrored lock.
		var temple := lock[5] - lock[7]
		var cheek := lock[9] - lock[11]
		var jaw := lock[13] - lock[15]
		check(temple.angle_to(jaw) > 0.3, kind + " lock rolls as it falls")
		check(cheek.z < temple.z and jaw.z < cheek.z, kind + " narrows in profile")
		var head_mm := 1000.0 * p.head_h
		check(absf(lock[17].y - lock[19].y) > 0.01 * head_mm, kind + " staggered ends")
		# Measure from the inner edge to the actual cheek triangles.
		var gap := INF
		var inside := lock[8]
		var extent := Vector3.RIGHT * p.head_w * 500.0
		for j: int in range(0, indices.size(), 3):
			var a := indices[j]
			if tags[4 * a] != HumanMesh.PART_HEAD:
				continue
			var hit: Variant = Geometry3D.segment_intersects_triangle(inside - extent, inside + extent,
				points[a] * 1000.0, points[indices[j + 1]] * 1000.0, points[indices[j + 2]] * 1000.0)
			if hit != null:
				gap = minf(gap, hit.x - inside.x)
		print("    ", kind, " lock to cheek (mm) ", gap)
		check(gap >= 0.0 and gap < 0.07 * head_mm, kind + " lock rests outside cheek")


func test_crowd_long_hair_clears_ear_rims() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p, true)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
		var rim := PackedVector3Array()
		var hair := PackedInt32Array()
		var shortest := -INF
		var longest := INF
		for i: int in points.size():
			var k := 4 * i
			if tags[k] == HumanMesh.PART_HEAD and tags[k + 2] == 0.75 and tags[k + 3] > 0.98:
				rim.append(points[i] * 1000.0)
			if tags[k] == HumanMesh.PART_HAIR_LONG:
				hair.append(i)
				if tags[k + 1] == 1.0 and points[i].y < p.shoulder_y:
					shortest = maxf(shortest, points[i].y)
					longest = minf(longest, points[i].y)
		check(hair.size() > 0 and hair.size() <= 100, kind + " stays inside the long hair budget")
		check(shortest - longest > 0.07 * p.head_h, kind + " lengths vary over the shoulders")
		if not check_eq(rim.size(), 12, kind + " has two six-point ear rims"):
			continue
		# Check both partings at the extremes of a glance and while
		# looking up or down at a partner of a different height.
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var pivot := Vector3(0.0, p.eye_y, -0.01)
		var hinge := HumanSkeleton.joints(p)[HumanSkeleton.HEAD]
		for side: float in [0.0, 1.0]:
			for step: int in [-40, 0, 40]:
				var yaw := step / 64.0
				var follow := signf(yaw) * maxf(absf(step) - 5.0, 0.0) / 256.0
				for pitch: float in [-0.225, 0.0, 0.225]:
					var posed := points.duplicate()
					var lock := 0
					for i: int in hair:
						var point := points[i]
						if uv[i].x != 0.0:
							point.x += side * uv[i].x
							check(point.x * (2.0 * side - 1.0) > 0.0, kind + " loose side")
							lock += 1
						var weight := smoothstep(-0.23, -0.055, point.y - p.eye_y)
						var angle := lerpf(follow, yaw, weight)
						# Transform the hair into skull space by undoing the full
						# yaw then pitch. Work in mm for short edges near the ear.
						point = hinge + (point - hinge).rotated(Vector3.RIGHT, pitch * weight)
						point = pivot + (point - pivot).rotated(Vector3.UP, angle - yaw)
						posed[i] = (hinge + (point - hinge).rotated(Vector3.RIGHT, -pitch)) * 1000.0
					check(lock > 0 and lock < hair.size(), kind + " separate lock and curtain")
					var hits := _rim_crossings(posed, indices, tags, rim)
					check_eq(hits, 0, "%s long hair clears ear rims at side %.0f turn %d pitch %.3f" % [kind, side, step, pitch])


func _rim_crossings(posed: PackedVector3Array, indices: PackedInt32Array,
		tags: PackedFloat32Array, rim: PackedVector3Array, part: float = HumanMesh.PART_HAIR_LONG) -> int:
	var hits := 0
	for j: int in range(0, indices.size(), 3):
		var a := indices[j]
		if tags[4 * a] != part:
			continue
		var b := indices[j + 1]
		var c := indices[j + 2]
		for i: int in rim.size():
			var end := i - 5 if i % 6 == 5 else i + 1
			if Geometry3D.segment_intersects_triangle(rim[i], rim[end], posed[a], posed[b], posed[c]) != null:
				hits += 1
	return hits


func test_crowd_long_hair_keeps_the_parting_side() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_LONG
	p.glasses = false
	p.seed = 10
	var right := CrowdRenderer.pack_look(p, 0.4)
	p.seed = 11
	var left := CrowdRenderer.pack_look(p, 0.4)
	check(right.x < 0 and left.x >= 0, "the loose lock stays opposite the part")
	check_eq(right.x + (1 << 24), left.x, "shirt and hair class survive the sign change")
