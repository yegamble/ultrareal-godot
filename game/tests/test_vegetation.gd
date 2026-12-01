extends TestCase
## Vegetation: section codec, MultiMesh instancing, LODs, trunk collision.


func _inst(n: int) -> Dictionary:
	var sp := PackedInt32Array()
	var st := PackedByteArray()
	var pos := PackedVector3Array()
	var yw := PackedFloat32Array()
	var sc := PackedFloat32Array()
	for i: int in n:
		sp.append([VegetationLibrary.OAK, VegetationLibrary.SPRUCE, VegetationLibrary.HAZEL_BUSH][i % 3])
		st.append(0)
		pos.append(Vector3(4.0 + (i % 8) * 7.0, 0.0, 4.0 + (i / 8) * 7.0))
		yw.append(i * 0.3)
		sc.append(1.0)
	return {"species": sp, "state": st, "positions": pos, "yaw": yw, "scale": sc}


func test_section_codec_round_trip() -> void:
	var inst: Dictionary = _inst(20)
	var bytes: PackedByteArray = VegetationSystem.encode_section(inst)
	check_eq(bytes.size(), 4 + 20 * 24, "protocol size: u32 + 24 bytes per instance")
	var back: Dictionary = VegetationSystem.decode_section(bytes)
	for k: String in ["species", "state", "positions", "yaw", "scale"]:
		check_eq(back[k], inst[k], "field " + k)


func test_species_meshes_have_lods_and_impostors() -> void:
	for s: VegetationSpecies in VegetationLibrary.create_default():
		check(s.lods.size() >= 1, "%s has meshes" % s.name)
		if s.kind != VegetationMeshGen.KIND_GRASS:
			check_eq(s.lods.size(), 2, "%s has 2 geometric LODs" % s.name)
			check(s.impostor != null, "%s has an impostor" % s.name)
			var tri0: int = _tris(s.lods[0])
			var tri1: int = _tris(s.lods[1])
			check(tri1 < tri0, "%s LOD1 lighter than LOD0 (%d < %d)" % [s.name, tri1, tri0])
			check(_tris(s.impostor) <= 8, "%s impostor is a few quads" % s.name)


func _tris(m: ArrayMesh) -> int:
	var t: int = 0
	for i: int in m.get_surface_count():
		t += (m.surface_get_arrays(i)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return t


func test_chunk_instances_and_collision() -> void:
	var vs := VegetationSystem.new()
	add(vs)
	for s: VegetationSpecies in VegetationLibrary.create_default():
		vs.register_species(s)
	vs.density = 1.0
	vs.update_viewer(Vector3(32, 0, 32))
	vs.set_chunk(0, 0, _inst(24))
	vs.set_chunk(5, 5, _inst(24))
	check_eq(vs.instance_count(), 48, "instances registered")
	check_eq(vs.collision_body_count(), 1, "only the near chunk has trunk collision")
	await physics_frames(2)
	# A ray at a tree trunk hits its capsule and resolves to the instance.
	var p: Vector3 = (_inst(24)["positions"] as PackedVector3Array)[0]
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(-5, 1.0, 0), p + Vector3(5, 1.0, 0))
	var hit: Dictionary = vs.get_world_3d().direct_space_state.intersect_ray(q)
	check(not hit.is_empty(), "trunk collider hit")
	if not hit.is_empty():
		var info: Dictionary = vs.lookup_hit(hit["rid"], hit["shape"])
		check_eq(info.get("index", -1), 0, "hit resolves to vegetation index 0")
	vs.destroy_instance(0, 0, 0)
	await physics_frames(2)
	hit = vs.get_world_3d().direct_space_state.intersect_ray(q)
	check(hit.is_empty() or vs.lookup_hit(hit["rid"], hit["shape"]).get("index", -1) != 0, "destroyed tree loses collision")
	vs.drop_chunk(0, 0)
	check_eq(vs.instance_count(), 24, "drop removes instances")


