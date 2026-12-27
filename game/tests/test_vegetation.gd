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


func test_viewer_distance_controls_collision_and_detail_independently() -> void:
	var vs := VegetationSystem.new()
	add(vs)
	vs.collision_radius = 32.0
	vs.near_tier_radius = 96.0
	vs.update_viewer(Vector3(32, 0, 32))
	vs.set_chunk(0, 0, _inst(1))
	var chunk: VegetationSystem.ChunkVeg = vs._chunks[Vector2i.ZERO]
	check(chunk.near and chunk.body.is_valid(), "inside both radii")
	vs.update_viewer(Vector3(96, 0, 32))
	check(chunk.near and not chunk.body.is_valid(), "exact collision boundary keeps near detail")
	vs.update_viewer(Vector3(160, 0, 32))
	check(not chunk.near and not chunk.body.is_valid(), "exact detail boundary")
	vs.update_viewer(Vector3(32, 0, 32))
	check(chunk.near and chunk.body.is_valid(), "return restores both")
	vs.drop_chunk(0, 0)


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
	check_eq(files.size(), 18, "7 foliage atlases + 2 barks, albedo + normal each")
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


const ATLASES: Array = ["spruce_fronds", "pine_tufts", "oak_leaves", "birch_leaves", "beech_leaves", "palm_fronds", "leaf_clusters"]


## The alpha mips keep their coverage at the scissor threshold (thin needles
## must not vanish with distance): the fraction of texels passing 0.5 at mip
## 4 is within 10 % of mip 1, per atlas (mip 0 skipped to keep the test fast).
func test_alpha_mips_preserve_coverage() -> void:
	for atlas: String in ATLASES:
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


## Triangle budgets per LOD, every variant (the forest draws ~1,500 LOD0
## trees within 60 m in dense stands, so LOD0 stays a few thousand triangles
## and LOD1 about a quarter of it); the mid-range shadow caster is a small
## closed hull around all variants.
const BUDGETS: Dictionary = {"oak": [5000, 1300], "beech": [5000, 1300], "birch": [5000, 1200], "alder": [5000, 1200], "spruce": [5000, 1200],
	"pine": [4400, 1100], "tropical": [5000, 1200], "palm": [1600, 500], "hazel": [1600, 600], "juniper": [1400, 500], "willow": [1100, 450],
	"tropical_shrub": [1400, 550]}


func test_mesh_budgets_per_lod() -> void:
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	for sp: Array in VegetationLibrary.SPECS:
		var s: VegetationSpecies = lib[int(sp[0])]
		var form: String = sp[2]
		check(BUDGETS.has(form), "%s has a budget" % form)
		check_eq(s.variant_lods.size(), VegetationMeshGen.VARIANTS, "%s has %d variants" % [form, VegetationMeshGen.VARIANTS])
		for v: int in s.variant_lods.size():
			var t0: int = _tris((s.variant_lods[v] as Array)[0])
			var t1: int = _tris((s.variant_lods[v] as Array)[1])
			check(t0 <= int(BUDGETS[form][0]), "%s v%d LOD0 %d <= %d triangles" % [form, v, t0, BUDGETS[form][0]])
			check(t1 <= int(BUDGETS[form][1]), "%s v%d LOD1 %d <= %d triangles" % [form, v, t1, BUDGETS[form][1]])
			check(t1 * 3 < t0, "%s v%d LOD1 under a third of LOD0 (%d / %d)" % [form, v, t1, t0])
		check(s.lods[0].get_surface_count() == 1 and s.lods[1].get_surface_count() == 1, "%s bark + foliage in one surface" % form)
		check(s.shadow_mesh != null and _tris(s.shadow_mesh) <= 128, "%s shadow hull is small (%d)" % [form, _tris(s.shadow_mesh)])
		check(s.leaf_material == s.bark_material, "%s one material" % form)
		check(s.shadow_near_mesh != null and _tris(s.shadow_near_mesh) < _tris(s.lods[1]), "%s near shadow caster lighter than LOD1 (%d)" % [form, _tris(s.shadow_near_mesh) if s.shadow_near_mesh != null else -1])


## Real scale: twig cards (leaf sprays, sprigs, tufts) are 0.4-1.1 m and
## branch cards at most 2.8 m; the atlas sprites are drawn at 0.8-1.6x their
## scanned size, so a 10 cm oak leaf stays 8-16 cm.
func test_cards_at_real_scale() -> void:
	for atlas: String in ATLASES:
		for sp: Dictionary in VegetationAssets.sprites(atlas):
			var l: float = sp["length_m"]
			if sp["kind"] == "twig":
				check(l > 0.4 and l < 0.95, "%s twig sprite %.2f m" % [atlas, l])
			elif sp["kind"] == "cluster":
				check(l > 1.1 and l < 4.0, "%s leaf-cluster sprite %.2f m" % [atlas, l])
			else:
				check(l > 1.3 and l < 2.1, "%s branch sprite %.2f m" % [atlas, l])
			check((sp["polygon_m"] as PackedVector2Array).size() == 6, "%s card outline is a hexagon" % atlas)
	for form: String in VegetationMeshGen.FORMS:
		var f: Dictionary = VegetationMeshGen.form(form)
		var sprites: Array[Dictionary] = VegetationAssets.sprites(str(f["atlas"]))
		var g: Dictionary = VegetationMeshGen.build(f, 0, 7)
		if int(f["quads"]) > 0:
			# Leaf-cluster quads: leaves at most twice their scanned size.
			var cl_len: float = float(sprites[int(f["cluster_cell"])]["length_m"])
			check(float(g["card_max"]) <= cl_len * float(f["leaf_scale_max"]) + 1e-3 and float(f["leaf_scale_max"]) <= 2.0, "%s cluster quads up to %.2f m vs cell %.2f m" % [form, g["card_max"], cl_len])
			continue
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
		# Impostors share one material: the season flag travels per instance.
		check_eq(s.impostor_deciduous, want > 0.5, "%s impostor deciduous %d" % [s.name, int(want)])


## Draw structure: every core tree species has its own form (beech no longer
## shares the oak MultiMesh); LOD0 and LOD1 draw one MultiMesh per shape
## variant per group and cell; drawn LOD0/LOD1 cast no shadows, a
## shadows-only LOD1 MultiMesh per group and cell casts for the LOD0 range and
## one crown hull per group and cell for the LOD1 range. Every instance
## carries its variant + 1 in custom.w.
func test_multimeshes_grouped_and_shadow_tiers() -> void:
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	var core: Array = [{"id": 0, "name": "oak", "kind": "broadleaf", "height_m": 22.0}, {"id": 1, "name": "beech", "kind": "broadleaf", "height_m": 28.0},
		{"id": 5, "name": "pine", "kind": "conifer", "height_m": 24.0}]
	var mapped: Array[VegetationSpecies] = VegetationLibrary.from_core_species(core, lib)
	check_eq(mapped[2].lods[0], lib[VegetationLibrary.PINE].lods[0], "pine has its own generator")
	check(mapped[1].lods[0] != mapped[0].lods[0] and mapped[1].group != mapped[0].group, "beech has its own generator and group")
	var vs := VegetationSystem.new()
	add(vs)
	for sp: VegetationSpecies in mapped:
		vs.register_species(sp)
	vs.density = 1.0   # every instance drawn, whatever the global preset's density
	var inst := {"species": PackedInt32Array([0, 1, 0, 1, 5, 0, 0, 0]), "state": PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]),
		"positions": PackedVector3Array([Vector3(4, 0, 4), Vector3(10, 0, 4), Vector3(4, 0, 10), Vector3(10, 0, 10), Vector3(16, 0, 16), Vector3(20, 0, 4), Vector3(24, 0, 8), Vector3(28, 0, 12)]),
		"yaw": PackedFloat32Array([0, 1, 2, 3, 4, 5, 6, 7]), "scale": PackedFloat32Array([1, 1, 1, 1, 1, 1, 1, 1])}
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
	# Expected LOD0 MultiMeshes: distinct (group, variant) pairs (all in cell 0).
	var sizes: Dictionary = {}
	for sp: VegetationSpecies in mapped:
		sizes[sp.id] = [sp.group, sp.size_factor, sp.variant_lods.size(), sp.crowd_variants, sp.collides]
	var var_of: PackedByteArray = VegetationSystem.variants_for(0, 0, inst["species"], inst["state"], inst["positions"], sizes)
	var pairs: Dictionary = {}
	for i: int in var_of.size():
		pairs[Vector2i(int(sizes[inst["species"][i]][0]), var_of[i])] = true
	check(pairs.size() > 3, "the instances use several variants (%d group/variant pairs)" % pairs.size())
	check_eq(int(per_tier.get(VegetationSystem.TIER_LOD0, 0)), pairs.size(), "one LOD0 MultiMesh per group, cell and variant")
	check_eq(int(per_tier.get(VegetationSystem.TIER_LOD1, 0)), pairs.size(), "one LOD1 MultiMesh per group, cell and variant")
	check_eq(int(per_tier.get(VegetationSystem.TIER_IMPOSTOR, 0)), 1, "one impostor MultiMesh per chunk (every species in one atlas)")
	for i: int in c.tiers.size():
		if c.tiers[i] != VegetationSystem.TIER_IMPOSTOR:
			continue
		var ib: PackedFloat32Array = RenderingServer.multimesh_get_buffer(c.rids[i * 2 + 1])
		check_eq(ib.size() / 16, 8, "every tree has an impostor instance")
		var got := PackedFloat32Array()
		var want := PackedFloat32Array()
		for k: int in 8:
			got.append(ib[k * 16 + 15])
			want.append((vs.species[inst["species"][k]] as VegetationSpecies).impostor_custom_w(var_of[k]))
		got.sort()
		want.sort()
		check_eq(got, want, "impostor cells: each instance's species slot and variant")
		# Camera-facing quads: origin at the crown centre, no yaw in the basis.
		var oy := PackedFloat32Array()
		var wy := PackedFloat32Array()
		for k: int in 8:
			oy.append(snappedf(ib[k * 16 + 7], 0.001))
			check(absf(ib[k * 16 + 1]) < 1e-5 and absf(ib[k * 16 + 8]) < 1e-5, "impostor basis is not rotated")
			var spk: VegetationSpecies = vs.species[inst["species"][k]]
			wy.append(snappedf(spk.size_factor * spk.impostor_cy, 0.001))
		oy.sort()
		wy.sort()
		check_eq(oy, wy, "impostor origin at the crown centre")
	check_eq(int(per_tier.get(VegetationSystem.TIER_SHADOW_NEAR, 0)), 3, "near shadows: one LOD1 MultiMesh per group and cell (variant 0 for all)")
	check_eq(int(per_tier.get(VegetationSystem.TIER_SHADOW_PROXY, 0)), 3, "mid shadows from one crown hull per group and cell")
	check_eq(c.built_instances, 8, "all instances built")
	# custom.w = variant + 1, and a LOD1 MultiMesh holds one variant.
	for i: int in c.tiers.size():
		if c.tiers[i] != VegetationSystem.TIER_LOD1:
			continue
		var buf: PackedFloat32Array = RenderingServer.multimesh_get_buffer(c.rids[i * 2 + 1])
		for k: int in range(0, buf.size(), 16):
			check(buf[k + 15] >= 1.0 and buf[k + 15] <= float(VegetationMeshGen.VARIANTS), "instance custom.w is a variant + 1 (%.0f)" % buf[k + 15])
			check_eq(buf[k + 15], buf[15], "one variant per LOD1 MultiMesh")


