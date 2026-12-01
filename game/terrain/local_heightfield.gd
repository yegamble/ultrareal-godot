class_name LocalHeightfield
extends RefCounted
## PRESENTATION TEST DATA SOURCE: a locally generated noise heightfield that
## emits [TerrainChunkData] in the exact protocol TERRAIN layout, so the
## renderer / collision path exercised in the sandbox is the one the real
## client uses with core-generated chunks. Not the world generator (that is
## core/terrain); deliberately simple.
##
## Thread-safe: [method generate] only reads immutable fields; edits are copied
## into the job when it is created.

const SEA_LEVEL: float = 2.0
const ROAD_HALF_WIDTH: float = 4.0
const WALK_WIDTH: float = 2.5
const PLATEAU_RADIUS: float = 140.0
const PLATEAU_HEIGHT: float = 8.0

var seed: int = 1
## Terrain edits: Array of [Vector3 pos (world), radius, delta].
var edits: Array = []


func _init(world_seed: int = 1) -> void:
	seed = world_seed


## Samples per side for a LOD (protocol: lod 0 = 1 m cells ... lod 3 = 8 m).
static func samples_for_lod(lod: int) -> int:
	return int(64 >> lod) + 1


func _noises() -> Array[FastNoiseLite]:
	var base := FastNoiseLite.new()
	base.seed = seed
	base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	base.frequency = 1.0 / 900.0
	base.fractal_octaves = 4
	var ridge := FastNoiseLite.new()
	ridge.seed = seed + 1
	ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ridge.frequency = 1.0 / 520.0
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridge.fractal_octaves = 5
	var detail := FastNoiseLite.new()
	detail.seed = seed + 2
	detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	detail.frequency = 1.0 / 70.0
	detail.fractal_octaves = 4
	var soil := FastNoiseLite.new()
	soil.seed = seed + 3
	soil.frequency = 1.0 / 45.0
	soil.fractal_octaves = 3
	return [base, ridge, detail, soil]


## Pure height function (world x, z) before edits.
func height_raw(x: float, z: float, nz: Array[FastNoiseLite]) -> float:
	var b: float = nz[0].get_noise_2d(x, z)
	var r: float = nz[1].get_noise_2d(x, z)
	var d: float = nz[2].get_noise_2d(x, z)
	var h: float = 10.0 + b * 38.0 + maxf(r, 0.0) * maxf(r, 0.0) * 120.0 * smoothstep(-0.1, 0.4, b) + d * 3.5
	# Lake basin south-east of the origin.
	var lake: float = Vector2(x - 210.0, z - 160.0).length()
	h -= (1.0 - smoothstep(60.0, 190.0, lake)) * 16.0
	# Flat test plateau around the origin (where the sandbox props live).
	var dist: float = Vector2(x, z).length()
	var pt: float = 1.0 - smoothstep(PLATEAU_RADIUS * 0.6, PLATEAU_RADIUS, dist)
	h = lerpf(h, PLATEAU_HEIGHT + d * 0.25, pt)
	# Road along the X axis: flattened corridor.
	var road_t: float = 1.0 - smoothstep(ROAD_HALF_WIDTH + WALK_WIDTH, ROAD_HALF_WIDTH + WALK_WIDTH + 10.0, absf(z))
	h = lerpf(h, PLATEAU_HEIGHT + b * 6.0, road_t * (1.0 - pt))
	return h


func height_at(x: float, z: float, nz: Array[FastNoiseLite]) -> float:
	var h: float = height_raw(x, z, nz)
	for e: Array in edits:
		var p: Vector3 = e[0]
		var rad: float = e[1]
		var dd: float = Vector2(x - p.x, z - p.z).length()
		if dd < rad:
			var t: float = dd / rad
			h += float(e[2]) * (1.0 - t * t) * (1.0 - t * t) # smooth falloff
	return h


func add_edit(pos: Vector3, radius: float, delta: float) -> void:
	edits.append([pos, radius, delta])


