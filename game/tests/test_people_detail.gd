extends TestCase
## Guard silhouette detail on the skinned people without increasing crowd cost.


func test_trouser_fold_placement() -> void:
	var identity := BodyParams.canonical("male")
	identity.appearance_seed = 87
	var p := BodyParams.from_identity(identity)
	var joints := HumanSkeleton.joints(p)
	for mode: int in 3:
		p.hem = 0.45 if mode == 1 else 1.0
		var mesh := HumanMesh.build(p, mode == 2)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var regions := Vector3i.ZERO
		var left: int = HumanSkeleton.L_UPPER_LEG
		var axis: Vector3 = (joints[left + 1] - joints[left]).normalized()
		var row: float = -1.0
		var lo: float = INF
		var hi: float = -INF
		var misplaced: int = 0
		for i: int in points.size():
			if tags[4 * i] != HumanMesh.PART_LEG:
				continue
			var uv: Vector2 = mesh[Mesh.ARRAY_TEX_UV][i]
			if absf(uv.x) > 1.5 and (mode == 2 or tags[4 * i + 1] >= p.hem or absf(uv.y) > 0.009):
				misplaced += 1
			if tags[4 * i + 3] >= 1.0:
				continue
			var along: float = tags[4 * i + 1]
			if along >= p.hem or mode == 2:
				misplaced += 1
			elif along < 0.2 and points[i].x > 0.0:
				# Compare opposite ends of one ring, not two different creases.
				if row < 0.0:
					row = along
				if along != row:
					continue
				var depth: float = axis.dot(points[i] - joints[left])
				lo = minf(lo, depth)
				hi = maxf(hi, depth)
				regions.x += 1
			elif along > 0.35 and along < 0.65:
				regions.y += 1
			elif along > 0.8:
				regions.z += 1
		check_eq(misplaced, 0, "no fold shading on skin or crowd templates")
		var span: float = hi - lo if regions.x > 0 else 0.0
		if mode != 2:
			check(span > 0.025, "upper thigh crease slopes across the leg")
		if mode == 0:
			print("    upper fold span %.1f mm" % (1000.0 * span))
			check(regions.y > 0 and regions.z > 0, "long trousers gather at knee and ankle")


func test_trouser_response_through_stride_and_seating() -> void:
	var d := BodyParams.canonical("male")
	d.appearance_seed = 87
	var p := BodyParams.from_identity(d)
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	var rig := HumanRig.new()
	var body := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(pose.joints)
	rig.assign(1, p, body, skin, pose.joints)
	var peak := Vector4.ZERO
	var trough := Vector4.ONE
	pose.activity = HumanPose.ACT_WALK
	for tick: int in 132:
		pose.pos.z += 1.35 / 60.0
		pose.update(1.0 / 60.0)
		rig.apply_pose(pose)
		if tick >= 60:
			peak = peak.max(rig._folds)
			trough = trough.min(rig._folds)
	print("    stride fold range ", peak - trough)
	for i: int in 4:
		check(peak[i] - trough[i] > 0.55, "each hip and knee gathers and releases")
	pose.activity = HumanPose.ACT_IDLE
	for tick: int in 90:
		pose.crouch = smoothstep(0.0, 60.0, tick)
		pose.update(1.0 / 60.0)
		rig.apply_pose(pose)
	check(rig._folds.y > 0.9 and rig._folds.w > 0.9, "knees compress in crouch")
	pose.crouch = 0.0
	pose.activity = HumanPose.ACT_SIT
	pose.pos.y = 0.44
	for tick: int in 100:
		pose.update(1.0 / 60.0)
		rig.apply_pose(pose)
	check(rig._folds.x > 0.9 and rig._folds.z > 0.9, "seated hip creases persist without travel")
	rig.assign(2, p, body, skin, pose.joints)
	check_eq(rig._folds, Vector4.ZERO, "no crease state inherited by next resident")
	rig.free()


func test_ears_and_hair_silhouette() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	for style: int in [BodyParams.HAIR_SHORT, BodyParams.HAIR_BALD, BodyParams.HAIR_LONG]:
		p.hair_style = style
		var mesh: Array = HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var params: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var ear_l: float = 0.0
		var ear_r: float = 0.0
		var scalp_count: int = 0
		var crown: float = 0.0
		var root: float = p.height
		for i: int in points.size():
			var v: Vector3 = points[i]
			var part: float = params[4 * i]
			if part == HumanMesh.PART_HEAD and absf(v.y - p.eye_y) < 0.1 * p.head_h:
				ear_l = maxf(ear_l, v.x)
				ear_r = maxf(ear_r, -v.x)
			elif part == HumanMesh.PART_HAIR:
				scalp_count += 1
				if params[4 * i + 3] > 0.5:
					crown = maxf(crown, v.y)
					root = minf(root, v.y)
		check(minf(ear_l, ear_r) > p.head_w * 0.54, "ear rims protrude on both sides")
		check(scalp_count < 1000, "scalp budget, got %d vertices" % scalp_count)
		check(root < p.eye_y - 0.1 * p.head_h, "hair tapers below the ears at the nape")
		if style == BodyParams.HAIR_BALD:
			check(crown > p.eye_y and crown < p.height - 0.2 * p.head_h, "balding leaves the crown bare")
		else:
			check(crown > p.height, "hair covers the crown")


func test_crowd_chin_shades_the_throat() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p, true)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var neck := 1.0
		var chin := 1.0
		var sides := 1.0
		for i: int in points.size():
			var part := tags[4 * i]
			if part != HumanMesh.PART_TRUNK and part != HumanMesh.PART_HEAD:
				continue
			var level := (points[i].y - p.chin_y) / p.head_h
			if absf(level) > 0.08:
				continue
			var ao := tags[4 * i + 3]
			var depth := (points[i].z + 0.012 * p.height / 1.75) / p.head_h
			if depth < 0.03:
				sides = minf(sides, ao)
			elif part == HumanMesh.PART_TRUNK:
				neck = minf(neck, ao)
				if ao < 0.50:
					check(level > -0.040 and level < -0.012, kind + " shelter just beneath jaw")
			else:
				chin = minf(chin, ao)
		check(neck > 0.17 and neck < 0.48, kind + " shelter beneath chin")
		check(chin > neck + 0.2 and chin < 0.90, kind + " shadow fades up the jaw")
		check(sides > 0.95, kind + " light wraps around the sides")


func test_crowd_ears_follow_the_skull() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.j = HumanSkeleton.joints(m.p)
		m.crowd = true
		m.detail = HumanMesh.DETAIL_CROWD
		m._trunk(14)
		var normals := m._normals()
		for side: float in [-1.0, 1.0]:
			var count := 0
			var inner := INF
			var outer := -INF
			var low := INF
			var high := -INF
			var recess := 1.0
			var rim := 0.0
			for i: int in m._v.size():
				var k := 4 * i
				var point := m._v[i]
				if m._c0[k] != HumanMesh.PART_HEAD or m._c0[k + 2] != 0.75 or point.x * side <= 0.0:
					continue
				count += 1
				check(normals[i].x * side > 0.78, kind + " ear faces outward through the lobe")
				inner = minf(inner, absf(point.x))
				outer = maxf(outer, absf(point.x))
				low = minf(low, point.y)
				high = maxf(high, point.y)
				recess = minf(recess, m._c0[k + 3])
				rim = maxf(rim, m._c0[k + 3])
				check(m._bones[k] == HumanSkeleton.HEAD and m._w[k] == 1.0, kind + " rigid ear")
			if not check(count > 0 and count <= 13, kind + " compact ear on each side"):
				continue
			check(inner < 0.44 * m.p.head_w and outer > 0.54 * m.p.head_w, kind + " embedded root and raised rim")
			check_near((high - low) / m.p.head_h, 0.26, 0.025, kind + " ear scales with head")
			check_near((0.5 * (high + low) - m.p.chin_y) / m.p.head_h, 0.46, 0.025, kind + " ear beside eye")
			check(recess < 0.35 and rim > 0.80, kind + " shaded recess inside the rim")


func test_crowd_ear_profile_and_bowl() -> void:
	for side: float in [-1.0, 1.0]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical("female"))
		m.crowd = true
		m._ear(side)
		if not check_eq(m._v.size(), 13, "two six-point contours and one bowl"):
			continue
		check_eq(m._idx.size(), 18 * 3, "shared ear triangle budget")
		var profile := PackedVector2Array()
		var highest := 6
		for i: int in range(6, 12):
			var v := m._v[i]
			profile.append(Vector2(v.z, v.y) * (230.0 / m.p.head_h))
			if v.y > m._v[highest].y:
				highest = i
		var corner := 180.0
		var longest := 0.0
		for i: int in profile.size():
			var a := profile[i - 1] - profile[i]
			var b := profile[(i + 1) % profile.size()] - profile[i]
			corner = minf(corner, rad_to_deg(absf(a.angle_to(b))))
			longest = maxf(longest, a.length())
		var normals := m._normals()
		var roll := rad_to_deg(normals[highest].angle_to(normals[12]))
		print("    ear profile at 230 mm, corner %.1f deg, longest %.1f mm, rim to bowl %.1f deg" % [corner, longest, roll])
		check(corner >= 90.0 and longest < 34.0, "no pointed lobe or long straight rear edge")
		check(roll > 30.0 and roll < 60.0 and normals[12].y < 0.0, "helix catches more skylight than the bowl")


func test_ear_fold_relief() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var mesh := HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var ears: int = 0
	for i: int in points.size():
		if tags[4 * i] != HumanMesh.PART_HEAD or tags[4 * i + 2] != 0.75 or tags[4 * i + 3] != 1.0 or absf(points[i].x) <= p.head_w * 0.4:
			continue
		# The two rings inside the helix share its twelve angles. Remove
		# the tilt of the ear and compare the rear fold with the lobe.
		var angle: int = ears % 12
		ears += 1
		if angle != 5 and angle != 9:
			continue
		var axis := Vector3(signf(points[i].x), -0.12, 0.37).normalized()
		var relief: float = axis.dot(points[i + 24] - points[i + 12]) * 1000.0 * 0.23 / p.head_h
		if angle == 5:
			print("    rear ear fold, mm at 230 mm head height: %.2f" % relief)
			check(relief > 4.0 and relief < 8.0, "inner ridge rises from the groove")
		else:
			check(absf(relief) < 1.5, "groove fades into the lobe")
	check_eq(ears, 24, "sampled both ear rims")


func test_long_hair_clears_ear_rims() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_LONG
	var crossings: int = 0
	for seed_id: int in range(436, 452):
		p.seed = seed_id
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
		var rim := PackedVector3Array()
		var has_hair: bool = false
		for i: int in points.size():
			if tags[i * 4] == HumanMesh.PART_HEAD and tags[i * 4 + 2] == 0.75 and tags[i * 4 + 3] == 1.0 and absf(points[i].x) > p.head_w * 0.4:
				rim.append(points[i] * 1000.0)
			if tags[i * 4] == HumanMesh.PART_HAIR_LONG:
				has_hair = true
		check_eq(rim.size(), 24, "two twelve-point outer ear rims")
		check(has_hair, "long hair present")
		if rim.size() != 24 or not has_hair:
			return
		# Check the bind pose in millimetres, including strands on both sides.
		for i: int in range(0, indices.size(), 3):
			var a: int = indices[i]
			if tags[4 * a] != HumanMesh.PART_HAIR_LONG:
				continue
			var b: int = indices[i + 1]
			var c: int = indices[i + 2]
			if maxf(points[a].y, maxf(points[b].y, points[c].y)) < p.chin_y + 0.31 * p.head_h:
				continue
			for j: int in 24:
				var end: int = j - 11 if j % 12 == 11 else j + 1
				if Geometry3D.segment_intersects_triangle(rim[j], rim[end], points[a] * 1000.0, points[b] * 1000.0, points[c] * 1000.0) != null:
					crossings += 1
	print("    ear rim crossings across 16 long styles: ", crossings)
	check_eq(crossings, 0, "long hair clears both ear rims")


func test_long_hair_fringe_range() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.hair_style = BodyParams.HAIR_LONG
	var full: int = 0
	var swept: int = 0
	for seed_id: int in range(436, 452):
		p.seed = seed_id
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var low: float = INF
		# Lowest opaque ring sample across the central 72 degrees of forehead.
		for i: int in uv.size():
			if tags[i * 4] == HumanMesh.PART_HAIR and tags[i * 4 + 3] >= 0.5 and absf(uv[i].x - 0.25) <= 0.1:
				low = minf(low, tags[4 * i + 1])
		check(low > 0.60 and low < 0.84, "fringe between brow and crown")
		if low < 0.69:
			full += 1
		if low > 0.75:
			swept += 1
	print("    long hair across 16 seeds: %d full, %d brushed back" % [full, swept])
	check(full >= 3 and swept >= 3, "retain both full and brushed-back silhouettes")


func test_rounded_digit_caps() -> void:
	var mesh: Array = HumanMesh.build(BodyParams.from_identity(BodyParams.canonical("male")))
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	# Recover each pad rim from the faces touching its tip, independent of vertex order.
	var rims: Dictionary = {}
	for i: int in range(0, indices.size(), 3):
		for k: int in 3:
			var tip: int = indices[i + k]
			if tags[tip * 4] == HumanMesh.PART_HAND and tags[tip * 4 + 1] == 1.0:
				if not rims.has(tip):
					rims[tip] = []
				rims[tip].append(points[indices[i + (k + 1) % 3]])
	check_eq(rims.size(), 10, "both thumbs and eight fingertips")
	for tip: int in rims:
		var center := Vector3.ZERO
		for point: Vector3 in rims[tip]:
			center += point
		center /= rims[tip].size()
		var radius: float = center.distance_to(rims[tip][0])
		var slope: float = points[tip].distance_to(center) / radius
		check(slope > 0.25 and slope < 0.5, "rounded pad, cap height/radius %.3f" % slope)


# Follow the actual triangles between the sleeve and wrist through a stride.
# A sleeve tapering straight into the hand has faces pointing sideways here.
func test_cuff_turns_in_over_wrist() -> void:
	var d := BodyParams.canonical("male")
	d.appearance_seed = 89
	var p := BodyParams.from_identity(d)
	p.sleeve = 1.0
	for style: int in [BodyParams.Top.VEST, BodyParams.Top.KNIT]:
		p.top = style
		var mesh: Array = HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
		var faces: Array[int] = []
		for i: int in range(0, indices.size(), 3):
			if tags[4 * indices[i]] != HumanMesh.PART_ARM:
				continue
			for k: int in 3:
				if tags[4 * indices[i + k] + 1] == 1.0:
					faces.append(i)
					break
		check_eq(faces.size(), 52, "both cuff openings")
		var pose := HumanPose.new(p)
		pose.activity = HumanPose.ACT_WALK
		var lowest: float = 1.0
		for tick: int in 133:
			pose.pos.z += 1.35 / 60.0
			pose.update(1.0 / 60.0)
			if tick < 60 or tick % 3 != 0:
				continue
			var g: Array[Transform3D] = pose.fk()
			for i: int in faces:
				var hand: int = HumanSkeleton.L_HAND if mesh[Mesh.ARRAY_VERTEX][indices[i]].x > 0.0 else HumanSkeleton.R_HAND
				var axis: Vector3 = (g[hand].origin - g[hand - 1].origin).normalized()
				var a := _skin_point(mesh, indices[i], pose.joints, g)
				var b := _skin_point(mesh, indices[i + 1], pose.joints, g)
				var c := _skin_point(mesh, indices[i + 2], pose.joints, g)
				lowest = minf(lowest, (c - a).cross(b - a).normalized().dot(axis))
		print("    cuff style %d minimum axial normal %.3f" % [style, lowest])
		check(lowest > cos(PI * 0.25), "turned edge stays within 45 degrees of the forearm axis")


func test_wrist_skin_continuity() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	for sleeve: float in [0.42, 1.0]:
		p.sleeve = sleeve
		var mesh: Array = HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var arm: Dictionary = {}
		for i: int in v.size():
			if tags[4 * i] == HumanMesh.PART_ARM and tags[4 * i + 1] == 1.0:
				arm[v[i]] = i
		var pairs: int = 0
		for i: int in v.size():
			if tags[4 * i] != HumanMesh.PART_HAND or tags[4 * i + 1] != 0.0 or not arm.has(v[i]):
				continue
			var a: int = arm[v[i]]
			pairs += 1
			if sleeve < 0.9:
				check_eq(mesh[Mesh.ARRAY_NORMAL][i], mesh[Mesh.ARRAY_NORMAL][a], "continuous bare wrist normals")
			for k: int in 4:
				for attr: int in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
					check_eq(mesh[attr][4 * i + k], mesh[attr][4 * a + k], "matching wrist skinning")
		check_eq(pairs, 24, "two coincident twelve-point wrist rings")


func test_palm_and_fingers_share_skin() -> void:
	for kind: String in ["female", "male", "elder", "child", "toddler"]:
		_check_hand_surface(BodyParams.from_identity(BodyParams.canonical(kind)))