# --- parametric crowns, variants (veg-crowns) ------------------------------------------

## Same (species, variant, seed): identical skeleton and meshes; the variants
## of a species differ from each other (a stand is not clones).
func test_variants_deterministic_and_distinct() -> void:
	for form: String in VegetationMeshGen.FORMS:
		var f: Dictionary = VegetationMeshGen.form(form)
		var meshes: Array = []
		for v: int in VegetationMeshGen.VARIANTS:
			var seed: int = VegetationSpecies.variant_seed(77, v)
			var a: Dictionary = VegetationMeshGen.build(f, 0, seed, v)
			var b: Dictionary = VegetationMeshGen.build(f, 0, seed, v)
			var la: MeshAccum = a["leaves"]
			var lb: MeshAccum = b["leaves"]
			check(la.verts == lb.verts and la.uvs == lb.uvs and la.indices == lb.indices and la.colors == lb.colors, "%s v%d identical for one seed" % [form, v])
			check((a["bark"] as MeshAccum).verts == (b["bark"] as MeshAccum).verts, "%s v%d bark identical" % [form, v])
			meshes.append(la.verts)
		for i: int in meshes.size():
			for j: int in range(i + 1, meshes.size()):
				check(meshes[i] != meshes[j], "%s variants %d and %d differ" % [form, i, j])


## Every core tree and shrub species (core/veg species.go) maps to a form of
## its own: no species borrows another species' mesh any more.
func test_every_core_species_has_its_own_form() -> void:
	var names: Array = [["oak", "broadleaf"], ["beech", "broadleaf"], ["birch", "broadleaf"], ["alder", "broadleaf"], ["spruce", "conifer"], ["pine", "conifer"],
		["tropical_broadleaf", "broadleaf"], ["palm", "palm"], ["hazel", "shrub"], ["juniper", "shrub"], ["dwarf_willow", "shrub"], ["tropical_shrub", "shrub"]]
	var seen: Dictionary = {}
	for e: Array in names:
		var id: int = VegetationLibrary.base_for(str(e[0]), str(e[1]))
		check(not seen.has(id), "%s has its own form (id %d)" % [e[0], id])
		seen[id] = true
		check(id != VegetationLibrary.GRASS_TUFT, "%s is not grass" % e[0])
	check_eq(seen.size(), VegetationMeshGen.FORMS.size(), "12 core trees and shrubs, 12 forms")
	for form: String in VegetationMeshGen.FORMS:
		check(not VegetationMeshGen.form(form).is_empty(), "form %s has parameters" % form)
	check_eq(VegetationLibrary.base_for("meadow_grass", "grass"), VegetationLibrary.GRASS_TUFT, "grass stays the grass clump")


## Full crowns: rasterised from above and from the side (VegCoverage), the
## first hit of nearly every ray into the crown is foliage, not wood, and the
## crown silhouette is mostly closed (LOD0 and LOD1 of variant 0). Clustered
## broadleaf crowns keep sky and shadow between their masses (fill 0.45+).
func test_crown_coverage() -> void:
	for sp: Array in VegetationLibrary.SPECS:
		var form: String = sp[2]
		var c: Dictionary = VegCoverage.measure(form, int(sp[3]), 0)
		# Palms (fronds) and pines (open crowns of tuft clumps) are open by habit.
		var fill_min: float = 0.2 if form == "palm" else (0.45 if form == "pine" else 0.55)
		var first_min: float = 0.6 if form == "palm" else 0.9
		check(float(c["top"]) >= first_min and float(c["side"]) >= first_min, "%s LOD0 foliage before wood: top %.2f side %.2f" % [form, c["top"], c["side"]])
		check(float(c["top1"]) >= first_min and float(c["side1"]) >= first_min, "%s LOD1 foliage before wood: top %.2f side %.2f" % [form, c["top1"], c["side1"]])
		check(float(c["fill_top"]) >= fill_min and float(c["fill_side"]) >= fill_min, "%s crown fill top %.2f side %.2f" % [form, c["fill_top"], c["fill_side"]])


## No detached pine tufts at the LOD1 switch or in the baked silhouette.
func test_pine_whorls_keep_their_branches() -> void:
	var f: Dictionary = VegetationMeshGen.form("pine")
	for v: int in VegetationMeshGen.VARIANTS:
		var sk: Dictionary = VegetationMeshGen.skeleton(f, VegetationSpecies.variant_seed(int(_spec_of("pine")[3]), v), v)
		var g: Dictionary = VegetationMeshGen.build_from(sk, f, 1)
		var tips: Dictionary = {}
		for p: Vector3 in (g["bark"] as MeshAccum).verts:
			tips[p] = true
		var branches: int = 0
		for limb: Array in sk["limbs"]:
			if int(limb[4]) == 1:
				var pts: PackedVector3Array = limb[0]
				check(tips.has(pts[-1]), "pine v%d LOD1 support reaches its branch tip" % v)
				branches += 1
		check_eq(int(g["cards"]), branches * 2, "pine v%d a branch spray and one leading tuft per primary" % v)
		check((g["core"] as MeshAccum).tri_count() <= 48, "pine v%d LOD1 spends geometry on branch tips" % v)


## Crown AO is the depth in the crown: the shell is lit, the interior dark.
func test_crown_ao_from_depth() -> void:
	var f: Dictionary = VegetationMeshGen.form("oak")
	var sk: Dictionary = VegetationMeshGen.skeleton(f, 101, 0)
	var e: Dictionary = VegetationMeshGen.envelope(sk)
	var mid := Vector3(0.0, (float(e["lo"]) + float(e["hi"])) * 0.5, 0.0)
	var shell: Vector3 = mid + Vector3(VegetationMeshGen.env_radius(e, mid + Vector3(1, 0, 0)), 0.0, 0.0)
	check(VegetationMeshGen.crown_ao(e, mid) < 0.45, "crown centre is dark (%.2f)" % VegetationMeshGen.crown_ao(e, mid))
	check(VegetationMeshGen.crown_ao(e, shell) > 0.85, "crown shell is lit (%.2f)" % VegetationMeshGen.crown_ao(e, shell))
	var top := Vector3(0.0, float(e["hi"]), 0.0)
	check(VegetationMeshGen.crown_ao(e, top) > 0.85, "crown top is lit (%.2f)" % VegetationMeshGen.crown_ao(e, top))


