class_name HumanMesh
extends RefCounted
## Builds a skinned humanoid surface from BodyParams, in the rest pose of
## HumanSkeleton (feet on y = 0, facing +Z). Worker-thread safe: returns
## surface arrays; the caller creates the ArrayMesh on the main thread.
##
## Construction: lofted generalized cylinders with superellipse cross sections
## (trunk + neck + head as one loft, arms, legs, hand paddles with thumbs,
## shoes), plus shells for hair styles and beards and tube frames for glasses.
## Anatomical detail (nose, brows, lips, chin, ears, bust, pecs, buttocks,
## calves) is radial displacement on those sections; eyes, brows and lips are
## painted by the shader from the face coordinates in UV.
##
## Vertex data:
##   CUSTOM0 = (part, coord, around, ao)  part: see PART_*; coord: trunk y / H,
##             arm / leg distance from the shoulder / hip (0..1); around: angle / TAU
##   UV      = face coordinates (x, y - eye) / head height on head vertices,
##             else (around, coord)
##   BONES / WEIGHTS: 4 influences
##   CUSTOM1 (crowd templates only) = (segment a, segment b, weight of b, 0)

const PART_TRUNK: float = 0.0
const PART_ARM: float = 1.0
const PART_LEG: float = 2.0
const PART_HAND: float = 3.0
const PART_SHOE: float = 4.0
const PART_HAIR: float = 5.0
const PART_HAIR_LONG: float = 6.0
const PART_BEARD: float = 7.0
const PART_GLASSES: float = 8.0
const PART_HEAD: float = 9.0
const PART_PONYTAIL: float = 10.0

const DETAIL_NEAR: int = 0
const DETAIL_CROWD: int = 1

var p: BodyParams
var detail: int = DETAIL_NEAR
var crowd: bool = false
var j: PackedVector3Array

var _v := PackedVector3Array()
var _uv := PackedVector2Array()
var _c0 := PackedFloat32Array()
var _c1 := PackedFloat32Array()
var _bones := PackedInt32Array()
var _w := PackedFloat32Array()
var _idx := PackedInt32Array()
# scratch weight accumulator (bone, weight) x 4
var _wb := PackedInt32Array([0, 0, 0, 0])
var _ww := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])


## Surface arrays for [param params]. [param for_crowd] builds the low-poly
## template used by the crowd MultiMesh (adds CUSTOM1 limb segments and every
## hair style part so the shader can pick one per instance).
static func build(params: BodyParams, for_crowd: bool = false) -> Array:
	var m := HumanMesh.new()
	m.p = params
	m.crowd = for_crowd
	m.detail = DETAIL_CROWD if for_crowd else DETAIL_NEAR
	m.j = HumanSkeleton.joints(params)
	return m._build()


## Mesh format flags for [method build] arrays.
static func format_flags(for_crowd: bool) -> int:
	var f: int = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if for_crowd:
		f |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	return f


## Creates the ArrayMesh (main thread).
static func to_mesh(arrays: Array, for_crowd: bool = false) -> ArrayMesh:
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format_flags(for_crowd))
	return am


func _build() -> Array:
	var near: bool = detail == DETAIL_NEAR
	_trunk(52 if near else 14)
	for side: int in 2:
		var sg: float = 1.0 if side == 0 else -1.0
		_arm(sg, 14 if near else 6)
		_hand(sg, 12 if near else 5)
		_leg(sg, 16 if near else 7)
		_shoe(sg, 14 if near else 6)
	if crowd:
		_hair_shell(12, BodyParams.HAIR_SHORT, PART_HAIR)
		_hair_curtain(10, PART_HAIR_LONG)
		_ponytail(5, PART_PONYTAIL)
	else:
		match p.hair_style:
			BodyParams.HAIR_LONG:
				_hair_shell(36, p.hair_style, PART_HAIR)
				_hair_curtain(28, PART_HAIR_LONG)
			BodyParams.HAIR_PONYTAIL:
				_hair_shell(36, p.hair_style, PART_HAIR)
				_ponytail(10, PART_PONYTAIL)
			_:
				_hair_shell(36, p.hair_style, PART_HAIR)
		if p.beard:
			_beard(28)
		if p.glasses:
			_glasses()
	var n: PackedVector3Array = _normals()
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = _uv
	arr[Mesh.ARRAY_CUSTOM0] = _c0
	if crowd:
		arr[Mesh.ARRAY_CUSTOM1] = _c1
		# White vertex colour: the shader reads the MultiMesh instance colour
		# through COLOR (vertex colour x instance colour).
		var white := PackedColorArray()
		white.resize(_v.size())
		white.fill(Color(1, 1, 1, 1))
		arr[Mesh.ARRAY_COLOR] = white
	arr[Mesh.ARRAY_BONES] = _bones
	arr[Mesh.ARRAY_WEIGHTS] = _w
	arr[Mesh.ARRAY_INDEX] = _idx
	return arr


# --- vertex helpers -------------------------------------------------------------------------

func _wreset() -> void:
	for i: int in 4:
		_wb[i] = 0
		_ww[i] = 0.0


func _wadd(bone: int, w: float) -> void:
	if w <= 0.0:
		return
	for i: int in 4:
		if _ww[i] > 0.0 and _wb[i] == bone:
			_ww[i] += w
			return
	var mi: int = 0
	for i: int in range(1, 4):
		if _ww[i] < _ww[mi]:
			mi = i
	if _ww[mi] < w:
		_wb[mi] = bone
		_ww[mi] = w


func _vert(pos: Vector3, uv: Vector2, part: float, coord: float, around: float, ao: float = 1.0) -> int:
	var sum: float = _ww[0] + _ww[1] + _ww[2] + _ww[3]
	if sum <= 0.0:
		_wb[0] = HumanSkeleton.HIPS
		_ww[0] = 1.0
		sum = 1.0
	_v.append(pos)
	_uv.append(uv)
	_c0.append(part); _c0.append(coord); _c0.append(around); _c0.append(ao)
	for i: int in 4:
		_bones.append(_wb[i])
		_w.append(_ww[i] / sum)
	if crowd:
		# Two dominant limb segments for the crowd shader's 2-segment skinning.
		var segs := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
		for i: int in 4:
			segs[HumanSkeleton.SEGMENT_OF_BONE[_wb[i]]] += _ww[i] / sum
		var a: int = 0
		for s: int in 11:
			if segs[s] > segs[a]:
				a = s
		var b: int = -1
		for s: int in 11:
			if s != a and segs[s] > 0.0 and (b < 0 or segs[s] > segs[b]):
				b = s
		var wb: float = 0.0
		if b >= 0:
			wb = segs[b] / maxf(segs[a] + segs[b], 1e-6)
		else:
			b = a
		_c1.append(float(a)); _c1.append(float(b)); _c1.append(wb); _c1.append(0.0)
	return _v.size() - 1


## Front-facing triangle whose outward side is [param outward] (Godot winding:
## (c - a) x (b - a) along the outward normal).
func _tri(a: int, b: int, c: int, outward: Vector3) -> void:
	var pa: Vector3 = _v[a]
	if (_v[c] - pa).cross(_v[b] - pa).dot(outward) < 0.0:
		_idx.append(a); _idx.append(c); _idx.append(b)
	else:
		_idx.append(a); _idx.append(b); _idx.append(c)


## Connects ring r (start index s0) to ring r+1 (start s1), n points each,
## closed around; [param centers] gives the axis points for the outward test.
func _strip(s0: int, s1: int, n: int, c0: Vector3, c1: Vector3) -> void:
	for i: int in n:
		var i2: int = (i + 1) % n
		var a: int = s0 + i
		var b: int = s0 + i2
		var c: int = s1 + i2
		var d: int = s1 + i
		var mid: Vector3 = (_v[a] + _v[b] + _v[c] + _v[d]) * 0.25
		var out: Vector3 = mid - (c0 + c1) * 0.5
		_tri(a, b, c, out)
		_tri(a, c, d, out)


