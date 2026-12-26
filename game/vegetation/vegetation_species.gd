class_name VegetationSpecies
extends RefCounted
## One vegetation species: generated LOD meshes, impostor, shadow proxy,
## materials and the physical proxy used for near collision.
##
## Trees and bushes draw bark and foliage as ONE surface with one material
## (foliage.gdshader, the part chosen per vertex): one draw per pass
## instead of two. [member bark_material] and [member leaf_material] are that
## same material. [member shadow_mesh] is a closed, opaque low-poly hull of the
## LOD1 crown and trunk that casts the shadow of mid-distance trees (LOD1
## itself casts none).

const FOLIAGE_SHADER: Shader = preload("res://materials/foliage.gdshader")
const IMPOSTOR_SHADER: Shader = preload("res://materials/foliage_impostor.gdshader")
const GRASS_SHADER: Shader = preload("res://materials/foliage_grass.gdshader")
const PROXY_SHADER: Shader = preload("res://materials/shadow_proxy.gdshader")
const CROWN_BACKLIGHT_COLOR := Color(0.75, 0.85, 0.35)
const CROWN_TRANSLUCENCY: float = 0.5

var id: int = 0
var name: String = ""
var kind: int = VegetationMeshGen.KIND_BROADLEAF
var lods: Array[ArrayMesh] = []     # index = LOD (0 full, 1 reduced) of variant 0
## Per shape variant: [LOD0, LOD1] meshes (trees and shrubs; empty for grass).
var variant_lods: Array = []
## Generation stats per variant and LOD.
var variant_stats: Array = []
var impostor: ArrayMesh             # the unit camera-facing quad shared by every species, null for grass
var impostor_material: ShaderMaterial   # the shared impostor material (one atlas)
## Impostors of every species are one MultiMesh per chunk: one material, two
## texture atlases (albedo; normal + crown AO) of IMPOSTOR_GRID cells; each
## variant has IMPOSTOR_FRAMES cells (side view, IMPOSTOR_ELEV up), cell =
## (slot * VARIANTS + variant) * 2 + frame. The unit quad is scaled per
## instance by [member impostor_size] (crown width, height; mesh units, incl.
## the cell margin) and centred at [member impostor_cy] above the ground;
## INSTANCE_CUSTOM.w = slot * VARIANTS + variant + 1 (+512 deciduous, +1024 crown-shaded).
var impostor_slot: int = -1
var impostor_size := Vector2.ONE
var impostor_cy: float = 0.5
var impostor_deciduous: bool = false
var impostor_crown: bool = false
var bark_material: ShaderMaterial
var leaf_material: ShaderMaterial
var shadow_mesh: ArrayMesh          # opaque crown hull around every variant, null for grass
## Near shadow caster (trees within the LOD0 range): variant 0's LOD1 with half
## its cards and a slightly larger core (VegetationMeshGen.build_from lod 2).
var shadow_near_mesh: ArrayMesh
var height: float = 10.0
var crown_radius: float = 4.0
var trunk_radius: float = 0.3
var trunk_height: float = 6.0
var collides: bool = true
var casts_shadow_far: bool = false
## Multiplies the per-instance scale (maps a core species' height_m onto this
## generated mesh; 1 for the built-in ids).
var size_factor: float = 1.0
## Species sharing one generated mesh set share a group (the id of the base
## species): VegetationSystem draws a group with one MultiMesh per cell.
var group: int = 0
## Instances choose open-grown or closed-forest variants by crowding
## (forms with a closed crown base, e.g. spruce; see VegetationSystem).
var crowd_variants: bool = false
## Generation stats per LOD: {"tris", "cards", "card_min", "card_max", "ms"}.
var stats: Array[Dictionary] = []