## Winter: deciduous crowns keep fine twig work. The branch and twig sprites
## of the broadleaf atlases carry their brown stems (kept by the shader when
## the leaves fall), and the skeletons have many secondary twigs.
func test_winter_twigs_present() -> void:
	var inc: String = FileAccess.get_file_as_string("res://materials/foliage_inc.gdshaderinc")
	check(inc.contains("v_cq > 0.5 && ur_leaf < v_rnd * 0.98 + 0.01"), "fallen cluster cards leave only their connected mesh twigs")
	check(inc.contains("float stem = step(tex.g, tex.r * 1.04 + 0.01);") and inc.contains("alpha *= max(step(v_rnd * 0.98 + 0.01, ur_leaf), stem);"), "leafless sprays keep their stems")
	for atlas: String in ["oak_leaves", "birch_leaves", "beech_leaves", "palm_fronds", "leaf_clusters"]:
		var img: Image = VegetationAssets.atlas_albedo(atlas).get_image().duplicate()
		img.decompress()
		var off: int = img.get_mipmap_offset(2)
		var n: int = (img.get_width() >> 2) * (img.get_height() >> 2)
		var data: PackedByteArray = img.get_data()
		var opaque: int = 0
		var stem: int = 0
		for i: int in n:
			if data[off + i * 4 + 3] > 128:
				opaque += 1
				if float(data[off + i * 4 + 1]) <= float(data[off + i * 4]) * 1.04 + 2.5:
					stem += 1
		check(stem > opaque * 0.02, "%s: stems are %.1f %% of the opaque texels" % [atlas, 100.0 * stem / maxf(opaque, 1.0)])
		# ...and the leaves are not taken for stems (they would stay on in
		# winter; the olive beech / palm scans did before build.py's leafier()).
		check(stem < opaque * 0.15, "%s: leaves not read as stems (%.1f %% stem)" % [atlas, 100.0 * stem / maxf(opaque, 1.0)])
	for form: String in ["oak", "beech", "birch", "alder", "hazel"]:
		var sk: Dictionary = VegetationMeshGen.skeleton(VegetationMeshGen.form(form), 9, 0)
		var twigs: int = 0
		for l: Array in sk["limbs"]:
			if int(l[4]) >= 2:
				twigs += 1
		check(twigs >= 25, "%s has %d secondary twigs" % [form, twigs])


## Variant choice per instance: stable for a chunk's data, spread over the
## variants, and crowded spruces take the closed-forest variants (raised
## crown base) while solitary ones keep foliage to the ground.
func test_variant_choice_per_instance() -> void:
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	var spruce: VegetationSpecies = lib[VegetationLibrary.SPRUCE]
	var oak: VegetationSpecies = lib[VegetationLibrary.OAK]
	check(spruce.crowd_variants and not oak.crowd_variants, "spruce chooses by crowding, oak by hash")
	var sizes: Dictionary = {}
	for s: VegetationSpecies in [spruce, oak]:
		sizes[s.id] = [s.group, 1.0, s.variant_lods.size(), s.crowd_variants, s.collides]
	var sp := PackedInt32Array()
	var st := PackedByteArray()
	var pos := PackedVector3Array()
	for i: int in 25:   # a dense 5 x 5 spruce stand, 3 m apart
		sp.append(spruce.id)
		st.append(0)
		pos.append(Vector3(10.0 + (i % 5) * 3.0, 0.0, 10.0 + (i / 5) * 3.0))
	sp.append(spruce.id)   # a solitary spruce
	st.append(0)
	pos.append(Vector3(55.0, 0.0, 55.0))
	for i: int in 40:
		sp.append(oak.id)
		st.append(0)
		pos.append(Vector3(2.0 + (i % 8) * 7.0, 0.0, 40.0 + (i / 8) * 4.0))
	var a: PackedByteArray = VegetationSystem.variants_for(2, 3, sp, st, pos, sizes)
	check_eq(a, VegetationSystem.variants_for(2, 3, sp, st, pos, sizes), "deterministic")
	# Felling the neighbours does not change a tree's variant (the choice uses
	# only the chunk's own, fixed instance list; other chunks never matter).
	var felled: PackedByteArray = st.duplicate()
	for i: int in 25:
		if i != 12:
			felled[i] = 1
	check_eq(VegetationSystem.variants_for(2, 3, sp, felled, pos, sizes)[12], a[12], "a spruce keeps its variant when its neighbours are felled")
	check(a[12] >= 2, "a spruce inside the stand is a closed-forest variant (%d)" % a[12])
	check(a[25] < 2, "the solitary spruce is open-grown (%d)" % a[25])
	var used: Dictionary = {}
	for i: int in range(26, 66):
		used[a[i]] = true
	check_eq(used.size(), VegetationMeshGen.VARIANTS, "40 oaks use all %d variants" % VegetationMeshGen.VARIANTS)
	var open_sk: Dictionary = VegetationMeshGen.skeleton(VegetationMeshGen.form("spruce"), 202, 0)
	var closed_sk: Dictionary = VegetationMeshGen.skeleton(VegetationMeshGen.form("spruce"), VegetationSpecies.variant_seed(202, 2), 2)
	check(float(VegetationMeshGen.envelope(open_sk)["lo"]) < 3.0, "open-grown spruce: foliage to near the ground (%.1f m)" % VegetationMeshGen.envelope(open_sk)["lo"])
	check(float(VegetationMeshGen.envelope(closed_sk)["lo"]) > 7.0, "closed-forest spruce: clear lower trunk (%.1f m)" % VegetationMeshGen.envelope(closed_sk)["lo"])


## Startup cache: generated tree meshes are stored (compressed plain arrays,
## keyed by the generator) and a second start loads them instead of
## generating; the loaded meshes are identical to the generated ones.
func test_generated_meshes_cached() -> void:
	var saved: String = VegetationLibrary.cache_dir
	# Inside the runner's scratch root (never the player's user data).
	var scratch: String = OS.get_environment(WorldSaves.ENV_SAVE_ROOT)
	VegetationLibrary.cache_dir = scratch.path_join("veg_cache_test") if scratch != "" else "user://veg_cache_test"
	if DirAccess.dir_exists_absolute(VegetationLibrary.cache_dir):
		for f: String in DirAccess.get_files_at(VegetationLibrary.cache_dir):
			DirAccess.remove_absolute(VegetationLibrary.cache_dir.path_join(f))
	var a: Array[VegetationSpecies] = VegetationLibrary.create_default()
	check_eq(VegetationLibrary.last_source, "generated", "first start generates")
	var b: Array[VegetationSpecies] = VegetationLibrary.create_default()
	check_eq(VegetationLibrary.last_source, "cache", "second start loads the cache")
	for i: int in a.size():
		if a[i].kind == VegetationMeshGen.KIND_GRASS:
			continue
		for v: int in a[i].variant_lods.size():
			for lod: int in 2:
				var ma: Array = ((a[i].variant_lods[v] as Array)[lod] as ArrayMesh).surface_get_arrays(0)
				var mb: Array = ((b[i].variant_lods[v] as Array)[lod] as ArrayMesh).surface_get_arrays(0)
				check(ma[Mesh.ARRAY_VERTEX] == mb[Mesh.ARRAY_VERTEX] and ma[Mesh.ARRAY_INDEX] == mb[Mesh.ARRAY_INDEX] and ma[Mesh.ARRAY_TEX_UV2] == mb[Mesh.ARRAY_TEX_UV2], "%s v%d LOD%d identical from the cache" % [a[i].name, v, lod])
		check_eq(_tris(a[i].shadow_mesh), _tris(b[i].shadow_mesh), "%s hull identical" % a[i].name)
	for f: String in DirAccess.get_files_at(VegetationLibrary.cache_dir):
		DirAccess.remove_absolute(VegetationLibrary.cache_dir.path_join(f))
	DirAccess.remove_absolute(VegetationLibrary.cache_dir)
	VegetationLibrary.cache_dir = saved


