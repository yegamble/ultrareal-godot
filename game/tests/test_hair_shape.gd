extends TestCase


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


func test_crowd_hair_budget() -> void:
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	var mesh := HumanMesh.build(p, true)
	var tags: PackedFloat32Array = mesh[Mesh.ARRAY_CUSTOM0]
	var count := 0
	for i: int in range(0, tags.size(), 4):
		if tags[i] == HumanMesh.PART_HAIR:
			count += 1
	check_eq(count, 14 * 8 + 1, "no extra scalp vertices on the crowd template")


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
