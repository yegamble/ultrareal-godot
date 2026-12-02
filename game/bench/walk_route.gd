class_name WalkRoute
extends RefCounted
## A reproducible walk through the neighbourhood for benchmarks and the
## frame-time guard: walkway routes from the core (GetRoute 0x0F) from the
## start to the corners of a square around the settlement centre and around
## it. The polyline depends only on the world (seed); the walker's position is
## a function of the distance walked.

## World positions (x, y, z per point; y = walkway height).
var points := PackedFloat64Array()
## Polyline length (m) of [member points] and the sum of the core's leg lengths.
var length_m: float = 0.0
var core_length_m: float = 0.0
## Legs the core could not route (a corner without a walkway within 50 m,
## pulled in towards the centre twice before giving up).
var failed_legs: int = 0
var _cum := PackedFloat64Array()


## Asks the core for the legs; [param side_m] is the side of the square.
static func fetch(client: SimClient, start_x: float, start_z: float, centre_x: float, centre_z: float, side_m: float = 240.0) -> WalkRoute:
	var r := WalkRoute.new()
	var h: float = side_m * 0.5
	var corners: Array[Vector2] = [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h), Vector2(-h, -h)]
	var cur := Vector2(start_x, start_z)
	for c: Vector2 in corners:
		var got: Dictionary = {}
		for f: float in [1.0, 0.75, 0.5]:
			var to := Vector2(centre_x + c.x * f, centre_z + c.y * f)
			var m: Dictionary = await client.wait_reply(client.get_route(cur.x, cur.y, to.x, to.y), 10000)
			if bool(m.get("ok", false)):
				got = m
				break
		if got.is_empty():
			r.failed_legs += 1
			continue
		var pts: PackedFloat64Array = got["points"]
		for i: int in pts.size() / 3:
			r._add(pts[i * 3], pts[i * 3 + 1], pts[i * 3 + 2])
		cur = Vector2(pts[pts.size() - 3], pts[pts.size() - 1])
		r.core_length_m += float(got.get("length_m", 0.0))
	return r


func _add(x: float, y: float, z: float) -> void:
	var n: int = points.size() / 3
	if n > 0:
		var d: float = Vector3(x - points[n * 3 - 3], y - points[n * 3 - 2], z - points[n * 3 - 1]).length()
		if d < 0.05:
			return
		length_m += d
	points.append_array(PackedFloat64Array([x, y, z]))
	_cum.append(length_m)


func size() -> int:
	return points.size() / 3


## World position at walked distance [param d] (wraps around the loop).
func at(d: float) -> PackedFloat64Array:
	var n: int = size()
	if n == 0:
		return PackedFloat64Array([0.0, 0.0, 0.0])
	if n == 1 or length_m <= 0.0:
		return points.slice(0, 3)
	d = fposmod(d, length_m)
	var i: int = _cum.bsearch(d, true)
	i = clampi(i, 1, n - 1)
	var l0: float = _cum[i - 1]
	var t: float = clampf((d - l0) / maxf(_cum[i] - l0, 1e-9), 0.0, 1.0)
	var o: int = (i - 1) * 3
	return PackedFloat64Array([lerpf(points[o], points[o + 3], t), lerpf(points[o + 1], points[o + 4], t), lerpf(points[o + 2], points[o + 5], t)])