## Impostors (VegetationSpecies): one camera-facing unit quad; per variant two
## atlas cells (side, IMPOSTOR_ELEV up), all distinct and inside the grid; the
## quad covers the LOD0 crown; frame 1's quad is the tilted bounding box.
func test_impostor_frames_cells_and_framing() -> void:
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	var seen: Dictionary = {}
	var grid: Vector2i = VegetationSpecies.IMPOSTOR_GRID
	for s: VegetationSpecies in lib:
		if s.kind == VegetationMeshGen.KIND_GRASS:
			continue
		check_eq(_tris(s.impostor), 2, "%s impostor is one quad" % s.name)
		var crown: bool = s.id in [VegetationLibrary.OAK, VegetationLibrary.BIRCH, VegetationLibrary.BEECH, VegetationLibrary.ALDER, VegetationLibrary.TROPICAL]
		if crown:
			for param: String in ["backlight_color", "translucency", "crown_backlight", "crown_ao_floor"]:
				check_eq(s.impostor_material.get_shader_parameter(param), s.leaf_material.get_shader_parameter(param), "%s keeps %s at the switch" % [s.name, param])
		var alias: VegetationSpecies = s.alias(1000 + s.id, s.name, 0.8)
		var aabb: AABB = s.impostor.custom_aabb
		check(aabb.size.x >= 4.0 and aabb.size.z >= 4.0, "impostor AABB covers the quad turned to the camera")
		for v: int in VegetationMeshGen.VARIANTS:
			var l0: AABB = ((s.variant_lods[v] as Array)[0] as ArrayMesh).get_aabb()
			check(l0.position.y >= s.impostor_cy - s.impostor_size.y * 0.5 - 0.01 and l0.end.y <= s.impostor_cy + s.impostor_size.y * 0.5 + 0.01, "%s v%d fits the impostor height" % [s.name, v])
			check(maxf(maxf(-l0.position.x, l0.end.x), maxf(-l0.position.z, l0.end.z)) <= s.impostor_size.x * 0.5 + 0.01, "%s v%d fits the impostor width" % [s.name, v])
			for fr: int in VegetationSpecies.IMPOSTOR_FRAMES:
				var ci: int = s.impostor_cell(v, fr)
				check(ci >= 0 and ci < grid.x * grid.y, "cell inside the atlas")
				check(not seen.has(ci), "%s v%d frame %d has its own cell" % [s.name, v, fr])
				seen[ci] = true
			var w: int = int(s.impostor_custom_w(v))
			check_eq(alias.impostor_custom_w(v), float(w), "alias keeps frame and lighting flags")
			check_eq((w & 1024) != 0, crown, "%s uses its LOD1 crown shading" % s.name)
			check_eq((w & 512) != 0, s.impostor_deciduous, "season independent of crown flag")
			check_eq(w % 512 - 1, s.impostor_cell(v, 0) / 2, "custom.w selects the variant's frames")
		var e: float = VegetationSpecies.IMPOSTOR_ELEV
		check(is_equal_approx(s.impostor_frame_height(1), s.impostor_size.y * cos(e) + s.impostor_size.x * sin(e)), "frame 1 quad = crown box tilted by the frame elevation")
	var mat: ShaderMaterial = VegetationSpecies.impostor_shared_material()
	check(mat.get_shader_parameter("normal_tex") != null and mat.get_shader_parameter("imp_albedo") != null, "albedo and normal + AO atlases")
	check(is_equal_approx(mat.get_shader_parameter("crown_backlight"), VegetationMeshGen.CROWN_BACKLIGHT), "same crown transmission at the switch")
	check(is_equal_approx(mat.get_shader_parameter("crown_ao_floor"), VegetationMeshGen.CROWN_AO_FLOOR), "same crown AO floor at the switch")
	# Lit like the foliage cards (the grey frosting came from specular 0.4 /
	# roughness 0.7 on the impostor): matte, crown AO also dims the sun.
	var inc: String = FileAccess.get_file_as_string("res://materials/foliage_inc.gdshaderinc")
	var imp: String = inc.substr(inc.find("// Impostor: the two baked frames"))
	check(inc.contains("mirrored ? 1.0 - UV.x : UV.x") and inc.contains("mirrored ? -bx : bx"), "mirrored impostors also reflect their horizontal normal axis")
	check(imp.contains("rough = 0.8;") and imp.contains("spec = 0.2;") and imp.contains("AO_LIGHT_AFFECT = 0.6;"), "impostor shading matches the cards")
	# The headless renderer has no canopy texture. Guard both GPU paths
	# against falling back to the local cover from the tree's own trunk.
	check_eq(inc.count("v_stand = canopy.b;"), 2, "both detail levels read the stand channel")
	check(inc.contains("crown_ambient(v_ao,") and imp.contains("crown_ambient(nt.b,"), "the same stand shade applies to vertex and baked AO")
	check_eq(inc.count("AO_LIGHT_AFFECT = shelter.y;"), 2, "both crown paths attenuate direct light under neighbouring trees")
	check_eq(inc.count("BACKLIGHT = crown_transmission(col, v_canopy);"), 2, "both paths use the colour-managed transmission")


## Crown core holes: irregular (no lattice at the old sprite tile period),
## about a third open; the metric does find main's tiled-sprite lattice.
func test_core_holes_not_a_lattice() -> void:
	var img: Image = NoiseLib.detail().get_image().duplicate()
	img.clear_mipmaps()
	var al: Array = VegCoverage.atlas_alpha("birch_leaves")
	var n: int = 140
	var st: float = 0.05
	var scores: Array = []
	for which: int in 2:
		var mask := PackedByteArray()
		mask.resize(n * n)
		var open: int = 0
		for y: int in n:
			for x: int in n:
				var m := Vector2(x * st, y * st)
				var o: bool = VegCoverage.core_open(img, m) if which == 0 else VegCoverage.core_open_main(al, m)
				mask[y * n + x] = 1 if o else 0
				open += 1 if o else 0
		if which == 0:
			var frac: float = float(open) / (n * n)
			check(frac > 0.2 and frac < 0.4, "core about a third open (%.2f)" % frac)
		scores.append(maxf(VegCoverage.lattice_score(mask, n, st, Vector2(0.75, 0.0)), VegCoverage.lattice_score(mask, n, st, Vector2(0.0, 1.5))))
	check(float(scores[0]) < 1.1, "no lattice in the core holes (score %.2f)" % scores[0])
	check(float(scores[1]) > 1.15, "the metric finds main's tiled-sprite lattice (score %.2f)" % scores[1])
	var inc: String = FileAccess.get_file_as_string("res://materials/foliage_inc.gdshaderinc")
	check(inc.contains("vec4 h1 = texture(detail_tex, mat2(vec2(0.6, -0.8), vec2(0.8, 0.6)) * cm * 0.67 + vec2(0.41, 0.17));") and inc.contains("float hn = h1.a * 0.35 + texture(detail_tex, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * cm * 0.25 + vec2(0.57, 0.29)).r * 0.65;") and inc.contains("alpha = smoothstep(0.425, 0.46, hn"), "the shader cuts the holes VegCoverage.core_open mirrors")


## Lobed crowns: the outline of a broadleaf crown bulges and dips round the
## crown (not a smooth oval); conifers keep their smooth spire.
func test_crown_outline_lobed() -> void:
	for form: String in ["oak", "beech", "birch", "alder"]:
		var f: Dictionary = VegetationMeshGen.form(form)
		var sk: Dictionary = VegetationMeshGen.skeleton(f, 101, 0)
		var lo: float = INF
		var hi: float = 0.0
		for k: int in 24:
			var lf: float = VegetationMeshGen.lobe_factor(_lobes_of(f, 101), 0.6, TAU * k / 24.0)
			lo = minf(lo, lf)
			hi = maxf(hi, lf)
		check(hi / lo > 1.15, "%s outline varies round the crown (%.2f)" % [form, hi / lo])
		check(not (sk["cards"] as Array).is_empty(), "%s has cards" % form)
	check_eq(VegetationMeshGen.lobe_factor(_lobes_of(VegetationMeshGen.form("spruce"), 202), 0.5, 1.0), 1.0, "spruce has no lobes")


func _lobes_of(f: Dictionary, seed: int) -> Dictionary:
	# The variant dictionary's lobes as skeleton() draws them (own stream).
	var lr := RandomNumberGenerator.new()
	lr.seed = seed * 31 + 977
	var lobes: Array = []
	var yaw0: float = lr.randf() * TAU
	for i: int in int(f["lobes"]):
		lobes.append([lr.randf_range(0.15, 0.98), yaw0 + float(i) * 2.39996 + lr.randf_range(-0.5, 0.5),
			float(f["lobe_amp"]) * lr.randf_range(0.55, 1.15), lr.randf_range(0.55, 0.95), lr.randf_range(0.13, 0.22)])
	return {"lobes": lobes}


## Birch: bark vertices carry their limb radius (UV2.y) and the shader keeps
## only the stem and thick limbs white (thin limbs read as dark twigs).
func test_birch_twigs_not_white() -> void:
	var f: Dictionary = VegetationMeshGen.form("birch")
	var g: Dictionary = VegetationMeshGen.build(f, 0, 505, 0)
	var bark: MeshAccum = g["bark"]
	var thin: int = 0
	var thick: int = 0
	for uv2: Vector2 in bark.uv2s:
		check(uv2.y < 2.0, "bark is never a thinnable card")
		if uv2.y < 0.03:
			thin += 1
		elif uv2.y > 0.1:
			thick += 1
	check(thin > 0 and thick > 0, "birch has thin limbs (%d) and a thick stem (%d) by UV2.y radius" % [thin, thick])
	var inc: String = FileAccess.get_file_as_string("res://materials/foliage_inc.gdshaderinc")
	check(inc.contains("col = mix(b * vec3(0.3, 0.26, 0.23), col, smoothstep(0.03, 0.075, v_rnd));"), "birch white only on the stem and thick limbs")