## Closes a ring with a fan to [param center_idx]; [param outward] is the cap normal.
func _cap(s0: int, n: int, center_idx: int, outward: Vector3) -> void:
	for i: int in n:
		_tri(s0 + i, s0 + (i + 1) % n, center_idx, outward)


func _normals() -> PackedVector3Array:
	var n := PackedVector3Array()
	n.resize(_v.size())
	for t: int in range(0, _idx.size(), 3):
		var a: int = _idx[t]
		var b: int = _idx[t + 1]
		var c: int = _idx[t + 2]
		var fn: Vector3 = (_v[c] - _v[a]).cross(_v[b] - _v[a])
		n[a] += fn
		n[b] += fn
		n[c] += fn
	for i: int in n.size():
		var l: float = n[i].length()
		n[i] = n[i] / l if l > 1e-12 else Vector3.UP
	return n


static func _cr(vals: PackedFloat32Array, t: float) -> float:
	## Catmull-Rom over uniformly spaced samples, t in [0, 1].
	var n: int = vals.size()
	var x: float = clampf(t, 0.0, 1.0) * float(n - 1)
	var i: int = mini(int(x), n - 2)
	var f: float = x - float(i)
	var p0: float = vals[maxi(i - 1, 0)]
	var p1: float = vals[i]
	var p2: float = vals[i + 1]
	var p3: float = vals[mini(i + 2, n - 1)]
	return 0.5 * (2.0 * p1 + (-p0 + p2) * f + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * f * f + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * f * f * f)


static func _se(c: float, e: float) -> float:
	## Superellipse coordinate sign(c) |c|^(2/e).
	return signf(c) * pow(absf(c), 2.0 / e)


## Ring angle for vertex i of n: denser toward the front (face, chest).
static func _theta(i: int, n: int) -> float:
	var sv: float = 2.0 * float(i) / float(n) - 1.0   # -1 back .. 0 front .. 1 back
	var a: float = absf(sv)
	var w: float = signf(sv) * (0.45 * a + 0.55 * pow(a, 1.8))
	return PI * 0.5 + PI * w


static func _g(x: float, s: float) -> float:
	return exp(-(x * x) / (s * s))


# --- trunk, neck, head ----------------------------------------------------------------------

## Trunk keyframes: y, half width, front depth, back depth, centre z, exponent.
func _trunk_keys() -> Array[PackedFloat32Array]:
	var s: float = p.height / 1.75
	var T: float = p.shoulder_y - p.hip_y
	var k: float = T / 0.51
	var hw: float = p.hip_half_w
	var hd: float = p.hip_d
	var wd: float = p.waist_d
	var cd: float = p.chest_d
	var b: float = p.belly
	var sh: float = p.shoulder_half
	var nr: float = p.neck_r
	var keys: Array[PackedFloat32Array] = [
		PackedFloat32Array([p.hip_y - 0.105 * k, 0.05 * s, 0.035 * s, 0.05 * s, -0.008 * s, 2.0]),
		PackedFloat32Array([p.hip_y - 0.078 * k, hw * 0.74, hd * 0.36, hd * 0.52, -0.012 * s, 2.4]),
		PackedFloat32Array([p.hip_y - 0.035 * k, hw * 0.94, hd * 0.41, hd * 0.58, -0.012 * s, 2.5]),
		PackedFloat32Array([p.hip_y + 0.012 * k, hw, hd * 0.44, hd * 0.56, -0.01 * s, 2.5]),
		PackedFloat32Array([p.hip_y + 0.09 * k, hw * 0.95, hd * 0.46 + b * 0.35, hd * 0.48, -0.006 * s, 2.4]),
		PackedFloat32Array([p.hip_y + 0.33 * T, p.waist_half_w, wd * 0.5 + b, wd * 0.46, 0.0, 2.2]),
		PackedFloat32Array([p.hip_y + 0.52 * T, lerpf(p.waist_half_w, p.chest_half_w, 0.6), lerpf(wd, cd, 0.55) * 0.5 + b * 0.45, lerpf(wd, cd, 0.55) * 0.48, 0.0, 2.3]),
		PackedFloat32Array([p.hip_y + 0.7 * T, p.chest_half_w, cd * 0.52, cd * 0.48, 0.0, 2.5]),
		PackedFloat32Array([p.hip_y + 0.81 * T, p.chest_half_w * 1.03, cd * 0.49, cd * 0.5, -0.004 * s, 2.6]),
		PackedFloat32Array([p.shoulder_y - 0.045 * s, sh * 0.99, cd * 0.42, cd * 0.44, -0.01 * s, 2.4]),
		PackedFloat32Array([p.shoulder_y, sh * 0.96, cd * 0.36, cd * 0.38, -0.012 * s, 2.25]),
		PackedFloat32Array([p.shoulder_y + 0.024 * s, sh * 0.76, cd * 0.3, cd * 0.33, -0.016 * s, 2.2]),
		PackedFloat32Array([lerpf(p.shoulder_y + 0.024 * s, p.neck_y, 0.55), lerpf(sh * 0.76, nr * 1.45, 0.62), lerpf(cd * 0.3, nr * 1.15, 0.6), lerpf(cd * 0.33, nr * 1.35, 0.6), -0.022 * s, 2.1]),
		PackedFloat32Array([p.neck_y, nr * 1.4, nr * 1.12, nr * 1.32, -0.026 * s, 2.05]),
		PackedFloat32Array([p.neck_y + 0.025 * s, nr * 1.04, nr * 1.0, nr * 1.08, -0.026 * s, 2.0]),
		PackedFloat32Array([p.chin_y + 0.02 * s, nr, nr * 0.98, nr * 1.05, -0.022 * s, 2.0]),
	]
	return keys


func _trunk_profile(keys: Array[PackedFloat32Array], y: float) -> PackedFloat32Array:
	var n: int = keys.size()
	if y <= keys[0][0]:
		return keys[0]
	var i: int = 0
	while i < n - 2 and y > keys[i + 1][0]:
		i += 1
	var k1: PackedFloat32Array = keys[i]
	var k2: PackedFloat32Array = keys[i + 1]
	var k0: PackedFloat32Array = keys[maxi(i - 1, 0)]
	var k3: PackedFloat32Array = keys[mini(i + 2, n - 1)]
	var f: float = clampf((y - k1[0]) / maxf(k2[0] - k1[0], 1e-5), 0.0, 1.0)
	var out := PackedFloat32Array([y, 0, 0, 0, 0, 0])
	for c: int in range(1, 6):
		var p0: float = k0[c]
		var p1: float = k1[c]
		var p2: float = k2[c]
		var p3: float = k3[c]
		var v: float = 0.5 * (2.0 * p1 + (-p0 + p2) * f + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * f * f + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * f * f * f)
		# Keep the spline inside the neighbouring key range (no overshoot).
		out[c] = clampf(v, minf(p1, p2) - absf(p2 - p1) * 0.15, maxf(p1, p2) + absf(p2 - p1) * 0.15)
	return out


