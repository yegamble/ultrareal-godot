class_name VegetationLibrary
extends RefCounted
## Default species set (ids are what the VEGETATION section's `species` field
## refers to in the sandbox; the core publishes its species list in
## WorldInfo.info_json and the client maps names to these generators), plus
## the sandbox's local instance scatterer (test data only).

const OAK: int = 0
const SPRUCE: int = 1
const HAZEL_BUSH: int = 2
const GRASS_TUFT: int = 3
const BIRCH: int = 4
const PINE: int = 5
const BEECH: int = 6
const ALDER: int = 7
const TROPICAL: int = 8
const PALM: int = 9
const JUNIPER: int = 10
const WILLOW: int = 11
const TROPICAL_SHRUB: int = 12

const NAMES: Dictionary = {OAK: "broadleaf_oak", SPRUCE: "conifer_spruce", HAZEL_BUSH: "bush_hazel", GRASS_TUFT: "grass_tuft", BIRCH: "broadleaf_birch", PINE: "conifer_pine",
	BEECH: "broadleaf_beech", ALDER: "broadleaf_alder", TROPICAL: "broadleaf_tropical", PALM: "palm", JUNIPER: "shrub_juniper", WILLOW: "shrub_dwarf_willow",
	TROPICAL_SHRUB: "shrub_tropical"}

## Built-in tree / shrub species: [id, kind, VegetationMeshGen form, seed,
## look]. Tints are sRGB multipliers on the scanned albedo (the scans are light
## spring greens); core_tint colours the dark crown core. Juniper is an
## evergreen conifer shrub: KIND_CONIFER here (no leaf fall), sized as a shrub.
const SPECS: Array = [
	[OAK, VegetationMeshGen.KIND_BROADLEAF, "oak", 101,
		{"leaf_tint": Color(0.64, 0.73, 0.5), "leaf_tint_alt": Color(0.74, 0.8, 0.54), "bark_tint": Color(0.95, 0.93, 0.9), "stiffness": 1.0,
		"core_tint": Color(0.54, 0.62, 0.42)}],
	[SPRUCE, VegetationMeshGen.KIND_CONIFER, "spruce", 202,
		{"leaf_tint": Color(0.8, 0.86, 0.8), "leaf_tint_alt": Color(0.9, 0.94, 0.86), "bark_tint": Color(0.78, 0.72, 0.7), "stiffness": 1.6,
		"backlight": Color(0.55, 0.65, 0.3), "translucency": 0.35, "core_tint": Color(0.68, 0.73, 0.68)}],
	[HAZEL_BUSH, VegetationMeshGen.KIND_BUSH, "hazel", 303,
		{"leaf_tint": Color(0.78, 0.82, 0.62), "leaf_tint_alt": Color(0.88, 0.88, 0.62), "bark_tint": Color(0.85, 0.8, 0.75), "stiffness": 2.5,
		"core_tint": Color(0.66, 0.70, 0.53)}],
	[BIRCH, VegetationMeshGen.KIND_BROADLEAF, "birch", 505,
		{"leaf_tint": Color(0.74, 0.8, 0.6), "leaf_tint_alt": Color(0.84, 0.86, 0.62), "bark_style": 1, "stiffness": 0.8, "core_tint": Color(0.63, 0.68, 0.51)}],
	[PINE, VegetationMeshGen.KIND_CONIFER, "pine", 606,
		{"leaf_tint": Color(0.82, 0.9, 0.78), "leaf_tint_alt": Color(0.9, 0.95, 0.8), "bark_tint": Color(1.0, 0.92, 0.85), "stiffness": 1.4,
		"backlight": Color(0.55, 0.65, 0.3), "translucency": 0.35, "core_tint": Color(0.70, 0.77, 0.66)}],
	[BEECH, VegetationMeshGen.KIND_BROADLEAF, "beech", 707,
		{"leaf_tint": Color(0.66, 0.78, 0.5), "leaf_tint_alt": Color(0.76, 0.84, 0.52), "bark_style": 2, "stiffness": 1.0, "core_tint": Color(0.56, 0.66, 0.42)}],
	[ALDER, VegetationMeshGen.KIND_BROADLEAF, "alder", 808,
		{"leaf_tint": Color(0.56, 0.66, 0.46), "leaf_tint_alt": Color(0.62, 0.7, 0.48), "bark_tint": Color(0.62, 0.6, 0.58), "stiffness": 1.0,
		"core_tint": Color(0.48, 0.56, 0.39)}],
	[TROPICAL, VegetationMeshGen.KIND_BROADLEAF, "tropical", 909,
		{"leaf_tint": Color(0.5, 0.68, 0.42), "leaf_tint_alt": Color(0.58, 0.74, 0.44), "bark_tint": Color(0.85, 0.82, 0.78), "stiffness": 1.2,
		"core_tint": Color(0.42, 0.58, 0.36)}],
	[PALM, VegetationMeshGen.KIND_BROADLEAF, "palm", 1010,
		{"leaf_tint": Color(0.62, 0.74, 0.46), "leaf_tint_alt": Color(0.7, 0.78, 0.48), "bark_tint": Color(0.9, 0.86, 0.8), "stiffness": 1.3,
		"core_tint": Color(0.53, 0.63, 0.39)}],
	[JUNIPER, VegetationMeshGen.KIND_CONIFER, "juniper", 1111,
		{"leaf_tint": Color(0.7, 0.8, 0.76), "leaf_tint_alt": Color(0.78, 0.86, 0.8), "bark_tint": Color(0.8, 0.72, 0.68), "stiffness": 2.5,
		"backlight": Color(0.5, 0.6, 0.35), "translucency": 0.3, "core_tint": Color(0.59, 0.68, 0.65)}],
	[WILLOW, VegetationMeshGen.KIND_BUSH, "willow", 1212,
		{"leaf_tint": Color(0.74, 0.82, 0.68), "leaf_tint_alt": Color(0.8, 0.86, 0.7), "bark_tint": Color(0.8, 0.7, 0.62), "stiffness": 3.0,
		"core_tint": Color(0.63, 0.70, 0.58)}],
	[TROPICAL_SHRUB, VegetationMeshGen.KIND_BUSH, "tropical_shrub", 1313,
		{"leaf_tint": Color(0.55, 0.7, 0.45), "leaf_tint_alt": Color(0.62, 0.76, 0.46), "bark_tint": Color(0.85, 0.8, 0.75), "stiffness": 2.0,
		"core_tint": Color(0.47, 0.59, 0.38)}],
]


