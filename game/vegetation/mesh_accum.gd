class_name MeshAccum
extends RefCounted
## Small accumulator for procedural mesh surfaces (packed arrays, indexed).

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()


func vcount() -> int:
	return verts.size()


func add_vertex(p: Vector3, n: Vector3, uv: Vector2, c: Color) -> int:
	verts.append(p)
	normals.append(n)
	uvs.append(uv)
	colors.append(c)
	return verts.size() - 1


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
	return arr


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