## Head radius along direction (cx, sz) = (cos, sin) at normalized height v
## (0 chin .. 1 crown), from the head centre; [param features] adds the face.
func _head_r(cx: float, sz: float, v: float, features: bool) -> float:
	var hs: float = p.head_h / 0.23
	var adult: float = clampf((p.age - 10.0) / 8.0, 0.0, 1.0)
	var a0: float = p.head_w * 0.5
	var d0: float = p.head_d * 0.5
	var A: float
	var F: float
	var B: float
	var E: float
	if v <= 0.6:
		var t: float = v / 0.6
		A = _cr(PackedFloat32Array([0.24, 0.54, 0.72, 0.84, 0.92, 0.97, 1.0]), t)
		F = _cr(PackedFloat32Array([0.64, 0.85, 0.9, 0.92, 0.9, 0.92, 0.97]), t) * lerpf(0.9, 1.0, adult)
		B = _cr(PackedFloat32Array([0.34, 0.44, 0.6, 0.78, 0.9, 0.98, 1.03]), t)
		E = _cr(PackedFloat32Array([1.75, 1.85, 2.0, 2.15, 2.2, 2.25, 2.3]), t)
	else:
		var q: float = clampf((v - 0.6) / 0.4, 0.0, 1.0)
		var e: float = sqrt(maxf(0.0, 1.0 - q * q))
		A = e
		F = 0.97 * lerpf(e, sqrt(maxf(0.0, 1.0 - q * q * 1.15)), 0.4)
		B = 1.03 * e
		E = 2.3
	A *= lerpf(1.05, 1.0, adult) if v > 0.5 else 1.0
	var d: float = F if sz > 0.0 else B
	var x: float = _se(cx, E) * a0 * A
	var z: float = _se(sz, E) * d0 * d
	var r: float = sqrt(x * x + z * z)
	if not features or r < 1e-5:
		return r
	# Lateral position of this direction on the face (m) for feature gaussians.
	var fx: float = x
	var front: float = smoothstep(0.25, 0.7, sz)
	var bump: float = 0.0
	var nose_amp: float = lerpf(0.65, 1.0, adult) * (1.08 if p.sex == BodyParams.SEX_MALE else 0.95)
	var nsx: float = hs * lerpf(0.016, 0.0075, clampf((v - 0.33) / 0.22, 0.0, 1.0))
	var tip: float = 0.021 * _g(v - 0.355, 0.042)
	var bridge: float = 0.0105 * smoothstep(0.64, 0.42, v) * smoothstep(0.3, 0.37, v)
	bump += hs * nose_amp * maxf(tip, bridge) * _g(fx, nsx) * front
	bump += hs * 0.0065 * _g(absf(fx) - 0.017 * hs, 0.008 * hs) * _g(v - 0.34, 0.025) * front
	bump -= hs * 0.0075 * _g(absf(fx) - 0.032 * hs, 0.016 * hs) * _g(v - 0.5, 0.035) * front
	bump += hs * 0.0035 * _g(absf(fx) - 0.032 * hs, 0.009 * hs) * _g(v - 0.505, 0.016) * front
	bump += hs * (0.0055 if p.sex == BodyParams.SEX_MALE else 0.0035) * _g(fx, 0.05 * hs) * _g(v - 0.575, 0.026) * front
	bump += hs * 0.0042 * _g(absf(fx) - 0.046 * hs, 0.02 * hs) * _g(v - 0.42, 0.05) * front
	bump += hs * 0.0045 * _g(fx, 0.022 * hs) * _g(v - 0.228, 0.018) * front
	bump += hs * 0.0042 * _g(fx, 0.02 * hs) * _g(v - 0.163, 0.018) * front
	bump -= hs * 0.0028 * _g(fx, 0.024 * hs) * _g(v - 0.196, 0.008) * front
	bump += hs * 0.0055 * _g(fx, 0.017 * hs) * _g(v - 0.055, 0.04) * front
	# Ears: just behind the side midline.
	var side: float = smoothstep(0.86, 0.97, absf(cx))
	bump += hs * 0.016 * side * _g(z + 0.012 * hs, 0.02 * hs) * _g(v - 0.47, 0.075)
	return r + bump


func _neck_r(cx: float, sz: float) -> float:
	## Distance from the head centre to the neck cylinder along (cx, sz).
	var s: float = p.height / 1.75
	var dz: float = -0.022 * s - (-0.012 * s)   # neck centre - head centre (z)
	var proj: float = sz * dz
	var disc: float = proj * proj - dz * dz + p.neck_r * p.neck_r
	return proj + sqrt(maxf(disc, 0.0))


func _trunk(n: int) -> void:
	var keys: Array[PackedFloat32Array] = _trunk_keys()
	var s: float = p.height / 1.75
	var ys := PackedFloat32Array()
	var y0: float = keys[0][0]
	var y_head: float = p.chin_y - 0.06 * p.head_h
	var dy: float = (0.022 if detail == DETAIL_NEAR else 0.06) * s
	var y: float = y0
	while y < y_head - dy * 0.4:
		ys.append(y)
		# Denser around the shoulders (steep width changes).
		var near_sh: bool = y > p.shoulder_y - 0.08 * s and y < p.neck_y
		y += dy * (0.5 if near_sh and detail == DETAIL_NEAR else 1.0)
	var head_rings: int = 44 if detail == DETAIL_NEAR else 10
	var vstart: float = (y_head - p.chin_y) / p.head_h
	var prev_start: int = -1
	var prev_c: Vector3
	var ring_c: Vector3
	var total: int = ys.size() + head_rings
	for ri: int in total:
		var start: int = _v.size()
		var is_head: bool = ri >= ys.size()
		var yy: float
		var v: float = 0.0
		var prof: PackedFloat32Array
		if is_head:
			var hi: int = ri - ys.size()
			v = lerpf(vstart, 0.992, float(hi) / float(head_rings - 1))
			yy = p.chin_y + v * p.head_h
			ring_c = Vector3(0.0, yy, -0.012 * s)
		else:
			yy = ys[ri]
			prof = _trunk_profile(keys, yy)
			ring_c = Vector3(0.0, yy, prof[4])
		for i: int in n:
			var th: float = _theta(i, n)
			var cx: float = cos(th)
			var sz: float = sin(th)
			var pos: Vector3
			var around: float = fposmod(th / TAU, 1.0)
			if is_head:
				var r: float = _head_r(cx, sz, v, true) if v > 0.0 else 0.0
				if v < 0.42:
					r = maxf(r, _neck_r(cx, sz) * smoothstep(0.42, 0.3, v))
				pos = ring_c + Vector3(cx * r, 0.0, sz * r)
			else:
				var e: float = prof[5]
				var x: float = _se(cx, e) * prof[1]
				var z: float = _se(sz, e) * (prof[2] if sz > 0.0 else prof[3])
				var rad: Vector2 = Vector2(x, z)
				var rl: float = rad.length()
				var dir: Vector2 = rad / rl if rl > 1e-6 else Vector2(cx, sz)
				rl += _trunk_bumps(x, yy, sz, s)
				pos = Vector3(dir.x * rl, yy, prof[4] + dir.y * rl)
			_trunk_weights(pos)
			var uv: Vector2
			var part: float = PART_TRUNK
			if is_head or yy > p.chin_y - 0.03 * s:
				part = PART_HEAD
				uv = Vector2(pos.x / p.head_h, (pos.y - p.eye_y) / p.head_h)
			else:
				uv = Vector2(around, yy / p.height)
			var ao: float = 1.0
			if is_head and v < 0.06 and sz > 0.0:
				ao = 0.82
			_vert(pos, uv, part, yy / p.height, around, ao)
		if prev_start >= 0:
			_strip(prev_start, start, n, prev_c, ring_c)
		else:
			var bc: int = _bottom_center(ring_c)
			_cap(start, n, bc, Vector3.DOWN)
		prev_start = start
		prev_c = ring_c
	# Crown cap.
	_trunk_weights(Vector3(0.0, p.height, 0.0))
	var top: int = _vert(Vector3(0.0, p.height - 0.0005, -0.012 * s), Vector2(0.0, (p.height - p.eye_y) / p.head_h), PART_HEAD, 1.0, 0.0)
	_cap(prev_start, n, top, Vector3.UP)