## Chunks touched by an edit (to regenerate).
static func chunks_in_radius(pos: Vector3, radius: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var s: float = TerrainChunkData.CHUNK_SIZE_M
	for cz: int in range(floori((pos.z - radius) / s), floori((pos.z + radius) / s) + 1):
		for cx: int in range(floori((pos.x - radius) / s), floori((pos.x + radius) / s) + 1):
			out.append(Vector2i(cx, cz))
	return out


## Generates one chunk in protocol layout. Edge samples are bit-identical with
## neighbours at the same LOD because they are evaluated at identical world
## coordinates computed the same way.
func generate(cx: int, cz: int, lod: int, version: int = 0) -> TerrainChunkData:
	var nz: Array[FastNoiseLite] = _noises()
	var d := TerrainChunkData.new()
	d.cx = cx
	d.cz = cz
	d.lod = lod
	d.version = version
	var n: int = samples_for_lod(lod)
	d.allocate(n)
	var cell: float = TerrainChunkData.CHUNK_SIZE_M / float(n - 1)
	var ox: float = cx * TerrainChunkData.CHUNK_SIZE_M
	var oz: float = cz * TerrainChunkData.CHUNK_SIZE_M
	# Heights with a 1-sample border for central-difference normals.
	var m: int = n + 2
	var hb := PackedFloat32Array()
	hb.resize(m * m)
	for j: int in m:
		for i: int in m:
			hb[j * m + i] = height_at(ox + (i - 1) * cell, oz + (j - 1) * cell, nz)
	var below_sea: bool = false
	for iz: int in n:
		var wz: float = oz + iz * cell
		for ix: int in n:
			var wx: float = ox + ix * cell
			var k: int = iz * n + ix
			var h: float = hb[(iz + 1) * m + ix + 1]
			d.heights[k] = h
			if h < SEA_LEVEL:
				below_sea = true
			var dx: float = hb[(iz + 1) * m + ix + 2] - hb[(iz + 1) * m + ix]
			var dz: float = hb[(iz + 2) * m + ix + 1] - hb[iz * m + ix + 1]
			var nrm := Vector3(-dx, 2.0 * cell, -dz).normalized()
			d.normals[k * 3] = TerrainChunkData.encode_snorm(nrm.x)
			d.normals[k * 3 + 1] = TerrainChunkData.encode_snorm(nrm.y)
			d.normals[k * 3 + 2] = TerrainChunkData.encode_snorm(nrm.z)
			# Splat: rock on steep / high ground, sand at the shore, soil patches, grass elsewhere.
			var slope: float = 1.0 - nrm.y
			var rock: float = clampf(smoothstep(0.25, 0.5, slope) + smoothstep(55.0, 80.0, h), 0.0, 1.0)
			var sand: float = (1.0 - smoothstep(SEA_LEVEL + 0.5, SEA_LEVEL + 2.5, h)) * (1.0 - rock)
			var soil_n: float = nz[3].get_noise_2d(wx, wz)
			var soil: float = smoothstep(0.15, 0.55, soil_n) * (1.0 - rock) * (1.0 - sand)
			var grass: float = maxf(1.0 - rock - sand - soil, 0.0)
			var total: float = grass + soil + rock + sand
			d.splat[k * 4] = int(round(grass / total * 255.0))
			d.splat[k * 4 + 1] = int(round(soil / total * 255.0))
			d.splat[k * 4 + 2] = int(round(rock / total * 255.0))
			d.splat[k * 4 + 3] = int(round(sand / total * 255.0))
			# Aux: road along X, sidewalks, a lawn block north of the road.
			var az: float = absf(wz)
			var aux: int = TerrainChunkData.AUX_NATURAL
			if az <= ROAD_HALF_WIDTH and absf(wx) < 900.0:
				aux = TerrainChunkData.AUX_ROAD
			elif az <= ROAD_HALF_WIDTH + WALK_WIDTH and absf(wx) < 900.0:
				aux = TerrainChunkData.AUX_SIDEWALK
			elif wz < -(ROAD_HALF_WIDTH + WALK_WIDTH) and wz > -40.0 and wx > 10.0 and wx < 70.0:
				aux = TerrainChunkData.AUX_LAWN
			if h < SEA_LEVEL + 0.6:
				aux |= TerrainChunkData.AUX_WET_BIT
			d.aux[k] = aux
	d.water_level = SEA_LEVEL if below_sea else NAN
	return d
