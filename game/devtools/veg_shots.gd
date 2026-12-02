class_name VegShots
extends RefCounted
## The vegetation look cameras of devtools/veg_capture.gd as plain functions,
## so other tools take the same views in the same launch (bench/scenario_run.gd
## "shots=<dir>" after its A/B; devtools/ground_capture.gd "veg_aerial",
## "veg_broadleaf_close"). Cameras depend only on the world seed and the
## core's plant list, as before.

const GRID: float = 8.0


## [pos (local), height, name] of every tree-sized instance loaded (sorted).
static func trees(w: SimWorld) -> Array:
	var out: Array = []
	var vs: VegetationSystem = w.vegetation
	for key: Vector2i in vs._chunks:
		var c: VegetationSystem.ChunkVeg = vs._chunks[key]
		var base: Vector3 = vs._chunk_origin(c)
		for i: int in c.species.size():
			if c.state[i] != 0 or not vs.species.has(c.species[i]):
				continue
			var s: VegetationSpecies = vs.species[c.species[i]]
			var h: float = s.height * c.scale[i]
			if h < 6.0:
				continue
			out.append([base + c.positions[i], h, s.name])
	# Deterministic order (dictionary order follows streaming order).
	out.sort_custom(func(a: Array, b: Array) -> bool:
		var pa: Vector3 = a[0]
		var pb: Vector3 = b[0]
		return pa.x < pb.x or (pa.x == pb.x and pa.z < pb.z))
	return out


static func grid(trees_: Array) -> Dictionary:
	var g: Dictionary = {}
	for t: Array in trees_:
		var p: Vector3 = t[0]
		var k := Vector2i(floori(p.x / GRID), floori(p.z / GRID))
		if not g.has(k):
			g[k] = []
		(g[k] as Array).append(t)
	return g


## Of 16 horizontal directions, the one with the most trees in a 60 degree
## wedge within [param r] m of [param p].
static func densest_dir(trees_: Array, p: Vector3, r: float) -> Vector3:
	var best := Vector3.FORWARD
	var best_n: int = -1
	for k: int in 16:
		var a: float = TAU * k / 16.0
		var d := Vector3(cos(a), 0.0, sin(a))
		var n: int = 0
		for o: Array in trees_:
			var v: Vector3 = (o[0] as Vector3) - p
			v.y = 0.0
			var l: float = v.length()
			if l > 3.0 and l < r and v.dot(d) > l * 0.866:
				n += 1
		if n > best_n:
			best_n = n
			best = d
	return best


## Forest cameras: [[name, eye, at], ...] (forest_interior, lod_transition).
static func forest_cameras(w: SimWorld, sp: Vector3, trees_: Array, g: Dictionary) -> Array:
	var out: Array = []
	# Forest interior: the tree (within 150 m of spawn) with the most trees
	# within 20 m; eye height, looking along the direction with most trees.
	var best: Array = []
	var best_n: int = -1
	for t: Array in trees_:
		var p: Vector3 = t[0]
		if Vector2(p.x - sp.x, p.z - sp.z).length() > 150.0:
			continue
		var n: int = 0
		for gx: int in range(-3, 3):
			for gz: int in range(-3, 3):
				n += (g.get(Vector2i(floori(p.x / GRID) + gx, floori(p.z / GRID) + gz), []) as Array).size()
		if n > best_n:
			best_n = n
			best = t
	if not best.is_empty():
		var p: Vector3 = best[0]
		var d: Vector3 = densest_dir(trees_, p, 40.0)
		var eye: Vector3 = p - d * 1.5 + d.cross(Vector3.UP) * 1.2
		eye.y = w.terrain.height_at(eye.x, eye.z) + 1.7
		out.append(["forest_interior", eye, eye + d * 20.0 + Vector3(0, 2.5, 0)])
	# LOD transition: 30 m above the spawn ground looking across the densest
	# direction (trees from ~20 m to the impostor range in view).
	var d2: Vector3 = densest_dir(trees_, sp, 250.0)
	var eye2: Vector3 = sp
	eye2.y = w.terrain.height_at(sp.x, sp.z) + 30.0
	out.append(["lod_transition", eye2, eye2 + d2 * 100.0 + Vector3(0, -22.0, 0)])
	return out


## The settlement centre (local), or [param sp].
static func town(w: SimWorld, sp: Vector3) -> Vector3:
	var t := Vector3(sp.x, sp.y, sp.z)
	var st: Variant = w.info.get("settlement")
	if st is Dictionary and (st as Dictionary).get("center") is Array:
		var c: Array = (st as Dictionary)["center"]
		t = w.world_to_local(float(c[0]), w.spawn_world[1], float(c[1]))
	return t


## Aerial: 70 m up, 200 m south-west of the settlement centre, looking at it.
static func aerial_camera(w: SimWorld, sp: Vector3) -> Array:
	var tw: Vector3 = town(w, sp)
	var eye: Vector3 = tw + Vector3(-140.0, 0.0, -140.0)
	eye.y = w.terrain.height_at(eye.x, eye.z) + 70.0
	var at: Vector3 = tw
	at.y = w.terrain.height_at(tw.x, tw.z)
	return ["aerial", eye, at]


## The tree of one of [param names] nearest to [param from] (within 700 m)
## that has an open side: no tree trunk in a 7 m wide corridor out to 1.2x
## its height. Returns [pos, height, name, open_dir] or [].
static func isolated(trees_: Array, g: Dictionary, from: Vector3, names: Array) -> Array:
	var cands: Array = []
	for t: Array in trees_:
		var p: Vector3 = t[0]
		var d: float = Vector2(p.x - from.x, p.z - from.z).length()
		if names.has(str(t[2])) and d < 700.0 and float(t[1]) > 9.0:
			cands.append([d, t])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for e: Array in cands:
		var t: Array = e[1]
		var p: Vector3 = t[0]
		var reach: float = float(t[1]) * 1.2
		for k: int in 16:
			var a: float = TAU * k / 16.0
			var d := Vector3(cos(a), 0.0, sin(a))
			if corridor_count(g, p, d, reach, 7.0) == 0:
				return [p, t[1], t[2], d]
	return []


## Trees whose trunk lies in the corridor from [param p] along [param d]
## (1..[param reach] m, half width [param half]).
static func corridor_count(g: Dictionary, p: Vector3, d: Vector3, reach: float, half: float) -> int:
	var n: int = 0
	var side: Vector3 = d.cross(Vector3.UP)
	var lo := Vector2i(floori((p.x - reach - half) / GRID), floori((p.z - reach - half) / GRID))
	var hi := Vector2i(floori((p.x + reach + half) / GRID), floori((p.z + reach + half) / GRID))
	for gx: int in range(lo.x, hi.x + 1):
		for gz: int in range(lo.y, hi.y + 1):
			for o: Variant in g.get(Vector2i(gx, gz), []):
				var r: Vector3 = (o[0] as Vector3) - p
				r.y = 0.0
				var along: float = r.dot(d)
				if along > 1.0 and along < reach and absf(r.dot(side)) < half:
					n += 1
	return n


## Camera at [param dist] x tree height from the tree [param t] (isolated()),
## on its open side, looking at [param look_h] x its height: [eye, at].
static func tree_camera(w: SimWorld, t: Array, dist: float, look_h: float) -> Array:
	var p: Vector3 = t[0]
	var h: float = t[1]
	var d: Vector3 = t[3]
	var eye: Vector3 = p + d * h * dist
	eye.y = maxf(w.terrain.height_at(eye.x, eye.z) + 1.7, p.y + h * 0.3)
	return [eye, p + Vector3(0, h * look_h, 0)]
