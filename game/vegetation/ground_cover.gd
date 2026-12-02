class_name GroundCover
extends RefCounted
## Ground cover drawn by [GrassField] (and the core's grass / fern / reed
## plants): one card mesh for every cell of the scanned ground-cover atlas
## ([GroundAssets]) and the rules of what grows where.
##
## Mesh: two crossed vertical cards, each drawn as the hexagon that encloses
## the opaque texels of every atlas cell (not the full rectangle: less
## alpha-tested overdraw), 8 triangles. The shader maps the card UVs into the
## instance's cell (INSTANCE_CUSTOM.w) and thins instances with distance.
## Normals lean up (80 % up, 20 % card) on both faces, so clumps shade like
## the ground they grow from.
##
## Rules ([method pick]): mown lawns get short even turf (a few daisies);
## natural grass ground gets knee-high meadow clumps with a few percent of
## flowers and broadleaf herbs; under a forest canopy grass thins and ferns
## and herbs take over where light reaches; dense canopy is mostly bare litter.

const SHADER: Shader = preload("res://materials/foliage_grass.gdshader")
## Wanted relative density falls from 1 at RANGE_FULL x radius to
## FAR_DENSITY at the radius; survivors grow up to FAR_GROWTH.
const RANGE_FULL: float = 0.22
const FAR_DENSITY: float = 0.19
const FAR_GROWTH: float = 1.6

static var _mesh: ArrayMesh
static var _mat: ShaderMaterial


## The shared card mesh (built once, material set).
static func mesh() -> ArrayMesh:
	if _mesh == null:
		_mesh = ArrayMesh.new()
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, card_arrays())
		_mesh.surface_set_material(0, material())
	return _mesh


static func material() -> ShaderMaterial:
	if _mat == null:
		var c: Dictionary = GroundAssets.cover()
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
		_mat.set_shader_parameter("cover_albedo", GroundAssets.texture(str(c["albedo"])))
		_mat.set_shader_parameter("cover_albedo_dry", GroundAssets.texture(str(c["albedo_dry"])))
		_mat.set_shader_parameter("detail_tex", NoiseLib.detail())
		# Per-instance tint range (sRGB multipliers on the scans).
		_mat.set_shader_parameter("base_color", Color(0.74, 0.86, 0.62))
		_mat.set_shader_parameter("alt_color", Color(0.86, 0.92, 0.66))
		_mat.set_shader_parameter("stiffness", 2.5)
		_mat.set_shader_parameter("tree_height", GroundAssets.card_m().y)
		_mat.set_shader_parameter("translucency", 0.45)
		_mat.set_shader_parameter("alpha_cut", float(c["alpha_cut"]))
	return _mat


