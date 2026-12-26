extends TestCase


func test_vehicle_mesh_budget_and_ground_contact() -> void:
	for k: int in range(5, 8):
		var car := ParkedCar.new()
		var mesh: ArrayMesh = car.build(k)
		check_eq(mesh.get_surface_count(), 1, "one opaque surface per kind")
		var arrays: Array = mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var lods: Dictionary = mesh._get_surfaces()[0]
		var full: int = idx.size() / 3
		var far_indices: int = 0
		if lods.has("lods"):
			var levels: Array = lods["lods"]
			far_indices = (levels[1] as PackedByteArray).size() / 2
		print("car %d: %d vertices, %d / %d near / far triangles" % [k, verts.size(), full, far_indices / 3])
		check(full < 2000, "detailed vehicle geometry budget")
		check(far_indices > 0 and far_indices < idx.size() * 0.4, "distant vehicle uses under 40% of close triangles")
		var contacts: Dictionary = {}
		var malformed: int = 0
		var join: int = 0
		var wraps: Dictionary = {}
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		for i: int in verts.size():
			var v: Vector3 = verts[i]
			if not v.is_finite() or not normals[i].is_normalized() or v.y < -0.0001:
				malformed += 1
			if absf(v.x) < 0.001 and absf(colours[i].a - ParkedCar.GLASS.a) < 0.01:
				check_near(uv[i].x, 0.5, 0.001, "continuous windshield without central rubber strip")
				join += 1
			if absf(colours[i].a - ParkedCar.LIGHT.a) < 0.01:
				var setback: float = ParkedCar.LENGTH[k - 5] * 0.5 - absf(v.z)
				# Corner lenses must pass outside the fender at its turn,
				# otherwise only an isolated marker shows on each side.
				if absf(setback - ParkedCar.CORNER) < 0.02 and absf(v.x) > ParkedCar.WIDTH[k - 5] * 0.5 - 0.113:
					wraps[Vector2i(signf(v.x), signf(v.z))] = true
			if absf(v.y) < 0.0001:
				contacts[Vector2i(signi(int(v.x * 10)), signi(int(v.z * 10)))] = true
		check(join >= 8, "joined front and rear glass")
		check_eq(wraps.size(), 4, "lamps follow all four rounded fenders")
		check_eq(malformed, 0, "finite geometry, unit normals and no buried panels")
		check_eq(contacts.size(), 4, "all four tires touch the road")
		var bounds: AABB = mesh.get_aabb()
		check_near(bounds.size.y, ParkedCar.HEIGHT[k - 5], 0.04, "model height")
		check(bounds.size.z <= 4.8 and bounds.size.x <= 2.16, "parking envelope incl mirrors and plates")


func test_curved_roof_and_continuous_lenses() -> void:
	for k: int in range(5, 8):
		var arrays: Array = ParkedCar.new().build(k).surface_get_arrays(0)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var folded: int = 0
		for j: int in range(0, idx.size(), 3):
			var a: int = idx[j]
			var b: int = idx[j + 1]
			var c: int = idx[j + 2]
			var outward: Vector3 = (v[c] - v[a]).cross(v[b] - v[a])
			if outward.dot(n[a] + n[b] + n[c]) <= 0:
				folded += 1
		check_eq(folded, 0, "no collapsed panels or reversed triangles")
		var roof: Dictionary = {}
		var glass: Dictionary = {-1: {}, 1: {}}
		var lens: Dictionary = {}
		var columns: Dictionary = {}
		for i: int in idx:
			var p: Vector3 = v[i]
			if absf(p.x) < 0.001:
				if absf(colours[i].a - ParkedCar.GLASS.a) < 0.01:
					glass[int(signf(p.z))][p.y] = true
				elif colours[i].a < 0.01 and p.y > ParkedCar.HEIGHT[k - 5] - 0.15:
					roof[p.z] = p.y
			if absf(colours[i].a - ParkedCar.LIGHT.a) < 0.01:
				if lens.has(p):
					check_eq(lens[p], uv[i], "no repeated optics at a lamp panel join")
				lens[p] = uv[i]
				var corner := Vector2i(signf(p.x), signf(p.z))
				if not columns.has(corner):
					columns[corner] = {}
				columns[corner][uv[i].x] = true
		check(roof.size() >= 5 and roof.values().max() - roof.values().min() > 0.05, "crowned roof")
		check(glass[-1].size() >= 4 and glass[1].size() >= 4, "bowed front and rear glass")
		check_eq(columns.size(), 4, "four continuous lenses")
		for us: Dictionary in columns.values():
			check(us.size() >= 4 and us.has(0.0) and us.has(1.0), "one UV span across the corner")