## Built-in species, index = id: trees and shrubs from the parametric
## generator (VegetationMeshGen.form, VARIANTS shape variants each) dressed
## with scanned foliage atlases and bark, plus the grass clump.
static func create_default() -> Array[VegetationSpecies]:
	# Every (species, variant) is generated in parallel on workers (plain
	# data); the resources are created here on the main thread.
	VegetationSpecies.prepare_assets()
	var outs: Array = []
	var tasks := PackedInt64Array()
	for sp: Array in SPECS:
		var per: Array = []
		for v: int in VegetationMeshGen.VARIANTS:
			var o: Array = []
			per.append(o)
			tasks.append(ThreadGuard.task(VegetationSpecies.generate_job.bind(o, str(sp[2]), int(sp[3]), v), "vegetation species"))
		outs.append(per)
	for t: int in tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	var by_id: Dictionary = {}
	for i: int in SPECS.size():
		var sp: Array = SPECS[i]
		var variants: Array = []
		for o: Array in outs[i]:
			variants.append(o[0])
		by_id[sp[0]] = VegetationSpecies.create_tree(sp[0], NAMES[sp[0]], sp[1], sp[2], sp[3], sp[4], {"variants": variants})
	# Grass colours: the sRGB equivalents of the linear values the grass used
	# before uniforms were passed as Color (same look, now meaning what they say).
	by_id[GRASS_TUFT] = VegetationSpecies.create_grass(GRASS_TUFT, NAMES[GRASS_TUFT], 404,
		Color(0.085, 0.14, 0.035).linear_to_srgb(), Color(0.2, 0.21, 0.08).linear_to_srgb(), VegetationTextures.grass_blades(17), 3.0)
	var out: Array[VegetationSpecies] = []
	for id: int in by_id.size():
		out.append(by_id[id])
	return out