func _bottom_center(c: Vector3) -> int:
	_wreset()
	_wadd(HumanSkeleton.HIPS, 1.0)
	return _vert(c - Vector3(0.0, 0.01, 0.0), Vector2(0.5, c.y / p.height), PART_TRUNK, c.y / p.height, 0.5, 0.6)


func _trunk_bumps(x: float, y: float, sz: float, s: float) -> float:
	var b: float = 0.0
	var front: float = smoothstep(0.0, 0.55, sz)
	var back: float = smoothstep(0.0, 0.55, -sz)
	var adult: float = clampf((p.age - 12.0) / 6.0, 0.0, 1.0)
	var chest_y: float = p.hip_y + 0.7 * (p.shoulder_y - p.hip_y)
	if p.bust > 0.0:
		var dyb: float = y - (chest_y - 0.02 * s)
		var sy: float = 0.06 * s if dyb < 0.0 else 0.085 * s
		b += p.bust * front * _g(absf(x) - p.chest_half_w * 0.5, 0.058 * s) * _g(dyb, sy)
	elif p.sex == BodyParams.SEX_MALE:
		b += 0.009 * s * adult * (0.6 + 0.6 * p.build) * front * _g(absf(x) - 0.075 * s, 0.06 * s) * _g(y - (chest_y + 0.02 * s), 0.05 * s)
	var but: float = (0.02 if p.sex == BodyParams.SEX_FEMALE else 0.014) * s * lerpf(0.6, 1.0, adult)
	b += but * back * _g(absf(x) - p.hip_half_w * 0.46, 0.07 * s) * _g(y - (p.hip_y - 0.025 * s), 0.07 * s)
	b += 0.006 * s * back * _g(absf(x) - 0.075 * s, 0.05 * s) * _g(y - (chest_y + 0.05 * s), 0.07 * s)
	b -= 0.004 * s * back * _g(x, 0.014 * s) * smoothstep(p.hip_y + 0.1, p.hip_y + 0.2, y) * smoothstep(p.shoulder_y, chest_y, y)
	return b


func _trunk_weights(pos: Vector3) -> void:
	_wreset()
	var y: float = pos.y
	var ax: float = absf(pos.x)
	var s: float = p.height / 1.75
	var spine_lo: float = p.hip_y + 0.03 * s
	var w_hips: float = 1.0 - smoothstep(spine_lo, p.spine_y + 0.06 * s, y)
	var w_chest: float = smoothstep(p.spine_y + 0.02 * s, p.chest_y, y)
	var w_neck: float = smoothstep(p.neck_y - 0.015 * s, p.neck_y + 0.03 * s, y)
	var w_head: float = smoothstep(p.chin_y - 0.02 * s, p.chin_y + 0.02 * s, y)
	# Back of the head moves with the head down to the hairline.
	if pos.z < -0.02 * s and y > p.chin_y - 0.03 * s:
		w_head = maxf(w_head, smoothstep(p.chin_y - 0.03 * s, p.chin_y + 0.03 * s, y))
	var w_spine: float = (1.0 - w_hips) * (1.0 - w_chest)
	w_chest = w_chest * (1.0 - w_neck)
	w_neck = w_neck * (1.0 - w_head)
	# Shoulder caps follow the upper arm, the yoke the clavicle.
	var side_l: bool = pos.x > 0.0
	var ua: int = HumanSkeleton.L_UPPER_ARM if side_l else HumanSkeleton.R_UPPER_ARM
	var cl: int = HumanSkeleton.L_SHOULDER if side_l else HumanSkeleton.R_SHOULDER
	var w_ua: float = smoothstep(p.shoulder_half * 0.62, p.shoulder_half * 0.94, ax) * smoothstep(p.shoulder_y - 0.17 * s, p.shoulder_y - 0.08 * s, y) * (1.0 - smoothstep(p.shoulder_y + 0.0, p.shoulder_y + 0.035 * s, y)) * 0.75
	var w_cl: float = smoothstep(p.neck_r * 1.1, p.shoulder_half * 0.7, ax) * smoothstep(p.shoulder_y - 0.1 * s, p.shoulder_y, y) * (1.0 - w_head) * 0.6 * (1.0 - w_ua)
	# Buttocks / groin follow the thighs.
	var ul: int = HumanSkeleton.L_UPPER_LEG if side_l else HumanSkeleton.R_UPPER_LEG
	var w_th: float = smoothstep(p.hip_y + 0.02 * s, p.hip_y - 0.09 * s, y) * smoothstep(0.015 * s, p.hip_x * 0.9, ax) * 0.7
	var rest: float = (1.0 - w_ua) * (1.0 - w_cl) * (1.0 - w_th)
	_wadd(HumanSkeleton.HIPS, w_hips * rest)
	_wadd(HumanSkeleton.SPINE, w_spine * rest)
	_wadd(HumanSkeleton.CHEST, w_chest * rest)
	_wadd(HumanSkeleton.NECK, w_neck * rest)
	_wadd(HumanSkeleton.HEAD, w_head * rest)
	_wadd(ua, w_ua)
	_wadd(cl, w_cl * (1.0 - w_ua))
	_wadd(ul, w_th * (1.0 - w_ua) * (1.0 - w_cl))


# --- limbs ----------------------------------------------------------------------------------

## Perpendicular frame for a limb axis [param d]: lateral (a1) and forward (a2).
static func _frame(d: Vector3) -> Array[Vector3]:
	var a1: Vector3 = d.cross(Vector3.BACK).normalized()
	if a1.length() < 0.5:
		a1 = Vector3.RIGHT
	var a2: Vector3 = a1.cross(d).normalized()
	if a2.z < 0.0:
		a2 = -a2
		a1 = -a1
	return [a1, a2]