## Mesh generation runs serially on the calling thread (generating on
## several threads crashed now and then inside GDScript on cold first starts,
## signal 11): repeated regeneration gives the per-variant result every time,
## and does not need the WorkerThreadPool (finishes while every worker is busy).
func test_generation_serial_repeatable() -> void:
	VegetationSpecies.prepare_assets()
	var want: Array = []
	for si: int in [0, 1, 3]:
		var sp: Array = VegetationLibrary.SPECS[si]
		var d: Dictionary = VegetationSpecies.generate_variant(str(sp[2]), int(sp[3]), 1)
		want.append(_gen_sum(d))
	var busy := PackedInt64Array()
	for k: int in OS.get_processor_count() * 2:
		busy.append(WorkerThreadPool.add_task(func() -> void: OS.delay_msec(400)))
	for rep: int in 3:
		var data: Array = VegetationLibrary._generate_all()
		check_eq(data.size(), VegetationLibrary.SPECS.size(), "every species generated (round %d)" % rep)
		var k: int = 0
		for si: int in [0, 1, 3]:
			check_eq(_gen_sum(data[si][1]), want[k], "round %d species %d variant 1 equals the serial build" % [rep, si])
			k += 1
	for t: int in busy:
		WorkerThreadPool.wait_for_task_completion(t)


func _gen_sum(d: Dictionary) -> String:
	var acc: MeshAccum = (d["lods"] as Array)[0]["acc"]
	var s := Vector3.ZERO
	for p: Vector3 in acc.verts:
		s += p
	return "%d %d %.3f %.3f %.3f" % [acc.verts.size(), acc.indices.size(), s.x, s.y, s.z]


## Baked impostor atlases are cached next to the meshes (no bake renders on
## later starts): a stored cache loads back byte for byte and marks every
## species slot baked; a changed key misses.
## The impostor bake's cache key covers the atlas pixels (a texture-only
## rebuild must rebake; the meshes do not depend on them).
func test_impostor_key_covers_atlas_pixels() -> void:
	check_eq(VegetationLibrary.impostor_cache_key(), VegetationLibrary.impostor_cache_key(), "stable")
	var src: String = FileAccess.get_file_as_string("res://vegetation/vegetation_library.gd")
	var body: String = src.substr(src.find("static func impostor_cache_key()"), 900)
	check(body.contains("FileAccess.get_md5(VegetationAssets.DIR"), "atlas file hashes in the impostor key")


func test_impostor_cache_round_trip() -> void:
	var keep: String = VegetationLibrary.cache_dir
	var dir: String = OS.get_temp_dir().path_join("ur_imp_cache_%d" % Time.get_ticks_usec())
	VegetationLibrary.cache_dir = dir
	var a: Image = VegetationSpecies.impostor_atlas_image().duplicate()
	var n: Image = VegetationSpecies.impostor_normal_image().duplicate()
	a.set_pixel(3, 5, Color(0.1, 0.6, 0.2, 1.0))
	VegetationSpecies.impostor_set_atlases(a, n, 0)
	VegetationLibrary.store_impostor_cache()
	VegetationSpecies._imp_baked.clear()
	check(VegetationLibrary.load_impostor_cache(), "cache loads")
	check_eq(VegetationSpecies.impostor_atlas_image().get_data(), a.get_data(), "albedo atlas back byte for byte")
	check(VegetationSpecies.impostor_all_baked(VegetationLibrary.SPECS.size()), "every slot counts as baked")
	VegetationSpecies._imp_baked.clear()
	DirAccess.rename_absolute(VegetationLibrary._impostor_cache_path(), dir.path_join("imp_other.bin"))
	check(not VegetationLibrary.load_impostor_cache(), "another key misses")
	for f: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	VegetationLibrary.cache_dir = keep


# --- clustered crowns (veg-leafy) -----------------------------------------------------

const CLUSTERED: Array = ["oak", "beech", "birch", "alder", "tropical"]


## Check the shipped tree variants, including small forks and bare winter twigs.
func test_clustered_taper_and_orientation() -> void:
	for form: String in CLUSTERED:
		var f: Dictionary = VegetationMeshGen.form(form)
		for v: int in VegetationMeshGen.VARIANTS:
			var sk: Dictionary = VegetationMeshGen.skeleton(f, VegetationSpecies.variant_seed(int(_spec_of(form)[3]), v), v)
			var reversed: int = 0
			for limb: Array in sk["limbs"]:
				if int(limb[4]) == 0:
					continue
				var radii: PackedFloat32Array = limb[1]
				if radii[-1] <= 0.0 or radii[-1] >= radii[0]:
					reversed += 1
			check_eq(reversed, 0, "%s v%d branches taper towards their tips" % [form, v])
			var isolated: int = 0
			var masses: Array = sk["clumps"]
			for mass: Array in masses:
				var connected: bool = false
				for other: Array in masses:
					if mass[0] == other[0]:
						continue
					if (mass[0] as Vector3).distance_to(other[0]) < float(mass[1]) + float(other[1]):
						connected = true
						break
				if not connected:
					isolated += 1
			check(isolated < masses.size() * 0.18, "%s v%d sparse foliage masses %d/%d" % [form, v, isolated, masses.size()])
			var aligned: int = 0
			var total: int = 0
			for card: Array in sk["cards"]:
				if int(card[12]) >= 3:
					continue
				var y: float = absf((card[2] as Vector3).y)
				if y > cos(deg_to_rad(15.0)) or y < sin(deg_to_rad(15.0)):
					aligned += 1
				total += 1
			check(aligned < total * 0.5, "%s v%d majority of leaf planes tilted by over 15 degrees" % [form, v])


## At the Laptop preset the three retained sprays must spread down their
## branch. Concentric intersecting planes read as detached round balls.
func test_crown_sprays_and_mid_distance_branches() -> void:
	for form: String in CLUSTERED:
		var f: Dictionary = VegetationMeshGen.form(form)
		for v: int in VegetationMeshGen.VARIANTS:
			var sk: Dictionary = VegetationMeshGen.skeleton(f, VegetationSpecies.variant_seed(int(_spec_of(form)[3]), v), v)
			var directions: Dictionary = {}
			for group: Array in sk["clumps"]:
				if group.size() > 4:
					directions[group[0]] = group[5]
			var total: int = 0
			var spread: int = 0
			var rooted: int = 0
			for card: Array in sk["cards"]:
				if int(card[12]) >= 3 or bool(card[13]):
					continue   # Ultra diagonals or extra cover on long bare limbs
				var centre: Vector3 = card[0] + card[1] * (0.5 * float(card[3]))
				if centre.distance_to(card[9]) > 0.6 * float(card[10]):
					spread += 1
				var to_tip: Vector3 = card[9] - centre
				if int(card[12]) == 1 and to_tip.dot(directions[card[9]]) > 0.35 * float(card[10]):
					rooted += 1
				total += 1
			check(rooted > directions.size() * 0.90, "%s v%d inner leaves follow their branch" % [form, v])
			check(spread > total * 0.35, "%s v%d side shoots spread from tip (%d/%d)" % [form, v, spread, total])
			var g: Dictionary = VegetationMeshGen.build_from(sk, f, 1)
			var bark: MeshAccum = g["bark"]
			var tips: Dictionary = {}
			for p: Vector3 in bark.verts:
				tips[p] = true
			var connected: int = 0
			for limb: Array in sk["limbs"]:
				var pts: PackedVector3Array = limb[0]
				if int(limb[4]) in [1, 2] and tips.has(pts[-1]):
					connected += 1
			check_eq(connected, directions.size(), "%s v%d LOD1 bark reaches each spray group" % [form, v])
			var leaves: MeshAccum = g["leaves"]
			var max_dot: float = 0.0
			var cull_cards: int = 0
			var cull_axis: Vector3
			# LOD1 has six vertices per card. Crown-shaded one-sided
			# cards store a shared culling axis in TANGENT and recover
			# the normal map's basis from derivatives in the shader.
			for i: int in leaves.vcount():
				var t := Vector3(leaves.tangents[i * 4], leaves.tangents[i * 4 + 1], leaves.tangents[i * 4 + 2])
				check(t.is_normalized() and leaves.normals[i].is_normalized(), "unit leaf axes")
				if leaves.uv2s[i].y >= 28.0:
					if i % 6 == 0:
						cull_axis = t
						cull_cards += 1
					check_eq(t, cull_axis, "all vertices use the same culling direction")
					continue
				max_dot = maxf(max_dot, absf(t.dot(leaves.normals[i])))
			check(cull_cards > 0 and cull_cards * 6 < leaves.vcount(), "exercise both leaf axes")
			check(max_dot < 1e-3, "%s v%d normal maps remain tangent on curved sprays" % [form, v])