func test_mirrors_and_wheel_faces() -> void:
	for k: int in range(5, 8):
		var mesh: ArrayMesh = ParkedCar.new().build(k)
		var arrays: Array = mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var mirrors: Dictionary = {}
		var rims: Dictionary = {}
		var half: float = ParkedCar.WIDTH[k - 5] * 0.5
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			var v: Vector3 = verts[i]
			var s: float = signf(v.x)
			if absf(colours[i].a - ParkedCar.RIM.a) < 0.01:
				var wheel := Vector2i(s, signf(v.z))
				var offset := Vector2(v.y - ParkedCar.RADIUS[k - 5], s * (v.z - wheel.y * ParkedCar.AXLE[k - 5]))
				if offset.length() < 0.001:
					check(uv[i].length() < 0.001, "wheel material centred on axle")
					rims[wheel] = true
				else:
					check(uv[i].distance_to(offset.normalized()) < 0.001, "radial coordinates continuous at the rim")
			if absf(colours[i].a - ParkedCar.GLASS.a) < 0.01 and absf(v.x) > half:
				check(normals[i].z < -0.9 and normals[i].x * s < -0.1, "mirror faces back toward the driver")
				mirrors[s] = true
		check_eq(mirrors.size(), 2, "two mirrors beyond the cabin")
		check_eq(rims.size(), 4, "four close wheel faces")


func test_parked_vehicle_grade_and_paint() -> void:
	var ground := TerrainChunkData.new()
	ground.heights.resize(65 * 65)
	for z: int in 65:
		for x: int in 65:
			ground.heights[65*z+x] = 0.075 * x - 0.10 * z + 11.0
	var pos := Vector3(23.5, 9.0, 41.0)
	var colours: Dictionary = {}
	for i: int in 32:
		var xf: Transform3D = ParkedCar.placement(5 + i % 3, pos, i * 0.28, ground)
		for x: float in [-0.8, 0.8]:
			for z: float in [-1.37, 1.37]:
				var p: Vector3 = xf * Vector3(x, 0, z)
				check_near(p.y, ground.height_at_local(p.x, p.z), 0.0001, "road contact on compound grade")
		var key := Vector2i(-i, 2)
		var paint: Color = ParkedCar.paint(key, pos)
		check_eq(paint, ParkedCar.paint(key, pos + Vector3.UP), "finish survives height changes")
		paint.a = 1.0
		colours[paint] = true
	check(colours.size() >= 8, "visible palette range")