func _arm(sg: float, n: int) -> void:
	var b0: int = HumanSkeleton.L_SHOULDER if sg > 0.0 else HumanSkeleton.R_SHOULDER
	var S: Vector3 = j[b0 + 1]
	var E: Vector3 = j[b0 + 2]
	var W: Vector3 = j[b0 + 3]
	var s: float = p.height / 1.75
	var g: float = p.limb_girth * s * (0.9 if p.sex == BodyParams.SEX_FEMALE else 1.0)
	var l1: float = S.distance_to(E)
	var l2: float = E.distance_to(W)
	var total: float = l1 + l2
	var d1: Vector3 = (E - S).normalized()
	var d2: Vector3 = (W - E).normalized()
	# (distance along from the shoulder joint, radius, lateral scale, forward scale)
	var prof: Array[PackedFloat32Array] = [
		PackedFloat32Array([-0.03, 0.03, 1.0, 1.0]),
		PackedFloat32Array([-0.01, 0.045, 1.0, 1.0]),
		PackedFloat32Array([0.025, 0.052, 1.0, 1.05]),
		PackedFloat32Array([0.07, 0.052, 0.95, 1.05]),
		PackedFloat32Array([0.14, 0.046, 0.92, 1.08]),
		PackedFloat32Array([0.22, 0.042, 0.92, 1.05]),
		PackedFloat32Array([l1 / s - 0.03, 0.037, 1.0, 0.98]),
		PackedFloat32Array([l1 / s + 0.03, 0.04, 0.92, 1.1]),
		PackedFloat32Array([l1 / s + 0.09, 0.042, 0.88, 1.15]),
		PackedFloat32Array([l1 / s + 0.17, 0.034, 0.8, 1.18]),
		PackedFloat32Array([total / s - 0.01, 0.027, 0.72, 1.18]),
		PackedFloat32Array([total / s + 0.015, 0.026, 0.72, 1.15]),
	]
	var rings: int = 22 if detail == DETAIL_NEAR else 8
	var prev: int = -1
	var prev_c: Vector3
	var first_c: Vector3
	var first_start: int = -1
	var d_last: Vector3 = d2
	for ri: int in rings:
		var t: float = lerpf(prof[0][0], prof[prof.size() - 1][0], float(ri) / float(rings - 1)) * s
		var r: float = _prof_lookup(prof, t / s, 1) * g
		var ls: float = _prof_lookup(prof, t / s, 2)
		var fs: float = _prof_lookup(prof, t / s, 3)
		var c: Vector3
		var d: Vector3
		if t <= l1:
			c = S + d1 * t
			d = d1
		else:
			c = E + d2 * (t - l1)
			d = d2
		var fr: Array[Vector3] = _frame(d)
		var start: int = _v.size()
		var along: float = clampf(t / total, 0.0, 1.0)
		for i: int in n:
			var th: float = -PI * 0.5 + TAU * float(i) / float(n)
			var pos: Vector3 = c + fr[0] * (cos(th) * r * ls) + fr[1] * (sin(th) * r * fs)
			_wreset()
			var we: float = smoothstep(l1 - 0.035 * s, l1 + 0.035 * s, t)
			var ww: float = smoothstep(total - 0.02 * s, total + 0.015 * s, t)
			var wtop: float = (1.0 - smoothstep(-0.045 * s, 0.01 * s, t)) * 0.45
			_wadd(b0 + 1, (1.0 - we) * (1.0 - wtop))
			_wadd(b0 + 2, we * (1.0 - ww))
			_wadd(b0 + 3, ww)
			_wadd(b0, wtop)
			_vert(pos, Vector2(fposmod(th / TAU, 1.0), along), PART_ARM, along, fposmod(th / TAU, 1.0))
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		else:
			first_start = start
			first_c = c
		prev = start
		prev_c = c
		d_last = d
	_wreset()
	_wadd(b0 + 1, 1.0)
	var cap0: int = _vert(first_c - d1 * 0.01, Vector2(0.0, 0.0), PART_ARM, 0.0, 0.0)
	_cap(first_start, n, cap0, -d1)
	_wreset()
	_wadd(b0 + 3, 1.0)
	var cap1: int = _vert(prev_c + d_last * 0.008, Vector2(0.0, 1.0), PART_ARM, 1.0, 0.0)
	_cap(prev, n, cap1, d_last)


static func _prof_lookup(prof: Array[PackedFloat32Array], t: float, col: int) -> float:
	if t <= prof[0][0]:
		return prof[0][col]
	for i: int in range(1, prof.size()):
		if t <= prof[i][0]:
			var f: float = (t - prof[i - 1][0]) / maxf(prof[i][0] - prof[i - 1][0], 1e-6)
			f = f * f * (3.0 - 2.0 * f)
			return lerpf(prof[i - 1][col], prof[i][col], f)
	return prof[prof.size() - 1][col]


func _hand(sg: float, n: int) -> void:
	var b0: int = HumanSkeleton.L_SHOULDER if sg > 0.0 else HumanSkeleton.R_SHOULDER
	var E: Vector3 = j[b0 + 2]
	var W: Vector3 = j[b0 + 3]
	var s: float = p.height / 1.75
	var hs: float = p.hand_len / 0.19
	var d: Vector3 = (W - E).normalized()
	var fr: Array[Vector3] = _frame(d)
	var lat: Vector3 = fr[0]     # thickness direction (palm faces the thigh)
	var fwd: Vector3 = fr[1]     # width direction (thumb forward)
	var medial: Vector3 = Vector3(-sg, 0.0, 0.0)
	var rings: int = 12 if detail == DETAIL_NEAR else 5
	var widths := PackedFloat32Array([0.027, 0.036, 0.042, 0.044, 0.041, 0.037, 0.03, 0.02])
	var thick := PackedFloat32Array([0.017, 0.017, 0.016, 0.015, 0.013, 0.011, 0.0095, 0.007])
	var prev: int = -1
	var prev_c: Vector3
	var first_start: int = -1
	var first_c: Vector3
	for ri: int in rings:
		var u: float = float(ri) / float(rings - 1)
		var t: float = lerpf(-0.012, 1.0, u) * p.hand_len
		var curl: float = maxf(0.0, u - 0.5) * 2.0
		var c: Vector3 = W + d * t + medial * (0.022 * hs * curl * curl) + fwd * (0.004 * hs)
		var hw: float = _cr(widths, u) * hs
		var ht: float = _cr(thick, u) * hs
		var start: int = _v.size()
		for i: int in n:
			var th: float = -PI * 0.5 + TAU * float(i) / float(n)
			var pos: Vector3 = c + lat * (_se(cos(th), 2.6) * ht) + fwd * (_se(sin(th), 2.6) * hw)
			_wreset()
			var ww: float = smoothstep(-0.01, 0.02 * s, t)
			_wadd(b0 + 3, ww)
			_wadd(b0 + 2, 1.0 - ww)
			_vert(pos, Vector2(u, 0.0), PART_HAND, u, fposmod(th / TAU, 1.0))
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		else:
			first_start = start
			first_c = c
		prev = start
		prev_c = c
	_wreset()
	_wadd(b0 + 3, 1.0)
	var tip: int = _vert(prev_c + d * 0.006 * hs, Vector2(1.0, 0.0), PART_HAND, 1.0, 0.0)
	_cap(prev, n, tip, d)
	var base: int = _vert(first_c - d * 0.006, Vector2(0.0, 0.0), PART_HAND, 0.0, 0.0)
	_cap(first_start, n, base, -d)
	# Thumb: a short tapered tube from the front of the palm.
	var tn: int = 7 if detail == DETAIL_NEAR else 4
	var t0: Vector3 = W + d * (0.03 * hs) + fwd * (0.026 * hs)
	var td: Vector3 = (d * 0.75 + fwd * 0.45 + medial * 0.35).normalized()
	var tfr: Array[Vector3] = _frame(td)
	prev = -1
	var tl: float = 0.06 * hs
	for ri: int in 5:
		var u: float = float(ri) / 4.0
		var c: Vector3 = t0 + td * (u * tl)
		var r: float = lerpf(0.0125, 0.0085, u) * hs
		var start: int = _v.size()
		for i: int in tn:
			var th: float = TAU * float(i) / float(tn)
			_wreset()
			_wadd(b0 + 3, 1.0)
			_vert(c + tfr[0] * (cos(th) * r) + tfr[1] * (sin(th) * r), Vector2(u, 0.0), PART_HAND, 0.5, 0.0)
		if prev >= 0:
			_strip(prev, start, tn, prev_c, c)
		prev = start
		prev_c = c
	_wreset()
	_wadd(b0 + 3, 1.0)
	var ttip: int = _vert(prev_c + td * 0.008 * hs, Vector2(1.0, 0.0), PART_HAND, 1.0, 0.0)
	_cap(prev, tn, ttip, td)


