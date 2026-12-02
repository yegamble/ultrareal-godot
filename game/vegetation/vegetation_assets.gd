class_name VegetationAssets
extends RefCounted
## Photo-scanned vegetation textures (CC0, see assets/LICENSES.md) and their
## atlas metadata, built offline by tools/veg_textures/build.py:
##   foliage atlases (DXT5 albedo + alpha with coverage-preserving mips, DXT1
##   normal) of one branch and two twig sprites per species, at real size;
##   tileable bark (DXT1 albedo + normal) with its physical tile size.
## A sprite: {"polygon_m": PackedVector2Array (card outline in metres, origin
## at the stem base, +y towards the tip), "polygon_uv": PackedVector2Array,
## "length_m": float (stem base to tip), "coverage": float, "kind": "branch"
## (a whole leafy / needled branch, ~1.6-2 m) or "twig" (~0.6-0.9 m)}.

const DIR: String = "res://assets/vegetation/"



static var _doc: Dictionary = {}
static var _tex: Dictionary = {}
static var _sprites: Dictionary = {}


static func doc() -> Dictionary:
	if _doc.is_empty():
		var j: JSON = load(DIR + "atlases.json")
		if j != null and j.data is Dictionary:
			_doc = j.data
	return _doc


static func texture(file: String) -> Texture2D:
	if not _tex.has(file):
		_tex[file] = load(DIR + file)
	return _tex[file]


static func atlas_albedo(atlas: String) -> Texture2D:
	return texture(str(doc()["atlases"][atlas]["albedo"]))


static func atlas_normal(atlas: String) -> Texture2D:
	return texture(str(doc()["atlases"][atlas]["normal"]))


static func bark_albedo(bark: String) -> Texture2D:
	return texture(str(doc()["bark"][bark]["albedo"]))


static func bark_normal(bark: String) -> Texture2D:
	return texture(str(doc()["bark"][bark]["normal"]))


## Physical size (metres) of one bark texture tile: (around, along).
static func bark_tile_m(bark: String) -> Vector2:
	var t: Array = doc()["bark"][bark]["tile_m"]
	return Vector2(float(t[0]), float(t[1]))


static func sprites(atlas: String) -> Array[Dictionary]:
	if _sprites.has(atlas):
		return _sprites[atlas]
	var out: Array[Dictionary] = []
	for e: Variant in doc()["atlases"][atlas]["sprites"]:
		var d: Dictionary = e
		var pm := PackedVector2Array()
		for p: Variant in d["polygon_m"]:
			pm.append(Vector2(float(p[0]), float(p[1])))
		var pu := PackedVector2Array()
		for p: Variant in d["polygon_uv"]:
			pu.append(Vector2(float(p[0]), float(p[1])))
		out.append({"polygon_m": pm, "polygon_uv": pu, "length_m": float(d["length_m"]), "coverage": float(d["coverage_in_polygon"]), "kind": str(d.get("kind", "twig"))})
	_sprites[atlas] = out
	return out