func _check_hand_surface(p: BodyParams) -> void:
	var mesh: Array = HumanMesh.build(p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	# Weld coincident shader boundaries for traversal now that there are no
	# internal wrist caps. Check the entire surface through to the shoulder.
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var wrist: Dictionary = {}
	var pending: Array[int] = []
	for i: int in points.size():
		if tags[4 * i] == HumanMesh.PART_HAND and tags[4 * i + 1] == 0.0:
			wrist[points[i]] = i
			pending.append(i)
	var edges: Dictionary = {}
	for i: int in range(0, indices.size(), 3):
		if tags[4 * indices[i]] not in [HumanMesh.PART_HAND, HumanMesh.PART_ARM]:
			continue
		for k: int in 3:
			var a: int = indices[i + k]
			var b: int = indices[i + (k + 1) % 3]
			a = wrist.get(points[a], a)
			b = wrist.get(points[b], b)
			if not edges.has(a):
				edges[a] = []
			edges[a].append(b)
	# Start at both wrists and follow the skin to every digit.
	var seen: Dictionary = {}
	var tips: int = 0
	var seams: int = 0
	while not pending.is_empty():
		var a: int = pending.pop_back()
		if seen.has(a):
			continue
		seen[a] = true
		if tags[4 * a] == HumanMesh.PART_HAND and tags[4 * a + 1] == 1.0:
			tips += 1
		for b: int in edges[a]:
			if edges[b].count(a) != 1:
				seams += 1
			pending.append(b)
	check_eq(tips, 10, "all ten fingertips reachable from wrists")
	check_eq(seams, 0, "each palm edge has one oppositely wound neighbour")


func test_four_separate_fingers_per_hand() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var j: PackedVector3Array = HumanSkeleton.joints(p)
	var mesh: Array = HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var params: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	for hand: int in [HumanSkeleton.L_HAND, HumanSkeleton.R_HAND]:
		# Cut across the distal palm and count connected surfaces beyond it.
		var down: Vector3 = (j[hand] - j[hand - 1]).normalized()
		var edges: Dictionary = {}
		for i: int in points.size():
			if params[4 * i] == HumanMesh.PART_HAND and (points[i] - j[hand]).dot(down) > 0.67 * p.hand_len and points[i].x * j[hand].x > 0.0:
				edges[i] = []
		for i: int in range(0, indices.size(), 3):
			if params[4 * indices[i]] != HumanMesh.PART_HAND:
				continue
			for k: int in 3:
				var a: int = indices[i + k]
				var b: int = indices[i + (k + 1) % 3]
				if edges.has(a) and edges.has(b):
					edges[a].append(b)
					edges[b].append(a)
		var count: int = 0
		while not edges.is_empty():
			count += 1
			var stack: Array[int] = [edges.keys()[0]]
			while not stack.is_empty():
				var v: int = stack.pop_back()
				if edges.has(v):
					stack.append_array(edges[v])
					edges.erase(v)
		check_eq(count, 4, "four independent fingertips beyond the palm")


func test_cheek_contour() -> void:
	var d := BodyParams.canonical("female")
	d.appearance_seed = 442
	var p := BodyParams.from_identity(d)
	# Hold skull dimensions fixed to isolate the change in soft tissue.
	var relief := PackedFloat32Array()
	for age: float in [34.0, 78.0]:
		p.age = age
		var mesh := HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var samples := PackedFloat32Array()
		var angle: float = HumanMesh._theta(20, 52)
		var ray := Vector3(cos(angle), 0.0, sin(angle))
		for i: int in points.size():
			if points[i].x < 0.0 or tags[i * 4] != HumanMesh.PART_HEAD or not is_equal_approx(tags[i * 4 + 2], angle / TAU):
				continue
			var h: float = (points[i].y - p.chin_y) / p.head_h
			if absf(h - 0.160) < 0.001 or absf(h - 0.286) < 0.001 or absf(h - 0.420) < 0.001:
				samples.append(points[i].dot(ray))
		check_eq(samples.size(), 3, "jaw, lower cheek and cheekbone present")
		if samples.size() != 3:
			return
		var chord: float = lerpf(samples[0], samples[2], inverse_lerp(0.160, 0.420, 0.286))
		relief.append((samples[1] - chord) * 1000.0)
	print("    cheek relative to jaw-cheekbone chord in mm, adult and senior ", relief)
	check(relief[0] > relief[1] + 0.5, "age changes the contour below the cheekbone")
	check(absf(relief[0]) < 2.0, "no deep notch or bulge at the adult lower cheek")


func test_face_profile_and_lip_clearance() -> void:
	var offsets: Array[float] = []
	check_eq(HumanMesh.HEAD_LEVELS.size(), 44, "near ring budget")
	for i: int in range(1, HumanMesh.HEAD_LEVELS.size()):
		check(HumanMesh.HEAD_LEVELS[i] > HumanMesh.HEAD_LEVELS[i - 1], "rings stay ordered")
	for kind: String in ["male", "female", "elder", "child"]:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh: Array = HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var attrs: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var normals: PackedVector3Array = mesh[Mesh.ARRAY_NORMAL]
		var jaw: float = 0.0
		var cheek: float = 0.0
		var tip: float = -INF
		var lip: float = -INF
		var lower_lip: float = -INF
		var hollow: float = -INF
		var chin: float = -INF
		var section_count: int = 0
		for i: int in points.size():
			# Ear pinnae use 0.75, outside the forward arc.
			if attrs[4 * i] != HumanMesh.PART_HEAD or attrs[4 * i + 2] > 0.50 or attrs[4 * i + 2] < 0.0:
				continue
			var v: Vector3 = points[i]
			var h: float = (v.y - p.chin_y) / p.head_h
			if absf(h - 0.058) < 0.012:
				jaw = maxf(jaw, absf(v.x))
			if absf(h - 0.42) < 0.012:
				cheek = maxf(cheek, absf(v.x))
			if absf(v.x) > 0.001:
				continue
			# The lip rows travel with the mouth. Read their rest levels
			# from the shader coordinates and measure depth on the mesh.
			var level := uv[i].y + 0.5
			if h >= 0.30 and h < 0.40:
				tip = maxf(tip, v.z)
				section_count += 1
				check(normals[i].z > 0.50, "no dark shelf under the nose")
			elif level >= 0.19 and level < 0.24:
				lip = maxf(lip, v.z)
			elif absf(level - 0.177) < 0.001:
				lower_lip = maxf(lower_lip, v.z)
			elif absf(level - 0.139) < 0.001:
				hollow = maxf(hollow, v.z)
			elif absf(h - 0.085) < 0.001:
				chin = maxf(chin, v.z)
		var recess: float = (chin - hollow) / p.head_h
		check(recess > 0.003 and recess < 0.016, kind + " shallow hollow beneath lower lip")
		offsets.append((lip - lower_lip) / p.head_h)
		check(jaw > cheek * 0.40 and jaw < cheek * 0.81, kind + " jaw separates from the upper neck")
		check(section_count >= 6, "resolve underside and tip within existing ring budget")
		var relief: float = (tip - lip) / p.head_h
		check(relief > 0.025 and relief < 0.11, "%s nasal projection %.3f head heights" % [kind, relief])
	check(offsets.max() - offsets.min() > 0.005, "relative lip projection varies between faces")


func test_jaw_skinning_and_speech_transitions() -> void:
	var d: Dictionary = BodyParams.canonical("male")
	d["flags"] = 2
	d["appearance_seed"] = 803
	var p: BodyParams = BodyParams.from_identity(d)
	var mesh: Array = HumanMesh.build(p)
	var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = mesh[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = mesh[Mesh.ARRAY_WEIGHTS]
	var attrs: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
	var lip: int = -1
	var lip_weight: float = 0.0
	var beard_weight: float = 0.0
	var stray: int = 0
	for i: int in vertices.size():
		var v: Vector3 = vertices[i]
		var h: float = (v.y - p.chin_y) / p.head_h
		for k: int in range(i * 4, i * 4 + 4):
			if bones[k] != HumanSkeleton.JAW or weights[k] == 0.0:
				continue
			var part: float = attrs[4 * i]
			var level := h
			if part == HumanMesh.PART_HEAD:
				level = uv[i].y + 0.5
			elif part == HumanMesh.PART_BEARD:
				level = attrs[4 * i + 1]
			if h > 0.28 or v.z < -0.013 or (level >= 0.2145 and absf(v.x) < 0.024):
				stray += 1
			if part == HumanMesh.PART_HEAD and absf(v.x) < 0.001 and absf(level - 0.177) < 0.002:
				lip = i
				lip_weight = weights[k]
			if part == HumanMesh.PART_BEARD:
				beard_weight = maxf(beard_weight, weights[k])
	check_eq(stray, 0, "upper lip, nose and back of skull stay fixed in head space")
	check(beard_weight > 0.9 and lip_weight > 0.9, "beard and lower lip follow jaw")
	if lip < 0:
		return
	var pose := HumanPose.new(p)
	pose.activity = HumanPose.ACT_TALK
	pose.snap(Vector3.ZERO, 0.0)
	var peak: float = 0.0
	var max_step: float = 0.0
	var prev: float = 0.0
	var low: float = 0.0
	var high: float = 0.0
	var dt: float = 1.0 / 120.0
	var hinge: Vector3 = pose.joints[HumanSkeleton.JAW]
	var from_hinge: Vector3 = vertices[lip] - hinge
	# Measure the skinned midline vertex relative to the moving head.
	for tick: int in 960:
		pose.talk_phase = float(tick) / 960.0
		pose.update(dt)
		var rotated: Vector3 = pose.rot[HumanSkeleton.JAW] * from_hinge
		var drop: float = (from_hinge.y - rotated.y) * lip_weight
		peak = maxf(peak, drop)
		max_step = maxf(max_step, absf(drop - prev))
		prev = drop
		low = minf(low, pose.speech.y)
		high = maxf(high, pose.speech.y)
		if tick >= 480 or (tick >= 185 and tick < 205):
			check(pose.speech == Vector2.ZERO, "closed during breath and reply")
	print("    lower lip peak %.2f mm, step %.2f mm at 120 Hz, rounding %.2f to %.2f" % [peak * 1000.0, max_step * 1000.0, low, high])
	check(peak > 0.004 and peak < 0.009 and max_step < 0.001, "visible, bounded opening")
	check(low < -0.3 and high > 0.3, "spread and round shapes")
	pose.talk_phase = 0.1
	pose.look_at_dir = Vector3(0.4, 0.2, 1.0)
	for tick: int in 90:
		pose.update(dt)
		if pose.speech.x > 0.5:
			break
	check(pose.speech.x > 0.5, "speaking before interruption")
	var rig := HumanRig.new()
	add(rig)
	var body: ArrayMesh = HumanMesh.to_mesh(mesh)
	var skin: Skin = HumanSkeleton.make_skin(pose.joints)
	rig.assign(1, p, body, skin, pose.joints)
	rig.apply_pose(pose)
	check(rig._speech.x > 0.5, "active speaker drove the material")
	check(rig._attention.w == 1.0, "speaker tracks partner")
	pose.turn_blink = 0.8
	rig.apply_pose(pose)
	check(rig._blink > 0.79 and rig._speech == pose.speech, "blink preserves speech")
	rig.assign(2, p, body, skin, pose.joints)
	check(rig._attention == Vector4.ZERO, "reused rig resets gaze and brow")
	check(rig._blink == 0.0, "reused rig opens eyes")
	check(rig._speech == Vector2.ZERO and rig.get_bone_pose_rotation(HumanSkeleton.JAW).is_equal_approx(Quaternion.IDENTITY), "reused rig resets both jaw and lips")
	pose.activity = HumanPose.ACT_IDLE
	pose.update(dt)
	check(pose.speech.x > 0.0, "no snap shut on interruption")
	check(pose.attention == Vector4.ZERO, "idle face ignores stale target")
	for tick: int in 12:
		pose.update(dt)
	check(pose.speech == Vector2.ZERO and pose.rot[HumanSkeleton.JAW] == Quaternion.IDENTITY, "neutral after interruption")


static func _skin_point(mesh: Array, i: int, joints: PackedVector3Array, pose: Array[Transform3D]) -> Vector3:
	var point := Vector3.ZERO
	var v: Vector3 = mesh[Mesh.ARRAY_VERTEX][i]
	for k: int in 4:
		var weight: float = mesh[Mesh.ARRAY_WEIGHTS][4 * i + k]
		if weight > 0.0:
			var bone: int = mesh[Mesh.ARRAY_BONES][4 * i + k]
			point += weight * (pose[bone] * (v - joints[bone]))
	return point


# Measure fingertip travel in palm space so arm and wrist rotation cannot
# satisfy the test. Keep the animation off the arm steadying a bag.
func test_walk_curl_on_skinned_fingers() -> void:
	var d := BodyParams.canonical("male")
	d.appearance_seed = 88
	var p := BodyParams.from_identity(d)
	var mesh: Array = HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var parts: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var tips: Array[int] = []
	for i: int in points.size():
		if parts[i * 4] == HumanMesh.PART_HAND and parts[i * 4 + 1] == 1.0 and points[i].x > 0.0:
			tips.append(i)
	check_eq(tips.size(), 5, "one thumb and four finger tips")
	if tips.size() != 5:
		return
	var hand: int = HumanSkeleton.L_HAND
	var spans := Vector2(INF, -INF)
	for hz: int in [30, 60, 120]:
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.outdoors = true
		pose.activity = HumanPose.ACT_WALK
		var lo := Vector4(INF, INF, INF, INF)
		var hi := -lo
		var prev := Vector3.ZERO
		var max_speed: float = 0.0
		var dt: float = 1.0 / hz
		for tick: int in 3 * hz:
			pose.pos.z += 1.35 * dt
			pose.update(dt)
			var g: Array[Transform3D] = pose.fk()
			var inv: Transform3D = g[hand].affine_inverse()
			for k: int in 4:
				var tip: Vector3 = inv * _skin_point(mesh, tips[k + 1], pose.joints, g)
				if k == 0:
					if tick > 0:
						max_speed = maxf(max_speed, tip.distance_to(prev) / dt)
					prev = tip
				if tick >= hz:
					lo[k] = minf(lo[k], tip.x)
					hi[k] = maxf(hi[k], tip.x)
		var travel: Vector4 = (hi - lo) * 1000.0
		print("    %d Hz inward travel mm %v, peak index speed %.3f m/s" % [hz, travel, max_speed])
		spans.x = minf(spans.x, travel.x)
		spans.y = maxf(spans.y, travel.x)
		for k: int in 4:
			check(travel[k] > 4.0 and travel[k] < 25.0, "a loose curl, short of a fist")
		check(max_speed < 0.25, "no one-frame snap")
		pose.activity = HumanPose.ACT_IDLE
		for tick: int in hz:
			pose.update(dt)
		check(pose.hand_shape == Vector2.ZERO, "returns to relaxed mesh after stopping")
	check(spans.y - spans.x < 1.0, "index excursion agrees within a millimetre across rates")
	for held: int in [HumanPose.Carriage.LEFT, HumanPose.Carriage.RIGHT]:
		var pose := HumanPose.new(p)
		pose._street_carriage = held
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		var side: int = 0 if held == HumanPose.Carriage.LEFT else 1
		var peak := Vector2.ZERO
		for tick: int in 120:
			pose.pos.z += 1.35 / 60.0
			pose.update(1.0 / 60.0)
			peak = peak.max(pose.hand_shape.abs())
		check(peak[side] == 0.0 and peak[1 - side] > 0.2, "only the free hand curls")
		pose.rest_hands()
		check(pose.hand_shape == Vector2.ZERO and pose._walk_curl == Vector2.ZERO, "tier release clears curl")


func test_middle_and_ring_skin_isolation() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	var pose := HumanPose.new(p)
	var mesh: Array = HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var neutral: Array[Transform3D] = pose.fk()
	for hand: int in [HumanSkeleton.L_HAND, HumanSkeleton.R_HAND]:
		var first: int = HumanSkeleton.L_DIGITS if hand == HumanSkeleton.L_HAND else HumanSkeleton.R_DIGITS
		var tips: Array[int] = []
		for i: int in points.size():
			if tags[i * 4] == HumanMesh.PART_HAND and tags[i * 4 + 1] == 1.0 and points[i].x * pose.joints[hand].x > 0.0:
				tips.append(i)
		if not check(tips.size() == 5, "thumb and four finger caps"):
			return
		# Flex each hinge separately. Check the actual skinned tips, not
		# just the parent list or the procedural animation controls.
		for digit: int in [2, 3]:
			for hinge: int in 2:
				var bone: int = first + HumanSkeleton.FINGER_OFFSETS[digit - 1] + hinge
				pose.rot[bone] = Quaternion(Vector3.BACK, -signf(points[tips[digit]].x) * 0.3)
				var bent: Array[Transform3D] = pose.fk()
				for k: int in tips.size():
					var tip: int = tips[k]
					var travel: float = _skin_point(mesh, tip, pose.joints, bent).distance_to(_skin_point(mesh, tip, pose.joints, neutral))
					check(travel > 0.008 if k == digit else travel < 0.00001, "joint %d moved tip %d by %.3f mm" % [bone, k, travel * 1000.0])
				pose.rot[bone] = Quaternion.IDENTITY


func test_asymmetric_release_preserves_every_finger_during_reassignment() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var pose := HumanPose.new(p)
	var rig := HumanRig.new()
	add(rig)
	var mesh := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(pose.joints)
	# Hold the outer chains still while the middle and ring fingers settle.
	# Release the two hands at different times and rebind mid-release.
	for tick: int in 90:
		var hands := Vector2(-0.62 if tick < 16 else 0.0, 0.48 if tick < 31 else 0.0)
		pose._hand_shapes(hands, 0.0 if tick == 0 else 1.0 / 60.0)
		if tick == 0:
			check(pose.hand_shape != Vector2.ZERO and pose.inner_shape == Vector4.ZERO, "outer chains alone moved")
		elif tick == 21:
			check(pose.hand_shape.x == 0.0 and pose.inner_shape.x != 0.0, "left hand still releasing")
		elif tick == 39:
			check(pose.hand_shape == Vector2.ZERO and pose.inner_shape.z != 0.0, "right hand still releasing")
		if tick == 0 or tick == 21 or tick == 39:
			rig.assign(tick + 1, p, mesh, skin, pose.joints)
		rig.apply_pose(pose)
		for first: int in [HumanSkeleton.L_DIGITS, HumanSkeleton.R_DIGITS]:
			for bone: int in range(first, first + HumanSkeleton.DIGITS_PER_HAND):
				check(rig.get_bone_pose_rotation(bone).is_equal_approx(pose.rot[bone]), "tick %d, bone %d" % [tick, bone])
	check_eq(pose.inner_shape, Vector4.ZERO, "both hands settle")


func test_inner_finger_timing_and_release() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	var pose := HumanPose.new(p)
	var rig := HumanRig.new()
	add(rig)
	rig.assign(1, p, HumanMesh.to_mesh(HumanMesh.build(p)), HumanSkeleton.make_skin(pose.joints), pose.joints)
	for hz: int in [30, 60, 120]:
		var dt: float = 1.0 / hz
		for closing: bool in [true, false]:
			var half := Vector2i.ZERO
			for tick: int in hz:
				pose._hand_shapes(Vector2(-0.5, -0.5) if closing else Vector2.ZERO, dt)
				rig.apply_pose(pose)
				for digit: int in 2:
					var value: float = pose.inner_shape[digit]
					if half[digit] == 0 and (value <= -0.25 if closing else value >= -0.25):
						half[digit] = tick + 1
			var delay_ms: float = (half.x - half.y) * dt * 1000.0
			print("    %d Hz closing %s, middle minus ring half-response %.1f ms" % [hz, closing, delay_ms])
			check(half.x > 0 and half.y > 0 and (delay_ms > 0.0 if closing else delay_ms < 0.0), "ring leads curl and middle leads release")
			check(absf(delay_ms) < 80.0, "adjacent fingers stay coordinated")
		check(pose.inner_shape == Vector4.ZERO, "release settles after the palm stops")
		for first: int in [HumanSkeleton.L_DIGITS, HumanSkeleton.R_DIGITS]:
			for i: int in range(HumanSkeleton.MIDDLE, HumanSkeleton.DIGITS_PER_HAND):
				check(rig.get_bone_pose_rotation(first + i).is_equal_approx(Quaternion.IDENTITY), "last easing step reaches the rig")
	pose._hand_shapes(Vector2(-0.7, 0.8), 0.1)
	pose.rest_hands()
	check(pose.inner_shape == Vector4.ZERO, "immediate reset on tier release")


func test_speaking_hand_opens_and_releases() -> void:
	for seed_value: int in [442, 803]:
		var d := BodyParams.canonical("female" if seed_value == 442 else "male")
		d.appearance_seed = seed_value
		var p := BodyParams.from_identity(d)
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		var mesh: Array = HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var parts: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var hand: int = HumanSkeleton.L_HAND if seed_value == 442 else HumanSkeleton.R_HAND
		var tips: Array[int] = []
		for i: int in points.size():
			if parts[i * 4] == HumanMesh.PART_HAND and parts[i * 4 + 1] == 1.0 and points[i].x * pose.joints[hand].x > 0.0:
				tips.append(i)
		check_eq(tips.size(), 5, "thumb and four finger caps")
		if tips.size() != 5:
			return
		var span: float = points[tips[1]].distance_to(points[tips[4]])
		pose.activity = HumanPose.ACT_TALK
		pose.talk_phase = 0.13
		for tick: int in 60:
			pose.update(1.0 / 60.0)
		var g: Array[Transform3D] = pose.fk()
		var index: Vector3 = _skin_point(mesh, tips[1], pose.joints, g)
		var little: Vector3 = _skin_point(mesh, tips[4], pose.joints, g)
		var fan: float = index.distance_to(little) - span
		check(fan > 0.01 and fan < 0.025, "speaker opens fingers %.1f mm beyond rest" % (fan * 1000))
		var rig := HumanRig.new()
		add(rig)
		var body: ArrayMesh = HumanMesh.to_mesh(mesh)
		var skin: Skin = HumanSkeleton.make_skin(pose.joints)
		rig.assign(1, p, body, skin, pose.joints)
		rig.apply_pose(pose)
		var thumb: int = HumanSkeleton.L_DIGITS + 4 if hand == HumanSkeleton.L_HAND else HumanSkeleton.R_DIGITS + 4
		check(rig.get_bone_pose_rotation(thumb).get_angle() > 0.2, "thumb independently opens")
		rig.assign(2, p, body, skin, pose.joints)
		check(rig.get_bone_pose_rotation(thumb).is_equal_approx(Quaternion.IDENTITY), "recycled rig relaxes its thumb")
		pose.activity = HumanPose.ACT_IDLE
		pose.update(1.0 / 60.0)
		check(pose.hand_shape.length() > 0.1, "release takes more than one frame")
		for tick: int in 60:
			pose.update(1.0 / 60.0)
		check(pose.hand_shape == Vector2.ZERO, "fingers settle after interruption")


func test_pack_fingertips_clear_shirt() -> void:
	# A wrist-axis test missed the index finger passing through the jacket.
	var d := BodyParams.canonical("female")
	d.appearance_seed = 442
	var p := BodyParams.from_identity(d)
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, -1.05)
	pose.activity = HumanPose.ACT_TALK
	pose.outdoors = true
	pose.look_at_dir = Vector3.LEFT
	pose.talk_phase = 0.73
	for tick: int in 120:
		pose.update(1.0 / 60.0)
	check(pose.hand_shape.y < -0.9 and pose.hand_shape.x == 0.0, "only the supporting hand gathers at the pack")
	var g: Array[Transform3D] = pose.fk()
	var mesh: Array = HumanMesh.build(p)
	var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var idx: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var tips: Array[Vector3] = []
	var grip := PackedInt32Array()
	var strap := PackedVector3Array()
	var pads: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var shirt := PackedVector3Array()
	shirt.resize(v.size())
	for i: int in v.size():
		if tags[4 * i] == HumanMesh.PART_BAG and mesh[Mesh.ARRAY_TEX_UV][i].x == 3.0 and v[i].x < 0.0:
			strap.append(_skin_point(mesh, i, pose.joints, g))
			if tags[4 * i + 1] == 0.5:
				grip.append(i)
		if tags[4 * i] == HumanMesh.PART_HAND:
			for k: int in 4:
				var bone: int = mesh[Mesh.ARRAY_BONES][4 * i + k]
				if mesh[Mesh.ARRAY_WEIGHTS][4 * i + k] < 0.9:
					continue
				if bone == HumanSkeleton.R_DIGITS + 4:
					pads[0].append(_skin_point(mesh, i, pose.joints, g))
				elif bone == HumanSkeleton.R_DIGITS or bone == HumanSkeleton.R_DIGITS + 1:
					pads[1].append(_skin_point(mesh, i, pose.joints, g))
		if tags[4 * i] == HumanMesh.PART_TRUNK:
			shirt[i] = _skin_point(mesh, i, pose.joints, g)
		elif tags[4 * i] == HumanMesh.PART_HAND and tags[4 * i + 1] == 1.0 and v[i].x < 0.0:
			tips.append(_skin_point(mesh, i, pose.joints, g))
	var gap: float = INF
	for i: int in range(0, idx.size(), 3):
		var a: int = idx[i]
		if tags[4 * a] != HumanMesh.PART_TRUNK or v[a].y < p.hip_y or v[a].z < 0.0:
			continue
		for tip: Vector3 in tips:
			var hit: Variant = Geometry3D.ray_intersects_triangle(tip + Vector3.BACK * 0.2, Vector3.FORWARD, shirt[a], shirt[idx[i + 1]], shirt[idx[i + 2]])
			if hit is Vector3:
				gap = minf(gap, tip.z - hit.z)
	print("    pack fingertip to shirt depth %.2f mm" % (gap * 1000.0))
	check(gap >= 0.0 and gap < 0.012, "fingertips settle near the jacket surface")
	# Sample the four sides of each webbing panel across its length.
	# A wrist target alone would pass even if both digits floated clear.
	for pad: PackedVector3Array in pads:
		var distance: float = INF
		for i: int in range(0, strap.size() - 4, 4):
			for k: int in 4:
				var a: int = i + k
				var b: int = i + (k + 1) % 4
				for step: int in 21:
					var u: float = step * 0.05
					var left := strap[a].lerp(strap[a + 4], u)
					var right := strap[b].lerp(strap[b + 4], u)
					for pt: Vector3 in pad:
						distance = minf(distance, pt.distance_to(Geometry3D.get_closest_point_to_segment(pt, left, right)))
		print("    digit to webbing %.2f mm" % (distance * 1000.0))
		check(distance < 0.003, "thumb and index each contact the raised strap")
	check_eq(grip.size(), 4, "raised strap has a solid cross section")
	for tick: int in 30:
		pose.update(1.0 / 60.0)
		g = pose.fk()
		var center := Vector3.ZERO
		for i: int in grip:
			center += _skin_point(mesh, i, pose.joints, g) * 0.25
		var pinch: Vector3 = g[HumanSkeleton.R_HAND] * (Vector3(0.019, -0.0938, 0.0371) * (p.hand_len / 0.19))
		check(center.distance_to(pinch) < 0.001, "held strap follows the pinch through torso motion")
	pose.snap(Vector3.ZERO, 0.0)
	check(pose.off[HumanSkeleton.WEBBING] == Vector3.ZERO, "snap releases the strap")
	check(pose.hand_shape == Vector2.ZERO, "snap clears a held reach")


func test_pack_webbing_follows_chest() -> void:
	# Measure the centerline of the free strap below the grip. A sharp
	# corner here used to look like a rigid elbow across the jacket.
	var d := BodyParams.canonical("female")
	d.appearance_seed = 442
	var p := BodyParams.from_identity(d)
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.activity = HumanPose.ACT_TALK
	pose.outdoors = true
	var mesh: Array = HumanMesh.build(p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var strip := PackedInt32Array()
	for i: int in vertices.size():
		if tags[4 * i] == HumanMesh.PART_BAG and mesh[Mesh.ARRAY_TEX_UV][i].x == 3.0 and vertices[i].x > 0.0 and tags[4 * i + 1] < 0.5:
			strip.append(i)
	check(strip.size() >= 12 and strip.size() % 4 == 0, "complete lower strap sections")
	if strip.size() % 4 != 0:
		return
	var peak: float = 0.0
	for tick: int in 120:
		pose.talk_phase = 0.6 + tick / 480.0
		pose.update(1.0 / 60.0)
		if tick % 6 != 0:
			continue
		var g := pose.fk()
		var previous := Vector3.ZERO
		var direction := Vector3.ZERO
		for i: int in range(0, strip.size(), 4):
			var center := Vector3.ZERO
			for k: int in 4:
				center += _skin_point(mesh, strip[i + k], pose.joints, g) * 0.25
			var segment := center - previous
			if i >= 8:
				peak = maxf(peak, direction.angle_to(segment))
			previous = center
			direction = segment
	print("    lower strap peak bend %.2f degrees" % rad_to_deg(peak))
	check(rad_to_deg(peak) < 30.0, "no sharp corner below the hand")


func test_long_hair_clears_raised_collar() -> void:
	var d := BodyParams.canonical("female")
	d.appearance_seed = 442
	var p := BodyParams.from_identity(d)
	var mesh := HumanMesh.build(p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var rim := PackedInt32Array()
	var outer := PackedInt32Array()
	for i: int in vertices.size():
		if tags[i * 4] == HumanMesh.PART_COLLAR and is_equal_approx(tags[i * 4 + 1], 2.0 / 3.0):
			rim.append(i)
	# Only the outside of the crescent can reveal the lip through the hair.
	for i: int in range(0, indices.size(), 3):
		var a: int = indices[i]
		if tags[4 * a] != HumanMesh.PART_HAIR_LONG or absf(vertices[a].y - p.neck_y) > 0.06:
			continue
		if tags[4 * a + 2] < 0.5 and tags[4 * indices[i + 1] + 2] < 0.5 and tags[4 * indices[i + 2] + 2] < 0.5:
			outer.append_array(indices.slice(i, i + 3))
	check(rim.size() > 2 and not outer.is_empty(), "raised collar and outer hair present")
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, -1.05)
	pose.activity = HumanPose.ACT_TALK
	pose.outdoors = true
	pose.look_at_dir = Vector3(-1.1, 0.12, 0)
	# Work in millimetres so small triangles clear the intersection epsilon.
	var skin := PackedVector3Array()
	skin.resize(vertices.size())
	var crossings: int = 0
	for tick: int in 480:
		pose.talk_phase = fposmod(0.25 + tick / 480.0, 1.0)
		pose.update(1.0 / 60.0)
		if tick % 30 != 0:
			continue
		var g := pose.fk()
		for i: int in rim:
			skin[i] = _skin_point(mesh, i, pose.joints, g) * 1000.0
		for i: int in outer:
			skin[i] = _skin_point(mesh, i, pose.joints, g) * 1000.0
		for i: int in range(0, outer.size(), 3):
			for j: int in range(1, rim.size()):
				if Geometry3D.segment_intersects_triangle(skin[rim[j - 1]], skin[rim[j]], skin[outer[i]], skin[outer[i + 1]], skin[outer[i + 2]]) != null:
					crossings += 1
	check_eq(crossings, 0, "collar rim stays under the hair through the head turn")


func test_cheek_hair_drape() -> void:
	for seed_id: int in [442, 443, 446, 447]:
		_check_cheek_drape(seed_id)


func _check_cheek_drape(seed_id: int) -> void:
	var d := BodyParams.canonical("female")
	d.appearance_seed = seed_id
	var p := BodyParams.from_identity(d)
	var mesh := HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var first: int = -1
	for i: int in points.size():
		if tags[4 * i] == HumanMesh.PART_HAIR_LONG:
			first = i
			break
	if not check(first >= 0, "temple locks present"):
		return
	var lock: int = first if points[first + 48].y < points[first + 97].y else first + 49
	var hs: float = p.head_h / 0.23
	var ends := AABB(points[lock + 42], Vector3.ZERO)
	for j: int in range(43, 48):
		ends = ends.expand(points[lock + j])
	check(ends.size.x >= 0.007 * hs and ends.size.y >= 0.006 * hs, "loose hair retains width and uneven ends")
	check(points[lock + 48].y < ends.position.y, "cap stays below the longest end")
	var side: float = signf(points[lock].x)
	var face := PackedInt32Array()
	for i: int in range(0, indices.size(), 3):
		var a: int = indices[i]
		if tags[4 * a] == HumanMesh.PART_HEAD and points[a].x * side > 0.0 and points[a].y > p.chin_y - 0.02 and points[a].y < p.eye_y:
			face.append_array(indices.slice(i, i + 3))
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.outdoors = true
	var skin := PackedVector3Array()
	skin.resize(points.size())
	var low := Vector3.ONE * INF
	var high := Vector3.ONE * -INF
	for tick: int in 156:
		pose.look_at_dir = Vector3(-4.5 + (tick - 90) / 15.0, -0.44, 1.9) if tick >= 90 and tick < 123 else Vector3.ZERO
		pose.update(1.0 / 60.0)
		if tick < 112:
			continue
		var g := pose.fk()
		var inv: Transform3D = g[HumanSkeleton.HEAD].affine_inverse()
		for i: int in face:
			skin[i] = inv * _skin_point(mesh, i, pose.joints, g) * 1000.0
		for k: int in 3:
			var j: int = lock + (k + 2) * 6 + (3 if side > 0 else 0)
			var v: Vector3 = inv * _skin_point(mesh, j, pose.joints, g) * 1000.0
			var start := v + Vector3.RIGHT * side * 30.0
			var end := v - Vector3.RIGHT * side * 60.0
			var gap: float = INF
			for i: int in range(0, face.size(), 3):
				var hit: Variant = Geometry3D.segment_intersects_triangle(start, end, skin[face[i]], skin[face[i + 1]], skin[face[i + 2]])
				if hit != null:
					gap = minf(gap, side * (v.x - hit.x))
			low[k] = minf(low[k], gap)
			high[k] = maxf(high[k], gap)
	print("    cheek gaps mm ", seed_id, " ", low, " to ", high)
	check(low[low.min_axis_index()] > 0, "strand stays outside skin")
	check(high.x < 6 and high.y < 6 and high.z < 6, "upper lock follows cheek down to the lower edge")


func test_jaw_lock_clearance() -> void:
	for seed_id: int in range(436, 452):
		_check_jaw_lock(seed_id)


func _check_jaw_lock(seed_id: int) -> void:
	var d := BodyParams.canonical("female")
	d.appearance_seed = seed_id
	d.hair_style = BodyParams.HAIR_LONG
	var p := BodyParams.from_identity(d)
	var mesh := HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var first: int = -1
	for i: int in points.size():
		if tags[i * 4] == HumanMesh.PART_HAIR_LONG:
			first = i
			break
	check(first >= 0, "long hair present")
	if first < 0:
		return
	# The outer layer tapers toward the inner layer at both shoulder edges.
	var hem: int = first + 98 + 27 * 24
	var hs: float = p.head_h / 0.23
	for edge: int in [0, 11]:
		var across: float = absf(points[hem + edge].x - points[hem + 23 - edge].x)
		check(across > 0.002 * hs and across < 0.005 * hs, "thin, distinct hair layers at the shoulder")
		check(points[hem + edge].y > points[hem + 23 - edge].y, "outer layer ends first")
	# Two 49-vertex temple locks before the curtain. Test the longer side.
	var lock: int = first if points[first + 48].y < points[first + 97].y else first + 49
	var curtain := PackedInt32Array()
	for i: int in range(0, indices.size(), 3):
		var a: int = indices[i]
		if a < first + 98 or tags[4 * a] != HumanMesh.PART_HAIR_LONG:
			continue
		if points[a].x * points[lock].x > 0.0 and absf(points[a].y - p.chin_y) < 0.13:
			curtain.append_array(indices.slice(i, i + 3))
	check(not curtain.is_empty(), "curtain on the loose side")
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.outdoors = true
	var skin := PackedVector3Array()
	skin.resize(points.size())
	var hits: int = 0
	for tick: int in 156:
		pose.look_at_dir = Vector3(-4.5 + (tick - 90) / 15.0, -0.44, 1.9) if tick >= 90 and tick < 123 else Vector3.ZERO
		pose.update(1.0 / 60.0)
		if tick < 112:
			continue
		var g := pose.fk()
		for j: int in curtain:
			skin[j] = _skin_point(mesh, j, pose.joints, g) * 1000.0
		for j: int in range(lock + 18, lock + 49):
			skin[j] = _skin_point(mesh, j, pose.joints, g) * 1000.0
		for j: int in range(lock + 18, lock + 48):
			var end: int = mini(j + 6, lock + 48)
			for i: int in range(0, curtain.size(), 3):
				if Geometry3D.segment_intersects_triangle(skin[j], skin[end], skin[curtain[i]], skin[curtain[i + 1]], skin[curtain[i + 2]]) != null:
					hits += 1
					break
	print(seed_id, " jaw lock longitudinal edges piercing curtain across 44 frames: ", hits)
	check_eq(hits, 0, "loose lock stays outside the curtain through the glance")


func test_temple_lock_follow_through() -> void:
	var d := BodyParams.canonical("female")
	d.appearance_seed = 442
	var p := BodyParams.from_identity(d)
	var mesh := HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	# Two locks precede the back curtain, each with eight hexagonal rings and a cap.
	var first: int = -1
	for i: int in points.size():
		if tags[4 * i] == HumanMesh.PART_HAIR_LONG:
			first = i
			break
	check(first >= 0, "long hair present")
	if first < 0:
		return
	var tips := [first + 48, first + 97]
	if points[tips[0]].y > points[tips[1]].y:
		tips.reverse()
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.outdoors = true
	var peak := Vector2.ZERO
	var drift: float = 0.0
	for tick: int in 156:
		pose.look_at_dir = Vector3(-4.5 + (tick - 90) / 15.0, -0.44, 1.9) if tick >= 90 and tick < 123 else Vector3.ZERO
		pose.update(1.0 / 60.0)
		if tick < 112:
			continue
		var g := pose.fk()
		for side: int in 2:
			var tip: int = tips[side]
			for i: int in [tip - 48, tip]:
				var rigid: Vector3 = g[HumanSkeleton.HEAD] * (points[i] - pose.joints[HumanSkeleton.HEAD])
				var mm: float = 1000.0 * rigid.distance_to(_skin_point(mesh, i, pose.joints, g))
				if i == tip:
					peak[side] = maxf(peak[side], mm)
				else:
					drift = maxf(drift, mm)
	print("    temple tip peaks in mm ", peak, " root drift ", drift)
	check(drift < 0.01, "temples stay attached")
	check(peak.x > 6.0 and peak.x < 26.0, "free lock follows through within jaw clearance")
	check(peak.y < 7.0 and peak.y < peak.x * 0.5, "tucked lock stays near ear")


# Follow the actual skinned end while a speaker looks down and back up.
# Compare with a rigid attachment to isolate the hair from the nod itself.
func test_ponytail_bow_and_recover() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for who: int in [1, 3]:
		var p := BodyParams.from_identity(Cast.AGE_CAST[who])
		p.hair_style = BodyParams.HAIR_PONYTAIL
		p.top = BodyParams.Top.HOODIE
		var mesh := HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var tip := -1
		for i: int in points.size():
			if tags[4 * i] == HumanMesh.PART_PONYTAIL and (tip < 0 or points[i].y < points[tip].y):
				tip = i
		if not check(tip >= 0, "visible ponytail tip"):
			return
		for hz: int in [30, 60, 120]:
			var pose := HumanPose.new(p)
			pose.activity = HumanPose.ACT_TALK
			pose.outdoors = true
			pose.talk_phase = 0.45
			pose.snap(Vector3.ZERO, 0.0)
			var upright := 0.0
			var rise := 0.0
			var bowed := 0.0
			var speed := 0.0
			var previous := 0.0
			var rest := 0.0
			for tick: int in range(-hz, 3 * hz):
				pose.look_at_dir = Vector3(0.0, -0.48 if tick >= 0 and tick < hz else 0.0, 1.25)
				pose.update(1.0 / hz)
				if tick < -1:
					continue
				var g := pose.fk()
				var rigid := g[HumanSkeleton.HEAD] * (points[tip] - pose.joints[HumanSkeleton.HEAD])
				var actual := _skin_point(mesh, tip, pose.joints, g)
				var drop := rigid.y - actual.y
				var length_y := g[HumanSkeleton.TAIL].origin.y - actual.y
				if tick == -1:
					upright = length_y
					check(absf(drop) < 0.003, "stable tip while upright")
				else:
					speed = maxf(speed, absf(drop - previous) * hz)
				if tick == hz - 1:
					rise = upright - length_y
					bowed = drop
					check(g[HumanSkeleton.HEAD].basis.z.y < -0.30, "chin lowered")
					check(drop > 0.024 and drop < 0.055, "tip hangs below the rigid arc")
				if tick >= 2.5 * hz:
					rest = maxf(rest, absf(drop))
				previous = drop
			print("    cast %d %d Hz rise %.1f mm drop %.1f mm peak %.2f m/s rest %.2f mm" % [who, hz, 1000 * rise, 1000 * bowed, speed, 1000 * rest])
			# One pixel at 5 m spans 4.3 mm. Allow some lift over the
			# collar but reject the full 55 mm sweep of the stiff tail.
			check(rise > 0.006 and rise < 0.034, "tip rises less than the rigid tail")
			check(speed < 0.55 and rest < 0.003, "smooth return and subpixel settling")


func test_ponytail_releases_hidden_pack() -> void:
	_check_ponytail_release(BodyParams.from_identity(BodyParams.canonical("female")))
	var tall := BodyParams.canonical("male")
	tall.height_m = 1.86
	_check_ponytail_release(BodyParams.from_identity(tall))


func _check_ponytail_release(p: BodyParams) -> void:
	p.hair_style = BodyParams.HAIR_PONYTAIL
	p.seed = 0 # longest drop
	p.bag = BodyParams.Bag.NONE
	var loose := HumanMesh.new()
	loose.p = p
	loose._ponytail()
	p.bag = BodyParams.Bag.PACK
	var mesh := HumanMesh.build(p)
	var joints := HumanSkeleton.joints(p)
	var rig := HumanRig.new()
	var skin := HumanSkeleton.make_skin(joints)
	var body := HumanMesh.to_mesh(mesh)
	rig.assign(1, p, body, skin, joints)
	rig.set_outdoors(false)
	var indoor: Array[Transform3D] = []
	for bone: int in joints.size():
		indoor.append(rig.get_bone_global_pose(bone))
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var count := 0
	var bend := 0.0
	var error := 0.0
	for i: int in vertices.size():
		if tags[4 * i] != HumanMesh.PART_PONYTAIL:
			continue
		var target: Vector3 = loose._v[count]
		bend = maxf(bend, vertices[i].distance_to(target))
		error = maxf(error, _skin_point(mesh, i, joints, indoor).distance_to(target))
		count += 1
	check(count == loose._v.size() and bend > 0.035, "long ends rest over pack")
	check(error < 0.006, "indoor hair within 6 mm of unpacked shape, error %f" % error)
	var rest := rig.get_bone_rest(HumanSkeleton.LOOSE_HAIR).origin
	rig.set_outdoors(true)
	check(rig.get_bone_pose_position(HumanSkeleton.LOOSE_HAIR).is_equal_approx(rest), "pack returns")
	rig.set_outdoors(false)
	rig.assign(2, p, body, skin, joints)
	check(rig.get_bone_pose_position(HumanSkeleton.LOOSE_HAIR).is_equal_approx(rest), "pool resets release")
	rig.free()


# At an upward glance the back of the head dips towards the hood.
# Cast from behind to the skinned hair. Cloth should never be first.
func test_ponytail_clears_clothing_during_glances() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	# Samples from an eight-second conversation. Each row gives the
	# cast index, clothing, target height difference in metres and tick.
	# A fifth field forces a pack and selects the length and sweep.
	const CASES := [
		[0, BodyParams.Top.HOODIE, 0.23, 69],
		[1, BodyParams.Top.HOODIE, -0.33, 153],
		[2, BodyParams.Top.HOODIE, 0.42, 177],
		[4, BodyParams.Top.HOODIE, 0.0, 66],
		[0, BodyParams.Top.TEE, 0.13, 103],
		[0, BodyParams.Top.JACKET, 0.70, 69],
		[0, BodyParams.Top.HOODIE, 0.42, 83, 0],
		[0, BodyParams.Top.JACKET, 0.13, 103, 1],
		[4, BodyParams.Top.TEE, 0.42, 177, 0],
		[4, BodyParams.Top.TEE, 0.42, 177, 12],
	]
	for sample: Array in CASES:
		var who: int = sample[0]
		var p := BodyParams.from_identity(Cast.AGE_CAST[who])
		p.hair_style = BodyParams.HAIR_PONYTAIL
		p.top = sample[1]
		var pack := sample.size() == 5
		if pack:
			p.bag = BodyParams.Bag.PACK
			p.seed = sample[4]
		var dy: float = sample[2]
		var steps: int = sample[3]
		var pose := HumanPose.new(p)
		pose.activity = HumanPose.ACT_TALK
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		for tick: int in steps:
			pose.talk_phase = tick / 480.0
			pose.look_at_dir = Vector3(0.0, dy, 1.25)
			pose.update(1.0 / 60.0)
		var cloth := HumanMesh.PART_TRUNK if p.top == BodyParams.Top.TEE else HumanMesh.PART_COLLAR
		if pack:
			cloth = HumanMesh.PART_BAG
		_check_tail_clearance(pose, HumanMesh.build(p), cloth, who, steps)


# Long loose hair can clear the collar yet disappear through the shirt
# on a broad or stooped back. Exercise both the turn and the gait.
func test_ponytail_clears_shirt_in_motion() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for who: int in [0, 1, 4]:
		var p := BodyParams.from_identity(Cast.AGE_CAST[who])
		p.top = BodyParams.Top.SHIRT
		p.hair_style = BodyParams.HAIR_PONYTAIL
		p.bag = BodyParams.Bag.NONE
		p.seed = 0
		var mesh := HumanMesh.build(p)
		for walking: bool in [false, true]:
			var pose := HumanPose.new(p)
			pose.activity = HumanPose.ACT_WALK if walking else HumanPose.ACT_TALK
			pose.outdoors = true
			pose.snap(Vector3.ZERO, 0.0)
			var steps := 65 if walking else 125
			for tick: int in steps:
				if walking:
					pose.pos.z += 1.28 / 60.0
				else:
					pose.look_at_dir = Vector3(-0.7, -0.4, 1.25)
					pose.talk_phase = tick / 480.0
				pose.update(1.0 / 60.0)
			_check_tail_clearance(pose, mesh, HumanMesh.PART_TRUNK, who, steps)
			_check_tail_clearance(pose, mesh, HumanMesh.PART_COLLAR, who, steps)


# With the tip at the same bearing, a rigid sweep around the tie
# should leave the middle closer to the neck than the skinned bend.
func test_ponytail_bends_over_the_turning_shoulder() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	const TAIL := HumanSkeleton.TAIL
	var p := BodyParams.from_identity(Cast.RESIDENTS[1])
	p.bag = BodyParams.Bag.NONE
	var mesh := HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var middle := -1
	var tip := -1
	for i: int in points.size():
		if tags[4 * i] != HumanMesh.PART_PONYTAIL:
			continue
		var u := tags[4 * i + 1]
		if u > 0.5 and u < 0.6 and (middle < 0 or points[i].z < points[middle].z):
			middle = i
		if u == 1.0 and (tip < 0 or points[i].y < points[tip].y):
			tip = i
	if not check(middle >= 0 and tip >= 0, "rear edge and free end of ponytail"):
		return
	var joints := HumanSkeleton.joints(p)
	var body := HumanMesh.to_mesh(mesh)
	var skin := HumanSkeleton.make_skin(joints)
	var rig := HumanRig.new()
	add(rig)
	rig.assign(1, p, body, skin, joints)
	var rest := rig.get_bone_rest(TAIL).origin
	var end := points[tip] - joints[TAIL]
	for side: float in [-1.0, 1.0]:
		var pose := HumanPose.new(p)
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		pose._look_timer = 3.0
		pose.look_at_dir = Vector3(side * sin(1.1), 0.0, cos(1.1))
		var previous := 0.0
		var step := 0.0
		for tick: int in range(1, 79):
			if tick == 61:
				pose.look_at_dir = Vector3.ZERO
			pose.update(1.0 / 60.0)
			rig.apply_pose(pose)
			var g: Array[Transform3D] = []
			for bone: int in joints.size():
				g.append(rig.get_bone_global_pose(bone))
			var head := g[HumanSkeleton.HEAD]
			var actual := _skin_point(mesh, middle, joints, g)
			var direction := head.inverse() * _skin_point(mesh, tip, joints, g) - rest
			# Match the observed tip angle, keeping head and neck skin weights.
			var turn := Quaternion(end.normalized(), direction.normalized())
			g[TAIL] = head * Transform3D(Basis(turn), rest)
			var rigid := _skin_point(mesh, middle, joints, g)
			var bend := (rigid - actual).dot(head.basis.z)
			step = maxf(step, absf(bend - previous))
			previous = bend
			if tick == 60:
				check(bend > 0.004 and bend < 0.016, "middle curves out over the shoulder, bend %f m" % bend)
				var sweep := end.z - direction.z
				check(sweep > 0.024 and sweep < 0.052, "retain the tip clearance, sweep %f m" % sweep)
				if side > 0.0:
					pose.update_crowd(1.0 / 60.0)
					check(pose.off[TAIL].is_equal_approx(rest), "demotion clears the bend")
					rig.assign(2, p, body, skin, joints)
					check(rig.get_bone_pose_position(TAIL).is_equal_approx(rest), "no bend on the next resident")
					break
			if tick == 78:
				check(absf(bend) < 0.002 and rig.get_bone_pose_position(TAIL).is_equal_approx(rest), "bend released as the gaze returns")
		check(step < 0.0045, "under a pixel of bend per frame at five metres, step %f m" % step)


# Once the shoulder has lifted the ends clear, looking down should
# not swing the free length still farther away from the back.
func test_ponytail_hangs_below_the_tie_during_a_downward_turn() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	var p := BodyParams.from_identity(Cast.RESIDENTS[1])
	var mesh := HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var tip := -1
	for i: int in points.size():
		if tags[4 * i] == HumanMesh.PART_PONYTAIL and (tip < 0 or points[i].y < points[tip].y):
			tip = i
	if not check(tip >= 0, "free end of tied hair"):
		return
	for side: float in [-1.0, 1.0]:
		var level := 0.0
		for dy: float in [0.0, -0.35]:
			var pose := HumanPose.new(p)
			pose.outdoors = true
			pose.snap(Vector3.ZERO, 0.0)
			pose._look_timer = 3.0
			for tick: int in range(1, 61):
				pose.look_at_dir = Vector3(side * 1.22, dy, 0.43 + 1.35 * maxf(0.0, 0.78 - tick / 60.0))
				pose.update(1.0 / 60.0)
			var g := pose.fk()
			# The tie stays with the skull even as the tail bone translates.
			var tie := g[HumanSkeleton.HEAD] * (pose.joints[HumanSkeleton.TAIL] - pose.joints[HumanSkeleton.HEAD])
			var fall := _skin_point(mesh, tip, pose.joints, g) - tie
			var sweep := Vector2(fall.x, fall.z).length()
			if dy == 0.0:
				level = sweep
			else:
				check(absf(sweep - level) < 0.008, "nod changes horizontal sweep by %f m" % (sweep - level))
				_check_tail_clearance(pose, mesh, HumanMesh.PART_TRUNK, 1, 60)
				_check_tail_clearance(pose, mesh, HumanMesh.PART_COLLAR, 1, 60)


func test_ponytail_clears_shoulder_during_a_wide_turn() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for packed: bool in [false, true]:
		var p := BodyParams.from_identity(Cast.AGE_CAST[4])
		p.hair_style = BodyParams.HAIR_PONYTAIL
		p.top = BodyParams.Top.SHIRT
		p.bag = BodyParams.Bag.PACK if packed else BodyParams.Bag.NONE
		p.seed = 0
		var mesh := HumanMesh.build(p)
		for side: float in [-1.0, 1.0]:
			var pose := HumanPose.new(p)
			pose.outdoors = true
			pose.snap(Vector3.ZERO, 0.0)
			pose.look_at_dir = Vector3(side * 1.25 * sin(1.1), 0.528 if packed else -0.528, 1.25 * cos(1.1))
			for tick: int in range(1, 70):
				if tick == 61:
					pose.look_at_dir = Vector3.ZERO
				pose.update(1.0 / 60.0)
				if tick == 36 or tick == 60 or tick == 63 or tick >= 66:
					_check_tail_clearance(pose, mesh, HumanMesh.PART_BAG if packed else HumanMesh.PART_TRUNK, 4, tick)


func _check_tail_clearance(pose: HumanPose, mesh: Array, cloth: float, who: int, steps: int) -> void:
	var g := pose.fk()
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var tail := PackedVector3Array()
	for i: int in mesh[Mesh.ARRAY_VERTEX].size():
		if tags[4 * i] == HumanMesh.PART_PONYTAIL:
			tail.append(_skin_point(mesh, i, pose.joints, g))
	var faces := 0
	if not check(not tail.is_empty(), "skinned ponytail"):
		return
	var bounds := AABB(tail[0], Vector3.ZERO)
	for point: Vector3 in tail:
		bounds = bounds.expand(point)
	for j: int in range(0, indices.size(), 3):
		if tags[4 * indices[j]] != cloth:
			continue
		faces += 1
		var a := _skin_point(mesh, indices[j], pose.joints, g)
		var b := _skin_point(mesh, indices[j + 1], pose.joints, g)
		var c := _skin_point(mesh, indices[j + 2], pose.joints, g)
		if maxf(a.y, maxf(b.y, c.y)) < bounds.position.y or minf(a.z, minf(b.z, c.z)) > bounds.end.z:
			continue
		for point: Vector3 in tail:
			if Geometry3D.segment_intersects_triangle(point + Vector3.FORWARD, point, a, b, c) != null:
				check(false, "cloth covers hair on cast %d at tick %d" % [who, steps])
				return
	check(faces > 0, "skinned clothing")


func test_ponytail_settles_only_when_free_to_move() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	for top: int in [BodyParams.Top.SHIRT, BodyParams.Top.HOODIE]:
		for bag: int in [BodyParams.Bag.NONE, BodyParams.Bag.PACK]:
			var p := BodyParams.from_identity(Cast.RESIDENTS[1])
			p.top = top
			p.bag = bag
			var pose := HumanPose.new(p)
			# Isolate walking speed from the oscillation of the tie.
			pose._hair_motion(0.0)
			var free := top == BodyParams.Top.SHIRT and bag == BodyParams.Bag.NONE
			for gait: Vector2 in [Vector2.ZERO, Vector2(1, 0), Vector2.ONE]:
				pose.w_walk = gait.x
				pose.w_run = gait.y
				pose._hair_motion(1.0 / 60.0)
				var shift := (pose.rot[HumanSkeleton.TAIL] * (0.25 * Vector3.DOWN)).z
				if free and gait == Vector2(1, 0):
					check(shift > 0.010 and shift < 0.018, "walk brings the free end nearer the shirt")
				else:
					check_near(shift, 0.0, 0.0001, "respect the hood, pack and running lift")


func test_hair_walk_turn_and_settle() -> void:
	for tied: bool in [true, false]:
		var d := BodyParams.canonical("female")
		d.hair_style = BodyParams.HAIR_PONYTAIL if tied else BodyParams.HAIR_LONG
		d.appearance_seed = 142 if tied else 442
		var p := BodyParams.from_identity(d)
		var mesh := HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var part: float = HumanMesh.PART_PONYTAIL if tied else HumanMesh.PART_HAIR_LONG
		var parent: int = HumanSkeleton.HEAD if tied else HumanSkeleton.CHEST
		var bone: int = HumanSkeleton.TAIL if tied else HumanSkeleton.LOOSE_HAIR
		var tip: int = -1
		var crown: int = -1
		for i: int in points.size():
			if tags[i * 4] != part:
				continue
			if tip < 0 or points[i].y < points[tip].y:
				tip = i
			if crown < 0 or points[i].y > points[crown].y:
				crown = i
		check(tip >= 0 and crown >= 0, "hair has a root and end")
		if tip < 0 or crown < 0:
			continue
		for hz: int in [30, 60, 120]:
			var pose := HumanPose.new(p)
			pose.snap(Vector3.ZERO, 0.0)
			pose.outdoors = true
			var lo: float = INF
			var hi: float = -INF
			var lag: float = 0.0
			var root_error: float = 0.0
			var rest: float = 0.0
			for tick: int in range(-hz, 4 * hz):
				var t: float = float(tick) / hz
				var speed: float = 1.35 * (1.0 - smoothstep(1.0, 1.4, t))
				pose.activity = HumanPose.ACT_WALK if speed > 0.0 else HumanPose.ACT_IDLE
				pose.pos.z += speed / hz
				pose.look_at_dir = Vector3(1.4 if t >= 1.8 and t < 2.5 else 0.0, 0, 1)
				pose.update(1.0 / hz)
				if tick < 0:
					continue
				var g := pose.fk()
				var root: Vector3 = g[HumanSkeleton.HEAD] * (points[crown] - pose.joints[HumanSkeleton.HEAD])
				root_error = maxf(root_error, root.distance_to(_skin_point(mesh, crown, pose.joints, g)))
				var offset: Vector3 = g[parent].affine_inverse() * _skin_point(mesh, tip, pose.joints, g) - (points[tip] - pose.joints[parent])
				if t < 1.0:
					lo = minf(lo, offset.x)
					hi = maxf(hi, offset.x)
				if t >= 1.8 and t < 2.0:
					lag = maxf(lag, pose.rot[bone].z)
				if t > 3.75:
					rest = maxf(rest, offset.length())
			print("    hair %d at %d Hz span %.2f mm, rest %.2f mm" % [bone, hz, 1000 * (hi - lo), 1000 * rest])
			check(root_error < 0.0001, "hair stays attached to the head")
			check(hi - lo > 0.003 and hi - lo < 0.07, "walking moves the ends without a large swing")
			check(lag > 0.001, "ends initially lag behind a head turn")
			check(rest < 0.004, "hair settles after the turn")
			check_eq(pose.stat_nonfinite_resets, 0, "motion remained finite")
			pose.look_at_dir = Vector3.LEFT
			pose.update(0.1)
			pose.update_crowd(0.1)
			check(pose.rot[bone] == Quaternion.IDENTITY, "crowd handoff clears residual swing")
			pose.snap(Vector3.RIGHT * 200.0, PI)
			pose.update(0.016)
			check(pose.rot[bone] == Quaternion.IDENTITY, "teleport does not whip the ends")


func test_pack_pocket_depth_during_walk() -> void:
	var d := BodyParams.canonical("female")
	d.appearance_seed = 442
	var p := BodyParams.from_identity(d)
	var mesh := HumanMesh.build(p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
	var shell := PackedInt32Array()
	var pocket := PackedInt32Array()
	for i: int in uv.size():
		if tags[4 * i] != HumanMesh.PART_BAG:
			continue
		if uv[i].x == 1.0:
			shell.append(i)
		elif uv[i].x == 4.0:
			pocket.append(i)
	check(not shell.is_empty() and not pocket.is_empty(), "near pack has a raised outer pocket")
	if shell.is_empty() or pocket.is_empty():
		return
	check(uv.size() < 9000, "pack fits near mesh budget")
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.outdoors = true
	pose.activity = HumanPose.ACT_WALK
	var low: float = INF
	var high: float = -INF
	for tick: int in 150:
		pose.pos.z += 1.35 / 60.0
		pose.update(1.0 / 60.0)
		if tick < 60 or tick % 5 != 0:
			continue
		var g := pose.fk()
		var spine := g[HumanSkeleton.SPINE].affine_inverse()
		var rear: float = INF
		var face: float = INF
		var inset: float = -INF
		for i: int in shell:
			rear = minf(rear, (spine * _skin_point(mesh, i, pose.joints, g)).z)
		for i: int in pocket:
			var z: float = (spine * _skin_point(mesh, i, pose.joints, g)).z
			face = minf(face, z)
			inset = maxf(inset, z)
		low = minf(low, rear - face)
		high = maxf(high, rear - face)
		check(inset > rear, "pocket overlaps shell in depth")
	print("    pocket extends %.1f to %.1f mm" % [low * 1000, high * 1000])
	check(low > 0.012 and high < 0.060, "usable pocket depth over a stride")
	var crowd := HumanMesh.build(p, true)
	for tex: Vector2 in crowd[Mesh.ARRAY_TEX_UV]:
		if tex.x == 4.0:
			check(false, "pocket geometry stays near-only")
			break


func test_seated_hands() -> void:
	for kind: String in ["male", "female", "child", "elder"]:
		var d := BodyParams.canonical(kind)
		if kind == "male":
			d.appearance_seed = 87
		var p := BodyParams.from_identity(d)
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_SIT
		pose.pos.y = 0.44
		pose.outdoors = true
		for tick: int in 120:
			pose.update(1.0 / 60.0)
		var g := pose.fk()
		var mesh := HumanMesh.build(p)
		var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var idx: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
		var skin := PackedVector3Array()
		skin.resize(v.size())
		for i: int in v.size():
			if tags[4 * i] in [HumanMesh.PART_HAND, HumanMesh.PART_LEG]:
				skin[i] = _skin_point(mesh, i, pose.joints, g)
		for sg: float in [-1.0, 1.0]:
			var samples := PackedInt32Array()
			for i: int in v.size():
				if tags[4 * i] == HumanMesh.PART_HAND and v[i].x * sg > 0 and (tags[4 * i + 1] < 0.5 or tags[4 * i + 1] == 1.0):
					samples.append(i)
			var palm := INF
			var tip := INF
			for i: int in range(0, idx.size(), 3):
				var a: int = idx[i]
				if tags[4 * a] != HumanMesh.PART_LEG or v[a].x * sg < 0 or tags[4 * a + 1] > 0.6:
					continue
				for j: int in samples:
					var hit: Variant = Geometry3D.ray_intersects_triangle(skin[j] + Vector3.UP * 0.3, Vector3.DOWN, skin[a], skin[idx[i + 1]], skin[idx[i + 2]])
					if hit is Vector3:
						if tags[4 * j + 1] == 1.0:
							tip = minf(tip, skin[j].y - hit.y)
						else:
							palm = minf(palm, skin[j].y - hit.y)
			print("    ", kind, " lap palm / tip %.2f / %.2f mm" % [1000.0 * palm, 1000.0 * tip])
			check(absf(palm) < 0.01 and absf(tip) < 0.015, "hand rests on thigh")


func test_seated_elbow_width() -> void:
	# Opposite vertices on each blended elbow ring expose twist collapse
	# even when the hand and elbow centers are exactly on target.
	const HALF: int = HumanMesh.ARM_SIDES >> 1
	for kind: String in ["male", "female", "child", "elder"]:
		var d := BodyParams.canonical(kind)
		if kind == "male":
			d.appearance_seed = 87
		var p := BodyParams.from_identity(d)
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_SIT
		pose.pos.y = 0.44
		var mesh := HumanMesh.build(p)
		var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var pairs := PackedInt32Array()
		for i: int in v.size():
			if tags[i * 4] == HumanMesh.PART_ARM and tags[i * 4 + 1] > 0.44 and tags[i * 4 + 1] < 0.62 and tags[i * 4 + 2] == 0.75:
				for k: int in HALF:
					pairs.append(i + k)
		check(pairs.size() >= 2 * HALF, "sample both elbows")
		var minimum := 1.0
		for tick: int in 120:
			pose.update(1.0 / 60.0)
			if tick % 4 != 3:
				continue
			var g := pose.fk()
			for i: int in pairs:
				var a := _skin_point(mesh, i, pose.joints, g)
				var b := _skin_point(mesh, i + HALF, pose.joints, g)
				minimum = minf(minimum, a.distance_to(b) / v[i].distance_to(v[i + HALF]))
		print("    ", kind, " min elbow diameter ratio ", minimum)
		check(minimum > 0.75, "preserve elbow width through seated reach")


# Replay a promotion followed by opposite points in the same stride.
func test_satchel_swing_clears_sleeve_and_thigh() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	const SPEED := 1.42518746852875
	const DT := 1.0 / 60.0
	const BAG := HumanSkeleton.WEBBING
	var p := BodyParams.from_identity(Cast.RESIDENTS[0])
	check_eq(p.bag, BodyParams.Bag.SATCHEL, "cross-body bag")
	var pose := HumanPose.new(p)
	pose.activity = HumanPose.ACT_WALK
	pose.outdoors = true
	pose.reported_speed = SPEED
	pose.snap(Vector3.ZERO, 0.0)
	for tick: int in 150:
		pose.pos.z += SPEED * DT
		pose.update_crowd(DT)
	pose.phase = 0.125
	var mesh := HumanMesh.build(p)
	var rig := HumanRig.new()
	rig.assign(1, p, HumanMesh.to_mesh(mesh), HumanSkeleton.make_skin(pose.joints), pose.joints)
	var low := INF
	var high := 0.0
	for tick: int in range(1, 94):
		pose.pos.z += SPEED * DT
		pose.update(DT)
		rig.apply_pose(pose)
		var arm := pose.rot[HumanSkeleton.L_LOWER_ARM]
		var neutral := Quaternion(Vector3.RIGHT, -pose._s[HumanPose.S.ELB_L]) * Quaternion(Vector3.UP, -0.4)
		var wrist := pose.off[HumanSkeleton.L_HAND]
		check((arm * wrist).distance_to(neutral * wrist) < 0.00001, "forearm twist keeps wrist on its arc")
		var twist := arm.angle_to(neutral)
		low = minf(low, twist)
		high = maxf(high, twist)
		if tick in [1, 14, 74, 93]:
			_check_walking_bag(mesh, pose, tick)
			check(rig.get_bone_pose_rotation(BAG).is_equal_approx(pose.rot[BAG]), "rendered bag follows thigh")
			check(rig.get_bone_pose_position(BAG).is_equal_approx(pose.off[BAG]), "rendered strap anchor")
		if tick == 74:
			check(pose.rot[BAG].is_equal_approx(Quaternion.IDENTITY), "bag hangs as leg trails")
	print("    satchel free forearm twist %.1f to %.1f degrees" % [rad_to_deg(low), rad_to_deg(high)])
	check(high - low > 0.05 and high < 0.3, "subtle change of palm angle through the stride")
	check(pose.rot[BAG].x < -0.08, "rising thigh pushes lower edge forward")
	pose.snap(Vector3.ZERO, 0.0)
	rig.apply_pose(pose)
	check(rig.get_bone_pose_rotation(BAG) == Quaternion.IDENTITY, "release bag rotation on snap")
	check(rig.get_bone_pose_position(BAG) == Vector3.ZERO, "release strap lift on snap")
	rig.free()


func _check_walking_bag(mesh: Array, pose: HumanPose, tick: int) -> void:
	var g := pose.fk()
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var idx: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var skin := PackedVector3Array()
	skin.resize(tags.size() >> 2)
	var bounds := _skin_satchel(mesh, pose.joints, g, skin)
	var bag := PackedInt32Array()
	for i: int in range(0, idx.size(), 3):
		if tags[4 * idx[i]] == HumanMesh.PART_BAG:
			bag.append(i)
	check(not bag.is_empty(), "sample bag surface")
	for i: int in range(0, idx.size(), 3):
		var part := tags[4 * idx[i]]
		if part != HumanMesh.PART_ARM and part != HumanMesh.PART_LEG:
			continue
		var a := skin[idx[i]]
		var b := skin[idx[i + 1]]
		var c := skin[idx[i + 2]]
		if not bounds.intersects(AABB(a, Vector3.ZERO).expand(b).expand(c)):
			continue
		if _bag_pierces(a, b, c, idx, bag, skin):
			check(false, "satchel cuts limb %d on tick %d" % [part, tick])
			return


static func _skin_satchel(mesh: Array, joints: PackedVector3Array, g: Array[Transform3D], skin: PackedVector3Array) -> AABB:
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var box := AABB()
	var first := true
	for i: int in skin.size():
		var part := tags[4 * i]
		if part in [HumanMesh.PART_ARM, HumanMesh.PART_LEG, HumanMesh.PART_BAG, HumanMesh.PART_HAND]:
			skin[i] = _skin_point(mesh, i, joints, g)
		if part == HumanMesh.PART_BAG:
			box = AABB(skin[i], Vector3.ZERO) if first else box.expand(skin[i])
			first = false
	return box


static func _bag_pierces(a: Vector3, b: Vector3, c: Vector3, idx: PackedInt32Array, bag: PackedInt32Array, skin: PackedVector3Array) -> bool:
	for j: int in bag:
		var u := skin[idx[j]]
		var v := skin[idx[j + 1]]
		var w := skin[idx[j + 2]]
		if (Geometry3D.segment_intersects_triangle(u, v, a, b, c) != null
				or Geometry3D.segment_intersects_triangle(v, w, a, b, c) != null
				or Geometry3D.segment_intersects_triangle(w, u, a, b, c) != null):
			return true
	return false


func test_seated_satchel_clearance() -> void:
	for kind: String in ["male", "female", "elder"]:
		_check_satchel(kind)


func _check_satchel(kind: String) -> void:
	var d := BodyParams.canonical(kind)
	d.appearance_seed = 87
	var p := BodyParams.from_identity(d)
	p.bag = BodyParams.Bag.SATCHEL
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	pose.outdoors = true
	for tick: int in 90:
		pose.update(1.0 / 60.0)
	pose.activity = HumanPose.ACT_SIT
	pose.pos.y = 0.44
	var mesh := HumanMesh.build(p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var idx: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var skin := PackedVector3Array()
	skin.resize(tags.size() >> 2)
	var hand := PackedInt32Array()
	var verts: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	for i: int in verts.size():
		if tags[4 * i] == HumanMesh.PART_HAND and verts[i].x > 0.0:
			hand.append(i)
	var bag := PackedInt32Array()
	var limbs := PackedInt32Array()
	for i: int in range(0, idx.size(), 3):
		var part := tags[4 * idx[i]]
		if part == HumanMesh.PART_BAG:
			bag.append(i)
		elif part == HumanMesh.PART_ARM or part == HumanMesh.PART_LEG or part == HumanMesh.PART_HAND:
			limbs.append(i)
	check(not bag.is_empty() and not limbs.is_empty(), "sample bag and limb surfaces")
	for tick: int in 120:
		pose.update(1.0 / 60.0)
		var g := pose.fk()
		var box := _skin_satchel(mesh, pose.joints, g, skin)
		if tick == 5 or tick == 14:
			var lift := pose.off[HumanSkeleton.WEBBING].y
			print("    ", kind, " tick ", tick, " lift %.2f mm" % (lift * 1000.0))
			check(absf(lift) < 0.001, "wait for hand contact before lifting")
		if tick in [14, 15, 23, 29]:
			var normal := g[HumanSkeleton.WEBBING].basis * Vector3.BACK.rotated(Vector3.UP, 0.59)
			var clearance := INF
			for k: int in hand:
				var start := skin[k] + normal * 0.1
				for j: int in bag:
					var hit: Variant = Geometry3D.ray_intersects_triangle(start, -normal, skin[idx[j]], skin[idx[j + 1]], skin[idx[j + 2]])
					if hit is Vector3:
						clearance = minf(clearance, normal.dot(skin[k] - hit))
			print("    guide %s tick %d gap %.2f mm" % [kind, tick, clearance * 1000.0])
			check(clearance >= 0.0 and clearance < 0.006, "hand steadies satchel front")
		var gap := INF
		var crossings := 0
		for i: int in limbs:
			var part := tags[4 * idx[i]]
			var a := skin[idx[i]]
			var b := skin[idx[i + 1]]
			var c := skin[idx[i + 2]]
			if tick == 119 and part == HumanMesh.PART_LEG:
				for j: int in bag:
					var k := idx[j]
					if tags[k * 4 + 1] == 0.0:
						var hit: Variant = Geometry3D.ray_intersects_triangle(skin[k] + Vector3.UP * 0.2, Vector3.DOWN, a, b, c)
						if hit is Vector3:
							gap = minf(gap, skin[k].y - hit.y)
			if not box.intersects(AABB(a, Vector3.ZERO).expand(b).expand(c)):
				continue
			if _bag_pierces(a, b, c, idx, bag, skin):
				crossings += 1
		if tick == 119:
			print("    satchel ", kind, " gap %.2f mm" % (gap * 1000.0))
			check(gap >= 0.0 and gap < 0.03, "satchel settles close to lap")
		check(crossings == 0, "%s tick %d had %d limb triangles pierced by bag edges" % [kind, tick, crossings])
	pose.activity = HumanPose.ACT_IDLE
	pose.pos.y = 0.0
	for tick: int in 120:
		pose.update(1.0 / 60.0)
	check(pose.off[HumanSkeleton.WEBBING].length() < 0.001, "satchel returns to hip")


func test_satchel_reach_timing() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.bag = BodyParams.Bag.SATCHEL
	for hz: int in [30, 60, 120]:
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.outdoors = true
		pose.activity = HumanPose.ACT_SIT
		pose.pos.y = 0.44
		for tick: int in hz / 2:
			pose.update(1.0 / hz)
		check(absf(pose.w_sit - (1.0 - exp(-3.5 * 0.25))) < 0.0001, "descent uses remaining time at %d Hz" % hz)
		pose.snap(pose.pos, 0.0)
		pose.update(1.0 / hz)
		check(pose.w_sit == 1.0, "already seated residents skip the reach")


func test_shoe_profile_and_crowd_colour() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	for color: Color in [Color(0.16, 0.10, 0.06), Color(0.8, 0.8, 0.78)]:
		p.shoe_color = color
		var leather: bool = color.r < 0.2
		var packed := CrowdRenderer.pack_look(p, 0.5)
		check_eq((packed.z >> 16) & 3, 1 if leather else 2, "keep brown and white shoes distinct at distance")
		var mesh := HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var toe := AABB()
		var count := 0
		var min_angle := INF
		var sole := INF
		for i: int in points.size():
			if tags[4 * i] != HumanMesh.PART_SHOE or points[i].x <= 0.0:
				continue
			count += 1
			min_angle = minf(min_angle, tags[4 * i + 2])
			sole = minf(sole, points[i].y)
			if tags[4 * i + 1] == 1.0:
				toe = AABB(points[i], Vector3.ZERO) if toe == AABB() else toe.expand(points[i])
		check_eq(count, 184, "shoe vertex budget")
		check_near(min_angle, -0.25, 0.001, "shoe wrap stays beneath the sole")
		check_near(sole, 0.0, 0.0001, "planted sole")
		var scale := p.foot_len / 0.26
		check(toe.size.x < 0.031 * scale and toe.size.x > 0.023 * scale, "rounded toe end")
		check_near(toe.size.y / scale, 0.031 if leather else 0.036, 0.001, "lower leather toe box")


func test_trouser_hem_drape() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hem = 1.0
	var narrow_y := 0.0
	for width: float in [0.044, 0.072]:
		p.cuff = width
		var mesh := HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var normals: PackedVector3Array = mesh[Mesh.ARRAY_NORMAL]
		var edge := AABB()
		var front := 0.0
		var rear := 0.0
		for i: int in points.size():
			if tags[4 * i] != HumanMesh.PART_LEG or points[i].x <= 0.0 or tags[4 * i + 1] < 0.998:
				continue
			check(tags[4 * i + 1] < p.hem, "keep the edge in the cloth shader region")
			edge = AABB(points[i], Vector3.ZERO) if edge == AABB() else edge.expand(points[i])
			if is_equal_approx(tags[4 * i + 2], 0.25):
				front = points[i].y
			if is_equal_approx(tags[4 * i + 2], 0.75):
				rear = points[i].y
				check(normals[i].z < -0.9, "rear hem faces out over heel")
		var scale := p.height / 1.75
		check_near(edge.size.x / scale, width * 1.92, 0.005, "retain the cut to the hem")
		if width < 0.05:
			narrow_y = rear
		else:
			check(front - rear > 0.014 * scale, "cloth lifts over the instep")
			check(narrow_y - rear > 0.020 * scale, "wide cut covers more heel")


func test_shoe_release_after_toe_off() -> void:
	var d := BodyParams.canonical("male")
	d.appearance_seed = 16
	var p := BodyParams.from_identity(d)
	var mesh := HumanMesh.build(p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var sole: Array[int] = []
	for i: int in mesh[Mesh.ARRAY_VERTEX].size():
		if tags[i * 4] == HumanMesh.PART_SHOE and mesh[Mesh.ARRAY_VERTEX][i].x > 0.0 and tags[i * 4 + 2] == -0.25:
			sole.append(i)
	check_eq(sole.size(), 13, "sample each ring under the left shoe")
	for hz: int in [30, 60, 120]:
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		pose.speed = 1.25
		var peak := 0.0
		var low := INF
		var drift := 0.0
		for tick: int in 3 * hz:
			pose.pos.z += 1.25 / hz
			pose.update(1.0 / hz)
			var f := pose.feet[0]
			var g := pose.fk()
			var down := -g[HumanSkeleton.L_TOES].basis.z.y
			if f.planted:
				drift = maxf(drift, absf(down))
			elif tick > hz and f.u < 0.45:
				peak = maxf(peak, down)
			for i: int in sole:
				low = minf(low, (pose.root * _skin_point(mesh, i, pose.joints, g)).y)
		print("    %d Hz forefoot down %.1f deg, sole minimum %.2f mm" % [hz, rad_to_deg(asin(peak)), low * 1000])
		check(peak > 0.22 and peak < 0.8, "forefoot follows the heel after release")
		check(drift < 0.001, "planted forefoot stays level")
		check(low > -0.003, "shoe clears the ground")


func test_walking_heel_contact() -> void:
	var d := BodyParams.canonical("male")
	d.appearance_seed = 16
	var p := BodyParams.from_identity(d)
	var mesh := HumanMesh.build(p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var sole: Array[int] = []
	for i: int in mesh[Mesh.ARRAY_VERTEX].size():
		if tags[i * 4] == HumanMesh.PART_SHOE and mesh[Mesh.ARRAY_VERTEX][i].x > 0.0 and tags[i * 4 + 2] == -0.25:
			sole.append(i)
	if sole.size() != 13:
		check(false, "expected 13 sole rings")
		return
	for hz: int in [30, 60, 120]:
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		var samples := 0
		var drift := 0.0
		var height := 0.0
		var last := Vector3.INF
		for tick: int in 4 * hz:
			pose.pos.z += 1.25 / hz
			pose.update(1.0 / hz)
			var f := pose.feet[0]
			if f.planted or f.u < 0.89:
				last = Vector3.INF
				continue
			var g := pose.fk()
			var heel := pose.root * _skin_point(mesh, sole[0], pose.joints, g)
			var ball := pose.root * _skin_point(mesh, sole[9], pose.joints, g)
			height = maxf(height, absf(heel.y))
			if last.is_finite():
				drift = maxf(drift, last.distance_to(heel))
			last = heel
			if ball.y > 0.012 and absf(heel.y) < 0.002:
				samples += 1
		print("    %d Hz heel-first samples %d, height %.3f mm, drift %.3f mm" % [hz, samples, height * 1000, drift * 1000])
		check(samples >= 2, "heel contacts before forefoot")
		check(height < 0.002 and drift < 0.002, "heel holds while shoe rolls down")


func test_turning_heel_contact() -> void:
	var d := BodyParams.canonical("male")
	d.appearance_seed = 16
	var p := BodyParams.from_identity(d)
	var mesh := HumanMesh.build(p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var heels := Vector2i(-1, -1)
	for i: int in mesh[Mesh.ARRAY_VERTEX].size():
		if tags[4 * i] == HumanMesh.PART_SHOE and tags[4 * i + 1] == 0.0 and tags[4 * i + 2] == -0.25:
			heels[0 if mesh[Mesh.ARRAY_VERTEX][i].x > 0.0 else 1] = i
	check(heels.x >= 0 and heels.y >= 0, "both heel centres found")
	for hz: int in [30, 60, 120]:
		var peak := 0.0
		var strikes := 0
		var peak_speed := 0.0
		var peak_turn := 0.0
		for direction: int in [-1, 1]:
			for start: int in 8:
				var pose := HumanPose.new(p)
				pose.snap(Vector3.ZERO, 0.0)
				pose.activity = HumanPose.ACT_WALK
				var prior := [Vector3.INF, Vector3.INF]
				var yaw := Vector2.ZERO
				var contact := [Vector3.INF, Vector3.INF]
				for tick: int in hz * 2:
					var t := float(tick) / hz - 0.65 - start * 0.05
					pose.heading = direction * PI * 0.5 * smoothstep(0.0, 0.25, t)
					pose.pos += Vector3(sin(pose.heading), 0, cos(pose.heading)) * 1.25 / hz
					pose.update(1.0 / hz)
					for k: int in 2:
						var f := pose.feet[k]
						if not f.planted and f.u >= 0.89 and contact[k] == Vector3.INF and t >= -0.05 and t < 0.35:
							contact[k] = pose.root * _skin_point(mesh, heels[k], pose.joints, pose.fk())
							if prior[k].is_finite():
								var delta: Vector3 = contact[k] - prior[k]
								peak_speed = maxf(peak_speed, Vector2(delta.x, delta.z).length() * hz)
								peak_turn = maxf(peak_turn, absf(angle_difference(yaw[k], f.yaw)) * hz)
						if not f.planted and f.u >= 0.75 and f.u < 0.89:
							prior[k] = pose.root * _skin_point(mesh, heels[k], pose.joints, pose.fk())
							yaw[k] = f.yaw
						else:
							prior[k] = Vector3.INF
						if contact[k] != Vector3.INF:
							var heel := pose.root * _skin_point(mesh, heels[k], pose.joints, pose.fk())
							peak = maxf(peak, heel.distance_to(contact[k]))
							if f.planted:
								strikes += 1
								contact[k] = Vector3.INF
		print("    %d Hz %d turning strikes, peak heel travel %.3f mm" % [hz, strikes, peak * 1000])
		print("    final approach %.3f m/s horizontally, %.2f deg/s" % [peak_speed, rad_to_deg(peak_turn)])
		check(peak_speed > 0.0 and peak_speed < 1.25, "heel slows below walking speed by contact")
		check(peak_turn < 2.0, "steering eases before taking weight")
		check(strikes >= 8, "sample heel roll during turns")
		check(peak < 0.002, "heel holds from first contact through flat plant")


func test_turning_leg_reach() -> void:
	# The planted foot can still face down the old street after a 90°
	# turn. Sweep both directions and vary when the corner meets the gait.
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	for hz: int in [30, 60, 120]:
		var dt := 1.0 / hz
		var lowest := INF
		var peak := 0.0
		var clamps := 0
		var unsupported := 0
		for speed: float in [0.95, 1.1, 1.25, 1.4, 1.55]:
			for direction: int in [-1, 1]:
				for start: int in 8:
					var pose := HumanPose.new(p)
					pose.snap(Vector3.ZERO, 0.0)
					pose.activity = HumanPose.ACT_WALK
					for tick: int in 2 * hz:
						var t := tick * dt - 0.65 - start * 0.05
						pose.heading = direction * PI * 0.5 * smoothstep(0.0, 0.25, t)
						pose.pos += Vector3(sin(pose.heading), 0.0, cos(pose.heading)) * speed * dt
						var previous := pose.hips_pos.y
						pose.update(dt)
						if tick > hz / 2:
							lowest = minf(lowest, pose.hips_pos.y)
							peak = maxf(peak, absf(pose.hips_pos.y - previous) * hz)
							if not pose.feet[0].planted and not pose.feet[1].planted:
								unsupported += 1
					clamps += pose.stat_ik_clamped
		print("    %d Hz lowest hip %.3f m, vertical peak %.3f m/s, %d clamps" % [hz, lowest, peak, clamps])
		check_eq(clamps, 0, "both legs reach throughout the corner")
		check_eq(unsupported, 0, "retain walking support")
		check(lowest > 0.65 and peak < 2.25, "prevent a deep lunge and sudden vertical recovery")


func test_unloaded_pack_straps() -> void:
	# Measure the centre of both straps against the actual skinned jacket.
	# The side used for a pinch should also settle when the hand is down.
	for kind: String in ["male", "female", "child"]:
		var d := BodyParams.canonical(kind)
		d.appearance_seed = 11
		var p := BodyParams.from_identity(d)
		p.bag = BodyParams.Bag.PACK
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
		var rings := PackedInt32Array()
		var chest := PackedInt32Array()
		var faces := PackedInt32Array()
		for i: int in vertices.size():
			if tags[4 * i] == HumanMesh.PART_TRUNK and vertices[i].y > p.chest_y - 0.1:
				chest.append(i)
			if tags[4 * i] == HumanMesh.PART_BAG and mesh[Mesh.ARRAY_TEX_UV][i].x == 3.0 and tags[4 * i + 2] == 0.0 and absf(tags[4 * i + 1] - 0.5) < 0.06:
				rings.append(i)
		for j: int in range(0, idx.size(), 3):
			var a := idx[j]
			if tags[4 * a] == HumanMesh.PART_TRUNK and vertices[a].y >= p.chest_y and vertices[a].z > 0.0:
				faces.append(j)
		check_eq(rings.size(), 6, "sample three rings on each strap")
		var shirt := PackedVector3Array()
		shirt.resize(vertices.size())
		var span := Vector2(INF, -INF)
		for tick: int in 54:
			pose.pos.z += 1.25 / 60.0
			pose.update(1.0 / 60.0)
			if tick not in [18, 35, 52]:
				continue
			var g := pose.fk()
			var local := g[HumanSkeleton.CHEST].affine_inverse()
			for i: int in chest:
				shirt[i] = local * _skin_point(mesh, i, pose.joints, g)
			for i: int in rings:
				var center := Vector3.ZERO
				for k: int in 4:
					center += _skin_point(mesh, i + k, pose.joints, g) * 0.25
				center = local * center
				var gap := INF
				for j: int in faces:
					var hit: Variant = Geometry3D.ray_intersects_triangle(
						center + Vector3.BACK * 0.2, Vector3.FORWARD,
						shirt[idx[j]], shirt[idx[j + 1]], shirt[idx[j + 2]])
					if hit is Vector3:
						gap = minf(gap, center.z - hit.z)
				span = Vector2(minf(span.x, gap), maxf(span.y, gap))
		print("    %s strap depth %.2f to %.2f mm" % [kind, span.x * 1000, span.y * 1000])
		check(span.x > 0.0036 and span.y < 0.020, "unloaded strap rests outside and close to jacket")


func test_pack_shoulder_curve() -> void:
	for kind: String in ["male", "female", "child"]:
		var d := BodyParams.canonical(kind)
		d.appearance_seed = 11
		var p := BodyParams.from_identity(d)
		p.bag = BodyParams.Bag.PACK
		var pose := HumanPose.new(p)
		pose.snap(Vector3.ZERO, 0.0)
		pose.activity = HumanPose.ACT_WALK
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var rings := PackedInt32Array()
		for i: int in mesh[Mesh.ARRAY_VERTEX].size():
			if tags[4 * i] == HumanMesh.PART_BAG and mesh[Mesh.ARRAY_TEX_UV][i].x == 3.0 and tags[4 * i + 2] == 0.0 and tags[4 * i + 1] > 0.54:
				rings.append(i)
		check_eq(rings.size(), 14, "seven shoulder sections per side")
		var peak := 0.0
		for tick: int in 53:
			pose.pos.z += 1.25 / 60.0
			pose.update(1.0 / 60.0)
			if tick not in [18, 35, 52]:
				continue
			var g := pose.fk()
			for start: int in [0, 7]:
				var path := PackedVector3Array()
				for j: int in range(start, start + 7):
					var center := Vector3.ZERO
					for k: int in 4:
						center += _skin_point(mesh, rings[j] + k, pose.joints, g) * 0.25
					path.append(center)
				for j: int in range(1, 6):
					var turn := (path[j] - path[j - 1]).angle_to(path[j + 1] - path[j])
					peak = maxf(peak, rad_to_deg(turn))
		print("    %s peak shoulder bend %.2f degrees" % [kind, peak])
		check(peak < 35.0, "spread the shoulder bend across the strap")


func test_face_shading_wrap() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	for crowd: bool in [false, true]:
		var mesh := HumanMesh.build(p, crowd)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
		var tested := 0
		var wraps := 0
		for j: int in range(0, idx.size(), 3):
			var low := INF
			var high := -INF
			for k: int in 3:
				var i := idx[j + k]
				if tags[4 * i] != HumanMesh.PART_HEAD or points[i].y > p.eye_y + p.head_h * 0.22:
					break
				low = minf(low, tags[4 * i + 2])
				high = maxf(high, tags[4 * i + 2])
				if k == 2:
					tested += 1
					if high - low > 0.5:
						wraps += 1
		print("    crowd=%s face wrap triangles %d of %d" % [crowd, wraps, tested])
		check(tested > 10, "sample the skinned face")
		check_eq(wraps, 0, "no side triangle interpolates through the full frontal mask")


func test_short_sideburn() -> void:
	for seed_value: int in [11, 29, 442]:
		var d := BodyParams.canonical("male")
		d.appearance_seed = seed_value
		var p := BodyParams.from_identity(d)
		p.hair_style = BodyParams.HAIR_SHORT
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		# CUSTOM0.y carries the original height. UV.y now also encodes
		# how much skin shows through the sideburn.
		var roots := PackedFloat32Array()
		for i: int in range(0, tags.size(), 4):
			if tags[i] == HumanMesh.PART_HAIR:
				roots.append(tags[i + 1])
				if roots.size() == 44:
					break
		check_eq(roots.size(), 44, "retain the short cut column budget")
		for edge: int in [0, 22]:
			var step := 1 if edge == 0 else -1
			var a := roots[edge + step]
			var b := roots[edge + 2 * step]
			print("    ", seed_value, " ", edge, " ", a, " ", b)
			check(absf(a - b) < 0.04, "two roots share the sideburn tip")
			check(maxf(a, b) < minf(roots[edge], roots[edge + 3 * step]) - 0.04, "short taper clears the ear")


func test_short_hair_crown() -> void:
	# Sample the last ring before the cap. It should follow the sweep
	# across the crown without forming a spike at the central vertex.
	for seed_value: int in [11, 29, 442]:
		var d := BodyParams.canonical("male")
		d.appearance_seed = seed_value
		var p := BodyParams.from_identity(d)
		p.hair_style = BodyParams.HAIR_SHORT
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var ring: Array[float] = []
		var cap := 0.0
		for i: int in points.size():
			if tags[4 * i] == HumanMesh.PART_HAIR:
				if is_equal_approx(tags[4 * i + 1], 0.994):
					ring.append(points[i].y)
				elif tags[4 * i + 1] == 1.0:
					cap = points[i].y
		check_eq(ring.size(), 44, "retain the crown column budget")
		if ring.is_empty():
			return
		var spread: float = (ring.max() - ring.min()) / p.head_h
		var rise: float = (cap - ring.max()) / p.head_h
		print("    seed %d crown range %.2f mm, cap rise %.2f mm" % [seed_value, spread * p.head_h * 1000, rise * p.head_h * 1000])
		check(spread > 0.006 and spread < 0.05, "vary short hair depth at the crown")
		check(absf(rise) < 0.025, "no abrupt step into the cap")


func test_jaw_light_transition() -> void:
	for kind: String in ["male", "female", "child", "elder"]:
		var d := BodyParams.canonical(kind)
		d.appearance_seed = 11
		var p := BodyParams.from_identity(d)
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = mesh[Mesh.ARRAY_NORMAL]
		var peak := 0.0
		var shadow_step := 0.0
		var count := 0
		for i: int in range(52, vertices.size()):
			if tags[4 * i] != HumanMesh.PART_HEAD or tags[4 * i + 2] < 0.06 or tags[4 * i + 2] > 0.25:
				continue
			var h := (vertices[i].y - p.chin_y) / p.head_h
			if h < 0.01 or h > 0.12:
				continue
			peak = maxf(peak, rad_to_deg(normals[i].angle_to(normals[i - 52])))
			shadow_step = maxf(shadow_step, absf(tags[4 * i + 3] - tags[4 * (i - 52) + 3]))
			count += 1
		print("    %s jaw peak %.2f degrees, shadow step %.3f" % [kind, peak, shadow_step])
		check(count > 60, "sample both sides of the chin")
		check(peak < 30.0 and shadow_step < 0.08, "blend the chin shadow across adjacent rings")


func test_open_jacket_drape() -> void:
	# Read the actual opening supplied to the shader on each front panel.
	for style: int in [BodyParams.Top.JACKET, BodyParams.Top.OVERSHIRT]:
		var widths: Array[float] = []
		for seed_value: int in [11, 29, 442]:
			var d := BodyParams.canonical("male")
			d.appearance_seed = seed_value
			var p := BodyParams.from_identity(d)
			p.top = style
			var mesh := HumanMesh.build(p)
			var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
			var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
			var left := Vector3.ZERO
			var right := Vector3.ZERO
			var nearest := Vector3.ONE
			for i: int in uv.size():
				if tags[4 * i] != HumanMesh.PART_TRUNK or uv[i].y < 0.04 or absf(uv[i].x) < 0.03:
					continue
				var h := (tags[4 * i + 1] * p.height - p.shirt_y) / (p.neck_y - p.shirt_y)
				for k: int in 3:
					var distance := absf(h - [0.01, 0.33, 0.84][k])
					if distance <= nearest[k]:
						nearest[k] = distance
						if uv[i].x < 0.0:
							left[k] = 1.0 - tags[4 * i + 3]
						else:
							right[k] = 1.0 - tags[4 * i + 3]
			var gap := left + right
			print("    jacket %d seed %d hem/waist/chest mm " % [style, seed_value], gap * 1000)
			check(gap.y > 0.030 and gap.y < 0.104, "leave a bounded opening at the waist")
			check(gap.x > gap.y + 0.025 and gap.z > gap.y + 0.025, "panels separate toward hem and shoulders")
			widths.append(gap.y)
		check(widths.max() - widths.min() > 0.01, "vary the fit between residents")


func test_jacket_release() -> void:
	var d := BodyParams.canonical("male")
	d.appearance_seed = 11
	var p := BodyParams.from_identity(d)
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.0)
	var rig := HumanRig.new()
	var body := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(pose.joints)
	for hz: int in [30, 60, 120]:
		rig.assign(1, p, body, skin, pose.joints)
		pose.rot[HumanSkeleton.SPINE] = Quaternion.IDENTITY
		pose.rot[HumanSkeleton.L_UPPER_LEG] = Quaternion(Vector3.RIGHT, -1.1)
		pose.rot[HumanSkeleton.R_UPPER_LEG] = Quaternion(Vector3.RIGHT, 0.3)
		rig.apply_pose(pose)
		pose.rot[HumanSkeleton.L_UPPER_LEG] = Quaternion(Vector3.RIGHT, 0.3)
		var previous := 1.0
		for tick: int in range(1, hz + 1):
			pose.t += 1.0 / hz
			rig.apply_pose(pose)
			var value: Variant = rig.mesh_instance.get_instance_shader_parameter(&"hem_hold")
			var hold: Vector2 = value if value is Vector2 else Vector2.ZERO
			check(hold.x <= previous and hold.y == 0.0, "only the released panel settles")
			if tick * 10 == hz:
				print("    %d Hz jacket hold at 100 ms %.3f" % [hz, hold.x])
				check(hold.x > 0.40 and hold.x < 0.55, "cloth follows through after hip release")
			previous = hold.x
		check(previous == 0.0, "hem settles to rest")
	# Release the other side, then immediately recycle this still-moving rig.
	pose.rot[HumanSkeleton.R_UPPER_LEG] = Quaternion(Vector3.RIGHT, -1.1)
	pose.t += 1.0 / 60
	rig.apply_pose(pose)
	pose.rot[HumanSkeleton.R_UPPER_LEG] = Quaternion(Vector3.RIGHT, 0.3)
	pose.t += 1.0 / 60
	rig.apply_pose(pose)
	check(rig._hem_hold.y > 0.8 and rig._hem_hold.x == 0.0, "right panel releases independently")
	rig.assign(2, p, body, skin, pose.joints)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"hem_hold"), Vector2.ZERO, "pooled rig clears both panels")
	rig.free()


func test_vest_sleeve_contact() -> void:
	for side: float in [-1.0, 1.0]:
		for mode: int in 3:
			var m := HumanMesh.new()
			m.p = BodyParams.from_identity(BodyParams.canonical("male"))
			m.p.top = BodyParams.Top.KNIT if mode == 1 else BodyParams.Top.VEST
			m.p.sleeve = 1.0
			m.j = HumanSkeleton.joints(m.p)
			m.crowd = mode == 2
			m.detail = HumanMesh.DETAIL_CROWD if m.crowd else HumanMesh.DETAIL_NEAR
			var n := 6 if m.crowd else HumanMesh.ARM_SIDES
			m._arm(side, n)
			check_eq(m._v.size(), 50 if m.crowd else 19 * n + 1, "same sleeve and cap budget")
			if mode != 0:
				for i: int in m._v.size():
					check_eq(m._c0[4 * i + 3], 1.0, "plain sleeves and shared rigs have no vest contact")
				continue
			var shoulder := HumanSkeleton.L_SHOULDER if side > 0.0 else HumanSkeleton.R_SHOULDER
			var cap_height := (m._v[-1].y - m.j[shoulder + 1].y) * 1.75 / m.p.height
			check(cap_height > 0.030 and cap_height < 0.040, "cap stays inside the quilted shoulder")
			# At the biceps, front and back still meet the vest
			# while the outer sleeve is already clear of the armhole.
			for col: int in [0, 7]:
				var rim := m._c0[4 * (3 * n + col) + 3]
				var outer := m._c0[4 * (3 * n + col + 3) + 3]
				check(rim > 0.50 and rim < 0.80 and outer > 0.95, "round opening with a lit sleeve face")
				check(m._c0[4 * (col + 3) + 3] < 0.80, "top of cap stays under the edge")
			for i: int in range(8 * n, 19 * n):
				check_eq(m._c0[4 * i + 3], 1.0, "shadow ends above the elbow")


func test_overshirt_sleeve_grain() -> void:
	var identity := BodyParams.canonical("male")
	identity.appearance_seed = 11
	var p := BodyParams.from_identity(identity)
	check(p.top == BodyParams.Top.OVERSHIRT, "checked shirt fixture")
	var mesh := HumanMesh.build(p)
	var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var joints := HumanSkeleton.joints(p)
	var arm := HumanSkeleton.L_SHOULDER
	var length := joints[arm + 1].distance_to(joints[arm + 2]) + joints[arm + 2].distance_to(joints[arm + 3])
	var samples := 0
	var rim := 0
	var continuous := true
	for i: int in uv.size():
		if tags[i * 4] != HumanMesh.PART_ARM:
			continue
		var along := tags[i * 4 + 1]
		if along == 1.0:
			var wrist_height := (joints[arm + 1].y - length) / p.height
			if absf(uv[i].y - wrist_height) < 0.003:
				rim += 1
		if along <= 0.0 or along >= 0.94:
			continue
		var height := (joints[arm + 1].y - length * along) / p.height
		continuous = continuous and is_equal_approx(uv[i].y, height)
		var next := i + 1 if i + 1 < uv.size() and tags[(i + 1) * 4 + 1] == along else i + 1 - HumanMesh.ARM_SIDES
		continuous = continuous and is_equal_approx(absf(uv[i].x - uv[next].x) * 11.0, 4.0 / HumanMesh.ARM_SIDES)
		samples += 1
	check_eq(rim, 2 * HumanMesh.HAND_SIDES, "print turns inward at both wrists")
	check(samples >= 16 * HumanMesh.ARM_SIDES and continuous, "four even checks around both sleeves and torso pitch along the grain")


func test_cheek_light_transition() -> void:
	for kind: String in ["male", "female", "child", "elder"]:
		var d := BodyParams.canonical(kind)
		d.appearance_seed = 11
		var p := BodyParams.from_identity(d)
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = mesh[Mesh.ARRAY_NORMAL]
		var peak := 0.0
		var count := 0
		for i: int in range(52, vertices.size() - 52):
			if tags[4 * i] != HumanMesh.PART_HEAD or absf(tags[4 * i + 2] - 0.065) > 0.055:
				continue
			var h := (vertices[i].y - p.chin_y) / p.head_h
			if h < 0.17 or h > 0.40:
				continue
			var mid := normals[i - 52].slerp(normals[i + 52], 0.5)
			peak = maxf(peak, rad_to_deg(normals[i].angle_to(mid)))
			count += 1
		print("    %s cheek peak normal deviation %.3f degrees" % [kind, peak])
		check(count > 80 and peak < 1.0, "no isolated lateral cheek ridge")


func test_ear_lobe_attachment() -> void:
	for kind: String in ["male", "female", "child", "elder"]:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p)
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = mesh[Mesh.ARRAY_NORMAL]
		var rims := 0
		for i: int in v.size():
			if tags[4 * i] != HumanMesh.PART_HEAD or tags[4 * i + 2] != 0.75 or tags[4 * i + 3] != 1.0 or absf(v[i].x) <= p.head_w * 0.4:
				continue
			rims += 1
			if rims % 12 != 10:
				continue
			# Project the bottom corner onto the profile plane.
			var a := v[i - 1] - v[i]
			var b := v[i + 1] - v[i]
			var angle := rad_to_deg(absf(Vector2(a.z, a.y).angle_to(Vector2(b.z, b.y))))
			var outward := signf(v[i].x) * n[i - 12].x
			print("    %s lobe angle %.1f, lateral root normal %.2f" % [kind, angle, outward])
			check(angle > 130.0 and angle < 165.0, "rounded lobe without a sharp tip")
			check(outward > 0.45, "lower attachment faces out toward the cheek")
		check_eq(rims, 24, "both rolled rims present")


func test_chin_profile_turn() -> void:
	# Include a low mouth on an older face, where the hollow can pinch.
	for index: int in 5:
		var kind: String = ["male", "female", "child", "elder", "elder"][index]
		var d := BodyParams.canonical(kind)
		d.appearance_seed = 46 if index == 4 else 11
		var p := BodyParams.from_identity(d)
		var mesh := HumanMesh.build(p)
		var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		# Select anatomical rows in rest UVs, then measure the displaced profile.
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var profile := PackedVector3Array()
		for i: int in v.size():
			if tags[i * 4] != HumanMesh.PART_HEAD or tags[i * 4 + 2] != 0.25:
				continue
			var h := uv[i].y + 0.5
			if h > 0.01 and h < 0.14:
				profile.append(v[i])
		check_eq(profile.size(), 6, "chin through the hollow below the lower lip")
		var peak := 0.0
		for i: int in range(1, profile.size() - 1):
			var incoming := profile[i] - profile[i - 1]
			var outgoing := profile[i + 1] - profile[i]
			peak = maxf(peak, rad_to_deg(incoming.angle_to(outgoing)))
		print("    %s peak chin turn %.2f degrees" % [kind, peak])
		check(peak < 35.0, "spread the curve across the chin rings")


func test_lower_lip_roundness() -> void:
	# Seed 1 has a shallow lower lip. Include it to catch a seam that
	# projects past the lip even when the curvature looks smooth.
	# Seed 26 places the seam low, compressing the chin below it.
	const SEEDS := [11, 1, 26]
	for index: int in 4 * SEEDS.size():
		var kind: String = ["male", "female", "child", "elder"][index % 4]
		var d := BodyParams.canonical(kind)
		d.appearance_seed = SEEDS[index / 4]
		var p := BodyParams.from_identity(d)
		var mesh := HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		# Select anatomical rows in rest UVs, then measure the displaced profile.
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		var profile := PackedVector3Array()
		for i: int in points.size():
			if tags[i * 4] != HumanMesh.PART_HEAD or tags[i * 4 + 2] != 0.25:
				continue
			var h := uv[i].y + 0.5
			if h > 0.11 and h < 0.22:
				profile.append(points[i])
		check_eq(profile.size(), 6, "upper chin through upper lip")
		if profile.size() != 6:
			continue
		var peak := 0.0
		for i: int in range(1, 5):
			var incoming := profile[i] - profile[i - 1]
			var outgoing := profile[i + 1] - profile[i]
			peak = maxf(peak, rad_to_deg(incoming.angle_to(outgoing)))
		print("    %s peak lower lip turn %.2f degrees" % [kind, peak])
		check(peak < 46.0, "rounded lower lip and hollow")
		check(profile[3].z > profile[4].z and profile[5].z > profile[4].z, "contact line recessed between both lips")


func test_speech_projection_tracks_head() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var pose := HumanPose.new(p)
	pose.snap(Vector3.ZERO, 0.9)
	var rig := HumanRig.new()
	add(rig)
	var mesh := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(pose.joints)
	rig.assign(1, p, mesh, skin, pose.joints)
	pose.speech = Vector2(0.5, 0.8)
	for yaw: float in [-0.45, 0.45]:
		pose.rot[HumanSkeleton.HEAD] = Quaternion(Vector3.UP, yaw)
		rig.apply_pose(pose)
		var travel: Vector3 = rig.mesh_instance.get_instance_shader_parameter(&"lip_travel")
		var axis := rig.get_bone_global_pose(HumanSkeleton.HEAD).basis.z
		check(travel.normalized().dot(axis) > 0.999, "held vowel follows the head in rig space")
		check_near(travel.length() / p.head_h, 0.00304 / 0.23, 0.0001, "travel scales with the face")
	pose.speech.y = -0.8
	rig.apply_pose(pose)
	var spread: Vector3 = rig.mesh_instance.get_instance_shader_parameter(&"lip_travel")
	check(spread.z < 0.0 and spread.length() < 0.0015, "spread lips retract slightly")
	pose.rest_face()
	rig.apply_pose(pose)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"lip_travel"), Vector3.ZERO, "release returns to rest")
	pose.speech.y = 0.7
	rig.apply_pose(pose)
	rig.assign(2, p, mesh, skin, pose.joints)
	check_eq(rig.mesh_instance.get_instance_shader_parameter(&"lip_travel"), Vector3.ZERO, "new owner starts neutral")


func test_orbital_rim_relief() -> void:
	# Sample the same meridian through the upper lid and brow on each side.
	for kind: String in ["male", "female", "elder"]:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.build(p)
		var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
		var arc := HumanMesh._theta(21, 52) / TAU
		var rim := Vector2.ZERO
		var lid := Vector2.ZERO
		for i: int in points.size():
			if tags[i * 4] != HumanMesh.PART_HEAD or not is_equal_approx(tags[i * 4 + 2], arc):
				continue
			var side := 0 if points[i].x < 0.0 else 1
			var h := (points[i].y - p.chin_y) / p.head_h
			if absf(h - 0.521) < 0.001:
				lid[side] = points[i].z
			elif absf(h - 0.565) < 0.001:
				rim[side] = points[i].z
		var depth := (rim - lid) * 1000.0
		print("    ", kind, " brow to upper lid depth in mm ", depth)
		# The old 7..13 mm overhang joined brow and lash in side light.
		# The authored contour alone is shallower still (about 1.2 mm
		# at x = 32 mm). Retain some of each resident's original relief.
		check(depth.x > 2.0 and depth.x < 7.0, "defined brow without an excessive overhang")
		check_near(depth.x, depth.y, 0.01, "both orbital rims follow the same profile")


func test_short_hair_temple_recession() -> void:
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(BodyParams.canonical("male"))
	for side: float in [-1.0, 1.0]:
		m.p.age = 22.0
		var temple := m._hairline(BodyParams.HAIR_SHORT, side * 0.6, 0.8, 0.24)
		var centre := m._hairline(BodyParams.HAIR_SHORT, 0, 1, 0.24)
		m.p.age = 65.0
		var rise := m._hairline(BodyParams.HAIR_SHORT, side * 0.6, 0.8, 0.24) - temple
		var forehead := m._hairline(BodyParams.HAIR_SHORT, 0, 1, 0.24) - centre
		check(rise - forehead > 0.05 and rise < 0.13, "temples recede farther than the central forelock")


func test_trouser_knee_shape() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hem = 1.0
	p.cuff = 0.055
	var mesh := HumanMesh.build(p)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	# Compare the mean span of complete rings across the knee and calf.
	var bands: Array[Dictionary] = [{}, {}]
	for i: int in points.size():
		if tags[i * 4] != HumanMesh.PART_LEG or points[i].x <= 0:
			continue
		var along := tags[i * 4 + 1]
		var band := 0 if absf(along - 0.50) < 0.055 else 1
		if band == 1 and absf(along - 0.66) >= 0.055:
			continue
		var bounds: Vector2 = bands[band].get(along, Vector2(INF, -INF))
		bands[band][along] = Vector2(minf(points[i].x, bounds.x), maxf(points[i].x, bounds.y))
	var widths := Vector2.ZERO
	for i: int in 2:
		for bounds: Vector2 in bands[i].values():
			widths[i] += (bounds.y - bounds.x) / bands[i].size()
	print("    knee and calf widths mm ", widths * 1000)
	check(widths.x > 0.095 and widths.y - widths.x > 0.004, "side seam narrows around the knee")


func test_neck_and_jaw_match_individual_vertex_weights() -> void:
	for kind: String in ["child", "elder"]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.j = HumanSkeleton.joints(m.p)
		m._trunk(52)
		var reference := HumanMesh.new()
		reference.p = m.p
		# Walk both sides of the rear seam and the transitions into
		# and out of the moving jaw, including the shifted lip rows.
		for row: int in HumanMesh.HEAD_LEVELS.bsearch(0.27):
			var start := m._jaw_start + row * m._jaw_columns
			for col: int in m._jaw_columns:
				var point := m._v[start + col]
				var depth := sin(HumanMesh._theta(col, m._jaw_columns))
				reference._face_weights(point, HumanMesh.HEAD_LEVELS[row], depth)
				reference._vert(point, Vector2.ZERO, HumanMesh.PART_HEAD, 0.0, 0.0)
		var first := 4 * m._jaw_start
		var end := first + reference._bones.size()
		check(m._bones.slice(first, end) == reference._bones, "same joints on both sides of the jaw")
		check(m._w.slice(first, end) == reference._w, "same jaw and neck blends across each row")


func test_beard_rings_match_individual_face_weights() -> void:
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(BodyParams.canonical("elder"))
	m.j = HumanSkeleton.joints(m.p)
	m._trunk(52)
	var first := m._v.size()
	m._beard(HumanMesh.BEARD_ROWS)
	var reference := HumanMesh.new()
	reference.p = m.p
	for row: int in HumanMesh.BEARD_ROWS:
		var v := lerpf(-0.036, 0.46, float(row) / (HumanMesh.BEARD_ROWS - 1))
		for col: int in HumanMesh.BEARD_COLUMNS:
			var point := m._v[first + row * HumanMesh.BEARD_COLUMNS + col]
			var depth := sin(HumanMesh._theta(col, HumanMesh.BEARD_COLUMNS))
			reference._face_weights(point, v, depth)
			reference._vert(point, Vector2.ZERO, HumanMesh.PART_BEARD, 0.0, 0.0)
	check(m._bones.slice(4 * first) == reference._bones, "same joints through the sideburns")
	check(m._w.slice(4 * first) == reference._w, "same jaw motion and neck blend")


# Reference path for the same loft and shell. Emit one vertex at a
# time, including the usual normalization and crowd segment selection.
class IndividualHead extends HumanMesh:
	func _reserve_head_ring(_n: int) -> void:
		_wreset()
		_wadd(HumanSkeleton.HEAD, 1.0)

	func _head_vert(_index: int, pos: Vector3, uv: Vector2, part: float, coord: float, around: float, ao: float) -> void:
		_vert(pos, uv, part, coord, around, ao)


func test_head_rings_match_individual_vertices() -> void:
	# The near build switches from 52 to 44 columns and back to ordinary
	# vertices for the wisps. The crowd uses 14 columns for both surfaces.
	for crowd: bool in [false, true]:
		var reference := IndividualHead.new()
		reference.p = BodyParams.from_identity(BodyParams.canonical("female"))
		reference.j = HumanSkeleton.joints(reference.p)
		reference.crowd = crowd
		reference.detail = HumanMesh.DETAIL_CROWD if crowd else HumanMesh.DETAIL_NEAR
		var expected := reference._build()
		var actual := HumanMesh.build(reference.p, crowd)
		for slot: int in Mesh.ARRAY_MAX:
			check(var_to_bytes(actual[slot]) == var_to_bytes(expected[slot]), "identical surface array %d, crowd %s" % [slot, crowd])


func test_upper_head_follows_one_bone() -> void:
	for kind: String in ["toddler", "child", "female", "male", "elder"]:
		for crowd: bool in [false, true]:
			var m := HumanMesh.new()
			m.p = BodyParams.from_identity(BodyParams.canonical(kind))
			m.j = HumanSkeleton.joints(m.p)
			m.crowd = crowd
			m.detail = HumanMesh.DETAIL_CROWD if crowd else HumanMesh.DETAIL_NEAR
			m._trunk(14 if crowd else 52)
			var sampled := 0
			for i: int in m._v.size():
				if m._c0[4 * i] != HumanMesh.PART_HEAD or m._uv[i].y < -0.23:
					continue
				sampled += 1
				var base := 4 * i
				if not check(m._bones[base] == HumanSkeleton.HEAD and m._w[base] == 1.0, kind + " rigid skull"):
					break
				if not check(m._w[base + 1] + m._w[base + 2] + m._w[base + 3] == 0.0, kind + " no jaw or neck bleed"):
					break
			check(sampled > 14, kind + " upper head sampled")


func test_strip_matches_individual_triangles() -> void:
	var strip := HumanMesh.new()
	var separate := HumanMesh.new()
	# Three rings share the middle normals. Twist the last ring far
	# enough for the two triangles of a quad to wind independently.
	for m: HumanMesh in [strip, separate]:
		for row: int in 3:
			for col: int in 5:
				var angle := col * TAU / 5.0
				if row == 2:
					angle += 0.4 if col == 1 else 2.1
				var point := Vector3(cos(angle), row * 0.17, sin(angle))
				m._vert(point, Vector2.ZERO, HumanMesh.PART_HEAD, 0.0, 0.0)
	for row: int in 2:
		var opening := 2 if row == 1 else -1
		var lo := Vector3.UP * (row * 0.17)
		var hi := Vector3.UP * ((row + 1) * 0.17)
		strip._strip(5 * row, 5 * row + 5, 5, lo, hi, opening)
		for col: int in 5:
			if col == opening:
				continue
			var a := 5 * row + col
			var b := 5 * row + (col + 1) % 5
			var points := separate._v
			var out := (points[a] + points[b] + points[b + 5] + points[a + 5]) * 0.25 - (lo + hi) * 0.5
			separate._tri(a, b, b + 5, out)
			separate._tri(a, b + 5, a + 5, out)
	check_eq(strip._idx, separate._idx, "wrap around the seam and omit the opening")
	check_eq(strip._normal_sum, separate._normal_sum, "same order and area weighting")


func test_trunk_relief_can_be_shared_before_draping() -> void:
	# The same profile sample serves opposite sides of a ring. Check
	# both angular grids at the hips, chest and neck before fabric folds.
	for kind: String in ["male", "female", "child"]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		var scale := m.p.height / 1.75
		for y: float in [m.p.hip_y, m.p.chest_y, m.p.neck_y]:
			var profile := m._trunk_profile(m._trunk_keys(), y)
			for n: int in [14, 52]:
				for i: int in range(1, n / 2):
					var a := HumanMesh._theta(i, n)
					var b := HumanMesh._theta(n - i, n)
					var x := HumanMesh._se(cos(a), profile[5]) * profile[1]
					var other := HumanMesh._se(cos(b), profile[5]) * profile[1]
					var relief := m._trunk_bumps(x, y, sin(a), scale)
					check_near(relief, m._trunk_bumps(other, y, sin(b), scale), 1e-10, "paired body rays")


func test_trunk_rings_match_individual_skin_weights() -> void:
	for kind: String in ["male", "child"]:
		for crowd: bool in [false, true]:
			var m := HumanMesh.new()
			m.p = BodyParams.from_identity(BodyParams.canonical(kind))
			m.j = HumanSkeleton.joints(m.p)
			m.crowd = crowd
			m.detail = HumanMesh.DETAIL_CROWD if crowd else HumanMesh.DETAIL_NEAR
			m._trunk(14 if crowd else 52)
			# Recompute each vertex from the pelvis through the shoulder
			# transition, including both ends of the shared rings.
			var reference := HumanMesh.new()
			reference.p = m.p
			reference.crowd = crowd
			for point: Vector3 in m._v:
				if point.y > m.p.shoulder_y:
					break
				reference._trunk_weights(point)
				reference._vert(point, Vector2.ZERO, HumanMesh.PART_TRUNK, 0.0, 0.0)
			var count := reference._bones.size()
			check(count > 0 and m._bones.slice(0, count) == reference._bones, "same joints through torso")
			check(m._w.slice(0, count) == reference._w, "same normalized influences")
			if crowd:
				check(m._c1.slice(0, count) == reference._c1, "same crowd segments and weights")


func test_crowd_fingers() -> void:
	for kind: String in CrowdRenderer.KINDS:
		for side: float in [-1.0, 1.0]:
			var m := HumanMesh.new()
			m.p = BodyParams.from_identity(BodyParams.canonical(kind))
			m.j = HumanSkeleton.joints(m.p)
			m.crowd = true
			m.detail = HumanMesh.DETAIL_CROWD
			m._hand(side, 5, -1)
			check(m._idx.size() <= 86 * 3 and m._v.size() <= 48, kind + " original crowd hand budget")
			var edges: Dictionary = {}
			for i: int in range(0, m._idx.size(), 3):
				for k: int in 3:
					edges[Vector2i(m._idx[i + k], m._idx[i + (k + 1) % 3])] = true
			check_eq(edges.size(), m._idx.size(), "no repeated directed edge")
			var open := 0
			for edge: Vector2i in edges:
				if not edges.has(Vector2i(edge.y, edge.x)):
					open += 1
			check_eq(open, 0, "closed palm and webs with consistent winding")
			var hand := HumanSkeleton.L_HAND if side > 0.0 else HumanSkeleton.R_HAND
			var wrist := m.j[hand]
			var down := (wrist - m.j[hand - 1]).normalized()
			var forward := Vector3.BACK.slide(down).normalized()
			var inward := down.cross(forward) * side
			# Sort from the little finger to the thumb in the palm frame.
			var tips: Array[Vector3] = []
			for i: int in m._v.size():
				if m._c0[4 * i + 1] == 1.0:
					var delta := (m._v[i] - wrist) / m.p.hand_len
					tips.append(Vector3(delta.dot(forward), delta.dot(inward), delta.dot(down)))
					check_eq(m._c1[i * 4], HumanSkeleton.SEGMENT_OF_BONE[hand], "same crowd segment")
			check_eq(tips.size(), 5, kind + " five digits")
			if tips.size() != 5:
				continue
			tips.sort()
			check(tips[4].z < 0.60 and tips[4].y > tips[3].y, "opposed thumb")
			check(tips[2].z > tips[1].z and tips[1].z > tips[3].z and tips[3].z > tips[0].z, "staggered reach")
			for i: int in 4:
				check(tips[i].z > 0.75 and tips[i].y > 0.06, "fingers curl into palm")
				check(tips[i + 1].x - tips[i].x > 0.08, "separate fingertips in silhouette")


# Sample the projected shirt and sleeve together. A flat arm cap used
# to push the outline sideways by up to 24 mm in one 4 mm row.
func test_crowd_shoulder_slope() -> void:
	for kind: String in CrowdRenderer.KINDS:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical(kind))
		m.j = HumanSkeleton.joints(m.p)
		m.crowd = true
		m.detail = HumanMesh.DETAIL_CROWD
		m._trunk(14)
		for sg: float in [-1.0, 1.0]:
			var first := m._v.size()
			m._arm(sg, 6)
			check_eq(m._v.size() - first, 50, "reuse the eight sleeve sections and caps")
			for swing: float in [-0.5, 0.0, 0.5]:
				var edge := _shoulder_outline(m, sg, swing)
				var peak := 0.0
				for i: int in range(1, edge.size()):
					peak = maxf(peak, edge[i] - edge[i - 1])
				check(peak < 12.0, "%s sleeve follows the shoulder through arm swing" % kind)
				check(edge[-1] - edge[0] > 45.0, "keep the rounded deltoid outside the shirt")
				if swing == 0.0:
					# From 60 to 144 mm below the shoulder, avoid a
					# vertical side wall in place of the upper arm.
					check(edge[-1] - edge[18] > 5.0, "sleeve widens toward the biceps")