## A tree or bush from a VegetationMeshGen form. [param look]: leaf_tint,
## leaf_tint_alt, bark_tint (Color, sRGB), bark_style (0 scanned, 1 birch,
## 2 smooth grey), backlight (Color), stiffness, translucency, core_tint.
## [param data]: [method generate] output (all variants), generated here
## when empty.
static func create_tree(species_id: int, species_name: String, kind: int, form_name: String, seed: int, look: Dictionary, data: Dictionary = {}) -> VegetationSpecies:
	if data.is_empty():
		prepare_assets()
		data = generate(form_name, seed)
	var s := VegetationSpecies.new()
	s.id = species_id
	s.group = species_id
	s.name = species_name
	s.kind = kind
	var f: Dictionary = VegetationMeshGen.form(form_name)
	var m := ShaderMaterial.new()
	m.shader = FOLIAGE_SHADER
	m.set_shader_parameter("leaf_albedo", VegetationAssets.atlas_albedo(str(f["atlas"])))
	m.set_shader_parameter("leaf_normal", VegetationAssets.atlas_normal(str(f["atlas"])))
	m.set_shader_parameter("bark_albedo", VegetationAssets.bark_albedo(str(f["bark"])))
	m.set_shader_parameter("bark_normal", VegetationAssets.bark_normal(str(f["bark"])))
	m.set_shader_parameter("bark_tile", VegetationAssets.bark_tile_m(str(f["bark"])))
	m.set_shader_parameter("leaf_tint", look.get("leaf_tint", Color.WHITE))
	m.set_shader_parameter("leaf_tint_alt", look.get("leaf_tint_alt", look.get("leaf_tint", Color.WHITE)))
	m.set_shader_parameter("core_tint", look.get("core_tint", Color(0.42, 0.46, 0.36)))
	m.set_shader_parameter("leaf_mean", twig_mean_color(str(f["atlas"])))
	m.set_shader_parameter("bark_tint", look.get("bark_tint", Color.WHITE))
	m.set_shader_parameter("bark_style", int(look.get("bark_style", 0)))
	m.set_shader_parameter("backlight_color", look.get("backlight", CROWN_BACKLIGHT_COLOR))
	m.set_shader_parameter("translucency", float(look.get("translucency", CROWN_TRANSLUCENCY)))
	m.set_shader_parameter("stiffness", float(look.get("stiffness", 1.0)))
	m.set_shader_parameter("crown_backlight", VegetationMeshGen.CROWN_BACKLIGHT)
	m.set_shader_parameter("crown_ao_floor", VegetationMeshGen.CROWN_AO_FLOOR)
	# Needles are narrower than the leaf scans. Preserve fine whorls
	# through mip filtering and the small impostor bake viewport.
	var needles: bool = str(f["foliage"]) in ["conifer", "tufts"]
	m.set_shader_parameter("alpha_cut", 0.34 if needles else 0.5)
	m.set_shader_parameter("detail_tex", NoiseLib.detail())
	s.bark_material = m
	s.leaf_material = m
	var variants: Array = data["variants"]
	var v0: Dictionary = variants[0]
	s.height = v0["height"]
	s.trunk_radius = v0["trunk_radius"]
	s.trunk_height = v0["trunk_height"]
	var all_leaves := MeshAccum.new()
	var y_lo: float = INF
	var y_hi: float = -INF
	for vi: int in variants.size():
		var vd: Dictionary = variants[vi]
		var meshes: Array[ArrayMesh] = []
		var vstats: Array[Dictionary] = []
		for lod: int in 2:
			var g: Dictionary = vd["lods"][lod]
			var acc: MeshAccum = g["acc"]
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, acc.to_arrays())
			mesh.surface_set_material(0, m)
			meshes.append(mesh)
			vstats.append({"tris": acc.tri_count(), "cards": g["cards"], "card_min": g["card_min"], "card_max": g["card_max"], "ms": g["ms"]})
			if lod == 0:
				if int(f["quads"]) > 0:
					s._crowns.append(Crown.new(mesh, acc))
				var aabb: AABB = mesh.get_aabb()
				s.crown_radius = maxf(s.crown_radius if vi > 0 else 0.0, maxf(maxf(absf(aabb.position.x), absf(aabb.end.x)), maxf(absf(aabb.position.z), absf(aabb.end.z))))
				y_lo = minf(y_lo, aabb.position.y)
				y_hi = maxf(y_hi, aabb.end.y)
		all_leaves.append(vd["lods"][1]["leaves"])
		s.variant_lods.append(meshes)
		s.variant_stats.append(vstats)
	s.lods = s.variant_lods[0]
	if v0.has("shadow"):
		s.shadow_near_mesh = ArrayMesh.new()
		s.shadow_near_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (v0["shadow"] as MeshAccum).to_arrays())
		s.shadow_near_mesh.surface_set_material(0, m)
	s.stats = s.variant_stats[0]
	m.set_shader_parameter("tree_height", s.height)
	# One crown hull per species, around every variant's LOD1 foliage (a
	# coarse shadow caster; per-variant hulls cost vertex work for nothing).
	s.shadow_mesh = _proxy_mesh(shadow_hull(all_leaves, s.trunk_radius))
	s.collides = s.trunk_radius > 0.05
	s.crowd_variants = float(f["crown_base_closed"]) >= 0.0 and variants.size() >= 4
	s.impostor_material = impostor_shared_material()
	s.impostor = impostor_unit_mesh()
	s.impostor_size = Vector2(s.crown_radius * 2.0, y_hi - y_lo) * IMPOSTOR_MARGIN
	s.impostor_cy = (y_lo + y_hi) * 0.5
	# Broadleaf trees and bushes follow the seasons (EnvSystem.seasons); conifers
	# (and evergreen shrubs, which are given KIND_CONIFER) stay green.
	var seasonal: float = 1.0 if kind == VegetationMeshGen.KIND_BROADLEAF or kind == VegetationMeshGen.KIND_BUSH else 0.0
	m.set_shader_parameter("deciduous", seasonal)
	s.impostor_deciduous = seasonal > 0.5
	s.impostor_crown = bool(f["v3"])
	return s


