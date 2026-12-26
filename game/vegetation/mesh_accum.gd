class_name MeshAccum
extends RefCounted
## Small accumulator for procedural mesh surfaces (packed arrays, indexed).

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
## Tree surfaces (bark + foliage in one surface) also carry UV2 (x = part:
## 0 bark, 1 foliage; y = per-card random) and tangents (4 floats per vertex:
## xyz + binormal sign, Godot convention: binormal = cross(N, T) * w points
## to the image's up, -V). Off for grass (smaller vertex format).
var extra: bool = false
var uv2s := PackedVector2Array()
var tangents := PackedFloat32Array()


func vcount() -> int:
	return verts.size()


func add_vertex(p: Vector3, n: Vector3, uv: Vector2, c: Color) -> int:
	verts.append(p)
	normals.append(n)
	uvs.append(uv)
	colors.append(c)
	if extra:
		var t: Vector3 = n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
		uv2s.append(Vector2.ZERO)
		tangents.append_array(PackedFloat32Array([t.x, t.y, t.z, 1.0]))
	return verts.size() - 1


## Vertex with tangent (made orthogonal to [param n]) and UV2.
func add_vertex_t(p: Vector3, n: Vector3, t: Vector3, w: float, uv: Vector2, uv2: Vector2, c: Color) -> int:
	verts.append(p)
	normals.append(n)
	uvs.append(uv)
	colors.append(c)
	var tt: Vector3 = (t - n * n.dot(t))
	tt = tt.normalized() if tt.length_squared() > 1e-10 else n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	uv2s.append(uv2)
	tangents.append_array(PackedFloat32Array([tt.x, tt.y, tt.z, w]))
	return verts.size() - 1


## Appends another accumulator (same [member extra] layout).
func append(o: MeshAccum) -> void:
	var off: int = verts.size()
	verts.append_array(o.verts)
	normals.append_array(o.normals)
	uvs.append_array(o.uvs)
	colors.append_array(o.colors)
	if extra:
		uv2s.append_array(o.uv2s)
		tangents.append_array(o.tangents)
	for i: int in o.indices:
		indices.append(i + off)


## Plain-data copy (disk cache of generated meshes).
func to_dict() -> Dictionary:
	return {"v": verts, "n": normals, "uv": uvs, "c": colors, "i": indices, "x": extra, "uv2": uv2s, "t": tangents}


static func from_dict(d: Dictionary) -> MeshAccum:
	var a := MeshAccum.new()
	a.verts = d["v"]
	a.normals = d["n"]
	a.uvs = d["uv"]
	a.colors = d["c"]
	a.indices = d["i"]
	a.extra = d["x"]
	a.uv2s = d["uv2"]
	a.tangents = d["t"]
	return a


func tri_count() -> int:
	return indices.size() / 3


## Triangle with Godot's clockwise front-face winding as seen from the normal side.
func add_tri(a: int, b: int, c: int) -> void:
	indices.append(a)
	indices.append(b)
	indices.append(c)


func is_empty() -> bool:
	return indices.is_empty()


func to_arrays() -> Array:
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = indices
	if extra:
		arr[Mesh.ARRAY_TEX_UV2] = uv2s
		arr[Mesh.ARRAY_TANGENT] = tangents
	return arr


## Bark tube along a polyline with UVs in metres: U runs around the
## circumference in a whole number of texture tiles ([param tile_u] metres
## each; the count follows the base circumference, at least 1), V is metres
## along the tube. The shader divides by the tile size. Colour: r = sway
## weight per point, b = branch phase, a = AO. [param ao] per point (or empty).
func add_bark_tube(points: PackedVector3Array, radii: PackedFloat32Array, sides: int, sway: PackedFloat32Array, phase: float, tile_u: float, ao: PackedFloat32Array = PackedFloat32Array()) -> void:
	var rings: int = points.size()
	var base: int = verts.size()
	var reps: int = maxi(1, roundi(TAU * radii[0] / tile_u))
	var u_len: float = float(reps) * tile_u
	var vacc: float = 0.0
	var bx_prev := Vector3.ZERO
	for i: int in rings:
		var p: Vector3 = points[i]
		var dir: Vector3
		if i == 0:
			dir = (points[1] - points[0]).normalized()
		elif i == rings - 1:
			dir = (points[i] - points[i - 1]).normalized()
		else:
			dir = (points[i + 1] - points[i - 1]).normalized()
		# Parallel transport of the ring frame (no twist between rings).
		var bx: Vector3
		if i == 0:
			var ref: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
			bx = dir.cross(ref).normalized()
		else:
			bx = (bx_prev - dir * dir.dot(bx_prev)).normalized()
		bx_prev = bx
		var by: Vector3 = dir.cross(bx).normalized()
		if i > 0:
			vacc += points[i].distance_to(points[i - 1])
		var a_o: float = ao[i] if i < ao.size() else 1.0
		for s: int in sides + 1:
			var a: float = TAU * float(s) / float(sides)
			var n: Vector3 = (bx * cos(a) + by * sin(a)).normalized()
			var t: Vector3 = (-bx * sin(a) + by * cos(a)).normalized()
			# UV2.y: the limb radius at this ring (m; the shader darkens thin twigs).
			add_vertex_t(p + n * radii[i], n, t, -1.0, Vector2(float(s) / float(sides) * u_len, vacc), Vector2(0.0, minf(radii[i], 1.9)), Color(sway[i], 0.0, phase, a_o))
	for i: int in rings - 1:
		for s: int in sides:
			var a0: int = base + i * (sides + 1) + s
			var a1: int = a0 + 1
			var b0: int = a0 + sides + 1
			var b1: int = b0 + 1
			_quad_outward(a0, a1, b1, b0)


