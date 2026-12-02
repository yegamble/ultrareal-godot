class_name VegCoverage
extends RefCounted
## Crown coverage metric (tests and devtools/veg_stats.gd): rasterises a tree
## mesh orthographically on the CPU (from above, and from two sides), alpha
## testing the foliage cards against the atlas alpha (mip 2), and reports
##   first: of the pixels whose ray hits the crown, the fraction whose first
##          hit is foliage (card or crown core) rather than wood;
##   fill:  foliage pixels / the pixels between the leftmost and rightmost hit
##          of each row (how see-through the crown is).

const RES: int = 140

static var _alpha: Dictionary = {}   # atlas -> [PackedByteArray, w, h]


## Coverage of one variant of a form at LOD0 and LOD1:
## {"top", "side", "fill_top", "fill_side", "top1", "side1", "fill_top1", "fill_side1"}.
static func measure(form_name: String, seed: int, variant: int) -> Dictionary:
	var f: Dictionary = VegetationMeshGen.form(form_name)
	var sk: Dictionary = VegetationMeshGen.skeleton(f, VegetationSpecies.variant_seed(seed, variant), variant)
	var out: Dictionary = {}
	for lod: int in 2:
		var g: Dictionary = VegetationMeshGen.build_from(sk, f, lod)
		var acc := MeshAccum.new()
		acc.extra = true
		acc.append(g["core"])
		acc.append(g["bark"])
		acc.append(g["leaves"])
		var al: Array = atlas_alpha(str(f["atlas"]))
		var top: Vector2 = raster(acc, al, 0)
		var s1: Vector2 = raster(acc, al, 1)
		var s2: Vector2 = raster(acc, al, 2)
		var sfx: String = "" if lod == 0 else "1"
		out["top" + sfx] = top.x
		out["fill_top" + sfx] = top.y
		out["side" + sfx] = (s1.x + s2.x) * 0.5
		out["fill_side" + sfx] = (s1.y + s2.y) * 0.5
	return out


## Alpha of an atlas at mip 2 (bytes, width, height).
static func atlas_alpha(atlas: String) -> Array:
	if _alpha.has(atlas):
		return _alpha[atlas]
	var img: Image = VegetationAssets.atlas_albedo(atlas).get_image().duplicate()
	img.decompress()
	var w: int = img.get_width() >> 2
	var h: int = img.get_height() >> 2
	var off: int = img.get_mipmap_offset(2)
	var data: PackedByteArray = img.get_data()
	var a := PackedByteArray()
	a.resize(w * h)
	for i: int in w * h:
		a[i] = data[off + i * 4 + 3]
	_alpha[atlas] = [a, w, h]
	return _alpha[atlas]


static func _proj(p: Vector3, view: int) -> Vector3:
	match view:
		0: return Vector3(p.x, p.z, p.y)     # from above
		1: return Vector3(p.x, p.y, p.z)     # from +z
	return Vector3(p.z, p.y, -p.x)           # from -x


## Rasterises [param acc] for [param view] (0 top, 1 and 2 sides); returns
## (first-hit foliage fraction, fill).
static func raster(acc: MeshAccum, al: Array, view: int) -> Vector2:
	var pr := PackedVector3Array()
	pr.resize(acc.verts.size())
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for i: int in acc.verts.size():
		var q: Vector3 = _proj(acc.verts[i], view)
		pr[i] = q
		lo = lo.min(Vector2(q.x, q.y))
		hi = hi.max(Vector2(q.x, q.y))
	var cell: float = maxf(hi.x - lo.x, hi.y - lo.y) / RES
	if cell <= 0.0:
		return Vector2.ZERO
	var W: int = int((hi.x - lo.x) / cell) + 2
	var H: int = int((hi.y - lo.y) / cell) + 2
	var zb := PackedFloat32Array()
	zb.resize(W * H)
	zb.fill(-INF)
	var kind := PackedByteArray()
	kind.resize(W * H)
	var alpha: PackedByteArray = al[0]
	var aw: int = al[1]
	var ah: int = al[2]
	var idx: PackedInt32Array = acc.indices
	for t: int in range(0, idx.size(), 3):
		var i0: int = idx[t]
		var i1: int = idx[t + 1]
		var i2: int = idx[t + 2]
		var part: int = posmod(int(floor(acc.uv2s[i0].x + 0.01)), 4)
		var a: Vector3 = pr[i0]
		var b: Vector3 = pr[i1]
		var c: Vector3 = pr[i2]
		var ax: float = (a.x - lo.x) / cell
		var ay: float = (a.y - lo.y) / cell
		var bx: float = (b.x - lo.x) / cell
		var by: float = (b.y - lo.y) / cell
		var cx: float = (c.x - lo.x) / cell
		var cy: float = (c.y - lo.y) / cell
		var area: float = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
		if absf(area) < 1e-6:
			continue
		var x0: int = maxi(int(minf(ax, minf(bx, cx))), 0)
		var x1: int = mini(int(maxf(ax, maxf(bx, cx))) + 1, W - 1)
		var y0: int = maxi(int(minf(ay, minf(by, cy))), 0)
		var y1: int = mini(int(maxf(ay, maxf(by, cy))) + 1, H - 1)
		var ua: Vector2 = acc.uvs[i0]
		var ub: Vector2 = acc.uvs[i1]
		var uc: Vector2 = acc.uvs[i2]
		for py: int in range(y0, y1 + 1):
			var fy: float = py + 0.5
			for px: int in range(x0, x1 + 1):
				var fx: float = px + 0.5
				var w0: float = ((bx - fx) * (cy - fy) - (by - fy) * (cx - fx)) / area
				var w1: float = ((cx - fx) * (ay - fy) - (cy - fy) * (ax - fx)) / area
				var w2: float = 1.0 - w0 - w1
				if w0 < 0.0 or w1 < 0.0 or w2 < 0.0:
					continue
				var z: float = a.z * w0 + b.z * w1 + c.z * w2
				var k: int = py * W + px
				if z <= zb[k]:
					continue
				if part == VegetationMeshGen.PART_LEAF:
					var uv: Vector2 = ua * w0 + ub * w1 + uc * w2
					var tx: int = clampi(int(uv.x * aw), 0, aw - 1)
					var ty: int = clampi(int(uv.y * ah), 0, ah - 1)
					if alpha[ty * aw + tx] < 128:
						continue
				zb[k] = z
				kind[k] = 2 if part == VegetationMeshGen.PART_BARK else 1
	# Rows without any foliage (the bare bole below the crown) are not crown.
	var hits: int = 0
	var fol: int = 0
	var span: int = 0
	for py: int in H:
		var first: int = -1
		var last: int = -1
		var rh: int = 0
		var rf: int = 0
		for px: int in W:
			var kk: int = kind[py * W + px]
			if kk == 0:
				continue
			rh += 1
			if kk == 1:
				rf += 1
			if first < 0:
				first = px
			last = px
		if rf > 0:
			hits += rh
			fol += rf
			span += last - first + 1
	return Vector2(float(fol) / maxf(hits, 1.0), float(fol) / maxf(span, 1.0))