func _shoulder_outline(m: HumanMesh, sg: float, swing: float) -> PackedFloat32Array:
	var bone := HumanSkeleton.L_UPPER_ARM if sg > 0.0 else HumanSkeleton.R_UPPER_ARM
	var segment := HumanSkeleton.SEGMENT_OF_BONE[bone]
	var pivot := m.j[bone]
	var mm := 1750.0 / m.p.height
	var points := PackedVector2Array()
	for i: int in m._v.size():
		var pos := m._v[i]
		var blend := m._c1[4 * i + 2]
		var w := 1.0 - blend if m._c1[4 * i] == segment else 0.0
		if m._c1[4 * i + 1] == segment:
			w += blend
		pos = pos.lerp(pivot + (pos - pivot).rotated(Vector3.RIGHT, -swing), w)
		points.append(Vector2(pos.x * sg, m.p.shoulder_y - pos.y) * mm)
	var outline := PackedFloat32Array()
	outline.resize(40)
	for i: int in m._idx.size():
		var a := points[m._idx[i]]
		var b := points[m._idx[i - 2 if i % 3 == 2 else i + 1]]
		if maxf(a.x, b.x) < 100.0 or a.y == b.y:
			continue
		for k: int in outline.size():
			var t := inverse_lerp(a.y, b.y, k * 4.0 - 12.0)
			if t >= 0.0 and t <= 1.0:
				outline[k] = maxf(outline[k], lerpf(a.x, b.x, t))
	return outline


