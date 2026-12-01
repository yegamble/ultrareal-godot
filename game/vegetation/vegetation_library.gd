class_name VegetationLibrary
extends RefCounted
## Default species set (ids are what the VEGETATION section's `species` field
## refers to; the core will publish its species list in WorldInfo.info_json
## and the client maps names to these generators), plus the sandbox's local
## instance scatterer (test data only).

const OAK: int = 0
const SPRUCE: int = 1
const HAZEL_BUSH: int = 2
const GRASS_TUFT: int = 3
const BIRCH: int = 4

const NAMES: Dictionary = {OAK: "broadleaf_oak", SPRUCE: "conifer_spruce", HAZEL_BUSH: "bush_hazel", GRASS_TUFT: "grass_tuft", BIRCH: "broadleaf_birch"}


static func create_default() -> Array[VegetationSpecies]:
	var out: Array[VegetationSpecies] = []
	out.append(VegetationSpecies.create(OAK, NAMES[OAK], VegetationMeshGen.KIND_BROADLEAF, 101,
		Color(0.24, 0.2, 0.16), Color(0.12, 0.2, 0.05), Color(0.2, 0.26, 0.07), VegetationTextures.leaf_cluster(3, 12, 0.32), 1.0))
	out.append(VegetationSpecies.create(SPRUCE, NAMES[SPRUCE], VegetationMeshGen.KIND_CONIFER, 202,
		Color(0.22, 0.16, 0.12), Color(0.06, 0.12, 0.06), Color(0.1, 0.16, 0.08), VegetationTextures.needles(5), 1.6))
	out.append(VegetationSpecies.create(HAZEL_BUSH, NAMES[HAZEL_BUSH], VegetationMeshGen.KIND_BUSH, 303,
		Color(0.25, 0.2, 0.15), Color(0.14, 0.22, 0.06), Color(0.22, 0.27, 0.08), VegetationTextures.leaf_cluster(9, 16, 0.24), 2.5))
	out.append(VegetationSpecies.create(GRASS_TUFT, NAMES[GRASS_TUFT], VegetationMeshGen.KIND_GRASS, 404,
		Color(0.2, 0.2, 0.1), Color(0.085, 0.14, 0.035), Color(0.2, 0.21, 0.08), VegetationTextures.grass_blades(17), 3.0))
	out.append(VegetationSpecies.create(BIRCH, NAMES[BIRCH], VegetationMeshGen.KIND_BROADLEAF, 505,
		Color(0.72, 0.7, 0.66), Color(0.2, 0.28, 0.07), Color(0.3, 0.34, 0.09), VegetationTextures.leaf_cluster(13, 14, 0.22), 0.8))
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
