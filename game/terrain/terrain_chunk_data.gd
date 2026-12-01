class_name TerrainChunkData
extends RefCounted
## One chunk's TERRAIN section (docs/PROTOCOL.md, section tag 1), in the exact
## wire layout, plus the ChunkData header fields the renderer needs.
##
## heights: f32[n*n], row-major (z outer, x inner), world Y in meters.
## normals: i8[n*n*3] snorm8 xyz (stored as raw bytes; use [method normal_at]).
## splat:   u8[n*n*4] grass, soil, rock, sand weights (sum ~255).
## aux:     u8[n*n] bits 0-1 surface kind (0 natural, 1 asphalt road,
##          2 concrete sidewalk, 3 lawn), bit 2 water-wet.

const CHUNK_SIZE_M: float = 64.0
const AUX_NATURAL: int = 0
const AUX_ROAD: int = 1
const AUX_SIDEWALK: int = 2
const AUX_LAWN: int = 3
const AUX_WET_BIT: int = 4

var cx: int = 0
var cz: int = 0
var lod: int = 0
var version: int = 0
var n: int = 65
var heights: PackedFloat32Array
var normals: PackedByteArray
var splat: PackedByteArray
var aux: PackedByteArray
var water_level: float = NAN


func cell_size() -> float:
	return CHUNK_SIZE_M / float(n - 1)


func key() -> Vector2i:
	return Vector2i(cx, cz)


func height_at_index(ix: int, iz: int) -> float:
	return heights[iz * n + ix]


func normal_at_index(ix: int, iz: int) -> Vector3:
	var o: int = (iz * n + ix) * 3
	return Vector3(_snorm(normals[o]), _snorm(normals[o + 1]), _snorm(normals[o + 2]))


static func _snorm(b: int) -> float:
	return float(b - 256 if b > 127 else b) / 127.0


static func encode_snorm(v: float) -> int:
	var i: int = clampi(roundi(v * 127.0), -127, 127)
	return i + 256 if i < 0 else i


## Bilinear height at chunk-local (x, z) in meters, clamped to the chunk.
func height_at_local(x: float, z: float) -> float:
	var c: float = cell_size()
	var fx: float = clampf(x / c, 0.0, float(n - 1) - 0.0001)
	var fz: float = clampf(z / c, 0.0, float(n - 1) - 0.0001)
	var ix: int = int(fx)
	var iz: int = int(fz)
	var tx: float = fx - ix
	var tz: float = fz - iz
	var h00: float = heights[iz * n + ix]
	var h10: float = heights[iz * n + ix + 1]
	var h01: float = heights[(iz + 1) * n + ix]
	var h11: float = heights[(iz + 1) * n + ix + 1]
	# Same triangle split as the mesh and Jolt (diagonal (1,0)-(0,1)) so
	# queries match the rendered and collision surface exactly.
	if tx + tz <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)


## Splat weights (0..1) at the nearest sample.
func splat_at_local(x: float, z: float) -> Color:
	var c: float = cell_size()
	var ix: int = clampi(roundi(x / c), 0, n - 1)
	var iz: int = clampi(roundi(z / c), 0, n - 1)
	var o: int = (iz * n + ix) * 4
	return Color(splat[o] / 255.0, splat[o + 1] / 255.0, splat[o + 2] / 255.0, splat[o + 3] / 255.0)


func aux_at_local(x: float, z: float) -> int:
	var c: float = cell_size()
	var ix: int = clampi(roundi(x / c), 0, n - 1)
	var iz: int = clampi(roundi(z / c), 0, n - 1)
	return aux[iz * n + ix]


## Allocates zeroed arrays for [param samples] per side.
func allocate(samples: int) -> void:
	n = samples
	heights = PackedFloat32Array()
	heights.resize(n * n)
	normals = PackedByteArray()
	normals.resize(n * n * 3)
	splat = PackedByteArray()
	splat.resize(n * n * 4)
	aux = PackedByteArray()
	aux.resize(n * n)


## Parses a TERRAIN section body (without the u16 tag / u32 len prefix).
static func decode_section(bytes: PackedByteArray, chunk_x: int, chunk_z: int, chunk_lod: int, chunk_version: int) -> TerrainChunkData:
	var d := TerrainChunkData.new()
	d.cx = chunk_x
	d.cz = chunk_z
	d.lod = chunk_lod
	d.version = chunk_version
	var o: int = 0
	var samples: int = bytes.decode_u16(o); o += 2
	var count: int = samples * samples
	if bytes.size() < 2 + count * (4 + 3 + 4 + 1) + 4:
		return null
	d.n = samples
	d.heights = bytes.slice(o, o + count * 4).to_float32_array(); o += count * 4
	d.normals = bytes.slice(o, o + count * 3); o += count * 3
	d.splat = bytes.slice(o, o + count * 4); o += count * 4
	d.aux = bytes.slice(o, o + count); o += count
	d.water_level = bytes.decode_float(o)
	return d


## Encodes the TERRAIN section body (inverse of [method decode_section]).
func encode_section() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(2)
	b.encode_u16(0, n)
	b.append_array(heights.to_byte_array())
	b.append_array(normals)
	b.append_array(splat)
	b.append_array(aux)
	var tail := PackedByteArray()
	tail.resize(4)
	tail.encode_float(0, water_level)
	b.append_array(tail)
	return b