func test_vehicle_collision_and_batch_lifetime() -> void:
	var street := StreetFurniture.new()
	add(street)
	var key := Vector2i(2, -3)
	street.set_chunk(key, PackedInt32Array([2, 6, 6]), PackedVector3Array([Vector3.ZERO, Vector3(12, 4, 32), Vector3(20, 4, 32)]), PackedFloat32Array([0, 1.0, 0]))
	var chunk: StreetFurniture.PChunk = street._chunks[key]
	check_eq(chunk.rids.size(), 4, "two hatchbacks share one batch plus one hydrant batch")
	check_eq(PhysicsServer3D.body_get_shape_count(chunk.body), 5, "one hydrant plus two boxes per car")
	var box: Transform3D = PhysicsServer3D.body_get_shape_transform(chunk.body, 1)
	check_vec_near(box.basis.z, Basis(Vector3.UP, 1.0).z, 0.0001, "collision heading")
	street.set_origin(Vector3(128,0,-192))
	check_vec_near(PhysicsServer3D.body_get_state(chunk.body, PhysicsServer3D.BODY_STATE_TRANSFORM).origin, Vector3.ZERO, 0.0001, "collision rebased with rendering")
	var edited := TerrainChunkData.new()
	edited.heights.resize(65 * 65)
	edited.heights.fill(3.5)
	street.refresh_terrain(key, edited)
	chunk = street._chunks[key]
	var lowered: Transform3D = PhysicsServer3D.body_get_shape_transform(chunk.body, 1)
	check_near(lowered.origin.y, box.origin.y - 0.5, 0.001, "terrain-only edits move collision with tires")
	street.drop_chunk(key)
	check_eq(street.chunk_count(), 0, "unload frees vehicle batch")


## Measure the lowest real tread edge per wheel on the streamed 1 m grid.
## Synthetic slopes alone cannot expose a twisted road or bad origin.
func test_ipc_neighbourhood_contacts() -> void:
	var h := SimWorldHarness.new(self)
	if not await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7"), 300.0):
		return
	if not check(await h.settle(), "parked neighbourhood streamed"):
		await h.stop()
		return
	var street: StreetFurniture = h.world.furniture
	var flat: Array[float] = []
	var fitted: Array[float] = []
	var tyres: Dictionary = {}
	for k: Vector2i in street._chunks:
		var chunk: StreetFurniture.PChunk = street._chunks[k]
		if not chunk.has_cars:
			continue
		var g: TerrainChunkData = h.world.terrain.get_chunk_data(k.x, k.y)
		if not check(g != null and chunk.ground == g, "cars follow current terrain") or g.n != 65:
			continue
		for i: int in chunk.kinds.size():
			var kind: int = chunk.kinds[i]
			if not ParkedCar.is_car(kind):
				continue
			if not tyres.has(kind):
				var geometry: Array = street._mesh(kind).surface_get_arrays(0)
				var bottom: Array[Vector3] = []
				for vi: int in geometry[Mesh.ARRAY_INDEX]:
					var v: Vector3 = geometry[Mesh.ARRAY_VERTEX][vi]
					if v.y < 0.0001 and not bottom.has(v):
						bottom.append(v)
				tyres[kind] = bottom
			var xf: Transform3D = ParkedCar.placement(kind, chunk.pos[i], chunk.yaw[i], g)
			var level := Transform3D(Basis(Vector3.UP, chunk.yaw[i]), chunk.pos[i])
			for side: float in [-1.0, 1.0]:
				for end: float in [-1.0, 1.0]:
					var before: float = INF
					var after: float = INF
					for v: Vector3 in tyres[kind]:
						if v.x * side > 0.0 and v.z * end > 0.0:
							var p: Vector3 = level * v
							before = minf(before, p.y - g.height_at_local(p.x, p.z))
							p = xf * v
							after = minf(after, p.y - g.height_at_local(p.x, p.z))
					flat.append(absf(before))
					fitted.append(absf(after))
	await h.stop()
	if not check(fitted.size() >= 48 and tyres.size() == 3, "all body styles on graded roads"):
		return
	flat.sort()
	fitted.sort()
	var p95: int = ceili(fitted.size() * 0.95) - 1
	var half: int = fitted.size() / 2
	print("    %d tires, mm median %.2f -> %.2f, p95 %.2f -> %.2f, max %.2f -> %.2f" % [
		fitted.size(), 500 * (flat[half-1] + flat[half]), 500 * (fitted[half-1] + fitted[half]),
		1000 * flat[p95], 1000 * fitted[p95], 1000 * flat[-1], 1000 * fitted[-1]])
	check(fitted[p95] < 0.025 and fitted[-1] < 0.04, "tire contact on curved roads")
	check(fitted[p95] < flat[p95] * 0.25, "at least four times less p95 error than level placement")