# Source arrays are shared by aliases and retained only for clustered
# crowns. The disk cache always contains the complete LOD0. Replacing the
# index stream on the same ArrayMesh keeps live MultiMesh RIDs valid.
class Crown:
	var mesh: ArrayMesh
	var source: MeshAccum
	var reduced := PackedInt32Array()
	var compact: bool = false

	func _init(full_mesh: ArrayMesh, acc: MeshAccum) -> void:
		mesh = full_mesh
		source = acc

	# Match foliage_inc.gdshaderinc. UV2.y has +8 on a cluster quad,
	# +4 on one-sided cards, +16 on crown shading and +2 on thinnable
	# cards. Flags and random are constant across each sprite.
	func _build_indices() -> void:
		var idx: PackedInt32Array = source.indices
		var flags: PackedVector2Array = source.uv2s
		reduced.resize(idx.size())
		var n: int = 0
		for i: int in range(0, idx.size(), 3):
			var uv: Vector2 = flags[idx[i]]
			if uv.y >= 10.0 and int(uv.x) % 4 == VegetationMeshGen.PART_LEAF:
				var y: float = fmod(uv.y, 4.0)
				if y >= 2.0:
					# Leave borderline float32 comparisons to the GPU.
					var rank: float = fmod((y - 2.0) * 17.31, 1.0)
					if rank > 0.50001 and rank < 0.99999:
						continue
			reduced[n] = idx[i]
			reduced[n + 1] = idx[i + 1]
			reduced[n + 2] = idx[i + 2]
			n += 3
		reduced.resize(n)

	func set_compact(enabled: bool) -> void:
		if compact == enabled:
			return
		compact = enabled
		if reduced.is_empty():
			_build_indices()
		var arr: Array = source.to_arrays()
		if enabled:
			arr[Mesh.ARRAY_INDEX] = reduced
		var mat: Material = mesh.surface_get_material(0)
		mesh.clear_surfaces()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, mat)


var _crowns: Array[Crown] = []
var _lod1_merged: ArrayMesh


## Low through High never draw the diagonal cluster cards. Omit their
## triangles entirely, preserving the shader for custom slider values.
func set_crown_keep(keep: float) -> void:
	leaf_material.set_shader_parameter("crown_keep", keep)
	for crown: Crown in _crowns:
		crown.set_compact(keep <= 0.5)


## Diagnosis (VegetationSystem.lod1_merged_variants): the LOD1 meshes of every
## variant in one mesh (UV2.x tags the variant; the shader keeps the
## instance's own, INSTANCE_CUSTOM.w = variant + 1). Built on first use.
func lod1_merged() -> ArrayMesh:
	if _lod1_merged == null and not variant_lods.is_empty():
		var acc := MeshAccum.new()
		acc.extra = true
		for v: Array in variant_lods:
			var a: Array = (v[1] as ArrayMesh).surface_get_arrays(0)
			acc.append(MeshAccum.from_dict({"v": a[Mesh.ARRAY_VERTEX], "n": a[Mesh.ARRAY_NORMAL], "uv": a[Mesh.ARRAY_TEX_UV], "c": a[Mesh.ARRAY_COLOR],
				"i": a[Mesh.ARRAY_INDEX], "x": true, "uv2": a[Mesh.ARRAY_TEX_UV2], "t": a[Mesh.ARRAY_TANGENT]}))
		_lod1_merged = ArrayMesh.new()
		_lod1_merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, acc.to_arrays())
		_lod1_merged.surface_set_material(0, leaf_material)
	return _lod1_merged


## Loads the atlas metadata and bark sizes [method generate] reads (main
## thread, before generating on workers: the caches are then read-only).
static func prepare_assets() -> void:
	for form_name: String in VegetationMeshGen.FORMS:
		var f: Dictionary = VegetationMeshGen.form(form_name)
		VegetationAssets.sprites(str(f["atlas"]))
		VegetationAssets.bark_tile_m(str(f["bark"]))


## Seed of a form's variant (variant 0 keeps the form's seed).
static func variant_seed(seed: int, variant: int) -> int:
	return seed + variant * 7919