func test_limb_weights_change_between_rings() -> void:
	for crowd: bool in [false, true]:
		var m := HumanMesh.new()
		m.p = BodyParams.from_identity(BodyParams.canonical("male"))
		m.j = HumanSkeleton.joints(m.p)
		m.crowd = crowd
		m.detail = HumanMesh.DETAIL_CROWD if crowd else HumanMesh.DETAIL_NEAR
		var arm := 6 if crowd else HumanMesh.ARM_SIDES
		var hand := 5 if crowd else HumanMesh.HAND_SIDES
		var leg := 7 if crowd else 16
		var shoe := 6 if crowd else 14
		var wrist := m._arm(1.0, arm)
		var palm := m._v.size()
		m._hand(1.0, hand, wrist)
		var hip := m._v.size()
		m._leg(1.0, leg)
		var heel := m._v.size()
		m._shoe(1.0, shoe)
		# Sample the actual ring vertices. The two caps follow the last shoe ring.
		var toe := m._v.size() - shoe - 2
		for sample: Vector3i in [
			Vector3i(0, arm, HumanSkeleton.L_UPPER_ARM),
			Vector3i(palm, hand, HumanSkeleton.L_HAND),
			Vector3i(hip, leg, HumanSkeleton.L_UPPER_LEG),
			Vector3i(heel, shoe, HumanSkeleton.L_FOOT),
			Vector3i(toe, shoe, HumanSkeleton.L_TOES),
		]:
			var first := 4 * sample.x
			check_eq(m._bones[first], sample.z, "refresh the blend at each joint")
			for i: int in range(1, sample.y):
				var at := first + 4 * i
				check_eq(m._bones.slice(at, at + 4), m._bones.slice(first, first + 4), "same joints across the ring")
				check_eq(m._w.slice(at, at + 4), m._w.slice(first, first + 4), "same weights across the ring")


