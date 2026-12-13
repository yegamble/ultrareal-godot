class_name CrossingLandscape
extends MeshInstance3D
## One visual-only surface under Highland Crossing. Its 32 m grid lines up
## with every corner and midpoint of the streamed 64 m terrain chunks.

const CHUNKS: int = 128
const GRID: int = 2 * CHUNKS + 1
const STEP: float = TerrainChunkData.CHUNK_SIZE_M * 0.5
const HALF: float = CHUNKS * STEP

const LAND_SHADER: String = """shader_type spatial;
render_mode diffuse_burley, specular_disabled;
#include "res://materials/weather_inc.gdshaderinc"
global uniform float ur_wetness;
global uniform float ur_snow_cover;
global uniform float ur_grass_dry;
uniform sampler2D live_chunks : filter_linear, repeat_disable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 meadow;
varying vec3 world_pos;
varying float up;

void vertex() {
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
	up = NORMAL.y;
}

void fragment() {
	// Suppress the coarse surface under live tiles. Leave a narrow overlap
	// at the seam to close differences in the two meshes' interpolation.
	vec2 tile = UV * 128.0;
	vec2 edge = abs(fract(tile) - 0.5);
	if (COLOR.b < 0.001 && max(edge.x, edge.y) < 0.44 && texelFetch(live_chunks, ivec2(min(tile, vec2(127.0))), 0).r > 0.5) {
		discard;
	}
	float macro = texture(detail_tex, world_pos.xz / 500.0).r;
	vec3 grass = mix(meadow, meadow * vec3(1.4, 0.96, 0.55), ur_grass_dry);
	vec3 sand = mix(vec3(0.47, 0.4, 0.285), vec3(0.59, 0.52, 0.4), macro);
	vec3 land = mix(grass, sand, smoothstep(0.1, 0.88, COLOR.r));
	float rock = smoothstep(0.025, 0.21, 1.0 - up);
	land = mix(land, vec3(0.24, 0.225, 0.2), rock);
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


## Worker side. The overview includes both endpoints. Interpolate onto a
## regular grid instead of rounding every fourth sample and drifting by 8 m.
static func build(n: int, heights: PackedFloat32Array, flags: PackedByteArray) -> Dictionary:
	if n < 2 or heights.size() != n * n or flags.size() != n * n:
		return {}
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	verts.resize(GRID * GRID)
	normals.resize(verts.size())
	uv.resize(verts.size())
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
			colors[i] = Color(float(f >> 3) / 31.0, 1.0 if (f & TerrainChunkData.AUX_WET_BIT) != 0 else 0.0, 0.0)
	var w: int = 0
	for z: int in GRID:
		for x: int in GRID:
			var i: int = z * GRID + x
			var dx: float = verts[i + 1 if x < GRID - 1 else i].y - verts[i - 1 if x > 0 else i].y
			var dz: float = verts[i + GRID if z < GRID - 1 else i].y - verts[i - GRID if z > 0 else i].y
			normals[i] = Vector3(-dx, STEP * 2.0, -dz).normalized()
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
			colors.append(Color(colors[src].r, colors[src].g, 1.0))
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
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return {"arrays": arrays, "min_height": low}


func setup(built: Dictionary, terrain: TerrainRenderer) -> void:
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
