class_name HumanMesh
extends RefCounted
## Builds a skinned humanoid surface from BodyParams, in the rest pose of
## HumanSkeleton (feet on y = 0, facing +Z). Worker-thread safe: returns
## surface arrays; the caller creates the ArrayMesh on the main thread.
##
## Construction: lofted generalized cylinders with superellipse cross sections
## (trunk + neck + head as one loft, arms, legs, hands, shoes), plus shells
## for hair and beards. Near meshes add finer ear contours, individual fingers and
## tube frames for glasses. Facial landmarks displace the surface, with eye
## and lip detail shaded in face coordinates.
##
## Vertex data:
##   CUSTOM0 = (part, coord, around, ao)  part: see PART_*; coord: trunk y / H,
##             arm / leg distance from shoulder / hip (0..1), face age / 100
##             around: angle / TAU, adjusted to follow hair flow on the scalp
##             ao: near jacket and overshirt panels store 1 - opening half-width
##   UV      = face coordinates (x, y - eye) / head height on head vertices,
##             trunk (x, z) scaled to 1.75 m, bag (kind, width fraction), shoe
##             (length fraction, height), near trouser folds (side * 2,
##             signed relief in metres), sparse scalp (around, -skin fraction),
##             else (around, coord)
##   BONES / WEIGHTS: 4 influences
##   CUSTOM1 (crowd templates only) = (segment a, segment b, weight of b, receding hair coverage)
##   Crowd ponytail UV = extra hood clearance and tail length in metres.
##   The crowd curtain reserves UV.x for the loose lock offset to the other cheek.
##   Rigid crowd cap only: CUSTOM1.xyz is the curl offset in metres.
##   The ponytail reverses part of the YZ offset on the two root rings.
##   UV stores root offsets in YZ on rings 0 and 1, then curl tilt in XZ.
##   CUSTOM0.zy retains the cap UV.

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
const PART_BAG: float = 11.0
const PART_COLLAR: float = 12.0

const BAG_BOTTOM := 0.054
const BAG_HEIGHT := 0.404
const TAIL_CONTACT := 0.89
const ARM_SIDES := 14
const HAND_SIDES := 12
const BEARD_ROWS := 23
const BEARD_COLUMNS := 40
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
var _normal_sum := PackedVector3Array()
var _hems: Array[Vector2i] = []
var _hips := PackedInt32Array()
var _wrists: Array[Vector2i] = []
var _crowd_face_start := -1
var _jaw_start := -1
var _jaw_columns := 0
var _ear_roots := PackedInt32Array()
var _nose_base := PackedInt32Array()
# Rigid skull and scalp rows repeat the same influences.
var _head_bones := PackedInt32Array()
var _head_weights := PackedFloat32Array()
var _head_segments := PackedFloat32Array()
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
	var beard_start := -1
	_trunk(52 if near else 14)
	if near and p.top >= BodyParams.Top.SHIRT and p.top != BodyParams.Top.KNIT:
		_collar()
	if crowd or p.bag == BodyParams.Bag.PACK:
		_bag(true)
		if near:
			_webbing(-1.0)
			_webbing(1.0)
			_pack_pocket()
	if crowd or p.bag == BodyParams.Bag.SATCHEL:
		_bag(false)
	for side: int in 2:
		var sg: float = 1.0 if side == 0 else -1.0
		var wrist: int = _arm(sg, ARM_SIDES if near else 6)
		_hand(sg, HAND_SIDES if near else 5, wrist)
		_leg(sg, 16 if near else 7)
		_shoe(sg, 14 if near else 6)
	if crowd:
		_hair_shell(8, BodyParams.HAIR_SHORT, PART_HAIR)
		_hair_curtain(8, PART_HAIR_LONG)
		_crowd_temple()
		_ponytail()
	else:
		match p.hair_style:
			BodyParams.HAIR_LONG:
				_hair_shell(20, p.hair_style, PART_HAIR)
				_hair_curtain(28, PART_HAIR_LONG)
			BodyParams.HAIR_PONYTAIL:
				_hair_shell(20, p.hair_style, PART_HAIR)
				_ponytail()
			_:
				_hair_shell(20, p.hair_style, PART_HAIR)
		if p.beard:
			beard_start = _v.size()
			_beard(BEARD_ROWS)
		if p.glasses:
			_glasses()
	var n: PackedVector3Array = _normals()
	if beard_start >= 0 and posmod(p.seed, 3) != 0 and p.hair_color.b <= 0.11:
		_beard_cheeks(n, beard_start)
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
	_wb.fill(0)
	_ww.fill(0.0)


func _wadd(bone: int, w: float) -> void:
	if w <= 0.0:
		return
	for i: int in 4:
		# Occupied slots are contiguous until we start replacing the
		# weakest of four. Most vertices use just one or two bones.
		if _ww[i] == 0.0:
			_wb[i] = bone
			_ww[i] = w
			return
		if _wb[i] == bone:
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
	_normal_sum.append(Vector3.ZERO)
	_uv.append(uv)
	_c0.append(part); _c0.append(coord); _c0.append(around); _c0.append(ao)
	_bones.append_array(_wb)
	if sum == 1.0:
		_w.append_array(_ww)
	else:
		for i: int in 4:
			_w.append(_ww[i] / sum)
	if crowd:
		# Most template vertices follow one limb. Use the normalized
		# float32 weights already stored above, including for tie breaks.
		var a: int = HumanSkeleton.SEGMENT_OF_BONE[_wb[0]]
		var b := a
		var wb := 0.0
		if _ww[2] > 0.0:
			# Three or four bones may combine on a single segment.
			var segs := PackedFloat32Array()
			segs.resize(11)
			for i: int in 4:
				segs[HumanSkeleton.SEGMENT_OF_BONE[_wb[i]]] += _ww[i] / sum
			a = 0
			for s: int in segs.size():
				if segs[s] > segs[a]:
					a = s
			b = a
			for s: int in segs.size():
				if s != a and segs[s] > 0.0 and (b == a or segs[s] > segs[b]):
					b = s
			if b != a:
				wb = segs[b] / maxf(segs[a] + segs[b], 1e-6)
		elif _ww[1] > 0.0:
			b = HumanSkeleton.SEGMENT_OF_BONE[_wb[1]]
			if a != b:
				var first := _w[-4]
				var second := _w[-3]
				if first < second or (first == second and a > b):
					var swap := a
					a = b
					b = swap
				wb = minf(first, second) / (first + second)
		_c1.append(float(a)); _c1.append(float(b)); _c1.append(wb); _c1.append(0.0)
	return _v.size() - 1


# Reserve a whole row before writing its attributes. The near skull
# and scalp have different column counts, so rebuild at the switch.
func _reserve_head_ring(n: int) -> void:
	var end := _v.size() + n
	_v.resize(end)
	_normal_sum.resize(end)
	_uv.resize(end)
	_c0.resize(4 * end)
	if _head_bones.size() != 4 * n:
		_head_bones.resize(4 * n)
		_head_weights.resize(4 * n)
		_head_bones.fill(0)
		_head_weights.fill(0.0)
		if crowd:
			_head_segments.resize(4 * n)
			_head_segments.fill(0.0)
		for i: int in range(0, 4 * n, 4):
			_head_bones[i] = HumanSkeleton.HEAD
			_head_weights[i] = 1.0
			if crowd:
				var segment := float(HumanSkeleton.SEGMENT_OF_BONE[HumanSkeleton.HEAD])
				_head_segments[i] = segment
				_head_segments[i + 1] = segment
	_bones.append_array(_head_bones)
	_w.append_array(_head_weights)
	if crowd:
		_c1.append_array(_head_segments)


func _head_vert(index: int, pos: Vector3, uv: Vector2, part: float, coord: float, around: float, ao: float) -> void:
	_v[index] = pos
	_normal_sum[index] = Vector3.ZERO
	_uv[index] = uv
	var at := 4 * index
	_c0[at] = part
	_c0[at + 1] = coord
	_c0[at + 2] = around
	_c0[at + 3] = ao


## Front-facing triangle whose outward side is [param outward] (Godot winding:
## (c - a) x (b - a) along the outward normal).
func _tri(a: int, b: int, c: int, outward: Vector3) -> void:
	var pa: Vector3 = _v[a]
	# Reuse the winding cross product as the area-weighted normal.
	# Vertices stay fixed once emitted, including at the thumb web.
	var face := (_v[c] - pa).cross(_v[b] - pa)
	if face.dot(outward) < 0.0:
		_idx.append(a); _idx.append(c); _idx.append(b)
		face = -face
	else:
		_idx.append(a); _idx.append(b); _idx.append(c)
	_normal_sum[a] += face
	_normal_sum[b] += face
	_normal_sum[c] += face


## Connects ring r (start index s0) to ring r+1 (start s1), n points each,
## closed around. [param c0] and [param c1] define the outward test.
func _strip(s0: int, s1: int, n: int, c0: Vector3, c1: Vector3, opening: int = -1) -> void:
	var axis := (c0 + c1) * 0.5
	# Reserve both triangles together. The thumb web leaves one quad open.
	var at := _idx.size()
	var quads := n - 1 if opening >= 0 and opening < n else n
	_idx.resize(at + 6 * quads)
	# The next quad starts at the end of the current one. Carry the
	# positions even over an opening, preserving face and normal order.
	var pb := _v[s0]
	var pc := _v[s1]
	for i: int in n:
		var i2: int = (i + 1) % n
		var a: int = s0 + i
		var b: int = s0 + i2
		var c: int = s1 + i2
		var d: int = s1 + i
		var pa := pb
		var pd := pc
		pb = _v[b]
		pc = _v[c]
		if i == opening:
			continue
		var outward := (pa + pb + pc + pd) * 0.25 - axis
		# Both faces share the diagonal. Wind each independently, then
		# accumulate in triangle order, including the previous rings.
		var diag := pc - pa
		var first := diag.cross(pb - pa)
		var second := (pd - pa).cross(diag)
		_idx[at] = a
		_idx[at + 3] = a
		if first.dot(outward) < 0.0:
			_idx[at + 1] = c
			_idx[at + 2] = b
			first = -first
		else:
			_idx[at + 1] = b
			_idx[at + 2] = c
		if second.dot(outward) < 0.0:
			_idx[at + 4] = d
			_idx[at + 5] = c
			second = -second
		else:
			_idx[at + 4] = c
			_idx[at + 5] = d
		at += 6
		_normal_sum[a] = _normal_sum[a] + first + second
		_normal_sum[b] += first
		_normal_sum[c] = _normal_sum[c] + first + second
		_normal_sum[d] += second


## Closes a ring with a fan to [param center_idx]; [param outward] is the cap normal.
func _cap(s0: int, n: int, center_idx: int, outward: Vector3) -> void:
	for i: int in n:
		_tri(s0 + i, s0 + (i + 1) % n, center_idx, outward)


# A crowd ring is about 27 mm from the next at adult scale. Its
# area-weighted normals average the cheekbone and the eye socket together.
# Read the local slope over 8 mm of the same hm08 patch as the near face.
func _crowd_orbit_normals(normals: PackedVector3Array) -> void:
	# Head row, columns from centre, lateral and vertical mm from the
	# eye line on a 230 mm head.
	const TAPS := [Vector4i(3, 2, 44, -48), Vector4i(4, 1, 24, -20),
		Vector4i(4, 2, 48, -20), Vector4i(5, 1, 24, 4), Vector4i(5, 2, 48, 4)]
	for tap: Vector4i in TAPS:
		var j := ((tap.w + 52) / 4) * 14 + (tap.z - 12) / 4
		var dx := Orbit.DEPTH[j - 1] - Orbit.DEPTH[j + 1]
		var dy := Orbit.DEPTH[j - 14] - Orbit.DEPTH[j + 14]
		var centre := _crowd_face_start + tap.x * 14 + 7
		# The coarse row above the opening includes the upper lid, so
		# give it some light from the original brow normal.
		var weight := _orbit_fit * (0.75 if tap.x == 5 else 1.0)
		for side: int in [-1, 1]:
			var i := centre + side * tap.y
			var slope := Vector3(signf(_v[i].x) * dx, dy, 8.0).normalized()
			normals[i] = normals[i].lerp(slope, weight).normalized()
	# One point spans the upper slope and the steep underside of the
	# nose. Give the bridge the same weight as the upper lid so the
	# nostril shadow remains distinct during the front walk.
	var tip := _crowd_face_start + 4 * 14 + 7
	var rise := _v[tip + 14] - _v[tip]
	var bridge := Vector3(0.0, -rise.z, rise.y).normalized()
	normals[tip] = normals[tip].lerp(bridge, 0.75 * _orbit_fit).normalized()
	# The broad triangles under the jaw pull the chin pad down. At
	# height 0.057 use the near chin's measured hm08 slope at 0.058,
	# keeping each normal's lateral direction and the throat untouched.
	var chin := _crowd_face_start + 14 + 7
	for i: int in range(chin - 1, chin + 2):
		var pad := normals[i]
		var weight := (1.20 if i == chin else 0.75) * _orbit_fit
		pad.y = lerpf(pad.y, -0.33 * pad.z, weight)
		normals[i] = pad.normalized()
	# The diagonal under the mouth mixes the steep underside of the
	# mandible into the cheek. Sample the template over about 12 mm
	# here, comparable to the spacing on the detailed face.
	var jaw_centre := chin + 14
	var level := _uv[jaw_centre - 1].y + 0.5
	for column: int in range(1, 4):
		var a := _theta(7 - column, 14)
		var up := _jaw_sample(a, level + 0.027) - _jaw_sample(a, level - 0.027)
		var across := _jaw_sample(a + 0.074, level) - _jaw_sample(a - 0.074, level)
		var slope := up.cross(across).normalized()
		for side: int in [-1, 1]:
			var i := jaw_centre + side * column
			var jaw := Vector3(-side * slope.x, slope.y, slope.z)
			normals[i] = normals[i].lerp(jaw, 1.4 * _orbit_fit).normalized()
	# Ease the steepest turn between the fitted cheek and the ear.
	# Carry half the correction into the next column. If the curve
	# already turns evenly, neither normal needs to move.
	for row: int in [3, 4]:
		var centre := _crowd_face_start + row * 14 + 7
		for side: int in [-1, 1]:
			var i := centre + side * 3
			var mid := (normals[i - side] + normals[i + side]).normalized()
			var correction := (mid - normals[i]) * _orbit_fit
			normals[i] = (normals[i] + correction).normalized()
			normals[i + side] = (normals[i + side] + 0.5 * correction).normalized()


func _jaw_sample(angle: float, level: float) -> Vector3:
	var cx := cos(angle)
	var sz := sin(angle)
	var r := _face_r(cx, sz, level)
	return Vector3(cx * r, p.head_h * level, sz * r)


func _normals() -> PackedVector3Array:
	var n := _normal_sum
	_normal_sum = PackedVector3Array()
	# Separate shader coordinates on the two sides, continuous skin normals.
	for pair: Vector2i in _wrists:
		n[pair.x] += n[pair.y]
		n[pair.y] = n[pair.x]
	for i: int in n.size():
		var l: float = n[i].length()
		n[i] = n[i] / l if l > 1e-12 else Vector3.UP
	if _crowd_face_start >= 0:
		_crowd_orbit_normals(n)
	# Keep the large underside triangles from shading the cloth like a dome.
	for edge: Vector2i in _hems:
		for i: int in range(edge.x, edge.y):
			var radial := _v[i] - _v[edge.y]
			radial.y = 0.0
			n[i] = n[i].lerp(radial.normalized(), 0.85).normalized()
	# The underside of the rolled rim turns into soft tissue at the
	# lobe. Blend only the attachment and the first visible ring.
	for root: int in _ear_roots:
		var lateral := Vector3(signf(_v[root].x), -0.28, 0.1).normalized()
		for i: int in range(7, 12):
			var weight := 1.0 - 0.20 * absf(i - 9)
			n[root + i] = n[root + i].lerp(lateral, 0.83 * weight).normalized()
			n[root + i + 12] = n[root + i + 12].lerp(lateral, 0.48 * weight).normalized()
	# Filter along the chin profile without rounding away the silhouette.
	# Keep the original normals for each tap so both slopes get equal weight.
	if _jaw_start >= 0:
		# Normal slopes (Y/Z) at HEAD_LEVELS 4..7, measured over 5 mm
		# on the centreline of the neutral hm08 chin at 230 mm scale.
		const PAD_SLOPES: Array[float] = [-0.69, -0.33, 0.012, -0.001]
		var pad_fit := 0.48 * smoothstep(12.0, 18.0, p.age)
		var stride := _jaw_columns
		var source := n.slice(_jaw_start, _jaw_start + 30 * stride)
		for column: int in stride:
			var depth := sin(_theta(column, stride))
			var front := smoothstep(-0.1, 0.32, depth)
			if front <= 0.0:
				continue
			# The long triangle from the collar tilts the first throat
			# normal up at the sky. Let it turn towards the underside
			# before the jaw filter takes over. Keep the sides and nape.
			if depth > 0.60:
				var throat := smoothstep(0.60, 0.95, depth)
				var low := source[column]
				var high := source[column + stride]
				n[_jaw_start + column] = low.lerp(high, 0.41 * throat).normalized()
				n[_jaw_start + column + stride] = high.lerp(low, 0.15 * throat).normalized()
			var centre_fit := pad_fit * smoothstep(0.87, 0.975, depth)
			for row: int in range(2, 8):
				var j := row * stride + column
				var blend := (source[j - 2 * stride] + source[j + 2 * stride]) * 0.14
				blend += (source[j - stride] + source[j + stride]) * 0.23 + source[j] * 0.26
				# The filter drags the underside up over the projecting pad.
				# Restore some of its forward tilt, retaining the lateral curve.
				if row >= 4 and centre_fit > 0.0:
					blend.y = lerpf(blend.y, blend.z * PAD_SLOPES[row - 4], centre_fit)
				n[_jaw_start + j] = source[j].lerp(blend, front).normalized()
			# Uneven ring spacing leaves horizontal ridges on the broad side
			# planes. Taper the filter before the lips, orbit and chin.
			var side := front * (1.0 - smoothstep(0.68, 0.91, depth))
			if side > 0.0:
				for row: int in range(8, 27):
					var j := row * stride + column
					var h := HEAD_LEVELS[row]
					var weight := side * smoothstep(0.12, 0.18, h) * (1.0 - smoothstep(0.40, 0.48, h))
					var blend := (source[j - 3 * stride] + source[j + 3 * stride]) * 0.07
					blend += (source[j - 2 * stride] + source[j + 2 * stride]) * 0.13
					blend += (source[j - stride] + source[j + stride]) * 0.19 + source[j] * 0.22
					n[_jaw_start + j] = source[j].lerp(blend, weight).normalized()
			# The cheek turns from the lower pad into the bone over a
			# much longer arc than the nose. Interpolate by height across
			# the dense nose rings, leaving the central four columns on
			# either side and the eyelids untouched.
			const PAD := 13  # HEAD_LEVELS 0.234
			const CREST := 23  # 0.420
			var cheek := smoothstep(0.64, 0.83, depth) * (1.0 - smoothstep(0.93, 0.96, depth))
			if cheek > 0.0:
				var lower := n[_jaw_start + PAD * stride + column]
				var upper := n[_jaw_start + CREST * stride + column]
				for row: int in range(PAD + 1, CREST):
					var t := inverse_lerp(HEAD_LEVELS[PAD], HEAD_LEVELS[CREST], HEAD_LEVELS[row])
					var i := _jaw_start + row * stride + column
					n[i] = n[i].lerp(lower.lerp(upper, t), 0.94 * cheek).normalized()
		# A purely vertical blend leaves a ledge in side light. Carry the
		# curve from below the eye towards the temple on the 52-point ring.
		const INNER := 5
		const OUTER := 12
		for row: int in range(12, 26):
			var h := HEAD_LEVELS[row]
			var weight := 0.94 * smoothstep(0.196, 0.286, h) * (1.0 - smoothstep(0.402, 0.486, h))
			var centre := _jaw_start + row * stride + stride / 2
			for side: int in [-1, 1]:
				var inner := n[centre + side * INNER]
				var outer := n[centre + side * OUTER]
				for col: int in range(INNER + 1, OUTER):
					var at := centre + side * col
					var u := inverse_lerp(INNER, OUTER, col)
					n[at] = n[at].lerp(inner.lerp(outer, u), weight).normalized()
		# At 4.8 mm above the eye line, skin over a 12 mm globe
		# would face up by about 24 degrees. Ease that slope for lid
		# thickness and narrow the roll as the brow takes over.
		var outer_rise := lerpf(0.29, 0.20, smoothstep(0.0015, 0.004, _brow_depth))
		for row: int in range(28, 31):
			var centre := _jaw_start + row * stride + stride / 2
			var fold := 0.11 if row == 28 else 0.135
			for side: int in [-1, 1]:
				for col: int in range(2, 9):
					var at := centre + side * col
					var u := _uv[at].x
					var rise := 0.37 if row == 28 else 0.0
					# The crease climbs under the outer arch. Carry the
					# exposed lid one ring higher there, less under a
					# prominent brow. Keep the centre and inner fold deep.
					if row == 29:
						rise = outer_rise * smoothstep(0.150, 0.171, absf(u))
					if n[at].y >= rise:
						continue
					var weight := smoothstep(0.085, fold, absf(u)) * smoothstep(0.22, 0.16, absf(u))
					var plane := Vector3(u * 2.7, rise, 1)
					n[at] = n[at].lerp(plane, 0.92 * weight).normalized()
	# The steep underside of the nose has only a few samples. Blend its
	# downward normals towards the adjacent skin, retaining the side planes.
	for i: int in _nose_base:
		var q: Vector2 = _uv[i]
		var t: float = (1.0 - smoothstep(0.072, 0.115, absf(q.x))) * _g(q.y + 0.189, 0.048)
		var cheek := Vector3(2.2 * q.x, 0.0, 1.0)
		n[i] = n[i].lerp(cheek, t * 0.50).normalized()
	# Blend the two lofts as one trouser seat. The fabric should not
	# shade as two disjoint cylinders at the top of the thighs.
	var s: float = p.height / 1.75
	for i in _hips:
		var v: Vector3 = _v[i]
		var t: float = smoothstep(-0.16, -0.058, (v.y - p.hip_y) / s)
		var seat := Vector3(v.x * 0.43, -0.023 * s, v.z).normalized()
		n[i] = n[i].lerp(seat, 0.85 * t).normalized()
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


# Half extents and superellipse exponent at 0.1 head-height intervals.
# Shared between the face, hair and glasses. Don't allocate arrays per vertex.
var _jaw_width := PackedFloat32Array([0.31, 0.67, 0.8, 0.88, 0.97, 0.98, 1.0])
var _face_depth := PackedFloat32Array([0.64, 0.865, 0.89, 0.905, 0.92, 0.925, 0.96])
var _back_depth := PackedFloat32Array([0.34, 0.44, 0.6, 0.78, 0.91, 0.99, 1.03])
var _face_exp := PackedFloat32Array([2.05, 2.25, 2.33, 2.35, 2.45, 2.5, 2.42])

# Only the face needs close vertical spacing. Keep the near mesh at
# 44 rings, sampling the eyelids, alae, lips and underside of the jaw.
const HEAD_LEVELS: Array[float] = [
	-0.060, -0.028, -0.006, 0.012, 0.033, 0.058, 0.085, 0.113,
	0.139, 0.160, 0.177, 0.196, 0.215, 0.234, 0.260, 0.286,
	0.306, 0.320, 0.335, 0.349, 0.363, 0.380, 0.402, 0.420,
	0.446, 0.469, 0.486, 0.503, 0.521, 0.540, 0.565, 0.590,
	0.622, 0.660, 0.700, 0.740, 0.780, 0.820, 0.860, 0.900,
	0.933, 0.960, 0.981, 0.992,
]

const Orbit = preload("res://assets/people/orbit.gd")

var _jaw: float
var _upper_lip: float
var _lower_lip: float
var _nose: float
var _cheek: float
var _fullness: float
var _jaw_taper: float
var _lower_cheek: float
var _brow_depth: float
var _alar_width: float
var _orbit_depth: float
var _eye_offset: float
var _orbit_fit: float
var _chin_width: float
var _jaw_angle: float
var _cheek_height: float
var _temple_depth: float
var _temple_height: float
var _vault_breadth: float
var _occipital_inset: float
var _cheek_hollow: float
var _mouth_scale: float
var _mouth_lift: float
var _corner_lift: float
var _nose_drop: float
var _bridge_depth: float
var _cheek_plane: float
var _chin_projection: float
var _lip_bow: float
var _mouth_pad: float


# Cache one cross section per builder. Hair, beard and frame samples
# can arrive in any order. A builder is local to one mesh worker.
var _section_terms := PackedFloat64Array()
var _skull_width: float
var _skull_depth: float
var _front_growth: float
var _level: float = -INF
var _axis_x: float
var _front_z: float
var _rear_z: float
var _front_exp: float
var _rear_exp: float
# Cache the facial profile separately. Hair samples the skull without
# features, often at a different height for every vertex.
var _feature_level: float = -INF
var _nose_projection: float
var _nose_width: float
var _nose_root: float
var _socket_weight: float
var _eye_weight: float
var _outer_lid: float
var _brow_weight: float
var _cheek_weight: float
var _arch_weight: float
var _jowl_weight: float
var _corner_weight: float
var _alar_weight: float
var _fold_weight: float
var _chin_profile: float
var _socket_depth: float
var _inner_eye_weight: float
var _lip_profile: float
var _pad_weight: float


# Hair samples hundreds of distinct heights between the same seven
# skull rings. Store the four Catmull-Rom cubics together per interval
# once the resident's profile is known. Preserve _cr's evaluation order
# and precision so the hair and skin still meet at identical positions.
func _prepare_section_terms() -> void:
	_skull_width = p.head_w
	_skull_depth = p.head_d
	_front_growth = lerpf(0.91, 1.0, clampf((p.age - 10.0) / 8.0, 0.0, 1.0))
	var profiles: Array[PackedFloat32Array] = [_jaw_width, _face_depth, _back_depth, _face_exp]
	var intervals := _jaw_width.size() - 1
	_section_terms.resize(intervals * 16)
	var k := 0
	for i: int in intervals:
		for values: PackedFloat32Array in profiles:
			var p0 := values[maxi(i - 1, 0)]
			var p1 := values[i]
			var p2 := values[i + 1]
			var p3 := values[mini(i + 2, intervals)]
			_section_terms[k] = 2.0 * p1
			_section_terms[k + 1] = -p0 + p2
			_section_terms[k + 2] = 2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3
			_section_terms[k + 3] = -p0 + 3.0 * p1 - 3.0 * p2 + p3
			k += 4


func _section_at(k: int, f: float) -> float:
	return 0.5 * (_section_terms[k] + _section_terms[k + 1] * f + _section_terms[k + 2] * f * f + _section_terms[k + 3] * f * f * f)


