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
	# The oak mesh is generated at the core oak's nominal 22 m (was 13 m): a
	# nominal instance draws its scanned leaves at real size.
	check_near(oak.size_factor, 26.0 / 22.0, 1e-4, "26 m oak = 26/22 of the 22 m mesh")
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


# --- scanned assets, real-scale cards, budgets (veg-realism-1) ------------------------

## Every texture named in atlases.json exists, loads with a full mip chain,
## and is listed in assets/LICENSES.md with a CC0 source; every .dds the
## licence file lists exists.
func test_assets_present_and_licensed() -> void:
	var doc: Dictionary = VegetationAssets.doc()
	check(not doc.is_empty(), "atlases.json loads")
	var lic: String = FileAccess.get_file_as_string("res://assets/LICENSES.md")
	var files: PackedStringArray = []
	for key: String in ["atlases", "bark"]:
		for name: String in doc[key]:
			for t: String in ["albedo", "normal"]:
				files.append(str(doc[key][name][t]))
	check_eq(files.size(), 12, "4 foliage atlases + 2 barks, albedo + normal each")
	for f: String in files:
		var tex: Texture2D = VegetationAssets.texture(f)
		check(tex != null, "%s loads" % f)
		if tex != null:
			var img: Image = tex.get_image()
			check(img.has_mipmaps(), "%s has mipmaps" % f)
			check(img.get_width() >= 512 and img.get_width() <= 1024, "%s is 512-1024 px wide" % f)
		var line: String = ""
		for l: String in lic.split("\n"):
			if l.contains("`" + f + "`"):
				line = l
		check(line != "" and line.contains("CC0") and line.contains("https://"), "%s listed in LICENSES.md with a CC0 source URL" % f)
	for l: String in lic.split("\n"):
		for word: String in l.split("`"):
			if word.ends_with(".dds"):
				check(FileAccess.file_exists("res://assets/vegetation/" + word) or FileAccess.file_exists("res://assets/ground/" + word), "licensed file %s exists" % word)
	var total: int = 0
	for f: String in DirAccess.get_files_at("res://assets/vegetation"):
		total += FileAccess.get_file_as_bytes("res://assets/vegetation/" + f).size()
	check(total < 35 * 1024 * 1024, "vegetation assets under 35 MB (%.1f MB)" % (total / 1048576.0))


## The alpha mips keep their coverage at the scissor threshold (thin needles
## must not vanish with distance): the fraction of texels passing 0.5 at mip
## 4 is within 10 % of mip 1, per atlas (mip 0 skipped to keep the test fast).
func test_alpha_mips_preserve_coverage() -> void:
	for atlas: String in ["spruce_fronds", "pine_tufts", "oak_leaves", "birch_leaves"]:
		var img: Image = VegetationAssets.atlas_albedo(atlas).get_image()
		img.decompress()
		var c1: float = _coverage(img, 1)
		var c4: float = _coverage(img, 4)
		check(c1 > 0.05, "%s has opaque texels" % atlas)
		check(absf(c4 - c1) < c1 * 0.1, "%s coverage mip1 %.3f vs mip4 %.3f" % [atlas, c1, c4])


func _coverage(img: Image, level: int) -> float:
	var off: int = img.get_mipmap_offset(level)
	var size: Vector2i = img.get_size() / (1 << level)
	var data: PackedByteArray = img.get_data()
	var n: int = 0
	for i: int in size.x * size.y:
		if data[off + i * 4 + 3] > 128:
			n += 1
	return float(n) / (size.x * size.y)


## Triangle budgets per LOD (the forest draws ~1,500 LOD0 trees within 60 m
## in dense stands, so LOD0 stays a few thousand triangles and LOD1 under
## ~1,000); the mid-range shadow caster is a small closed hull.
func test_mesh_budgets_per_lod() -> void:
	var budget: Dictionary = {VegetationLibrary.OAK: [4500, 1100], VegetationLibrary.SPRUCE: [5000, 1100], VegetationLibrary.BIRCH: [3600, 950],
		VegetationLibrary.PINE: [3600, 700], VegetationLibrary.HAZEL_BUSH: [800, 300]}
	for s: VegetationSpecies in VegetationLibrary.create_default():
		if not budget.has(s.id):
			continue
		var t0: int = _tris(s.lods[0])
		var t1: int = _tris(s.lods[1])
		check(t0 <= int(budget[s.id][0]), "%s LOD0 %d <= %d triangles" % [s.name, t0, budget[s.id][0]])
		check(t1 <= int(budget[s.id][1]), "%s LOD1 %d <= %d triangles" % [s.name, t1, budget[s.id][1]])
		check(t1 * 3 < t0, "%s LOD1 under a third of LOD0" % s.name)
		check(s.lods[0].get_surface_count() == 1 and s.lods[1].get_surface_count() == 1, "%s bark + foliage in one surface" % s.name)
		check(s.shadow_mesh != null and _tris(s.shadow_mesh) <= 128, "%s shadow proxy is a small hull" % s.name)
		check(s.leaf_material == s.bark_material, "%s one material" % s.name)


