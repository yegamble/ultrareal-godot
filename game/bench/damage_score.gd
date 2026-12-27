class_name DamageScore
extends RefCounted
## Scores how damage reads on a wall by comparing two captures of the same
## wall, camera and light: intact and damaged (bench/damage_preview.gd).
##
## pale: share of the wall that became clearly lighter than the intact wall.
##   Large pale areas are what reads as white camouflage paint; real breaks
##   are mostly darker (shadowed recesses, raw substrate, dust).
## dark: share that became clearly darker (cracks, holes, exposed substrate).
## changed: pale + dark, i.e. how visible the damage is at all.

## Display-referred luma step (0..1) that counts as a clear change.
const STEP: float = 0.06
## Captures are compared at this width, about 1 cm per pixel of the 3.6 m
## panel, so patches count and pixel noise in the bump detail does not.
const WIDTH: int = 400


static func luma(img: Image) -> PackedFloat32Array:
	var s: Image = img.duplicate()
	s.clear_mipmaps()
	s.convert(Image.FORMAT_RGB8)
	if s.get_width() > WIDTH:
		s.resize(WIDTH, maxi(1, roundi(float(s.get_height()) * WIDTH / s.get_width())), Image.INTERPOLATE_LANCZOS)
	var d: PackedByteArray = s.get_data()
	var out := PackedFloat32Array()
	out.resize(s.get_width() * s.get_height())
	for i: int in out.size():
		out[i] = (0.2126 * d[i * 3] + 0.7152 * d[i * 3 + 1] + 0.0722 * d[i * 3 + 2]) / 255.0
	return out


static func compare(intact: Image, damaged: Image) -> Dictionary:
	var a: PackedFloat32Array = luma(intact)
	var b: PackedFloat32Array = luma(damaged)
	if a.is_empty() or a.size() != b.size():
		return {}
	var pale: int = 0
	var dark: int = 0
	for i: int in a.size():
		var d: float = b[i] - a[i]
		if d > STEP:
			pale += 1
		elif d < -STEP:
			dark += 1
	var n: float = float(a.size())
	return {"pale": pale / n, "dark": dark / n, "changed": (pale + dark) / n}


## Problems with one finish's scores, ordered by rising damage. Empty = pass.
static func problems(name: String, levels: Array[Dictionary], max_pale: float, min_changed: float) -> PackedStringArray:
	var out := PackedStringArray()
	var last: float = 0.0
	for s: Dictionary in levels:
		var label: String = "%s at %d %%" % [name, roundi(float(s["damage"]) * 100.0)]
		if float(s["pale"]) > max_pale:
			out.append("%s: %.1f %% of the wall turned pale (limit %.1f %%)" % [label, s["pale"] * 100.0, max_pale * 100.0])
		if float(s["changed"]) <= last:
			out.append("%s: damage is no more visible than at the level below" % label)
		last = s["changed"]
	if last < min_changed:
		out.append("%s: only %.1f %% of the wall changed at the highest level (at least %.1f %%)" % [name, last * 100.0, min_changed * 100.0])
	return out
