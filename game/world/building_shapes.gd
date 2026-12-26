class_name BuildingShapes
extends RefCounted
## Unit meshes (extents [-0.5, 0.5]^3, scaled per instance by the component's
## full size) and collision point sets for the component shapes of
## docs/PROTOCOL.md "Shape conventions". Cached; created on the main thread
## once, read-only afterwards (instances only reference their RIDs).
##
## Shape variant ids (also MultiMesh group keys, always < 1024):
##   0 box; 1 gable prism (kind 15); 100 + k hip roof with ridge fraction k/16
##   (kind 22); 200 + n straight stair with n steps (kind 9);
##   300.. detailed render-only variants (doors, furniture, fixtures:
##   [DetailMeshes]), 349..355 [BuildingFrontage], 360..366 [BuildingArchitecture],
##   400 + k prop kinds ([DetailMeshes.PROP_NAMES]).
## [method shape_for] is the collision shape (box / prism / hip / stair);
## [method render_shape] the mesh drawn for a component (detail variants keep
## the component box as collision).
##
## Vertex colours of every mesh: rgb multiplies the albedo (or is the albedo
## of an override part), alpha selects the part type in building.gdshader:
## 1 base material, 0.75 plain paint / plastic, 0.5 fabric, 0.25 metal,
## 0 glossy dark (glass, hob, screen).

const SHAPE_BOX: int = 0
const SHAPE_PRISM: int = 1
const SHAPE_HIP_BASE: int = 100
const SHAPE_STAIR_BASE: int = 200
const SHAPE_STAIR_MAX: int = 240
const SHAPE_DETAIL_BASE: int = 300
const HIP_STEPS: int = 16
const RISER_M: float = 0.178

# Part codes (vertex colour alpha).
const PART_BASE: float = 1.0
const PART_PAINT: float = 0.75
const PART_FABRIC: float = 0.5
const PART_METAL: float = 0.25
const PART_GLOSS: float = 0.0

static var _meshes: Dictionary = {}   # shape id -> ArrayMesh
static var _points: Dictionary = {}   # shape id -> PackedVector3Array (unit convex hull)
static var _mutex := Mutex.new()


## Collision shape variant for component kind [param kind] of size [param size].
static func shape_for(kind: int, size: Vector3) -> int:
	match kind:
		SimBuilding.KIND_ROOF_PITCHED:
			return SHAPE_PRISM
		SimBuilding.KIND_ROOF_HIP:
			var r: float = maxf(size.x - size.z, 0.0) / maxf(size.x, 0.001)
			return SHAPE_HIP_BASE + clampi(roundi(r * HIP_STEPS), 0, HIP_STEPS)
		SimBuilding.KIND_STAIR:
			return SHAPE_STAIR_BASE + clampi(roundi(size.y / RISER_M), 2, SHAPE_STAIR_MAX - SHAPE_STAIR_BASE)
	return SHAPE_BOX


## Render mesh variant of a component (detailed doors, furniture and fixtures
## by kind, size, material and mass; everything else as [method shape_for]).
## Doors use their canonical frame (see [method canonical]).
static func render_shape(kind: int, size: Vector3, material_id: int, mass_kg: float) -> int:
	var d: int = DetailMeshes.variant_for(kind, size, material_id, mass_kg)
	return d if d >= 0 else shape_for(kind, size)


## True for render variants that are not plain boxes/prisms/stairs.
static func is_detail(shape: int) -> bool:
	return shape >= SHAPE_DETAIL_BASE


## Planar components (doors, window frames, glass) have yaw 0 and their thin
## horizontal axis along X or Z. Returns [frame, size] rotated so that the
## thin axis is local Z (size.z smallest) and, with [param outward] (a
## building-local direction), local +Z points along it.
static func canonical(frame: Transform3D, size: Vector3, outward: Vector3 = Vector3.ZERO) -> Array:
	var f: Transform3D = frame
	var s: Vector3 = size
	if size.x < size.z:
		f = frame * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
		s = Vector3(size.z, size.y, size.x)
	if outward != Vector3.ZERO:
		var zl: Vector3 = Vector3(0, 0, 1) if size.x >= size.z else Vector3(1, 0, 0)
		if zl.dot(outward) < 0.0:
			f = f * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	return [f, s]


static func mesh(shape: int) -> ArrayMesh:
	_mutex.lock()
	var m: ArrayMesh = _meshes.get(shape)
	if m == null:
		m = _build(shape)
		_meshes[shape] = m
	_mutex.unlock()
	return m