## A broadleaf crown is built from foliage masses: at least 30 per tree, of
## different sizes, each drawn as leaf-cluster quads (5 at LOD0, of which the
## High preset keeps 3; the small limb-cover masses 2), and no crown core
## geometry at any LOD.
func test_crown_built_from_clusters() -> void:
	for form: String in CLUSTERED:
		var f: Dictionary = VegetationMeshGen.form(form)
		check(int(f["quads"]) == 5 and float(f["core"]) == 0.0, "%s: leaf-cluster quads, no core" % form)
		for v: int in VegetationMeshGen.VARIANTS:
			var sk: Dictionary = VegetationMeshGen.skeleton(f, VegetationSpecies.variant_seed(77, v), v)
			var cl: Array = sk["clumps"]
			check(cl.size() >= 30, "%s v%d has %d foliage masses" % [form, v, cl.size()])
			var rmin: float = INF
			var rmax: float = 0.0
			for a: Array in cl:
				rmin = minf(rmin, float(a[1]))
				rmax = maxf(rmax, float(a[1]))
			check(rmax / rmin >= 1.3, "%s v%d mass sizes vary (%.2f-%.2f m)" % [form, v, rmin, rmax])
			var per: Dictionary = {}
			for c: Array in sk["cards"]:
				check(int(c[6]) == VegetationMeshGen.CARD_CLUSTER, "%s v%d: every card is a cluster quad" % [form, v])
				var key: String = str(c[9])
				per[key] = int(per.get(key, 0)) + 1
			check_eq(per.size(), cl.size(), "%s v%d every mass carries quads" % [form, v])
			for key: String in per:
				check(int(per[key]) == 5 or int(per[key]) == 2, "%s v%d a mass has 5 quads (2 for limb cover): %d" % [form, v, per[key]])
		for lod: int in 2:
			var g: Dictionary = VegetationMeshGen.build(f, lod, 77)
			check((g["core"] as MeshAccum).tri_count() == 0, "%s LOD%d has no core geometry" % [form, lod])


## A terminal twig should disappear into its own leaf cards, including where
## a scan caps the size of the cards well short of the nominal mass diameter.
func test_crown_twigs_stay_inside_leaf_cards() -> void:
	for form: String in CLUSTERED:
		var f: Dictionary = VegetationMeshGen.form(form)
		var sk: Dictionary = VegetationMeshGen.skeleton(f, 101)
		var parent: Array = []
		var mass: int = -1
		var first_twig: bool = false
		for limb: Array in sk["limbs"]:
			if int(limb[4]) != 3:
				parent = limb
				first_twig = true
				continue
			if first_twig:
				mass += 1
				first_twig = false
			var card: Array = sk["cards"][mass * int(f["quads"])]
			var center: Vector3 = card[9]
			var points: PackedVector3Array = limb[0]
			var radii: PackedFloat32Array = limb[1]
			var offset: Vector3 = points[-1] - center
			var label: String = "%s mass %d" % [form, mass]
			check(points[0].is_equal_approx((parent[0] as PackedVector3Array)[-1]), "%s twig joins its limb" % label)
			check_eq(limb[2][0], parent[2][-1], "%s join sways together" % label)
			check_eq(limb[3], parent[3], "%s join has one wind phase" % label)
			check_eq(card[4], limb[2][-1], "%s cluster follows the terminal twig's sway" % label)
			check_eq(card[5], limb[3], "%s cluster follows the terminal twig's phase" % label)
			var support: PackedFloat32Array = parent[1]
			check(support[0] > support[-1], "%s supporting branch tapers towards the leaves" % label)
			check(offset.dot(center - points[0]) > 0.0, "%s twig continues away from the parent" % label)
			check(offset.length() < 0.37 * float(card[3]), "%s twig ends within the leaf mass" % label)
			check(radii[0] < 0.015 and radii[-1] < 0.004 and radii[-1] > 0.0, "%s twig tapers to a fine tip" % label)
		check(mass >= 25, "%s tested terminal twigs across the crown" % form)


## When only two sprays fit, the two exposed supports nearest the crown
## outline need them before the long interior branch can use both.
func test_crown_covers_prioritise_outer_supports() -> void:
	var f: Dictionary = VegetationMeshGen.form("oak")
	var limbs: Array = []
	var clusters: Array = []
	for i: int in 3:
		var start := Vector3(0.0, 4.0 * i, 0.0)
		var stop: Vector3 = start + Vector3.RIGHT * (8.0 if i == 0 else 2.8)
		limbs.append([PackedVector3Array([start, stop]), null, null, i * 0.25, 2])
		clusters.append([stop, 0.8, true])
	clusters.append([Vector3.ZERO, 0.8, false])
	var sprays: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 101
	VegetationMeshGen._cover_limbs(f, rng, limbs, clusters, sprays, 0.75, 1.0)
	if not check(sprays.size() == 2, "two cross-card sprays fit the oak's cover allowance"):
		return
	for i: int in 2:
		var at: Vector3 = sprays[i][0]
		check(at.y == (2 - i) * 4.0 and at.x > 1.2 and at.x < 2.0, "midway along an exposed outer support")
		check_eq(sprays[i][3], limbs[2 - i][3], "spray moves with its support")
	check(absf((sprays[0][0] as Vector3).x - (sprays[1][0] as Vector3).x) > 0.1, "adjacent sprays are staggered")


func test_lod1_retains_forks_below_outer_leaf_clusters() -> void:
	var f: Dictionary = VegetationMeshGen.form("oak")
	var sk: Dictionary = VegetationMeshGen.skeleton(f, 101)
	var fork: Array = []
	for l: Array in sk["limbs"]:
		if l[4] == 2 and l[0][0].distance_to(l[0][-1]) > 1.0:
			fork = l
			break
	if not check(not fork.is_empty(), "test tree has a secondary branch"):
		return
	sk["limbs"] = [fork]
	sk["variant"] = 2
	var bark: MeshAccum = VegetationMeshGen.build_from(sk, f, 1)["bark"]
	if not check_eq(bark.tri_count(), 2, "crossed taper replaces the dropped tube"):
		return
	for i: int in [0, 3]:
		check_vec_near((bark.verts[i] + bark.verts[i + 1]) * 0.5, fork[0][0], 0.0001, "starts on its parent")
		check_eq(bark.verts[i + 2], fork[0][-1], "reaches the crown")
		check_eq(bark.uv2s[i].x, 8.0, "bark variant preserved")
		check_near(bark.colors[i + 2].r, fork[2][-1], 0.0001, "tip follows the leaf cluster in wind")
	check_near(bark.normals[0].dot(bark.normals[3]), 0.0, 0.001, "visible from both axes")
	check((VegetationMeshGen.build_from(sk, f, 2)["bark"] as MeshAccum).is_empty(), "no shadow pass inflation")


## Count the cards after LOD selection. An inner mass and a cover along a
## limb both lack the outer flag, but the latter needs both crossed cards.
func test_limb_covers_keep_both_cards_only_at_lod0() -> void:
	var f: Dictionary = VegetationMeshGen.form("oak")
	var sk: Dictionary = VegetationMeshGen.skeleton(f, 101)
	var outer: int = 0
	var inner: int = 0
	var covers: int = 0
	for clump: Array in sk["clumps"]:
		if clump.size() <= 4:
			covers += 1
		elif clump[4]:
			outer += 1
		else:
			inner += 1
	check(covers > 0 and inner > 0 and outer > 0, "oak exercises every mass type")
	var expected: Array[int] = [5 * outer + 4 * inner + 2 * covers, 3 * outer, outer]
	for lod: int in expected.size():
		var mesh: Dictionary = VegetationMeshGen.build_from(sk, f, lod)
		check_eq(mesh["cards"], expected[lod], "LOD%d emitted cluster cards" % lod)
		var domes: int = (mesh["leaves"] as MeshAccum).vcount() - 6 * expected[lod]
		if lod == 0:
			check(domes > 0 and domes < outer, "only the upper part of the crown needs extra vertices")
		else:
			check_eq(domes, 0, "no extra vertices on LOD1 or shadow cards")
		check_eq((mesh["leaves"] as MeshAccum).tri_count(), 4 * expected[lod] + 2 * domes, "LOD%d only near outer tops get extra triangles" % lod)