func _head_section(v: float) -> void:
	if _section_terms.is_empty():
		_prepare_section_terms()
	_level = v
	var width: float
	var front: float
	var rear: float
	if v <= 0.6:
		var intervals := _jaw_width.size() - 1
		var x := clampf(v / 0.6, 0.0, 1.0) * float(intervals)
		var interval := mini(int(x), intervals - 1)
		var f := x - float(interval)
		var k := interval * 16
		width = _section_at(k, f) * (1.0 + _jaw * (1.0 - smoothstep(0.09, 0.42, v)))
		# Narrow the mandible below the cheekbone while keeping the
		# zygomatic arch and the ear attachment in place.
		width *= 1.0 - _jaw_taper * (1.0 - smoothstep(0.08, 0.34, v))
		front = _section_at(k + 4, f)
		rear = _section_at(k + 8, f)
		# The plane from chin to jaw can be rounded or more angular,
		# independently of the mandible's overall width.
		_front_exp = _section_at(k + 12, f) + _jaw_angle * (1.0 - smoothstep(0.18, 0.45, v))
		_rear_exp = 2.12
	else:
		var q: float = clampf((v - 0.6) / 0.4, 0.0, 1.0)
		width = sqrt(maxf(0.0, 1.0 - q * q))
		front = width * 0.96 * (1.0 - 0.1 * q)
		rear = width * 1.03
		if v < 0.90:
			# Continue the turn above the brow. The neutral hm08 forehead
			# recedes about 1 mm from .60 to .65 on a 230 mm head.
			# The breadth trait fades in with age. Match the original
			# crown and its slope again at .90 (q = .75).
			var remaining := 0.75 - q
			front += _vault_breadth * q * remaining * remaining
		if _occipital_inset > 0.0 and v < 0.90:
			rear -= _occipital_inset * smoothstep(0.90, 0.60, v)
		# The upper vault stays wide a little longer on the neutral hm08
		# head. Ease out from the temples without changing profile depth.
		if v > 0.70:
			var rise := (v - 0.70) / 0.30
			width *= 1.0 + _vault_breadth * rise * rise
		_front_exp = lerpf(2.42, 2.0, q)
		_rear_exp = lerpf(2.12, 2.0, q)
	_axis_x = maxf(0.0001, width * _skull_width * 0.5)
	_front_z = maxf(0.0001, front * _skull_depth * 0.5 * _front_growth)
	_rear_z = maxf(0.0001, rear * _skull_depth * 0.5)


## Intersect a ray from the neck axis with each cranial cross-section.
## Use the actual lateral distance for facial landmarks so the eye sockets
## line up with the skin shader, even when the jaw and cheek width change.
func _head_r(cx: float, sz: float, v: float, features: bool) -> float:
	if _level != v:
		_head_section(v)
	var az: float = _front_z if sz >= 0.0 else _rear_z
	var exponent: float = _front_exp if sz >= 0.0 else _rear_exp
	var r: float = 1.0 / pow(pow(absf(cx) / _axis_x, exponent) + pow(absf(sz) / az, exponent), 1.0 / exponent)
	if not features or sz <= 0.25 or v > 0.7:
		return r
	# Express feature widths in metres on a standard 23 cm head.
	var hs: float = p.head_h / 0.23
	var x: float = absf(cx * r) / hs
	if _feature_level != v:
		_feature_level = v
		# The bridge slopes into a rounded tip. Vary the dorsum independently
		# so that a long nose need not be strongly projected in profile.
		var tip := 0.0085 * _g(v - 0.354, 0.048)
		var bridge := 0.0105 * smoothstep(0.56, 0.36, v) * smoothstep(0.26, 0.365, v)
		bridge += _bridge_depth * _g(v - 0.443, 0.057)
		_nose_projection = (tip + bridge) * _nose
		_nose_width = lerpf(0.76 * _alar_width, 0.0105, smoothstep(0.36, 0.49, v))
		# Carry the more prominent bridge of older faces into the brow.
		# Fade before the alae and the inner corners of the eyes.
		_nose_root = 0.0 if crowd else 0.003 * _nose * smoothstep(32.0, 70.0, p.age)
		_nose_root *= smoothstep(0.38, 0.476, v) * smoothstep(0.67, 0.54, v)
		_socket_weight = _g(v - 0.508, 0.064)
		_eye_weight = _g(v - 0.49, 0.030)
		_brow_weight = _g(v - 0.577, 0.041)
		_cheek_weight = _g(v - _cheek_height, 0.064 + 0.046 * _fullness)
		_arch_weight = _g(v - 0.39, 0.115)
		_jowl_weight = _g(v - 0.275, 0.12)
		_corner_weight = _g(v - 0.196, 0.028)
		_alar_weight = _g(v - 0.335, 0.035)
		_outer_lid = 0.0
		if not crowd and v > 0.379 and v < 0.66:
			# The lid curves up towards the outside of the eye. Cache
			# the change in profile once per row on the adult face.
			_outer_lid = _orbit_fit * (_g(v - 0.514, 0.030) - _eye_weight)
			_socket_depth = _orbit_depth * _g(v - 0.528, 0.026)
			_inner_eye_weight = _g(v - 0.473, 0.046)
		if v < 0.48:
			_fold_weight = _g(v - 0.292, 0.096)
		if v < 0.26:
			_chin_profile = 0.0101 * _g(v - 0.054, 0.054) + 0.0019 * _g(v - 0.108, 0.028)
			# Shift the chin pad with the front of the mandible, blending
			# into the hollow before reaching the lip.
			_chin_profile += _chin_projection * smoothstep(0.182, 0.107, v)
		if v > 0.055 and v < 0.31:
			var upper: float = (_upper_lip - 0.0007) * _g(v - 0.221, 0.023)
			var lower: float = (_lower_lip - 0.0004) * _g(v - 0.174, 0.029)
			# A shallow hollow below the lower lip rolls into the chin.
			var hollow: float = 0.07 * _lower_lip * _g(v - 0.138, 0.017)
			_lip_profile = upper + lower - hollow
			_pad_weight = smoothstep(0.108, 0.177, v) * smoothstep(0.31, 0.225, v)
			# Carry part of the pad down to the chin. Move the .139
			# hollow and .085 chin together so the lip still stands
			# clear in profile. Limit the shift on fuller mouths.
			if _mouth_pad > 0.0 and v < 0.177:
				var support := minf(0.43, 0.00048 / _mouth_pad)
				_pad_weight += support * smoothstep(0.055, 0.085, v) * smoothstep(0.177, 0.139, v)
	var bump: float = _nose_projection * _g(x, _nose_width)
	if _nose_root > 0.0 and x < 0.016:
		bump += _nose_root * smoothstep(0.016, 0.001, x)
	bump += 0.0047 * _g(x - _alar_width, 0.0075) * _alar_weight
	# A convex nasal wing meets the recessed crease running into the cheek.
	if not crowd and v > 0.26 and v < 0.42 and x < 0.036:
		var wing := x - _alar_width
		bump += 0.001 * _g(wing, 0.006) * _g(v - 0.342, 0.038)
		bump -= 0.0011 * _g(wing - 0.006, 0.005) * _g(v - 0.327, 0.038)
	# Inset orbit, eyeball, brow arch and zygomatic arch.
	var eye_x := x - _eye_offset
	bump -= 0.0076 * _g(eye_x - 0.031, 0.023) * _socket_weight
	var lid := _eye_weight
	if _outer_lid != 0.0:
		lid += _outer_lid * smoothstep(0.032, 0.044, eye_x)
	bump += 0.0068 * _g(eye_x - 0.032, 0.017) * lid
	bump += (0.0045 if p.sex == BodyParams.SEX_MALE else 0.003) * _g(eye_x - 0.030, 0.023) * _brow_weight
	if not crowd and v > 0.379 and v < 0.66 and x < 0.069:
		# Arch the orbital rim over the eye and roll the upper lid back
		# into its crease. Retain the bridge between the inner corners.
		var across := (eye_x - 0.032) / 0.024
		var arch := 0.572 + 0.012 * across - 0.030 * across * across
		var span := _g(across, 1.05)
		bump += span * (_brow_depth * _g(v - arch, 0.038) - _socket_depth)
		bump -= 0.0018 * _g(x - 0.019, 0.010) * _inner_eye_weight
	# Carry cheek volume down toward the corner of the jaw. A lean
	# face retains a hollow, while fuller cheeks soften the bony ridge.
	bump += _cheek * _g(x - 0.043, 0.023) * _cheek_weight
	# The front of the cheek runs under the outer eye and turns back
	# towards the ear. A low arch gives a narrower three-quarter view.
	bump += _cheek_plane * _g(x - 0.053, 0.017) * _arch_weight
	bump += lerpf(-0.0025, 0.002, _fullness) * _g(x - 0.043, 0.019) * _jowl_weight
	# Soft tissue descends diagonally from beside the nose to the
	# outer mouth. Let its contour disappear gradually into the jowl.
	if v < 0.48 and x < 0.043:
		var fold := x - (_alar_width + 0.007 + 0.069 * (0.32 - v))
		var pad := (0.001 + 0.001 * _fullness) * _g(fold - 0.009, 0.013)
		bump += (pad - 0.0012 * _g(fold, 0.0065)) * _fold_weight * smoothstep(0.043, 0.029, x)
	# Philtrum, mouth corners, lips and chin.
	# The philtrum fans into the two peaks of the upper lip. Its
	# central lobe rolls over the seam between them.
	if v > 0.17 and v < 0.37 and x < 0.03:
		var ridge := 0.004 + 0.003 * smoothstep(0.29, 0.22, v)
		bump += 0.0019 * _g(x - ridge, 0.0044) * _g(v - 0.260, 0.045)
		bump += _lip_bow * _g(x, 0.005) * _g(v - 0.215, 0.016)
	if v > 0.055 and v < 0.31 and x < 0.062:
		bump += _lip_profile * _g(x, 0.022 * _mouth_scale)
		# Raise the tissue behind both lips together. Preserve the contact
		# line, then roll into the chin and the base of the nose.
		if _mouth_pad > 0.0 and x < 0.040:
			bump += _mouth_pad * _pad_weight * smoothstep(0.040, 0.010, x)
	bump -= 0.002 * _g(x - 0.026 * _mouth_scale, 0.008) * _corner_weight
	if v < 0.26 and x < 0.08:
		bump += _chin_profile * _g(x, _chin_width)
	r += hs * bump * smoothstep(0.25, 0.72, sz)
	if crowd or _orbit_fit <= 0.0 or sz < 0.60 or v <= 0.27 or v >= 0.68:
		return r
	# Register the authored patch to the same eye as the rest UV. The
	# table is in mm for a 230 mm head. Keep the bridge and temples free.
	var lateral := 1000.0 * (absf(cx * r) / hs - _eye_offset)
	var up := (v - 0.5) * 230.0
	if lateral <= 12.0 or lateral >= 64.0 or up <= -52.0 or up >= 40.0:
		return r
	var u := (lateral - 12.0) * 0.25
	var h := (up + 52.0) * 0.25
	var i := int(h) * 14 + int(u)
	var a := lerpf(Orbit.DEPTH[i], Orbit.DEPTH[i + 1], u - int(u))
	var b := lerpf(Orbit.DEPTH[i + 14], Orbit.DEPTH[i + 15], u - int(u))
	# Place the reference eye centres at 36.2% of head depth forward
	# of the skull origin (71 mm on a 196 mm skull).
	var z := 0.362 * p.head_d + 0.001 * hs * lerpf(a, b, h - int(h))
	# Project onto the radial grid. Fade out before the forehead, lower
	# cheek and hairline so glasses, beard and locks share the same skin.
	var blend := smoothstep(12.0, 23.0, lateral) * smoothstep(64.0, 52.0, lateral)
	blend *= smoothstep(-52.0, -29.0, up) * smoothstep(40.0, 24.0, up)
	# Keep the identity-specific eyelid contour inside the opening.
	blend *= lerpf(0.64, 1.0, smoothstep(0.0, 9.0, absf(up)))
	return r + _orbit_fit * blend * sz * clampf(z - r * sz, -0.006 * hs, 0.006 * hs)


## The neck axis only shifts in Z, so the ray's Z component is sufficient.
func _neck_r(sz: float) -> float:
	var s: float = p.height / 1.75
	var dz: float = -0.022 * s - (-0.012 * s)   # neck centre - head centre (z)
	var proj: float = sz * dz
	var disc: float = proj * proj - dz * dz + p.neck_r * p.neck_r
	return proj + sqrt(maxf(disc, 0.0))


# The soft plane beneath the cheekbone rises toward the ear. End it
# above the jaw and blend into the pad beside the mouth at the front.
func _under_arch(sz: float, v: float) -> float:
	var centre := 0.31 + 0.50 * (_cheek_height - 0.405) + 0.09 * (0.62 - sz)
	var side := smoothstep(0.215, 0.445, sz) * smoothstep(0.86, 0.62, sz)
	return _cheek_hollow * side * smoothstep(0.110, 0.0, absf(v - centre))


## Narrow the upper neck towards the jaw while preserving the nape.
## The beard and underlying skin must follow the same profile.
func _face_r(cx: float, sz: float, v: float, neck_radius: float = -1.0) -> float:
	var r: float = _head_r(cx, sz, maxf(0.0, v), true)
	# Above the outer cheek the temple recedes before meeting the skull.
	# Twelve rays off centre on the 52-point ring, hm08 projects about 1 mm
	# farther at eye height minus 7 mm than at eye height plus 9 mm.
	# Fade out before the ear and the fitted frontal orbit.
	if _temple_depth > 0.0 and sz > 0.17 and sz < 0.68 and v > 0.33 and v < 0.70:
		var arch := smoothstep(0.17, 0.46, sz) * smoothstep(0.68, 0.46, sz)
		var h := v - (_temple_height + 0.04 * (0.46 - sz))
		var crest := smoothstep(0.100, 0.0, absf(h))
		var hollow := smoothstep(0.115, 0.0, absf(h - 0.092))
		r += _temple_depth * arch * (0.32 * crest - hollow)
	if _cheek_hollow > 0.0 and sz > 0.215 and sz < 0.86 and v > 0.15 and v < 0.469:
		# A deeper cut leaves a ridge where the lower cheek meets the jaw.
		r -= 0.0022 * (p.head_h / 0.23) * _under_arch(sz, v)
	if v >= 0.42:
		return r
	# Round the exposed cheek on a turn. Spread the rise farther
	# back towards the ear, fading sooner at the mouth and chin.
	if _lower_cheek > 0.0 and v > 0.095 and v < 0.39 and sz > -0.24 and sz < 0.90:
		var offset := (sz - 0.36) / (0.60 if sz < 0.36 else 0.54)
		var side := 1.0 - offset * offset
		r += _lower_cheek * side * side * smoothstep(0.095, 0.30, v) * smoothstep(0.39, 0.24, v)
	var neck: float = neck_radius if neck_radius >= 0.0 else _neck_r(sz)
	var taper: float = smoothstep(-0.095, 0.055, v) * smoothstep(-0.95, -0.05, sz)
	neck *= (1.0 - 0.23 * taper) * smoothstep(0.42, 0.30, v)
	# The nape flares into the shoulders. Stay tangent at the hairline.
	if not crowd and v < 0.25 and sz < -0.48:
		var drop := 0.25 - v
		neck += p.neck_r * drop * drop * smoothstep(-0.48, -0.96, sz)
	# The throat recedes below the jaw. Turn it forward into the chin
	# across two rings. The beard follows the same surface.
	if not crowd and v < -0.006 and sz > 0.60:
		neck *= 1.0 - 0.18 * smoothstep(0.60, 0.97, sz) * smoothstep(-0.006, -0.065, v)
	return lerpf(neck, maxf(neck, r), smoothstep(-0.028, 0.014, v))


## Move both lips and their hollow together. Blend to the philtrum and
## the chin. Skin and beard keep their rest levels and jaw weights.
func _mouth_shift(v: float, x: float) -> float:
	var band := smoothstep(0.081, 0.117, v) * smoothstep(0.30, 0.234, v)
	return _mouth_lift * band * smoothstep(0.154, 0.104, absf(x) / p.head_h)


# Bend the lip rows together at the corners, leaving the central bow
# and the hollow below it alone. Match the width of the rest mouth.
func _corner_shift(v: float, x: float) -> float:
	var u := absf(x) / (p.head_h * _mouth_scale)
	if u <= 0.030 or u >= 0.18:
		return 0.0
	var bend := smoothstep(0.030, 0.098, u) * smoothstep(0.18, 0.115, u)
	return _corner_lift * bend * smoothstep(0.10, 0.166, v) * smoothstep(0.278, 0.22, v)


# The height limits of the lateral blends in _trunk_weights, at 1.75 m.
const THIGH_BLEND_TOP := 0.02
const ARM_BLEND_DROP := 0.17