## The crown core's holes as the shader cuts them (foliage_inc.gdshaderinc,
## crown core): [param m] = surface coordinates in metres; [param detail] =
## NoiseLib.detail()'s image (mip 0). True = open (a gap in the core).
static func core_open(detail: Image, m: Vector2) -> bool:
	var a: float = _tex(detail, Vector2(0.6 * m.x + 0.8 * m.y, -0.8 * m.x + 0.6 * m.y) * 0.67 + Vector2(0.41, 0.17)).a
	var q := Vector2(0.8 * m.x - 0.6 * m.y, 0.6 * m.x + 0.8 * m.y) * 0.25 + Vector2(0.57, 0.29)
	var hn: float = a * 0.35 + _tex(detail, q).r * 0.65
	return smoothstep(0.425, 0.46, hn) < 0.5


## main's core holes (the atlas's twig cells tiled every 0.75 x 1.5 m, two
## lookups, alpha x 3.2): kept to show the lattice metric finds a lattice.
static func core_open_main(al: Array, m: Vector2) -> bool:
	var uv := Vector2(m.x / 0.75, m.y / 1.5)
	var uv2: Vector2 = uv * Vector2(0.77, 0.71) + Vector2(0.31, 0.53)
	var a: float = maxf(_cell_alpha(al, uv), _cell_alpha(al, uv2))
	return a * 3.2 < 0.5


static func _cell_alpha(al: Array, uv: Vector2) -> float:
	var alpha: PackedByteArray = al[0]
	var aw: int = al[1]
	var ah: int = al[2]
	var u: float = 0.55 + (uv.x - floorf(uv.x)) * 0.4
	var v: float = 0.1 + (uv.y - floorf(uv.y)) * 0.8
	return alpha[clampi(int(v * ah), 0, ah - 1) * aw + clampi(int(u * aw), 0, aw - 1)] / 255.0


static func _tex(img: Image, uv: Vector2) -> Color:
	var s: int = img.get_width()
	return img.get_pixel(posmod(int(floorf(uv.x * s)), s), posmod(int(floorf(uv.y * img.get_height())), img.get_height()))


## Lattice metric of a hole pattern sampled every [param step] m on an n x n
## grid: the mask's autocorrelation at a shift of exactly (px, py) m divided
## by its mean over shifts that are not multiples of that period. A tiled
## pattern with that period scores well above 1; an irregular one ~1.
static func lattice_score(mask: PackedByteArray, n: int, step: float, period: Vector2) -> float:
	var at: float = _autocorr(mask, n, roundi(period.x / step), roundi(period.y / step))
	var others := 0.0
	var k: int = 0
	for s: Vector2i in [Vector2i(7, 3), Vector2i(11, 5), Vector2i(4, 13), Vector2i(17, 9), Vector2i(9, 19), Vector2i(23, 2)]:
		others += _autocorr(mask, n, s.x, s.y)
		k += 1
	return at / maxf(others / k, 1e-6)


static func _autocorr(mask: PackedByteArray, n: int, dx: int, dy: int) -> float:
	var both: int = 0
	var cnt: int = 0
	for y: int in range(0, n - dy):
		for x: int in range(0, n - dx):
			cnt += 1
			if mask[y * n + x] == 1 and mask[(y + dy) * n + x + dx] == 1:
				both += 1
	return float(both) / maxf(cnt, 1.0)
