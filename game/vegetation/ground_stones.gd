class_name GroundStones
extends RefCounted
## Small scree clusters on unsealed, dry terrain in Highland Crossing.
## The worker returns tile-local transforms. Only mesh() touches resources.

const SHADER: Shader = preload("res://vegetation/ground_stones.gdshader")
const RANGE_M: float = 34.0
const CLUSTERS: int = 42
const PIECES: int = 5
static var _mesh: ArrayMesh


## One weathered stone, with a broken shoulder and a buried base. Blend
## planar and radial normals to keep the edges of the facets slightly worn.
static func mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var m := MeshAccum.new()
	var rim := PackedVector3Array([
		Vector3(1.0, -0.1, 0.03), Vector3(0.67, -0.18, 0.74),
		Vector3(-0.14, -0.06, 0.87), Vector3(-0.76, -0.14, 0.53),
		Vector3(-0.94, -0.12, -0.12), Vector3(-0.53, -0.1, -0.77),
		Vector3(0.17, -0.16, -1.0), Vector3(0.84, -0.05, -0.62)])
	var shoulder := PackedVector3Array([
		Vector3(0.62, 0.68, 0.08), Vector3(0.32, 0.76, 0.53),
		Vector3(-0.15, 0.72, 0.65), Vector3(-0.69, 0.48, 0.43),
		Vector3(-0.65, 0.58, -0.13), Vector3(-0.36, 0.61, -0.54),
		Vector3(0.19, 0.86, -0.59), Vector3(0.5, 0.75, -0.42)])
	for i: int in rim.size():
		var j: int = (i + 1) % rim.size()
		_face(m, Vector3(0.12, 1.0, -0.19), shoulder[i], shoulder[j])
		_face(m, rim[i], rim[j], shoulder[i])
		_face(m, rim[j], shoulder[j], shoulder[i])
		_face(m, Vector3(0.0, -0.72, 0.0), rim[j], rim[i])
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("detail_tex", NoiseLib.detail())
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.to_arrays())
	_mesh.surface_set_material(0, mat)
	return _mesh


static func _face(m: MeshAccum, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n: Vector3 = (c - a).cross(b - a).normalized()
	var start: int = m.vcount()
	for p: Vector3 in [a, b, c]:
		m.add_vertex(p, (n + p.normalized() * 0.65).normalized(), Vector2.ZERO, Color.WHITE)
	m.add_tri(start, start + 1, start + 2)


## Scatter from an absolute tile key, independently of the grass RNG and
## camera band. Every candidate draws its numbers before surface tests so
## an edit to one patch does not reshuffle adjacent stones.
static func scatter(data: TerrainChunkData, key: Vector2i, tile_m: float, seed: int, density: float) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key) ^ seed ^ 0x53c4e
	var base := Vector2(key) * tile_m - Vector2(data.key()) * TerrainChunkData.CHUNK_SIZE_M
	var buf := PackedFloat32Array()
	buf.resize(CLUSTERS * PIECES * 16)
	var o: int = 0
	for group: int in CLUSTERS:
		var center := Vector2(rng.randf(), rng.randf()) * tile_m
		var spread: float = rng.randf_range(0.4, 1.55)
		var size: float = rng.randf_range(0.65, 1.2)
		for i: int in PIECES:
			var angle: float = rng.randf() * TAU
			var distance: float = 0.0 if i == 0 else spread * rng.randf()
			var p: Vector2 = (center + Vector2(cos(angle), sin(angle)) * distance).posmod(tile_m)
			var yaw: float = rng.randf() * TAU
			var scale_y: float = rng.randf_range(0.36, 0.85)
			var scale_z: float = rng.randf_range(0.52, 1.0)
			var tint: float = rng.randf()
			var radius: float = size * (0.025 + pow(rng.randf(), 3.0) * (0.22 if i == 0 else 0.09))
			var roll: float = rng.randf()
			var q: Vector2 = p + base
			if data.aux_at_local(q.x, q.y) != TerrainChunkData.AUX_NATURAL:
				continue # includes the water-wet bit
			var w: Color = data.splat_at_local(q.x, q.y)
			var chance: float = w.b * 0.93 + w.a * 0.42 + 0.06 * smoothstep(0.55, 0.95, w.g)
			if roll >= chance * density:
				continue
			var h: float = data.height_at_local(q.x, q.y)
			if not is_finite(h) or h <= data.water_level:
				continue
			# Orient the flat axis to the local slope and sink the entire
			# lower ring beneath the exact mesh triangle at the centre.
			var dx: float = data.height_at_local(q.x - radius, q.y) - data.height_at_local(q.x + radius, q.y)
			var dz: float = data.height_at_local(q.x, q.y - radius) - data.height_at_local(q.x, q.y + radius)
			var up := Vector3(dx, 2.0 * radius, dz).normalized()
			if not up.is_finite() or up.y < 0.58:
				continue
			var b := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(1.0, scale_y, scale_z) * radius)
			buf[o] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = p.x
			buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = h
			buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = p.y
			buf[o + 12] = w.a / maxf(w.a + w.b, 0.1)
			buf[o + 13] = tint
			buf[o + 14] = radius
			buf[o + 15] = scale_y
			o += 16
	buf.resize(o)
	return buf