## The mesh data of one variant of a tree form (plain data, safe on a
## worker): skeleton, then per LOD the merged bark + foliage accumulator.
static func generate_variant(form_name: String, seed: int, variant: int) -> Dictionary:
	var f: Dictionary = VegetationMeshGen.form(form_name)
	var sk: Dictionary = VegetationMeshGen.skeleton(f, variant_seed(seed, variant), variant)
	var lods: Array = []
	for lod: int in 2:
		var t0: int = Time.get_ticks_usec()
		var g: Dictionary = VegetationMeshGen.build_from(sk, f, lod)
		var acc: MeshAccum = MeshAccum.new()
		acc.extra = true
		# Core first: it writes depth early, so cards behind it fail the
		# depth test before their alpha-tested fragment work.
		acc.append(g["core"])
		acc.append(g["bark"])
		acc.append(g["leaves"])
		lods.append({"acc": acc, "leaves": g["leaves"], "cards": g["cards"], "card_min": g["card_min"], "card_max": g["card_max"], "ms": (Time.get_ticks_usec() - t0) * 0.001})
	var out: Dictionary = {"height": sk["height"], "trunk_radius": sk["trunk_radius"], "trunk_height": sk["trunk_height"], "lods": lods}
	if variant == 0:
		# The near shadow caster (cast for every variant of a cell).
		var gs: Dictionary = VegetationMeshGen.build_from(sk, f, 2)
		var sacc := MeshAccum.new()
		sacc.extra = true
		sacc.append(gs["core"])
		sacc.append(gs["bark"])
		sacc.append(gs["leaves"])
		out["shadow"] = sacc
	return out


## Every variant of a form: {"variants": [generate_variant(...) x VARIANTS]}.
static func generate(form_name: String, seed: int) -> Dictionary:
	var vs: Array = []
	for v: int in VegetationMeshGen.VARIANTS:
		vs.append(generate_variant(form_name, seed, v))
	return {"variants": vs}


## Worker entry: [method generate_variant] into out[0].
static func generate_job(out: Array, form_name: String, seed: int, variant: int) -> void:
	out.append(generate_variant(form_name, seed, variant))


## Grass clump (camera-following grass and the core's grass / fern / reed).
static func create_grass(species_id: int, species_name: String, seed: int, leaf_a: Color, leaf_b: Color, leaf_tex: Texture2D, stiffness: float = 1.0) -> VegetationSpecies:
	var s := VegetationSpecies.new()
	s.id = species_id
	s.group = species_id
	s.name = species_name
	s.kind = VegetationMeshGen.KIND_GRASS
	s.leaf_material = _mat(3, leaf_a, leaf_b, leaf_tex, stiffness)
	s.bark_material = s.leaf_material
	var g: Dictionary = VegetationMeshGen.grass_cards(seed)
	var leaves: MeshAccum = g["leaves"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, leaves.to_arrays())
	mesh.surface_set_material(0, s.leaf_material)
	s.lods.append(mesh)
	s.stats.append({"tris": leaves.tri_count(), "cards": 3, "card_min": 0.5, "card_max": 0.55, "ms": 0.0})
	s.height = g["height"]
	s.trunk_radius = 0.0
	s.trunk_height = 0.0
	s.crown_radius = 0.3
	s.leaf_material.set_shader_parameter("tree_height", s.height)
	s.leaf_material.set_shader_parameter("deciduous", 0.0)
	s.collides = false
	return s


