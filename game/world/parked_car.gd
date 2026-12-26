class_name ParkedCar
extends RefCounted
## Shared curbside vehicles. Metres, +Z forward. A single opaque surface
## combines glass, rubber, paint and metal. Only the finish varies per instance.
## The POINTS contract and wheel sampling both use the centre at road level.

const FIRST: int = 5
const LAST: int = 7
# Sedan, short hatchback, tall crossover.
const LENGTH: Array[float] = [4.68, 4.04, 4.58]
const WIDTH: Array[float] = [1.82, 1.75, 1.86]
const HEIGHT: Array[float] = [1.45, 1.49, 1.71]
const AXLE: Array[float] = [1.37, 1.25, 1.34] # half wheelbase
const RADIUS: Array[float] = [0.327, 0.301, 0.359]
const CORNER: float = 0.158
const RETURN: float = 0.327
# The shader decodes finish from vertex alpha in tenths.
const GRILLE := Color("191c1f1a")
const VENT := Color("1e20234d")
const LIFTGATE := Color("ffffff80")
const APRON := Color("ffffffb3")
const SIDEWALL := Color("27272ce6")
const PAINT := Color(1, 1, 1, 0)
const GLASS := Color("101a2033")
const SEAL := Color("16191d")
const RUBBER := Color("25252a")
const ALLOY := Color("c4c5c7")
const LIGHT := Color("9aa4b466")
const TAIL := Color("96102066")
const PLATE := Color("dedccc99")
const RIM := Color("c4c5c7cc")
const PALETTE: Array[Color] = [
	Color("e0e1dc"), Color("25272b"), Color("babfc3"), Color("535860"), Color("e5e2da"),
	Color("293e58"), Color("878d90"), Color("8e2029"), Color("38383d"), Color("c7c0b3"),
	Color("dee2e5"), Color("2a4856"), Color("374940"), Color("632633"), Color("b5b7b4"),
]
const FINISH: Shader = preload("res://materials/car.gdshader")
var _m := MeshAccum.new()
var _model: int
var _w: float
var _l: float
var _belt: float
var _r: float
var _coarse: bool


static func is_car(kind: int) -> bool:
	return kind >= FIRST and kind <= LAST


static func paint(key: Vector2i, pos: Vector3) -> Color:
	# Independent of streaming order, road height and floating origin.
	var h: int = hash(Vector4i(key.x, key.y, roundi(pos.x * 100), roundi(pos.z * 100)))
	var finish: Color = PALETTE[posmod(h, PALETTE.size())].srgb_to_linear()
	finish.a = float((h >> 12) & 255) / 255.0
	return finish


## Fit one rigid chassis to the mean longitudinal and transverse grades
## under all four tires. The planner keeps these samples in the same chunk.
static func placement(kind: int, p: Vector3, yaw: float, ground: TerrainChunkData) -> Transform3D:
	var b := Basis(Vector3.UP, yaw)
	if ground == null:
		return Transform3D(b, p)
	var track: float = WIDTH[kind - FIRST] * 0.5 - 0.114
	var half: float = AXLE[kind - FIRST]
	var y: float = 0.0
	var dx: float = 0.0
	var dz: float = 0.0
	for x: float in [-track, track]:
		for z: float in [-half, half]:
			var pt: Vector3 = p + b * Vector3(x, 0, z)
			var h: float = ground.height_at_local(pt.x, pt.z)
			y += h
			dx += h / x
			dz += h / z
	p.y = 0.25 * y
	var normal := Vector3(-dx * 0.25, 1, -dz * 0.25).normalized()
	return Transform3D(b * Basis(Quaternion(Vector3.UP, normal)), p)