func test_core_species_table_mapping() -> void:
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	var core: Array = [
		{"id": 0, "name": "oak", "kind": "broadleaf", "height_m": 26.0, "trunk_radius_m": 0.7},
		{"id": 2, "name": "birch", "kind": "broadleaf", "height_m": 13.0},
		{"id": 4, "name": "spruce", "kind": "conifer", "height_m": 32.0},
		{"id": 8, "name": "hazel", "kind": "shrub", "height_m": 3.8},
		{"id": 12, "name": "meadow_grass", "kind": "grass"},
		{"id": 13, "name": "fern", "kind": "fern"},
	]
	var mapped: Array[VegetationSpecies] = VegetationLibrary.from_core_species(core, lib)
	check_eq(mapped.size(), core.size(), "every core species mapped")
	var oak: VegetationSpecies = mapped[0]
	check_eq(oak.id, 0, "keeps the core id")
	check_near(oak.size_factor, 2.0, 1e-4, "26 m oak = 2x the 13 m mesh")
	check_eq(mapped[1].lods[0], lib[VegetationLibrary.BIRCH].lods[0], "birch uses the birch generator")
	check_eq(mapped[2].kind, VegetationMeshGen.KIND_CONIFER, "spruce -> conifer generator")
	check_eq(mapped[4].kind, VegetationMeshGen.KIND_GRASS, "grass -> grass clump")
	var vs := VegetationSystem.new()
	add(vs)
	for sp: VegetationSpecies in mapped:
		vs.register_species(sp)
	var inst := {"species": PackedInt32Array([0]), "state": PackedByteArray([0]), "positions": PackedVector3Array([Vector3(10, 0, 10)]), "yaw": PackedFloat32Array([0.0]), "scale": PackedFloat32Array([1.0])}
	vs.update_viewer(Vector3(10, 0, 10))
	vs.set_chunk(0, 0, inst)
	await physics_frames(2)
	var q := PhysicsRayQueryParameters3D.create(Vector3(10.0 - 0.65, 1.0, 5.0), Vector3(10.0 - 0.65, 1.0, 15.0))
	var hit: Dictionary = vs.get_world_3d().direct_space_state.intersect_ray(q)
	check(not hit.is_empty(), "core trunk radius (0.7 m, not the mesh default 0.6 m) sizes the collider")


## The MultiMesh buffers of a chunk are filled on a worker: set_chunk only
## starts the job (the main thread used to group and fill every instance,
## 10-25 ms for a forest chunk, the over-budget chunk applies at Ultra), the
## commit creates the multimeshes with every visible instance, and a rebuild
## keeps the old multimeshes drawn until the new ones are ready.
func test_chunk_build_runs_on_a_worker() -> void:
	var vs := VegetationSystem.new()
	add(vs)
	for s: VegetationSpecies in VegetationLibrary.create_default():
		vs.register_species(s)
	vs.density = 1.0
	vs.update_viewer(Vector3(500, 0, 500))   # far: impostor (or grass) tier only
	var inst: Dictionary = _inst(40)
	vs.set_chunk(0, 0, inst)
	check_eq(vs.pending_builds(), 1, "set_chunk only started a worker build")
	var c: VegetationSystem.ChunkVeg = vs._chunks[Vector2i(0, 0)]
	check(c.rids.is_empty(), "nothing built on the main thread yet")
	var done: bool = await SimHarness.wait_until(self, func() -> bool: return vs.pending_builds() == 0, 10000)
	check(done, "the build finished and was committed")
	check_eq(c.built_instances, 40, "every instance is in the chunk's multimeshes")
	check(not c.rids.is_empty(), "multimeshes created")
	var before: Array[RID] = c.rids.duplicate()
	vs.destroy_instance(0, 0, 0)
	check_eq(c.rids, before, "old multimeshes stay drawn while the rebuild is pending")
	check(vs.pending_builds() == 1, "rebuild requested, not done on the main thread")
	vs.flush()
	check_eq(c.built_instances, 39, "rebuilt without the destroyed instance")
	check(c.rids != before and not c.rids.is_empty(), "replaced by the new multimeshes")
	# Changes while a build runs: the outdated result is dropped, the latest wins.
	vs.destroy_instance(0, 0, 1)
	vs._collect()   # starts the job
	vs.destroy_instance(0, 0, 2)   # outdates it
	vs.flush()
	check_eq(c.built_instances, 37, "latest state built")