## Bending vertices on the outline alone can shift the entire card backwards
## by the same amount. Check the actual centre of a lit horizontal card.
func test_crown_top_dome_keeps_uv_and_winding() -> void:
	var f: Dictionary = VegetationMeshGen.form("oak")
	var sk: Dictionary = VegetationMeshGen.skeleton(f, 101)
	var card: Array = []
	for c: Array in sk["cards"]:
		if bool(c[11]) and int(c[12]) == 2 and (card.is_empty() or (c[9] as Vector3).y > (card[9] as Vector3).y):
			card = c
	if not check(not card.is_empty(), "oak has a horizontal outer card"):
		return
	sk["envelope"] = VegetationMeshGen.envelope(sk)
	sk["cards"] = [card]
	var up: Vector3 = card[1]
	var face: Vector3 = ((card[2] as Vector3) - up * up.dot(card[2])).normalized()
	for rnd: float in [0.0, 0.05]:   # unmirrored, mirrored
		card[7] = rnd
		var leaves: MeshAccum = VegetationMeshGen.build_from(sk, f, 0)["leaves"]
		if not check(leaves.vcount() == 7 and leaves.tri_count() == 6, "one centre and six rim triangles"):
			return
		var rim := Vector3.ZERO
		var uv := Vector2.ZERO
		for i: int in 6:
			rim += leaves.verts[i]
			uv += leaves.uvs[i]
			check_eq(leaves.uv2s[i], leaves.uv2s[6], "centre keeps the card's shader flags")
			check_eq(leaves.indices[3 * i], 6, "triangle uses centre")
			var a: Vector3 = leaves.verts[leaves.indices[3 * i + 1]] - leaves.verts[6]
			var b: Vector3 = leaves.verts[leaves.indices[3 * i + 2]] - leaves.verts[6]
			check(a.cross(b).dot(face) > 0.0, "consistent winding on both mirrored and unmirrored cards")
		check(leaves.uvs[6].is_equal_approx(uv / 6.0), "centre samples the mean outline UV")
		check((leaves.verts[6] - rim / 6.0).dot(face) > 0.1 * float(card[3]), "centre stands proud of the rim")


## Every six-vertex card has two wings meeting at the branch centre,
## including the cards shared by both visible LODs and the shadow caster.
func test_crown_fans_fold_on_the_branch() -> void:
	for form: String in CLUSTERED:
		var f: Dictionary = VegetationMeshGen.form(form)
		var sk: Dictionary = VegetationMeshGen.skeleton(f, 101)
		sk["envelope"] = VegetationMeshGen.envelope(sk)
		# Isolate an outer horizontal card below the dome band.
		var card: Array = []
		for c: Array in sk["cards"]:
			if bool(c[11]) and int(c[12]) == 2 and (card.is_empty() or (c[9] as Vector3).y < (card[9] as Vector3).y):
				card = c
		if not check(not card.is_empty(), "%s has an outer card" % form):
			return
		sk["cards"] = [card]
		var up: Vector3 = card[1]
		var face: Vector3 = ((card[2] as Vector3) - up * up.dot(card[2])).normalized()
		var center: Vector3 = card[9]
		for rnd: float in [0.0, 0.05]:
			card[7] = rnd
			var reference := PackedVector3Array()
			for lod: int in 3:
				var leaves: MeshAccum = VegetationMeshGen.build_from(sk, f, lod)["leaves"]
				var label: String = "%s LOD%d mirror %s" % [form, lod, rnd > 0.0]
				if not check(leaves.vcount() == 6 and leaves.tri_count() == 4, "%s keeps its triangle budget" % label):
					return
				if lod == 0:
					reference = leaves.verts
				check_eq(leaves.verts, reference, "%s keeps the same silhouette" % label)
				var hinge: Vector3 = (leaves.verts[0] + leaves.verts[3]) * 0.5
				check(hinge.distance_to(center) < 1e-4, "%s anchored at the twig" % label)
				for i: int in [1, 2, 4, 5]:
					check((hinge - leaves.verts[i]).dot(face) > 0.025 * float(card[3]), "%s folds both sides away from the hinge" % label)


## The quads per mass the presets draw: High (veg_crown 0.5) and Medium / Low
## keep 3 perpendicular planes, Ultra all 5. LOD1 keeps the same 3 on
## outer branches, omitting the interior at that distance. The outward
## quad is one-sided (the crown's far half is culled per view) and every quad
## dissolves edge-on (foliage_inc).
func test_quads_per_preset_one_sided_and_dissolve() -> void:
	var f: Dictionary = VegetationMeshGen.form("oak")
	var g0: Dictionary = VegetationMeshGen.build(f, 0, 101)
	var acc: MeshAccum = g0["leaves"]
	var quads: int = 0
	var thin_high: int = 0
	var thin_ultra: int = 0
	var one_sided: int = 0
	# Every triangle on a card shares its fan's first index (rim or centre).
	for k: int in range(0, acc.indices.size(), 3):
		var i: int = acc.indices[k]
		if k > 0 and i == acc.indices[k - 3]:
			continue
		var y: float = acc.uv2s[i].y
		check(y >= 24.0, "LOD0 card %d flagged as a crown-shaded cluster quad (UV2.y %.2f)" % [i, y])
		y -= 24.0
		if y >= 4.0:
			one_sided += 1
			y -= 4.0
		quads += 1
		if y >= 2.0:
			if fmod((y - 2.0) * 17.31, 1.0) >= 0.5:
				thin_high += 1
			if fmod((y - 2.0) * 17.31, 1.0) >= 1.0:
				thin_ultra += 1
	check_eq(quads, g0["cards"], "one triangle fan per card")
	check(quads > 0 and thin_high > quads * 0.25 and thin_high < 0.5 * quads, "High drops the diagonal quads (%d of %d)" % [thin_high, quads])
	check_eq(thin_ultra, 0, "Ultra draws every quad")
	check(one_sided > quads * 0.1, "outward quads one-sided (%d)" % one_sided)
	var g1: Dictionary = VegetationMeshGen.build(f, 1, 101)
	for uv: Vector2 in (g1["leaves"] as MeshAccum).uv2s:
		var y1: float = uv.y - 24.0
		if y1 >= 4.0:
			y1 -= 4.0
		check(y1 < 2.0, "LOD1 never thinned")
	var inc: String = FileAccess.get_file_as_string("res://materials/foliage_inc.gdshaderinc")
	check(inc.contains("bake_mode != 0 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - crown_ctr") and inc.contains("dot(mat3(MODEL_MATRIX) * cull_n, to_eye) < 0.0"), "parallel bake rays and perspective game rays cull the far half")
	check(inc.contains("alpha *= smoothstep(0.12, 0.42, facing + fn_ * 0.35);"), "cluster quads dissolve edge-on (noisy cut)")
	check(inc.contains("float detail = bake_mode == 0 ? v_cn *") and inc.contains("if (detail > 0.0)") and inc.contains("textureGrad(leaf_normal, UV"), "close crown relief uses the leaf scan outside both bake passes")
	check(inc.contains("alpha *= 1.0 - detail * rim * pocket;"), "leaf breakup fades away at the branch and with distance")


## A crown is lit as one tree, not as a heap of little boxes: in the headless
## render (High density, sun from the side) the mass-scale luminance
## variation is small next to the crown-scale gradient from the lit to the
## shaded side (VegRender.shading_metrics ratio < 0.3; main 13ceae0 0.35-0.90,
## its masses each with a bright top and dark sides); a lone tree's shaded
## side stays green: displayed luminance of the shaded band 0.3-0.7 of the
## lit band (backlit view 0.3-0.8: few fully lit leaves from behind;
## references 0.35-0.5; black below,
## flat above; the CPU render has no shadow maps, so it reads the shaded side
## somewhat lighter than the game); no hollow centre (the
## central third of the crown >= 0.7 foliage); the cluster quads are matte
## (no sheen at grazing angles).
func test_crown_shaded_as_one_tree_no_hollow_centre() -> void:
	for form: String in CLUSTERED:
		var f: Dictionary = VegetationMeshGen.form(form)
		var sp: Array = _spec_of(form)
		check(bool(f["v3"]), "%s: crown-shaded cluster quads" % form)
		for v: int in 4:
			var d: Dictionary = VegetationSpecies.generate_variant(form, int(sp[3]), v)
			var acc: MeshAccum = (d["lods"] as Array)[0]["acc"]
			var sh: Dictionary = VegRender.shading_metrics(acc, float(d["height"]), str(f["atlas"]), sp[4], 0.5, 120)
			var bk: Dictionary = VegRender.shading_metrics(acc, float(d["height"]), str(f["atlas"]), sp[4], 0.5, 120, true)
			# Keep highlights green without returning to the yellow cast of
			# the warm scan. Linear RGB, normalised by green, under a white sun.
			var lit: Vector3 = sh["lit_rgb"]
			check(lit.x < 0.45 and lit.z > 0.16 and lit.z < 0.5, "%s v%d: lit leaf RGB/G %s" % [form, v, lit])
			check(float(sh["side"]) >= 0.3 and float(sh["side"]) <= 0.7, "%s v%d: shaded / lit side %.2f" % [form, v, sh["side"]])
			check(float(bk["side"]) >= 0.3 and float(bk["side"]) <= 0.8, "%s v%d backlit: shaded / lit %.2f" % [form, v, bk["side"]])
			check(float(sh["ratio"]) < 0.3, "%s v%d: mass-scale / crown-scale shading %.3f" % [form, v, sh["ratio"]])
			check(float(sh["crown"]) > 0.02, "%s v%d: a lit and a shaded side (crown spread %.3f)" % [form, v, sh["crown"]])
			var m: Dictionary = VegRender.crown_metrics(acc, float(d["height"]), str(f["atlas"]), 0.0, 120, false, 0.5)
			check(float(m["centre_fill"]) >= 0.7, "%s v%d: centre of the crown filled (%.2f)" % [form, v, m["centre_fill"]])
	var inc: String = FileAccess.get_file_as_string("res://materials/foliage_inc.gdshaderinc")
	var cn: String = inc.substr(inc.find("if (v_cn > 0.5) {"), 400)
	check(cn.contains("rough = 1.0;") and cn.contains("spec = 0.0;"), "crown-shaded quads are matte")