func build(kind: int) -> ArrayMesh:
	_model = kind - FIRST
	_w = WIDTH[_model] * 0.5
	_l = LENGTH[_model] * 0.5
	_r = RADIUS[_model]
	_belt = [0.925, 0.94, 1.06][_model]
	_m = MeshAccum.new()
	_geometry(false)
	var full: PackedInt32Array = _m.indices
	_m.indices = PackedInt32Array()
	_geometry(true)
	var reduced: PackedInt32Array = _m.indices
	_m.indices = full
	var mesh := ArrayMesh.new()
	# Godot selects the index buffer by projected error and the viewport's
	# mesh_lod_threshold (4 px on Low, 1 px on High).
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _m.to_arrays(), [], {0.105: reduced})
	var mat := ShaderMaterial.new()
	mat.shader = FINISH
	mesh.surface_set_material(0, mat)
	return mesh


func _geometry(coarse: bool) -> void:
	_coarse = coarse
	_body()
	_cabin()
	for s: float in [-1.0, 1.0]:
		_bumper(s)
		for end: float in [-1.0, 1.0]:
			_wheel(s, end * AXLE[_model])


## Vertex alpha selects the finish. Glass, lenses and plates use a UV
## rectangle. On plain parts UV stores roughness and metalness instead.
func _panel(a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, col: Color, rough: float = 0.32, metal: float = 0.0) -> void:
	var n: Vector3 = (c - a).cross(d - b).normalized()
	if n.dot(out) < 0:
		n = -n
	var uv := Vector2(rough, metal)
	var mapped: bool = col.a > 0.05 and col.a < 0.95
	var i: int = _m.add_vertex(a, n, Vector2.ZERO if mapped else uv, col)
	_m.add_vertex(b, n, Vector2.RIGHT if mapped else uv, col)
	_m.add_vertex(c, n, Vector2.ONE if mapped else uv, col)
	_m.add_vertex(d, n, Vector2.DOWN if mapped else uv, col)
	_m._quad_outward(i, i + 1, i + 2, i + 3)