func _leg(sg: float, n: int) -> void:
	var l0: int = HumanSkeleton.L_UPPER_LEG if sg > 0.0 else HumanSkeleton.R_UPPER_LEG
	var Hj: Vector3 = j[l0]
	var K: Vector3 = j[l0 + 1]
	var A: Vector3 = j[l0 + 2]
	var s: float = p.height / 1.75
	var g: float = p.limb_girth * s
	var gt: float = g * lerpf(0.92, 1.18, p.build) / lerpf(0.86, 1.24, p.build) * (1.07 if p.sex == BodyParams.SEX_FEMALE else 1.0)
	var l1: float = Hj.distance_to(K)
	var l2: float = K.distance_to(A)
	var total: float = l1 + l2
	var d1: Vector3 = (K - Hj).normalized()
	var d2: Vector3 = (A - K).normalized()
	var rings: int = 30 if detail == DETAIL_NEAR else 10
	var prev: int = -1
	var prev_c: Vector3
	var first_start: int = -1
	var first_c: Vector3
	var t_start: float = -0.06 * s
	var t_end: float = total + 0.02 * s
	var thigh := PackedFloat32Array([0.064, 0.075, 0.078, 0.076, 0.071, 0.064, 0.057, 0.05])
	var shin := PackedFloat32Array([0.049, 0.051, 0.055, 0.053, 0.047, 0.04, 0.034, 0.031, 0.031])
	for ri: int in rings:
		var t: float = lerpf(t_start, t_end, float(ri) / float(rings - 1))
		var c: Vector3
		var d: Vector3
		var r: float
		var back: float = 0.0
		if t <= l1:
			var u: float = clampf((t - t_start) / (l1 - t_start), 0.0, 1.0)
			c = Hj + d1 * t
			d = d1
			r = _cr(thigh, u) * gt
			r = lerpf(r, 0.05 * g, smoothstep(0.85, 1.0, u))
		else:
			var u2: float = clampf((t - l1) / (t_end - l1), 0.0, 1.0)
			c = K + d2 * (t - l1)
			d = d2
			r = _cr(shin, u2) * g
			back = 0.012 * g / s * _g(u2 - 0.28, 0.16)
		var fr: Array[Vector3] = _frame(d)
		var start: int = _v.size()
		var along: float = clampf(t / total, 0.0, 1.0)
		for i: int in n:
			var th: float = -PI * 0.5 + TAU * float(i) / float(n)
			var cs: float = cos(th)
			var sn: float = sin(th)
			var rr: float = r * (1.0 + (0.04 if sn > 0.0 else 0.0))
			var pos: Vector3 = c + fr[0] * (cs * rr * 0.96) + fr[1] * (sn * rr - back * s * maxf(-sn, 0.0) * 1.6)
			_wreset()
			var wk: float = smoothstep(l1 - 0.045 * s, l1 + 0.04 * s, t)
			var wa: float = smoothstep(total - 0.025 * s, total + 0.01 * s, t)
			var wh: float = (1.0 - smoothstep(-0.06 * s, 0.03 * s, t)) * 0.35
			_wadd(l0, (1.0 - wk) * (1.0 - wh))
			_wadd(l0 + 1, wk * (1.0 - wa))
			_wadd(l0 + 2, wa)
			_wadd(HumanSkeleton.HIPS, wh)
			_vert(pos, Vector2(fposmod(th / TAU, 1.0), along), PART_LEG, along, fposmod(th / TAU, 1.0))
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		else:
			first_start = start
			first_c = c
		prev = start
		prev_c = c
	_wreset()
	_wadd(l0, 1.0)
	var cap0: int = _vert(first_c + Vector3(0, 0.01, 0), Vector2(0, 0), PART_LEG, 0.0, 0.0)
	_cap(first_start, n, cap0, Vector3.UP)
	_wreset()
	_wadd(l0 + 2, 1.0)
	var cap1: int = _vert(prev_c - Vector3(0, 0.005, 0), Vector2(0, 1), PART_LEG, 1.0, 0.0)
	_cap(prev, n, cap1, Vector3.DOWN)


func _shoe(sg: float, n: int) -> void:
	var l0: int = HumanSkeleton.L_UPPER_LEG if sg > 0.0 else HumanSkeleton.R_UPPER_LEG
	var A: Vector3 = j[l0 + 2]
	var fs: float = p.foot_len / 0.26
	var yaw: float = sg * 0.07
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var lat := Vector3(cos(yaw), 0.0, -sin(yaw))
	var rings: int = 16 if detail == DETAIL_NEAR else 6
	var widths := PackedFloat32Array([0.026, 0.034, 0.036, 0.04, 0.046, 0.048, 0.045, 0.036, 0.02])
	var heights := PackedFloat32Array([0.062, 0.084, 0.1, 0.084, 0.064, 0.05, 0.044, 0.036, 0.024])
	var ball_u: float = (p.heel_back + p.ball_fwd) / p.foot_len
	var prev: int = -1
	var prev_c: Vector3
	var first_start: int = -1
	var first_c: Vector3
	for ri: int in rings:
		var u: float = float(ri) / float(rings - 1)
		var along: float = lerpf(-p.heel_back - 0.008 * fs, p.foot_len - p.heel_back + 0.012 * fs, u)
		var hw: float = _cr(widths, u) * fs
		var h: float = _cr(heights, u) * fs * lerpf(1.0, 0.92, clampf((p.age - 60.0) / 30.0, 0.0, 1.0))
		var toe_spring: float = 0.012 * fs * smoothstep(0.82, 1.0, u)
		var medial_shift: float = -sg * 0.006 * fs * smoothstep(0.4, 0.9, u)
		var c: Vector3 = Vector3(A.x, 0.0, A.z) + fwd * along + lat * medial_shift + Vector3(0.0, toe_spring, 0.0)
		var start: int = _v.size()
		for i: int in n:
			var th: float = -PI * 0.5 + TAU * float(i) / float(n)
			var cs: float = cos(th)
			var sn: float = sin(th)
			var e: float = 3.2 if sn < 0.0 else 2.2
			var y: float = h * 0.5 + _se(sn, e) * h * 0.5
			var pos: Vector3 = c + lat * (_se(cs, e) * hw) + Vector3(0.0, y, 0.0)
			_wreset()
			var wt: float = smoothstep(ball_u - 0.06, ball_u + 0.08, u)
			_wadd(l0 + 2, 1.0 - wt)
			_wadd(l0 + 3, wt)
			_vert(pos, Vector2(u, y / maxf(h, 1e-3)), PART_SHOE, u, fposmod(th / TAU, 1.0))
		if prev >= 0:
			_strip(prev, start, n, prev_c + Vector3(0, h * 0.5, 0), c + Vector3(0, h * 0.5, 0))
		else:
			first_start = start
			first_c = c + Vector3(0, h * 0.5, 0)
		prev = start
		prev_c = c + Vector3(0, h * 0.5, 0)
	_wreset()
	_wadd(l0 + 2, 1.0)
	var heel: int = _vert(first_c - fwd * 0.004, Vector2(0, 0.5), PART_SHOE, 0.0, 0.0)
	_cap(first_start, n, heel, -fwd)
	_wreset()
	_wadd(l0 + 3, 1.0)
	var toe: int = _vert(prev_c + fwd * 0.004, Vector2(1, 0.5), PART_SHOE, 1.0, 0.0)
	_cap(prev, n, toe, fwd)


# --- hair, beard, glasses ----------------------------------------------------------------------

## Offsets a head-surface point outward from the head centre (shells).
func _shell(on_head: Vector3, amount: float) -> Vector3:
	var s: float = p.height / 1.75
	var hc := Vector3(0.0, p.chin_y + 0.5 * p.head_h, -0.012 * s)
	var d: Vector3 = on_head - hc
	var l: float = d.length()
	return on_head + (d / l) * amount if l > 1e-5 else on_head


## Hairline height (normalized head v) toward direction (cx, sz) for a style.
func _hairline(style: int, cx: float, sz: float) -> float:
	var front: float = maxf(sz, 0.0)
	var back: float = maxf(-sz, 0.0)
	var side: float = absf(cx)
	var vf: float
	var vs: float
	var vb: float
	match style:
		BodyParams.HAIR_MEDIUM, BodyParams.HAIR_CURLY:
			vf = 0.74; vs = 0.4; vb = 0.08
		BodyParams.HAIR_LONG:
			vf = 0.74; vs = 0.36; vb = 0.1
		BodyParams.HAIR_PONYTAIL:
			vf = 0.76; vs = 0.5; vb = 0.18
		_:
			vf = 0.78; vs = 0.48; vb = 0.2
	# Temples recede a little between front and side.
	var temple: float = 0.04 * _g(atan2(sz, side) - 0.7, 0.3)
	return vf * front * front + vs * side * side + vb * back * back + temple + (vs * 0.0)