## Mesh arrays of the two crossed hexagon cards (Godot ARRAY_* layout).
## COLOR: r = height fraction (sway / darker base), g = flutter, b = phase,
## a = 1. UV: 0..1 inside one cell (v down).
static func card_arrays() -> Array:
	var c: Dictionary = GroundAssets.cover()
	var size: Vector2 = GroundAssets.card_m()
	var base_v: float = float(c["base_v"])
	var outline: Array = c["outline_uv"]
	var verts := PackedVector3Array()
	var nrms := PackedVector3Array()
	var tans := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for k: int in 2:
		var yaw: float = 0.35 + PI * 0.5 * k
		var ax := Vector3(cos(yaw), 0.0, sin(yaw))
		var fn: Vector3 = ax.cross(Vector3.UP)
		var n: Vector3 = (Vector3.UP * 0.8 + fn * 0.2).normalized()
		var b0: int = verts.size()
		for e: Variant in outline:
			var uv := Vector2(float(e[0]), float(e[1]))
			var h: float = (base_v - uv.y) * size.y
			verts.append(ax * (uv.x - 0.5) * size.x + Vector3.UP * h)
			nrms.append(n)
			tans.append_array([ax.x, ax.y, ax.z, 1.0])
			uvs.append(uv)
			var t: float = clampf(h / size.y, 0.0, 1.0)
			cols.append(Color(t, t, float(k) * 0.5 + uv.x * 0.3, 1.0))
		for i: int in range(1, outline.size() - 1):
			idx.append_array([b0, b0 + i, b0 + i + 1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = nrms
	arrays[Mesh.ARRAY_TANGENT] = tans
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays


## Sets the distance thinning of the shared material for a grass radius.
static func set_radius(radius: float) -> void:
	var m: ShaderMaterial = material()
	m.set_shader_parameter("density_range", Vector4(radius * RANGE_FULL, radius, FAR_DENSITY, FAR_GROWTH))
	m.set_shader_parameter("fade_start", radius * 0.86)
	m.set_shader_parameter("fade_end", radius)


## Relative density wanted at distance [param d] (1 near, FAR_DENSITY at the
## radius): the shader's thinning curve (tests, tile density bands).
static func wanted_density(d: float, radius: float) -> float:
	var t: float = clampf((d - radius * RANGE_FULL) / maxf(radius * (1.0 - RANGE_FULL), 1e-3), 0.0, 1.0)
	return lerpf(1.0, FAR_DENSITY, t * t * (3.0 - 2.0 * t))


## What grows at a sample: Vector3(cell, width scale, height scale), or
## cell -1 for nothing. [param aux] surface kind (TerrainChunkData.AUX_*),
## [param grass_w] the terrain's grass weight, [param cover] canopy cover;
## [param r1], [param r2], [param r3] uniform randoms (0..1).
static func pick(aux: int, grass_w: float, cover: float, r1: float, r2: float, r3: float) -> Vector3:
	if aux == TerrainChunkData.AUX_LAWN:
		# Mown turf: dense, short, even; daisies in a few percent.
		if r1 > 0.8 * (1.0 - cover * 0.5):
			return Vector3(-1, 0, 0)
		var cell: int = GroundAssets.CELL_DAISIES if r2 < 0.03 else GroundAssets.CELL_GRASS[int(r2 * 97.0) % 4]
		return Vector3(cell, lerpf(0.35, 0.5, r3), lerpf(0.22, 0.3, r3))
	if aux != TerrainChunkData.AUX_NATURAL:
		return Vector3(-1, 0, 0)
	var forest: float = smoothstep(0.38, 0.8, cover)
	var g: float = pow(clampf(grass_w, 0.0, 1.0), 0.7)
	if forest > 0.5:
		# Forest floor: undergrowth where light reaches, mostly litter under
		# a closed canopy.
		var p: float = lerpf(0.4, 0.07, smoothstep(0.55, 0.95, cover)) * maxf(g, 0.35)
		if r1 > p:
			return Vector3(-1, 0, 0)
		if r2 < 0.45:
			return Vector3(GroundAssets.CELL_FERN, lerpf(0.8, 1.3, r3), lerpf(0.8, 1.35, r3))
		if r2 < 0.75:
			return Vector3(GroundAssets.CELL_HERBS, lerpf(0.8, 1.2, r3), lerpf(0.8, 1.2, r3))
		var s: float = lerpf(0.55, 0.85, r3)
		return Vector3(GroundAssets.CELL_GRASS[int(r2 * 113.0) % 4], s, s)
	# Meadow (and its fringe under scattered trees).
	if r1 > g * (1.0 - forest * 0.6):
		return Vector3(-1, 0, 0)
	var cell2: int
	if r2 < 0.05:
		cell2 = GroundAssets.CELL_DAISIES
	elif r2 < 0.09:
		cell2 = GroundAssets.CELL_YELLOW
	elif r2 < 0.13:
		cell2 = GroundAssets.CELL_HERBS
	elif r2 < 0.13 + forest * 0.2:
		cell2 = GroundAssets.CELL_FERN
	else:
		cell2 = GroundAssets.CELL_GRASS[int(r2 * 131.0) % 4]
	var sw: float = lerpf(0.75, 1.25, r3)
	return Vector3(cell2, sw, sw * lerpf(0.9, 1.15, r1))