## Foliage card shaped by an atlas sprite outline (convex polygon, metres,
## origin at the stem base, +y to the tip): stem base at [param base], tip
## direction [param up], card facing [param face] (made orthogonal to [param
## up]), scaled to [param length] metres. Vertex normals blend the crown
## normal (from the crown centre/radii) with the card normal
## ([param crown_w] of the crown). UV2 = (1, [param rnd]).
## [param centre_fan] adds a vertex at the mean of the outline for bending.
func add_sprite_card(sprite: Dictionary, base: Vector3, up: Vector3, face: Vector3, length: float, crown_c: Vector3, crown_r: Vector3, crown_w: float, col: Color, rnd: float, mirror: bool = false, centre_fan: bool = false) -> void:
	var y: Vector3 = up.normalized()
	var f: Vector3 = face - y * y.dot(face)
	if f.length_squared() < 1e-6:
		f = y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD)
	f = f.normalized()
	var x: Vector3 = y.cross(f)
	# Mirrored: the image flipped left-right on the card (x negated; the
	# tangent follows the image's +U, so the binormal sign flips too).
	var sx: float = -1.0 if mirror else 1.0
	var pm: PackedVector2Array = sprite["polygon_m"]
	var pu: PackedVector2Array = sprite["polygon_uv"]
	var s: float = length / float(sprite["length_m"])
	var first: int = verts.size()
	for k: int in pm.size():
		var p: Vector3 = base + (x * pm[k].x * sx + y * pm[k].y) * s
		var rel: Vector3 = (p - crown_c) / crown_r
		var cn: Vector3 = rel.normalized() if rel.length_squared() > 1e-4 else Vector3.UP
		cn = (cn + Vector3.UP * 0.3).normalized()
		var n: Vector3 = (cn * crown_w + f * (1.0 - crown_w)).normalized()
		add_vertex_t(p, n, x * sx, sx, pu[k], Vector2(1.0, rnd), col)
	if centre_fan:
		var centre := Vector3.ZERO
		var uv := Vector2.ZERO
		for k: int in pm.size():
			centre += verts[first + k]
			uv += pu[k]
		var hub: int = add_vertex_t(centre / pm.size(), f, x * sx, sx, uv / pm.size(), Vector2(1.0, rnd), col)
		for k: int in pm.size():
			var a: int = first + k
			var b: int = first + (k + 1) % pm.size()
			if mirror:
				add_tri(hub, a, b)
			else:
				add_tri(hub, b, a)
		return
	# Fan from the first rim vertex, with the same winding in either orientation.
	for k: int in range(1, pm.size() - 1):
		if mirror:
			add_tri(first, first + k, first + k + 1)
		else:
			add_tri(first, first + k + 1, first + k)


## Tapered tube along a polyline (bark). [param radii] per point.
## Colour r = sway weight per point, b = branch phase, a = AO.
func add_tube(points: PackedVector3Array, radii: PackedFloat32Array, sides: int, sway: PackedFloat32Array, phase: float, v_scale: float = 1.0) -> void:
	var rings: int = points.size()
	var base: int = verts.size()
	var vacc: float = 0.0
	for i: int in rings:
		var p: Vector3 = points[i]
		var dir: Vector3
		if i == 0:
			dir = (points[1] - points[0]).normalized()
		elif i == rings - 1:
			dir = (points[i] - points[i - 1]).normalized()
		else:
			dir = (points[i + 1] - points[i - 1]).normalized()
		var ref: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
		var bx: Vector3 = dir.cross(ref).normalized()
		var by: Vector3 = dir.cross(bx).normalized()
		if i > 0:
			vacc += points[i].distance_to(points[i - 1])
		for s: int in sides + 1:
			var a: float = TAU * float(s) / float(sides)
			var n: Vector3 = (bx * cos(a) + by * sin(a)).normalized()
			add_vertex(p + n * radii[i], n, Vector2(float(s) / float(sides), vacc * v_scale), Color(sway[i], 0.0, phase, 1.0))
	for i: int in rings - 1:
		for s: int in sides:
			var a0: int = base + i * (sides + 1) + s
			var a1: int = a0 + 1
			var b0: int = a0 + sides + 1
			var b1: int = b0 + 1
			_quad_outward(a0, a1, b1, b0)


## Adds a quad choosing the winding whose face normal agrees with the vertex normals.
func _quad_outward(a: int, b: int, c: int, d: int) -> void:
	var fn: Vector3 = (verts[c] - verts[a]).cross(verts[b] - verts[a])
	if fn.dot(normals[a] + normals[c]) >= 0.0:
		add_tri(a, b, c)
		add_tri(a, c, d)
	else:
		add_tri(a, c, b)
		add_tri(a, d, c)


## Leaf card: quad centred at [param c] spanned by [param u] / [param v] (half extents).
func add_card(c: Vector3, u: Vector3, v: Vector3, n: Vector3, col: Color, uv_rect: Rect2 = Rect2(0, 0, 1, 1)) -> void:
	var i0: int = add_vertex(c - u - v, n, uv_rect.position + Vector2(0, uv_rect.size.y), col)
	var i1: int = add_vertex(c + u - v, n, uv_rect.position + uv_rect.size, col)
	var i2: int = add_vertex(c + u + v, n, uv_rect.position + Vector2(uv_rect.size.x, 0), col)
	var i3: int = add_vertex(c - u + v, n, uv_rect.position, col)
	add_tri(i0, i2, i1)
	add_tri(i0, i3, i2)