## Opaque shadow caster for mid-distance trees: a lathe hull around the crown
## (8 sectors x 6 rings; each vertex at 72 % of the 85th-percentile radius of
## the foliage in its sector and height band) on a 4-sided trunk prism.
static func shadow_hull(leaves: MeshAccum, trunk_r: float) -> MeshAccum:
	const SECT: int = 8
	const RINGS: int = 6
	var lo: float = INF
	var hi: float = -INF
	for p: Vector3 in leaves.verts:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	var acc := MeshAccum.new()
	if leaves.verts.is_empty() or hi <= lo:
		return acc
	var bins: Array = []
	for i: int in RINGS * SECT:
		bins.append(PackedFloat32Array())
	for p: Vector3 in leaves.verts:
		var ring: int = clampi(roundi((p.y - lo) / (hi - lo) * (RINGS - 1)), 0, RINGS - 1)
		var sect: int = posmod(roundi(atan2(p.z, p.x) / TAU * SECT), SECT)
		var bin: PackedFloat32Array = bins[ring * SECT + sect]
		bin.append(Vector2(p.x, p.z).length())
		bins[ring * SECT + sect] = bin   # packed arrays in an Array are values (main filled copies: hulls were 0.1 m poles)
	var radius := PackedFloat32Array()
	for i: int in bins.size():
		var b: PackedFloat32Array = bins[i]
		if b.is_empty():
			radius.append(-1.0)
			continue
		b.sort()
		radius.append(b[mini(int(b.size() * 0.85), b.size() - 1)] * 0.72)
	# Empty bins take the mean of their ring (or a thin core).
	for ring: int in RINGS:
		var sum: float = 0.0
		var n: int = 0
		for sect: int in SECT:
			if radius[ring * SECT + sect] >= 0.0:
				sum += radius[ring * SECT + sect]
				n += 1
		for sect: int in SECT:
			if radius[ring * SECT + sect] < 0.0:
				radius[ring * SECT + sect] = sum / n * 0.7 if n > 0 else 0.1
	var col := Color(0.0, 0.0, 0.0, 1.0)
	var uv := Vector2.ZERO
	var ring_base: Array[int] = []
	for ring: int in RINGS:
		var y: float = lerpf(lo, hi, float(ring) / (RINGS - 1))
		ring_base.append(acc.vcount())
		for sect: int in SECT:
			var a: float = TAU * float(sect) / SECT
			var rr: float = radius[ring * SECT + sect] * (0.55 if ring == 0 or ring == RINGS - 1 else 1.0)
			acc.add_vertex(Vector3(cos(a) * rr, y, sin(a) * rr), Vector3(cos(a), 0.0, sin(a)), uv, col)
	for ring: int in RINGS - 1:
		for sect: int in SECT:
			var a0: int = ring_base[ring] + sect
			var a1: int = ring_base[ring] + (sect + 1) % SECT
			var b0: int = ring_base[ring + 1] + sect
			var b1: int = ring_base[ring + 1] + (sect + 1) % SECT
			acc.add_tri(a0, b1, a1)
			acc.add_tri(a0, b0, b1)
	for cap: int in 2:
		var ring: int = 0 if cap == 0 else RINGS - 1
		var c: int = acc.add_vertex(Vector3(0.0, lo if cap == 0 else hi, 0.0), Vector3.DOWN if cap == 0 else Vector3.UP, uv, col)
		for sect: int in SECT:
			acc.add_tri(c, ring_base[ring] + sect, ring_base[ring] + (sect + 1) % SECT)
	if trunk_r > 0.05:
		var top: float = lo + (hi - lo) * 0.2
		var tb: int = acc.vcount()
		for k: int in 4:
			var a: float = TAU * float(k) / 4.0
			var d := Vector3(cos(a), 0.0, sin(a))
			acc.add_vertex(d * trunk_r, d, uv, col)
			acc.add_vertex(d * trunk_r * 0.6 + Vector3(0.0, top, 0.0), d, uv, col)
		for k: int in 4:
			var i0: int = tb + k * 2
			var i1: int = tb + ((k + 1) % 4) * 2
			acc.add_tri(i0, i1, i1 + 1)
			acc.add_tri(i0, i1 + 1, i0 + 1)
	return acc


## One variant's hull as a mesh (tests, tools).
static func shadow_proxy(leaves: MeshAccum, trunk_r: float, _h: float = 0.0) -> ArrayMesh:
	return _proxy_mesh(shadow_hull(leaves, trunk_r))


static func _proxy_mesh(acc: MeshAccum) -> ArrayMesh:
	if acc.is_empty():
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, acc.to_arrays())
	var pm := ShaderMaterial.new()
	pm.shader = PROXY_SHADER
	mesh.surface_set_material(0, pm)
	return mesh


## Shallow copy sharing meshes/materials under another id (core species table).
func alias(new_id: int, new_name: String, factor: float, trunk_r: float = -1.0) -> VegetationSpecies:
	var a := VegetationSpecies.new()
	a.id = new_id
	a.name = new_name
	a.kind = kind
	a.lods = lods
	a.shadow_near_mesh = shadow_near_mesh
	a.variant_lods = variant_lods
	a._crowns = _crowns
	a.variant_stats = variant_stats
	a.crowd_variants = crowd_variants
	a.impostor = impostor
	a.impostor_material = impostor_material
	a.impostor_slot = impostor_slot
	a.impostor_size = impostor_size
	a.impostor_cy = impostor_cy
	a.impostor_deciduous = impostor_deciduous
	a.impostor_crown = impostor_crown
	a.bark_material = bark_material
	a.leaf_material = leaf_material
	a.shadow_mesh = shadow_mesh
	a.group = group
	a.stats = stats
	a.height = height * factor
	a.crown_radius = crown_radius * factor
	a.trunk_radius = trunk_r / maxf(factor, 1e-3) if trunk_r > 0.0 else trunk_radius
	a.trunk_height = trunk_height
	a.collides = collides
	a.size_factor = factor
	return a