## Convex hull points of the unit shape (collision; stairs use their ramp).
static func hull(shape: int) -> PackedVector3Array:
	_mutex.lock()
	var p: PackedVector3Array = _points.get(shape, PackedVector3Array())
	if p.is_empty():
		p = _hull(shape)
		_points[shape] = p
	_mutex.unlock()
	return p


static func _hull(shape: int) -> PackedVector3Array:
	if shape == SHAPE_PRISM:
		return PackedVector3Array([Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, -0.5, 0.5), Vector3(-0.5, 0.5, 0.0),
			Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(0.5, 0.5, 0.0)])
	if shape >= SHAPE_HIP_BASE and shape <= SHAPE_HIP_BASE + HIP_STEPS:
		var h: float = float(shape - SHAPE_HIP_BASE) / HIP_STEPS * 0.5
		var pts := PackedVector3Array([Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(-0.5, -0.5, 0.5)])
		pts.append(Vector3(-h, 0.5, 0.0))
		if h > 0.0:
			pts.append(Vector3(h, 0.5, 0.0))
		return pts
	if shape >= SHAPE_STAIR_BASE and shape <= SHAPE_STAIR_MAX:
		# Ramp under the step nosings: walkable without step-up.
		return PackedVector3Array([Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5),
			Vector3(0.5, 0.5, -0.5), Vector3(0.5, 0.5, 0.5), Vector3(-0.5, -0.5 + 1.0 / float(shape - SHAPE_STAIR_BASE), -0.5), Vector3(-0.5, -0.5 + 1.0 / float(shape - SHAPE_STAIR_BASE), 0.5)])
	return PackedVector3Array([Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(-0.5, -0.5, 0.5),
		Vector3(-0.5, 0.5, -0.5), Vector3(0.5, 0.5, -0.5), Vector3(0.5, 0.5, 0.5), Vector3(-0.5, 0.5, 0.5)])


