class_name CrossingLandscape
extends MeshInstance3D
## One visual-only surface under Highland Crossing. Its 32 m grid lines up
## with every corner and midpoint of the streamed 64 m terrain chunks.

const CHUNKS: int = 128
const GRID: int = 2 * CHUNKS + 1
const STEP: float = TerrainChunkData.CHUNK_SIZE_M * 0.5
const HALF: float = CHUNKS * STEP
const ROAD_SAMPLES: int = int(2.0 * HALF)

const LAND_SHADER: String = """shader_type spatial;
render_mode diffuse_burley, specular_disabled;
#include "res://materials/weather_inc.gdshaderinc"
global uniform float ur_wetness;
global uniform float ur_snow_cover;
global uniform float ur_grass_dry;
global uniform float ur_autumn;
uniform sampler2D live_chunks : filter_linear, repeat_disable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
#include "res://materials/rock_inc.gdshaderinc"
#include "res://materials/crossing_cover.gdshaderinc"
uniform vec3 meadow;
varying vec3 world_pos;
varying vec3 land_pos;
varying vec3 surface_normal;

void vertex() {
	land_pos = VERTEX; // unwrapped terrain, before the skirt overlap
	// A texel is exactly one streamed chunk. At shared vertices, linear
	// filtering gives the fraction of adjacent chunks with a live mesh.
	// Sink the interior, but keep the rim near the terrain skirts. The
	// continuous surface runs under the skirts even during streaming.
	float live = textureLod(live_chunks, UV, 0.0).r;
	// At the outer rim the clamped texture has no neighbour. Do not
	// count a live chunk twice there or sink the decorative apron.
	if (max(abs(UV.x - 0.5), abs(UV.y - 0.5)) >= 0.5) {
		live *= 0.5 * (1.0 - COLOR.b);
	}
	VERTEX.y -= 2.0 * step(0.1, live) + 40.0 * step(0.99, live);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + ur_origin;
	surface_normal = NORMAL;
}

void fragment() {
	float land_lod = ur_land_lod(land_pos);
	// Suppress the coarse surface under live tiles. Leave a narrow overlap
	// at the seam to close differences in the two meshes' interpolation.
	vec2 tile = UV * 128.0;
	vec2 edge = abs(fract(tile) - 0.5);
	if (COLOR.b < 0.001 && max(edge.x, edge.y) < 0.44 && texelFetch(live_chunks, ivec2(min(tile, vec2(127.0))), 0).r > 0.5) {
		discard;
	}
	vec3 n = normalize(surface_normal);
	float up = n.y;
	vec4 pattern = texture(detail_tex, land_pos.xz * 0.0041);
	float macro = 0.7 * pattern.r + 0.3 * pattern.b;
	vec3 grass = mix(meadow, meadow * vec3(1.4, 0.96, 0.55), ur_grass_dry);
	grass = ur_valley_cover(grass, land_pos, pattern, land_lod, UV2.x, ur_autumn);
	vec3 sand = ur_crossing_sand(n, pattern);
	vec3 land = mix(grass, sand, smoothstep(0.1, 0.88, COLOR.r));
	// Broken outcrops give way to fine scree before the valley floor.
	// The cover pattern follows the same unwrapped metres as the live mesh.
	float exposure = (1.0 - up) + (macro - 0.5) * 0.16 + (pattern.g - 0.5) * 0.055;
	float rock = smoothstep(0.052, 0.23, exposure);
	vec3 scree = mix(vec3(0.191, 0.151, 0.106), sand * 0.78, COLOR.r);
	land = mix(land, scree, smoothstep(0.018, 0.13, exposure));
	vec4 cliff = vec4(0.0);
	if (rock > 0.0) {
		cliff = ur_crossing_cliff(land_pos, pattern, land_lod);
		land = mix(land, cliff.rgb, rock);
	}
	n = ur_cliff_normal(land_pos, n, cliff.a, rock);
	NORMAL = mat3(VIEW_MATRIX) * n;
	// The overview carries a measure of enclosure. Ravines receive
	// less skylight than adjacent open slopes at the same inclination.
	land *= mix(1.0, 0.64, COLOR.a);
	land *= mix(0.82, 1.13, macro) * (1.0 - 0.34 * ur_wetness);
	land = mix(land, vec3(0.025, 0.06, 0.09), COLOR.g);
	float snow = smoothstep(0.0, 0.25, ur_snow_cover * 1.4 - (1.0 - up) * 2.2);
	ALBEDO = mix(land, vec3(0.8, 0.82, 0.86), snow) * ur_cloud_shadow(world_pos, CAMERA_POSITION_WORLD);
	ROUGHNESS = 0.93;
}
"""

var _live: Image
var _texture: ImageTexture
var _dirty: bool = false


