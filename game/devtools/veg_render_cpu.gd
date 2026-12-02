extends SceneTree
## Dev tool, headless (no window, no GPU): renders tree specimens with the CPU
## rasteriser (tests/veg_render.gd) to PNG, to judge crown shapes, branching
## and foliage masses without a windowed launch. Not the game's lighting.
##   lineup        every tree and shrub species, variant 0, LOD0, side by side
##   lineup1       the same at LOD1
##   var_<form>    the four variants of one form, LOD0
##   one_<form>    variant 0 of one form, close (LOD0)
##   <view>@winter leafless (deciduous cards and cores dropped)
## Env: VEG_RENDER_KEEP=0.5 draws the LOD0 crown cards High keeps (veg_crown);
## VEG_RENDER_NOCORE=1 leaves the crown cores out (diagnosis).
## Usage: Godot --headless --path game -s res://devtools/veg_render_cpu.gd -- <out_dir> [views,...] [width]

var out_dir: String = "user://veg_render_cpu"
var width: int = 960


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var views: PackedStringArray = ["lineup"] if args.size() < 2 else args[1].split(",")
	if args.size() > 2:
		width = int(args[2])
	DirAccess.make_dir_recursive_absolute(out_dir)
	VegetationSpecies.prepare_assets()
	for vv: String in views:
		var t0: int = Time.get_ticks_msec()
		var v: String = vv.get_slice("@", 0)
		var leaf: float = 0.0 if vv.ends_with("@winter") else 1.0
		var img: Image = _render(v, leaf)
		if img != null:
			img.save_png(out_dir.path_join("cpu_%s.png" % vv.replace("@", "_")))
			print("saved %s (%d ms)" % [vv, Time.get_ticks_msec() - t0])
	quit()


func _spec(form: String) -> Array:
	for sp: Array in VegetationLibrary.SPECS:
		if str(sp[2]) == form:
			return sp
	return []


## [[form, variant, lod, x]] laid out along x; returns the scene's width.
func _layout(forms: Array, variants: Array, lod: int) -> Array:
	var out: Array = []
	var x: float = 0.0
	for form: String in forms:
		for v: int in variants:
			var f: Dictionary = VegetationMeshGen.form(form)
			var r: float = maxf(float(f["crown_r"]) * 1.1, 1.0)
			x += r
			out.append([form, v, lod, x])
			x += r + 1.5
	return [out, x]


func _render(v: String, leaf: float) -> Image:
	var items: Array
	var span: float
	var h: int = int(width * 9 / 16)
	var cam_pos: Vector3
	var target: Vector3
	if v == "lineup" or v == "lineup1":
		var l: Array = _layout(Array(VegetationMeshGen.FORMS), [0], 1 if v == "lineup1" else 0)
		items = l[0]
		span = l[1]
		cam_pos = Vector3(span * 0.5, 8.0, span * 0.66)
		target = Vector3(span * 0.5, 12.0, 0.0)
	elif v.begins_with("var_") or v.begins_with("one_"):
		var form: String = v.substr(4)
		var l: Array = _layout([form], [0, 1, 2, 3] if v.begins_with("var_") else [0], 0)
		items = l[0]
		span = l[1]
		var fh: float = float(VegetationMeshGen.form(form)["height"])
		var d: float = maxf(fh * 1.25, span * 0.95)
		cam_pos = Vector3(span * 0.5, fh * 0.3, d)
		target = Vector3(span * 0.5, fh * 0.45, 0.0)
	else:
		return null
	var vr := VegRender.new(width, h, cam_pos, target, 50.0)
	vr.skip_core = OS.get_environment("VEG_RENDER_NOCORE") == "1"
	if OS.get_environment("VEG_RENDER_KEEP") != "":
		vr.crown_keep = float(OS.get_environment("VEG_RENDER_KEEP"))
	for it: Array in items:
		var form: String = it[0]
		var sp: Array = _spec(form)
		var f: Dictionary = VegetationMeshGen.form(form)
		var d: Dictionary = VegetationSpecies.generate_variant(form, int(sp[3]), int(it[1]))
		var acc: MeshAccum = (d["lods"] as Array)[int(it[2])]["acc"]
		var dec: bool = int(sp[1]) != VegetationMeshGen.KIND_CONIFER
		vr.add(acc, Transform3D(Basis.IDENTITY, Vector3(float(it[3]), 0.0, 0.0)), sp[4], str(f["atlas"]), str(f["bark"]), leaf, dec)
	return vr.image()