func _trunk(n: int) -> void:
	# Keep these traits independent of clothing choices and their random stream.
	var face_rng := RandomNumberGenerator.new()
	face_rng.seed = p.seed ^ 0x574E
	_jaw = face_rng.randf_range(-0.09, 0.065) + (0.05 if p.sex == BodyParams.SEX_MALE else -0.025)
	_cheek = face_rng.randf_range(0.0023, 0.0048)
	_nose = face_rng.randf_range(0.84, 1.1) * lerpf(0.57, 1.0, smoothstep(8.0, 18.0, p.age))
	var adult_fullness: float = face_rng.randf_range(0.46, 0.93)
	_fullness = lerpf(1.0, adult_fullness, smoothstep(6.0, 21.0, p.age)) * (1.0 - 0.65 * smoothstep(42.0, 82.0, p.age))
	# Related fullness, independent projection. Reuse the existing mouth rings.
	_upper_lip = face_rng.randf_range(0.0042, 0.0064)
	_lower_lip = _upper_lip * face_rng.randf_range(0.78, 1.18)
	var maturity := smoothstep(6.0, 19.0, p.age)
	_brow_depth = face_rng.randf_range(0.0015, 0.004) * maturity
	_orbit_depth = face_rng.randf_range(0.0018, 0.0035) * maturity
	_alar_width = face_rng.randf_range(0.0125, 0.017)
	_jaw_taper = maturity * (0.065 if p.sex == BodyParams.SEX_MALE else 0.12) * (1.3 - 0.65 * p.build)
	# The width and taper traits can compound on narrower jaws.
	# Limit the extra tissue to 1.8% of head height on detailed adults.
	if not crowd and p.age > 18.0:
		var jaw_width := (1.0 + _jaw) * (1.0 - _jaw_taper)
		_lower_cheek = p.head_h * clampf(0.155 * (0.96 - jaw_width), 0.0, 0.018) * smoothstep(18.0, 22.0, p.age)
	_eye_offset = face_rng.randf_range(-0.003, 0.0028)
	_orbit_fit = 0.60 * smoothstep(18.0, 22.0, p.age)
	_chin_width = face_rng.randf_range(0.019, 0.033)
	_jaw_angle = face_rng.randf_range(-0.33, 0.23) * maturity
	_cheek_height = face_rng.randf_range(0.384, 0.427)
	_cheek_hollow = 0.0 if crowd else (1.0 - 0.48 * _fullness) * smoothstep(36.0, 68.0, p.age)
	var temple_mm := 0.0 if crowd else (1.65 - 0.65 * _fullness) * smoothstep(18.0, 22.0, p.age)
	_temple_depth = temple_mm * p.head_h / 230.0
	_temple_height = 0.463 + 0.45 * (_cheek_height - 0.405)
	# Follow the receding cut's upper edge beyond the last visible tufts.
	# Sparse roots still shelter the skin, especially towards the back.
	var receding := not crowd and p.hair_style == BodyParams.HAIR_BALD
	var recession := smoothstep(25.0, 75.0, p.age) if receding else 0.0
	# Use the same resident's depth variation at every detail level.
	# Remove the age trend in BodyParams before shaping adolescent heads.
	var growth := clampf((p.age - 12.0) / 6.0, 0.0, 1.0)
	var depth_ratio := p.head_d / (p.head_h * lerpf(0.90, 0.85, growth))
	var vault_growth := smoothstep(0.0, 1.0, growth)
	_vault_breadth = vault_growth * lerpf(0.11, 0.24, smoothstep(0.97, 1.03, depth_ratio))
	if not crowd and vault_growth > 0.0:
		# The hm08 occiput is nearly vertical from .54 to .59. Balance
		# the two controls to keep the ponytail tie at .52 nearly fixed.
		_occipital_inset = 0.024 * vault_growth
		_back_depth[5] = 0.99 + 0.003 * vault_growth
		_back_depth[6] = 1.03 - _occipital_inset
	_mouth_scale = face_rng.randf_range(0.94, 1.14)
	_nose_drop = face_rng.randf_range(-0.014, 0.022) * maturity + 0.008 * smoothstep(42.0, 82.0, p.age)
	_bridge_depth = face_rng.randf_range(-0.0016, 0.0035) * maturity
	_cheek_plane = face_rng.randf_range(-0.002, 0.005)
	_chin_projection = face_rng.randf_range(-0.001, 0.0033) * maturity
	_lip_bow = face_rng.randf_range(0.00075, 0.0012) + 0.18 * (_upper_lip - _lower_lip)
	# At these rings both lips on the neutral hm08 head sit about 6.5 mm
	# ahead of the chin. Use only part of that relief on flatter profiles.
	# A full lower lip already occupies part of the hollow above the chin.
	var room := clampf(0.003 + _chin_projection - 0.42 * _lower_lip, 0.0, 0.0026)
	_mouth_pad = room * smoothstep(18.0, 22.0, p.age) * smoothstep(0.00275, 0.0016, _chin_projection)
	# Leave space for the philtrum when the nose sits low. The upper
	# lip follows part of the drop, with some independent variation.
	if not crowd:
		var lift := face_rng.randf_range(-0.010, 0.010) - _nose_drop / 3.0
		_mouth_lift = clampf(lift, -0.014, 0.014) * p.head_h * maturity
		_corner_lift = face_rng.randf_range(-0.010, 0.010) * p.head_h * maturity
	var keys: Array[PackedFloat32Array] = _trunk_keys()
	var s: float = p.height / 1.75
	var ys := PackedFloat32Array()
	var y0: float = keys[0][0]
	var y_head: float = p.chin_y - 0.06 * p.head_h
	var dy: float = (0.033 if detail == DETAIL_NEAR else 0.06) * s
	var y: float = y0
	while y < y_head - dy * 0.4:
		if crowd or absf(y - p.shirt_y) > 0.023 * s:
			ys.append(y)
		# Denser around the shoulders (steep width changes).
		var near_sh: bool = y > p.shoulder_y - 0.08 * s and y < p.neck_y
		y += dy * (0.5 if near_sh and detail == DETAIL_NEAR else 1.0)
	if not crowd:
		# The lip of the hem overhangs the waistband.
		ys.append(p.shirt_y - 0.008 * s)
		ys.append(p.shirt_y + 0.002 * s)
		ys.append(p.shirt_y + 0.017 * s)
		ys.sort()
	if crowd:
		# A uniform 60 mm step can skip the base of the neck entirely.
		# Anchor the shoulder and the turn into the neck, borrowing the
		# extra spacing from the shallower upper chest. Leave the jaw fixed.
		var shoulder := p.shoulder_y + 0.013 * s
		ys[-4] = lerpf(ys[-5], shoulder, 1.0 / 3.0)
		ys[-3] = lerpf(ys[-5], shoulder, 2.0 / 3.0)
		ys[-2] = shoulder
		ys[-1] = lerpf(p.neck_y, p.chin_y, 0.29)
	var head_rings: int = HEAD_LEVELS.size() if not crowd else 10
	var vstart: float = (y_head - p.chin_y) / p.head_h
	var prev_start: int = -1
	var prev_c: Vector3
	var ring_c: Vector3
	var total: int = ys.size() + head_rings
	# Fit is stable for each resident and independent of the face RNG.
	# Loose long-sleeved shirts can be worn open over a tee. Keep their
	# original sleeves and collar, recess the inner panel on this loft.
	var open_shirt := p.top == BodyParams.Top.JACKET and p.ease < 0.020
	var panels := not crowd and (p.top == BodyParams.Top.OVERSHIRT or p.top == BodyParams.Top.JACKET)
	var binding := (0.0045 if p.top == BodyParams.Top.KNIT else 0.003) * s
	var crew := not crowd and (p.top < BodyParams.Top.SHIRT or p.top == BodyParams.Top.KNIT)
	# Plain and patterned knits share geometry. The upper part of the
	# unused panel channel is outside the occlusion interval below 0.9.
	var knit_border := not crowd and p.top == BodyParams.Top.KNIT and p.ease > 0.013
	var fit_phase := float(posmod(p.seed, 997)) * 2.4
	var waist_gap := 0.033 - 0.012 * sin(fit_phase)
	var bias := 0.007 * cos(fit_phase * 1.7)
	# The trunk and head share one angular grid. Keep double precision
	# through the radial solve before storing the final mesh vertices.
	var angles := PackedFloat64Array()
	var cosines := PackedFloat64Array()
	var sines := PackedFloat64Array()
	for column: int in n:
		var angle := _theta(column, n)
		angles.append(angle)
		cosines.append(cos(angle))
		sines.append(sin(angle))
	# The neck cylinder has the same radius along a ray at every
	# height. Apply the throat and jaw tapers separately for each row.
	var radii := PackedFloat64Array()
	radii.resize(n / 2 + 1)
	var neck_radii := PackedFloat64Array()
	for column: int in radii.size():
		neck_radii.append(_neck_r(sines[column]))
	for ri: int in total:
		var start: int = _v.size()
		var is_head: bool = ri >= ys.size()
		var yy: float
		var v: float = 0.0
		var prof: PackedFloat32Array
		if is_head:
			var hi: int = ri - ys.size()
			if hi == 0 and crowd and n == 14 and _orbit_fit > 0.0:
				_crowd_face_start = start
			if hi == 0 and not crowd:
				_jaw_start = start
				_jaw_columns = n
			v = lerpf(vstart, 0.992, float(hi) / float(head_rings - 1)) if crowd else HEAD_LEVELS[hi]
			if crowd and hi == 0:
				# Keep the lowest ring just beneath the jaw so the front
				# of the neck can brighten again above the collar.
				v = -0.025
			elif crowd and hi == head_rings - 3:
				# Sample the curved vault at roughly equal angular steps.
				# Uniform heights leave a long straight edge below the cap.
				v = 0.803
			elif crowd and hi == head_rings - 2:
				v = 0.924
			yy = p.chin_y + v * p.head_h
			ring_c = Vector3(0.0, yy, -0.012 * s)
		else:
			yy = ys[ri]
			prof = _trunk_profile(keys, yy)
			ring_c = Vector3(0.0, yy, prof[4])
		var fit: float = 0.0
		var folds: float = 0.0
		var rise: float = (yy - p.hip_y) / (p.shoulder_y - p.hip_y)
		if not is_head:
			var drape: float = smoothstep(-0.009, 0.002, (yy - p.shirt_y) / s) if not crowd else 1.0
			drape *= 1.0 - smoothstep(0.93, 1.1, rise)
			fit = (0.018 if crowd else p.ease) * drape
			# Fabric falls from chest to hips instead of tracing the waist.
			var slack: float = maxf(0.0, lerpf(p.hip_half_w, p.chest_half_w, clampf(rise, 0, 1)) - prof[1])
			prof[1] += slack * 0.7 * drape
			# Room over the thigh as it swings forward. Below the hem the
			# pelvis tapers back into the trouser legs.
			var skirt: float = drape * (1.0 - smoothstep(0.0, 0.32, rise))
			prof[2] += (maxf(0.0, p.hip_d * 0.52 - prof[2]) + 0.009 * s) * skirt
			prof[1] += 0.005 * s * skirt
			folds = drape * (1.0 - smoothstep(0.42, 0.84, rise)) if not crowd else 0.0
		# Pull the ribbed edge up the sides and nape. A deep neckline
		# should fall at the throat without baring the shoulder ridge.
		var lift := 0.0
		if crew and not is_head:
			lift = smoothstep(p.shoulder_y - 0.056 * s, p.neck_y - 0.010 * s, yy)
		# Ease the hood binding up the nape. Spread the rise over enough
		# rows to keep the fabric coordinate increasing even on a deep cut.
		var hood_rise := 0.0
		if not is_head and not crowd and p.top == BodyParams.Top.HOODIE:
			hood_rise = (p.neckline + 0.014 * s) * smoothstep(p.neck_y - 0.082 * s, p.neck_y - 0.013 * s, yy)
		var opening := 0.0
		var drift := 0.0
		if panels and not is_head:
			var h := clampf((yy - p.shirt_y) / (p.neck_y - p.shirt_y), 0.0, 1.0)
			# Gravity opens the bottom below the waist. Let the two panels
			# hang slightly off centre before they meet the fixed collar.
			var flare := 1.0 - smoothstep(0.0, 0.34, h)
			opening = lerpf(waist_gap, 0.09, smoothstep(0.34, 0.98, h)) + 0.031 * flare
			if open_shirt:
				opening *= 0.79
			drift = bias * (1.0 - smoothstep(0.3, 0.72, h)) * (1.0 - 1.6 * flare)
		# Every vertex above the jaw follows the head alone. Even the
		# lowest displaced nose row clears the 20 mm neck blending zone.
		var rigid_head := is_head and v >= 0.27
		# Between thigh and shoulder influences only height affects the
		# weights. The folds here change radius, leaving every y identical.
		var spine_ring := not is_head and ring_c.y >= p.hip_y + THIGH_BLEND_TOP * s and ring_c.y <= p.shoulder_y - ARM_BLEND_DROP * s
		if rigid_head:
			_reserve_head_ring(n)
		elif spine_ring:
			_trunk_weights(ring_c)
		# The lobe ends 29 mm below the ear centre on a 230 mm head.
		# Shade the skin beneath the overhang, fading into the upper jaw.
		var lobe := 0.0
		if not crowd and rigid_head and v < 0.42:
			lobe = 0.68 * _g(v - 0.350, 0.036)
		# A little less skylight reaches the hollow above the arch. Set
		# the falloff once per ring. The deepest temples lose up to 19%.
		var below_arch := _cheek_hollow > 0.0 and v > 0.15 and v < 0.469
		var temple := 0.0
		if temple_mm > 0.0 and v > 0.42 and v < 0.70:
			temple = 0.112 * temple_mm * smoothstep(0.092, 0.0, absf(v - _temple_height - 0.075))
		var roots := 0.0
		if receding and rigid_head and v > 0.59:
			roots = maturity * (0.28 - 0.035 * recession) * smoothstep(0.59, 0.72, v)
			roots *= smoothstep(0.99, 0.82 - 0.040 * recession, v)
		# The landmark falloffs depend on rest height, including on
		# rows where the nose or mouth moves the visible surface.
		var face_uv := is_head and v >= 0.0
		var eye_blend := smoothstep(0.36, 0.46, v) if face_uv else 0.0
		var mouth_width := lerpf(_mouth_scale, 1.0, smoothstep(0.235, 0.31, v)) if face_uv else 1.0
		# The regular rows at 0.174 and 0.291 miss both the lip crest
		# and the hollow below the nose. Move only the centre sample
		# of each row, preserving the fitted cheek and eye columns.
		var centre_level := v
		var chin_pad := 0.0
		if crowd and is_head:
			var row := ri - ys.size()
			if row == 4:
				centre_level = 0.362
			elif _orbit_fit > 0.0:
				if row == 3:
					centre_level = 0.270
				elif row == 2:
					centre_level = 0.207
				elif row == 1:
					# The segment to the lip spans the chin prominence
					# at 0.085. Recover half the missing projection.
					chin_pad = 0.009 * p.head_h
		for i: int in n:
			var th := angles[i]
			var cx := cosines[i]
			var sz := sines[i]
			var pos: Vector3
			var raised := 0.0
			var around: float
			var panel_edge := opening + signf(cx) * drift if panels else 0.0
			var level := centre_level if i == n / 2 else v
			if is_head:
				# The neutral skull uses abs(x) and signed depth. Opposite
				# columns have the same radius. Weights, UVs and expression
				# offsets still evaluate separately on each side.
				if i <= n / 2:
					radii[i] = _face_r(cx, sz, level, neck_radii[i])
				var r := radii[mini(i, n - i)]
				pos = ring_c + Vector3(cx * r, (level - v) * p.head_h, sz * r)
				if i == n / 2:
					pos.z += chin_pad
				if not crowd and sz > 0.0 and v > 0.081 and v < 0.30:
					pos.y += _mouth_shift(v, pos.x) + _corner_shift(v, pos.x)
				# Move the nasal rings as a unit. Keep the lips, eyes and
				# side planes fixed, with room for the philtrum in between.
				if sz > 0.0 and v > 0.234 and v < 0.486:
					var nose := smoothstep(0.248, 0.369, level) * smoothstep(0.486, 0.363, level)
					pos.y -= p.head_h * _nose_drop * nose * smoothstep(0.18, 0.06, absf(pos.x) / p.head_h)
			else:
				var e: float = prof[5]
				var x: float = _se(cx, e) * prof[1]
				var z: float = _se(sz, e) * (prof[2] if sz > 0.0 else prof[3])
				var rad: Vector2 = Vector2(x, z)
				var rl: float = rad.length()
				var dir: Vector2 = rad / rl if rl > 1e-6 else Vector2(cx, sz)
				# Chest, neck and back profiles are even in x. Reuse the
				# head's half-ring buffer before applying asymmetric folds.
				if i <= n / 2:
					radii[i] = _trunk_bumps(x, yy, sz, s) * (0.65 if fit > 0.0 else 1.0)
				rl += radii[mini(i, n - i)]
				rl += fit * s
				if folds > 0.0:
					rl += s * folds * (0.0035 * sin(9.0 * th + rise * 3.0) + 0.005 * sin(33.0 * rise + 3.0 * cx + 1.5 * sz))
				if panels and sz > 0.0 and fit > 0.0:
					var edge := absf(dir.x * rl / s) - panel_edge
					rl -= fit * 0.68 * s * (1.0 - smoothstep(-0.016, 0.016, edge))
				if lift > 0.0:
					var scoop := smoothstep(-0.025 * s, 0.036 * s, prof[4] + dir.y * rl)
					scoop *= 1.0 - smoothstep(0.34, 1.16, absf(dir.x * rl) / p.neck_r)
					raised = lift * (0.009 * s + p.neckline * (1.0 - scoop))
					# A rib-knit crew has a shallower round front than the tee.
					if p.top == BodyParams.Top.KNIT:
						raised += lift * scoop * 0.015 * s * _g(dir.x * rl, 0.034 * s)
					# The cut follows neck width. Centre the roll just below the
					# shader's separate, stature-normalized skin boundary.
					var throat := smoothstep(-0.035, 0.035, (prof[4] + dir.y * rl) / s)
					throat *= 1.0 - smoothstep(0.0, 0.085, absf(dir.x * rl) / s)
					var seam := p.neck_y + raised - p.neckline - 0.021 * p.height * throat
					rl += binding * _g(yy - seam + 0.008 * s, 0.014 * s)
				elif hood_rise > 0.0:
					raised = hood_rise * smoothstep(0.15, -0.64, sz)
				pos = Vector3(dir.x * rl, yy, prof[4] + dir.y * rl)
				if not crowd and yy > p.shoulder_y - 0.032 * s:
					# A shallow trapezius ridge rises toward the nape. Keep
					# the front of the collar in its original position.
					var ridge := smoothstep(0.82, 1.35, absf(pos.x) / p.neck_r) * (1.0 - smoothstep(0.56, 0.86, absf(pos.x) / p.shoulder_half))
					pos.y += 0.011 * s * ridge * _g((yy - p.neck_y) / s + 0.016, 0.024)
			if not rigid_head and not spine_ring:
				if is_head and not crowd:
					# Behind the jaw the neck blend only depends on y.
					# Refresh at the seam and on leaving the front arc.
					if i == 0 or sz > 0.0 or sines[i - 1] > 0.0:
						_face_weights(pos, v, sz)
				else:
					_trunk_weights(pos)
			var uv: Vector2
			var part: float = PART_TRUNK
			# Never interpolate the face UVs into a triangle at the collar.
			if face_uv:
				part = PART_HEAD
				# Fold at the nose. The old 1-to-0 wrap at the temple
				# interpolated through every frontal skin effect.
				around = 0.25 - absf(th / TAU - 0.25)
				# The nostrils follow the displaced tip in rest coordinates.
				uv = Vector2(pos.x / p.head_h, level - 0.5)
				# Bake landmark placement into rest UVs. The eye aperture
				# and iris move together without scaling the pupil or gaze.
				if sz > 0.0:
					if eye_blend > 0.0:
						uv.x -= signf(uv.x) * (_eye_offset / 0.23) * smoothstep(0.0, 0.07, absf(uv.x)) * eye_blend
					if mouth_width != 1.0:
						uv.x /= mouth_width
				if not crowd and v >= 0.25 and v < 0.36 and sz > 0.0 and absf(uv.x) < 0.115:
					_nose_base.append(start + i)
			else:
				around = fposmod(th / TAU, 1.0)
				# Continuous across the cylindrical seam, also for bag straps.
				uv = Vector2(pos.x, pos.z) / s
			var ao: float = 1.0 - panel_edge
			if knit_border and not is_head:
				ao = 0.94
			if is_head and v < 0.16 and sz > 0.0:
				if crowd:
					# The first two template rings straddle the chin. Taper
					# the shelter up over the jaw and let the sides catch sky.
					var shelter := 0.78 if v < 0.0 else 0.16
					ao = 1.0 - shelter * smoothstep(0.10, 0.83, sz)
				else:
					# Spread the shadow over the full chin so no single
					# ring creates a dark line as the head inclines.
					var shade := 0.43 * (1.0 - smoothstep(-0.06, 0.16, v))
					# Where the head joins the neck, let light wrap in from the
					# sides. The patch ends higher under the ears than the chin.
					if v < 0.0:
						if v < -0.04:
							shade *= 0.55 * smoothstep(0.35, 0.95, sz)
						else:
							shade *= 0.69 if v < -0.01 else 0.92
						shade += 0.053 * smoothstep(0.60, 0.98, sz) * (1.0 - smoothstep(-0.035, 0.005, v))
					ao = 1.0 - shade * smoothstep(0.0, 0.48, sz)
			elif lobe > 0.0 and absf(sz) < 0.32:
				var depth := (pos.z - ring_c.z) / p.head_h
				ao *= 1.0 - lobe * _g(depth + 0.012, 0.050)
			elif temple > 0.0 and sz > 0.17 and sz < 0.68:
				# The earward end is more sheltered. Keep the cheek crest lit.
				ao *= 1.0 - temple * smoothstep(0.17, 0.38, sz) * smoothstep(0.68, 0.38, sz)
			elif below_arch and sz > 0.215 and sz < 0.86:
				# Keep the recess readable in skylight. The crest stays clear.
				ao -= 0.38 * _under_arch(sz, v)
			if roots > 0.0:
				ao *= 1.0 - roots * smoothstep(0.56, -0.68, sz)
			# Above the jaw the skin shader reads age in centuries.
			# Keep height through the collar and neck transition.
			var coord: float = float(p.age) * 0.01 if is_head and v > 0.08 else (yy - raised) / p.height
			if rigid_head:
				_head_vert(start + i, pos, uv, part, coord, around, ao)
			else:
				if not crowd and yy < p.shirt_y - 0.004 * s:
					_hips.append(_v.size())
				_vert(pos, uv, part, coord, around, ao)
			if crowd and face_uv and v > 0.05 and v < 0.88 and sz < 0.30:
				# The receding cut loses the full hair shell in this tier.
				# Store its remaining hair at the temples and nape on the
				# shared scalp. The mask follows head turns without a card.
				var rear := smoothstep(0.0, 0.85, -sz)
				var root := 0.52 - 0.34 * smoothstep(0.20, 0.90, -sz)
				var lower := smoothstep(root - 0.04, root + 0.065, v)
				var upper := 1.0 - smoothstep(0.62 + 0.09 * rear, 0.78 + 0.12 * rear, v)
				_c1[4 * (start + i) + 3] = lower * upper * (0.48 + 0.42 * rear) * (1.0 - smoothstep(0.0, 0.30, sz))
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
	_ear(1.0)
	_ear(-1.0)


# The crowd only needs the outer silhouette and a shaded recess.
# Tuck the first ring into the head, sweep the upper rim back, and
# taper the lobe. These vertices share the head segment and yaw.
func _crowd_ear(sg: float, c: Vector3, hs: float) -> void:
	# Forward and up from the ear centre. Carry the rear edge down
	# to the heel of the lobe so two samples share its rounded base.
	const RIM := [Vector2(0.007, 0.024), Vector2(-0.0065, 0.0275), Vector2(-0.017, 0.006),
			Vector2(-0.004, -0.024), Vector2(0.007, -0.0275), Vector2(0.015, -0.007)]
	var start := _v.size()
	for ring: int in 2:
		for edge: Vector2 in RIM:
			# Tuck the rear attachment under the helix while keeping
			# the upper edge level with the scalp and the lobe soft.
			var yz := edge
			if ring == 0:
				yz.x *= 0.76 if yz.x < 0.0 else 0.93
				yz.y *= 0.86 if yz.y < 0.0 else 1.0
			var x := -0.014 if ring == 0 else 0.0115 - 0.34 * yz.x + 0.13 * yz.y
			var light := 0.74 - 0.34 * smoothstep(0.0, 0.012, -yz.x) if ring == 0 else 0.99
			var point := c + hs * Vector3(sg * x, yz.y, yz.x)
			_vert(point, yz / 0.23, PART_HEAD, 0.0, 0.75, light)
	var recess := c + hs * Vector3(0.006 * sg, -0.004, 0.004)
	var tip := _vert(recess, Vector2.ZERO, PART_HEAD, 0.0, 0.75, 0.28)
	var sides := RIM.size()
	_strip(start, start + sides, sides, c - Vector3(sg * 0.014 * hs, 0, 0), c + Vector3(sg * 0.010 * hs, 0, 0))
	_cap(start + sides, sides, tip, Vector3(sg, 0, 0.37))
	# The long attachment triangles would give the lip a hard crease.
	# Roll its normal out of the shaded bowl towards the outer contour.
	for i: int in sides:
		var edge: Vector2 = RIM[i]
		_normal_sum[start + i] = Vector3(sg, 5.0 * edge.y - 0.09, 0.14 + 16.0 * edge.x)
		_normal_sum[start + sides + i] = Vector3(sg, 16.5 * edge.y, 0.28 + 20.0 * edge.x)
	# The bowl faces slightly down but still receives light from the front.
	_normal_sum[tip] = Vector3(sg, -0.12, 0.13)


## Nested pinna contours, from the embedded root over the rolled outer edge
## to the recessed ear canal. The ear projects forwards as well as outwards.
func _ear(sg: float) -> void:
	const SIDES := 12
	const PROFILE := [Vector3(0.84, -0.009, 0.7), Vector3(1.0, 0.008, 0.85),
			Vector3(0.84, 0.014, 1.0), Vector3(0.58, 0.01, 0.86), Vector3(0.38, 0.011, 0.8)]
	# Starting at the front and moving upward, the groove is deepest
	# behind the rolled rim. Both folds flatten into the soft lobe.
	const GROOVE := [0.35, 0.55, 0.85, 1.0, 1.0, 0.95, 0.85, 0.62, 0.22, 0.0, 0.13, 0.35]
	# The small antitragus rises behind the notch above the lobe.
	const RIDGE := [0.8, 0.1, 0.46, 0.28, 0.87, 1.0, 0.94, 0.69, 0.52, 0.15, 0.0, 0.23]
	var hs: float = p.head_h / 0.23
	var c := Vector3(sg * p.head_w * 0.477, p.chin_y + 0.46 * p.head_h, -0.012 * p.height / 1.75 - 0.007 * hs)
	var normal := Vector3(sg, 0.0, 0.37)
	_wreset()
	_wadd(HumanSkeleton.HEAD, 1.0)
	if crowd:
		_crowd_ear(sg, c, hs)
		return
	_ear_roots.append(_v.size())
	var phase := float(p.seed % 997) * 1.7
	var lobe_length := 0.029 + 0.00055 * sin(phase)
	var rake := 0.22 + 0.075 * sin(phase * 1.8)
	var width := 0.015 + 0.0014 * cos(phase)
	var roll := 0.37 + 0.048 * sin(phase * 1.3)
	var covered := p.hair_style in [BodyParams.HAIR_LONG, BodyParams.HAIR_MEDIUM, BodyParams.HAIR_CURLY]
	var ear_shade := 0.68 if covered else 0.0
	if p.hair_style == BodyParams.HAIR_BALD:
		# A thin sideburn shelters the upper fold less than a full cut.
		ear_shade = 0.18 * smoothstep(62.0, 33.0, p.age)
	for k: int in PROFILE.size():
		var start: int = _v.size()
		var profile: Vector3 = PROFILE[k]
		for i: int in SIDES:
			var t: float = TAU * float(i) / float(SIDES)
			var radius := lobe_length if i == 9 else (0.0295 if i == 3 else 0.031)
			var y: float = sin(t) * radius * profile.x
			var front := cos(t)
			if k == 4:
				# Seat the tragus opposite the canal, below the midline.
				y -= 0.0025 * smoothstep(0.72, 1.0, front)
			var z: float = front * width * profile.x * (1.0 + y * 9.0) - rake * y
			var x: float = profile.y - roll * z + 0.12 * y
			# The upper helix turns back toward the temple. The neutral
			# hm08 section narrows about 5.5 mm per side near the tip.
			# Carry the folds together and leave the canal and lobe fixed.
			x -= 0.006 * smoothstep(0.003, 0.026, y)
			# Let the front edge meet the temple, with the tragus still
			# projecting above it. Keep the rear edge free of the skull.
			if k == 1 or k == 2:
				x -= (0.005 if k == 1 else 0.003) * smoothstep(0.72, 1.0, front)
			var light: float = profile.z
			if k == 0:
				# The base turns away from skylight behind the rim.
				light -= 0.34 * smoothstep(0.0, 0.012, -z)
			elif k == 1:
				# Round the lip into the lobe without lifting the canal.
				light += 0.10
			elif k == 3:
				x -= 0.0035 * GROOVE[i]
				light -= 0.64 * GROOVE[i]
			elif k == 4:
				# Raise the antihelix at the back and the tragus in front.
				x += 0.005 * RIDGE[i] - 0.002
				# Shelter the bowl but keep light on the raised cartilage.
				light = 0.16 + 0.69 * RIDGE[i]
			# Overhanging hair shades the upper recesses. The rolled
			# edge still catches light and the lobe falls below the cut.
			if ear_shade > 0.0 and k != 2:
				light *= 1.0 - ear_shade * smoothstep(-0.010, 0.026, y - 0.45 * z)
			var pos: Vector3 = c + Vector3(sg * x, y, z) * hs
			_vert(pos, Vector2(z, y) / 0.23, PART_HEAD, float(p.age) * 0.01, 0.75, light)
		if k > 0:
			for i: int in SIDES:
				var a: int = start + i
				var b: int = start + (i + 1) % SIDES
				var out: Vector3 = _v[a] - c if k == 1 else normal
				_tri(a - SIDES, b - SIDES, b, out)
				_tri(a - SIDES, b, a, out)
	var tip: int = _vert(c + Vector3(sg * 0.004, -0.003, 0.002) * hs, Vector2.ZERO, PART_HEAD, float(p.age) * 0.01, 0.75, 0.045)
	_cap(tip - SIDES, SIDES, tip, normal)
	if _jaw_start >= 0:
		_shade_ear_attachment(sg, _ear_roots[-1] + SIDES, hs)


# The helix stands clear of the head. Follow its actual rear edge from
# the lobe to the top of the outer ring. Shade the skin under that edge,
# keeping the stronger of this shelter and the existing lobe shadow.
func _shade_ear_attachment(sg: float, rim: int, hs: float) -> void:
	var lower := rim + 9
	# Only the lateral arc of the head can lie under the pinna.
	var first := floori(0.11 * _jaw_columns)
	var last := ceili(0.20 * _jaw_columns)
	for row: int in range(HEAD_LEVELS.bsearch(0.349), HEAD_LEVELS.bsearch(0.565)):
		var level := HEAD_LEVELS[row]
		var y := p.chin_y + level * p.head_h
		while lower > rim + 4 and _v[lower - 1].y < y:
			lower -= 1
		var a := _v[lower]
		var b := _v[lower - 1]
		var rear := lerpf(a.z, b.z, inverse_lerp(a.y, b.y, y))
		var shade := 0.50 * smoothstep(0.335, 0.380, level) * smoothstep(0.565, 0.486, level)
		var start := _jaw_start + row * _jaw_columns
		for i: int in range(first, last):
			var index := start + (i if sg > 0.0 else _jaw_columns - i)
			var distance := absf((_v[index].z - rear) / hs + 0.002)
			if distance < 0.015:
				var ao := 4 * index + 3
				_c0[ao] = minf(_c0[ao], 1.0 - shade * smoothstep(0.015, 0.0, distance))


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
	if y > p.shoulder_y and sz > 0.0:
		# Paired sternocleidomastoids diverge from the sternum toward
		# the ears, leaving a hollow above the clavicles.
		var u := smoothstep(p.shoulder_y, p.chin_y, y)
		var tendon := _g(absf(x) / p.neck_r - 0.16 - 0.66 * u, 0.21)
		b += s * adult * front * (0.004 * tendon - 0.005 * _g(x, 0.021 * s)) * u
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


## The skin and beard follow the same hinge. Free the lower lip, taper
## across the cheeks and leave the upper lip, nose and ear folds still.
## Above the chin the loft no longer needs any shoulder or torso weights.
func _face_weights(pos: Vector3, v: float, sz: float) -> void:
	_wreset()
	var jaw: float = 0.0
	if v < 0.27 and sz > 0.0:
		var side: float = smoothstep(0.11, 0.27, absf(pos.x) / p.head_h)
		var lip: float = 1.0 - smoothstep(0.172, 0.214, v)
		var cheek: float = 1.0 - smoothstep(0.05, 0.27, v)
		jaw = lerpf(lip, cheek, side) * smoothstep(0.0, 0.72, sz) * smoothstep(-0.06, 0.041, v)
	var d: float = 0.020 * p.height / 1.75
	var neck: float = (1.0 - smoothstep(-d, d, pos.y - p.chin_y)) * (1.0 - jaw)
	_wadd(HumanSkeleton.NECK, neck)
	_wadd(HumanSkeleton.HEAD, 1.0 - jaw - neck)
	_wadd(HumanSkeleton.JAW, jaw)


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
	var w_ua: float = smoothstep(p.shoulder_half * 0.62, p.shoulder_half * 0.94, ax) * smoothstep(p.shoulder_y - ARM_BLEND_DROP * s, p.shoulder_y - 0.08 * s, y) * (1.0 - smoothstep(p.shoulder_y + 0.0, p.shoulder_y + 0.035 * s, y)) * 0.75
	var w_cl: float = smoothstep(p.neck_r * 1.1, p.shoulder_half * 0.7, ax) * smoothstep(p.shoulder_y - 0.1 * s, p.shoulder_y, y) * (1.0 - w_head) * 0.6 * (1.0 - w_ua)
	# Buttocks / groin follow the thighs.
	var ul: int = HumanSkeleton.L_UPPER_LEG if side_l else HumanSkeleton.R_UPPER_LEG
	var w_th: float = smoothstep(p.hip_y + THIGH_BLEND_TOP * s, p.hip_y - 0.09 * s, y) * smoothstep(0.015 * s, p.hip_x * 0.9, ax) * 0.7
	var rest: float = (1.0 - w_ua) * (1.0 - w_cl) * (1.0 - w_th)
	# Most points have only one or two influences. Skip zero-weight
	# calls before evaluating the remaining blend factors.
	if w_hips > 0.0:
		_wadd(HumanSkeleton.HIPS, w_hips * rest)
	if w_spine > 0.0:
		_wadd(HumanSkeleton.SPINE, w_spine * rest)
	if w_chest > 0.0:
		_wadd(HumanSkeleton.CHEST, w_chest * rest)
	if w_neck > 0.0:
		_wadd(HumanSkeleton.NECK, w_neck * rest)
	if w_head > 0.0:
		_wadd(HumanSkeleton.HEAD, w_head * rest)
	if w_ua > 0.0:
		_wadd(ua, w_ua)
	if w_cl > 0.0:
		_wadd(cl, w_cl * (1.0 - w_ua))
	if w_th > 0.0:
		_wadd(ul, w_th * (1.0 - w_ua) * (1.0 - w_cl))