static func _mat(part: int, a: Color, b: Color, tex: Texture2D, stiffness: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = IMPOSTOR_SHADER if part == 2 else GRASS_SHADER
	# Color, not Vector3: a Color on a source_color uniform is sRGB and the
	# engine converts it to linear; a Vector3 would be used as linear as is.
	m.set_shader_parameter("base_color", a)
	m.set_shader_parameter("alt_color", b)
	m.set_shader_parameter("stiffness", stiffness)
	m.set_shader_parameter("detail_tex", NoiseLib.detail())
	if tex != null:
		m.set_shader_parameter("albedo_tex", tex)
	return m


## The impostor quad: one unit square about the origin, facing +Z; the
## shader turns it to the camera (its custom AABB covers every turn).
static func _impostor_mesh(mat: Material) -> ArrayMesh:
	var acc := MeshAccum.new()
	acc.add_card(Vector3.ZERO, Vector3.RIGHT * 0.5, Vector3.UP * 0.5, Vector3.BACK, Color(0.6, 0.3, 0.0, 1.0))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, acc.to_arrays())
	mesh.surface_set_material(0, mat)
	# Turned to the camera about its centre: up to half its height plus its
	# width away in any direction, in instance units (tall, narrow crowns).
	mesh.custom_aabb = AABB(Vector3(-3.0, -1.5, -3.0), Vector3(6.0, 3.0, 6.0))
	return mesh


static var _fallback: ImageTexture
static var _twig_means: Dictionary = {}


## Mean colour (sRGB) of an atlas's leaves in its twig cells (right half),
## from a small mip: the crown core's base colour (a uniform: no texture
## fetch per core pixel).
static func twig_mean_color(atlas: String) -> Color:
	if _twig_means.has(atlas):
		return _twig_means[atlas]
	var c := Color(0.4, 0.5, 0.22)
	var tex: Texture2D = VegetationAssets.atlas_albedo(atlas)
	if tex != null:
		var img: Image = tex.get_image().duplicate()
		img.decompress()
		var lv: int = mini(3, img.get_mipmap_count())
		var w: int = maxi(img.get_width() >> lv, 1)
		var h: int = maxi(img.get_height() >> lv, 1)
		var off: int = img.get_mipmap_offset(lv)
		var d: PackedByteArray = img.get_data()
		var sum := Vector3.ZERO
		var n: int = 0
		for y: int in range(int(h * 0.1), int(h * 0.9)):
			for x: int in range(int(w * 0.55), int(w * 0.95)):
				var o: int = off + (y * w + x) * 4
				if d[o + 3] > 128:
					sum += Vector3(d[o], d[o + 1], d[o + 2])
					n += 1
		if n > 0:
			sum /= n * 255.0
			c = Color(sum.x, sum.y, sum.z)
	_twig_means[atlas] = c
	return c


## Soft crown silhouette used until (or instead of) a baked impostor (headless).
static func _fallback_impostor_tex() -> ImageTexture:
	if _fallback == null:
		var s: int = 64
		var img := Image.create(s, s, true, Image.FORMAT_RGBA8)
		for y: int in s:
			for x: int in s:
				var u: float = (x + 0.5) / s * 2.0 - 1.0
				var v: float = (y + 0.5) / s
				var crown: float = 1.0 - Vector2(u / 0.9, (v - 0.4) / 0.42).length()
				var trunk: float = 1.0 if absf(u) < 0.05 and v > 0.7 else 0.0
				var a: float = 1.0 if crown > 0.0 or trunk > 0.0 else 0.0
				img.set_pixel(x, y, Color(0.18, 0.26, 0.1, a) if trunk == 0.0 else Color(0.25, 0.2, 0.15, a))
		img.generate_mipmaps()
		_fallback = ImageTexture.create_from_image(img)
	return _fallback


## Atlas cells: 12 slots x 4 variants x 2 frames.
const IMPOSTOR_GRID := Vector2i(12, 8)
const IMPOSTOR_CELL: int = 128      # albedo cell (px)
const IMPOSTOR_NCELL: int = 64      # normal + AO cell (px; smooth, half resolution)
const IMPOSTOR_FRAMES: int = 2
## Elevation of frame 1 (rad, 40 degrees); the shader blends frame 0 (side)
## to frame 1 between 0 and this elevation.
const IMPOSTOR_ELEV: float = 0.6981317
## Empty border around the crown in a cell (no bleeding between cells).
const IMPOSTOR_MARGIN: float = 1.06
## Bake clear colours: the transparent texels' colour (what the mipmaps
## average with at the crown's edge): a dark crown green, a neutral normal.
const IMPOSTOR_CLEAR := Color(0.16, 0.2, 0.1)
const IMPOSTOR_NCLEAR := Color(0.5, 0.5, 0.6)
static var _imp_mat: ShaderMaterial
static var _imp_mesh: ArrayMesh
static var _imp_img: Image          # the albedo atlas without mipmaps (cells are blitted in)
static var _imp_nimg: Image         # the normal + AO atlas without mipmaps
static var _imp_tex: ImageTexture
static var _imp_ntex: ImageTexture
static var _imp_baked: Dictionary = {}   # slot -> true
## Main-thread time spent cutting, resizing and mipmapping baked cells (ms).
static var impostor_bake_cpu_ms: float = 0.0