static func enabled(config: Dictionary) -> bool:
	return config.get("preset") == "highland_crossing" and float(config.get("size_m", 0.0)) == 2.0 * HALF


## One RGBA16F texel per metre of east-west travel. The collector is
## monotone in X. R stores centre Z, G converts a Z delta to perpendicular
## metres, B stores half-width, A fades out the wear at junctions and ends.
## Computed once on the overview worker from the same bends as the map.
static func road_profile(route: PackedVector2Array, roads: Array, origin: Vector2) -> PackedByteArray:
	var buf := PackedByteArray()
	var half_width: float = 0.0
	for road: Dictionary in roads:
		if int(road["class"]) == 0:
			half_width = float(road["width_m"]) * 0.5
			break
	if route.size() < 2 or not is_finite(half_width) or half_width <= 0.0:
		return buf
	buf.resize(ROAD_SAMPLES * 8)
	for i: int in range(1, route.size()):
		var a: Vector2 = route[i - 1]
		var b: Vector2 = route[i]
		if not a.is_finite() or not b.is_finite() or b.x <= a.x:
			return PackedByteArray()
		var cosine: float = a.direction_to(b).x
		var left: int = maxi(0, ceili(a.x + HALF - 0.5))
		var right: int = mini(ROAD_SAMPLES, ceili(b.x + HALF - 0.5))
		for j: int in range(left, right):
			var x: float = j + 0.5 - HALF
			var z: float = lerpf(a.y, b.y, inverse_lerp(a.x, b.x, x))
			buf.encode_half(8 * j, z)
			buf.encode_half(8 * j + 2, cosine)
			buf.encode_half(8 * j + 4, half_width)
			buf.encode_half(8 * j + 6, smoothstep(1.0, 10.0, minf(x - route[0].x, route[-1].x - x)))
	# Only side streets that actually meet the collector interrupt the
	# tyre paths. Parallel links farther down a block leave them alone.
	for road: Dictionary in roads:
		if int(road["class"]) == 0:
			continue
		var pts: PackedFloat32Array = road["pts"]
		if pts.size() < 4:
			continue
		for end: int in [0, pts.size() - 2]:
			var px: float = origin.x + pts[end] + HALF
			var col: int = floori(px)
			if col < 0 or col >= ROAD_SAMPLES or absf(origin.y + pts[end + 1] - buf.decode_half(8 * col)) > half_width:
				continue
			var gap: float = 0.5 * float(road["width_m"])
			var span: int = ceili(gap + 5.0)
			for j: int in range(maxi(0, col - span), mini(ROAD_SAMPLES, col + span + 1)):
				var fade: float = smoothstep(gap, gap + 5.0, absf(j + 0.5 - px))
				buf.encode_half(8 * j + 6, minf(buf.decode_half(8 * j + 6), fade))
	return buf


## Fade the far canopy out below the 350 m tree line and across the dry
## slopes. Wet surfaces and developed lots retain their own surface.
static func cover_weight(flags: int, elevation: float) -> float:
	if (flags & 7) != TerrainChunkData.AUX_NATURAL:
		return 0.0
	var dry: float = float(flags >> 3) / 31.0
	return (1.0 - smoothstep(0.0, 0.42, dry)) * (1.0 - smoothstep(210.0, 350.0, elevation))