## Folded shirt / jacket collar. The front points sit lower and further
## apart. The rolled hood adds volume behind the neck.
func _collar() -> void:
	var s: float = p.height / 1.75
	var hood: bool = p.top == BodyParams.Top.HOODIE
	# Keep open collar tips above their own front panel. Loose shirts
	# part less at the chest than the heavier jackets and overshirts.
	var gap := 0.33
	if p.top == BodyParams.Top.JACKET or p.top == BodyParams.Top.OVERSHIRT:
		gap = 0.69 if p.ease < 0.020 else 0.79
	var n: int = 21
	var prev: int = -1
	var widths := [0.039, 0.068, 0.074, 0.012]
	var heights := [-0.065, -0.024, 0.018, -0.006]
	for row in 4:
		var start: int = _v.size()
		for i in n:
			var a: float = lerpf(gap, TAU - gap, float(i) / float(n - 1))
			var front: float = maxf(cos(a), 0.0)
			var back: float = maxf(-cos(a), 0.0)
			var r: float = widths[row] * s + p.neck_r * 0.46
			var drop: float = front * (0.016 + 0.033 * front)
			if hood:
				# Keep the neckline and lower seam anchored. Let the lower
				# roll hang over the back and turn the lip inward above it.
				drop += back * 0.048
				if row == 1:
					r += s * (0.024 + 0.036 * back * back)
					drop += 0.019 * back * back
				elif row == 2:
					# A rounded crest over each shoulder eases down to the
					# zipper in front and lies below the hair at the nape.
					r += s * (0.012 + 0.012 * front * front + 0.022 * back * back)
					drop = 0.016 + 0.035 * front * front + 0.043 * back * back
				# Ease the two free rows back onto the chest by the zip.
				# A full roll here leaves the cut ends hanging in midair.
				if front > 0.46 and (row == 1 or row == 2):
					var seat := p.chest_d * 0.37 + (p.ease - 0.022) * s if row == 1 else maxf(0.052 * s, p.chest_d * 0.26)
					r = lerpf(r, seat, smoothstep(0.46, 0.945, front))
			if not hood and p.hair_style == BodyParams.HAIR_LONG:
				# The raised lip folds under long hair at the nape. Retain
				# the open front and the seam where it joins the shirt.
				var fold: float = 1.0 - smoothstep(-0.14, 0.68, cos(a))
				if row == 2:
					r -= 0.033 * s * fold
					drop += 0.019 * fold
				elif row == 1:
					r -= 0.019 * s * fold
			var y: float = p.neck_y + s * (heights[row] - drop)
			var pos := Vector3(sin(a) * r, y, cos(a) * r - 0.018 * s + front * 0.036 * s)
			_trunk_weights(pos)
			_vert(pos, Vector2.ZERO, PART_COLLAR, float(row) / 3.0, a / TAU)
			if i > 0 and prev >= 0:
				var out := Vector3.UP if row == 3 else Vector3(sin(a), 0.0, cos(a))
				_tri(prev + i - 1, prev + i, start + i, out)
				_tri(prev + i - 1, start + i, start + i - 1, out)
		prev = start
	# Close both cut ends where they meet the placket.
	for end in [0, n - 1]:
		var i: int = prev - 3 * n + end
		var out := Vector3.LEFT if end == 0 else Vector3.RIGHT
		_tri(i, i + n, i + n * 2, out)
		_tri(i, i + n * 2, i + n * 3, out)


# Straps share the bag surface. The gripping side has a short movable
# section with tapered weights between fixed shoulder and chest anchors.
func _webbing(side: float) -> void:
	var s: float = p.height / 1.75
	var grip: bool = (posmod(p.seed, 257) > 128) == (side < 0.0)
	var center: Vector3 = p.strap_center(side)
	# Round the lower run over the chest. A horizontal cross section on
	# the diagonal run used to narrow the strap at the turn.
	var base := Vector3(side * p.hip_half_w, p.hip_y + 0.08 * s, -0.045 * s)
	var flank := Vector3(side * (p.chest_half_w + p.ease), p.chest_y - 0.07 * s, p.chest_d * 0.33)
	var front := Vector3(side * p.shoulder_half * 0.70, p.chest_y, p.chest_d * 0.435 + p.ease * s + p.bust * 0.72)
	var lower := center + Vector3(-side * 0.010, -0.069, 0.037) * s + Vector3.BACK * (0.053 * p.bust)
	var centers: Array[Vector3] = [base, base.lerp(flank, 0.70)]
	var control := Vector3(front.x, front.y - 0.018 * s, front.z + 0.022 * s + 0.35 * p.bust)
	for k: int in range(1, 6):
		centers.append(centers[1].bezier_interpolate(flank, control, lower, k / 6.0))
	centers.append(lower)
	var pinch: int = centers.size() + 1
	# The thinner shoulder of a fitted shirt needs a shallower turn.
	var inset := lerpf(0.011, 0.021, smoothstep(0.008, 0.034, p.ease))
	# Follow the chest on both sides. Only the supported side will
	# move away from this curve when the wearer takes hold.
	centers.append_array([center + Vector3(-side * 0.007, -0.031, 0.019) * s,
		center, center + Vector3(side * 0.004, 0.023, -inset) * s])
	# Round both corners of the shoulder with two quadratic arcs sharing
	# a tangent at the crown. Keep the pinch and pack attachment fixed.
	var pack := Vector3(side * 0.094 * s, p.hip_y + 0.42 * s, -0.158 * s)
	var entry: Vector3 = centers.back()
	var shoulder := Vector3(center.x + side * 0.008 * s, p.neck_y - 0.011 * s, 0.049 * s)
	var back := Vector3(center.x, p.neck_y - 0.027 * s, -0.111 * s)
	var crown := shoulder.lerp(back, 0.5)
	var exit_point := back.lerp(pack, 0.39)
	for k: int in range(1, 4):
		var t := k / 3.0
		centers.append(entry.lerp(shoulder, t).lerp(shoulder.lerp(crown, t), t))
	for k: int in range(1, 3):
		var t := 0.50 if k == 1 else 0.73
		centers.append(crown.lerp(back, t).lerp(back.lerp(exit_point, t), t))
	centers.append(pack)
	const PULL := [0.04, 0.18, 0.48, 1.0, 1.0, 1.0, 0.35]
	for i: int in centers.size():
		var offset: int = i - pinch
		var pull: float = PULL[offset + 4] if grip and offset >= -4 and offset <= 2 else 0.0
		var c: Vector3 = centers[i]
		var tangent: Vector3 = (centers[mini(i + 1, centers.size() - 1)] - centers[maxi(0, i - 1)]).normalized()
		var across := Vector3(1.0, 0, -side * (0.17 if offset >= -1 else 0.50) if offset <= 1 else 0.0)
		if offset < -1:
			across = across.slide(tangent).normalized()
		var normal: Vector3 = across.cross(tangent).normalized()
		var width: float = 0.019 * s
		if grip and absi(offset) <= 1:
			width = clampf(0.013, 0.013 * s, 0.017 * s)
		var start: int = _v.size()
		for k: int in 4:
			var x: float = -1.0 if k == 0 or k == 3 else 1.0
			var point: Vector3 = c + across * (x * width) + normal * (s * (0.0036 if k < 2 else -0.0036))
			if pull > 0.0:
				_wreset()
				_wadd(HumanSkeleton.CHEST, 1.0 - pull)
				_wadd(HumanSkeleton.WEBBING, pull)
			else:
				_trunk_weights(point)
			_vert(point, Vector2(3.0, x), PART_BAG, 0.5 + float(offset) / (2.0 * pinch), float(k) / 4.0)
		if i > 0:
			_strip(start - 4, start, 4, centers[i - 1], c)


# Gusseted outer pocket. Keep the rear half inside the pack and use the
# same spine weights so the two surfaces stay together through a stride.
func _pack_pocket() -> void:
	const SIDES := 16
	const LEVEL := [0.0, 0.07, 0.21, 0.78, 0.94, 1.0]
	const RADIUS := [0.71, 0.94, 1.0, 0.98, 0.88, 0.68]
	var s: float = p.height / 1.75
	var tall: bool = posmod(p.seed, 3) == 0
	var full: float = float(posmod(p.seed, 17)) / 16.0
	var half_w: float = (0.106 if tall else 0.118) * s
	var half_d: float = (0.034 + 0.017 * full) * s
	var prev: int = -1
	var prev_c := Vector3.ZERO
	for row: int in LEVEL.size():
		var t: float = LEVEL[row]
		var c := Vector3(0, p.hip_y + (0.099 + t * (0.21 if tall else 0.166)) * s,
				-0.48 * p.chest_d - (0.161 - 0.012 * t) * s)
		var start: int = _v.size()
		for i: int in SIDES:
			var a: float = TAU * float(i) / SIDES
			var x: float = _se(cos(a), 3.8)
			var z: float = _se(sin(a), 3.8)
			var pos: Vector3 = c + Vector3(x * half_w, 0, z * half_d) * RADIUS[row]
			pos.z += 0.018 * s * x * x
			pos.y += s * (0.008 * x * x + 0.004 * x * (full - 0.5))
			_trunk_weights(pos)
			_vert(pos, Vector2(4.0, x), PART_BAG, t, full)
		if prev >= 0:
			_strip(prev, start, SIDES, prev_c, c)
		if row == 0 or row == LEVEL.size() - 1:
			_trunk_weights(c)
			var cap: int = _vert(c, Vector2(4.0, 0.0), PART_BAG, t, full)
			_cap(start, SIDES, cap, Vector3.DOWN if row == 0 else Vector3.UP)
		prev = start
		prev_c = c


## Low-poly soft luggage, one part per bag in the same skinned surface.
## The shared crowd mesh contains both, selected by the instance bits.
func _bag(pack: bool) -> void:
	var s: float = p.height / 1.75
	var n: int = 8 if crowd else 16
	var radii := [0.71, 1.0, 0.97, 0.81, 0.49]
	var levels := [0.0, 0.091, 0.58, 0.89, 1.0]
	var prev: int = -1
	var prev_c: Vector3
	for k in levels.size():
		var start: int = _v.size()
		var t: float = levels[k]
		var c := Vector3(0, p.hip_y + (BAG_BOTTOM + t * BAG_HEIGHT) * s, -0.48 * p.chest_d - (0.077 - t * 0.022) * s)
		var half_w: float = 0.146 * s
		var half_d: float = 0.097 * s
		if not pack:
			c = p.satchel_center(t)
			if not crowd:
				c.z += BodyParams.SATCHEL_STANDOFF * p.stoop * s
			half_w = 0.112 * s
			half_d = 0.042 * s
		for i in n:
			var a: float = TAU * float(i) / float(n)
			var offset := Vector3(_se(cos(a), 3.6) * half_w, 0, _se(sin(a), 3.6) * half_d)
			if not pack:
				offset = offset.rotated(Vector3.UP, 0.59)
				offset.y = 0.21 * offset.x
			var pos: Vector3 = c + offset * float(radii[k])
			_luggage_weights(pos, pack)
			_vert(pos, Vector2(1.0 if pack else 2.0, offset.x / half_w), PART_BAG, t, a / TAU)
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		if k == 0 or k == levels.size() - 1:
			_luggage_weights(c, pack)
			var cap: int = _vert(c, Vector2(1.0 if pack else 2.0, 0.0), PART_BAG, t, 0.0)
			_cap(start, n, cap, Vector3.DOWN if k == 0 else Vector3.UP)
		prev_c = c
		prev = start


# The satchel and the backpack never share a near mesh.
func _luggage_weights(point: Vector3, pack: bool) -> void:
	if pack or crowd:
		_trunk_weights(point)
	else:
		_wreset()
		_wadd(HumanSkeleton.WEBBING, 1.0)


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


func _arm(sg: float, n: int) -> int:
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
	var rings: int = 20 if detail == DETAIL_NEAR else 8
	var tailoring: float = 0.012 if crowd else (0.009 + p.ease * 0.45)
	var prev: int = -1
	var prev_c: Vector3
	var first_c: Vector3
	var first_start: int = -1
	# Reuse the last three long-sleeve rings for the gathered fabric,
	# cuff band and turned edge. The palm supplies the inner opening.
	var cuff: bool = not crowd and p.sleeve > 0.9
	var ribbed: bool = p.top == BodyParams.Top.KNIT or p.top == BodyParams.Top.HOODIE
	var clearance: float = (0.005 if ribbed else 0.006 + 0.16 * p.ease) * s
	var hs: float = p.hand_len / 0.19
	var checked := not crowd and p.top == BodyParams.Top.OVERSHIRT
	var under_vest := not crowd and p.top == BodyParams.Top.VEST
	# The near palm supplies the terminal ring at the wrist.
	for ri: int in (rings if crowd else rings - 1):
		var t: float = lerpf(prof[0][0], prof[prof.size() - 1][0], float(ri) / float(rings - 1)) * s
		if crowd and (ri == 1 or ri == 2):
			# Put the next sleeve section over the deltoid. Uniform
			# spacing left almost 90 mm between the cap and biceps.
			t = (0.033 if ri == 1 else 0.122) * s
		var edge: bool = cuff and ri == rings - 2
		var band: bool = cuff and ri == rings - 3
		var fold: bool = cuff and ri == rings - 4
		if edge:
			t = total + 0.002 * s
		elif band:
			t = total - (0.035 if ribbed else 0.028) * s
		elif fold:
			t = total - 0.051 * s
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
		var cloth: float = 1.0 if crowd else 1.0 - smoothstep(p.sleeve - 0.018, p.sleeve + 0.018, t / total)
		r += s * cloth * tailoring
		if not crowd and p.sleeve > 0.9:
			r += s * cloth * (0.0026 * sin(41.0 * along + sg) - 0.007 * smoothstep(0.89, 0.97, along))
		if crowd and ri == 0:
			# Start inside the sloping shirt at the shoulder ridge.
			# Leave enough overlap for the upper arm to swing forward.
			c.x -= sg * 0.010 * s
			c.y += 0.011 * s
			fs *= 0.78
		elif crowd and (ri == 1 or ri == 2):
			# Keep widening below the shoulder. A constant width down
			# to the biceps reads as a square edge in rear views.
			ls *= 1.04 if ri == 1 else 1.17
			fs *= 0.93 if ri == 1 else 1.08
		elif not crowd and t < 0.15 * s:
			# Round the deltoid into the shoulder seam instead of ending
			# the sleeve with a flat cap beside the sloping shirt.
			var crown := 1.0 - smoothstep(-0.03, 0.075, t / s)
			c.x -= sg * 0.013 * s * crown
			c.y += 0.009 * s * crown
			if under_vest and ri == 0:
				# The hidden sleeve cap can poke through the quilted shoulder
				# as the clavicle rises. Leave the exposed deltoid in place.
				c.y -= 0.012 * s
			r += 0.005 * g * _g(t / s - 0.048, 0.060)
		var we: float = smoothstep(l1 - 0.035 * s, l1 + 0.035 * s, t)
		var ww: float = smoothstep(total - 0.02 * s, total + 0.015 * s, t)
		if edge:
			# Follow the opening through wrist flexion. Keep the outer edge
			# just inside the shader's cloth interval.
			ww = 0.5
			along = 0.996
		var wtop: float = (1.0 - smoothstep(-0.045 * s, 0.01 * s, t)) * 0.45
		_wreset()
		_wadd(b0 + 1, (1.0 - we) * (1.0 - wtop))
		_wadd(b0 + 2, we * (1.0 - ww))
		_wadd(b0 + 3, ww)
		_wadd(b0, wtop)
		# The quilted armhole shades the sleeve cap, then narrows
		# around the front and back as the deltoid emerges.
		var cap := 0.0
		var sides := 0.0
		if under_vest and t < 0.18 * s:
			cap = 0.37 * (1.0 - smoothstep(-0.020, 0.044, t / s))
			sides = (0.37 - cap) * (1.0 - smoothstep(0.060, 0.18, t / s))
		for i: int in n:
			var th: float = -PI * 0.5 + TAU * float(i) / float(n)
			var forward := sin(th)
			var pos: Vector3 = c + fr[0] * (cos(th) * r * ls) + fr[1] * (forward * r * fs)
			if crowd and ri == 0:
				pos.y -= (pos.x - c.x) * sg * 0.42
			elif not crowd and t < 0.07 * s:
				# Carry the shirt slope across the shoulder point, easing
				# into the deltoid rather than forming a shelf above it.
				pos.y -= (pos.x - c.x) * sg * 0.28 * (1.0 - smoothstep(-0.03, 0.07, t / s))
			if edge or band:
				var gap: float = clearance + (0.002 * s if band else 0.0)
				pos = c + fr[0] * (_se(cos(th), 2.6) * (0.0185 * hs + gap))
				pos += fr[1] * (_se(sin(th), 2.6) * (0.030 * hs + gap))
				pos += d * (s * (0.001 if edge else 0.003) * sin(2.0 * th + sg))
			elif fold:
				var gather: float = sin(3.0 * th + sg + float(p.seed % 17))
				pos += (pos - c).normalized() * (0.004 * s * gather)
				pos += d * (0.005 * s * gather)
			var around := fposmod(th / TAU, 1.0)
			var uv := Vector2(around, along)
			if checked:
				# Fold the symmetric print at opposite meridians so the closing
				# triangle spans one segment. Measure down the unbent sleeve.
				uv = Vector2(_check_u(i, n), (S.y - t) / p.height)
			_vert(pos, uv, PART_ARM, along, around, 1.0 - cap - sides * forward * forward)
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		else:
			first_start = start
			first_c = c
		prev = start
		prev_c = c
	_wreset()
	_wadd(b0 + 1, 1.0)
	var cap0: int = _vert(first_c - d1 * 0.01, Vector2(0.0, _uv[first_start].y), PART_ARM, 0.0, 0.0, _c0[4 * first_start + 3])
	_cap(first_start, n, cap0, -d1)
	if crowd:
		_wreset()
		_wadd(b0 + 3, 1.0)
		var cap1: int = _vert(prev_c + d2 * 0.008, Vector2(0.0, 1.0), PART_ARM, 1.0, 0.0)
		_cap(prev, n, cap1, d2)
	return prev


static func _prof_lookup(prof: Array[PackedFloat32Array], t: float, col: int) -> float:
	if t <= prof[0][0]:
		return prof[0][col]
	for i: int in range(1, prof.size()):
		if t <= prof[i][0]:
			var f: float = (t - prof[i - 1][0]) / maxf(prof[i][0] - prof[i - 1][0], 1e-6)
			f = f * f * (3.0 - 2.0 * f)
			return lerpf(prof[i - 1][col], prof[i][col], f)
	return prof[prof.size() - 1][col]


static func _check_u(i: int, sides: int) -> float:
	return absf(float(i) / sides - 0.5) * (4.0 / 11.0)


## Advance the nearer angular midpoint first to join 14 arm and 12 hand samples.
func _join_wrist(arm: int, hand: int, center: Vector3, down: Vector3) -> void:
	var rim: int = _v.size()
	for i: int in HAND_SIDES:
		var around: float = _c0[4 * (hand + i) + 2]
		var uv := Vector2(around, 1.0)
		if p.top == BodyParams.Top.OVERSHIRT:
			# Turn the last row inward without stretching the print across the palm UVs.
			uv = Vector2(_check_u(i, HAND_SIDES), _uv[arm].y)
		var a: int = _vert(_v[hand + i], uv, PART_ARM, 1.0, around)
		if p.sleeve < 0.9:
			_wrists.append(Vector2i(a, hand + i))
	var i: int = 0
	var k: int = 0
	while i < ARM_SIDES or k < HAND_SIDES:
		var a: int = arm + i % ARM_SIDES
		var b: int = rim + k % HAND_SIDES
		var out: Vector3 = down if p.sleeve > 0.9 else _v[b] - center
		if (2 * i + 1) * HAND_SIDES < (2 * k + 1) * ARM_SIDES:
			i += 1
			_tri(a, arm + i % ARM_SIDES, b, out)
		else:
			k += 1
			_tri(a, rim + k % HAND_SIDES, b, out)


## Three omitted palm quads give eight boundary points. Walk from wrist
## to index along the thumb side, then return along the inside of the palm.
func _thumb_web(root: int, thumb: int, sg: float) -> void:
	var inner: int = root + (5 if sg > 0.0 else 7)
	var outer: int = root + 6
	var rim := [inner, outer, outer + HAND_SIDES, outer + 2 * HAND_SIDES,
			outer + 3 * HAND_SIDES, inner + 3 * HAND_SIDES, inner + 2 * HAND_SIDES, inner + HAND_SIDES]
	# The longest side of the web spans two edges of the palm.
	const MATCH := [0, 1, 2, 3, 3, 4, 5, 6]
	for i: int in 8:
		var j2: int = (i + 1) % 8
		var a: int = rim[i]
		var b: int = rim[j2]
		var c: int = thumb + MATCH[j2]
		var d: int = thumb + MATCH[i]
		# The web already has explicit winding. Zero keeps this order.
		if sg > 0.0:
			_tri(a, b, c, Vector3.ZERO)
			if c != d:
				_tri(a, c, d, Vector3.ZERO)
		else:
			_tri(a, c, b, Vector3.ZERO)
			if c != d:
				_tri(a, d, c, Vector3.ZERO)


func _hand(sg: float, n: int, arm: int) -> void:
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
	var rings := 2 if crowd else 6
	var widths := PackedFloat32Array([0.027, 0.036, 0.042, 0.044, 0.041, 0.037, 0.03, 0.02])
	var thick := PackedFloat32Array([0.017, 0.017, 0.016, 0.015, 0.013, 0.011, 0.0095, 0.007])
	var prev: int = -1
	var prev_c: Vector3
	var root: int = -1
	var first_start: int = -1
	for ri: int in rings:
		var u: float = ri * 0.25 if crowd else float(ri) / float(rings - 1) * 0.445
		var t: float = lerpf(-0.012, 1.0, u) * p.hand_len
		var c: Vector3 = W + d * t + fwd * (0.004 * hs)
		var hw: float = _cr(widths, u) * hs
		var ht: float = _cr(thick, u) * hs * (1.0 if crowd else 1.0 - 0.24 * smoothstep(0.38, 0.54, u))
		if ri == 0 and not crowd:
			c = W
			hw = 0.030 * hs
			ht = 0.0185 * hs
		var start: int = _v.size()
		_wreset()
		var ww: float = 0.5 if ri == 0 and not crowd else smoothstep(-0.01, 0.02 * s, t)
		_wadd(b0 + 3, ww)
		_wadd(b0 + 2, 1.0 - ww)
		for i: int in n:
			var th: float = -PI * 0.5 + TAU * float(i) / float(n)
			var pos: Vector3 = c + lat * (_se(cos(th), 2.6) * ht) + fwd * (_se(sin(th), 2.6) * hw)
			if not crowd:
				pos -= d * (0.009 * hs * sin(th) * sin(th) * smoothstep(0.35, 0.54, u))
			_vert(pos, Vector2(u, 0.0), PART_HAND, u, fposmod(th / TAU, 1.0))
		if prev >= 0:
			if ri == 1:
				root = start
			var web: bool = not crowd and ri >= 2 and ri <= 4
			_strip(prev, start, n, prev_c, c, (5 if sg > 0.0 else 6) if web else -1)
		else:
			first_start = start
			if not crowd:
				# The entire ring shares the same wrist weights.
				_join_wrist(arm, start, W, d)
		prev = start
		prev_c = c
	_wreset()
	_wadd(b0 + 3, 1.0)
	if crowd:
		for i: int in range(1, n - 1):
			_tri(first_start, first_start + i, first_start + i + 1, -d)
		_crowd_digits(prev, W, d, lat, fwd, medial)
		return
	var palm: int = prev
	var finger: int = HumanSkeleton.L_DIGITS if sg > 0.0 else HumanSkeleton.R_DIGITS
	var tn: int = 7
	var t0: Vector3 = W + d * (0.03 * hs) + fwd * (0.026 * hs)
	var td: Vector3 = (d * 0.78 + fwd * 0.36 + medial * 0.33).normalized()
	var tfr: Array[Vector3] = _frame(td)
	prev = -1
	# Round the pad within the original 76 mm thumb reach.
	const THUMB_STATIONS := [0.0, 0.35, 0.75, 1.0, 1.085]
	const THUMB_RADII := [0.0145, 0.0124, 0.0100, 0.0085, 0.0056]
	var tl: float = 0.068 * hs
	# Thenar pad in millimetres (inward, forward, down). Fan out from
	# the palm before narrowing into the existing strap-contact rings.
	const PAD := [Vector3(22, 32, 43), Vector3(17, 43, 42), Vector3(10, 48, 50),
			Vector3(8, 47, 62), Vector3(13, 39, 68), Vector3(20, 32, 62), Vector3(23, 26, 54)]
	for ri: int in range(1, 5):
		var u: float = float(ri) / 4.0
		var station: float = THUMB_STATIONS[ri]
		var c: Vector3 = t0 + td * (station * tl) + (medial - fwd) * (smoothstep(0.55, 1.0, station) * hs * 0.006)
		var r: float = float(THUMB_RADII[ri]) * hs
		var start: int = _v.size()
		var thumb: float = smoothstep(0.0, 0.45, u)
		_wreset()
		_wadd(b0 + 3, 1.0 - thumb)
		_wadd(finger + 4, thumb)
		for i: int in tn:
			var sample: int = i if sg > 0.0 else posmod(3 - i, tn)
			var th: float = TAU * float(sample) / float(tn)
			var pos: Vector3 = c + tfr[0] * (cos(th) * r) + tfr[1] * (sin(th) * r)
			if ri == 1:
				var q: Vector3 = PAD[i]
				pos = W + (medial * q.x + fwd * q.y + d * q.z) * (0.001 * hs)
			_vert(pos, Vector2(u, 0.0), PART_HAND, 0.5, 0.0)
		if prev >= 0:
			_strip(prev, start, tn, prev_c, c)
		else:
			_thumb_web(root, start, sg)
		prev = start
		prev_c = c
	var cap_height: float = 0.076 * hs - THUMB_STATIONS.back() * tl
	var ttip: int = _vert(prev_c + td * cap_height, Vector2(1.0, 0.0), PART_HAND, 1.0, 0.0)
	_cap(prev, tn, ttip, td)
	_wreset()
	_wadd(b0 + 3, 1.0)
	var roots: int = _knuckles(palm, W, d, lat, fwd, hs)
	_fingers(W, d, fwd, medial, finger, roots)


# Reuse the crowd hand's 86 triangles. The palm opens into four shared
# webs and the thumb grows out of its forward edge. All five digits
# follow the original forearm segment. Dimensions use a 190 mm hand.
func _crowd_digits(palm: int, wrist: Vector3, down: Vector3, lat: Vector3, fwd: Vector3, medial: Vector3) -> void:
	var mm := p.hand_len / 190.0
	var roots := _v.size()
	const DEPTH := [94, 102, 105, 104, 94]
	const HALF := [5, 8, 9, 9, 6]
	for i: int in 10:
		var k := i if i < 5 else 9 - i
		var offset: Vector3 = down * DEPTH[k] + lat * (HALF[k] if i < 5 else -HALF[k]) + fwd * (4 + 19 * (k - 2))
		var shade := 0.90 if k > 0 and k < 4 else 1.0
		_vert(wrist + offset * mm, Vector2(0.5, 0.0), PART_HAND, 0.5, 0.0, shade)
	# Advance two knuckles per palm edge. Leave the quad above the
	# index finger for the thumb. The rim has explicit winding.
	for i: int in 5:
		var a := palm + i
		var b := palm + (i + 1) % 5
		var c := roots + 2 * i
		_tri(a, c, roots + (2 * i + 9) % 10, Vector3.ZERO)
		if i != 2:
			_tri(a, b, c + 1, Vector3.ZERO)
			_tri(a, c + 1, c, Vector3.ZERO)
	# Little finger to index. The outer pair curl into the palm,
	# bringing the ring and middle pads closer than their knuckles.
	const REACH := [151, 168, 176, 166]
	const CURL := [37, 33, 27, 21]
	const SPAN := [-22, -4, 12, 31]
	const PAD := [5.8, 6.8, 6.9, 6.5]
	for i: int in 4:
		var rim: Array[int] = [roots + i + 1, roots + 8 - i, roots + 9 - i, roots + i]
		var end: Vector3 = down * REACH[i] + medial * CURL[i] + fwd * SPAN[i]
		var ray := (down + medial * (1.12 - 0.21 * i)).normalized()
		_crowd_digit(rim, wrist + end * mm, ray, ray.cross(fwd).normalized(), mm * PAD[i])
	var edge: Array[int] = [palm + 2, palm + 3, roots + 5, roots + 4]
	var thumb := (down * 0.64 + fwd * 0.34 + medial * 0.69).normalized()
	var tip := wrist + (down * 95.0 + fwd * 55.0 + medial * 33.0) * mm
	# Lead each long triangle to the nearest side of the thumb pad.
	# Rotating the square 45 degrees keeps the diagonal clear of the web.
	var axis := down.cross(thumb)
	_crowd_digit(edge, tip, thumb, (axis + thumb.cross(axis)).normalized(), 7.0 * mm)