class Builder:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	## Current vertex colour (rgb tint, alpha = part code).
	var col := Color(1, 1, 1, 1)
	## Metric authoring: positions are given in metres for an object of
	## nominal extents [member nominal] with y = 0 at its bottom and x, z
	## centred; they are mapped into the unit box (normals accordingly).
	var metric: bool = false
	var nominal := Vector3.ONE

	func set_metric(size: Vector3) -> void:
		metric = true
		nominal = size

	func _p(p: Vector3) -> Vector3:
		if not metric:
			return p
		return Vector3(p.x / nominal.x, p.y / nominal.y - 0.5, p.z / nominal.z)

	func _nrm(nm: Vector3) -> Vector3:
		if not metric:
			return nm
		# Normals of the unit-space surface (inverse transpose of 1/nominal).
		return (nm * nominal).normalized()

	## Front-facing triangle with outward normal [param nrm] (Godot: clockwise
	## seen from the front; orientation fixed automatically).
	func tri(a: Vector3, b: Vector3, cc: Vector3, nrm: Vector3) -> void:
		_tri_n(a, b, cc, nrm, nrm, nrm, nrm)

	## Triangle with per-vertex normals (smooth surfaces); [param face] decides
	## the winding.
	func _tri_n(a: Vector3, b: Vector3, cc: Vector3, face: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
		var pa: Vector3 = _p(a)
		var pb: Vector3 = _p(b)
		var pc: Vector3 = _p(cc)
		var base: int = v.size()
		var fn: Vector3 = _nrm(face)
		if (pc - pa).cross(pb - pa).dot(fn) < 0.0:
			var t: Vector3 = pb
			pb = pc
			pc = t
			var tn: Vector3 = nb
			nb = nc
			nc = tn
		v.append(pa); v.append(pb); v.append(pc)
		n.append(_nrm(na)); n.append(_nrm(nb)); n.append(_nrm(nc))
		c.append(col); c.append(col); c.append(col)
		idx.append(base); idx.append(base + 1); idx.append(base + 2)

	## Both triangles have the same normal and colour. Share the diagonal's
	## vertices inside this face only, keeping hard edges between faces.
	func quad(a: Vector3, b: Vector3, cc: Vector3, d: Vector3, nrm: Vector3) -> void:
		var start: int = v.size()
		var pa: Vector3 = _p(a)
		var pb: Vector3 = _p(b)
		var pc: Vector3 = _p(cc)
		var pd: Vector3 = _p(d)
		var normal: Vector3 = _nrm(nrm)
		v.append(pa)
		v.append(pb)
		v.append(pc)
		v.append(pd)
		for k: int in 4:
			n.append(normal)
			c.append(col)
		var first: bool = (pc - pa).cross(pb - pa).dot(normal) < 0.0
		var second: bool = (pd - pa).cross(pc - pa).dot(normal) < 0.0
		idx.append(start)
		idx.append(start + (2 if first else 1))
		idx.append(start + (1 if first else 2))
		idx.append(start)
		idx.append(start + (3 if second else 2))
		idx.append(start + (2 if second else 3))

	## Axis-aligned box from [param lo] to [param hi]. [param skip_bottom]
	## leaves out the face nobody sees (resting on a floor).
	func box(lo: Vector3, hi: Vector3, skip_bottom: bool = false) -> void:
		var x0: float = lo.x; var y0: float = lo.y; var z0: float = lo.z
		var x1: float = hi.x; var y1: float = hi.y; var z1: float = hi.z
		quad(Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.UP)
		if not skip_bottom:
			quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN)
		quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK)
		quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.FORWARD)
		quad(Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3.RIGHT)
		quad(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3.LEFT)

	## Box given by its corner coordinates (x0, y0, z0, x1, y1, z1).
	func bx(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float) -> void:
		box(Vector3(minf(x0, x1), minf(y0, y1), minf(z0, z1)), Vector3(maxf(x0, x1), maxf(y0, y1), maxf(z0, z1)))

	## Frustum (cylinder when r0 == r1) along [param axis] (0 x, 1 y, 2 z)
	## from [param a] to [param b] (positions along the axis) around
	## [param center] (the other two coordinates), with caps.
	func cyl(center: Vector3, axis: int, a: float, b: float, r0: float, r1: float, seg: int = 12, caps: bool = true) -> void:
		var pts0: Array[Vector3] = []
		var pts1: Array[Vector3] = []
		var nr: Array[Vector3] = []
		var slope: float = (r0 - r1) / maxf(absf(b - a), 1e-4)
		for k: int in seg:
			var t: float = TAU * float(k) / seg
			var u: float = cos(t)
			var w: float = sin(t)
			pts0.append(_axis_pt(center, axis, a, u * r0, w * r0))
			pts1.append(_axis_pt(center, axis, b, u * r1, w * r1))
			var radial: Vector3 = _axis_pt(Vector3.ZERO, axis, slope * signf(b - a), u, w)
			nr.append(radial.normalized())
		for k: int in seg:
			var k2: int = (k + 1) % seg
			var face: Vector3 = (nr[k] + nr[k2]).normalized()
			_tri_n(pts0[k], pts0[k2], pts1[k2], face, nr[k], nr[k2], nr[k2])
			_tri_n(pts0[k], pts1[k2], pts1[k], face, nr[k], nr[k2], nr[k])
		if caps:
			var dir: Vector3 = _axis_pt(Vector3.ZERO, axis, 1.0, 0.0, 0.0) * signf(b - a)
			var ca: Vector3 = _axis_pt(center, axis, a, 0.0, 0.0)
			var cb: Vector3 = _axis_pt(center, axis, b, 0.0, 0.0)
			for k: int in seg:
				var k2: int = (k + 1) % seg
				if r0 > 0.0:
					tri(ca, pts0[k], pts0[k2], -dir)
				if r1 > 0.0:
					tri(cb, pts1[k], pts1[k2], dir)

	func _axis_pt(center: Vector3, axis: int, along: float, u: float, w: float) -> Vector3:
		match axis:
			0:
				return Vector3(along, center.y + u, center.z + w)
			1:
				return Vector3(center.x + u, along, center.z + w)
		return Vector3(center.x + u, center.y + w, along)

	## Torus (tyres): a tube of radius [param tube] around a circle of radius
	## [param r] in the plane normal to [param axis].
	func ring(center: Vector3, axis: int, r: float, tube: float, seg: int = 16, tseg: int = 6) -> void:
		for k: int in seg:
			var t0: float = TAU * float(k) / seg
			var t1: float = TAU * float(k + 1) / seg
			for m: int in tseg:
				var s0: float = TAU * float(m) / tseg
				var s1: float = TAU * float(m + 1) / tseg
				var p00: Vector3 = _ring_pt(center, axis, r, tube, t0, s0)
				var p10: Vector3 = _ring_pt(center, axis, r, tube, t1, s0)
				var p11: Vector3 = _ring_pt(center, axis, r, tube, t1, s1)
				var p01: Vector3 = _ring_pt(center, axis, r, tube, t0, s1)
				var n00: Vector3 = (p00 - _ring_pt(center, axis, r, 0.0, t0, s0)).normalized()
				var n10: Vector3 = (p10 - _ring_pt(center, axis, r, 0.0, t1, s0)).normalized()
				var n11: Vector3 = (p11 - _ring_pt(center, axis, r, 0.0, t1, s1)).normalized()
				var n01: Vector3 = (p01 - _ring_pt(center, axis, r, 0.0, t0, s1)).normalized()
				var face: Vector3 = (n00 + n10 + n11 + n01).normalized()
				_tri_n(p00, p10, p11, face, n00, n10, n11)
				_tri_n(p00, p11, p01, face, n00, n11, n01)

	func _ring_pt(center: Vector3, axis: int, r: float, tube: float, t: float, s: float) -> Vector3:
		var rr: float = r + tube * cos(s)
		var along: float = tube * sin(s)
		match axis:
			0:
				return center + Vector3(along, rr * cos(t), rr * sin(t))
			1:
				return center + Vector3(rr * cos(t), along, rr * sin(t))
		return center + Vector3(rr * cos(t), rr * sin(t), along)

	## Unit-space bounds of everything emitted so far (tests).
	func bounds() -> AABB:
		if v.is_empty():
			return AABB()
		var bb := AABB(v[0], Vector3.ZERO)
		for p: Vector3 in v:
			bb = bb.expand(p)
		return bb

	func commit() -> ArrayMesh:
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m


