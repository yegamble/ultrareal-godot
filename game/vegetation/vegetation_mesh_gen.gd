class_name VegetationMeshGen
extends RefCounted
## Procedural vegetation meshes (generated at runtime, deterministic per seed).
##
## Trees and bushes: a skeleton (trunk, limbs, and the attachment points of
## foliage cards) is built once from the form parameters and the seed; each
## LOD is then built from that one skeleton, so LOD0 and LOD1 share their
## shape. Foliage cards are cut to the outline of photo-scanned atlas sprites
## (VegetationAssets: spruce fronds, pine tufts, oak / birch leaf sprays) at
## real size: a card's length is in metres and its leaves or needles keep
## their real size. Bark tubes have UVs in metres (whole texture tiles around
## the circumference). LOD1 keeps every n-th card, scaled up about its centre,
## and the main limbs only.
##
## [method build] returns {"bark": MeshAccum, "leaves": MeshAccum, "height",
## "trunk_radius", "trunk_height", "crown_c", "crown_r", "cards", "card_min",
## "card_max", "atlas"}; both accumulators carry tangents and UV2 (part flag).

const KIND_BROADLEAF: int = 0
const KIND_CONIFER: int = 1
const KIND_BUSH: int = 2
const KIND_GRASS: int = 3
## Card types (skeleton cards[6]): a whole-branch sprite or a twig sprite.
const CARD_BRANCH: int = 0
const CARD_TWIG: int = 1

## Tree forms. Heights are the core species' nominal heights (core/veg
## species.go) so a nominal instance is drawn at scale 1 and its cards keep
## their real size.
static func form(name: String) -> Dictionary:
	match name:
		"oak":
			return {"gen": "broadleaf", "atlas": "oak_leaves", "bark": "oak_bark", "height": 22.0, "clear": 0.3, "leader": 0.78,
				"r0": 0.42, "crown_r": 5.6, "primaries": 12, "pitch": Vector2(32.0, 68.0), "droop": 0.15, "reach": Vector2(0.75, 1.05),
				"secondaries": 7, "sec_len": 0.55, "per_sec": 4, "per_prim": 3, "card_len": Vector2(0.8, 1.05), "hang": 0.0,
				"branch_len": Vector2(1.9, 2.7), "branch_per_prim": 4, "lod1_branch_scale": 1.45, "lod1_branch_every": 2, "branch_per_sec": 2,
				"lod1_every": 4, "lod1_scale": 1.9, "crown_w": 0.7}
		"birch":
			return {"gen": "broadleaf", "atlas": "birch_leaves", "bark": "oak_bark", "height": 18.0, "clear": 0.28, "leader": 0.97,
				"r0": 0.2, "crown_r": 3.2, "primaries": 18, "pitch": Vector2(38.0, 62.0), "droop": 0.55, "reach": Vector2(0.7, 1.0),
				"secondaries": 4, "sec_len": 0.55, "per_sec": 2, "per_prim": 2, "card_len": Vector2(0.6, 0.8), "hang": 0.65,
				"branch_len": Vector2(1.5, 2.1), "branch_per_prim": 3, "lod1_branch_scale": 1.45, "lod1_branch_every": 2, "branch_per_sec": 1,
				"lod1_every": 4, "lod1_scale": 1.9, "crown_w": 0.65}
		"spruce":
			return {"gen": "spruce", "atlas": "spruce_fronds", "bark": "pine_bark", "height": 30.0, "clear": 0.1, "r0": 0.38,
				"crown_r": 3.6, "whorl_dz": 0.9, "per_whorl": 6, "frond_step": 1.6, "cross_branch": false, "limb_sides": 3, "lod1_limbs": false, "card_len": Vector2(0.6, 0.85), "hang_frac": 0.45,
				"branch_len": Vector2(1.5, 2.1), "lod1_every": 4, "lod1_scale": 1.7, "lod1_branch_scale": 1.4, "lod1_branch_every": 2, "crown_w": 0.6}
		"pine":
			return {"gen": "pine", "atlas": "pine_tufts", "bark": "pine_bark", "height": 24.0, "clear": 0.56, "r0": 0.34,
				"crown_r": 3.6, "whorl_dz": 0.75, "per_whorl": 5, "limb_sides": 4, "card_len": Vector2(0.8, 1.1), "branch_len": Vector2(1.6, 2.3),
				"lod1_every": 3, "lod1_scale": 1.6, "lod1_branch_scale": 1.2, "lod1_limbs": false, "crown_w": 0.6}
		"hazel":
			return {"gen": "bush", "atlas": "birch_leaves", "bark": "oak_bark", "height": 3.6, "stems": 8, "card_len": Vector2(0.75, 1.0),
				"branch_len": Vector2(1.4, 1.9), "lod1_branch_scale": 1.15,
				"lod1_every": 3, "lod1_scale": 1.6, "crown_w": 0.75}
	return {}