func _crowd_digit(rim: Array[int], tip: Vector3, ray: Vector3, axis: Vector3, radius: float) -> void:
	var pad := tip - ray * (1.5 * radius)
	var along := ray.cross(axis)
	var start := _v.size()
	for i: int in 4:
		var offset := (axis if i == 0 or i == 3 else -axis) + (-along if i < 2 else along)
		_vert(pad + offset * radius, Vector2(0.9, 0.0), PART_HAND, 0.9, 0.0)
	var end := _vert(tip, Vector2.RIGHT, PART_HAND, 1.0, 0.0)
	for i: int in 4:
		var k := (i + 1) % 4
		_tri(rim[i], rim[k], start + k, Vector3.ZERO)
		_tri(rim[i], start + k, start + i, Vector3.ZERO)
		_tri(start + i, start + k, end, Vector3.ZERO)


## Join the 12-point palm to two rows of nine points, from little finger
## to index and back. Adjacent fingers share both vertices of each web.
func _knuckles(palm: int, wrist: Vector3, down: Vector3, lat: Vector3, fwd: Vector3, hs: float) -> int:
	const DEPTH_MM := [94, 97, 102, 100, 105, 100, 104, 98, 94]
	const HALF_MM := [5, 10, 8, 11, 9, 12, 9, 11, 6]
	# Which knuckle vertex faces each of the six palm edges per side.
	const MATCH := [0, 1, 3, 5, 7, 8]
	var roots: int = _v.size()
	for face: int in 2:
		var normal: Vector3 = lat if face == 0 else -lat
		var row: int = roots + face * 9
		for i: int in 9:
			var k: int = i if face == 0 else 8 - i
			var offset: Vector3 = down * DEPTH_MM[k] + normal * HALF_MM[k] + fwd * (4.0 + (k - 4) * 9.5)
			var pos: Vector3 = wrist + offset * (hs * 0.001)
			_vert(pos, Vector2(0.5, 0.0), PART_HAND, 0.5, 0.0, 0.92 if k in [2, 4, 6] else 1.0)
		var cursor: int = 0
		for edge: int in 6:
			var a: int = palm + face * 6 + edge
			while cursor < MATCH[edge]:
				_tri(a, row + cursor, row + cursor + 1, normal)
				cursor += 1
			_tri(a, palm + (a + 1 - palm) % 12, row + cursor, normal)
	_tri(palm, roots + 17, roots, -fwd)
	_tri(palm + 6, roots + 8, roots + 9, fwd)
	return roots


## The palm owns the base ring. Each digit has its own two hinges.
func _fingers(wrist: Vector3, down: Vector3, fwd: Vector3, inward: Vector3, finger: int, roots: int) -> void:
	const SIDES := 6
	const LENGTHS := [0.078, 0.087, 0.082, 0.064]
	const RADIUS := [0.0105, 0.0106, 0.0098, 0.0083]
	const TAPER := [1.0, 0.91, 0.87, 0.56]
	const JOINTS := [0.35, 0.61, 0.89, 0.95]
	var hs: float = p.hand_len / 0.19
	var flex: float = 0.78 + float(posmod(p.seed, 11)) * 0.04
	for k: int in 4:
		var side: float = 1.5 - float(k)
		var base: Vector3 = wrist + hs * (down * (0.099 - 0.002 * absf(side)) + fwd * (0.004 + 0.019 * side))
		var length_m: float = LENGTHS[k] * hs
		var bend: float = (0.027 + float(k) * 0.004) * flex * hs
		var prev_c: Vector3 = base
		var tangent: Vector3 = down
		for ri: int in JOINTS.size():
			var t: float = JOINTS[ri]
			var c: Vector3 = base + down * length_m * t * (1.0 - 0.13 * t * t) + inward * bend * t * t + fwd * (side * hs * 0.003 * t)
			tangent = (down * (length_m * (1.0 - 0.39 * t * t)) + inward * (2.0 * bend * t)).normalized()
			# Advance only the last ring. Keep the contact point and hinges fixed.
			if ri == JOINTS.size() - 1:
				c += tangent * (0.003 * hs)
			var lateral: Vector3 = fwd.cross(tangent).normalized()
			var radius: float = RADIUS[k] * hs * float(TAPER[ri])
			_wreset()
			var joint: int = finger + HumanSkeleton.FINGER_OFFSETS[k]
			_wadd(joint if ri == 0 else joint + 1, 1.0)
			var start: int = _v.size()
			for i: int in SIDES:
				var th: float = TAU * float(i) / float(SIDES)
				var pos: Vector3 = c + radius * (lateral * cos(th) + fwd * sin(th))
				_vert(pos, Vector2(t, float(k)), PART_HAND, 0.5 + t * 0.5, th / TAU, 0.93 + t * 0.07)
			if ri > 0:
				_strip(start - SIDES, start, SIDES, prev_c, c)
			else:
				# Start at -lat, wind toward +fwd in the same order as the shaft.
				var back: int = roots + 10 + 2 * k
				var front: int = roots + 7 - 2 * k
				var rim := [back, back - 1, front + 1, front, front - 1, back + 1]
				for i: int in SIDES:
					var next: int = (i + 1) % SIDES
					var out: Vector3 = (_v[start + i] + _v[start + next]) * 0.5 - c
					_tri(rim[i], rim[next], start + next, out)
					_tri(rim[i], start + next, start + i, out)
			prev_c = c
		var tip: int = _vert(prev_c + tangent * 0.002 * hs, Vector2(1.0, float(k)), PART_HAND, 1.0, 0.0)
		_cap(tip - SIDES, SIDES, tip, tangent)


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
	# Signed fold height in mm along each near leg, from hip to shoe.
	# Leave the hanging cloth between compression zones smooth.
	const FOLDS := [0, 0, 0, 0, 5, -5, 6, -3, 0, 0, 0, 1, 4, -4,
			2, 5, -4, 2, 0, 0, 0, 0, 3, -4, 6, -1, 0]
	var rings: int = FOLDS.size() if not crowd else 10
	var long_cut := not crowd and p.hem == 1.0
	var fullness: float = smoothstep(0.044, 0.072, p.cuff)
	var bias: float = sin(float(p.seed % 31) + sg * 1.2)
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
		var cloth: float = 1.0 if crowd else 1.0 - smoothstep(p.hem - 0.012, p.hem + 0.018, t / total)
		# Keep fabric across the foot-weighted edge past the ankle joint.
		if long_cut:
			cloth = 1.0
			along = minf(along, 0.999)
		var opening: float = 0.058 if crowd else p.cuff
		var taper: float = lerpf(0.067 * g, opening * s, smoothstep(0.45, 0.96, along))
		r = lerpf(r, maxf(taper, r + 0.01 * s), cloth)
		back *= 1.0 - cloth * 0.65
		var fold: float = 0.0 if crowd else FOLDS[ri] * cloth * (0.8 + 0.4 * fullness)
		var slope: float = 0.0
		if fold != 0.0:
			if ri <= 7:
				slope = 0.034 + 0.006 * bias
			elif ri <= 17:
				slope = -0.025 + 0.008 * bias
			else:
				slope = 0.018 * bias
		# The tops of the legs must sit inside the pelvis, including
		# when the hips rotate forward. Open out below the shirt.
		var inset: float = 1.0 - smoothstep(-0.01, 0.103, (p.shirt_y - c.y) / s)
		r *= 1.0 - 0.33 * inset
		# The crease runs over the kneecap while the side seam draws
		# inward. Fabric over the calf hangs behind the line of the shin.
		var side_take := 0.0
		if long_cut and along > 0.20 and along < 0.95:
			var knee := _g((t - l1) / s, 0.108)
			var calf := _g((t - l1) / s - 0.137, 0.082)
			side_take = (0.009 - 0.004 * fullness) * knee * g
			back += 0.006 * calf
			c.z += s * (0.006 * knee - 0.004 * calf)
		var wk: float = smoothstep(l1 - 0.045 * s, l1 + 0.04 * s, t)
		var wa: float = smoothstep(total - 0.025 * s, total + 0.01 * s, t)
		var wh: float = (1.0 - smoothstep(-0.06 * s, 0.03 * s, t)) * 0.35
		_wreset()
		_wadd(l0, (1.0 - wk) * (1.0 - wh))
		_wadd(l0 + 1, wk * (1.0 - wa))
		_wadd(l0 + 2, wa)
		_wadd(HumanSkeleton.HIPS, wh)
		for i: int in n:
			var th: float = -PI * 0.5 + TAU * float(i) / float(n)
			var cs: float = cos(th)
			var sn: float = sin(th)
			var rr: float = r * (1.0 + (0.04 if sn > 0.0 else 0.0))
			var relief: float = 0.0
			var offset: float = 0.0
			if fold != 0.0:
				# Folds fan out from the inseam, gather behind the knee,
				# then break over the shoe. Vary the slope on each side.
				var inward: float = cs * sg
				var facing: float = sn if ri <= 7 or ri >= 22 else -sn
				var mask: float = 0.36 + 0.64 * maxf(facing, 0.0)
				if ri >= 11 and ri <= 17:
					# A diagonal gather crosses one side of the knee and
					# dissipates across the taut front of the leg.
					mask = 0.82 + 0.18 * facing + 0.30 * inward * bias
				if ri <= 7:
					mask = maxf(0.0, sn) * (1.0 + 0.3 * inward)
				relief = fold * mask
				offset = slope * inward * (0.7 + 0.3 * mask) * (0.5 if ri == 4 or ri == 7 else 1.0)
				rr += relief * 0.001 * s
			if long_cut and ri == rings - 1:
				# Let loose cloth hang behind the heel and ride up over the laces.
				offset = lerpf(-0.012, 0.009, fullness) - sn * (0.003 + 0.010 * fullness)
			var pos: Vector3 = c + fr[0] * (cs * (rr * 0.96 - side_take)) + fr[1] * (sn * rr - back * s * maxf(-sn, 0.0) * 1.6)
			pos += d * (offset * s)
			if not crowd and t < 0.16 * s:
				_hips.append(_v.size())
			var around: float = fposmod(th / TAU, 1.0)
			var uv := Vector2(around, along)
			if relief != 0.0 and along < p.hem:
				uv = Vector2(2.0 * sg, relief * 0.001 * s)
			_vert(pos, uv, PART_LEG, along, around, 1.0 + minf(relief, 0.0) * 0.088)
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
	var underside := prev_c + Vector3.UP * (0.016 * s if long_cut else -0.005)
	var cap1: int = _vert(underside, Vector2(0, 1), PART_LEG, 0.999 if long_cut else 1.0, 0.0)
	_cap(prev, n, cap1, Vector3.DOWN)
	if long_cut:
		_hems.append(Vector2i(prev, cap1))


func _shoe(sg: float, n: int) -> void:
	var l0: int = HumanSkeleton.L_UPPER_LEG if sg > 0.0 else HumanSkeleton.R_UPPER_LEG
	var A: Vector3 = j[l0 + 2]
	var fs: float = p.foot_len / 0.26
	var yaw: float = sg * 0.07
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var lat := Vector3(cos(yaw), 0.0, -sin(yaw))
	var rings: int = 13 if detail == DETAIL_NEAR else 6
	var leather: bool = not crowd and p.shoe_color.b < 0.6 * p.shoe_color.r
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
		var hw: float = (_cr(widths, u) + 0.005) * fs
		var h: float = (_cr(heights, u) + 0.012) * fs * lerpf(1.0, 0.92, clampf((p.age - 60.0) / 30.0, 0.0, 1.0))
		# Round the toe box and heel without moving the contact plane.
		var toe_blend: float = smoothstep(0.79, 1.0, u)
		hw *= 1.0 - 0.42 * toe_blend - 0.24 * (1.0 - smoothstep(0.0, 0.14, u))
		if leather:
			hw *= 1.0 - 0.11 * smoothstep(0.62, 0.94, u)
			h *= 1.0 - 0.14 * smoothstep(0.38, 0.75, u)
		var toe_spring: float = 0.012 * fs * smoothstep(0.82, 1.0, u)
		var medial_shift: float = -sg * 0.006 * fs * smoothstep(0.4, 0.9, u)
		var c: Vector3 = Vector3(A.x, 0.0, A.z) + fwd * along + lat * medial_shift + Vector3(0.0, toe_spring, 0.0)
		var start: int = _v.size()
		_wreset()
		var wt: float = smoothstep(ball_u - 0.06, ball_u + 0.08, u)
		_wadd(l0 + 2, 1.0 - wt)
		_wadd(l0 + 3, wt)
		for i: int in n:
			var th: float = -PI * 0.5 + TAU * float(i) / float(n)
			var cs: float = cos(th)
			var sn: float = sin(th)
			var e: float = 3.2 if sn < 0.0 else 2.2
			var y: float = h * 0.5 + _se(sn, e) * h * 0.5
			var pos: Vector3 = c + lat * (_se(cs, e) * hw) + Vector3(0.0, y, 0.0)
			_vert(pos, Vector2(u, y / fs), PART_SHOE, u, th / TAU)
		if prev >= 0:
			_strip(prev, start, n, prev_c, c + Vector3(0, h * 0.5, 0))
		else:
			first_start = start
			first_c = c + Vector3(0, h * 0.5, 0)
		prev = start
		prev_c = c + Vector3(0, h * 0.5, 0)
	_wreset()
	_wadd(l0 + 2, 1.0)
	var heel: int = _vert(first_c - fwd * (0.004 * fs), Vector2(0, 0.037), PART_SHOE, 0.0, 0.0)
	_cap(first_start, n, heel, -fwd)
	_wreset()
	_wadd(l0 + 3, 1.0)
	var toe: int = _vert(prev_c + fwd * (0.004 * fs), Vector2(1, 0.018 * (0.86 if leather else 1.0)), PART_SHOE, 1.0, 0.0)
	_cap(prev, n, toe, fwd)


# --- hair, beard, glasses ----------------------------------------------------------------------

## Offsets a head-surface point outward from the head centre (shells).
func _shell(on_head: Vector3, amount: float) -> Vector3:
	var s: float = p.height / 1.75
	var hc := Vector3(0.0, p.chin_y + 0.5 * p.head_h, -0.012 * s)
	var d: Vector3 = on_head - hc
	var l: float = d.length()
	return on_head + (d / l) * amount if l > 1e-5 else on_head


## Height of the roots, with a tapered nape, ear clearance, sideburns
## and a part-dependent fringe. All values are fractions of head height.
func _hairline(style: int, cx: float, sz: float, parting: float) -> float:
	var loose: bool = style in [BodyParams.HAIR_LONG, BodyParams.HAIR_MEDIUM, BodyParams.HAIR_CURLY]
	var front: float = 0.738 if loose else 0.77
	var temple: float = _g(sz - 0.55, 0.22)
	var side: float = 0.46 if loose else 0.54
	var line: float = lerpf(0.21, side, smoothstep(-0.94, -0.17, sz))
	line += (0.06 if loose else 0.038) * _g(sz + 0.11, 0.15) - 0.098 * _g(sz - 0.16, 0.11)
	line = lerpf(line, front, smoothstep(0.17, 0.76, sz))
	line += (0.025 if loose else 0.048) * temple
	if sz > 0.36:
		var fringe: float = 0.101 if loose else 0.032
		var offset: float = 0.35 * signf(parting)
		var notch: float = 0.031
		if style == BodyParams.HAIR_LONG:
			# Sweep away from the part toward the temple, exposing more
			# forehead on brushed-back styles without lifting the sideburns.
			var sweep: float = 0.5 + 0.5 * cos(float(posmod(p.seed, 997)) * 2.4)
			fringe *= 1.0 - sweep
			offset += 0.27 * sweep * signf(parting)
			notch *= 1.0 - 0.65 * sweep
			line += 0.046 * sweep * smoothstep(0.53, 1.0, sz)
		elif not crowd and style == BodyParams.HAIR_PONYTAIL:
			# Tension lifts the roots beside the part. The heavier side
			# sweeps down to the temple before meeting the sideburn.
			var across := -cx * signf(parting)
			fringe *= 0.20
			notch *= 0.38
			line += (0.058 - 0.138 * smoothstep(0.16, 0.78, across)) * smoothstep(0.38, 0.68, sz)
		elif not crowd and style == BodyParams.HAIR_SHORT:
			# Vary the outline from a blunt crop to a peak. A lifted
			# centre softens the transition toward receding temples.
			var peak := smoothstep(-0.55, 0.72, cos(float(posmod(p.seed, 997)) * 2.4))
			fringe *= 0.25 + 0.9 * peak
			notch *= 0.22 + 0.78 * peak
			line += (0.039 - 0.060 * peak) * _g(cx, 0.51)
			line -= 0.042 * (1.0 - peak) * _g(cx + signf(parting) * 0.57, 0.28)
		line -= fringe * _g(cx + offset, 0.44) * smoothstep(0.36, 0.82, sz)
		if not crowd and style == BodyParams.HAIR_SHORT:
			# The scalp narrows at receding temples. Spread the rise
			# toward the forelock and let the part merge into its slope.
			var mature := smoothstep(23.0, 62.0, p.age)
			var recession := 0.021 + 0.067 * mature
			var temple_width := 0.22 + 0.20 * mature if absf(cx) < 0.58 else 0.22
			line += recession * _g(absf(cx) - 0.58, temple_width) * smoothstep(0.36, 0.73, sz)
			notch *= 1.0 - 0.72 * mature
		line += notch * _g(cx - parting, 0.14)
		line += 0.046 * smoothstep(35.0, 75.0, p.age)
	return line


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


# Use scalp coordinates across the crown so the sweep stays continuous
# where all the angular columns meet. Heights are in metres at adult scale.
static func _short_crown(x: float, z: float, phase: float, side: float, sweep_phase: float) -> float:
	var across := side * x + 0.38 * z
	# Spread the lift across the heavier side. A narrow central roll
	# beneath the swept locks gives a pointed profile in front view.
	var sweep := 0.003 * sin(42.0 * across + sweep_phase)
	var tufts := 0.0013 * sin(183.0 * across + phase) * cos(92.0 * z - phase)
	var lift := 0.0045 * (1.0 - smoothstep(0.0, 0.063, absf(across + 0.017)))
	# The swept locks already lift the forelock. Round the short crown
	# just ahead of the apex, then ease down toward the brow and nape.
	var arc := 1.0 - smoothstep(0.0, 0.071, absf(z - 0.008))
	return 0.002 + lift + sweep + tufts + 0.006 * arc - 0.003 * smoothstep(0.026, 0.060, z)


# The outer locks block skylight above the brow. Follow their actual
# root heights, including the part and the irregular spacing at the ears.
# Reuse the skin occlusion channel even when screen-space AO is off.
func _shade_hairline(angles: PackedFloat32Array, roots: PackedFloat32Array, rear_shade: float) -> void:
	var right := 1
	for col: int in _jaw_columns:
		var angle := _theta(col, _jaw_columns)
		if angle < 0.0 or angle > PI:
			if rear_shade > 0.0:
				_shade_short_nape(col, angle, roots, rear_shade)
			continue
		while angles[right] < angle:
			right += 1
		var t := inverse_lerp(angles[right - 1], angles[right], angle)
		var root_y := lerpf(roots[right - 1], roots[right], t)
		var strength := 0.57 * smoothstep(0.14, 0.48, sin(angle))
		# The penumbra spreads across 20 mm of forehead on an adult.
		for row: int in range(HEAD_LEVELS.bsearch(root_y - 0.09), HEAD_LEVELS.size()):
			var index := _jaw_start + _jaw_columns * row + col
			_c0[index * 4 + 3] *= 1.0 - strength * smoothstep(-0.09, 0.008, HEAD_LEVELS[row] - root_y)


# The short locks stand clear of the neck. Fade their shade over the
# first 20 mm of exposed skin at adult scale. Keep the ear and collar clear.
func _shade_short_nape(col: int, angle: float, roots: PackedFloat32Array, rear_shade: float) -> void:
	var cover := rear_shade * smoothstep(0.62, 0.90, -sin(angle))
	if cover <= 0.0:
		return
	# Only the front columns have irregular spacing. Wrap the negative
	# head angles into the corresponding arc of the hair shell.
	var u := (angle + TAU if angle < 0.0 else angle) * roots.size() / TAU
	var left := int(u)
	var root_y := lerpf(roots[left], roots[left + 1], u - left)
	for row: int in range(HEAD_LEVELS.bsearch(root_y - 0.087), HEAD_LEVELS.bsearch(root_y + 0.060)):
		var h := HEAD_LEVELS[row] - root_y
		var shade := smoothstep(-0.087, -0.018, h) * smoothstep(0.048, 0.0, h)
		var index := _jaw_start + row * _jaw_columns + col
		_c0[index * 4 + 3] *= 1.0 - cover * shade


# Bake the curl shape once per shared cap. Leave its base positions and
# normals intact for ordinary short, long and tied cuts. The locks turn
# with the skull, so use head space across the wrap and through the apex.
func _crowd_curls(start: int, columns: int, centre: Vector3) -> void:
	const A := Vector3(48.0, 26.0, 19.0)
	const B := Vector3(-26.0, 27.0, 41.0)
	var scale := p.head_h / 0.23
	for i: int in range(start, _v.size()):
		var k := i * 4
		var level := _c0[k + 1]
		var point := (_v[i] - centre) / scale
		var radial := point.normalized()
		var a := point.dot(A)
		var b := point.dot(B)
		var wave := sin(b)
		# Keep the first two rings attached above the ears. Let
		# the fringe drop only where the forehead supports it.
		if i < start + 2 * columns:
			var fall := smoothstep(0.40, 0.79, radial.z) * scale
			# Round a short curl forward of each pinned ear. The tied
			# style draws these same roots back towards the temples.
			var col := (i - start) % columns
			if col == 1 or col == columns / 2 - 1:
				fall += (0.22 + 0.045 * radial.x) * scale
			_c1[k + 1] = -(0.011 + 0.005 * wave) * fall
			# Follow the forehead at the root and lift out into the curl.
			var reach := 0.001 if i < start + columns else 0.008
			reach = lerpf(0.016, reach, smoothstep(0.42, 0.63, radial.z))
			_c1[k + 2] = reach * fall
			# Root UVs are free of curl tilt. Follow the forehead in YZ
			# so the heavy side can fall without opening a gap. Reserve
			# space below the next ring for the extra lift of tied hair.
			_uv[i] = Vector2.ZERO
			if col >= 1 and col <= 6:
				# Vary the angle into the sideburn while leaving its tip
				# pinned to the ear. The temple is steeper than the brow.
				var temple := col == 1 or col == 6
				var lift_mm := 7.0 if col == 3 or col == 4 else 3.5
				if temple:
					lift_mm = 4.0
				var rise := lift_mm * 0.001 * scale
				if i >= start + columns:
					var room := _v[i + columns].y - _v[i].y + 0.5 * _c1[k + 1]
					rise = minf(rise, maxf(0.0, room - 0.001 * scale))
				_uv[i] = signf(point.x) * rise * Vector2(1.0, -0.06 if temple else -0.52)
			continue
		var volume := smoothstep(0.45, 0.80, level)
		var lift := volume * (0.013 + 0.004 * sin(a) + 0.003 * wave)
		# Fill out the temples, then settle into the existing crown.
		var taper := 1.0 - smoothstep(0.77, 0.98, level)
		var fringe := smoothstep(0.25, 0.68, radial.z) * (1.0 - smoothstep(0.81, 0.94, level))
		_c1[k] = radial.x * (lift + 0.008 * volume * taper) * scale
		_c1[k + 1] = (radial.y * lift * taper - fringe * (0.009 + 0.003 * wave)) * scale
		_c1[k + 2] = (radial.z * lift + 0.010 * fringe) * scale
		# Retain the slopes of the locks without another vertex stream.
		var gradient := A * (0.004 * cos(a)) + B * (0.003 * cos(b))
		var tilt := radial * radial.dot(gradient) - gradient
		_uv[i] = Vector2(tilt.x, tilt.z) * volume


