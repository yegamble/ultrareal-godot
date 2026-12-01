extends TestCase
## Terrain mesh/collision builder over the protocol TERRAIN layout.


func test_vertex_and_index_counts() -> void:
	var hf := LocalHeightfield.new(3)
	for lod: int in 4:
		var d: TerrainChunkData = hf.generate(0, 0, lod)
		var n: int = 64 / (1 << lod) + 1
		check_eq(d.n, n, "samples per side lod %d" % lod)
		check_eq(d.heights.size(), n * n, "heights size")
		check_eq(d.normals.size(), n * n * 3, "normals size")
		check_eq(d.splat.size(), n * n * 4, "splat size")
		check_eq(d.aux.size(), n * n, "aux size")
		var r: Dictionary = TerrainMeshBuilder.build_arrays(d)
		var arr: Array = r["arrays"]
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		check_eq(verts.size(), n * n + 4 * n, "vertex count incl. skirts lod %d" % lod)
		check_eq(idx.size(), (n - 1) * (n - 1) * 6 + 4 * (n - 1) * 6, "index count lod %d" % lod)
		check_eq((arr[Mesh.ARRAY_COLOR] as PackedColorArray).size(), verts.size(), "colour per vertex")
		check_eq((arr[Mesh.ARRAY_CUSTOM0] as PackedByteArray).size(), verts.size() * 4, "custom0 rgba8 per vertex")
		var maxi_idx: int = 0
		for i: int in idx:
			maxi_idx = maxi(maxi_idx, i)
		check(maxi_idx < verts.size(), "indices in range")
		# Grid vertices sit exactly on the samples.
		check_near(verts[n * n - 1].x, 64.0, 1e-4, "last sample at x=64")
		check_near(verts[n * n - 1].y, d.heights[n * n - 1], 1e-6, "vertex height = sample height")


func test_top_faces_point_up_and_skirts_outward() -> void:
	var d: TerrainChunkData = LocalHeightfield.new(3).generate(1, 1, 1)
	var arr: Array = TerrainMeshBuilder.build_arrays(d)["arrays"]
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var top_tris: int = (d.n - 1) * (d.n - 1) * 2
	var bad: int = 0
	for t: int in top_tris:
		var a: Vector3 = v[idx[t * 3]]
		var b: Vector3 = v[idx[t * 3 + 1]]
		var c: Vector3 = v[idx[t * 3 + 2]]
		# Godot front faces are clockwise: front normal = (c - a) x (b - a).
		if (c - a).cross(b - a).y <= 0.0:
			bad += 1
	check_eq(bad, 0, "all top triangles face up")
	var centre := Vector3(32, 0, 32)
	var bad_skirt: int = 0
	for t: int in range(top_tris, idx.size() / 3):
		var a: Vector3 = v[idx[t * 3]]
		var b: Vector3 = v[idx[t * 3 + 1]]
		var c: Vector3 = v[idx[t * 3 + 2]]
		var fn: Vector3 = (c - a).cross(b - a)
		var mid: Vector3 = (a + b + c) / 3.0
		if fn.length() > 1e-9 and fn.dot(Vector3(mid.x, 0, mid.z) - centre) <= 0.0:
			bad_skirt += 1
	check_eq(bad_skirt, 0, "skirt faces point outward")


func test_edges_shared_bit_exactly_with_neighbours() -> void:
	var hf := LocalHeightfield.new(11)
	for lod: int in [0, 2]:
		var a: TerrainChunkData = hf.generate(2, 5, lod)
		var east: TerrainChunkData = hf.generate(3, 5, lod)
		var south: TerrainChunkData = hf.generate(2, 6, lod)
		var n: int = a.n
		var mism: int = 0
		for k: int in n:
			if a.heights[k * n + (n - 1)] != east.heights[k * n]:
				mism += 1
			if a.heights[(n - 1) * n + k] != south.heights[k]:
				mism += 1
			if a.normal_at_index(n - 1, k) != east.normal_at_index(0, k):
				mism += 1
		check_eq(mism, 0, "edge heights/normals identical at lod %d" % lod)
		# World positions of the shared mesh edge coincide.
		var va: PackedVector3Array = TerrainMeshBuilder.build_arrays(a)["arrays"][Mesh.ARRAY_VERTEX]
		var ve: PackedVector3Array = TerrainMeshBuilder.build_arrays(east)["arrays"][Mesh.ARRAY_VERTEX]
		var wa: Vector3 = va[3 * n + (n - 1)] + Vector3(2 * 64, 0, 5 * 64)
		var we: Vector3 = ve[3 * n] + Vector3(3 * 64, 0, 5 * 64)
		check_vec_near(wa, we, 0.0, "shared edge vertex world position lod %d" % lod)


