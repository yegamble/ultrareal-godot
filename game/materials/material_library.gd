class_name MaterialLibrary
extends RefCounted
## Builds and caches the procedural materials. Material ids follow the
## protocol's Material enum (docs/PROTOCOL.md, BUILDINGS section).

enum Mat {
	CONCRETE, REINFORCED_CONCRETE, STEEL, TIMBER, BRICK_MASONRY, GLASS, GYPSUM_BOARD,
	ASPHALT, SOIL, ROOF_SHINGLE, STONE, FABRIC, CERAMIC, PLASTER_PAINTED, VINYL_SIDING, METAL_SHEET,
}
const MAT_NAMES: PackedStringArray = [
	"concrete", "reinforced_concrete", "steel", "timber", "brick_masonry", "glass", "gypsum_board",
	"asphalt", "soil", "roof_shingle", "stone", "fabric", "ceramic", "plaster_painted", "vinyl_siding", "metal_sheet",
]

# Pattern ids understood by building.gdshader.
const PATTERN_PLAIN: int = 0
const PATTERN_MASONRY: int = 1
const PATTERN_BOARDS: int = 2
const PATTERN_SHINGLES: int = 3
const PATTERN_CORRUGATED: int = 4
const PATTERN_TILES: int = 5
const PATTERN_CAST_CONCRETE: int = 6
const PATTERN_STUCCO: int = 7
const PATTERN_FABRIC: int = 8
const PATTERN_WOOD: int = 9

# Substrate exposed where damaged render / boards fall off (building.gdshader).
const SUBSTRATE_BLOCK: int = 0
const SUBSTRATE_BRICK: int = 1
const SUBSTRATE_STUDS: int = 2

const BUILDING_SHADER: Shader = preload("res://materials/building.gdshader")
const GLASS_SHADER: Shader = preload("res://materials/glass.gdshader")
const TERRAIN_SHADER: Shader = preload("res://materials/terrain.gdshader")
const WATER_SHADER: Shader = preload("res://materials/water.gdshader")

## Per-material parameters (albedo values are linear-ish sRGB picks from
## measured references, e.g. brick ~0.25-0.35, concrete ~0.4-0.55).
const BUILDING_PARAMS: Dictionary = {
	Mat.CONCRETE: {"pattern": PATTERN_CAST_CONCRETE, "base_color": Color(0.53, 0.52, 0.49), "roughness": 0.85, "porosity": 0.7, "moss_affinity": 0.6, "crack_amount": 0.5, "dirt_amount": 0.7},
	Mat.REINFORCED_CONCRETE: {"pattern": PATTERN_CAST_CONCRETE, "base_color": Color(0.47, 0.47, 0.45), "roughness": 0.8, "porosity": 0.6, "moss_affinity": 0.5, "crack_amount": 0.35, "dirt_amount": 0.6},
	Mat.STEEL: {"pattern": PATTERN_PLAIN, "base_color": Color(0.52, 0.53, 0.55), "roughness": 0.42, "metallic": 1.0, "porosity": 0.0, "moss_affinity": 0.0, "crack_amount": 0.0, "dirt_amount": 0.4},
	Mat.TIMBER: {"pattern": PATTERN_BOARDS, "base_color": Color(0.36, 0.24, 0.14), "alt_color": Color(0.46, 0.33, 0.2), "module": Vector2(0.0, 0.16), "roughness": 0.8, "porosity": 0.8, "moss_affinity": 0.7, "crack_amount": 0.0, "dirt_amount": 0.5, "substrate": SUBSTRATE_STUDS},
	Mat.BRICK_MASONRY: {"pattern": PATTERN_MASONRY, "base_color": Color(0.42, 0.17, 0.11), "alt_color": Color(0.52, 0.26, 0.16), "joint_color": Color(0.62, 0.6, 0.55), "module": Vector2(0.215, 0.065), "roughness": 0.88, "porosity": 0.8, "moss_affinity": 0.7, "crack_amount": 0.1, "dirt_amount": 0.6},
	Mat.GYPSUM_BOARD: {"pattern": PATTERN_PLAIN, "base_color": Color(0.82, 0.81, 0.78), "roughness": 0.9, "porosity": 0.6, "moss_affinity": 0.0, "crack_amount": 0.05, "dirt_amount": 0.15, "substrate": SUBSTRATE_STUDS},
	Mat.ASPHALT: {"pattern": PATTERN_PLAIN, "base_color": Color(0.08, 0.08, 0.08), "roughness": 0.85, "porosity": 0.4, "moss_affinity": 0.2, "crack_amount": 0.4, "dirt_amount": 0.3},
	Mat.SOIL: {"pattern": PATTERN_PLAIN, "base_color": Color(0.25, 0.19, 0.13), "roughness": 0.95, "porosity": 0.9, "moss_affinity": 0.3, "crack_amount": 0.0, "dirt_amount": 0.2},
	Mat.ROOF_SHINGLE: {"pattern": PATTERN_SHINGLES, "base_color": Color(0.16, 0.15, 0.15), "alt_color": Color(0.24, 0.21, 0.19), "module": Vector2(0.33, 0.14), "roughness": 0.9, "porosity": 0.5, "moss_affinity": 0.9, "crack_amount": 0.0, "dirt_amount": 0.5},
	Mat.STONE: {"pattern": PATTERN_MASONRY, "base_color": Color(0.5, 0.47, 0.42), "alt_color": Color(0.6, 0.57, 0.5), "joint_color": Color(0.55, 0.53, 0.5), "module": Vector2(0.6, 0.3), "roughness": 0.85, "porosity": 0.5, "moss_affinity": 0.9, "crack_amount": 0.15, "dirt_amount": 0.6},
	Mat.FABRIC: {"pattern": PATTERN_FABRIC, "base_color": Color(0.35, 0.32, 0.3), "roughness": 1.0, "porosity": 1.0, "moss_affinity": 0.0, "crack_amount": 0.0, "dirt_amount": 0.15},
	Mat.CERAMIC: {"pattern": PATTERN_TILES, "base_color": Color(0.8, 0.8, 0.78), "joint_color": Color(0.55, 0.54, 0.5), "module": Vector2(0.3, 0.3), "roughness": 0.2, "porosity": 0.1, "moss_affinity": 0.1, "crack_amount": 0.05, "dirt_amount": 0.2},
	Mat.PLASTER_PAINTED: {"pattern": PATTERN_STUCCO, "base_color": Color(0.78, 0.74, 0.66), "roughness": 0.85, "porosity": 0.6, "moss_affinity": 0.5, "crack_amount": 0.45, "dirt_amount": 0.8, "substrate": SUBSTRATE_BRICK},
	Mat.VINYL_SIDING: {"pattern": PATTERN_BOARDS, "base_color": Color(0.74, 0.75, 0.72), "alt_color": Color(0.72, 0.73, 0.7), "module": Vector2(0.0, 0.2), "roughness": 0.55, "porosity": 0.1, "moss_affinity": 0.4, "crack_amount": 0.0, "dirt_amount": 0.6, "substrate": SUBSTRATE_STUDS},
	Mat.METAL_SHEET: {"pattern": PATTERN_CORRUGATED, "base_color": Color(0.55, 0.57, 0.58), "module": Vector2(0.076, 0.0), "roughness": 0.4, "metallic": 0.9, "porosity": 0.0, "moss_affinity": 0.1, "crack_amount": 0.0, "dirt_amount": 0.5},
}