## Start each near column at its roots. This follows the visible hairline
## with fewer rings and avoids shading a discarded shell over the face.
func _hair_shell(rings: int, style: int, part: float) -> void:
	# On a receding cut the lower rows meet the neck just behind
	# each ear. Taper the colour and the surface normal together.
	const NAPE_START := -0.30
	const NAPE_FULL := -0.88
	var n: int = 44 if not crowd else 14
	var bald: bool = style == BodyParams.HAIR_BALD
	var dark_cut := bald and not crowd and p.hair_color.r < 0.25
	var curly: bool = style == BodyParams.HAIR_CURLY
	if bald:
		rings = 8
	var head_h := p.head_h
	var hs: float = head_h / 0.23
	var phase: float = TAU * float(posmod(p.seed * 43, 127)) / 127.0
	var phase_sin := sin(phase)
	var phase_cos := cos(phase)
	var parting: float = (0.13 + 0.34 * absf(phase_cos)) * (1.0 if p.seed & 1 else -1.0)
	var side := signf(parting)
	var part_depth := 0.18 + 0.065 * cos(phase * 2.0)
	if style == BodyParams.HAIR_PONYTAIL:
		part_depth *= 0.3
	# The heavy side of the part carries more volume over the forehead.
	var sweep_height := (0.005 + 0.012 * (0.5 + 0.5 * cos(phase * 3.0))) * hs
	var brushed := 0.0
	var shelter := 0.0
	var feather := 0.0
	if style == BodyParams.HAIR_SHORT:
		sweep_height *= 0.67
		# Dark dyes already approach black in shade. Use the palette
		# colour before the shader converts it to linear light.
		if not crowd:
			shelter = 0.24 * smoothstep(0.16, 0.40, p.hair_color.get_luminance())
			# Some cuts retain a square, freshly trimmed neckline.
			feather = smoothstep(4.0, 16.0, float(posmod(p.seed, 23)))
	elif style == BodyParams.HAIR_LONG:
		# Weight of longer hair pulls the crest back toward the scalp.
		sweep_height *= 0.57
		brushed = smoothstep(0.36, 0.86, 0.5 + 0.5 * cos(float(posmod(p.seed, 997)) * 2.4))
	elif style == BodyParams.HAIR_PONYTAIL:
		sweep_height *= 0.35
		brushed = 0.75
	var thick: float = _hair_thickness(style) * (1.0 + 0.28 * phase_sin)
	var head_c := Vector3(0.0, p.chin_y + 0.5 * head_h, -0.012 * p.height / 1.75)
	# Match _shell's arithmetic order for the offset direction.
	var shell_c := Vector3(0.0, head_c.y, -0.012 * (p.height / 1.75))
	var short_hair := style == BodyParams.HAIR_SHORT
	var short_cut := not crowd and short_hair
	var crowd_cap := crowd and short_hair
	# The shared cap also sits under tied and long hair. Keep a shallower
	# sweep than the close cut, continuous through the single apex.
	var crown_scale := 0.65 * hs if crowd_cap else hs
	var thin := smoothstep(30.0, 65.0, p.age) if short_cut else 0.0
	var silver := thin * smoothstep(0.355, 0.43, p.hair_color.b)
	var temple_tint := maxf(silver, 0.45 * thin * smoothstep(0.40, 0.22, p.hair_color.r))
	var trim := smoothstep(0.0, 1.0, phase_cos) if short_cut else 0.0
	var swept_cut := not crowd and not bald and not curly
	var roots := PackedFloat32Array()
	var scalp_start := _v.size()
	var prev: int = -1
	_wreset()
	_wadd(HumanSkeleton.HEAD, 1.0)
	# Put two columns across the short sideburn instead of sampling its
	# entire tip with one vertex. Ease back to regular spacing above it.
	const TEMPLE := [0.0, 0.116, 0.211, 0.342, 0.512, 0.692]
	var angles := PackedFloat32Array()
	# The shell uses the stored angles, but keeps their trig in full precision.
	var cosines := PackedFloat64Array()
	var sines := PackedFloat64Array()
	var sweep_weights := PackedFloat64Array()
	var bows := PackedFloat64Array()
	# Shape just the lower end of each temple. Keep the existing
	# column pitch, crown positions and swept lock attachments.
	var taper := PackedVector3Array()
	var cropped := style == BodyParams.HAIR_SHORT or style == BodyParams.HAIR_PONYTAIL
	var recession := smoothstep(25.0, 75.0, p.age) if bald else 0.0
	# A short arc reaches the sideburn before it recedes with age.
	var temple_arc := smoothstep(62.0, 33.0, p.age) if bald and not crowd else 0.0
	var sideburn := 0.098 * temple_arc
	var temple_reach := 0.135 * temple_arc
	for i: int in n:
		var th: float = TAU * float(i) / float(n)
		if short_cut and i <= 22:
			var column := mini(i, 22 - i)
			if column < TEMPLE.size():
				th = TEMPLE[column] if i < 11 else PI - TEMPLE[column]
		angles.append(th)
		cosines.append(cos(angles[i]))
		sines.append(sin(angles[i]))
		# Use the same rounded angles as the upper rings, keeping
		# the unrounded angle below for the cut along the scalp.
		if swept_cut:
			# Reverse the lock ripple towards the back of a short cut.
			# The side stays straight where the two sweeps meet.
			var weight := smoothstep(0.05, 0.78, sines[i])
			if short_cut and sines[i] < -0.54:
				weight = -1.20 * smoothstep(0.54, 0.80, -sines[i])
			sweep_weights.append(weight)
			bows.append(sin(6.0 * angles[i] + phase))
		var line: float = _hairline(style, cos(th), sin(th), parting)
		var scatter: float = 0.009
		if style == BodyParams.HAIR_LONG:
			scatter = lerpf(0.019, 0.003, brushed)
		elif curly:
			# At 44 columns the two shortest waves have only three
			# samples per curl. Leave the broad sweep to the roots
			# and let the overlapping wisps break up its edge.
			scatter += (0.024 if crowd else 0.0075) * smoothstep(0.4, 0.86, sin(th))
		var root := line + scatter * sin(th * 13.0 + phase)
		var fringe_cut := 0.0
		if crowd_cap and sines[i] > 0.75:
			# Centre the four forehead columns between the two partings.
			# Use the wearer's part to set the direction of fall.
			var opposite := _hairline(style, cosines[i], sines[i], -parting)
			# Carry the heavy lock towards the temple to keep
			# the fringe from peaking just beside the part.
			var fall := 0.005 if i == 3 or i == 4 else 0.027
			root = 0.5 * (line + opposite) - fall + 0.007 * sin(5.0 * th - phase)
		if not crowd and not bald:
			# Two uneven breaks at the front leave room for overlapping
			# wisps. Do not move the sideburns at the ears.
			var fringe := smoothstep(0.43, 0.77, sin(th)) * (1.0 - brushed)
			var fine := 0.0025 if curly else 0.007
			root += fringe * (0.014 * sin(th * 7.0 + phase) + fine * sin(th * 17.0 - phase))
			if style == BodyParams.HAIR_SHORT:
				# Smooth the tight waves beside the part, leaving more
				# broken ends on the heavier side. Fade through the first
				# five rows so the crown and upper anchors stay in place.
				var across := cos(th) * side
				fringe_cut = (line - root) * fringe * (0.74 + 0.23 * across)
				# The heavier side hangs lower, less so as the fringe thins.
				var drop := across + 0.38 + 0.16 * phase_sin
				root -= fringe * _g(drop, 0.26) * (0.023 + 0.012 * phase_cos) * (1.0 - 0.48 * thin)
				# Lift the centre and soften the corner toward the part.
				# Leave the opposite temple free for the longer wisp.
				var retreat := thin * fringe
				root += retreat * (0.031 * _g(across - 0.095, 0.28) - 0.038 * _g(across - 0.51, 0.21))
				# The heavier side trails over the receding corner. Let the
				# lowest rows follow that arc into the temple, keeping the
				# centre of the fringe and the crown anchors in place.
				if retreat > 0.0 and across < -0.54:
					var trail := smoothstep(0.54, 0.69, -across)
					fringe_cut -= 0.022 * retreat * trail * _g(across + 0.67, 0.16)
				# Leave room for the taper even on a high forehead.
				fringe_cut = minf(fringe_cut, 0.12 * (0.994 - (root - 0.024)))
			elif style == BodyParams.HAIR_LONG and sin(th) > 0.8:
				root = maxf(root, 0.623)
		if bald:
			# Follow the helix down behind the ear. The upper edge recedes
			# at the temples but climbs over the back of the skull.
			var depth := sin(th)
			var rear := smoothstep(0.22, 0.94, -depth)
			var wave := sin(phase + 5.0 * th)
			if crowd:
				root -= (0.053 + 0.012 * wave) * _g(depth + 0.50, 0.18)
			else:
				# Dip just behind the ear, then flatten toward the nape.
				# A straight diagonal here leaves a triangular patch of grey.
				root -= (0.142 + 0.017 * wave) * _g(depth + 0.43, 0.185)
			root -= 0.094 * smoothstep(0.26, 0.78, -depth)
			# Vary the lower edge across the back without disturbing
			# the shorter arc around either ear.
			if not crowd and depth < -0.66:
				root += (0.027 * wave + 0.013 * sin(2.0 * phase + 13.0 * th)) * smoothstep(-0.66, -0.93, depth)
			var height := 0.658 + 0.161 * rear + 0.018 * wave
			height -= recession * (0.052 - 0.033 * rear)
			var temple := smoothstep(-0.84, 0.10, depth)
			if not crowd:
				# Let the thinning patches follow the direction of the cut.
				temple += 0.38 * temple * (1.0 - temple) * wave
			# Keep a narrow band of fine hair above the ear. Otherwise the
			# two fading edges meet in a point before they reach the temple.
			height += 0.090 * temple
			# This cut has no fringe. Store the upper boundary, skin
			# contribution and density in the same per-column buffer.
			var cover := 1.0 - (0.31 + 0.18 * recession) * temple
			if not crowd:
				# Thin unevenly behind the ear without exposing the dense
				# hair down the centre of the nape or moving the cutout.
				var flank := rear * (1.0 - smoothstep(0.86, 1.0, -depth))
				temple += flank * (0.12 + 0.12 * wave)
			taper.append(Vector3(height, temple, cover))
		roots.append(root)
		if not crowd and not bald:
			var depth := sin(th)
			var edge := 1.0 - smoothstep(0.30, 0.65, absf(depth - 0.04))
			var cut := Vector3.ZERO
			if edge > 0.0:
				var curl := sin(phase * 1.7 + 0.58 * signf(cos(th)))
				var wisp := sin(17.0 * th + phase * 2.5)
				# Vary the cut around the helix and let the paired
				# sideburn roots travel together in front of the ear.
				var tip := _g(depth - 0.16, 0.11)
				cut.x = edge * lerpf(0.027 * wisp, 0.029 * curl - 0.016, tip)
				if absf(depth) < 0.01:
					cut.x = maxf(cut.x, 0.0)
				# The longer ends of a feathered cut follow the back of the
				# ear before turning into the neckline. Leave the rim clear.
				if feather > 0.0 and depth < -0.22:
					cut.x -= feather * (0.085 + 0.014 * curl) * _g(depth + 0.436, 0.119)
				cut.y = edge * (0.175 + 0.018 * wisp) * (1.0 if cropped else 0.70)
				# Curve forward at the tip and back into the temple.
				if depth > 0.04:
					cut.z = signf(cos(th)) * edge * (0.058 * tip - 0.084 * _g(depth - 0.41, 0.15))
					# Tension from the tie straightens the tips. The full
					# curl folds the first two strips back over each other.
					if style == BodyParams.HAIR_PONYTAIL:
						cut.z *= 0.30
			if feather > 0.0 and depth < -0.62:
				# The neck can hide the first two rows of hair. Estimate
				# the rise to the visible edge from the skull slope here,
				# then let a shallow wave run across the lower locks.
				var back := smoothstep(0.62, 0.90, -depth) * feather
				var buried := _face_r(cosines[i], depth, root) - _head_r(cosines[i], depth, root, false)
				cut.x += back * (clampf(buried / p.head_d, 0.0, 0.075) + 0.014 * sin(th * 5.0 + phase))
				# Two shallow tips follow the sweep into the hairline.
				var across := cosines[i] - 0.144 * phase_sin
				cut.x += back * (0.003 - 0.013 * _g(across + 0.38, 0.13) - 0.011 * _g(across - 0.33, 0.145))
			cut.x += fringe_cut
			taper.append(cut)
	if not crowd and not bald:
		if short_cut:
			# Lift paired roots together so the rows above follow. Leave
			# at least 4% of head height below both edges of the cut.
			var trim_height := 0.034 * (1.0 + phase_cos)
			for ear: int in [0, n / 2]:
				var step := 1 if ear == 0 else -1
				var tip := ear + step
				var adjacent := tip + step
				var temple := adjacent + step
				var edge := minf(roots[ear] + taper[ear].x, roots[temple] + taper[temple].x)
				var high := maxf(roots[tip] + taper[tip].x, roots[adjacent] + taper[adjacent].x)
				var rise := minf(trim_height, edge - high - 0.042)
				roots[tip] += rise
				roots[adjacent] += rise
		elif style == BodyParams.HAIR_PONYTAIL:
			# Draw the heavier side down in one arc. Keep the sideburn and
			# forehead fixed and let the correction fade out over the rim.
			var ear := 0 if side < 0.0 else n / 2
			var step := -int(side)
			var low := ear + 2 * step
			var high := ear + 6 * step
			var start_y := roots[low] + taper[low].x
			var end_y := roots[high] + taper[high].x
			for k: int in range(1, 4):
				var col := low + k * step
				var t := 0.25 * k
				var level := lerpf(start_y, end_y, t + 0.23 * t * (1.0 - t))
				taper[col].x = lerpf(taper[col].x, level - roots[col], 0.84)
		elif curly:
			# The short curls in front of the ear finish in a broad arc.
			# Let the local curl decide how far its end hangs and turns.
			for ear: int in [0, n / 2]:
				var step := 1 if ear == 0 else -1
				var tip := ear + step
				var adjacent := tip + step
				var drop := 0.023 - 0.65 * taper[tip].x
				var level := minf(roots[ear] + taper[ear].x - drop, roots[tip] + 0.094)
				taper[tip].x = level - roots[tip]
				taper[adjacent].x = level + clampf(0.8 * drop, 0.014, 0.031) - roots[adjacent]
				taper[tip].z *= 12.0 * drop
				# Ease the next strip out of the turn so it cannot fold back.
				taper[adjacent + step].z *= 0.55
		var outline := angles.duplicate()
		var heights := roots.duplicate()
		for col: int in n:
			outline[col] += taper[col].z
			heights[col] += taper[col].x
		# Dark cuts already blend the skin through their roots. Keep that
		# transition and extend the stronger silver shelter onto the neck.
		_shade_hairline(outline, heights, feather * (0.06 + 0.29 * shelter))
	var sweep_phase := 0.6 * phase_sin
	var sweep_lift := Vector3(-0.35 * side, 1.0, 0.38)
	var mask_end := 0.023 if crowd else 0.035
	var sweep_angle := side * (0.32 + 0.10 * phase_sin)
	var base: float = -0.002 if crowd or bald else -0.00076
	for ri: int in rings:
		var u: float = float(ri) / float(rings - 1)
		var rise := 1.0 - pow(1.0 - u, 1.45)
		# Carry each lock across the forehead as it descends from the part.
		# Ease out near the crown where the columns converge.
		var sweep := smoothstep(0.08, 0.76, u)
		var bow := sweep * (1.0 - sweep)
		var rim := 1.0 - smoothstep(1.0, 5.0, ri) if not crowd and not bald else 0.0
		var turn := 1.0 - smoothstep(0.0, 2.0, ri)
		# Brushed roots form a denser, shorter taper. Use the same
		# attenuation across a row, then localize it in front of the ear.
		var sparse := 0.0
		if rim > 0.0 and style == BodyParams.HAIR_LONG:
			sparse = (0.88 - 0.13 * brushed) * (1.0 - smoothstep(1.1, 4.5 - 0.60 * brushed, ri))
		# Fade both edges of the cropped band over several samples.
		# A narrow cutout flashes at the lower hairline during a pan.
		var coverage := 0.0
		var scalp_mix := 0.0
		var side_fade := 0.0
		var clip := 0.0
		if bald:
			coverage = smoothstep(-0.025, 0.29, u) * smoothstep(1.0, 0.63, u)
			# Show scalp between the tips before the outer row cuts away.
			var tips := 0.55 * smoothstep(0.40, 0.94, u) if crowd else 0.76 * smoothstep(0.33, 0.73, u)
			scalp_mix = tips + 0.51 * smoothstep(0.36, 0.11, u)
			if not crowd:
				# Clipped sides lie close to the skull above the ear.
				# Keep the depth of the lower band during head turns.
				clip = 0.60 * smoothstep(0.30, 0.63, u)
				if dark_cut:
					side_fade = 0.39 + 0.61 * smoothstep(0.49, 0.91, u)
				else:
					side_fade = 0.38 * smoothstep(0.27, 0.49, u)
		var short_arc := 0.0
		var sweep_back := 0.0
		var upper_side := 0.0
		var upper_reach := 0.0
		if temple_arc > 0.0 and ri > 3:
			# Keep the dense row against the ear. On a younger receding
			# cut, spread the thinning rows higher over the skull.
			upper_side = (0.11 if ri == 4 else 0.15) * temple_arc * smoothstep(3.0, 6.0, ri)
			upper_reach = temple_reach * smoothstep(7.0, 5.0, ri)
		if dark_cut and temple_arc > 0.0:
			short_arc = temple_arc * smoothstep(1.0, 3.0, ri) * smoothstep(6.0, 4.5, ri)
			# Above the ear the tip curves back to meet the higher
			# band behind it. Avoid a bright break between the two.
			sweep_back = 0.23 * temple_arc * smoothstep(3.75, 5.0, ri)
		var cut_end := 0.24 - 0.10 * recession + 0.10 * u
		var start: int = _v.size()
		_reserve_head_ring(n)
		for i: int in n:
			var th: float = angles[i]
			var cx: float = cosines[i]
			var sz: float = sines[i]
			var root: float = minf(roots[i], 0.58) if bald else roots[i]
			var v := 0.0 if bald else lerpf(root - 0.024, 0.994, rise)
			var fade := 0.0
			if crowd_cap and ri < 4 and sz > -0.5 and sz < 0.01:
				# Bow the side roots towards the cheek. Carry the next
				# column along so the chord stays outside the temple.
				var bend := 1.0 - smoothstep(1.0, 4.0, ri)
				var tip := sz > -0.01
				# Follow the part a little further on the heavier side.
				var reach := 0.212 + 0.012 * cx * side if tip else 0.127
				th += signf(cx) * reach * bend
				cx = cos(th)
				sz = sin(th)
				var drop := (0.067 + 0.009 * cx * side if tip else 0.016) * bend
				root -= drop
				v -= drop
			if rim > 0.0:
				var cut := taper[i] * rim
				root += cut.x
				v += cut.x
				fade = cut.y
				if turn > 0.0 and cut.z != 0.0:
					th += cut.z * turn
					cx = cos(th)
					sz = sin(th)
			var mask := 0.0
			var lift := 0.0
			var nape := 0.0
			if not bald:
				if feather > 0.0 and sz < -0.62 and v < 0.42:
					nape = feather * smoothstep(0.62, 0.90, -sz)
					mask = smoothstep(root - 0.025 - 0.020 * nape, root + 0.035 + 0.029 * nape, v)
				else:
					mask = smoothstep(root - 0.025, root + mask_end, v)
				lift = smoothstep(root + 0.014, root + 0.135, v)
			# Keep adjacent locks continuous on both sides of the head.
			# Put the angular wrap at the back, away from the temple.
			var flow: float = th - TAU if crowd_cap and th > 1.5 * PI else th
			var hair_uv := v
			var density := 1.0
			if bald:
				var band := taper[i]
				v = lerpf(root, band.x, u)
				# On the 44-column shell, the rear centre is 33 and the
				# roots behind the ears are seven columns to either side.
				# Ease low corners toward this line without lifting short
				# cuts or flattening the natural wave across the nape.
				if not crowd and ri < 3 and i > 26 and i < 40:
					var span := absf(i - 33.0)
					var anchor := roots[26] if i < 33 else roots[40]
					var chord := lerpf(roots[33], anchor, span / 7.0)
					var dip := maxf(0.0, chord - root) * smoothstep(0.0, 5.0, span)
					v += dip * (0.66 if ri < 2 else 0.28)
				mask = coverage * band.z * smoothstep(cut_end, -0.04, sz - sideburn - upper_reach)
				# Comb smaller tufts back around the ear. Put the wrap on
				# the bare forehead so the fibres continue across the temple.
				var angle := th + 0.5 * PI if th < 0.5 * PI else th - 1.5 * PI
				var bend := 0.061 * sin(9.0 * th + 27.0 * v + phase + (0.0 if crowd else 1.8 * band.y))
				# Turn the short tufts as they sweep towards the nape.
				# A straight dark groove can span the whole thinning band.
				flow = 2.57 * (angle - 1.76 * cx * (v - 0.5) + bend)
				if upper_side > 0.0:
					# Keep the base against the helix. Stretch the tufts
					# with the cut and follow the skull at their new height.
					var rear := smoothstep(-0.15, -0.56, sz)
					v += upper_side * (rear if ri == 4 else 0.63 + 0.37 * rear)
				# Show more scalp through the last two visible rows.
				var thinning := 0.0
				if not crowd and ri < 3 and sz < NAPE_START:
					thinning = smoothstep(NAPE_START, NAPE_FULL, sz) * smoothstep(0.40, 0.13, u)
				var skin := 0.11 + 0.62 * band.y + scalp_mix + 0.28 * thinning
				if dark_cut and ri >= 3 and ri <= 6 and sz < -0.26:
					# Overlapping temple and tip fades exposed the same 84%
					# scalp throughout the upper half of dark cuts. Keep
					# fibres visible up to the last ring at the cutout.
					var flank := smoothstep(0.40, 0.62, sweep_back - sz) * smoothstep(0.99, 0.84, -sz)
					var limit := side_fade if ri == 6 else minf(skin, side_fade)
					hair_uv = -lerpf(minf(skin, 0.84), limit, flank)
				else:
					if not crowd and ri >= 3 and ri <= 5 and sz < -0.26:
						# Keep the centre of the nape and its lower band dark.
						var flank := smoothstep(0.26, 0.78, -sz) * smoothstep(0.95, 0.76, -sz)
						skin += side_fade * flank
					hair_uv = -minf(0.84 + 0.12 * thinning, skin)
				if short_arc > 0.0 and sz > -0.66 and sz < 0.27 + upper_reach:
					# Fade back into the nape before the side stubble ends.
					# Keep the wispy tip lighter than the hair behind the ear.
					var blend := smoothstep(-0.66, -0.30, sz) * smoothstep(0.27, 0.14, sz - upper_reach)
					var exposed := 0.68 + 0.09 * smoothstep(-0.23, -0.48, sz)
					exposed += (0.04 + 0.66 * upper_reach) * smoothstep(0.0, 0.14 + upper_reach, sz)
					hair_uv = lerpf(hair_uv, maxf(hair_uv, -exposed), blend * short_arc)
				lift = mask if crowd else mask * (1.0 - clip * smoothstep(-0.76, -0.48, sz))
			elif not crowd:
				# Leave the rear dense. A loose cut has only a few wisps
				# in front of the ear, with skin visible between them.
				if fade > 0.0 and i <= n / 2:
					var tip := 1.0 - smoothstep(0.09, 0.21, absf(sz - 0.16))
					hair_uv = -fade * tip * (0.95 if cropped else 3.0)
					# Show skin between the last fibres ahead of each ear.
					# Fade over the lower rings so the upper lock stays dense.
					if style == BodyParams.HAIR_PONYTAIL and (i == 1 or i == n / 2 - 1):
						hair_uv -= 0.68 * rim * rim * rim * rim
					# The close cut thins out into skin before the last fibre.
					if trim > 0.0 and ri < 3:
						hair_uv -= tip * trim * (0.57 - 0.16 * ri)
					density -= sparse * tip
				# Sweep across the part and settle into soft clumps toward the nape.
				flow += side * smoothstep(0.45, 1.0, v) * 0.44 + 0.032 * sin(v * 14.0 + phase + th * 3.0)
				# Bend the locks away from the part at the temples. Keep
				# the nape vertical and the front arcs continuous.
				if sz > 0.0:
					flow += sz * (parting - cx) * (sweep - 0.5) * 0.44
				var ripple: float = sin(flow * 9.0 + phase) * sin(5.0 * th - v * 7.0)
				if curly:
					# Each curl rolls out of a hollow and turns back toward
					# the scalp. Stagger neighbouring ridges and valleys.
					var bend := sin(6.0 * th - v * 32.0 + phase)
					var curl := sin(th * 10.0 + v * 25.0 + phase + bend)
					var crest := 0.38 * curl + 0.21 * bend + 0.11 * ripple
					flow += 0.15 * curl + 0.11 * bend
					# Short curls lie flatter beside the ear. Keep the fibre
					# direction, but soften the steep ridges above the sideburn.
					if v < 0.86 and sz > -0.14 and sz < 0.64:
						var temple := smoothstep(0.54, 0.16, absf(sz - 0.10)) * smoothstep(0.86, 0.50, v)
						temple *= smoothstep(-0.14, 0.26, sz)
						crest *= 1.0 - 0.86 * temple
						lift *= 1.0 - 0.52 * temple
					# Ease the raised curls down before they reach the height
					# of the crown. Keep the hollows between them distinct.
					var taper_start := 0.86 - 0.030 * side * cx if crest > 0.0 else 0.93
					lift *= 1.0 + crest * (1.0 - smoothstep(taper_start, 0.99, v))
					# The shorter curls behind the ears taper into the nape.
					if sz < 0.54 and v < 0.74:
						var tuck := lerpf(0.34, 0.56, smoothstep(0.0, -0.36, sz))
						lift *= 1.0 - tuck * smoothstep(0.54, 0.16, sz) * smoothstep(0.74, 0.48, v)
					if rim > 0.0 and sz > 0.56:
						# Reuse sparse scalp coverage to let skin show
						# through the roots without shifting the cutout.
						var front := smoothstep(0.56, 0.84, sz)
						hair_uv = -0.47 * rim * front * (0.86 + 0.14 * ripple)
				else:
					# Neighbouring locks take different arcs between the
					# part and temples. Keep the underlying waves broad.
					# Only the first two rings can turn off the column.
					var front := sweep_weights[i] if turn == 0.0 or sz <= 0.0 else smoothstep(0.05, 0.78, sz)
					if sz > 0.05:
						var wave := bows[i] if turn == 0.0 else sin(6.0 * th + phase)
						flow += front * sweep_angle * (sweep + bow * wave)
					var crest := 0.041 * ripple + 0.16 * cos(flow * 3.0 + phase) + 0.065 * sin(flow * 5.0 - phase)
					if sz > 0.05:
						# Roots show in brief gaps where the locks turn away
						# from each other. Close them again below the crown.
						var part_x := cx - parting + side * 0.83 * (v - 0.79)
						var split := front * _g(part_x + 0.044 * ripple, 0.094) * (1.0 - smoothstep(0.89, 0.976, v))
						mask *= 1.0 - split * part_depth * (1.0 + 0.19 * sin(v * 81.0 + phase))
						crest += 0.08 * front - 0.41 * split
						lift *= 1.0 - 0.34 * front * (1.0 - smoothstep(0.70, 0.92, v))
					if style == BodyParams.HAIR_LONG and rim > 0.0 and sz > 0.30:
						# Show the underlying skin through the fine roots between
						# thicker locks. Keep the part and temple tips attached.
						var gap := smoothstep(0.30, 0.66, sz) * rim * (0.43 - 0.21 * ripple)
						hair_uv = minf(hair_uv, -gap)
					elif style == BodyParams.HAIR_PONYTAIL and rim > 0.0 and sz > 0.12:
						# Fine roots in front of the ear thin out along the sweep.
						# Keep the pulled-back crown and the exposed part dense.
						var temple := smoothstep(0.12, 0.40, sz) * smoothstep(0.94, 0.62, sz)
						hair_uv = minf(hair_uv, -temple * rim * rim * (0.32 - 0.14 * ripple))
					if style == BodyParams.HAIR_SHORT:
						crest -= 0.45 * smoothstep(0.78, 0.47, v)
						# Let scalp show between the shortest tips. Follow the
						# lock ripple to break up the edge without another cutout.
						if thin > 0.0 and ri < 5 and sz > 0.75:
							var fade_out := smoothstep(0.75, 0.97, sz) * rim
							# Thin the centre over several rows. Keep denser
							# fibres along the part and over both temples.
							var gaps := 0.63 + 0.23 * ripple
							var centre := smoothstep(0.90, 1.0, sz)
							var sparse_tip := rim * (2.0 - rim) * (0.80 + 0.06 * ripple)
							hair_uv = -thin * lerpf(fade_out * gaps, sparse_tip, centre)
						# Bridge the gap between the sideburn and the forelock.
						# Dark roots leave smaller gaps than silver ones.
						if temple_tint > 0.0 and ri < 5 and sz > 0.18 and sz < 0.96:
							var temple := smoothstep(0.18, 0.42, sz) * (1.0 - smoothstep(0.76, 0.96, sz))
							hair_uv = minf(hair_uv, -temple_tint * temple * rim * (0.90 + 0.08 * ripple))
						# The skull and collar shelter the lower rear locks from
						# skylight. Store the excess over height only at the back,
						# away from the exposed tips and the angular UV seam.
						if sz < 0.0 and shelter > 0.0:
							var rear := shelter * smoothstep(0.0, 0.66, -sz)
							if v < 0.70:
								hair_uv += rear * smoothstep(0.70, 0.37, v)
							else:
								# Pale fibres merge into broader tones over the crown.
								# The deficit here leaves the scalp colour and AO intact.
								hair_uv -= rear * smoothstep(0.70, 0.79, v)
						# Dark roots reveal the skin between the shortest fibres.
						# Pale cuts already use this channel to shelter the nape.
						if nape > 0.0 and ri < 2:
							hair_uv = lerpf(hair_uv, -0.32, nape * (1.0 - shelter / 0.24))
						# Vary the sampled fibres independently of volume.
						# Short locks diverge around the larger wave.
						flow += phase + front * 0.072 * ripple
						# Silver locks gather and change direction just above the ear.
						if silver > 0.0 and absf(sz) < 0.55:
							var flank := silver * (1.0 - smoothstep(0.12, 0.55, absf(sz)))
							flow += flank * (1.0 - sweep) * (0.10 * ripple - 0.09 * cx)
					lift *= 1.0 + crest * (1.0 - smoothstep(0.91, 0.992, v))
			# At the nape the skull turns inward beneath the neck.
			var follow_neck := (bald and v < 0.42) or nape == 1.0
			var r: float = _face_r(cx, sz, v) if follow_neck else _head_r(cx, sz, v, false)
			if nape > 0.0 and not follow_neck:
				r = lerpf(r, _face_r(cx, sz, v), nape)
			var scalp: Vector3 = head_c + Vector3(cx * r, (v - 0.5) * head_h, sz * r)
			# Leave a little space for the sparse roots to be visible before
			# the opaque locks lift away from the forehead.
			var amount := thick * lift + lerpf(base, 0.0018, mask) * hs
			if crowd_cap and ri == 0:
				# Bury the temple edge so the first visible row touches the skin.
				amount -= 0.004 * hs * (1.0 - smoothstep(0.10, 0.70, absf(sz)))
				# Draw the transparent first ring inside the forehead.
				amount -= 0.009 * hs * smoothstep(0.49, 0.86, sz)
			if crowd_cap and ri == 1 and absf(sz) < 0.40:
				# The first dense locks pass underneath the rolled ear rim.
				amount = minf(amount, 0.006 * hs)
			if crowd_cap and sz > 0.40 and lift < 1.0:
				# The broad chords of the first visible ring can cut into
				# the forehead. Leave the transparent tips tucked into skin.
				amount += 0.0035 * hs * mask * (1.0 - lift) * smoothstep(0.40, 0.78, sz)
			var radial := scalp - shell_c
			var length := radial.length()
			var pos := scalp + (radial / length) * amount if length > 1e-5 else scalp
			if short_hair and v > 0.82:
				var offset := _short_crown(cx * r / hs, sz * r / hs, phase, side, sweep_phase)
				pos.y += offset * crown_scale * smoothstep(0.82, 0.95, v) * mask
			if swept_cut and sz > 0.0 and v > 0.70:
				var cross := cx * side + 0.48 - 2.7 * (v - 0.84)
				var crest := sweep_height * _g(cross, 0.64) * smoothstep(0.0, 0.7, sz) * 0.73
				crest *= smoothstep(0.7, 0.88, v) * (1.0 - smoothstep(0.936, 0.994, v)) * mask
				pos += sweep_lift * crest
			# Dark stubble rounds forward over two rows. Change coverage
			# after positioning the fibres so they still lie against the ear.
			if short_arc > 0.0 and ri >= 3 and sz > -0.66 and sz < 0.40:
				if ri == 3 and sz > 0.0:
					var tip := sz - sideburn - 0.5 * temple_reach
					mask = coverage * taper[i].z * smoothstep(cut_end, -0.04, tip)
				elif ri > 3:
					# Fill the upper side, tapering off before the nape and forehead.
					var fill := smoothstep(-0.66, -0.30, sz) * smoothstep(0.27, 0.14, sz)
					mask = lerpf(mask, coverage, 0.37 * short_arc * fill)
					# Let more scalp show through the forward tips without cutting off the tufts.
					hair_uv = lerpf(hair_uv, -0.91, 0.78 * short_arc * smoothstep(0.0, 0.28, sz))
			# Blend the lower roots toward skin. Keep dense fibres
			# above the material's discard threshold even at minimum noise.
			_head_vert(start + i, pos, Vector2(th / TAU, hair_uv), part, v, flow / TAU, minf(mask, 1.0 - fade) * density)
		if prev >= 0:
			_strip(prev, start, n, head_c, head_c)
		prev = start
	if bald and not crowd:
		# The tight bend behind the ear can light each column as a
		# separate ridge. Blend the visible rows toward the skull.
		for col: int in range(23, 44):
			# At the bottom the hair lies against the neck. A radial
			# normal here points down and leaves a dark horizontal line.
			var nape_contact := smoothstep(NAPE_START, NAPE_FULL, sines[col])
			# The cropped dark cuts expose scalp between the fibres.
			# Ease out of the rear shadow before reaching the ear.
			var flank := 0.0
			if dark_cut:
				var back := -sines[col]
				flank = 0.55 * smoothstep(0.35, 0.70, back) * smoothstep(0.99, 0.84, back)
			for row: int in range(1, 7):
				var index := scalp_start + row * n + col
				var radial := (_v[index] - head_c).normalized()
				var comb := _normal_sum[index].normalized().lerp(radial, 0.55)
				if row < 3 and nape_contact > 0.0:
					var contact := nape_contact * (0.94 if row == 1 else 0.34)
					comb = comb.lerp(Vector3(cosines[col], 0.0, sines[col]), contact)
				if row >= 4 and sines[col] > -0.80:
					# Short hair over the temple follows the flatter side of the skull.
					var weight := smoothstep(-0.80, -0.28, sines[col]) * smoothstep(3.0, 5.5, row)
					var target := Vector3(radial.x, radial.y * 0.36, radial.z).normalized()
					comb = comb.lerp(target, weight)
				if flank > 0.0 and row >= 2 and row <= 5:
					# Keep the neck contact and blend back into the crown.
					var side_plane := Vector3(radial.x, radial.y * 0.5, radial.z * 0.40).normalized()
					comb = comb.lerp(side_plane, flank * (0.35 if row == 5 else 1.0))
				_normal_sum[index] = comb
	if not bald:
		var crown := Vector3(0.0, p.height + thick + 0.0018 * hs, head_c.z)
		if short_hair:
			crown.y += _short_crown(0.0, 0.0, phase, side, sweep_phase) * crown_scale
		var top: int = _vert(crown, Vector2(0.0, 1.0), part, 1.0, 0.0)
		_cap(prev, n, top, Vector3.UP)
		if crowd_cap:
			_crowd_curls(scalp_start, n, head_c)
		if not crowd:
			if curly:
				# Each ridge represents a bundle of fibres. Spread the light
				# over the fringe too, retaining more relief across the
				# forehead than at the sides. Fade out at the crown.
				for col: int in n:
					var side_mix := smoothstep(0.26, 0.70, absf(cosines[col]))
					var weight := lerpf(0.52, 0.80, side_mix)
					for index: int in range(scalp_start + col, top, n):
						var height := _c0[4 * index + 1]
						if height >= 0.995:
							break
						var radial := (_v[index] - head_c).normalized()
						var face := _normal_sum[index].normalized()
						_normal_sum[index] = face.lerp(radial, weight * smoothstep(0.995, 0.92, height))
			if style == BodyParams.HAIR_LONG:
				# The swept ridges fold back on themselves near the part.
				# Share light with the skull at the roots, tapering into
				# the original ridges well before the crown.
				for row: int in 12:
					var weight := 0.72 * smoothstep(12.0, 5.0, row)
					for col: int in range(2, 21):
						var i := scalp_start + row * n + col
						var radial := (_v[i] - head_c).normalized()
						_normal_sum[i] = _normal_sum[i].normalized().lerp(radial, weight)
			_hair_wisps(scalp_start, n, head_c, hs, phase, parting, brushed, thin)
	if not crowd and style == BodyParams.HAIR_LONG:
		_temple_locks(phase, parting)


