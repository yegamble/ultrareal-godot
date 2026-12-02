extends SceneTree
## Dev tool (vegetation budgets): generates the built-in species library and
## prints, per species and shape variant, triangles and cards per LOD, the
## merged LOD1 / shadow hull sizes, generation time, and (with "coverage") the
## crown coverage metric of VegCoverage (fraction of crown pixels whose first
## hit is foliage, from above and from the side).
## Usage: Godot --headless --path game -s res://devtools/veg_stats.gd -- [coverage] [species,...]


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var cov: bool = args.has("coverage")
	var only: PackedStringArray = []
	for a: String in args:
		if a != "coverage":
			only = a.split(",")
	var t0: int = Time.get_ticks_usec()
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	print("library %s in %.0f ms (%d species x %d variants)" % [VegetationLibrary.last_source, (Time.get_ticks_usec() - t0) * 0.001, lib.size() - 1, VegetationMeshGen.VARIANTS])
	for s: VegetationSpecies in lib:
		if s.kind == VegetationMeshGen.KIND_GRASS:
			continue
		if not only.is_empty() and not only.has(s.name.get_slice("_", s.name.get_slice_count("_") - 1)) and not only.has(s.name):
			continue
		var line: String = "%-20s h %4.1f r %4.1f |" % [s.name, s.height, s.crown_radius]
		for v: int in s.variant_stats.size():
			var st: Array = s.variant_stats[v]
			line += " v%d %5d/%4d (%3d/%3d c, %3.0f ms)" % [v, st[0]["tris"], st[1]["tris"], st[0]["cards"], st[1]["cards"], float(st[0]["ms"]) + float(st[1]["ms"])]
		line += " | lod1_all %d hull %d" % [_tris(s.lod1_all), _tris(s.shadow_mesh)]
		print(line)
		if cov:
			var form: String = str(VegetationLibrary.SPECS[_spec_index(s.id)][2])
			var c: Dictionary = VegCoverage.measure(form, int(VegetationLibrary.SPECS[_spec_index(s.id)][3]), 0)
			print("    coverage v0 LOD0: top %.2f side %.2f (fill top %.2f side %.2f)  LOD1: top %.2f side %.2f" % [c["top"], c["side"], c["fill_top"], c["fill_side"], c["top1"], c["side1"]])
	quit()


static func _spec_index(id: int) -> int:
	for i: int in VegetationLibrary.SPECS.size():
		if int(VegetationLibrary.SPECS[i][0]) == id:
			return i
	return 0


static func _tris(m: ArrayMesh) -> int:
	if m == null:
		return 0
	var t: int = 0
	for i: int in m.get_surface_count():
		t += (m.surface_get_arrays(i)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return t