func _hair_thickness(style: int) -> float:
	var hs: float = p.head_h / 0.23
	match style:
		BodyParams.HAIR_MEDIUM:
			return 0.017 * hs
		BodyParams.HAIR_LONG:
			return 0.014 * hs
		BodyParams.HAIR_CURLY:
			return 0.03 * hs
		BodyParams.HAIR_PONYTAIL:
			return 0.009 * hs
		BodyParams.HAIR_BALD:
			return 0.0035 * hs
	return 0.01 * hs


func _hair_shell(n_rings: int, style: int, part: float) -> void:
	var s: float = p.height / 1.75
	var n: int = 40 if detail == DETAIL_NEAR else 14
	var thick: float = _hair_thickness(style)
	var v0: float = 0.04
	var prev: int = -1
	var prev_c: Vector3
	var head_c := Vector3(0.0, 0.0, -0.012 * s)
	var rings: int = n_rings if detail == DETAIL_NEAR else 8
	for ri: int in rings:
		var v: float = lerpf(v0, 0.994, float(ri) / float(rings - 1))
		var yy: float = p.chin_y + v * p.head_h
		var c := Vector3(head_c.x, yy, head_c.z)
		var start: int = _v.size()
		for i: int in n:
			var th: float = _theta(i, n)
			var cx: float = cos(th)
			var sz: float = sin(th)
			var hl: float = _hairline(style, cx, sz)
			var m: float = smoothstep(hl - 0.03, hl + 0.03, v)
			if style == BodyParams.HAIR_BALD:
				# A horseshoe band over the ears and the back only.
				m = smoothstep(0.3, 0.36, v) * (1.0 - smoothstep(0.58, 0.66, v)) * smoothstep(0.1, -0.2, sz)
			var r: float = _head_r(cx, sz, v, false)
			var tk: float = thick
			if style == BodyParams.HAIR_CURLY:
				tk *= 0.75 + 0.35 * sin(th * 9.0 + v * 21.0) * sin(th * 5.0 - v * 13.0)
			if sz < 0.0 and (style == BodyParams.HAIR_MEDIUM or style == BodyParams.HAIR_LONG):
				tk *= 1.0 + 0.4 * smoothstep(0.2, 0.6, 0.8 - v)
			if style == BodyParams.HAIR_MEDIUM or style == BodyParams.HAIR_LONG or style == BodyParams.HAIR_CURLY:
				# Cover the ears.
				tk += 0.02 * (p.head_h / 0.23) * smoothstep(0.86, 0.97, absf(cx)) * _g(v - 0.47, 0.1)
			var cover: float = smoothstep(0.0, 1.0, m)
			var off: float = (tk * (0.35 + 0.65 * smoothstep(hl, hl + 0.12, v))) * cover + 0.0018
			var on_head: Vector3 = c + Vector3(cx * r, 0.0, sz * r)
			var pos: Vector3 = _shell(on_head, off)
			_wreset()
			_wadd(HumanSkeleton.HEAD, 1.0)
			_vert(pos, Vector2(fposmod(th / TAU, 1.0), v), part, v, fposmod(th / TAU, 1.0), m)
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		prev = start
		prev_c = c
	_wreset()
	_wadd(HumanSkeleton.HEAD, 1.0)
	var crown := Vector3(head_c.x, p.height, head_c.z)
	var top: int = _vert(_shell(crown, (thick + 0.0018) if style != BodyParams.HAIR_BALD else 0.0018), Vector2(0.0, 1.0), part, 1.0, 0.0, 1.0 if style != BodyParams.HAIR_BALD else 0.0)
	_cap(prev, n, top, Vector3.UP)


## Long hair falling behind the head and over the upper back: a closed
## crescent loft from the occiput down to below the shoulders.
func _hair_curtain(rings: int, part: float) -> void:
	var s: float = p.height / 1.75
	var hs: float = p.head_h / 0.23
	var n: int = 24 if detail == DETAIL_NEAR else 10
	var y_top: float = p.chin_y + 0.55 * p.head_h
	var y_bot: float = p.shoulder_y - 0.14 * s
	var head_c := Vector3(0.0, 0.0, -0.012 * s)
	var prev: int = -1
	var prev_c: Vector3
	var first: int = -1
	for ri: int in rings:
		var u: float = float(ri) / float(rings - 1)
		var yy: float = lerpf(y_top, y_bot, u)
		var v: float = (yy - p.chin_y) / p.head_h
		# Outer arc radius: the head outline at the top, widening over the
		# shoulders, then tapering at the ends.
		var vh: float = clampf(v, 0.0, 0.55)
		var r_head: float = _head_r(1.0, 0.0, maxf(vh, 0.3), false)
		var spread: float = lerpf(r_head + 0.012 * hs, p.neck_r * 2.1, smoothstep(0.15, 0.75, u)) * (1.0 - 0.25 * smoothstep(0.8, 1.0, u))
		var depth: float = lerpf(_head_r(0.0, -1.0, maxf(vh, 0.3), false) + 0.014 * hs, p.chest_d * 0.5 + 0.03 * s, smoothstep(0.2, 0.8, u))
		var zc: float = head_c.z + lerpf(0.0, -0.035 * s, smoothstep(0.3, 1.0, u))
		var c := Vector3(0.0, yy, zc)
		var thick: float = lerpf(0.02, 0.012, u) * hs
		var start: int = _v.size()
		for i: int in n:
			# Crescent: outer arc from left-front around the back to right-front,
			# then the inner arc back.
			var k: float = float(i) / float(n)
			var outer: bool = k < 0.5
			var a: float = lerpf(-0.12, PI + 0.12, (k / 0.5) if outer else (1.0 - (k - 0.5) / 0.5))
			var cxa: float = cos(a)
			var sza: float = -sin(a)
			var rr: float = 1.0 if outer else (1.0 - thick / maxf(spread, 0.02))
			var pos := Vector3(c.x + cxa * spread * rr, yy, c.z + sza * depth * rr)
			if not outer:
				pos.z += 0.002
			_wreset()
			var wn: float = smoothstep(p.neck_y + 0.02 * s, p.neck_y - 0.06 * s, yy)
			_wadd(HumanSkeleton.HEAD, 1.0 - wn)
			_wadd(HumanSkeleton.CHEST, wn)
			_vert(pos, Vector2(k, u), part, u, k, 1.0)
		if prev >= 0:
			_crescent_strip(prev, start, n, prev_c + Vector3(0, 0, -0.03), c + Vector3(0, 0, -0.03))
		else:
			first = start
		prev = start
		prev_c = c
	_crescent_cap(first, n, Vector3.UP)
	_crescent_cap(prev, n, Vector3.DOWN)


## Strip for a closed crescent ring (vertices 0..n/2-1 outer arc, n/2..n-1
## inner arc in reverse): outer quads face away from the axis, inner quads
## toward it, the two end quads along the arc tangent.
func _crescent_strip(s0: int, s1: int, n: int, c0: Vector3, c1: Vector3) -> void:
	var half: int = n / 2
	for i: int in n:
		var i2: int = (i + 1) % n
		var a: int = s0 + i
		var b: int = s0 + i2
		var c: int = s1 + i2
		var d: int = s1 + i
		var mid: Vector3 = (_v[a] + _v[b] + _v[c] + _v[d]) * 0.25
		var out: Vector3 = mid - (c0 + c1) * 0.5
		if i == half - 1:
			out = _v[s0 + half - 1] - _v[s0 + half - 2]
		elif i == n - 1:
			out = _v[s0] - _v[s0 + 1]
		elif i >= half:
			out = -out
		_tri(a, b, c, out)
		_tri(a, c, d, out)