static func _build(shape: int) -> ArrayMesh:
	var b := Builder.new()
	if shape == SHAPE_PRISM:
		var ap := Vector3(0.0, 0.5, 0.0)
		var nf := Vector3(0.0, 0.5, -1.0).normalized()   # slope toward -Z (rise 1 over run 0.5)
		var nb := Vector3(0.0, 0.5, 1.0).normalized()
		b.quad(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, 0.5, 0.0), Vector3(-0.5, 0.5, 0.0), nf)
		b.quad(Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, 0.5), Vector3(0.5, 0.5, 0.0), Vector3(-0.5, 0.5, 0.0), nb)
		b.tri(Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), ap + Vector3(0.5, 0.0, 0.0), Vector3.RIGHT)
		b.tri(Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, -0.5, 0.5), ap - Vector3(0.5, 0.0, 0.0), Vector3.LEFT)
		b.quad(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(-0.5, -0.5, 0.5), Vector3.DOWN)
	elif shape >= SHAPE_HIP_BASE and shape <= SHAPE_HIP_BASE + HIP_STEPS:
		var h: float = float(shape - SHAPE_HIP_BASE) / HIP_STEPS * 0.5   # half ridge length (unit)
		var r0 := Vector3(-h, 0.5, 0.0)
		var r1 := Vector3(h, 0.5, 0.0)
		var nf := Vector3(0.0, 0.5, -1.0).normalized()
		var nb := Vector3(0.0, 0.5, 1.0).normalized()
		var run_x: float = maxf(0.5 - h, 0.001)
		var nr := Vector3(1.0, run_x, 0.0).normalized()
		var nl := Vector3(-1.0, run_x, 0.0).normalized()
		if h > 0.0:
			b.quad(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), r1, r0, nf)
			b.quad(Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, 0.5), r1, r0, nb)
		else:
			b.tri(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), r0, nf)
			b.tri(Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, 0.5), r0, nb)
		b.tri(Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), r1, nr)
		b.tri(Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, -0.5, 0.5), r0, nl)
		b.quad(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(-0.5, -0.5, 0.5), Vector3.DOWN)
	elif shape >= SHAPE_STAIR_BASE and shape <= SHAPE_STAIR_MAX:
		var steps: int = shape - SHAPE_STAIR_BASE
		for k: int in steps:
			var x0: float = -0.5 + float(k) / steps
			var x1: float = -0.5 + float(k + 1) / steps
			b.box(Vector3(x0, -0.5, -0.5), Vector3(x1, -0.5 + float(k + 1) / steps, 0.5))
	elif shape >= BuildingArchitecture.PORTICO and shape <= BuildingArchitecture.GRASSES:
		BuildingArchitecture.build(shape, b)
	elif shape >= BuildingFrontage.CONDITIONER and shape < BuildingFrontage.SIGN_BASE + BuildingFrontage.USES.size():
		BuildingFrontage.build(shape, b)
	elif shape >= SHAPE_DETAIL_BASE:
		DetailMeshes.build(shape, b)
	else:
		b.box(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, 0.5, 0.5))
	return b.commit()


## Unit-space bounds of a shape's mesh (tests: detailed variants stay inside
## the unit box).
static func unit_bounds(shape: int) -> AABB:
	return mesh(shape).get_aabb()