## Worker side. The overview includes both endpoints. Interpolate onto a
## regular grid instead of rounding every fourth sample and drifting by 8 m.
static func build(n: int, heights: PackedFloat32Array, flags: PackedByteArray) -> Dictionary:
	if n < 2 or heights.size() != n * n or flags.size() != n * n:
		return {}
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var habitat := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	verts.resize(GRID * GRID)
	normals.resize(verts.size())
	uv.resize(verts.size())
	habitat.resize(verts.size())
	colors.resize(verts.size())
	indices.resize(6 * (GRID - 1) * (GRID - 1))
	var low: float = INF
	for z: int in GRID:
		var fz: float = float(z) * (n - 1) / (GRID - 1)
		var iz: int = mini(int(fz), n - 2)
		for x: int in GRID:
			var fx: float = float(x) * (n - 1) / (GRID - 1)
			var ix: int = mini(int(fx), n - 2)
			var p: int = iz * n + ix
			var h: float = lerpf(lerpf(heights[p], heights[p + 1], fx - ix),
				lerpf(heights[p + n], heights[p + n + 1], fx - ix), fz - iz)
			low = minf(low, h)
			var i: int = z * GRID + x
			verts[i] = Vector3(x * STEP - HALF, h, z * STEP - HALF)
			uv[i] = Vector2(x, z) / float(GRID - 1)
			var f: int = flags[roundi(fz) * n + roundi(fx)]
			habitat[i] = Vector2(cover_weight(f, h), 0.0)
			colors[i] = Color(float(f >> 3) / 31.0, 1.0 if (f & TerrainChunkData.AUX_WET_BIT) != 0 else 0.0, 0.0, 0.0)
	var w: int = 0
	for z: int in GRID:
		for x: int in GRID:
			var i: int = z * GRID + x
			var dx: float = verts[i + 1 if x < GRID - 1 else i].y - verts[i - 1 if x > 0 else i].y
			var dz: float = verts[i + GRID if z < GRID - 1 else i].y - verts[i - GRID if z > 0 else i].y
			normals[i] = Vector3(-dx, STEP * 2.0, -dz).normalized()
			colors[i].a = enclosure(verts, x, z)
			if x < GRID - 1 and z < GRID - 1:
				indices[w] = i
				indices[w + 1] = i + 1
				indices[w + 2] = i + GRID
				indices[w + 3] = i + 1
				indices[w + 4] = i + GRID + 1
				indices[w + 5] = i + GRID
				w += 6
	# Beyond the playable square, continue each edge's cover down to the
	# horizon ground over 768 m. The four strips share corner positions.
	var edges: Array[PackedInt32Array] = TerrainMeshBuilder.edge_indices(GRID)
	for side: int in edges.size():
		var edge: PackedInt32Array = edges[side]
		if side == 1 or side == 2:
			edge.reverse()
		for k: int in GRID:
			var src: int = edge[k]
			var dst: int = verts.size()
			var v: Vector3 = verts[src]
			verts.append(Vector3(v.x * 1.1875, low - 4.0, v.z * 1.1875))
			normals.append(Vector3.UP)
			uv.append(uv[src])
			habitat.append(habitat[src])
			colors.append(Color(colors[src].r, colors[src].g, 1.0, 0.0))
			if k > 0:
				indices.append(edge[k - 1])
				indices.append(dst - 1)
				indices.append(src)
				indices.append(src)
				indices.append(dst - 1)
				indices.append(dst)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = habitat
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return {"arrays": arrays, "min_height": low}


## Positive principal curvatures over 64 and 256 metre spans. At a saddle
## the open downslope view does not cancel the shadow of both side walls.
## Diagonal neighbours capture channels at any bearing on the grid.
static func enclosure(vertices: PackedVector3Array, x: int, z: int) -> float:
	var i: int = z * GRID + x
	var h: float = vertices[i].y
	var sheltered: float = 0.0
	for r: int in [1, 4]:
		if x < r or z < r or x + r >= GRID or z + r >= GRID:
			break
		var dx: float = vertices[i - r].y + vertices[i + r].y - 2.0 * h
		var dz: float = vertices[i - r * GRID].y + vertices[i + r * GRID].y - 2.0 * h
		var a: int = r * (GRID + 1)
		var b: int = r * (GRID - 1)
		var dxz: float = 0.25 * (vertices[i + a].y + vertices[i - a].y - vertices[i + b].y - vertices[i - b].y)
		var spread: float = sqrt((dx - dz) * (dx - dz) + 4.0 * dxz * dxz)
		var positive: float = maxf(dx + dz, 0.5 * (dx + dz + spread))
		sheltered += maxf(positive, 0.0) / (4.0 * r * STEP)
	return smoothstep(0.015, 0.35, sheltered)


func setup(built: Dictionary, terrain: TerrainRenderer, density: float = 0.0) -> void:
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, built["arrays"])
	mesh = surface
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_live = Image.create(CHUNKS, CHUNKS, false, Image.FORMAT_R8)
	for key: Vector2i in terrain.loaded_keys():
		_mark(key, true)
	_texture = ImageTexture.create_from_image(_live)
	_dirty = false
	terrain.chunk_built.connect(_mark.bind(true))
	terrain.chunk_dropped.connect(_mark.bind(false))
	var shader := Shader.new()
	shader.code = LAND_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("live_chunks", _texture)
	mat.set_shader_parameter("detail_tex", NoiseLib.detail())
	mat.set_shader_parameter("crossing_tree_density", density)
	var c: Color = GroundCover.card_mean_linear()
	mat.set_shader_parameter("meadow", Vector3(c.r, c.g, c.b))
	material_override = mat


func _mark(key: Vector2i, loaded: bool) -> void:
	var px: Vector2i = key + Vector2i.ONE * (CHUNKS / 2)
	if px.x < 0 or px.y < 0 or px.x >= CHUNKS or px.y >= CHUNKS:
		return
	_live.set_pixelv(px, Color.WHITE if loaded else Color.BLACK)
	_dirty = true


## Coalesce all the terrain commits and drops in a frame into one 16 KiB
## upload. No CPU remeshing or texture reads while moving the camera.
func _process(_delta: float) -> void:
	if _dirty:
		_texture.update(_live)
		_dirty = false