## Tree / bush meshes of [param f] (see [method form]) for [param lod].
static func build(f: Dictionary, lod: int, seed: int) -> Dictionary:
	var sk: Dictionary = skeleton(f, seed)
	return build_from(sk, f, lod)


## The LOD-independent skeleton: {"limbs": [[points, radii, sway, phase,
## level]], "cards": [[base, up, face, length, sway, phase, sprite, rnd,
## lod1]], plus "height", "trunk_radius", "trunk_height"}.
static func skeleton(f: Dictionary, seed: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	match str(f.get("gen", "")):
		"broadleaf":
			return _broadleaf(f, r)
		"spruce":
			return _spruce(f, r)
		"pine":
			return _pine(f, r)
		"bush":
			return _bush(f, r)
	return {}


static func build_from(sk: Dictionary, f: Dictionary, lod: int) -> Dictionary:
	var bark := MeshAccum.new()
	bark.extra = true
	var leaves := MeshAccum.new()
	leaves.extra = true
	var sprites: Array[Dictionary] = VegetationAssets.sprites(str(f["atlas"]))
	var tile_u: float = VegetationAssets.bark_tile_m(str(f["bark"])).x
	# Crown frame (normals, AO) from the card bases.
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for c: Array in sk["cards"]:
		lo = lo.min(c[0])
		hi = hi.max(c[0])
	var crown_c: Vector3 = (lo + hi) * 0.5
	var crown_r: Vector3 = ((hi - lo) * 0.5).max(Vector3(0.8, 0.8, 0.8))
	for l: Array in sk["limbs"]:
		var level: int = l[4]
		if lod == 1 and (level > 1 or (level == 1 and not bool(f.get("lod1_limbs", true)))):
			continue
		var pts: PackedVector3Array = l[0]
		var rad: PackedFloat32Array = l[1]
		var sw: PackedFloat32Array = l[2]
		if lod == 1 and pts.size() > 3:
			# Every other ring (keep both ends).
			var p2 := PackedVector3Array()
			var r2 := PackedFloat32Array()
			var s2 := PackedFloat32Array()
			for i: int in pts.size():
				if i % 2 == 0 or i == pts.size() - 1:
					p2.append(pts[i])
					r2.append(rad[i])
					s2.append(sw[i])
			pts = p2
			rad = r2
			sw = s2
		var sides: int
		if level == 0:
			sides = 10 if lod == 0 else 6
		elif level == 1:
			sides = int(f.get("limb_sides", 5)) if lod == 0 else 3
		else:
			sides = 3
		var ao := PackedFloat32Array()
		for p: Vector3 in pts:
			ao.append(_ao(p, crown_c, crown_r) if level > 0 else clampf(0.55 + p.y / maxf(crown_c.y, 1.0) * 0.45, 0.55, 1.0))
		bark.add_bark_tube(pts, rad, sides, sw, float(l[3]), tile_u, ao)
	var n_cards: int = 0
	var cmin: float = INF
	var cmax: float = 0.0
	var every: int = int(f.get("lod1_every", 3))
	var grow: float = float(f.get("lod1_scale", 1.8))
	var crown_w: float = float(f.get("crown_w", 0.7))
	var grow_b: float = float(f.get("lod1_branch_scale", 1.2))
	var b_every: int = int(f.get("lod1_branch_every", 1))
	var cross: bool = bool(f.get("cross_branch", true))
	var by_kind: Array = [[], []]   # 0 branch sprites, 1 twig sprites
	for sp: Dictionary in sprites:
		(by_kind[0 if sp["kind"] == "branch" else 1] as Array).append(sp)
	for c: Array in sk["cards"]:
		var base: Vector3 = c[0]
		var up: Vector3 = c[1]
		var length: float = c[3]
		var type: int = c[6]
		if lod == 1:
			var g: float = grow_b
			if type == CARD_BRANCH and int(c[8]) % b_every != 0:
				continue
			if type == CARD_TWIG:
				if int(c[8]) % every != 0:
					continue
				g = grow
			# Grown about the card centre so the crown keeps its size.
			base -= up * length * (g - 1.0) * 0.5
			length *= g
		var rnd: float = c[7]
		var list: Array = by_kind[type] if not (by_kind[type] as Array).is_empty() else sprites
		var spr: Dictionary = list[int(rnd * 997.0) % list.size()]
		var col := Color(float(c[4]), 1.0, float(c[5]), _ao(base + up * length * 0.5, crown_c, crown_r))
		leaves.add_sprite_card(spr, base, up, c[2], length, crown_c, crown_r, crown_w, col, rnd, fmod(rnd * 13.0, 1.0) > 0.5)
		if type == CARD_BRANCH and lod == 0 and cross:
			# A crossing second card (turned ~75 degrees about the branch axis)
			# so a branch reads from the side as well as from above.
			var face2: Vector3 = (c[2] as Vector3).rotated(up.normalized(), deg_to_rad(75.0 if rnd < 0.5 else -75.0))
			var spr2: Dictionary = list[(int(rnd * 997.0) + 1) % list.size()]
			leaves.add_sprite_card(spr2, base, up, face2, length * 0.85, crown_c, crown_r, crown_w, col, fmod(rnd * 7.0, 1.0), fmod(rnd * 29.0, 1.0) > 0.5)
			n_cards += 1
		n_cards += 1
		cmin = minf(cmin, length)
		cmax = maxf(cmax, length)
	return {"bark": bark, "leaves": leaves, "height": sk["height"], "trunk_radius": sk["trunk_radius"], "trunk_height": sk["trunk_height"],
		"crown_c": crown_c, "crown_r": crown_r, "cards": n_cards, "card_min": cmin, "card_max": cmax, "atlas": f["atlas"]}


## Baked crown occlusion: darker deep inside and low in the crown.
static func _ao(p: Vector3, c: Vector3, r: Vector3) -> float:
	var rel: Vector3 = (p - c) / r
	return lerpf(0.42, 1.0, clampf(rel.length(), 0.0, 1.0)) * clampf(0.7 + rel.y * 0.3, 0.45, 1.0)


static func _limb(pts: PackedVector3Array, radii: PackedFloat32Array, sway: PackedFloat32Array, phase: float, level: int) -> Array:
	return [pts, radii, sway, phase, level]


## Point and direction at [param u] (0..1) along a polyline.
static func _at(pts: PackedVector3Array, u: float) -> Array:
	var n: int = pts.size() - 1
	var f: float = clampf(u, 0.0, 1.0) * n
	var k: int = mini(int(f), n - 1)
	var t: float = f - k
	return [pts[k].lerp(pts[k + 1], t), (pts[k + 1] - pts[k]).normalized()]


static func _rand_dir(r: RandomNumberGenerator) -> Vector3:
	return Vector3(r.randf_range(-1, 1), r.randf_range(-1, 1), r.randf_range(-1, 1))


## Trunk polyline from the ground to [param top] with a sinuous lean and a
## root flare; radius tapers from [param r0].
static func _trunk(r: RandomNumberGenerator, top: float, r0: float, segs: int, lean_amt: float, taper: float) -> Array:
	var lean := Vector3(r.randf_range(-lean_amt, lean_amt), 0.0, r.randf_range(-lean_amt, lean_amt))
	var ph: float = r.randf() * TAU
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	var sw := PackedFloat32Array()
	for i: int in segs + 1:
		var t: float = float(i) / segs
		var y: float = t * top
		pts.append(lean * t * t + Vector3(sin(t * 5.0 + ph) * 0.06, y, cos(t * 4.0 + ph) * 0.06))
		rad.append(maxf(r0 * (1.0 - taper * t) + r0 * 0.45 * exp(-y * 2.5), 0.02))
		sw.append(t * 0.35)
	return [pts, rad, sw]


static func _trunk_at(tr: Array, y: float) -> Array:
	var pts: PackedVector3Array = tr[0]
	var rad: PackedFloat32Array = tr[1]
	var top: float = pts[pts.size() - 1].y
	var u: float = clampf(y / maxf(top, 0.01), 0.0, 1.0)
	var a: Array = _at(pts, u)
	var n: int = rad.size() - 1
	var f: float = u * n
	var k: int = mini(int(f), n - 1)
	return [a[0], lerpf(rad[k], rad[k + 1], f - k)]


## A curved limb from [param start] along [param dir] bending down by
## [param droop] (0..1, gravity) and up at the tip by [param curl].
static func _branch(start: Vector3, dir: Vector3, length: float, segs: int, droop: float, curl: float, r_base: float, r_tip: float, sway0: float) -> Array:
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	var sw := PackedFloat32Array()
	var p: Vector3 = start
	var d: Vector3 = dir.normalized()
	pts.append(p)
	rad.append(r_base)
	sw.append(sway0)
	for i: int in segs:
		var t: float = float(i + 1) / segs
		d = (d + Vector3(0.0, -droop * 0.9 * t + curl * t * t, 0.0)).normalized()
		p += d * length / segs
		pts.append(p)
		rad.append(lerpf(r_base, r_tip, t))
		sw.append(lerpf(sway0, 1.0, t))
	return [pts, rad, sw]


# --- broadleaf (oak, birch) ------------------------------------------------------------

static func _broadleaf(f: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var H: float = f["height"]
	var R: float = f["crown_r"]
	var y0: float = H * float(f["clear"])
	var limbs: Array = []
	var cards: Array = []
	var tr: Array = _trunk(r, H * float(f["leader"]), float(f["r0"]), 9, 0.35, 0.88)
	limbs.append(_limb(tr[0], tr[1], tr[2], r.randf(), 0))
	var cc := Vector3(0.0, (y0 + H) * 0.5, 0.0)
	var ch: float = (H - y0) * 0.5
	var n_p: int = f["primaries"]
	var hang: float = f["hang"]
	var card_i: int = 0
	var pitch: Vector2 = f["pitch"]
	var reach: Vector2 = f["reach"]
	var card_len: Vector2 = f["card_len"]
	for i: int in n_p:
		var y: float = lerpf(y0 + 0.4, H * 0.86, (float(i) + r.randf_range(0.1, 0.9)) / n_p)
		var at: Array = _trunk_at(tr, y)
		var yaw: float = float(i) * 2.39996 + r.randf_range(-0.35, 0.35)
		var hrel: float = (y - y0) / maxf(H - y0, 1.0)
		var pt: float = deg_to_rad(lerpf(pitch.x, pitch.y, hrel) + r.randf_range(-8.0, 8.0))
		var dir := Vector3(cos(yaw) * cos(pt), sin(pt), sin(yaw) * cos(pt))
		var env: float = sqrt(maxf(0.0, 1.0 - pow((y - cc.y) / ch, 2.0)))
		var length: float = R * lerpf(reach.x, reach.y, env) * r.randf_range(0.85, 1.1) + 0.6
		var phase: float = r.randf()
		var rb: float = float(at[1]) * 0.62
		var b: Array = _branch(at[0], dir, length, 5, float(f["droop"]), 0.1, rb, 0.03, 0.3)
		limbs.append(_limb(b[0], b[1], b[2], phase, 1))
		var bp: PackedVector3Array = b[0]
		# Secondary limbs with leaf sprays along their outer part.
		for s: int in int(f["secondaries"]):
			var u: float = lerpf(0.28, 0.92, (float(s) + r.randf_range(0.0, 0.8)) / float(f["secondaries"]))
			var a: Array = _at(bp, u)
			var side: Vector3 = (a[1] as Vector3).cross(Vector3.UP).normalized() * (1.0 if s % 2 == 0 else -1.0)
			var sd: Vector3 = ((a[1] as Vector3) + side * r.randf_range(0.5, 1.1) + Vector3(0.0, r.randf_range(-0.1, 0.5), 0.0)).normalized()
			var sl: float = length * float(f["sec_len"]) * (1.1 - 0.55 * u) * r.randf_range(0.8, 1.15)
			var sb: Array = _branch(a[0], sd, sl, 1, float(f["droop"]) * 1.3, 0.05, maxf(rb * (1.0 - u) * 0.55, 0.018), 0.01, lerpf(0.3, 1.0, u))
			limbs.append(_limb(sb[0], sb[1], sb[2], phase, 2))
			var blen: Vector2 = f["branch_len"]
			for q: int in int(f.get("branch_per_sec", 1)):
				var sq: Array = _at(sb[0], 0.45 * q)
				cards.append(_spray_card(r, sq[0], sd, cc, hang * 0.6, blen, lerpf(0.3, 1.0, u), phase, card_i, CARD_BRANCH))
				card_i += 1
			for k: int in int(f["per_sec"]):
				var v: float = lerpf(0.3, 1.0, (float(k) + r.randf_range(0.2, 0.9)) / float(f["per_sec"]))
				var sa: Array = _at(sb[0], v)
				cards.append(_spray_card(r, sa[0], sa[1], cc, hang, card_len, (sb[2] as PackedFloat32Array)[mini(int(v * 2.0), 2)], phase, card_i))
				card_i += 1
		# Branch sprays and twig sprays on the primary itself (inner foliage and the tip).
		for k: int in int(f["branch_per_prim"]):
			var v: float = lerpf(0.3, 0.75, (float(k) + r.randf_range(0.2, 0.8)) / float(f["branch_per_prim"]))
			var pa: Array = _at(bp, v)
			cards.append(_spray_card(r, pa[0], pa[1], cc, hang * 0.6, f["branch_len"], lerpf(0.3, 1.0, v), phase, card_i, CARD_BRANCH))
			card_i += 1
		for k: int in int(f["per_prim"]):
			var v: float = lerpf(0.35, 1.0, (float(k) + r.randf_range(0.3, 1.0)) / float(f["per_prim"]))
			var pa: Array = _at(bp, v)
			cards.append(_spray_card(r, pa[0], pa[1], cc, hang, card_len, lerpf(0.3, 1.0, v), phase, card_i))
			card_i += 1
	return {"limbs": limbs, "cards": cards, "height": H, "trunk_radius": float(f["r0"]), "trunk_height": y0 + 1.0}


## One leaf spray card at a twig point: pointing outwards (up and away from
## the crown centre, along the twig), facing outwards; [param hang] turns it
## towards hanging down (birch).
static func _spray_card(r: RandomNumberGenerator, p: Vector3, twig: Vector3, cc: Vector3, hang: float, len_range: Vector2, sway: float, phase: float, idx: int, type: int = CARD_TWIG) -> Array:
	var out: Vector3 = p - cc
	out.y *= 0.5
	out = out.normalized() if out.length_squared() > 1e-4 else Vector3.UP
	# Twig sprays scatter around their twig point (clumps); branch sprays follow the limb.
	var spread: float = 0.45 if type == CARD_BRANCH else 0.95
	var up: Vector3 = (twig * 0.8 + out * 0.6 + Vector3.UP * 0.35 + _rand_dir(r) * spread).normalized()
	if hang > 0.0:
		var down: Vector3 = (Vector3.DOWN + out * 0.55 + _rand_dir(r) * 0.3).normalized()
		up = up.lerp(down, hang * r.randf_range(0.6, 1.0)).normalized()
	# Facing mostly up (leaves turn to the light), rolled about the twig;
	# the crossing card of a branch covers the side view.
	var side: Vector3 = up.cross(Vector3.UP)
	side = side.normalized() if side.length_squared() > 1e-4 else Vector3.RIGHT
	var face: Vector3 = (Vector3.UP + side * r.randf_range(-0.7, 0.7) + out * 0.25 + _rand_dir(r) * 0.2).normalized()
	if absf(up.y) > 0.7:
		face = (out + side * r.randf_range(-0.7, 0.7) + _rand_dir(r) * 0.2).normalized()   # hanging: face outwards
	if type == CARD_BRANCH:
		up = (twig * 1.2 + up * 0.4).normalized()
	return [p, up, face, r.randf_range(len_range.x, len_range.y), sway, phase, type, r.randf(), idx]


# --- conifers ------------------------------------------------------------------------

## Spruce: straight trunk to the top, whorls of drooping limbs with
## upturned tips; fronds along each limb (flat and fanned out to the sides,
## some hanging below the limb), one at the tip.
static func _spruce(f: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var H: float = f["height"]
	var limbs: Array = []
	var cards: Array = []
	var tr: Array = _trunk(r, H, float(f["r0"]), 7, 0.15, 0.96)
	limbs.append(_limb(tr[0], tr[1], tr[2], r.randf(), 0))
	var y0: float = H * float(f["clear"])
	var dz: float = f["whorl_dz"]
	var n_w: int = int((H - 0.4 - y0) / dz)
	var card_len: Vector2 = f["card_len"]
	var card_i: int = 0
	var twist: float = 0.0
	for w: int in n_w:
		var y: float = y0 + (float(w) + r.randf_range(0.0, 0.3)) * dz
		var t: float = (y - y0) / (H - y0)
		var reach: float = float(f["crown_r"]) * pow(1.0 - t, 0.92) + 0.25
		var nb: int = int(f["per_whorl"]) if t < 0.85 else 4
		twist += 0.9 + r.randf_range(0.0, 0.6)
		var at: Array = _trunk_at(tr, y)
		for b: int in nb:
			var yaw: float = twist + TAU * float(b) / nb + r.randf_range(-0.25, 0.25)
			var out := Vector3(cos(yaw), 0.0, sin(yaw))
			var length: float = reach * r.randf_range(0.85, 1.1)
			# Lower limbs slope down, upper ones rise; tips turn up.
			var slope: float = lerpf(-0.42, 0.35, pow(t, 0.8)) + r.randf_range(-0.08, 0.08)
			var dir: Vector3 = (out + Vector3(0.0, slope, 0.0)).normalized()
			var phase: float = r.randf()
			var segs: int = 2 if length > 1.3 else 1
			var rb: float = clampf(0.008 + length * 0.01, 0.012, 0.045)
			var bl: Array = _branch(at[0] + out * float(at[1]) * 0.6, dir, length, segs, 0.25, 0.28, rb, 0.008, 0.3)
			limbs.append(_limb(bl[0], bl[1], bl[2], phase, 1))
			var bp: PackedVector3Array = bl[0]
			# Whole-branch cards along the limb (flat, fanned a little), then
			# fronds: hanging ones below the limb and one at the tip.
			var blen: Vector2 = f["branch_len"]
			var n_b: int = maxi(1, ceili(length / 1.9))
			for k: int in n_b:
				var u: float = lerpf(0.05, 0.55, float(k) / maxf(n_b - 1, 1)) if n_b > 1 else 0.08
				var a: Array = _at(bp, u)
				var side: Vector3 = (a[1] as Vector3).cross(Vector3.UP).normalized() * (1.0 if (k + b) % 2 == 0 else -1.0)
				var up: Vector3 = ((a[1] as Vector3) + side * r.randf_range(0.0, 0.25)).normalized()
				var face: Vector3 = (Vector3.UP + side * r.randf_range(-0.6, 0.6) + _rand_dir(r) * 0.2).normalized()
				var bl_len: float = minf(clampf(length * (1.0 - u) * 1.15, blen.x * 0.5, blen.y), length * 1.2 + 0.3)
				cards.append([a[0], up, face, bl_len, lerpf(0.35, 1.0, u), phase, CARD_BRANCH, r.randf(), card_i])
				card_i += 1
			var nf: int = maxi(1, roundi(length / float(f["frond_step"])))
			for k: int in nf + 1:
				var u: float = 1.0 if k == nf else lerpf(0.22, 0.95, (float(k) + r.randf_range(0.0, 0.7)) / nf)
				var a: Array = _at(bp, u)
				var bdir: Vector3 = a[1]
				var side: Vector3 = bdir.cross(Vector3.UP).normalized() * (1.0 if (k + b) % 2 == 0 else -1.0)
				var up: Vector3
				var face: Vector3
				var hanging: bool = k < nf and r.randf() < float(f["hang_frac"]) * (1.3 - t)
				if k == nf:
					up = (bdir + Vector3.UP * 0.15 + _rand_dir(r) * 0.15).normalized()
					face = (Vector3.UP + _rand_dir(r) * 0.3).normalized()
				elif hanging:
					up = (Vector3.DOWN * 0.85 + bdir * 0.35 + side * 0.25 + _rand_dir(r) * 0.15).normalized()
					face = (out + _rand_dir(r) * 0.3).normalized()
				else:
					up = (bdir * 0.75 + side * r.randf_range(0.35, 0.8) + Vector3(0.0, r.randf_range(-0.25, 0.05), 0.0)).normalized()
					face = (Vector3.UP + out * 0.35 + _rand_dir(r) * 0.35).normalized()
				var sw: float = lerpf(0.35, 1.0, u)
				cards.append([a[0], up, face, r.randf_range(card_len.x, card_len.y) * lerpf(1.0, 0.75, t), sw, phase, CARD_TWIG, r.randf(), card_i])
				card_i += 1
	return {"limbs": limbs, "cards": cards, "height": H, "trunk_radius": float(f["r0"]), "trunk_height": H * 0.8}


## Pine: tall clear bole, a rounded crown of upward-curving limbs with a
## few side shoots, needle tufts crowded at the shoot ends.
static func _pine(f: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var H: float = f["height"]
	var limbs: Array = []
	var cards: Array = []
	var tr: Array = _trunk(r, H * 0.97, float(f["r0"]), 8, 0.5, 0.9)
	limbs.append(_limb(tr[0], tr[1], tr[2], r.randf(), 0))
	var y0: float = H * float(f["clear"])
	var dz: float = f["whorl_dz"]
	var n_w: int = int((H * 0.95 - y0) / dz)
	var card_len: Vector2 = f["card_len"]
	var card_i: int = 0
	var twist: float = 0.0
	for w: int in n_w:
		var y: float = y0 + (float(w) + r.randf_range(0.0, 0.4)) * dz
		var t: float = (y - y0) / (H * 0.95 - y0)
		# Widest in the lower middle of the crown, rounded top.
		var reach: float = float(f["crown_r"]) * (0.35 + 0.75 * sin(PI * clampf(0.15 + t * 0.85, 0.0, 1.0))) * (1.0 - 0.3 * t)
		var nb: int = int(f["per_whorl"]) - (1 if r.randf() < 0.4 else 0)
		twist += 1.3 + r.randf_range(0.0, 0.8)
		var at: Array = _trunk_at(tr, y)
		for b: int in nb:
			var yaw: float = twist + TAU * float(b) / nb + r.randf_range(-0.4, 0.4)
			var out := Vector3(cos(yaw), 0.0, sin(yaw))
			var length: float = reach * r.randf_range(0.75, 1.15)
			var dir: Vector3 = (out + Vector3(0.0, lerpf(0.05, 0.75, t) + r.randf_range(-0.1, 0.15), 0.0)).normalized()
			var phase: float = r.randf()
			var bl: Array = _branch(at[0], dir, length, 3, 0.18, 0.45, clampf(0.015 + length * 0.012, 0.02, 0.06), 0.01, 0.3)
			limbs.append(_limb(bl[0], bl[1], bl[2], phase, 1))
			var pa: Array = _at(bl[0], 0.3)
			var pbl: Vector2 = f["branch_len"]
			cards.append([pa[0], ((pa[1] as Vector3) + Vector3.UP * 0.2).normalized(), (Vector3.UP + out * 0.4 + _rand_dir(r) * 0.3).normalized(),
				clampf(length * 0.85, pbl.x * 0.6, pbl.y), 0.6, phase, CARD_BRANCH, r.randf(), card_i])
			card_i += 1
			var tips: Array = [[bl[0], 1.0]]
			for s: int in 2:
				var u: float = r.randf_range(0.45, 0.8)
				var a: Array = _at(bl[0], u)
				var side: Vector3 = (a[1] as Vector3).cross(Vector3.UP).normalized() * (1.0 if s == 0 else -1.0)
				var sd: Vector3 = ((a[1] as Vector3) + side * r.randf_range(0.5, 1.0) + Vector3.UP * 0.3).normalized()
				var sb: Array = _branch(a[0], sd, length * r.randf_range(0.3, 0.45), 1, 0.1, 0.4, 0.02, 0.008, lerpf(0.3, 1.0, u))
				limbs.append(_limb(sb[0], sb[1], sb[2], phase, 2))
				tips.append([sb[0], lerpf(0.3, 1.0, u)])
			for tp: Array in tips:
				var pts: PackedVector3Array = tp[0]
				var n_t: int = 2 if pts.size() > 2 else 1
				for k: int in n_t:
					var a: Array = _at(pts, 1.0 - 0.22 * k)
					var up: Vector3 = ((a[1] as Vector3) + Vector3.UP * 0.55 + _rand_dir(r) * 0.55).normalized()
					var face: Vector3 = (Vector3.UP * 0.6 + out * 0.6 + _rand_dir(r) * 0.6).normalized()
					cards.append([a[0], up, face, r.randf_range(card_len.x, card_len.y), float(tp[1]), phase, CARD_TWIG, r.randf(), card_i])
					card_i += 1
	return {"limbs": limbs, "cards": cards, "height": H, "trunk_radius": float(f["r0"]), "trunk_height": y0}


## Bush (hazel): many stems from the root, arching out, with side shoots;
## leaf sprays along their outer two thirds.
static func _bush(f: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var H: float = f["height"]
	var limbs: Array = []
	var cards: Array = []
	var cc := Vector3(0.0, H * 0.55, 0.0)
	var card_len: Vector2 = f["card_len"]
	var card_i: int = 0
	for s: int in int(f["stems"]):
		var yaw: float = float(s) * 2.39996 + r.randf_range(-0.3, 0.3)
		var out := Vector3(cos(yaw), 0.0, sin(yaw))
		var dir: Vector3 = (out * r.randf_range(0.25, 0.55) + Vector3.UP).normalized()
		var phase: float = r.randf()
		var st: Array = _branch(out * 0.08, dir, H * r.randf_range(0.8, 1.05), 3, 0.35, 0.0, 0.035, 0.01, 0.0)
		limbs.append(_limb(st[0], st[1], st[2], phase, 1))
		var sa: Array = _at(st[0], 0.3)
		cards.append(_spray_card(r, sa[0], sa[1], cc, 0.2, f["branch_len"], 0.5, phase, card_i, CARD_BRANCH))
		card_i += 1
		var paths: Array = [st[0]]
		for k: int in 2:
			var a: Array = _at(st[0], r.randf_range(0.35, 0.7))
			var side: Vector3 = (a[1] as Vector3).cross(Vector3.UP).normalized() * (1.0 if k == 0 else -1.0)
			var sb: Array = _branch(a[0], ((a[1] as Vector3) + side * 0.8 + out * 0.3).normalized(), H * 0.35, 1, 0.4, 0.0, 0.015, 0.006, 0.5)
			limbs.append(_limb(sb[0], sb[1], sb[2], phase, 2))
			paths.append(sb[0])
		for pi: int in paths.size():
			var n_c: int = 3 if pi == 0 else 2
			for k: int in n_c:
				var v: float = lerpf(0.35, 1.0, (float(k) + r.randf_range(0.2, 0.9)) / n_c)
				var a: Array = _at(paths[pi], v)
				cards.append(_spray_card(r, a[0], a[1], cc, 0.25, card_len, lerpf(0.3, 1.0, v), phase, card_i))
				card_i += 1
	return {"limbs": limbs, "cards": cards, "height": H, "trunk_radius": 0.0, "trunk_height": 0.0}


# --- grass -----------------------------------------------------------------------------

static func _rng(seed: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	return r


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