## The impostor material every species shares (atlases of baked views;
## until a species is baked its cells hold a soft crown silhouette).
static func impostor_shared_material() -> ShaderMaterial:
	if _imp_mat == null:
		_imp_img = Image.create(IMPOSTOR_GRID.x * IMPOSTOR_CELL, IMPOSTOR_GRID.y * IMPOSTOR_CELL, false, Image.FORMAT_RGBA8)
		var fb: Image = _fallback_impostor_tex().get_image()
		fb.clear_mipmaps()
		fb.resize(IMPOSTOR_CELL, IMPOSTOR_CELL, Image.INTERPOLATE_BILINEAR)
		for cy: int in IMPOSTOR_GRID.y:
			for cx: int in IMPOSTOR_GRID.x:
				_imp_img.blit_rect(fb, Rect2i(0, 0, IMPOSTOR_CELL, IMPOSTOR_CELL), Vector2i(cx, cy) * IMPOSTOR_CELL)
		_imp_nimg = Image.create(IMPOSTOR_GRID.x * IMPOSTOR_NCELL, IMPOSTOR_GRID.y * IMPOSTOR_NCELL, false, Image.FORMAT_RGBA8)
		_imp_nimg.fill(Color(0.5, 0.5, 0.8, 1.0))
		_imp_tex = ImageTexture.create_from_image(_mipped(_imp_img))
		_imp_ntex = ImageTexture.create_from_image(_mipped(_imp_nimg))
		_imp_mat = _mat(2, Color.WHITE, Color.WHITE, null, 1.0)
		_imp_mat.set_shader_parameter("normal_tex", _imp_ntex)
		_imp_mat.set_shader_parameter("imp_albedo", _imp_tex)
		_imp_mat.set_shader_parameter("impostor_grid", Vector2(IMPOSTOR_GRID))
		_imp_mat.set_shader_parameter("frame_elev", IMPOSTOR_ELEV)
		_imp_mat.set_shader_parameter("alpha_cut", 0.45)
		_imp_mat.set_shader_parameter("backlight_color", CROWN_BACKLIGHT_COLOR)
		_imp_mat.set_shader_parameter("translucency", CROWN_TRANSLUCENCY)
		_imp_mat.set_shader_parameter("crown_backlight", VegetationMeshGen.CROWN_BACKLIGHT)
		_imp_mat.set_shader_parameter("crown_ao_floor", VegetationMeshGen.CROWN_AO_FLOOR)
	return _imp_mat


static func _mipped(img: Image) -> Image:
	var m: Image = img.duplicate()
	m.generate_mipmaps()
	return m


## Installs baked atlases (the impostor cache) and marks slots 0..n-1 baked.
static func impostor_set_atlases(albedo: Image, normal: Image, slots: int) -> void:
	impostor_shared_material()
	_imp_img = albedo
	_imp_nimg = normal
	_imp_tex.update(_mipped(_imp_img))
	_imp_ntex.update(_mipped(_imp_nimg))
	for i: int in slots:
		_imp_baked[i] = true


## Every slot below [param slots] is baked.
static func impostor_all_baked(slots: int) -> bool:
	for i: int in slots:
		if not _imp_baked.has(i):
			return false
	return true


## The impostor albedo atlas as baked (no mipmaps; tools).
static func impostor_atlas_image() -> Image:
	impostor_shared_material()
	return _imp_img


## The normal + AO atlas as baked (no mipmaps; tools).
static func impostor_normal_image() -> Image:
	impostor_shared_material()
	return _imp_nimg


## Mip [param level] of the impostor albedo atlas as uploaded (tools, tests).
static func impostor_atlas_mip(level: int) -> Image:
	impostor_shared_material()
	var img: Image = _imp_tex.get_image()
	var w: int = maxi(img.get_width() >> level, 1)
	var h: int = maxi(img.get_height() >> level, 1)
	var off: int = img.get_mipmap_offset(level)
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, img.get_data().slice(off, off + w * h * 4))


## The shared unit impostor quad.
static func impostor_unit_mesh() -> ArrayMesh:
	if _imp_mesh == null:
		_imp_mesh = _impostor_mesh(impostor_shared_material())
	return _imp_mesh


## INSTANCE_CUSTOM.w of an impostor instance of [param variant].
func impostor_custom_w(variant: int) -> float:
	return float(impostor_slot * VegetationMeshGen.VARIANTS + variant + 1
		+ (512 if impostor_deciduous else 0) + (1024 if impostor_crown else 0))


## Atlas cell of a variant's frame.
func impostor_cell(variant: int, frame: int) -> int:
	return (impostor_slot * VegetationMeshGen.VARIANTS + variant) * IMPOSTOR_FRAMES + frame


## Quad height of frame [param frame] (mesh units): the crown's bounding box
## tilted to the frame's elevation (what the shader sizes the quad to).
func impostor_frame_height(frame: int) -> float:
	var e: float = IMPOSTOR_ELEV * frame
	return impostor_size.y * cos(e) + impostor_size.x * sin(e)