## Built-in species id for a core species (WorldInfo.info_json.species
## entry): by name first (every core tree and shrub has its own form), then by
## kind (broadleaf/palm -> oak, conifer -> spruce, shrub -> hazel,
## grass/fern/reed -> grass clump).
static func base_for(name: String, kind: String) -> int:
	var by_name: Array = [["tropical_shrub", TROPICAL_SHRUB], ["tropical", TROPICAL], ["birch", BIRCH], ["beech", BEECH], ["alder", ALDER],
		["oak", OAK], ["spruce", SPRUCE], ["palm", PALM], ["juniper", JUNIPER], ["willow", WILLOW], ["hazel", HAZEL_BUSH]]
	if kind == "grass" or kind == "fern" or kind == "reed":
		return GRASS_TUFT
	if name.contains("pine") and kind == "conifer":
		return PINE
	for e: Array in by_name:
		if name.contains(str(e[0])):
			return int(e[1])
	match kind:
		"conifer": return SPRUCE
		"shrub": return HAZEL_BUSH
	return OAK


## Maps the core's species table (WorldInfo.info_json.species: [{id, name,
## kind, height_m, trunk_radius_m, ...}], see core/veg/species.go) onto the
## generated meshes ([method base_for]). The core's height_m rescales the
## mesh; trunk_radius_m sizes the collider.
static func from_core_species(core_list: Array, lib: Array[VegetationSpecies]) -> Array[VegetationSpecies]:
	var by_id: Dictionary = {}
	for s: VegetationSpecies in lib:
		by_id[s.id] = s
	var out: Array[VegetationSpecies] = []
	for e: Variant in core_list:
		if not e is Dictionary:
			continue
		var d: Dictionary = e
		var nm: String = str(d.get("name", ""))
		var base: VegetationSpecies = by_id.get(base_for(nm, str(d.get("kind", ""))))
		if base == null:
			continue
		var h: float = float(d.get("height_m", 0.0))
		var factor: float = h / base.height if h > 0.0 else 1.0
		out.append(base.alias(int(d.get("id", 0)), nm, factor, float(d.get("trunk_radius_m", -1.0))))
	return out


## SANDBOX ONLY: deterministic scatter for a chunk from its terrain data, in
## the VEGETATION section layout. Forest density from noise; no trees on
## roads, sidewalks, water, rock or the test plateau's centre.
static func scatter_local(d: TerrainChunkData, world_seed: int) -> Dictionary:
	var sp := PackedInt32Array()
	var st := PackedByteArray()
	var pos := PackedVector3Array()
	var yw := PackedFloat32Array()
	var sc := PackedFloat32Array()
	var forest := FastNoiseLite.new()
	forest.seed = world_seed + 11
	forest.frequency = 1.0 / 260.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(d.cx, d.cz, world_seed))
	var attempts: int = 110
	for i: int in attempts:
		var x: float = rng.randf() * TerrainChunkData.CHUNK_SIZE_M
		var z: float = rng.randf() * TerrainChunkData.CHUNK_SIZE_M
		var wx: float = d.cx * TerrainChunkData.CHUNK_SIZE_M + x
		var wz: float = d.cz * TerrainChunkData.CHUNK_SIZE_M + z
		var roll: float = rng.randf()
		var kind_roll: float = rng.randf()
		var yaw: float = rng.randf() * TAU
		var scale: float = rng.randf_range(0.75, 1.25)
		var aux: int = d.aux_at_local(x, z)
		if (aux & 3) == TerrainChunkData.AUX_ROAD or (aux & 3) == TerrainChunkData.AUX_SIDEWALK:
			continue
		var w: Color = d.splat_at_local(x, z)
		var h: float = d.height_at_local(x, z)
		if h < LocalHeightfield.SEA_LEVEL + 0.8 or w.b > 0.45:
			continue
		var f: float = clampf(forest.get_noise_2d(wx, wz) * 1.4 + 0.25, 0.0, 1.0)
		var center: float = Vector2(wx, wz).length()
		if center < 48.0:
			continue # keep the physics test area and spawn open
		elif (aux & 3) == TerrainChunkData.AUX_LAWN:
			f = 0.08
		if roll > f:
			continue
		var species: int
		if h > 30.0 or kind_roll < 0.3:
			species = SPRUCE
		elif kind_roll < 0.55:
			species = OAK
		elif kind_roll < 0.7:
			species = BIRCH
		else:
			species = HAZEL_BUSH
		sp.append(species)
		st.append(0)
		pos.append(Vector3(x, h - 0.05, z))
		yw.append(yaw)
		sc.append(scale)
	return {"species": sp, "state": st, "positions": pos, "yaw": yw, "scale": sc}
