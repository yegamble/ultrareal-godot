extends TestCase
## Submission cost of the live near tier. Compare each retained triangle
## against the shader's card selection, including after a quality switch.


func _visible_indices(arr: Array, keep: float) -> PackedInt32Array:
	var indices: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var flags: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var result := PackedInt32Array()
	for i: int in indices:
		var uv: Vector2 = flags[i]
		var part: float = uv.x - 4.0 * floorf(uv.x * 0.25 + 0.01)
		if part > 0.5 and part < 1.5:
			var y: float = fmod(uv.y, 4.0)
			if y >= 2.0 and fmod((y - 2.0) * 17.31, 1.0) >= keep:
				continue
		result.append(i)
	return result


func _referenced(indices: PackedInt32Array) -> int:
	var seen: Dictionary = {}
	for i: int in indices:
		seen[i] = true
	return seen.size()


func test_compact_crown_submission() -> void:
	var vs := VegetationSystem.new()
	add(vs)
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	var cached: Array[VegetationSpecies] = VegetationLibrary.create_default()
	check_eq(VegetationLibrary.last_source, "cache", "exercise cached merged arrays too")
	var total: int = 0
	var retained: int = 0
	var full_vertices: int = 0
	var light_vertices: int = 0
	var nv: int = 0
	for sp: Array in VegetationLibrary.SPECS:
		if int(VegetationMeshGen.form(sp[2])["quads"]) == 0:
			continue
		var s: VegetationSpecies = lib[int(sp[0])]
		var alias: VegetationSpecies = s.alias(s.id + 100, s.name, 1.0)
		vs.crown_keep = 0.4
		vs.register_species(alias)
		var ref: VegetationSpecies = cached[s.id]
		for v: int in s.variant_lods.size():
			var mesh: ArrayMesh = s.variant_lods[v][0]
			var rid: RID = mesh.get_rid()
			var full: Array = (ref.variant_lods[v][0] as ArrayMesh).surface_get_arrays(0)
			var light: Array = mesh.surface_get_arrays(0)
			var indices: PackedInt32Array = light[Mesh.ARRAY_INDEX]
			var original: PackedInt32Array = full[Mesh.ARRAY_INDEX]
			total += original.size() / 3
			retained += indices.size() / 3
			full_vertices += _referenced(original)
			light_vertices += _referenced(indices)
			nv += 1
			check(indices.size() < original.size(), "%s v%d submits fewer triangles" % [s.name, v])
			for keep: float in [0.4, 0.45, 0.5]:
				check(_visible_indices(light, keep) == _visible_indices(full, keep), "%s v%d same visible indices at %.2f" % [s.name, v, keep])
			for keep: float in [0.45, 0.5, 0.65, 1.0, 0.4]:
				vs.crown_keep = keep
				vs._apply_crown(s)
				var a: Array = mesh.surface_get_arrays(0)
				check(a[Mesh.ARRAY_INDEX] == (indices if keep <= 0.5 else original), "live index switch")
				check(a[Mesh.ARRAY_VERTEX] == full[Mesh.ARRAY_VERTEX] and a[Mesh.ARRAY_TEX_UV2] == full[Mesh.ARRAY_TEX_UV2], "variant and vertex data unchanged")
				check_eq(mesh.get_rid(), rid, "keep live RID")
				check_eq(mesh.surface_get_material(0), s.leaf_material, "keep shared material")
			var lod1: ArrayMesh = s.variant_lods[v][1]
			check_eq(lod1.surface_get_array_index_len(0), (ref.variant_lods[v][1] as ArrayMesh).surface_get_array_index_len(0), "LOD1 unchanged")
		ref.set_crown_keep(0.5)
		for v: int in s.variant_lods.size():
			check((s.variant_lods[v][0] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX] == (ref.variant_lods[v][0] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX], "cached compact indices match")
	print("    %d clustered variants, %d -> %d submitted triangles, %d -> %d referenced vertices at Low to High" % [nv, total, retained, full_vertices, light_vertices])
	check(light_vertices < full_vertices * 0.9, "at least 10 percent fewer referenced vertices")
	check(nv > 0 and retained < total * 0.9, "at least 10 percent fewer submitted triangles")