## Real scale: twig cards (leaf sprays, sprigs, tufts) are 0.4-1.1 m and
## branch cards at most 2.8 m; the atlas sprites are drawn at 0.8-1.6x their
## scanned size, so a 10 cm oak leaf stays 8-16 cm.
func test_cards_at_real_scale() -> void:
	for atlas: String in ["spruce_fronds", "pine_tufts", "oak_leaves", "birch_leaves"]:
		for sp: Dictionary in VegetationAssets.sprites(atlas):
			var l: float = sp["length_m"]
			if sp["kind"] == "twig":
				check(l > 0.4 and l < 0.95, "%s twig sprite %.2f m" % [atlas, l])
			else:
				check(l > 1.3 and l < 2.1, "%s branch sprite %.2f m" % [atlas, l])
			check((sp["polygon_m"] as PackedVector2Array).size() == 6, "%s card outline is a hexagon" % atlas)
	for form: String in ["oak", "birch", "spruce", "pine", "hazel"]:
		var f: Dictionary = VegetationMeshGen.form(form)
		var sprites: Array[Dictionary] = VegetationAssets.sprites(str(f["atlas"]))
		var g: Dictionary = VegetationMeshGen.build(f, 0, 7)
		check(float(g["card_min"]) >= 0.4, "%s smallest card %.2f m" % [form, g["card_min"]])
		check(float(g["card_max"]) <= 2.8, "%s largest card %.2f m" % [form, g["card_max"]])
		var twig_len: float = 0.0
		var branch_len: float = 0.0
		for sp: Dictionary in sprites:
			if sp["kind"] == "twig":
				twig_len = maxf(twig_len, float(sp["length_m"]))
			else:
				branch_len = maxf(branch_len, float(sp["length_m"]))
		var card_len: Vector2 = f["card_len"]
		check(card_len.y / twig_len <= 1.6 and card_len.x / twig_len >= 0.7, "%s twig cards %.2f-%.2f m vs sprite %.2f m" % [form, card_len.x, card_len.y, twig_len])
		var blen: Vector2 = f["branch_len"]
		check(blen.y / branch_len <= 1.6, "%s branch cards up to %.2f m vs sprite %.2f m" % [form, blen.y, branch_len])


## Bark UVs in metres: U goes around the tube in a whole number of texture
## tiles (count from the circumference), V is metres along the tube.
func test_bark_uv_scale() -> void:
	var acc := MeshAccum.new()
	acc.extra = true
	var r: float = 0.4
	acc.add_bark_tube(PackedVector3Array([Vector3.ZERO, Vector3(0, 3, 0), Vector3(0, 7, 0)]), PackedFloat32Array([r, 0.35, 0.3]), 8, PackedFloat32Array([0, 0.5, 1]), 0.0, 1.0)
	var reps: int = roundi(TAU * r / 1.0)
	var umax: float = 0.0
	var vmax: float = 0.0
	for uv: Vector2 in acc.uvs:
		umax = maxf(umax, uv.x)
		vmax = maxf(vmax, uv.y)
	check_near(umax, float(reps), 1e-4, "U spans %d whole 1 m tiles around a 0.4 m trunk" % reps)
	check_near(vmax, 7.0, 1e-4, "V is metres along the tube")
	check_eq(acc.tangents.size(), acc.verts.size() * 4, "tangents for the bark normal map")
	var f: Dictionary = VegetationMeshGen.form("oak")
	var tile: Vector2 = VegetationAssets.bark_tile_m(str(f["bark"]))
	check(tile.x >= 0.5 and tile.x <= 2.5 and tile.y >= 0.5, "bark tile is real size (%s m)" % tile)