static var _building: Dictionary = {}
static var _terrain: ShaderMaterial
static var _water: ShaderMaterial


static func building_material(mat_id: int) -> Material:
	if _building.has(mat_id):
		return _building[mat_id]
	var m := ShaderMaterial.new()
	if mat_id == Mat.GLASS:
		m.shader = GLASS_SHADER
		m.set_shader_parameter("detail_tex", NoiseLib.detail())
	else:
		m.shader = BUILDING_SHADER
		m.set_shader_parameter("detail_tex", NoiseLib.detail())
		var p: Dictionary = BUILDING_PARAMS.get(mat_id, BUILDING_PARAMS[Mat.CONCRETE])
		for k: String in p:
			var v: Variant = p[k]
			if v is Color:
				var c: Color = v
				m.set_shader_parameter(k, Vector3(c.r, c.g, c.b))
			else:
				m.set_shader_parameter(k, v)
		if not p.has("alt_color"):
			var c: Color = p["base_color"]
			m.set_shader_parameter("alt_color", Vector3(c.r, c.g, c.b) * 0.9)
	_building[mat_id] = m
	return m


## Pseudo material ids (render only; >= 64 so they never clash with the
## protocol enum): the core uses Ceramic (12) for roof tiles and bathroom
## fixtures, Metal sheet for appliances and roofs, Timber for walls, frames,
## doors and furniture; each renders with its own look.
const ROOF_TILE: int = 64
const SANITARY: int = 65
const APPLIANCE: int = 66
const FURNITURE_WOOD: int = 67
const PAINTED_TRIM: int = 68
const PROP_PAINT: int = 69
## Kerbs and driveway slabs (MESH sections): cast concrete without formwork
## panels or tie holes (they are not unit boxes), slight speckle.
const PAVING: int = 70
const PSEUDO_PARAMS: Dictionary = {
	ROOF_TILE: {"pattern": PATTERN_SHINGLES, "base_color": Color(0.42, 0.17, 0.1), "alt_color": Color(0.5, 0.24, 0.14), "module": Vector2(0.28, 0.2), "roughness": 0.75, "porosity": 0.5, "moss_affinity": 0.8, "crack_amount": 0.0, "dirt_amount": 0.6},
	SANITARY: {"pattern": PATTERN_PLAIN, "base_color": Color(0.86, 0.86, 0.85), "roughness": 0.12, "porosity": 0.0, "moss_affinity": 0.0, "crack_amount": 0.0, "dirt_amount": 0.1},
	APPLIANCE: {"pattern": PATTERN_PLAIN, "base_color": Color(0.84, 0.84, 0.83), "roughness": 0.3, "porosity": 0.0, "moss_affinity": 0.0, "crack_amount": 0.0, "dirt_amount": 0.1},
	FURNITURE_WOOD: {"pattern": PATTERN_WOOD, "base_color": Color(0.3, 0.19, 0.11), "alt_color": Color(0.55, 0.4, 0.25), "roughness": 0.55, "porosity": 0.5, "moss_affinity": 0.25, "crack_amount": 0.0, "dirt_amount": 0.25, "substrate": SUBSTRATE_STUDS},
	PAINTED_TRIM: {"pattern": PATTERN_PLAIN, "base_color": Color(0.8, 0.79, 0.76), "roughness": 0.45, "porosity": 0.2, "moss_affinity": 0.15, "crack_amount": 0.1, "dirt_amount": 0.5, "substrate": SUBSTRATE_STUDS},
	PAVING: {"pattern": PATTERN_STUCCO, "base_color": Color(0.52, 0.51, 0.48), "roughness": 0.85, "porosity": 0.6, "moss_affinity": 0.2, "crack_amount": 0.15, "dirt_amount": 0.15},
	PROP_PAINT: {"pattern": PATTERN_PLAIN, "base_color": Color(0.8, 0.8, 0.8), "roughness": 0.5, "porosity": 0.1, "moss_affinity": 0.1, "crack_amount": 0.0, "dirt_amount": 0.35},
}