# Tapered bundles rooted in the actual shell. Keep the existing head
# weights, surface and cutout material. A tuft costs five triangles.
func _hair_wisps(first: int, n: int, head: Vector3, hs: float, phase: float, parting: float, swept: float, thinning: float) -> void:
	# Eight fringe locks and seven crown locks. Stagger their roots
	# and spans to let the tips overlap on their way to the temples.
	const COLUMNS := [4, 6, 8, 10, 12, 13, 16, 18, 2, 6, 9, 11, 13, 16, 20]
	const ROWS := [5, 7, 5, 8, 5, 6, 7, 5, 12, 15, 13, 16, 11, 14, 12]
	const SPANS := [0, 2, 1, 3, 1, 2, 2, 0, 3, 4, 5, 3, 4, 5, 3]
	# A shorter sweep keeps neighbouring ends on separate columns.
	const CROPPED := [0, 1, 1, 2, 1, 1, 1, 0]
	var short := p.hair_style == BodyParams.HAIR_SHORT
	var curly := p.hair_style == BodyParams.HAIR_CURLY
	# Brushed styles keep the forehead clear. Reuse the part's sweep.
	var fringe_row := 2 if swept > 0.6 else 1
	for k: int in COLUMNS.size():
		var col: int = COLUMNS[k]
		var angle := _uv[first + col].x * TAU
		var normal := Vector3(cos(angle), 0, sin(angle))
		var across := Vector3(-normal.z, 0, normal.x)
		var wave := sin(phase + 2.37 * k)
		var side := signf(parting - normal.x)
		var anchor: int = first + col + ROWS[k] * n
		var base := _v[anchor]
		var mid: Vector3
		var tip: Vector3
		var span: int = CROPPED[k] if short and k < 8 else SPANS[k]
		var end_col := col + span * int(side)
		var end_row: int = fringe_row if k < 8 else ROWS[k] - (5 + k % 4)
		var dest := first + posmod(end_col, n) + end_row * n
		var end_point := _v[dest]
		normal = (end_point - head).normalized()
		var width := hs * (0.0054 + 0.0016 * wave)
		var arch := 0.0045 + 0.0025 * wave
		if k < 8:
			# A couple of shorter locks escape the sweep toward the
			# heavy temple. Leave most of the forehead exposed.
			var fall := lerpf(0.009 + 0.005 * wave, 0.001, swept) * hs
			if p.hair_style == BodyParams.HAIR_LONG:
				fall += swept * hs * _g(normal.x + signf(parting) * 0.44, 0.27) * 0.010
			var bend := cos(phase + k)
			if short:
				# Let wider sections sweep together along the scalp.
				# The longest tips need not be the widest or highest.
				width = hs * (0.0055 + 0.0022 * bend)
				arch = 0.0035 + 0.0014 * bend - 0.0005 * wave
				fall *= 0.70 - 0.19 * bend
			var swing := side * (0.004 + 0.003 * bend) * hs
			tip = end_point + across * swing + normal * (0.003 * hs) - Vector3.UP * fall
			tip.y = maxf(tip.y, p.chin_y + p.head_h * 0.615)
		else:
			tip = end_point - normal * (0.001 * hs)
		# Roll the ribbons against the scalp. Set the midpoint on the
		# shell so longer spans curve over it instead of cutting through.
		var row_start := first + roundi(lerpf(ROWS[k], end_row, 0.5)) * n
		var middle := floori(lerpf(col, end_col, 0.5))
		var support := _v[row_start + posmod(middle, n)]
		if span % 2 != 0:
			support = support.lerp(_v[row_start + posmod(middle + 1, n)], 0.5)
		normal = (support - head).normalized()
		mid = 2.0 * support - base.lerp(tip, 0.5) + normal * hs * arch
		if short and k >= 8:
			# The quadratic handle can kick up above the crown even
			# when both ends lie flat. Let the lock follow the crest.
			mid.y = minf(mid.y, maxf(base.y, support.y) + 0.001 * hs)
		if curly or k == 0 or k == 7:
			mid += across * side * hs * (0.014 if curly else 0.005)
		var width_axis := (tip - base).cross(normal).normalized()
		var start := _v.size()
		var flow := _c0[4 * anchor + 2]
		# Near a receding hairline, larger clumps separate earlier.
		var split := thinning * smoothstep(0.62, 0.88, -across.x) if thinning > 0.0 and k < 8 else 0.0
		for row: int in 4:
			var t := row / 3.0
			var c := base.lerp(mid, t).lerp(mid.lerp(tip, t), t)
			var v := (c.y - p.chin_y) / p.head_h
			var arc := flow + 0.009 * side * t
			# Keep angular position independent of the combed shader coordinate.
			var uv := Vector2(atan2(c.z - head.z, c.x) / TAU, v)
			if row == 3:
				_vert(c, uv, PART_HAIR, v, arc, 0.71)
				break
			var spread := (1.0 - t * t) * (1.0 - split * t)
			for edge: float in [-1.0, 1.0]:
				var delta := edge * spread
				_vert(c + width_axis * (width * delta), uv, PART_HAIR, v, arc + delta * 0.009)
		for i: int in 5:
			_tri(start + i, start + i + 1, start + i + 2, normal)
		if (curly or short) and k < 8:
			# The thin ribbons bend off the scalp. Their face normals
			# alone can turn the tip black even on a sunlit curl.
			for i: int in range(start, start + 7):
				var radial := (_v[i] - head).normalized()
				_normal_sum[i] = _normal_sum[i].normalized().lerp(radial, 0.40 if curly else 0.32)


static func _lock_weight(t: float, tucked: bool) -> float:
	return (0.065 if tucked else 0.32) * smoothstep(0.28, 1.0, t)


# Find the side of the face at a lock ring's height and depth. Solve
# only during mesh creation, using the same section as the skin.
func _cheek_x(y: float, z: float) -> float:
	var v: float = (y - p.chin_y) / p.head_h
	var depth: float = z + 0.012 * p.height / 1.75
	var lo: float = 0.0
	var hi: float = PI * 0.5
	var x: float = 0.0
	for step: int in 8:
		var a: float = (lo + hi) * 0.5
		var r: float = _face_r(cos(a), sin(a), v)
		x = cos(a) * r
		if sin(a) * r < depth:
			lo = a
		else:
			hi = a
	return x


## Pin the temples to the scalp. Let the longer ends follow the shoulder
## hair, keeping the short side close behind the ear.
func _temple_locks(phase: float, parting: float) -> void:
	const SIDES := 6
	var hs: float = p.head_h / 0.23
	for sg: float in [1.0, -1.0]:
		var tucked: bool = sg * parting > 0.0
		# Cut the face-framing layer at the jaw. Longer tips reappear
		# under the chin from the opposite side during a turn.
		var reach := 0.65 if tucked else 0.685 + 0.022 * sin(phase)
		var length_m := 0.205 * hs * reach
		var prev_c: Vector3
		for k: int in 8:
			var t: float = float(k) / 7.0
			var c: Vector3 = Vector3(sg * p.head_w * 0.445, p.chin_y + 0.674 * p.head_h, 0.016 * hs)
			# The tucked strand travels over the helix. Let the loose
			# strand settle below eye level before it hugs the cheek.
			var fall := t * t if tucked else t + 0.24 * t * (1.0 - t)
			c.y -= length_m * fall
			c.x += sg * hs * (0.014 * sin(PI * t) + 0.009 * t + 0.004 * sin(phase + 8.0 * t))
			var r: float
			if tucked:
				c.z -= hs * 0.066 * (2.0 - t) * t
				c.x -= sg * hs * 0.017 * sin(PI * t)
				r = (0.008 + 0.004 * sin(t * PI) - 0.006 * t) * hs
			else:
				# Skim the cheekbone and curl back under the ear.
				c.z += hs * (0.012 * sin(PI * t) + 0.003 * t)
				var taper := 1.0 - t
				r = hs * (0.0036 + 0.0041 * taper * taper * taper)
			if not tucked and k >= 1 and k <= 4:
				var gap: float = hs * (0.0016 + 0.0034 * smoothstep(0.28, 0.6, t))
				var target: float = _cheek_x(c.y, c.z) + r + gap
				var fit: float = smoothstep(0.01, 0.285, t)
				c.x = sg * lerpf(absf(c.x), target, fit)
			elif not tucked and k > 4:
				# Round the cheekbone gently and let the tip hang nearly
				# vertically instead of kicking out from the jaw.
				c.x = prev_c.x - sg * hs * (0.0018 - 0.0007 * (k - 5))
			# Match the shoulder curtain's follow-through at this height.
			var loose := _lock_weight(t if tucked else fall * reach, tucked)
			_wreset()
			_wadd(HumanSkeleton.HEAD, 1.0 - loose)
			_wadd(HumanSkeleton.LOOSE_HAIR, loose)
			var start: int = _v.size()
			# Flatten the ends and roll the rear edge out from the cheek.
			var depth := 1.8 if tucked else 1.8 - 0.88 * smoothstep(0.45, 1.0, t)
			var roll := 0.0 if tucked else sg * 0.25 * sin(PI * t)
			for i: int in SIDES:
				var th: float = TAU * float(i) / float(SIDES)
				var pos: Vector3 = c + r * Vector3(cos(th) - roll * sin(th), 0.0, depth * sin(th))
				if not tucked and k == 7:
					# Stagger the cut across the bundle instead of a conical point.
					pos.y += hs * (0.006 * sin(th) - sg * 0.005 * cos(th) + 0.0015 * cos(2.0 * th + phase) + 0.0025)
				# Match the strand pitch on the much narrower cheek lock.
				var flow := 0.085 * float(i) / SIDES + 0.006 * sin(phase + t * 6.0)
				_vert(pos, Vector2(float(i) / SIDES, t), PART_HAIR_LONG, t, flow)
			if k > 0:
				_strip(start - SIDES, start, SIDES, prev_c, c)
			prev_c = c
		var end_drop: float = 0.007 if tucked else 0.0075
		var tip: int = _vert(prev_c + Vector3.DOWN * end_drop * hs, Vector2(0.0, 1.0), PART_HAIR_LONG, 1.0, 0.0)
		_cap(tip - SIDES, SIDES, tip, Vector3.DOWN)
	_wreset()
	_wadd(HumanSkeleton.HEAD, 1.0)


# One loose section hangs in front of the ear. The other side
# stays tucked. Trade two curtain rows for five narrow rings.
func _crowd_temple() -> void:
	const PATH := [
		Vector3(0.41, 0.72, 0.094), Vector3(0.495, 0.579, 0.130),
		Vector3(0.505, 0.372, 0.142), Vector3(0.485, 0.166, 0.081),
		Vector3(0.487, 0.015, 0.054),
	]
	# Half-width and depth in head heights, then roll in radians. Flatten
	# the bundle at the cheek and let it turn back under the jaw.
	const SECTIONS := [
		Vector3(0.030, 0.045, 0.10), Vector3(0.027, 0.041, 0.29),
		Vector3(0.023, 0.031, -0.17), Vector3(0.019, 0.021, -0.47),
		Vector3(0.007, 0.009, -0.66),
	]
	_wreset()
	_wadd(HumanSkeleton.HEAD, 1.0)
	var prev := Vector3.ZERO
	for j: int in PATH.size():
		var pt: Vector3 = PATH[j]
		var section: Vector3 = SECTIONS[j]
		var c := Vector3(-pt.x * p.head_w, p.chin_y + pt.y * p.head_h, pt.z * p.head_h)
		var u := float(j) / (PATH.size() - 1)
		var start := _v.size()
		for i: int in 4:
			var th := TAU * i / 4.0
			var offset := Vector2(cos(th) * section.x, sin(th) * section.y).rotated(section.z)
			var pos := c + Vector3(offset.x, 0.0, offset.y) * p.head_h
			if j == PATH.size() - 1:
				# Stagger the ends across the cut, as on the detailed lock.
				pos.y += p.head_h * (0.011 * sin(th) - 0.007 * cos(th))
			# Translate each ring without reversing its winding.
			_vert(pos, Vector2(-2.0 * c.x, u), PART_HAIR_LONG, u, 0.11 + 0.05 * sin(th + section.z))
		if j > 0:
			_strip(start - 4, start, 4, prev, c)
		if j == 0 or j == PATH.size() - 1:
			var up := Vector3.UP if j == 0 else Vector3.DOWN
			_tri(start, start + 1, start + 2, up)
			_tri(start, start + 2, start + 3, up)
		prev = c