## Renders the LOD1 of every variant from the side and from
## IMPOSTOR_ELEV up into the species' cells of the shared atlases: one
## unshaded viewport writes the albedo (the shader's bake_mode 1), another
## the view-space normal and crown AO (bake_mode 2). No wind or weather.
## Needs a rendering display (skipped headless).
func bake_impostor(tree: SceneTree, px: int = 112) -> void:
	if impostor == null or impostor_slot < 0 or DisplayServer.get_name() == "headless":
		return
	if _imp_baked.has(impostor_slot):
		return   # aliases share the slot: bake once
	_imp_baked[impostor_slot] = true
	var meshes: Array = variant_lods if not variant_lods.is_empty() else [lods]
	var nv: int = mini(meshes.size(), VegetationMeshGen.VARIANTS)
	var w: float = impostor_size.x
	var hq: Array[float] = []
	for k: int in IMPOSTOR_FRAMES:
		hq.append(impostor_frame_height(k))
	var big: float = maxf(w, maxf(hq[0], hq[1]))
	var ppm: float = float(px) / big       # pixels per metre
	var pitch: float = big * 1.3           # slot pitch (world): neighbours stay out of a cell
	var cols: int = nv
	var rows: int = IMPOSTOR_FRAMES
	var vps: Array[SubViewport] = []
	for pass_i: int in 2:
		var vp := SubViewport.new()
		vp.size = Vector2i(ceili(cols * pitch * ppm), ceili(rows * pitch * ppm))
		vp.transparent_bg = true
		vp.own_world_3d = true
		vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = IMPOSTOR_CLEAR if pass_i == 0 else IMPOSTOR_NCLEAR   # stored as given (codes)
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		var we := WorldEnvironment.new()
		we.environment = env
		vp.add_child(we)
		var mat: ShaderMaterial = leaf_material.duplicate()
		mat.set_shader_parameter("bake_mode", 1 + pass_i)
		mat.set_shader_parameter("deciduous", 0.0)   # summer crown (the impostor shader applies the season)
		mat.set_shader_parameter("crown_keep", 1.0)
		for v: int in nv:
			for k: int in rows:
				var mi := MeshInstance3D.new()
				# LOD1: what the impostor replaces at the switch (its grown shell
				# cards cover more of the dark core than LOD0's; matched colour).
				mi.mesh = (meshes[v] as Array)[mini(1, (meshes[v] as Array).size() - 1)]
				mi.material_override = mat
				var b := Basis(Vector3.RIGHT, IMPOSTOR_ELEV * k)
				var centre := Vector3((v + 0.5) * pitch - cols * pitch * 0.5, rows * pitch * 0.5 - (k + 0.5) * pitch, 0.0)
				mi.transform = Transform3D(b, centre - b * Vector3(0.0, impostor_cy, 0.0))
				vp.add_child(mi)
		var cam := Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.size = rows * pitch
		cam.position = Vector3(0.0, 0.0, big * 4.0)
		cam.near = 0.5
		cam.far = big * 8.0
		vp.add_child(cam)
		tree.root.add_child(vp)
		cam.make_current()
		vps.append(vp)
	for i: int in 3:
		await RenderingServer.frame_post_draw
	var imgs: Array[Image] = []
	for vp: SubViewport in vps:
		var img: Image = vp.get_texture().get_image()
		vp.queue_free()
		if img == null:
			return
		img.convert(Image.FORMAT_RGBA8)
		imgs.append(img)
	var t_cpu: int = Time.get_ticks_usec()
	var slot_px: float = pitch * ppm
	for v: int in nv:
		for k: int in rows:
			var cw: int = maxi(roundi(w * ppm), 4)
			var ch: int = maxi(roundi(hq[k] * ppm), 4)
			var x0: int = roundi((v + 0.5) * slot_px - cw * 0.5)
			var y0: int = roundi((k + 0.5) * slot_px - ch * 0.5)
			var ci: int = impostor_cell(v, k)
			var at := Vector2i(ci % IMPOSTOR_GRID.x, ci / IMPOSTOR_GRID.x)
			for pass_i: int in 2:
				var cell: Image = imgs[pass_i].get_region(Rect2i(x0, y0, cw, ch))
				cell.fix_alpha_edges()
				var n: int = IMPOSTOR_CELL if pass_i == 0 else IMPOSTOR_NCELL
				cell.resize(n, n, Image.INTERPOLATE_TRILINEAR)
				(_imp_img if pass_i == 0 else _imp_nimg).blit_rect(cell, Rect2i(0, 0, n, n), at * n)
	_imp_tex.update(_mipped(_imp_img))
	_imp_ntex.update(_mipped(_imp_nimg))
	impostor_bake_cpu_ms += (Time.get_ticks_usec() - t_cpu) * 0.001