func test_surface_winding_and_weights() -> void:
	var m := HumanMesh.new()
	m.p = BodyParams.from_identity(BodyParams.canonical("male"))
	m._wadd(HumanSkeleton.HEAD, 0.25)
	m._wadd(HumanSkeleton.NECK, 0.25)
	m._wadd(HumanSkeleton.HEAD, 0.50)
	m._vert(Vector3.ZERO, Vector2.ZERO, HumanMesh.PART_HEAD, 0.0, 0.0)
	m._wreset()
	m._wadd(HumanSkeleton.HEAD, 0.25)
	for pos: Vector3 in [Vector3.RIGHT, Vector3.UP, 2.0 * Vector3.BACK]:
		m._vert(pos, Vector2.ZERO, HumanMesh.PART_HEAD, 0.0, 0.0)
	check_eq(m._w.slice(0, 8), PackedFloat32Array([0.75, 0.25, 0, 0, 1, 0, 0, 0]), "merge, reset and normalize influences")
	# Reverse the first face and keep the second in explicit winding.
	m._tri(0, 1, 2, Vector3.BACK)
	m._tri(0, 1, 3, Vector3.ZERO)
	check_eq(m._idx, PackedInt32Array([0, 2, 1, 0, 1, 3]), "front and explicit winding")
	var normals := m._normals()
	check_vec_near(normals[0], Vector3(0, 2, 1).normalized(), 0.00001, "shared vertex preserves area weighting")
	check_vec_near(normals[2], Vector3.BACK, 0.00001, "normal follows the reversed indices")
	check_vec_near(normals[3], Vector3.UP, 0.00001, "normal follows the explicit indices")