## Closes the ends of a crescent ring by joining the outer and inner arcs.
func _crescent_cap(s0: int, n: int, outward: Vector3) -> void:
	var half: int = n / 2
	for k: int in half - 1:
		_tri(s0 + k, s0 + k + 1, s0 + n - 2 - k, outward)
		_tri(s0 + k, s0 + n - 2 - k, s0 + n - 1 - k, outward)


func _ponytail(rings: int, part: float) -> void:
	var s: float = p.height / 1.75
	var hs: float = p.head_h / 0.23
	var n: int = 10 if detail == DETAIL_NEAR else 5
	var root := Vector3(0.0, p.chin_y + 0.52 * p.head_h, -0.012 * s - _head_r(0.0, -1.0, 0.52, false) - 0.004)
	var length: float = 0.26 * s
	var prev: int = -1
	var prev_c: Vector3
	var first: int = -1
	var first_c: Vector3
	for ri: int in rings:
		var u: float = float(ri) / float(rings - 1)
		var c: Vector3 = root + Vector3(0.0, -length * u, -0.03 * hs * sin(u * PI * 0.8))
		var r: float = (0.024 * (1.0 - u) + 0.008 + 0.01 * sin(u * PI)) * hs
		var start: int = _v.size()
		for i: int in n:
			var th: float = TAU * float(i) / float(n)
			_wreset()
			_wadd(HumanSkeleton.HEAD, 1.0 - u * 0.5)
			_wadd(HumanSkeleton.NECK, u * 0.5)
			_vert(c + Vector3(cos(th) * r, 0.0, sin(th) * r), Vector2(float(i) / float(n), u), part, u, float(i) / float(n))
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		else:
			first = start
			first_c = c
		prev = start
		prev_c = c
	_wreset()
	_wadd(HumanSkeleton.HEAD, 1.0)
	var t0: int = _vert(first_c + Vector3(0, 0.006, 0.0), Vector2(0, 0), part, 0.0, 0.0)
	_cap(first, n, t0, Vector3.UP)
	_wreset()
	_wadd(HumanSkeleton.NECK, 1.0)
	var t1: int = _vert(prev_c + Vector3(0, -0.012, 0), Vector2(0, 1), part, 1.0, 0.0)
	_cap(prev, n, t1, Vector3.DOWN)


func _beard(rings: int) -> void:
	var s: float = p.height / 1.75
	var hs: float = p.head_h / 0.23
	var n: int = 40
	var full: bool = (p.seed % 3) != 0
	var thick: float = (0.008 if full else 0.004) * hs
	var head_c := Vector3(0.0, 0.0, -0.012 * s)
	var prev: int = -1
	var prev_c: Vector3
	for ri: int in rings:
		var v: float = lerpf(-0.05, 0.36, float(ri) / float(rings - 1))
		var yy: float = p.chin_y + v * p.head_h
		var c := Vector3(head_c.x, yy, head_c.z)
		var start: int = _v.size()
		for i: int in n:
			var th: float = _theta(i, n)
			var cx: float = cos(th)
			var sz: float = sin(th)
			var r: float = _head_r(cx, sz, maxf(v, 0.0), true) if v > 0.0 else 0.0
			if v < 0.42:
				r = maxf(r, _neck_r(cx, sz) * smoothstep(0.42, 0.25, v))
			# Coverage: lower face and jaw, not the lips; a moustache above them.
			var frontish: float = smoothstep(-0.15, 0.2, sz)
			var lower: float = 1.0 - smoothstep(0.3, 0.36, v)
			var x: float = cx * r
			var mouth: float = _g(x, 0.026 * hs) * _g(v - 0.195, 0.035)
			var cheek_line: float = smoothstep(0.32 - 0.12 * absf(cx), 0.26 - 0.12 * absf(cx), v) if absf(cx) > 0.3 else 1.0
			var under: float = smoothstep(-0.05, 0.02, v)
			var m: float = clampf(frontish * lower * under * cheek_line * (1.0 - mouth * 0.95), 0.0, 1.0)
			if not full:
				m *= smoothstep(0.6, 0.9, sz) * (1.0 - smoothstep(0.08, 0.0, v)) + _g(x, 0.03 * hs) * _g(v - 0.27, 0.025)
				m = clampf(m, 0.0, 1.0)
			_wreset()
			_wadd(HumanSkeleton.HEAD, 1.0)
			var pos: Vector3 = _shell(c + Vector3(cx * r, 0.0, sz * r), thick * m + 0.0015)
			_vert(pos, Vector2(pos.x / p.head_h, (pos.y - p.eye_y) / p.head_h), PART_BEARD, v, fposmod(th / TAU, 1.0), m)
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		prev = start
		prev_c = c


func _glasses() -> void:
	var s: float = p.height / 1.75
	var hs: float = p.head_h / 0.23
	var head_c := Vector3(0.0, p.eye_y, -0.012 * s)
	var zf: float = head_c.z + _head_r(0.0, 1.0, 0.5, false) + 0.014 * hs
	var tube_r: float = 0.0019 * hs
	for sg: float in [1.0, -1.0]:
		var cx: float = sg * 0.032 * hs
		var w: float = 0.026 * hs
		var h: float = 0.017 * hs
		var path := PackedVector3Array()
		for k: int in 20:
			var a: float = TAU * float(k) / 20.0
			var ca: float = cos(a)
			var sa: float = sin(a)
			var px: float = cx + _se(ca, 3.2) * w
			var py: float = head_c.y + _se(sa, 3.2) * h
			# Follow the face curvature a little.
			var pz: float = zf - 0.12 * (px * px) / maxf(hs, 0.1)
			path.append(Vector3(px, py, pz))
		_tube(path, tube_r, true)
		# Temple arm to the ear.
		var ex: float = sg * (p.head_w * 0.5 + 0.003)
		var arm := PackedVector3Array([Vector3(cx + sg * w, head_c.y + h * 0.4, zf - 0.006 * hs), Vector3(ex, head_c.y + 0.004 * hs, zf - 0.03 * hs), Vector3(ex, head_c.y - 0.002 * hs, head_c.z - 0.005 * hs)])
		_tube(arm, tube_r * 0.8, false)
	_tube(PackedVector3Array([Vector3(0.006 * hs, head_c.y + 0.006 * hs, zf + 0.001), Vector3(-0.006 * hs, head_c.y + 0.006 * hs, zf + 0.001)]), tube_r * 0.8, false)


func _tube(path: PackedVector3Array, r: float, closed: bool) -> void:
	var n: int = 5
	var cnt: int = path.size()
	var starts := PackedInt32Array()
	for k: int in cnt:
		var a: Vector3 = path[(k - 1 + cnt) % cnt] if (closed or k > 0) else path[k]
		var b: Vector3 = path[(k + 1) % cnt] if (closed or k < cnt - 1) else path[k]
		var t: Vector3 = (b - a).normalized()
		var u: Vector3 = t.cross(Vector3.BACK)
		if u.length() < 0.1:
			u = t.cross(Vector3.UP)
		u = u.normalized()
		var w: Vector3 = t.cross(u).normalized()
		starts.append(_v.size())
		for i: int in n:
			var th: float = TAU * float(i) / float(n)
			_wreset()
			_wadd(HumanSkeleton.HEAD, 1.0)
			_vert(path[k] + u * (cos(th) * r) + w * (sin(th) * r), Vector2(0, 0), PART_GLASSES, 0.0, 0.0)
	var segs: int = cnt if closed else cnt - 1
	for k: int in segs:
		_strip(starts[k], starts[(k + 1) % cnt], n, path[k], path[(k + 1) % cnt])