func _corner_panel(a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	var n: Vector3 = (c - a).cross(b - a).normalized()
	var reverse: bool = n.dot(out) < 0
	if reverse:
		n = -n
	var uv := Vector2(0.32, 0.0)
	var i: int = _m.add_vertex(a, n, uv, PAINT)
	_m.add_vertex(b, n, uv, PAINT)
	_m.add_vertex(c, n, uv, PAINT)
	_m.add_tri(i, i + 2 if reverse else i + 1, i + 1 if reverse else i + 2)


func _box(p: Vector3, size: Vector3, col: Color, rough: float = 0.32, metal: float = 0.0) -> void:
	var axes: Array[Vector3] = [Vector3.RIGHT * size.x * 0.5, Vector3.UP * size.y * 0.5, Vector3.BACK * size.z * 0.5]
	for k: int in 3:
		var u: Vector3 = axes[(k + 1) % 3]
		var v: Vector3 = axes[(k + 2) % 3]
		for s: float in [-1.0, 1.0]:
			var q: Vector3 = p + axes[k] * s
			_panel(q - u - v, q + u - v, q + u + v, q - u + v, q - p, col, rough, metal)


## The lengthwise body skin meets each rounded end at the last column
## of the fascia. Reuse those exact points at both levels of detail.
func _deck(z: float) -> float:
	var back: float = smoothstep(0.25, 1.42, -z)
	var nose: float = smoothstep(0.55, _l - 0.076, z)
	return _belt + 0.048 * back - [0.151, 0.143, 0.124][_model] * nose


func _floor() -> float:
	return 0.191 if _model == 2 else 0.142


func _corner(z: float) -> float:
	return smoothstep(_l - 0.82, _l - RETURN, absf(z))


func _side(s: float, z: float, bottom: float, level: int) -> Vector3:
	var top: float = _deck(z)
	var width: float = _w - 0.046 * _corner(z)
	var hip: float = top - 0.139
	var wheel: float = smoothstep(_floor(), _r, bottom)
	match level:
		0: return Vector3(s * (width - 0.069 + 0.055 * wheel), bottom, z)
		1: return Vector3(s * width, lerpf(bottom, hip, 0.46), z)
		2: return Vector3(s * (width - 0.012), hip, z)
		3: return Vector3(s * (width - 0.021), top - 0.071, z)
		4: return Vector3(s * (width - 0.048), top - 0.029, z)
		_: return Vector3(s * (width - 0.111), top - 0.004, z)


func _body_normal(s: float, z: float, y: float, level: int) -> Vector3:
	var curve: float = 0.19 * smoothstep(0.1, _l, z) - 0.041 * smoothstep(0.2, 1.2, -z)
	var bend: float = signf(z) * (_corner(z) * 0.43 + 0.043 * pow(z / _l, 2.0))
	match level:
		0: return Vector3(s, -0.46 + 0.4 * smoothstep(_floor(), _r, y), bend).normalized()
		1: return Vector3(s, -0.025, bend).normalized()
		2: return Vector3(s, 0.126, bend).normalized()
		3: return Vector3(s, 0.325, bend).normalized()
		4: return Vector3(s * 0.55, 0.82, bend * 0.54 + curve).normalized()
		_: return Vector3(s * 0.13, 1, curve).normalized()


## The fenders need denser sampling than the hood. Loft the lower body
## along the wheel arches and the upper skin along the main stampings.
func _body() -> void:
	var stations: Array[Vector2] = []
	var length: float = _l - RETURN
	var floor_y: float = _floor()
	var arch: float = _r + 0.054
	var steps: int = 4 if _coarse else 10
	stations.append(Vector2(-length, floor_y + 0.085))
	for end: float in [-1.0, 1.0]:
		var z: float = AXLE[_model] * end
		stations.append(Vector2(z - arch - 0.02, floor_y))
		for i: int in steps + 1:
			var theta: float = PI * i / steps
			stations.append(Vector2(z - arch * cos(theta), _r + arch * sin(theta)))
		stations.append(Vector2(z + arch + 0.02, floor_y))
	stations.append(Vector2(length, floor_y + 0.085))
	for s: float in [-1.0, 1.0]:
		var out: Vector3 = Vector3.RIGHT * s
		var lower := PackedInt32Array([0, 2] if _coarse else [0, 1, 2])
		var upper := PackedInt32Array([2, 3, 5] if _coarse else [2, 3, 4, 5])
		var last := -1
		var hood: Array[float] = []
		for i: int in stations.size():
			if i == 0 or i == stations.size() - 1 or i % (steps + 3) in [1, steps + 2] or (not _coarse and i % (steps + 3) == 2 + steps / 2):
				hood.append(stations[i].x)
		var span_end: int = 1
		for i: int in stations.size():
			var z: float = stations[i].x
			var y: float = stations[i].y
			if z > hood[span_end]:
				span_end += 1
			var start: int = _m.vcount()
			for j: int in lower:
				var p: Vector3 = _side(s, z, y, j)
				if j == 2:
					var a: float = hood[span_end - 1]
					var b: float = hood[span_end]
					p = _side(s, a, 0, j).lerp(_side(s, b, 0, j), inverse_lerp(a, b, z))
				_m.add_vertex(p, _body_normal(s, z, y, j), Vector2.ZERO, PAINT)
			if last >= 0:
				for j: int in lower.size() - 1:
					_m._quad_outward(last + j, last + j + 1, start + j + 1, start + j)
				var a: Vector3 = _m.verts[last]
				var b: Vector3 = _m.verts[start]
				var inside := Vector3(-s * 0.24, 0, 0)
				_panel(a, b, b + inside, a + inside, Vector3.DOWN, SEAL, 0.9)
			last = start
		last = -1
		for z: float in hood:
			var start: int = _m.vcount()
			for j: int in upper:
				_m.add_vertex(_side(s, z, 0, j), _body_normal(s, z, 0, j), Vector2.ZERO, PAINT)
			var edge: Vector3 = _m.verts[-1]
			for k: int in range(3, -1, -1):
				if _coarse and k == 2:
					continue
				var u: float = _columns(k)
				var n: Vector3 = Vector3(s * 0.13 * u, 1, _body_normal(s, z, 0, 5).z).normalized()
				_m.add_vertex(Vector3(edge.x * u, edge.y + 0.033 * (1 - u * u), z), n, Vector2.ZERO, PAINT)
			if last >= 0:
				for j: int in start - last - 1:
					_m._quad_outward(last + j, last + j + 1, start + j + 1, start + j)
			last = start
		# A continuous inner wheel liner and undertray close the cutouts.
		var inside := Vector3(s * (_w - 0.226), floor_y, 0)
		var reach := Vector3.BACK * length
		var up := Vector3.UP * (2.0 * _r + 0.068 - floor_y)
		_panel(inside - reach, inside + reach, inside + reach + up, inside - reach + up, out, SEAL, 0.86)
		if not _coarse:
			var span: float = 2.0 * (AXLE[_model] - arch - 0.01)
			var reach_sill := Vector3.BACK * (span * 0.5)
			var lower_sill := Vector3(s * (_w - 0.066), floor_y, 0)
			var lip := Vector3(s * (_w - 0.040), floor_y + 0.024, 0)
			var flank := Vector3(s * (_w - 0.046), floor_y + 0.078, 0)
			_panel(lower_sill - reach_sill, lower_sill + reach_sill, lip + reach_sill, lip - reach_sill, out, SEAL)
			_panel(lip - reach_sill, lip + reach_sill, flank + reach_sill, flank - reach_sill, out, PAINT)
			for z: float in [-0.93, 0.109]:
				_box(Vector3(s * (_w - 0.004), _deck(z) - 0.115, z), Vector3(0.036, 0.026, 0.154), ALLOY, 0.26, 0.73)
	_box(Vector3(0, floor_y, 0), Vector3((_w - 0.226) * 2, 0.045, length * 2), SEAL)


## Cross sections of the greenhouse, from backlight to windscreen. Each
## station specifies edge z/y, forward bow and crown rise across the roof.
func _cabin() -> void:
	var rear: float = [-1.78, -1.84, -2.06][_model]
	var front: float = [1.19, 1.14, 1.29][_model]
	var back: float = [-0.99, -1.40, -1.61][_model]
	var brow: float = [0.20, 0.35, 0.47][_model]
	var roof: float = HEIGHT[_model]
	var rise: float = roof - _belt
	var rows: Array[Vector4] = [
		Vector4(rear, _belt + 0.003, -0.073, 0.043),
		Vector4(lerpf(rear, back, 0.33), _belt + rise * 0.31, -0.104, 0.044),
		Vector4(lerpf(rear, back, 0.72), _belt + rise * 0.64, -0.092, 0.057),
		Vector4(back, roof - 0.126, -0.071, 0.061),
		Vector4(back + 0.203, roof - 0.083, -0.035, 0.058),
		Vector4(-0.318, roof - 0.056, 0, 0.056),
		Vector4(-0.227, roof - 0.056, 0, 0.056),
		Vector4(brow - 0.15, roof - 0.073, 0.036, 0.055),
		Vector4(brow, roof - 0.107, 0.071, 0.060),
		Vector4(lerpf(brow, front, 0.23), _belt + rise * 0.61, 0.106, 0.066),
		Vector4(lerpf(brow, front, 0.61), _belt + rise * 0.314, 0.151, 0.049),
		Vector4(front, _belt - 0.044, 0.134, 0.026),
	]
	var across: Array[float] = [0.0, 0.58, 0.91, 1.0]
	if _coarse:
		across = [0.0, 1.0]
	for s: float in [-1.0, 1.0]:
		var rail: Array[Vector3] = []
		for row: Vector4 in rows:
			rail.append(_arch(row, s))
		for j: int in rows.size() - 1:
			if _coarse and j in [1, 4, 7, 9]:
				continue
			var step: int = 2 if _coarse and j in [0, 3, 6, 8] else 1
			var wind: bool = j < 3 or j >= 8
			var vy: float = j / 3.0 if j < 3 else (11 - j) / 3.0
			var dy: float = 1.0 / 3.0 if j < 3 else -1.0 / 3.0
			for k: int in across.size() - 1:
				var glass: bool = wind and (_coarse or k < across.size() - 2)
				var u: float = across[k] * s
				var v: float = across[k + 1] * s
				var start: int = _m.vcount()
				for i: int in 4:
					var t: float = v if i == 1 or i == 2 else u
					var r: int = j + step * (i / 2)
					var along: Vector3 = _arch(rows[mini(r + 1, 11)], t) - _arch(rows[maxi(r - 1, 0)], t)
					var transverse: Vector3 = _arch(rows[r], t + 0.01) - _arch(rows[r], t - 0.01)
					var n: Vector3 = along.cross(transverse).normalized()
					var uv := Vector2(0.5 + 0.5 * t / (1.0 if _coarse else 0.91), vy + step * dy * (i / 2))
					_m.add_vertex(_arch(rows[r], t), n, uv, GLASS if glass else PAINT)
				_m._quad_outward(start, start + 1, start + 2, start + 3)
		_side_windows(s, rail)
		if not _coarse and _model != 0:
			# A thin roof extension shelters the rear wiper on the taller hatchbacks.
			for k: int in 2:
				var a: Vector3 = _arch(rows[3], s * k * 0.465)
				var b: Vector3 = _arch(rows[3], s * (k + 1) * 0.465)
				var lip := Vector3(0.0, 0.016, -0.108)
				var down := Vector3.DOWN * 0.028
				_panel(a, b, b + lip, a + lip, Vector3.UP, PAINT)
				_panel(a + lip, b + lip, b + lip + down, a + lip + down, Vector3.FORWARD, SEAL)
				_panel(a, b, b + lip + down, a + lip + down, Vector3.DOWN, SEAL)
		if not _coarse:
			_box(Vector3(s * (_w - 0.012), _belt + 0.092, front - 0.34), Vector3(0.22, 0.041, 0.069), SEAL)
			_mirror(s, front)
			if _model == 2:
				for j: int in range(3, 8):
					var a: Vector3 = _arch(rows[j], s * 0.83)
					var b: Vector3 = _arch(rows[j + 1], s * 0.83)
					var up := Vector3.UP * 0.045
					var inboard := Vector3.LEFT * s * 0.057
					_panel(a, b, b + up, a + up, Vector3.RIGHT * s, SEAL)
					_panel(a + up, b + up, b + up + inboard, a + up + inboard, Vector3.UP, ALLOY, 0.29, 0.58)
					_panel(a + inboard, b + inboard, b + up + inboard, a + up + inboard, Vector3.LEFT * s, SEAL)


func _arch(row: Vector4, t: float) -> Vector3:
	var h: float = clampf((row.y - _belt) / (HEIGHT[_model] - _belt), 0, 1)
	var half: float = _w * (0.909 - 0.10 * h - 0.114 * h * h)
	var bow: float = 1.0 - t * t
	return Vector3(half * t, row.y + row.w * bow, row.x + row.z * bow)


## Sweep each pane down from the roof rail to a rising window sill. Project
## one UV rectangle over each whole pane so the seals meet at the pillars.
func _side_windows(s: float, rail: Array[Vector3]) -> void:
	var out := Vector3.RIGHT * s
	var rear: float = rail[0].z
	var front: float = rail[-1].z
	var z: Array[float] = [
		rear, rear + (0.43 if _model == 0 else 0.218), rail[2].z - 0.06, rail[3].z,
		rail[4].z, -0.238, -0.131, rail[7].z + 0.23, rail[8].z + 0.412,
		rail[9].z + 0.374, front - 0.104, front]
	var bottom: Array[Vector3] = []
	var glass_top: Array[Vector3] = []
	for i: int in rail.size():
		var t: float = inverse_lerp(front, rear, z[i])
		var kick: float = 0.105 * t * t + 0.042 * smoothstep(0.65, 1.0, t)
		bottom.append(Vector3(s * _w * 0.909, _belt + 0.006 + kick, z[i]))
		glass_top.append(rail[i] + Vector3(s * 0.009, -0.032, 0.0))
	bottom[0] = rail[0]
	bottom[-1] = rail[-1]
	if _coarse:
		# Reuse the reduced roof stations so the distant silhouette stays closed.
		var keys := PackedInt32Array([2, 3, 5, 6, 8, 10])
		for idx: int in keys:
			bottom[idx].y = _belt - 0.06
		_corner_panel(rail[0], rail[2], bottom[2], out)
		_corner_panel(rail[-1], rail[10], bottom[10], out)
		for k: int in keys.size() - 1:
			var a: int = keys[k]
			var b: int = keys[k + 1]
			_panel(bottom[a], bottom[b], rail[b], rail[a], out, SEAL if a == 5 else GLASS)
		return
	_corner_panel(rail[0], rail[1], bottom[1], out)
	_corner_panel(rail[-1], rail[-2], bottom[-2], out)
	for i: int in range(1, 10):
		var a: Vector3 = bottom[i]
		var b: Vector3 = bottom[i + 1]
		var c: Vector3 = glass_top[i + 1]
		var d: Vector3 = glass_top[i]
		var glass: bool = i != 5 and i > 1
		_panel(a, b, c, d, out, GLASS if glass else (SEAL if i == 5 else PAINT))
		if glass:
			var lo: int = 2 if i < 5 else 6
			var hi: int = 5 if i < 5 else 10
			for j: int in 4:
				var k: int = i + (1 if j == 1 or j == 2 else 0)
				_m.uvs[-4 + j] = Vector2(inverse_lerp(z[lo], z[hi], z[k]), float(j / 2))
				_m.normals[-4 + j] = Vector3(s, 0.17 + 0.24 * (j / 2), 0.097 * z[k]).normalized()
		_panel(d, c, rail[i + 1], rail[i], out, PAINT)
		var lower := Vector3.DOWN * 0.014
		_panel(a, b, b + lower, a + lower, out, ALLOY, 0.26, 0.78)
		var y: float = _belt - 0.074
		_panel(a + lower, b + lower, Vector3(b.x, y, b.z), Vector3(a.x, y, a.z), out, PAINT)
	_corner_panel(rail[0], bottom[1], Vector3(bottom[1].x, _belt - 0.074, bottom[1].z), out)
	_corner_panel(rail[-1], bottom[-2], Vector3(bottom[-2].x, _belt - 0.074, bottom[-2].z), out)


## The lens faces slightly in toward the driver. A dark rim surrounds
## the glass and the painted shell narrows toward the front of the car.
func _mirror(s: float, front: float) -> void:
	var centre := Vector3(s * (_w + 0.049), _belt + 0.139, front - 0.388)
	var axis := Vector3(0.974 * s, 0, -0.225)
	var back := Vector3(-0.225 * s, 0, -0.974).normalized()
	var ring: Array[Vector2] = [
		Vector2(-1, -0.47), Vector2(-0.79, -1), Vector2(0.72, -0.91), Vector2(1, -0.4),
		Vector2(0.98, 0.5), Vector2(0.61, 0.93), Vector2(-0.75, 1), Vector2(-1, 0.59)]
	var nose: Vector3 = centre - back * 0.12
	for i: int in ring.size():
		var a: Vector2 = ring[i]
		var b: Vector2 = ring[(i + 1) % ring.size()]
		var u: Vector3 = axis * (a.x * 0.098) + Vector3.UP * (a.y * 0.058)
		var v: Vector3 = axis * (b.x * 0.098) + Vector3.UP * (b.y * 0.058)
		var p: Vector3 = centre + 0.65 * u - back * 0.085
		var q: Vector3 = centre + 0.65 * v - back * 0.085
		_panel(centre + u, centre + v, q, p, u + v, PAINT if i != 1 else SEAL)
		_m.normals[-4] = u.normalized()
		_m.normals[-3] = v.normalized()
		_m.normals[-2] = (v.normalized() - back).normalized()
		_m.normals[-1] = (u.normalized() - back).normalized()
		_corner_panel(p, q, nose, -back)
		_m.normals[-3] = (u.normalized() - back).normalized()
		_m.normals[-2] = (v.normalized() - back).normalized()
		_m.normals[-1] = -back
		var l: Vector3 = centre + u * 0.87 - back * 0.005
		var r: Vector3 = centre + v * 0.87 - back * 0.005
		_panel(centre + u, centre + v, r, l, back, SEAL)
		var j: int = _m.add_vertex(centre - back * 0.005, back, Vector2(0.5, 0.5), GLASS)
		_m.add_vertex(l, back, a * 0.5 + Vector2(0.5, 0.5), GLASS)
		_m.add_vertex(r, back, b * 0.5 + Vector2(0.5, 0.5), GLASS)
		_m.add_tri(j, j + (1 if s > 0 else 2), j + (2 if s > 0 else 1))


func _columns(i: int) -> float:
	return [0.0, 0.471, 0.731, 0.963, 1.0][i]


## A curved end section shares its last column with the fender. Its upper
## edge rolls back into the hood. The lower edge tucks under the bumper.
func _end_point(s: float, end: float, col: int, row: int) -> Vector3:
	var z: float = end * (_l - RETURN)
	var edge: Vector3 = _side(s, z, _floor() + 0.085, row)
	if col == 4:
		return edge
	var u: float = _columns(col)
	var top: float = _deck(z)
	var front: bool = end > 0
	var lamp: float = top - ([0.106, 0.091, 0.126][_model] if front else 0.146) + 0.043 * u * u
	var depth: float = [0.127, 0.0, 0.027, 0.061, 0.151, RETURN][row]
	var y: float
	match row:
		0: y = _floor() + 0.052 + 0.028 * u * u
		1: y = _floor() + 0.219 - 0.046 * u * u
		2: y = lamp - [0.126, 0.113, 0.139, 0.098][col] * [0.92, 1.0, 1.13][_model]
		3: y = lamp
		4: y = top - 0.007 - 0.021 * u * u
		_: y = top + 0.029 - 0.033 * u * u
	var setback: float = depth + (RETURN - depth) * [0.0, 0.048, 0.152, 0.427][col]
	if row == 3 and col == 3:
		setback = CORNER
	return Vector3(edge.x * u, y, end * (_l - setback))


func _bumper(end: float) -> void:
	var front: bool = end > 0
	var out := Vector3.BACK * end
	var rows := PackedInt32Array([0, 2, 3, 5] if _coarse else [0, 1, 2, 3, 4, 5])
	var cols := PackedInt32Array([0, 1, 3, 4] if _coarse else [0, 1, 2, 3, 4])
	for s: float in [-1.0, 1.0]:
		for i: int in rows.size() - 1:
			var row: int = rows[i]
			for j: int in cols.size() - 1:
				var col: int = cols[j]
				var finish := PAINT
				if row == 1:
					finish = APRON if front else LIFTGATE
				elif row == 2:
					if col > 0:
						finish = LIGHT if front else TAIL
					elif front:
						finish = GRILLE
				elif row == 0:
					finish = (VENT if front and col < 3 else SEAL) if not _coarse else PAINT
				var start: int = _m.vcount()
				for k: int in 4:
					var c: int = cols[j + (1 if k == 1 or k == 2 else 0)]
					var r: int = rows[i + k / 2]
					var p: Vector3 = _end_point(s, end, c, r)
					var across: Vector3 = _end_point(s, end, mini(4, c + 1), r) - _end_point(s, end, maxi(0, c - 1), r)
					var up: Vector3 = _end_point(s, end, c, mini(5, r + 1)) - _end_point(s, end, c, maxi(0, r - 1))
					var n: Vector3 = across.cross(up).normalized() * s * end
					if c == 4:
						n = _body_normal(s, p.z, p.y, r)
					elif r == 5:
						n = Vector3(s * 0.043 * c, 1.0, 0.194 if front else -0.088).normalized()
					elif c == 0:
						n = Vector3(0, n.y, n.z).normalized()
					var uv := Vector2(0.71, 0.0)
					if finish == LIGHT or finish == TAIL:
						uv = Vector2([0.0, 0.0, 0.384, 0.711, 1.0][c], 1.0 - k / 2)
					elif finish == LIFTGATE or finish == APRON:
						uv = Vector2(_columns(c), 1.0 - k / 2)
					elif finish == GRILLE or finish == VENT:
						uv = Vector2(c if finish == GRILLE else c / 3.0, 1.0 - k / 2)
					_m.add_vertex(p, n, uv, finish)
				_m._quad_outward(start, start + 1, start + 2, start + 3)
	if _coarse:
		return
	var z: float = _l * end
	var plate := Vector3(0, _floor() + (0.307 if front else 0.422), z + end * 0.003)
	_box(plate, Vector3(0.35, 0.175, 0.027), SEAL)
	var h := Vector3.RIGHT * 0.159 * end
	var v := Vector3.UP * 0.076
	plate += out * 0.015
	_panel(plate - h - v, plate + h - v, plate + h + v, plate - h + v, out, PLATE)
	# A small oval badge with a raised rim.
	var centre := Vector3(0, _deck(z - end * RETURN) - ([0.156, 0.149, 0.186][_model] if front else 0.195), z - end * 0.029)
	for j: int in 10:
		var a: Vector3 = Vector3.RIGHT.rotated(out, TAU * j / 10.0) * Vector3(0.055, 0.029, 0.0)
		var b: Vector3 = Vector3.RIGHT.rotated(out, TAU * (j + 1) / 10.0) * Vector3(0.055, 0.029, 0.0)
		var start: int = _m.add_vertex(centre + out * 0.011, out, Vector2(0.27, 0.76), ALLOY)
		_m.add_vertex(centre + a, (out + a * 9.0).normalized(), Vector2(0.23, 0.84), ALLOY)
		_m.add_vertex(centre + b, (out + b * 9.0).normalized(), Vector2(0.23, 0.84), ALLOY)
		_m.add_tri(start, start + 2, start + 1)


func _wheel(s: float, z: float) -> void:
	var count: int = 8 if _coarse else 20
	var hub := Vector3(s * (_w - 0.114), _r, z)
	var out := Vector3(s, 0, 0)
	var rim: float = _r * (0.59 if _model == 2 else 0.66)
	var centre: Vector3 = hub + out * 0.092
	for i: int in count:
		var a: Vector3 = Vector3.UP.rotated(out, TAU * i / count)
		var b: Vector3 = Vector3.UP.rotated(out, TAU * (i + 1) / count)
		var p: Vector3 = hub + a * _r
		var q: Vector3 = hub + b * _r
		_panel(p - out * 0.096, q - out * 0.096, q + out * 0.079, p + out * 0.079, a + b, SEAL, 0.89)
		_m.normals[-4] = a
		_m.normals[-3] = b
		_m.normals[-2] = (b + out * 0.24).normalized()
		_m.normals[-1] = (a + out * 0.24).normalized()
		if not _coarse:
			_panel(p + out * 0.079, q + out * 0.079, centre + b * (_r - 0.016), centre + a * (_r - 0.016), out, RUBBER, 0.79)
			_m.normals[-4] = (a + out * 0.24).normalized()
			_m.normals[-3] = (b + out * 0.24).normalized()
			_m.normals[-2] = (out + b * 0.28).normalized()
			_m.normals[-1] = (out + a * 0.28).normalized()
		var outer: float = _r if _coarse else _r - 0.016
		_panel(centre + a * outer, centre + b * outer, centre + b * rim, centre + a * rim, out, RUBBER if _coarse else SIDEWALL, 0.82)
		_m.normals[-4] = (out + a * 0.28).normalized()
		_m.normals[-3] = (out + b * 0.28).normalized()
		_m.normals[-2] = (out - b * 0.21).normalized()
		_m.normals[-1] = (out - a * 0.21).normalized()
		# One shallow dish with continuous radial coordinates. At distance
		# keep a plain darker alloy face instead of subpixel spokes.
		var uv := Vector2(0.41, 0.51)
		var finish := Color("83858a") if _coarse else RIM
		var i0: int = _m.add_vertex(centre - out * 0.018, out, uv if _coarse else Vector2.ZERO, finish)
		for d: Vector3 in [a, b]:
			var n: Vector3 = (out - d * 0.18).normalized()
			_m.add_vertex(centre + d * rim, n, uv if _coarse else Vector2(d.y, s * d.z), finish)
		_m.add_tri(i0, i0 + 2, i0 + 1)
