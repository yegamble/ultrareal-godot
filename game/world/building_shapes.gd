class_name BuildingShapes
extends RefCounted
## Unit meshes (extents [-0.5, 0.5]^3, scaled per instance by the component's
## full size) and collision point sets for the component shapes of
## docs/PROTOCOL.md "Shape conventions". Cached; created on the main thread
## once, read-only afterwards (instances only reference their RIDs).
##
## Shape variant ids (also MultiMesh group keys):
##   0 box; 1 gable prism (kind 15); 100 + k hip roof with ridge fraction k/16
##   (kind 22); 200 + n straight stair with n steps (kind 9).

const SHAPE_BOX: int = 0
const SHAPE_PRISM: int = 1
const SHAPE_HIP_BASE: int = 100
const SHAPE_STAIR_BASE: int = 200
const HIP_STEPS: int = 16
const RISER_M: float = 0.178

static var _meshes: Dictionary = {}   # shape id -> ArrayMesh
static var _points: Dictionary = {}   # shape id -> PackedVector3Array (unit convex hull)
static var _mutex := Mutex.new()


## Shape variant for component kind [param kind] of size [param size].
static func shape_for(kind: int, size: Vector3) -> int:
	match kind:
		SimBuilding.KIND_ROOF_PITCHED:
			return SHAPE_PRISM
		SimBuilding.KIND_ROOF_HIP:
			var r: float = maxf(size.x - size.z, 0.0) / maxf(size.x, 0.001)
			return SHAPE_HIP_BASE + clampi(roundi(r * HIP_STEPS), 0, HIP_STEPS)
		SimBuilding.KIND_STAIR:
			return SHAPE_STAIR_BASE + clampi(roundi(size.y / RISER_M), 2, 40)
	return SHAPE_BOX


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
	if shape >= SHAPE_STAIR_BASE:
		# Ramp under the step nosings: walkable without step-up.
		return PackedVector3Array([Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5),
			Vector3(0.5, 0.5, -0.5), Vector3(0.5, 0.5, 0.5), Vector3(-0.5, -0.5 + 1.0 / float(shape - SHAPE_STAIR_BASE), -0.5), Vector3(-0.5, -0.5 + 1.0 / float(shape - SHAPE_STAIR_BASE), 0.5)])
	return PackedVector3Array([Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(-0.5, -0.5, 0.5),
		Vector3(-0.5, 0.5, -0.5), Vector3(0.5, 0.5, -0.5), Vector3(0.5, 0.5, 0.5), Vector3(-0.5, 0.5, 0.5)])


class Builder:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var idx := PackedInt32Array()

	## Front-facing triangle with outward normal [param nrm] (Godot: clockwise
	## seen from the front; orientation fixed automatically).
	func tri(a: Vector3, b: Vector3, c: Vector3, nrm: Vector3) -> void:
		var base: int = v.size()
		if (c - a).cross(b - a).dot(nrm) < 0.0:
			var t: Vector3 = b
			b = c
			c = t
		v.append(a); v.append(b); v.append(c)
		n.append(nrm); n.append(nrm); n.append(nrm)
		idx.append(base); idx.append(base + 1); idx.append(base + 2)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, nrm: Vector3) -> void:
		tri(a, b, c, nrm)
		tri(a, c, d, nrm)

	## Axis-aligned box from [param lo] to [param hi].
	func box(lo: Vector3, hi: Vector3) -> void:
		var x0: float = lo.x; var y0: float = lo.y; var z0: float = lo.z
		var x1: float = hi.x; var y1: float = hi.y; var z1: float = hi.z
		quad(Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.UP)
		quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN)
		quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK)
		quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.FORWARD)
		quad(Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3.RIGHT)
		quad(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3.LEFT)

	func commit() -> ArrayMesh:
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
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
	elif shape >= SHAPE_STAIR_BASE:
		var steps: int = shape - SHAPE_STAIR_BASE
		for k: int in steps:
			var x0: float = -0.5 + float(k) / steps
			var x1: float = -0.5 + float(k + 1) / steps
			b.box(Vector3(x0, -0.5, -0.5), Vector3(x1, -0.5 + float(k + 1) / steps, 0.5))
	else:
		b.box(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, 0.5, 0.5))
	return b.commit()


## Window frame (kind 20) as four bars inside the component box: returns
## [center, size] pairs in the component frame (no rotation).
static func frame_bars(size: Vector3, bar: float = 0.07) -> Array:
	var t: float = minf(bar, minf(size.x, size.y) * 0.25)
	return [
		[Vector3(0.0, size.y * 0.5 - t * 0.5, 0.0), Vector3(size.x, t, size.z)],
		[Vector3(0.0, -size.y * 0.5 + t * 0.5, 0.0), Vector3(size.x, t, size.z)],
		[Vector3(-size.x * 0.5 + t * 0.5, 0.0, 0.0), Vector3(t, size.y - 2.0 * t, size.z)],
		[Vector3(size.x * 0.5 - t * 0.5, 0.0, 0.0), Vector3(t, size.y - 2.0 * t, size.z)],
	]