## Long hair falling behind the head and over the upper back: a closed
## crescent loft from the occiput down to below the shoulders.
func _hair_curtain(rings: int, part: float) -> void:
	var s: float = p.height / 1.75
	var hs: float = p.head_h / 0.23
	var n: int = 24 if detail == DETAIL_NEAR else 10
	var loose_arc: float = 1.0 if p.seed & 1 else 0.0
	var narrowing := 0.12 if crowd else 0.25
	var y_top: float = p.chin_y + 0.55 * p.head_h
	var phase: float = TAU * float(posmod(p.seed, 37)) / 37.0
	var y_bot: float = p.shoulder_y - (0.106 + 0.067 * sin(phase)) * s
	# Short cuts on small bodies have less room than a head height.
	# Limit both layers together so the last rows still descend.
	var tip_scale := minf(p.head_h, y_top - y_bot) / 0.23
	# Short layers can curl back above the shoulder where the outside
	# stagger meets a high wave. Let both ends hang a little farther.
	var short_cut := 0.0
	if not crowd and p.top == BodyParams.Top.HOODIE:
		short_cut = smoothstep(0.090 * s, 0.045 * s, p.shoulder_y - y_bot)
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
		var spread: float = lerpf(r_head + 0.012 * hs, p.neck_r * 2.1, smoothstep(0.15, 0.75, u)) * (1.0 - narrowing * smoothstep(0.8, 1.0, u))
		var depth: float = lerpf(_head_r(0.0, -1.0, maxf(vh, 0.3), false) + 0.014 * hs, p.chest_d * 0.5 + 0.03 * s, smoothstep(0.2, 0.8, u))
		var zc: float = head_c.z + lerpf(0.0, -0.035 * s, smoothstep(0.3, 1.0, u))
		var c := Vector3(0.0, yy, zc)
		var thick: float = lerpf(0.02, 0.012, u) * hs
		# Shed thickness on the outside over the final quarter.
		var taper: float = smoothstep(0.74, 1.0, u)
		var settle := smoothstep(0.44, 0.95, u) if crowd else 0.0
		var drop: float = smoothstep(p.shoulder_y + 0.108 * s, p.shoulder_y - 0.012 * s, yy)
		# Skinning follows the undeformed height, including at the hem.
		# Spread the change of bone influence over the detailed nape.
		# A short hinge at the collar pinches the hair during a nod.
		var neck := smoothstep(p.neck_y + (0.020 if crowd else 0.064) * s, p.neck_y - 0.060 * s, yy)
		var opening := 0.0
		var fall := 0.0
		var hem := 0.0
		var released := 0.0
		var reach := 0.0
		var follow := 0.0
		var back_depth := 0.0
		var curve := 0.24
		var lateral := 0.0
		var slack := 0.0
		if crowd:
			# Start inside the short cap. Let the lock rest behind the
			# pinna, then sweep forwards below the lobe and onto the back.
			opening = 0.89 + 0.11 * smoothstep(0.0, 0.17, u)
			fall = smoothstep(0.39, 0.09, v)
			hem = hs * smoothstep(0.59, 1.0, u)
			_wreset()
			_wadd(HumanSkeleton.HEAD, 1.0 - neck)
			_wadd(HumanSkeleton.CHEST, neck)
		else:
			# Fit the upper rows by skull height. A shoulder-length
			# wave at the roots breaks through the cap as a bright
			# ridge, or tucks underneath and exposes skin in the bend.
			opening = 0.77 + 0.23 * smoothstep(0.55, 0.35, v)
			slack = smoothstep(0.46, 0.08, v)
			fall = smoothstep(0.26, 0.66, u)
			hem = tip_scale * smoothstep(0.55, 1.0, u)
			# A short cut ends over the shallow shoulder. Only the longer
			# lengths need room for the full chest depth and the garment.
			# Start bending below the ear so that the locks round the
			# collar before the shoulder takes their weight.
			settle = smoothstep(p.neck_y + 0.074 * s, p.shoulder_y - 0.012 * s, yy)
			# Narrow cuts have less space between adjacent locks.
			lateral = lerpf(hs, minf(hs, 9.0 * (spread - thick)), settle)
			var below := smoothstep(p.shoulder_y, p.shoulder_y - 0.096 * s, yy)
			back_depth = p.chest_d * (0.405 + 0.095 * below) + (0.030 + p.ease) * s
			if p.top == BodyParams.Top.HOODIE:
				# A short hem narrows over the crest of the hood, so
				# it follows a shallower arc than at the nape. The roll
				# in _collar reaches 0.146 * s + 0.46 * p.neck_r behind
				# the neck. Allow another 25 mm for thickness and swing.
				var contact := short_cut * taper * settle
				var roll := lerpf(0.161 - 0.032 * below, 0.171, contact) * s + 0.46 * p.neck_r
				curve -= 0.075 * contact
				back_depth = maxf(back_depth, roll)
			released = neck * smoothstep(p.neck_y - 0.015 * s, y_bot, yy)
			var t := (p.chin_y + 0.674 * p.head_h - yy) / (0.205 * hs)
			reach = 1.0 - smoothstep(1.04, 1.35, t)
			follow = _lock_weight(t, false)
		# Clear the hood as the hair crosses its upper fold. Guide the
		# ends down the far side of the fold.
		if short_cut > 0.0:
			var crest := smoothstep(0.30, 0.60, u) * (1.0 - smoothstep(0.60, 0.88, u))
			yy += tip_scale * short_cut * (0.016 * crest - 0.012 * taper * settle)
		var start: int = _v.size()
		for i: int in n:
			# Crescent: outer arc from left-front around the back to right-front,
			# then the inner arc back.
			var k: float = float(i) / float(n)
			var outer: bool = k < 0.5
			var arc: float = float(i if outer else n - 1 - i) / float(n / 2 - 1)
			var a: float = lerpf(-0.26, PI + 0.26, arc)
			var cxa: float = cos(a)
			var sza: float = -sin(a)
			var edge: float = 1.0 - smoothstep(0.0, 0.28, minf(arc, 1.0 - arc))
			var inset: float = 0.0 if outer else 1.0
			if outer:
				inset = 0.70 * taper if crowd else 0.74 * maxf(taper, edge * drop)
			var rr: float = 1.0 - inset * thick / maxf(spread, 0.02)
			var pos := Vector3(c.x + cxa * spread * rr, yy, c.z + sza * depth * rr)
			var flow := k
			var coverage := 1.0
			if crowd:
				# Both faces of the edge follow the same lock.
				flow = arc
				pos = c.lerp(pos, opening)
				var wave := sin(phase + 7.0 * u + a * 3.0)
				pos.x += hs * fall * (0.007 * wave + 0.006 * edge * cxa)
				pos.z += hs * (0.006 * wave - edge * (0.046 - 0.032 * fall))
				pos.z -= 0.046 * s * edge * drop
				if edge > 0.5:
					var limit := 0.469 * p.head_w * rr
					pos.x = lerpf(clampf(pos.x, -limit, limit), pos.x, fall)
				# Unroll the crescent onto the shallower curve of the
				# upper back. Space the five locks across the shoulders
				# instead of gathering the longest ends into a single tip.
				if settle > 0.0:
					var across := 1.0 - 2.0 * arc
					var back := (0.50 * p.chest_d + 0.041 * s) * (1.0 - 0.23 * across * across)
					pos.x += settle * (across - cxa) * spread * rr
					pos.z = lerpf(pos.z, -back + inset * thick + 0.005 * hs * wave, settle)
					pos.y += hem * (0.023 + 0.014 * across * across - 0.019 * absf(sin(TAU * arc)) + 0.009 * wave)
					if outer:
						pos.y += hs * taper * (0.006 + 0.003 * wave)
			else:
				# Start the curtain inside the scalp to hide the top cap.
				pos = c.lerp(pos, opening)
				var wave: float = sin(phase + u * 8.0 + 3.0 * a)
				pos.x += lateral * slack * 0.009 * wave
				pos.z += hs * slack * (0.012 * sin(8.0 * a + u * 4.0) + 0.008 * wave)
				# Let the shoulder locks fan out in waves. Pair the two
				# sides of the crescent so a split goes cleanly through it.
				var curl := sin(phase + 10.0 * a - 11.0 * u)
				# Stagger the turn across neighbouring locks, keeping the
				# two layers together. The roots and settled tips stay put.
				var bend := sin(phase + 4.0 * a)
				var drape := settle + settle * (1.0 - settle) * 0.78 * bend
				pos.x += cxa * lateral * fall * (0.010 * curl + 0.007 * edge) * (1.0 - 0.60 * drape)
				if drape > 0.0:
					# Unroll the crescent across the back. Both layers follow
					# the same bend, preserving the thinner outside ends.
					var across := 1.0 - 2.0 * arc
					pos.x += drape * (across - cxa) * spread * rr
					var surface := -back_depth * (1.0 - curve * across * across)
					pos.z = lerpf(pos.z, surface + inset * thick + 0.009 * hs * curl, drape)
				flow = 0.68 * arc + 0.012 * wave + 0.006 * curl
				coverage -= 0.46 * maxf(taper, edge * fall)
				# Tuck the front edges against the scalp beneath the ear rim.
				# Release below the lobe so the locks still frame the jaw.
				if v > 0.23:
					var tuck: float = smoothstep(0.23, 0.33, v) * smoothstep(-0.065 * hs, -0.022 * hs, pos.z)
					var limit: float = 0.495 * p.head_w * rr
					pos.x = lerpf(pos.x, clampf(pos.x, -limit, limit), tuck)
				if hem > 0.0:
					# A regular wave repeated nearly every third column.
					# Vary the spacing with the bend of each shoulder lock.
					var tip := cos(7.3 * a + phase - 0.5 * bend)
					pos.y += hem * (0.025 * absf(cxa) - 0.016 * tip)
					# Shorter surface layers expose the lengths underneath.
					if outer and taper > 0.0:
						pos.y += tip_scale * taper * (0.010 + 0.004 * sin(phase + 9.0 * a))
			if not outer:
				pos.z += 0.002
			if not crowd:
				var wn := neck
				var free := released * (0.88 + 0.12 * sin(phase + 4.0 * a))
				# Match the lock at the same height on both layers of the front
				# edge. Fade across the next two columns and below the tip.
				var distance: float = absf(arc - loose_arc)
				if distance < 0.2:
					var blend := reach * (1.0 - smoothstep(0.0, 0.2, distance))
					pos.z = lerpf(pos.z, minf(pos.z, hs * 0.008), blend)
					wn = lerpf(wn, follow, blend)
					free = lerpf(free, follow, blend)
				elif distance > 0.8 and v > 0.035:
					# Sweep the other side behind the lobe. Draw the longest
					# forward waves back the most, easing both layers out
					# under the ear so they don't emerge as a square edge.
					var sweep := 0.56 * smoothstep(0.035, 0.36, v)
					pos.z -= sweep * maxf(0.0, pos.z + 0.032 * hs)
				pos.z -= edge * drop * 0.043 * s * (1.0 - settle)
				_wreset()
				_wadd(HumanSkeleton.HEAD, 1.0 - wn)
				_wadd(HumanSkeleton.CHEST, wn - free)
				_wadd(HumanSkeleton.LOOSE_HAIR, free)
			_vert(pos, Vector2(0.0 if crowd else k, u), part, u, flow, coverage)
		if prev >= 0:
			_crescent_strip(prev, start, n, prev_c + Vector3(0, 0, -0.03), c + Vector3(0, 0, -0.03))
		else:
			first = start
		prev = start
		prev_c = c
	_crescent_cap(first, n, Vector3.UP)
	_crescent_cap(prev, n, Vector3.DOWN)
	if short_cut > 0.0:
		# Over the roll of a hood the surface bends sharply in a few rows.
		# Follow each lock over a longer span without smoothing across locks.
		# Keep the side edges, inner layer and cut ends on their own normals.
		for row: int in range(ceili(0.42 * (rings - 1)), rings - 1):
			var along := float(row) / float(rings - 1)
			var weight := 0.88 * short_cut * smoothstep(0.42, 0.60, along) * smoothstep(1.0, 0.80, along)
			var upper := first + maxi(0, row - 6) * n
			var lower := first + mini(rings - 1, row + 5) * n
			for col: int in range(1, n / 2 - 1):
				var index := first + row * n + col
				var strand := (_v[lower + col] - _v[upper + col]).normalized()
				var normal := _normal_sum[index]
				_normal_sum[index] = normal - strand * (weight * normal.dot(strand))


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


static func _tail_length(phase: float, scale: float) -> float:
	return (0.235 + 0.064 * cos(phase)) * scale


# In tail space the outer lock ends about 16 mm below the main taper.
# Use the length of this cut and allow for the depth of the back.
static func ponytail_pivot(params: BodyParams) -> Vector3:
	var scale := params.height / 1.75
	var phase := TAU * float(posmod(params.seed, 43)) / 43.0
	var length := _tail_length(phase, scale)
	var depth := (0.122 if params.top == BodyParams.Top.HOODIE else 0.100) * scale
	depth += length * params.stoop * 0.12 + scale * maxf(0.0, params.clothed_back_depth() - 0.154)
	return Vector3(0.0, -length - 0.017 * params.head_h / 0.23, -depth)


# Ease over the rim through 38 degrees. The last two rings turn
# together so the penultimate ring clears the pack during a nod.
static func _pack_bend(length: float, lower: float) -> Vector3:
	const BEND := 0.66
	var angle := BEND * lower
	return Vector3(0.0, angle - sin(angle), cos(angle) - 1.0) * (length * 0.5 / BEND)


# Undo the tip displacement when the pack is removed. The skin weights
# already include how much of the bend was applied to this person.
static func ponytail_release(params: BodyParams) -> Vector3:
	var phase := TAU * float(posmod(params.seed, 43)) / 43.0
	return -_pack_bend(_tail_length(phase, params.height / 1.75), 1.0) / TAIL_CONTACT


func _tail_weights(u: float, lift: float) -> void:
	var neck: float = u * 0.5
	var free: float = 0.0 if crowd else smoothstep(0.12, 0.88, u)
	_wadd(HumanSkeleton.HEAD, (1.0 - neck) * (1.0 - free))
	_wadd(HumanSkeleton.NECK, neck * (1.0 - free))
	# Friction with a pack damps the tips during a nod. Keep the tie
	# free of the chest influence and let the ends keep some swing.
	var lower := smoothstep(0.50, 1.0, u)
	var contact := TAIL_CONTACT * lift * lower * lower
	_wadd(HumanSkeleton.TAIL, free * (1.0 - contact))
	if contact > 0.0:
		_wadd(HumanSkeleton.LOOSE_HAIR, free * contact)


func _ponytail() -> void:
	var s: float = p.height / 1.75
	var hs: float = p.head_h / 0.23
	var n := 5 if crowd else 10
	var root := Vector3(0.0, p.chin_y + 0.52 * p.head_h, -0.012 * s - _head_r(0.0, -1.0, 0.52, false) - 0.004)
	var phase: float = TAU * float(posmod(p.seed, 43)) / 43.0
	# Sample the narrow tie, the broad fan and the taper on five rings.
	const TAIL_ROWS := [0.0, 0.12, 0.42, 0.72, 1.0]
	# Extra depth in metres on the ten near rings. Let the hair open
	# out below the tie and gather again at the staggered tips.
	const LOWER_FAN := [0.0, 0.0, 0.0, 0.0, 0.0, 0.007, 0.008, 0.005, 0.002, 0.0]
	var length := 0.194 * s if crowd else _tail_length(phase, s)
	# The upper back and extra cloth can fill the space below the tie.
	# Preserve the full stand-off over broad shoulders and raised hoods.
	var room := 0.0 if crowd else p.ponytail_room()
	# A longer tail hangs closer to the shirt between the nape and
	# shoulder blades. Leave room for the collar and the pack rim.
	const FALL := [0.0, 0.0, 0.0, 0.0, 0.004, 0.012, 0.016, 0.008, 0.0, 0.0]
	var hang := 0.0 if crowd or p.top == BodyParams.Top.HOODIE else s * smoothstep(0.205, 0.275, length / s)
	var settle := room * hang
	var extra_depth := 0.0 if crowd else s * maxf(0.0, p.clothed_back_depth() - 0.154)
	# The top of a pack catches longer ends. Roll the last section
	# out over it instead of letting the hanging strands cut through.
	var lift := 0.0
	if not crowd and p.bag == BodyParams.Bag.PACK:
		var pack_top := p.hip_y + (BAG_BOTTOM + BAG_HEIGHT) * s
		# A raised chin also swings shorter ends down toward the rim.
		lift = 1.0 - smoothstep(0.012 * s, 0.132 * s, root.y - length - pack_top)
	var prev: int = -1
	var prev_c: Vector3
	var first: int = -1
	var first_c: Vector3
	for ri: int in n:
		var u: float = TAIL_ROWS[ri] if crowd else float(ri) / float(n - 1)
		var sweep: float
		var sway: float
		var adjust := Vector2.ZERO
		var ends := 0.0
		if crowd:
			# The shared collar sits closer to the nape than the detailed
			# hood. Let the ends curve towards the shoulder below the tie.
			sweep = 0.054 * hs * sin(2.04 * u)
			sway = -0.025 * hs * smoothstep(0.33, 0.87, u) * cos(phase)
			var hood := 0.072 * s * (1.0 - pow(1.0 - u, 2.4))
			# On the smallest template the head alone clears the hood.
			adjust = Vector2(maxf(0.0, hood - sweep), 0.082 * s * u)
		else:
			# Follow the upper back instead of curling back through
			# the shirt. A folded hood holds the tail farther out.
			var depth := 0.108 if p.top == BodyParams.Top.HOODIE else 0.086
			sweep = depth * s * (1.0 - pow(1.0 - u, 2.4))
			# Let the hair fall closer to the nape and settle on the back.
			var nape := smoothstep(0.0, 0.34, u) * smoothstep(0.74, 0.34, u)
			sweep -= room * s * (0.013 * nape + 0.006 * smoothstep(0.67, 1.0, u))
			sweep -= settle * FALL[ri]
			# Once the fan narrows it can follow the shirt, even
			# across a broad back. Retain the full lift over a hood.
			sweep -= 0.005 * hang * smoothstep(0.64, 0.89, u)
			# The chest pitches forward with a stoop, bringing the
			# shoulders behind the tie even on a slender frame.
			sweep += (length * u * p.stoop * 0.12 + extra_depth) * smoothstep(0.22, 0.80, u)
			# Keep some depth until the last ring. Where space is tight,
			# grow outwards so the forward edge still clears the fabric.
			ends = hs * smoothstep(0.56, 0.86, u) * (0.006 - 0.002 * smoothstep(0.88, 1.0, u))
			sweep += ends * (1.0 - room)
			sway = 0.019 * hs * u * sin(phase + 5.0 * u)
			# Let the back edge fall straight as the core thins. Apply
			# the same offset with or without a pack so it survives release.
			if ri == n - 1:
				sweep += 0.006 * hs
		var c: Vector3 = root + Vector3(sway, -length * u, -sweep)
		if lift > 0.0 and u > 0.50:
			c += lift * _pack_bend(length, smoothstep(0.50, 1.0, u))
		var r: float = (0.016 * (1.0 - u) + 0.009 + 0.014 * sin(u * PI) - 0.007 * _g(u - 0.11, 0.09)) * hs
		# Below the round tie, three broad locks spread across the back.
		# Shed depth toward the tip without moving the hair into the hood.
		var free := smoothstep(0.12, 0.36, u)
		var spread := 0.12 + 0.035 * cos(phase + 3.0 * u) if free > 0.0 else 0.0
		var taper := 0.18 + 0.14 * smoothstep(0.4, 0.95, u) if free > 0.0 else 0.0
		if crowd:
			# Preserve body near the shoulder before the last ring tapers.
			r += 0.005 * hs * _g(u - 0.78, 0.22)
			taper = 0.06 + 0.06 * u
		elif ends > 0.0:
			var flare := ends / r
			spread += flare
			taper -= flare
		var start: int = _v.size()
		# Every vertex on a ring shares its skin weights.
		_wreset()
		_tail_weights(u, lift)
		for i: int in n:
			var th: float = TAU * float(i) / float(n)
			var offset := Vector3(cos(th) * r, 0.0, sin(th) * r)
			if free > 0.0:
				# With five points the three waves would alias.
				var wave := 0.0 if crowd else 0.16 * sin(3.0 * th + phase + 4.5 * u)
				offset.x *= 1.0 + free * (spread + wave)
				offset.z *= 1.0 + free * (wave - taper)
				# Open the fan away from the collar.
				if not crowd and i >= 6:
					offset.z -= hs * LOWER_FAN[ri]
				elif not crowd and ri == n - 2 and i > 0 and i < 5:
					# Shed the shirt side about a pixel earlier. Keep the
					# rear edge and both loose lock anchors in place.
					offset.y = length * 0.024 * sin(th)
					offset.z *= 0.85
				if ri == n - 1:
					offset.y = (0.012 * hs if crowd else 0.004 * s) * sin(th * 2.0 + phase)
					if not crowd:
						# Leave about two pixels at five metres. Taper the
						# vertical stagger too so the last quads cannot fold.
						offset *= 0.4
			_vert(c + offset, adjust if crowd else Vector2(float(i) / float(n), u), PART_PONYTAIL, u, float(i) / float(n))
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		else:
			first = start
			first_c = c
		prev = start
		prev_c = c
	_wreset()
	_wadd(HumanSkeleton.HEAD, 1.0)
	var t0: int = _vert(first_c + Vector3(0, 0.006, 0.0), Vector2(0, 0), PART_PONYTAIL, 0.0, 0.0)
	_cap(first, n, t0, Vector3.UP)
	_wreset()
	if crowd:
		_wadd(HumanSkeleton.NECK, 1.0)
	else:
		_tail_weights(1.0, lift)
	var tip_uv := _uv[prev] if crowd else Vector2(0, 1)
	var drop := 0.012 if crowd else 0.003 * hs
	var t1: int = _vert(prev_c + Vector3(0, -drop, 0), tip_uv, PART_PONYTAIL, 1.0, 0.0)
	_cap(prev, n, t1, Vector3.DOWN)
	if not crowd:
		_tail_locks(first, hs, phase, lift)


func _tail_locks(first: int, hs: float, phase: float, lift: float) -> void:
	# Follow two back edges of the near loft. Each smaller lock starts
	# inside the bundle and separates as the bundle narrows. Stagger
	# the ends on opposite sides of the centreline.
	for sign_i: int in [-1, 1]:
		var side := float(sign_i)
		var column := 6 if sign_i < 0 else 9
		var end := 9 if side * cos(phase) > 0.0 else 8
		var spread := 0.0035 + 0.003 * sin(phase + side)
		var reach := hs * (0.01225 + 0.0005 * sin(phase))
		var last := -1
		var prev_c := Vector3.ZERO
		for row: int in range(3, end + 1):
			var u := row / 9.0
			var t := inverse_lerp(3, end, row)
			var sweep := sin(t * PI + side * 0.53 + 0.5 * cos(phase))
			var offset := lerpf(-0.013, spread, smoothstep(0.0, 0.55, t)) + 0.0035 * sweep
			var base := first + row * 10
			var c := _v[base + column] + hs * Vector3(side * offset, 0.0, -offset * 0.82)
			# The longer lock rolls over the back and trails the main
			# bundle. Keep the shorter one close until the last two rows.
			var peel := smoothstep(0.52, 0.87, t)
			if end == 9 and peel > 0.0:
				var back := minf(_v[base + 7].z, _v[base + 8].z)
				c.z = lerpf(c.z, back - reach, peel)
				c.x -= side * hs * (offset + 0.005) * peel
				if row == end:
					c.y -= hs * (0.0145 + 0.0015 * cos(phase))
					# The outer strand falls past the narrowing core.
					c.z -= hs * 0.007
			elif end == 8:
				if row == end:
					# Cross the gap in profile before the long lock ends.
					c.z = minf(_v[base + 7].z, _v[base + 8].z) - 0.008 * hs
					c.y -= 0.012 * hs
				else:
					c.z += hs * 0.004 * peel
			_wreset()
			_tail_weights(u, lift)
			if row == end:
				var tip := _vert(c, Vector2(0.5, u), PART_PONYTAIL, u, 0.5)
				# A swept tip can land outside the last ring in plan view.
				# Orient all four faces along the lock, even on a pack.
				_cap(last, 4, tip, c - prev_c)
				break
			var r := hs * lerpf(0.0062, 0.0016, smoothstep(0.12, 1.0, t))
			# Leave enough width to resolve the last section before it tapers.
			r += hs * (0.0019 if end == 9 else 0.001) * peel
			var start := _v.size()
			for k: int in 4:
				var th := 0.5 * PI * k
				var v := c + Vector3(r * cos(th), 0, r * sin(th))
				_vert(v, Vector2(k * 0.25, u), PART_PONYTAIL, u, k * 0.25)
			if last >= 0:
				_strip(last, start, 4, prev_c, c)
			prev_c = c
			last = start


# In side light the slope of the raised shell casts a sharp diagonal
# across a dark full beard. Short fibres follow the broader cheek plane.
# Both meshes use _theta, but the skin has more columns and uneven rows.
func _beard_cheeks(normals: PackedVector3Array, first: int) -> void:
	for row: int in BEARD_ROWS:
		var start := first + row * BEARD_COLUMNS
		var h := _c0[start * 4 + 1]
		if h <= 0.09:
			continue
		var rise := 0.78 * smoothstep(0.09, 0.186, h)
		var lo := HEAD_LEVELS.bsearch(h) - 1
		var t := inverse_lerp(HEAD_LEVELS[lo], HEAD_LEVELS[lo + 1], h)
		for col: int in BEARD_COLUMNS:
			var i := start + col
			var arc := absf(_c0[i * 4 + 2] - 0.25)
			# Leave the moustache, lip corners and hidden back alone.
			if arc <= 0.065 or arc > 0.25:
				continue
			var x := float(col * _jaw_columns) / BEARD_COLUMNS
			var left := floori(x)
			var j0 := _jaw_start + lo * _jaw_columns + left
			var j1 := j0 + _jaw_columns
			var lower := normals[j0].lerp(normals[j0 + 1], x - left)
			var upper := normals[j1].lerp(normals[j1 + 1], x - left)
			var weight := rise * smoothstep(0.065, 0.124, arc)
			normals[i] = normals[i].lerp(lower.lerp(upper, t), weight).normalized()


func _beard(rings: int) -> void:
	var s: float = p.height / 1.75
	var hs: float = p.head_h / 0.23
	var n: int = BEARD_COLUMNS
	var cut := posmod(p.seed, 3)
	var full: bool = cut != 0
	# Of the two full cuts, one dips beneath the cheekbone before
	# climbing to the same sideburn. The silver rim has its own trim.
	var curve := 3.55 if cut == 1 and p.hair_color.b <= 0.40 else 2.3
	var thick: float = (0.005 if full else 0.003) * hs
	var head_c := Vector3(0.0, 0.0, -0.012 * s)
	# Keep the beard's angular grid and taper limits in full precision.
	# The skin still follows the jaw shape at each height.
	var cosines := PackedFloat64Array()
	var sines := PackedFloat64Array()
	var around := PackedFloat64Array()
	var neck_radii := PackedFloat64Array()
	var chin_end := PackedFloat64Array()
	var edge := PackedFloat64Array()
	var coverage := PackedFloat64Array()
	for column: int in n:
		var th := _theta(column, n)
		cosines.append(cos(th))
		sines.append(sin(th))
		var side := absf(cosines[column])
		around.append(fposmod(th / TAU, 1.0))
		neck_radii.append(_neck_r(sines[column]))
		chin_end.append(0.047 + 0.25 * pow(side, 4.0))
		var rim := 0.177 + 0.238 * pow(side, curve)
		# Trim the bulky outer edge through the hollow below the cheek.
		# Lower both the colour boundary and the highlight on the shell.
		if full and p.hair_color.b > 0.40:
			rim -= 0.035 * (1.0 - smoothstep(0.0, 0.27, absf(side - 0.76)))
		edge.append(rim)
		coverage.append(smoothstep(-0.01, 0.26, sines[column]))
	var prev: int = -1
	var prev_c: Vector3
	for ri: int in rings:
		var v: float = lerpf(-0.036, 0.46, float(ri) / float(rings - 1))
		var yy: float = p.chin_y + v * p.head_h
		var c := Vector3(head_c.x, yy, head_c.z)
		var start: int = _v.size()
		# Above the jaw hinge even the shortest cut clears the
		# neck blend. Attach these rows like the underlying face.
		var rigid := v >= 0.27
		if rigid:
			_reserve_head_ring(n)
		var lip_gap := _g(v - 0.193, 0.056)
		var fade := smoothstep(0.46, 0.39, v)
		for i: int in n:
			var cx := cosines[i]
			var sz := sines[i]
			var r := _face_r(cx, sz, v, neck_radii[i])
			var x: float = absf(cx * r) / hs
			# Behind the sideburn the shell is transparent. Its vertices
			# still contribute to neighbouring normals and skin weights.
			var m := 0.0
			if coverage[i] > 0.0 and fade > 0.0:
				# The beard tapers into the sideburns and grows denser
				# below the mouth, with a separate arch on the upper lip.
				var chin := smoothstep(-0.04, chin_end[i], v)
				m = chin * smoothstep(edge[i] + 0.04, edge[i] - 0.041, v)
				m *= 1.0 - _g(x, 0.026) * lip_gap
				if not full:
					m *= smoothstep(0.055, 0.033, x)
				var upper: float = 0.262 - 0.052 * smoothstep(0.01, 0.031, x)
				var moustache: float = _g(v - upper, 0.047) * smoothstep(0.036, 0.021, x)
				m = maxf(m, moustache) * coverage[i] * fade
			# Bury the sparsely covered edge in the cheek. Leaving even a
			# millimetre of air at the alpha cut shows sky through the beard.
			var depth: float = lerpf(thick * m * m + 0.00045 * hs,
					thick * smoothstep(0.50, 1.0, m) - 0.0011 * hs, smoothstep(0.027, 0.048, x))
			var pos: Vector3 = _shell(c + Vector3(cx * r, 0.0, sz * r), depth)
			var rest_y := pos.y
			if sz > 0.0 and v > 0.081 and v < 0.30:
				pos.y += _mouth_shift(v, cx * r)
				# Sample the same lip pad for rounded vowels as before the bend.
				rest_y = pos.y
				pos.y += _corner_shift(v, cx * r)
			var uv := Vector2(pos.x / p.head_h, (rest_y - p.eye_y) / p.head_h)
			if rigid:
				_head_vert(start + i, pos, uv, PART_BEARD, v, around[i], m)
			else:
				_face_weights(pos, v, sz)
				_vert(pos, uv, PART_BEARD, v, around[i], m)
		if prev >= 0:
			_strip(prev, start, n, prev_c, c)
		prev = start
		prev_c = c


func _glasses() -> void:
	var s: float = p.height / 1.75
	var hs: float = p.head_h / 0.23
	var head_c := Vector3(0.0, p.eye_y, -0.012 * s)
	var zf: float = head_c.z + _head_r(0.0, 1.0, 0.5, true) + 0.002 * hs
	var round_frame: bool = posmod(p.seed, 3) == 0
	var tube_r: float = (0.0011 if round_frame else 0.0016) * hs
	var exponent: float = 2.2 if round_frame else 3.25
	for sg: float in [1.0, -1.0]:
		var cx: float = sg * 0.032 * hs
		var w: float = 0.026 * hs
		var h: float = (0.02 if round_frame else 0.0155) * hs
		var path := PackedVector3Array()
		for k: int in 20:
			var a: float = TAU * float(k) / 20.0
			var ca: float = cos(a)
			var sa: float = sin(a)
			var px: float = cx + _se(ca, exponent) * w
			var py: float = head_c.y + _se(sa, exponent) * h
			# Follow the face curvature a little.
			var pz: float = zf - 1.5 * (px * px) / maxf(hs, 0.1)
			path.append(Vector3(px, py, pz))
		_tube(path, tube_r, true)
		# Temple arm to the ear.
		var ex: float = sg * (p.head_w * 0.5 + 0.003)
		var arm := PackedVector3Array([Vector3(cx + sg * w, head_c.y + h * 0.25, zf - 0.005 * hs), Vector3(ex, head_c.y + 0.004 * hs, zf - 0.03 * hs), Vector3(ex, head_c.y + 0.008 * hs, head_c.z - 0.017 * hs)])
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