const KIND_FLOOR_SLAB: int = 4
const KIND_DOOR: int = 7
const KIND_WINDOW_FRAME: int = 20
const KIND_FIXTURE: int = 17


## Render material id of a building component (kind-aware: clay roof tiles,
## sanitary ceramic, enamelled appliances, furniture wood, painted frames and
## interior doors).
static func component_material_id(kind: int, mat_id: int, interior: bool = false) -> int:
	# Mid-rise composite decks use steel for structural loads. The exposed
	# concrete topping also lets the shader finish sheltered floors and ceilings.
	if kind == KIND_FLOOR_SLAB and mat_id == Mat.STEEL:
		return Mat.CONCRETE
	if mat_id == Mat.CERAMIC:
		if kind == 5 or kind == 15 or kind == 22:
			return ROOF_TILE
		if kind == KIND_FIXTURE:
			return SANITARY
	if mat_id == Mat.METAL_SHEET:
		if kind == KIND_FIXTURE:
			return APPLIANCE
		if kind == KIND_DOOR:
			return PAINTED_TRIM
	if mat_id == Mat.TIMBER:
		if kind == KIND_WINDOW_FRAME:
			return PAINTED_TRIM
		if kind == KIND_DOOR:
			return PAINTED_TRIM if interior else FURNITURE_WOOD
		if (kind >= 10 and kind <= 14) or kind == 16:
			return FURNITURE_WOOD
	return mat_id


## Render material for a prop of protocol material [param mat_id] (its mesh
## colours most parts itself; wood keeps a grain).
static func prop_material_id(mat_id: int) -> int:
	return FURNITURE_WOOD if mat_id == Mat.TIMBER else PROP_PAINT


## Material for a render material id (protocol id or a pseudo id).
static func render_material(id: int) -> Material:
	if not PSEUDO_PARAMS.has(id):
		return building_material(id)
	if _building.has(id):
		return _building[id]
	var m := ShaderMaterial.new()
	m.shader = BUILDING_SHADER
	m.set_shader_parameter("detail_tex", NoiseLib.detail())
	var p: Dictionary = PSEUDO_PARAMS[id]
	for k: String in p:
		var v: Variant = p[k]
		if v is Color:
			m.set_shader_parameter(k, Vector3((v as Color).r, (v as Color).g, (v as Color).b))
		else:
			m.set_shader_parameter(k, v)
	if not p.has("alt_color"):
		var c: Color = p["base_color"]
		m.set_shader_parameter("alt_color", Vector3(c.r, c.g, c.b) * 0.9)
	_building[id] = m
	return m


static func terrain_material() -> ShaderMaterial:
	if _terrain == null:
		_terrain = ShaderMaterial.new()
		_terrain.shader = TERRAIN_SHADER
		_terrain.set_shader_parameter("detail_tex", NoiseLib.detail())
		_terrain.set_shader_parameter("detail_nrm", NoiseLib.detail_normal())
		GroundAssets.apply_terrain(_terrain)
	return _terrain


static func water_material() -> ShaderMaterial:
	if _water == null:
		_water = ShaderMaterial.new()
		_water.shader = WATER_SHADER
		_water.set_shader_parameter("detail_tex", NoiseLib.detail())
		_water.set_shader_parameter("detail_nrm", NoiseLib.detail_normal())
	return _water
