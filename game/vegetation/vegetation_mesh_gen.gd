class_name VegetationMeshGen
extends RefCounted
## Procedural vegetation meshes (generated at runtime, deterministic per seed).
## Each generator returns {"bark": MeshAccum, "leaves": MeshAccum, "height": float}
## for a LOD (0 = full, 1 = reduced). Leaf cards carry crown-spherical normals
## (soft, volumetric shading) and vertex colours for the wind shader.

const KIND_BROADLEAF: int = 0
const KIND_CONIFER: int = 1
const KIND_BUSH: int = 2
const KIND_GRASS: int = 3


static func generate(kind: int, lod: int, seed: int) -> Dictionary:
	match kind:
		KIND_BROADLEAF:
			return broadleaf(lod, seed)
		KIND_CONIFER:
			return conifer(lod, seed)
		KIND_BUSH:
			return bush(lod, seed)
		_:
			return grass_cards(seed)


static func _rng(seed: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	return r


## Broadleaf tree (~13 m): curved trunk, primary + secondary branches, leaf cards at twig ends.
static func broadleaf(lod: int, seed: int) -> Dictionary:
	var r := _rng(seed)
	var bark := MeshAccum.new()
	var leaves := MeshAccum.new()
	var h: float = 13.0
	var trunk_top: float = h * 0.55
	var sides: int = 9 if lod == 0 else 5
	var segs: int = 7 if lod == 0 else 3
	var lean := Vector3(r.randf_range(-0.4, 0.4), 0.0, r.randf_range(-0.4, 0.4))
	var tp := PackedVector3Array()
	var tr := PackedFloat32Array()
	var tw := PackedFloat32Array()
	for i: int in segs + 1:
		var t: float = float(i) / segs
		var y: float = t * trunk_top
		tp.append(lean * t * t + Vector3(sin(t * 5.0 + seed) * 0.08, y, cos(t * 4.0 + seed) * 0.08))
		# Root flare at the base.
		tr.append(lerpf(0.32, 0.17, t) + 0.12 * exp(-y * 4.0))
		tw.append(t * 0.35)
	bark.add_tube(tp, tr, sides, tw, r.randf(), 0.5)
	var crown_c := Vector3(lean.x, h * 0.66, lean.z)
	var crown_r := Vector3(4.6, 4.0, 4.6)
	var primaries: int = 7 if lod == 0 else 5
	var card_half: float = 0.75 if lod == 0 else 1.25
	var cards_per_branch: int = 34 if lod == 0 else 16
	for b: int in primaries:
		var yaw: float = TAU * (float(b) + r.randf_range(-0.3, 0.3)) / primaries
		var pitch: float = deg_to_rad(r.randf_range(30.0, 58.0))
		var start_t: float = r.randf_range(0.6, 1.0)
		var start: Vector3 = tp[int(start_t * segs)]
		var dir := Vector3(cos(yaw) * cos(pitch), sin(pitch), sin(yaw) * cos(pitch))
		var length: float = r.randf_range(4.2, 5.6)
		var bp := PackedVector3Array()
		var br := PackedFloat32Array()
		var bw := PackedFloat32Array()
		var bsegs: int = 4 if lod == 0 else 2
		var phase: float = r.randf()
		for i: int in bsegs + 1:
			var t: float = float(i) / bsegs
			var droop := Vector3(0.0, -t * t * 0.8, 0.0)
			bp.append(start + dir * length * t + droop)
			br.append(lerpf(0.11, 0.025, t))
			bw.append(0.35 + t * 0.65)
		bark.add_tube(bp, br, 5 if lod == 0 else 3, bw, phase, 0.8)
		# Secondary branches (LOD0) and leaf clusters along the outer half.
		var sec: int = 3 if lod == 0 else 0
		for s: int in sec:
			var st: float = r.randf_range(0.4, 0.8)
			var sp: Vector3 = bp[0].lerp(bp[bsegs], st)
			var sd: Vector3 = (dir + Vector3(r.randf_range(-0.8, 0.8), r.randf_range(0.0, 0.6), r.randf_range(-0.8, 0.8))).normalized()
			var sl: float = r.randf_range(1.2, 2.2)
			bark.add_tube(PackedVector3Array([sp, sp + sd * sl]), PackedFloat32Array([0.04, 0.012]), 3, PackedFloat32Array([0.6, 1.0]), phase, 0.8)
		for c: int in cards_per_branch:
			var t: float = r.randf_range(0.35, 1.15)
			var base_p: Vector3 = bp[0].lerp(bp[bsegs], minf(t, 1.0))
			var p: Vector3 = base_p + Vector3(r.randf_range(-1.6, 1.6), r.randf_range(-0.9, 1.4), r.randf_range(-1.6, 1.6))
			_leaf_card(leaves, r, p, crown_c, crown_r, card_half, phase)
	# Fill cards inside the crown volume so it reads as a mass.
	var fill: int = 60 if lod == 0 else 22
	for i: int in fill:
		var u := Vector3(r.randf_range(-1, 1), r.randf_range(-1, 1), r.randf_range(-1, 1))
		if u.length() > 1.0:
			u = u.normalized() * r.randf()
		_leaf_card(leaves, r, crown_c + u * crown_r * 0.85, crown_c, crown_r, card_half * 1.1, r.randf())
	return {"bark": bark, "leaves": leaves, "height": h, "trunk_radius": 0.3, "trunk_height": trunk_top}


static func _leaf_card(acc: MeshAccum, r: RandomNumberGenerator, p: Vector3, crown_c: Vector3, crown_r: Vector3, half: float, phase: float) -> void:
	var rel: Vector3 = (p - crown_c) / crown_r
	var n: Vector3 = rel.normalized() if rel.length() > 0.01 else Vector3.UP
	n = (n + Vector3.UP * 0.35).normalized()
	var axis := Vector3(r.randf_range(-1, 1), r.randf_range(-1, 1), r.randf_range(-1, 1)).normalized()
	var u: Vector3 = axis.cross(n).normalized()
	if u.length() < 0.1:
		u = Vector3.RIGHT
	var v: Vector3 = n.cross(u).normalized()
	# Tilt the card towards the outward normal so it is not edge-on.
	var face_n: Vector3 = u.cross(v).normalized()
	var s: float = half * r.randf_range(0.8, 1.2)
	var depth: float = clampf(rel.length(), 0.0, 1.0)
	var ao: float = lerpf(0.45, 1.0, depth) * clampf(0.6 + rel.y * 0.4, 0.4, 1.0)
	var sway: float = clampf(0.5 + depth * 0.5, 0.0, 1.0)
	var col := Color(sway, 1.0, phase, ao)
	acc.add_card(p, u * s, v * s, (n * 0.8 + face_n * 0.2).normalized(), col)


## Conifer (~16 m spruce): straight trunk, whorls of drooping frond cards forming a cone.
static func conifer(lod: int, seed: int) -> Dictionary:
	var r := _rng(seed)
	var bark := MeshAccum.new()
	var leaves := MeshAccum.new()
	var h: float = 16.0
	var sides: int = 8 if lod == 0 else 5
	var tp := PackedVector3Array()
	var tr := PackedFloat32Array()
	var tw := PackedFloat32Array()
	var segs: int = 6 if lod == 0 else 2
	for i: int in segs + 1:
		var t: float = float(i) / segs
		tp.append(Vector3(0.0, t * h, 0.0))
		tr.append(lerpf(0.3, 0.03, t) + 0.1 * exp(-t * h * 3.0))
		tw.append(t * t * 0.5)
	bark.add_tube(tp, tr, sides, tw, r.randf(), 0.4)
	var whorls: int = 22 if lod == 0 else 11
	var per: int = 7 if lod == 0 else 5
	var crown_c := Vector3(0.0, h * 0.45, 0.0)
	for w: int in whorls:
		var t: float = lerpf(0.12, 0.98, float(w) / float(whorls - 1))
		var y: float = t * h
		var radius: float = lerpf(3.4, 0.35, pow(t, 0.95))
		var twist: float = r.randf() * TAU
		for b: int in per:
			var yaw: float = twist + TAU * float(b) / per + r.randf_range(-0.2, 0.2)
			var out := Vector3(cos(yaw), 0.0, sin(yaw))
			var droop: float = lerpf(-0.35, 0.15, t) + r.randf_range(-0.1, 0.1)
			var dir: Vector3 = (out + Vector3(0.0, droop, 0.0)).normalized()
			var len: float = radius * r.randf_range(0.85, 1.1)
			var mid: Vector3 = Vector3(0.0, y, 0.0) + dir * len * 0.5
			var side: Vector3 = dir.cross(Vector3.UP).normalized()
			var width: float = lerpf(0.75, 0.35, t) * (1.0 if lod == 0 else 1.3)
			var n: Vector3 = (mid - crown_c).normalized()
			n = (n + Vector3.UP * 0.5).normalized()
			var phase: float = r.randf()
			var ao: float = lerpf(0.5, 1.0, t)
			var col := Color(0.4 + t * 0.4, 1.0, phase, ao)
			# Frond: horizontal card plus a tilted one for volume (LOD0).
			leaves.add_card(mid, dir * len * 0.55, side * width, n, col)
			if lod == 0:
				var tilt: Vector3 = (side + Vector3.UP * 0.8).normalized()
				leaves.add_card(mid + Vector3(0, 0.05, 0), dir * len * 0.5, tilt * width * 0.7, n, col)
	return {"bark": bark, "leaves": leaves, "height": h, "trunk_radius": 0.33, "trunk_height": h * 0.8}


## Bush (~1.8 m): a few stems and a dense ellipsoid of leaf cards.
static func bush(lod: int, seed: int) -> Dictionary:
	var r := _rng(seed)
	var bark := MeshAccum.new()
	var leaves := MeshAccum.new()
	var stems: int = 4 if lod == 0 else 2
	var crown_c := Vector3(0.0, 0.95, 0.0)
	var crown_r := Vector3(1.3, 0.95, 1.3)
	for s: int in stems:
		var d := Vector3(r.randf_range(-0.5, 0.5), 1.0, r.randf_range(-0.5, 0.5)).normalized()
		bark.add_tube(PackedVector3Array([Vector3.ZERO, d * 1.3]), PackedFloat32Array([0.035, 0.012]), 4, PackedFloat32Array([0.0, 0.8]), r.randf(), 1.0)
	var cards: int = 90 if lod == 0 else 34
	for i: int in cards:
		var u := Vector3(r.randf_range(-1, 1), r.randf_range(-0.7, 1), r.randf_range(-1, 1))
		if u.length() > 1.0:
			u = u.normalized() * sqrt(r.randf())
		_leaf_card(leaves, r, crown_c + u * crown_r, crown_c, crown_r, 0.42 if lod == 0 else 0.62, r.randf())
	return {"bark": bark, "leaves": leaves, "height": 1.9, "trunk_radius": 0.0, "trunk_height": 0.0}


## Grass clump as three crossed alpha-tested cards (textured blades): 6 tris
## for ~50 blades, so dense ground cover stays cheap. Normals lean up so the
## clump shades like the ground it grows from.
static func grass_cards(seed: int, width: float = 0.55, height: float = 0.5) -> Dictionary:
	var r := _rng(seed)
	var acc := MeshAccum.new()
	for i: int in 3:
		var yaw: float = PI * float(i) / 3.0 + r.randf_range(-0.2, 0.2)
		var ax := Vector3(cos(yaw), 0.0, sin(yaw))
		var fn: Vector3 = ax.cross(Vector3.UP)
		var n: Vector3 = (Vector3.UP * 0.75 + fn * 0.25).normalized()
		var hw: float = width * 0.5
		var base: int = acc.vcount()
		acc.add_vertex(-ax * hw, n, Vector2(0, 1), Color(0.0, 0.0, r.randf(), 0.6))
		acc.add_vertex(ax * hw, n, Vector2(1, 1), Color(0.0, 0.0, r.randf(), 0.6))
		acc.add_vertex(ax * hw + Vector3(0, height, 0), n, Vector2(1, 0), Color(1.0, 1.0, r.randf(), 1.0))
		acc.add_vertex(-ax * hw + Vector3(0, height, 0), n, Vector2(0, 0), Color(1.0, 1.0, r.randf(), 1.0))
		acc.add_tri(base, base + 2, base + 1)
		acc.add_tri(base, base + 3, base + 2)
	return {"bark": MeshAccum.new(), "leaves": acc, "height": height, "trunk_radius": 0.0, "trunk_height": 0.0}


## Grass tuft: curved blades fanning out (geometry only, no textures).
static func grass_tuft(seed: int, blades: int = 9) -> Dictionary:
	var r := _rng(seed)
	var acc := MeshAccum.new()
	for b: int in blades:
		var yaw: float = r.randf() * TAU
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		var base := dir * r.randf_range(0.0, 0.09)
		var height: float = r.randf_range(0.28, 0.6)
		var lean: float = r.randf_range(0.1, 0.45)
		var width: float = r.randf_range(0.012, 0.022)
		var side: Vector3 = dir.cross(Vector3.UP).normalized()
		var phase: float = r.randf()
		var segs: int = 3
		var prev_l: int = -1
		var prev_r: int = -1
		for i: int in segs + 1:
			var t: float = float(i) / segs
			var p: Vector3 = base + dir * lean * t * t * height + Vector3(0.0, t * height, 0.0)
			var w: float = width * (1.0 - t * 0.85)
			var n: Vector3 = (Vector3.UP * 0.7 + dir * -0.3 + side * 0.0).normalized()
			var col := Color(t, t, phase, 1.0)
			var il: int = acc.add_vertex(p - side * w, n, Vector2(0.0, 1.0 - t), col)
			var ir: int = acc.add_vertex(p + side * w, n, Vector2(1.0, 1.0 - t), col)
			if prev_l >= 0:
				acc.add_tri(prev_l, il, ir)
				acc.add_tri(prev_l, ir, prev_r)
			prev_l = il
			prev_r = ir
	return {"bark": MeshAccum.new(), "leaves": acc, "height": 0.6, "trunk_radius": 0.0, "trunk_height": 0.0}
