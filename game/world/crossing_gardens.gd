class_name CrossingGardens
extends RefCounted
## The near-field landscape around entrances, rasterised on the same worker
## and from the same building snapshot as the shelter map. These are visual
## finishes over the existing yards. No new geometry, grading or collision.
## R path, G planting bed, B apartment forecourt, A tended grass.

const REACH: float = 16.0


## Project the exterior pedestrian door toward its own street. Stop at the
## first paved sample, including a driveway if one crosses the front walk.
static func walk_length(chunks: Dictionary, door: Vector2, out: Vector2) -> float:
	var span: float = TerrainChunkData.CHUNK_SIZE_M
	for i: int in range(1, int(REACH * 2.0) + 1):
		var point: Vector2 = door + out * (0.5 * i)
		var key := Vector2i((point / span).floor())
		var data: TerrainChunkData = chunks.get(key)
		if data == null:
			return 0.0
		var q: Vector2 = point - Vector2(key) * span
		var kind: int = data.aux_at_local(q.x, q.y)
		if kind == TerrainChunkData.AUX_SIDEWALK:
			return 0.5 * i + 0.45
		if kind != TerrainChunkData.AUX_LAWN:
			return 0.0
	return 0.0


static func rasterize(houses: Array[SimBuilding], chunks: Dictionary, corner: Vector2, step: float, n: int) -> PackedByteArray:
	var pixels := PackedByteArray()
	var bounds := Rect2(corner, Vector2.ONE * (n * step)).grow(REACH + 15.0)
	for b: SimBuilding in houses:
		var center := Vector2(b.ox, b.oz)
		if not bounds.has_point(center):
			continue
		var entrance := Vector2(0, -INF)
		var front := Rect2()
		for i: int in b.count():
			var kind: int = b.kind(i)
			if kind != SimBuilding.KIND_FOUNDATION and kind != SimBuilding.KIND_DOOR:
				continue
			var p: Vector3 = b.pos(i)
			var size: Vector3 = b.size(i)
			if kind == SimBuilding.KIND_FOUNDATION:
				# The largest mass excludes garage wings and chimney pads.
				if size.x * size.z > front.get_area():
					var extent := Vector2(size.x, size.z)
					front = Rect2(Vector2(p.x, p.z) - extent * 0.5, extent)
			elif not b.is_interior(i) and p.y < 2.0 and size.x > 0.5 and size.x < 2.0 and p.z > entrance.y:
				# +Z faces the road. Ignore rear, side and vehicle doors.
				entrance = Vector2(p.x, p.z)
		if front.get_area() == 0.0 or entrance.y < 0.0:
			continue
		var forward := Vector2(sin(b.yaw), cos(b.yaw))
		var side := Vector2(forward.y, -forward.x)
		var door: Vector2 = center + side * entrance.x + forward * entrance.y
		var length: float = walk_length(chunks, door, forward)
		if length <= 0.0:
			continue
		if pixels.is_empty():
			pixels.resize(n * n * 4)
		var urban: float = smoothstep(2.0, 5.0, b.floors)
		var variation: float = float(hash(b.id) & 255) / 255.0
		var width: float = lerpf(0.73 + 0.14 * variation, 1.36, urban)
		var reach: float = maxf(absf(front.position.x - entrance.x), absf(front.end.x - entrance.x)) + 2.0
		var mid: Vector2 = door + forward * (length * 0.5)
		var ext: Vector2 = side.abs() * reach + forward.abs() * (length * 0.5 + 1.2)
		var lo := Vector2i(((mid - ext - corner) / step).floor()).maxi(0)
		var hi := Vector2i(((mid + ext - corner) / step).ceil()).mini(n)
		for z: int in range(lo.y, hi.y):
			for x: int in range(lo.x, hi.x):
				var d := corner + Vector2(x + 0.5, z + 0.5) * step - door
				var u: float = d.dot(side)
				var v: float = d.dot(forward)
				var along: float = minf(v + 0.65, length - v)
				if along < -0.45:
					continue
				var across: float = u + entrance.x
				var end: float = minf(across - front.position.x, front.end.x - across)
				var path: float = minf(along, width - absf(u))
				if end < -1.5 and path < -0.45:
					continue
				var mask: float = smoothstep(-0.3, 0.3, path)
				var yard: float = smoothstep(-1.5, 0.4, end) * smoothstep(-0.45, 0.4, along)
				var depth: float = v + entrance.y - front.end.y
				var bed: float = 1.0 - smoothstep(0.45, 0.83, absf(depth - 0.68))
				# Longer suburban gardens can carry a double herb border.
				var border: float = (1.0 - smoothstep(0.2, 0.54, absf(path + 0.6))) * smoothstep(5.0, 9.0, length)
				bed = maxf(bed, border) * yard * (1.0 - mask)
				var roll: float = cos(across * 2.35 + variation * TAU)
				var k: int = 4 * (z * n + x)
				# Max blending makes adjacent lots independent of stream order.
				pixels[k] = maxi(pixels[k], roundi(255.0 * mask))
				pixels[k + 1] = maxi(pixels[k + 1], roundi(255.0 * bed))
				pixels[k + 2] = maxi(pixels[k + 2], roundi(255.0 * yard * urban))
				pixels[k + 3] = maxi(pixels[k + 3], roundi(yard * (120.0 + 85.0 * variation + 46.0 * roll)))
	return pixels
