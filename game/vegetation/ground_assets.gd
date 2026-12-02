class_name GroundAssets
extends RefCounted
## Photo-scanned ground textures (CC0, see assets/LICENSES.md), built offline
## by tools/veg_textures/build_ground.py into assets/ground/:
##   ground cover atlas: 8 side-view sprites (512 x 256 cells, 2 x 4) at one
##   physical scale (card_m metres per cell), green and dry albedo (DXT5,
##   coverage-preserving alpha mips); cells 0-3 grass clumps,
##   4 daisies, 5 yellow flowers, 6 low broadleaf herbs, 7 fern;
##   tileable ground: meadow (grass turf, albedo only), leaf litter, needle
##   litter (albedo + normal), each
##   with its tile size and mean colour.

const DIR: String = "res://assets/ground/"
const CELL_GRASS: Array[int] = [0, 1, 2, 3]
const CELL_DAISIES: int = 4
const CELL_YELLOW: int = 5
const CELL_HERBS: int = 6
const CELL_FERN: int = 7
const CELLS: int = 8

static var _doc: Dictionary = {}
static var _tex: Dictionary = {}


static func doc() -> Dictionary:
	if _doc.is_empty():
		var j: JSON = load(DIR + "ground.json")
		if j != null and j.data is Dictionary:
			_doc = j.data
	return _doc


static func texture(file: String) -> Texture2D:
	if not _tex.has(file):
		_tex[file] = load(DIR + file)
	return _tex[file]


static func cover() -> Dictionary:
	return doc()["cover"]


static func ground(name: String) -> Dictionary:
	return doc()["ground"][name]


## Physical card size (m): (width, height) of one atlas cell.
static func card_m() -> Vector2:
	var c: Array = cover()["card_m"]
	return Vector2(float(c[0]), float(c[1]))


## Mean colour of a tileable ground texture as an sRGB Color.
static func mean_color(name: String) -> Color:
	var m: Array = ground(name)["mean_srgb"]
	return Color(float(m[0]), float(m[1]), float(m[2]))


## Every file the manifest references (tests).
static func files() -> PackedStringArray:
	var out := PackedStringArray()
	var c: Dictionary = cover()
	out.append(str(c["albedo"]))
	out.append(str(c["albedo_dry"]))
	for k: String in ["meadow", "leaf_litter", "needle_litter"]:
		out.append(str(ground(k)["albedo"]))
		if ground(k).has("normal"):
			out.append(str(ground(k)["normal"]))
	return out


## Sets the terrain shader's scanned-ground inputs on [param m].
static func apply_terrain(m: ShaderMaterial) -> void:
	for k: String in ["meadow", "leaf_litter", "needle_litter"]:
		var g: Dictionary = ground(k)
		m.set_shader_parameter(k + "_albedo", texture(str(g["albedo"])))
		if g.has("normal"):
			m.set_shader_parameter(k + "_normal", texture(str(g["normal"])))
		m.set_shader_parameter(k + "_tile", float(g["tile_m"]))
		m.set_shader_parameter(k + "_mean", mean_color(k))
	# Grass ground matches the grass cards standing on it (hue and
	# brightness), so the meadow continues seamlessly where the cards end:
	# tint = card colour / turf scan colour (linear), passed as sRGB.
	var card: Color = GroundCover.card_mean_linear()
	var turf: Color = mean_color("meadow").srgb_to_linear()
	var t := Color(card.r / turf.r, card.g / turf.g, card.b / turf.b)
	m.set_shader_parameter("meadow_tint", t.linear_to_srgb())
	m.set_shader_parameter("lawn_tint", (t * 0.92).linear_to_srgb())