func test_section_encode_decode() -> void:
	var d: TerrainChunkData = LocalHeightfield.new(5).generate(-1, 4, 1)
	var bytes: PackedByteArray = d.encode_section()
	var n: int = d.n
	check_eq(bytes.size(), 2 + n * n * (4 + 3 + 4 + 1) + 4, "protocol byte size")
	var back: TerrainChunkData = TerrainChunkData.decode_section(bytes, -1, 4, 1, 0)
	check(back != null, "decodes")
	if back != null:
		check_eq(back.heights, d.heights, "heights")
		check_eq(back.normals, d.normals, "normals")
		check_eq(back.splat, d.splat, "splat")
		check_eq(back.aux, d.aux, "aux")
		check(is_nan(back.water_level) == is_nan(d.water_level), "water level")


func test_collision_height_equals_mesh_height() -> void:
	var r := TerrainRenderer.new()
	add(r)
	var hf := LocalHeightfield.new(21)
	var datas: Array[TerrainChunkData] = [hf.generate(0, 0, 0), hf.generate(1, 0, 0), hf.generate(4, 3, 1)]
	for d: TerrainChunkData in datas:
		r.submit_chunk(d)
	r.flush()
	check_eq(r.loaded_keys().size(), 3, "chunks built")
	await physics_frames(3)
	var space: PhysicsDirectSpaceState3D = r.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var worst: float = 0.0
	var misses: int = 0
	for d: TerrainChunkData in datas:
		check(r.get_body(d.cx, d.cz).is_valid(), "collision body for lod %d" % d.lod)
		var arr: Array = TerrainMeshBuilder.build_arrays(d)["arrays"]
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i: int in 40:
			var lx: float = rng.randf_range(0.3, 63.7)
			var lz: float = rng.randf_range(0.3, 63.7)
			var wx: float = d.cx * 64.0 + lx
			var wz: float = d.cz * 64.0 + lz
			var q := PhysicsRayQueryParameters3D.create(Vector3(wx, 500, wz), Vector3(wx, -500, wz))
			var hit: Dictionary = space.intersect_ray(q)
			if hit.is_empty():
				misses += 1
				continue
			var mesh_h: float = _mesh_height(verts, d.n, d.cell_size(), lx, lz)
			worst = maxf(worst, absf((hit["position"] as Vector3).y - mesh_h))
			check_near(d.height_at_local(lx, lz), mesh_h, 1e-4, "sampler matches mesh triangle")
	check_eq(misses, 0, "every ray hits the collision")
	check(worst < 0.01, "collision height == mesh height (worst error %.5f m)" % worst)


## Height of the rendered triangle under (x, z), from the mesh arrays.
func _mesh_height(v: PackedVector3Array, n: int, c: float, x: float, z: float) -> float:
	var ix: int = int(x / c)
	var iz: int = int(z / c)
	var tx: float = x / c - ix
	var tz: float = z / c - iz
	var p00: Vector3 = v[iz * n + ix]
	var p10: Vector3 = v[iz * n + ix + 1]
	var p01: Vector3 = v[(iz + 1) * n + ix]
	var p11: Vector3 = v[(iz + 1) * n + ix + 1]
	var a: Vector3; var b: Vector3; var cc: Vector3
	if tx + tz <= 1.0:
		a = p00; b = p10; cc = p01
	else:
		a = p10; b = p11; cc = p01
	var nrm: Vector3 = (b - a).cross(cc - a)
	# Plane through a with normal nrm, solve for y at (x, z).
	return a.y - (nrm.x * (x - a.x) + nrm.z * (z - a.z)) / nrm.y


func test_renderer_budget_and_drop() -> void:
	var r := TerrainRenderer.new()
	add(r)
	var hf := LocalHeightfield.new(8)
	for cz: int in 3:
		for cx: int in 3:
			r.submit_chunk(hf.generate(cx, cz, 2))
	check_eq(r.pending_count(), 9, "queued")
	r.flush()
	check_eq(r.loaded_keys().size(), 9, "all built")
	r.drop_chunk(1, 1)
	check(not r.has_chunk(1, 1), "dropped")
	check(is_nan(r.height_at(96.0, 96.0)), "no height after drop")
	check(not is_nan(r.height_at(10.0, 10.0)), "neighbour still there")