# The satchel strap is a painted stripe. A wrist at chest height can
# still leave every finger several centimetres from the fabric.
func test_satchel_fingers_reach_the_diagonal_strap() -> void:
	const Cast = preload("res://devtools/people_five_metres.gd")
	var wide := BodyParams.canonical("female")
	wide.merge({"appearance_seed": 86, "build": 185, "hair_style": 4, "skin": 120}, true)
	var small := BodyParams.canonical("child")
	small.merge({"appearance_seed": 68, "build": 170, "occupation": 2}, true)
	for who: Dictionary in [Cast.RESIDENTS[3], wide, BodyParams.canonical("male"), small]:
		var p := BodyParams.from_identity(who)
		if p.sex == BodyParams.SEX_MALE and p.age >= 18.0:
			p.seed = 98
		p.bag = BodyParams.Bag.SATCHEL
		var mesh := HumanMesh.build(p)
		var pose := HumanPose.new(p)
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		for tick: int in range(1, 166):
			if tick <= 60:
				pose.look_at_dir = Vector3(-1.22, 0.1, 0.43)
			else:
				pose.look_at_dir = Vector3.ZERO
				pose.activity = HumanPose.ACT_WALK
				pose.pos.z += 1.16 / 60.0
			pose.update(1.0 / 60.0)
			if tick in [60, 120, 135, 150, 165]:
				var gap := _satchel_finger_gaps(mesh, pose)
				var label := "seed %d tick %d" % [p.seed, tick]
				check(gap.x >= 0.0, "%s hand clear of shirt, %.1f mm" % [label, gap.x * 1000.0])
				check(gap.y < 0.012 and gap.z < 0.018,
					"%s two fingers over strap, %.1f / %.1f mm" % [label, gap.y * 1000.0, gap.z * 1000.0])