## At High (headless CPU render, VegRender.crown_metrics, 4 variants, side
## and from below): no pixel of the crown is core geometry, the crown is full
## (fill >= 0.7: sky through it under 30 %), and limbs disappear into the
## foliage (of the wood in the crown's rows at most 40 % stays visible; main
## 2b85abd: 0.39-0.72, cores 0.10-0.41 of the crown, fill 0.43-0.72).
func test_crown_full_at_high_no_core_limbs_hidden() -> void:
	for form: String in CLUSTERED:
		var f: Dictionary = VegetationMeshGen.form(form)
		var sp: Array = _spec_of(form)
		for v: int in VegetationMeshGen.VARIANTS:
			var d: Dictionary = VegetationSpecies.generate_variant(form, int(sp[3]), v)
			var acc: MeshAccum = (d["lods"] as Array)[0]["acc"]
			var m: Dictionary = VegRender.crown_metrics(acc, float(d["height"]), str(f["atlas"]), PI * 0.5 * (v % 2), 140, false, 0.5)
			check_eq(float(m["core_seen"]), 0.0, "%s v%d: no core geometry seen" % [form, v])
			check(1.0 - float(m["gaps"]) >= 0.7, "%s v%d: crown fill at High %.2f" % [form, v, 1.0 - float(m["gaps"])])
			check(float(m["limb_visible"]) <= 0.4, "%s v%d: limbs visible %.2f" % [form, v, m["limb_visible"]])
		var d0: Dictionary = VegetationSpecies.generate_variant(form, int(sp[3]), 0)
		var mb: Dictionary = VegRender.crown_metrics((d0["lods"] as Array)[0]["acc"], float(d0["height"]), str(f["atlas"]), 0.0, 140, true, 0.5)
		check_eq(float(mb["core_seen"]), 0.0, "%s from below: no core geometry" % form)
		check(1.0 - float(mb["gaps"]) >= 0.6, "%s from below: fill %.2f" % [form, 1.0 - float(mb["gaps"])])


## Believable proportions per species (all variants): crown base (lowest
## foliage) and crown width as fractions of the height. Open-grown oak: low,
## wide crown; tropical: a wide umbrella on a tall bole; birch and alder narrow.
const PROPORTIONS: Dictionary = {"oak": [0.08, 0.3, 0.72, 1.2], "beech": [0.14, 0.35, 0.5, 0.85], "birch": [0.18, 0.42, 0.4, 0.8],
	"alder": [0.12, 0.32, 0.38, 0.72], "tropical": [0.32, 0.55, 0.62, 1.0]}


func test_crown_proportions_per_species() -> void:
	for form: String in PROPORTIONS:
		var f: Dictionary = VegetationMeshGen.form(form)
		var lim: Array = PROPORTIONS[form]
		for v: int in VegetationMeshGen.VARIANTS:
			var sk: Dictionary = VegetationMeshGen.skeleton(f, VegetationSpecies.variant_seed(int(_spec_of(form)[3]), v), v)
			var H: float = float(sk["height"])
			var base: float = float(VegetationMeshGen.envelope(sk)["lo"]) / H
			var w: float = 0.0
			for c: Array in sk["cards"]:
				var tip: Vector3 = (c[0] as Vector3) + (c[1] as Vector3).normalized() * float(c[3])
				w = maxf(w, maxf(Vector2(tip.x, tip.z).length(), Vector2((c[0] as Vector3).x, (c[0] as Vector3).z).length()))
			var wr: float = w * 2.0 * 0.9 / H   # card tips reach past the masses
			check(base >= float(lim[0]) and base <= float(lim[1]), "%s v%d crown base %.2f H in %.2f-%.2f" % [form, v, base, lim[0], lim[1]])
			check(wr >= float(lim[2]) and wr <= float(lim[3]), "%s v%d crown width %.2f H in %.2f-%.2f" % [form, v, wr, lim[2], lim[3]])


## Branching shows: decurrent forms (oak, beech, tropical) end the trunk at a
## fork between a quarter and 0.6 of the height, where at least three heavy
## scaffold limbs (radius at least a third of the trunk's there) start;
## excurrent forms (birch, alder) carry lateral limbs up the whole stem.
func test_trunk_divides_into_heavy_limbs() -> void:
	for form: String in CLUSTERED:
		var f: Dictionary = VegetationMeshGen.form(form)
		var sk: Dictionary = VegetationMeshGen.skeleton(f, 101, 0)
		var H: float = float(sk["height"])
		var trunk: Array = (sk["limbs"] as Array)[0]
		var tp: PackedVector3Array = trunk[0]
		var tr: PackedFloat32Array = trunk[1]
		var top: Vector3 = tp[tp.size() - 1]
		var r_top: float = tr[tr.size() - 1]
		var heavy: int = 0
		var lateral: int = 0
		for l: Array in sk["limbs"]:
			if int(l[4]) != 1:
				continue
			var lp: PackedVector3Array = l[0]
			var lr: PackedFloat32Array = l[1]
			if lp[0].distance_to(top) < 0.8 and lr[0] >= r_top * 0.33:
				heavy += 1
			else:
				lateral += 1
		if float(f["fork"]) > 0.0:
			check(top.y > H * 0.25 and top.y < H * 0.6, "%s forks at %.2f H" % [form, top.y / H])
			check(heavy >= 3, "%s: %d heavy limbs at the fork" % [form, heavy])
		else:
			check(top.y > H * 0.85, "%s: the stem runs to the top (%.2f H)" % [form, top.y / H])
			check(lateral >= 10, "%s: %d lateral limbs up the stem" % [form, lateral])


## The two atlases added for the clustered crowns are dense where they must
## be (beech clusters cover over half of their outline) and every source of
## the texture build is pinned by URL and SHA-256.
func test_leaf_cluster_atlas_dense_and_sources_pinned() -> void:
	var twig_cov: float = 0.0
	for sp: Dictionary in VegetationAssets.sprites("beech_leaves"):
		if sp["kind"] == "twig":
			twig_cov = maxf(twig_cov, float(sp["coverage"]))
	check(twig_cov > 0.5, "beech twig clusters cover %.2f of their outline" % twig_cov)
	check(VegetationMeshGen.form("palm")["atlas"] == "palm_fronds", "palm uses the frond scan")
	check_eq(str(VegetationMeshGen.form("hazel")["atlas"]), "beech_leaves", "hazel uses the dense beech-type sprays")
	var cells: Array[Dictionary] = VegetationAssets.sprites("leaf_clusters")
	check_eq(cells.size(), 4, "leaf-cluster cells: oak, beech-type, birch, tropical")
	for c: Dictionary in cells:
		check(float(c["coverage"]) > 0.65, "leaf-cluster cell covers %.2f of its outline" % float(c["coverage"]))
	for form: String in CLUSTERED:
		check_eq(str(VegetationMeshGen.form(form)["atlas"]), "leaf_clusters", "%s uses the leaf-cluster cells" % form)
	var py: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../tools/veg_textures/build.py"))
	if py == "":
		skip("tools/ not readable from the game directory")
		return
	var block: String = py.substr(py.find("SOURCES = {"), py.find("\n}\n", py.find("SOURCES = {")) - py.find("SOURCES = {"))
	var n: int = 0
	var rx := RegEx.create_from_string("\\(f?\"([^\"]+)\", \"([0-9a-f]{64})\"")
	for m: RegExMatch in rx.search_all(block):
		n += 1
	check(n >= 22, "every texture source pinned by URL + SHA-256 (%d)" % n)
	check(block.contains("LeafSet001") and block.contains("island_tree_01"), "the new sources are listed")


func _spec_of(form: String) -> Array:
	for sp: Array in VegetationLibrary.SPECS:
		if str(sp[2]) == form:
			return sp
	return []