## Same seed, same tree: the skeleton and both LOD meshes are identical
## for a seed and differ for another.
func test_tree_meshes_deterministic() -> void:
	for form: String in ["oak", "spruce", "pine"]:
		var f: Dictionary = VegetationMeshGen.form(form)
		for lod: int in 2:
			var a: MeshAccum = VegetationMeshGen.build(f, lod, 42)["leaves"]
			var b: MeshAccum = VegetationMeshGen.build(f, lod, 42)["leaves"]
			var c: MeshAccum = VegetationMeshGen.build(f, lod, 43)["leaves"]
			check(a.verts == b.verts and a.uvs == b.uvs and a.indices == b.indices, "%s LOD%d identical for one seed" % [form, lod])
			check(a.verts != c.verts, "%s LOD%d differs for another seed" % [form, lod])


## Seasons: broadleaf trees and bushes are deciduous (leaf fall, autumn tint
## and snow come from the shader's globals), conifers are not.
func test_seasons_still_switch() -> void:
	var inc: String = FileAccess.get_file_as_string("res://materials/foliage_inc.gdshaderinc")
	for g: String in ["ur_leaf", "ur_autumn", "ur_snow_cover"]:
		check(inc.contains(g), "foliage shader uses %s" % g)
	for s: VegetationSpecies in VegetationLibrary.create_default():
		if s.kind == VegetationMeshGen.KIND_GRASS:
			continue
		var want: float = 1.0 if s.kind != VegetationMeshGen.KIND_CONIFER else 0.0
		check_eq(float(s.leaf_material.get_shader_parameter("deciduous")), want, "%s deciduous %d" % [s.name, int(want)])
		check_eq(float(s.impostor_material.get_shader_parameter("deciduous")), want, "%s impostor deciduous %d" % [s.name, int(want)])


## Draw structure: core species that share a generated mesh share one
## MultiMesh per cell; drawn LOD0/LOD1 cast no shadows, the LOD1 MultiMesh
## has a second, shadows-only instance for the LOD0 range and the crown hull
## casts for the LOD1 range.
func test_multimeshes_grouped_and_shadow_tiers() -> void:
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	var core: Array = [{"id": 0, "name": "oak", "kind": "broadleaf", "height_m": 22.0}, {"id": 1, "name": "beech", "kind": "broadleaf", "height_m": 28.0},
		{"id": 5, "name": "pine", "kind": "conifer", "height_m": 24.0}]
	var mapped: Array[VegetationSpecies] = VegetationLibrary.from_core_species(core, lib)
	check_eq(mapped[2].lods[0], lib[VegetationLibrary.PINE].lods[0], "pine has its own generator")
	var vs := VegetationSystem.new()
	add(vs)
	for sp: VegetationSpecies in mapped:
		vs.register_species(sp)
	var inst := {"species": PackedInt32Array([0, 1, 0, 1, 5]), "state": PackedByteArray([0, 0, 0, 0, 0]),
		"positions": PackedVector3Array([Vector3(4, 0, 4), Vector3(10, 0, 4), Vector3(4, 0, 10), Vector3(10, 0, 10), Vector3(16, 0, 16)]),
		"yaw": PackedFloat32Array([0, 1, 2, 3, 4]), "scale": PackedFloat32Array([1, 1, 1, 1, 1])}
	vs.update_viewer(Vector3(8, 0, 8))
	vs.set_chunk(0, 0, inst)
	vs.flush()
	var c: VegetationSystem.ChunkVeg = vs._chunks[Vector2i(0, 0)]
	var per_tier: Dictionary = {}
	for i: int in c.tiers.size():
		var t: int = c.tiers[i]
		per_tier[t] = int(per_tier.get(t, 0)) + 1
		if t == VegetationSystem.TIER_LOD0 or t == VegetationSystem.TIER_LOD1:
			check_eq(c.casts[i], RenderingServer.SHADOW_CASTING_SETTING_OFF, "drawn LOD%d casts no shadow" % (t - VegetationSystem.TIER_LOD0))
		elif t == VegetationSystem.TIER_SHADOW_NEAR or t == VegetationSystem.TIER_SHADOW_PROXY:
			check_eq(c.casts[i], RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "shadow tier %d is shadows-only" % t)
	# Oak + beech (one group) and pine, all in cell 0: two groups.
	check_eq(int(per_tier.get(VegetationSystem.TIER_LOD0, 0)), 2, "one LOD0 MultiMesh per group and cell (oak+beech share)")
	check_eq(int(per_tier.get(VegetationSystem.TIER_IMPOSTOR, 0)), 2, "one impostor MultiMesh per group")
	check_eq(int(per_tier.get(VegetationSystem.TIER_SHADOW_NEAR, 0)), 2, "near shadows from LOD1")
	check_eq(int(per_tier.get(VegetationSystem.TIER_SHADOW_PROXY, 0)), 2, "mid shadows from the crown hull")
	check_eq(c.built_instances, 5, "all instances built")