# Minimum signed hand depth, then the two closest distinct fingers
# projected onto the visible band. Cast from the front in chest space.
static func _satchel_finger_gaps(mesh: Array, pose: HumanPose) -> Vector3:
	var g := pose.fk()
	var chest := g[HumanSkeleton.CHEST].affine_inverse()
	var cloth := HumanRig.look_cloth(pose.p)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
	var v: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var points := PackedVector3Array()
	var stripe := PackedFloat32Array()
	var hand := PackedInt32Array()
	points.resize(v.size())
	stripe.resize(v.size())
	for i: int in v.size():
		if tags[4 * i] == HumanMesh.PART_TRUNK:
			# Match human_common.gdshaderinc. The shader interpolates
			# both UV.x and normalized shirt height across each triangle.
			var h := (tags[4 * i + 1] - cloth.w) / (cloth.z - cloth.w)
			stripe[i] = uv[i].x - (0.163 - 0.29 * h)
		elif tags[4 * i] == HumanMesh.PART_HAND and v[i].x < 0.0:
			hand.append(i)
		else:
			continue
		points[i] = chest * _skin_point(mesh, i, pose.joints, g)
	var hand_box := AABB(chest * g[HumanSkeleton.R_HAND].origin, Vector3.ZERO)
	for i: int in hand:
		hand_box = hand_box.expand(points[i])
	hand_box.position.z -= 1.0
	hand_box.size.z += 2.0
	var clearance := INF
	var fingers := PackedFloat32Array([INF, INF, INF, INF])
	for j: int in range(0, idx.size(), 3):
		var a := idx[j]
		var b := idx[j + 1]
		var c := idx[j + 2]
		if tags[4 * a] != HumanMesh.PART_TRUNK or v[a].y < pose.p.shirt_y or minf(uv[a].y, minf(uv[b].y, uv[c].y)) <= 0.0:
			continue
		var bounds := AABB(points[a], Vector3.ZERO).expand(points[b]).expand(points[c])
		if not bounds.intersects(hand_box):
			continue
		for i: int in hand:
			var q := points[i]
			if q.y < bounds.position.y or q.y > bounds.end.y or q.x < bounds.position.x or q.x > bounds.end.x:
				continue
			var hit: Variant = Geometry3D.ray_intersects_triangle(q + Vector3.BACK, Vector3.FORWARD, points[a], points[b], points[c])
			if not hit is Vector3:
				continue
			var depth: float = q.z - hit.z
			clearance = minf(clearance, depth)
			# Finger UV.y gives the digit index. The thumb uses a separate cap.
			if tags[4 * i + 1] < 0.65 or mesh[Mesh.ARRAY_BONES][4 * i] == HumanSkeleton.R_DIGITS + 4:
				continue
			var bary := Geometry3D.get_triangle_barycentric_coords(hit, points[a], points[b], points[c])
			if absf(bary.dot(Vector3(stripe[a], stripe[b], stripe[c]))) <= 0.014:
				var digit := int(uv[i].y)
				fingers[digit] = minf(fingers[digit], depth)
	fingers.sort()
	return Vector3(clearance, fingers[0], fingers[1])
