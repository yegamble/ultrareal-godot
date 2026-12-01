class_name VegetationTextures
extends RefCounted
## Runtime-painted leaf / needle card textures (RGBA8, mipmapped).
## R = per-leaf tint variation, G = brightness (veins, shading), A = coverage.

const SIZE: int = 256

static var _cache: Dictionary = {}


static func leaf_cluster(seed: int = 3, leaves: int = 11, leaf_len: float = 0.34) -> ImageTexture:
	var key: String = "leaf_%d_%d_%f" % [seed, leaves, leaf_len]
	if _cache.has(key):
		return _cache[key]
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	var r := RandomNumberGenerator.new()
	r.seed = seed
	for i: int in leaves:
		# Leaves radiate from near the card centre along a twig.
		var ang: float = r.randf() * TAU
		var base := Vector2(0.5, 0.5) + Vector2(r.randf_range(-0.18, 0.18), r.randf_range(-0.18, 0.18))
		var dir := Vector2(cos(ang), sin(ang))
		var length: float = leaf_len * r.randf_range(0.75, 1.15)
		var width: float = length * r.randf_range(0.28, 0.4)
		var tint: int = r.randi_range(40, 215)
		_paint_leaf(data, base, dir, length, width, tint)
	_cache[key] = _finish(data)
	return _cache[key]


static func _paint_leaf(data: PackedByteArray, base: Vector2, dir: Vector2, length: float, width: float, tint: int) -> void:
	var side := Vector2(-dir.y, dir.x)
	var tip: Vector2 = base + dir * length
	var lo: Vector2 = Vector2(minf(base.x, tip.x), minf(base.y, tip.y)) - Vector2(width, width)
	var hi: Vector2 = Vector2(maxf(base.x, tip.x), maxf(base.y, tip.y)) + Vector2(width, width)
	var x0: int = clampi(int(lo.x * SIZE), 0, SIZE - 1)
	var x1: int = clampi(int(hi.x * SIZE) + 1, 0, SIZE - 1)
	var y0: int = clampi(int(lo.y * SIZE), 0, SIZE - 1)
	var y1: int = clampi(int(hi.y * SIZE) + 1, 0, SIZE - 1)
	for y: int in range(y0, y1 + 1):
		for x: int in range(x0, x1 + 1):
			var p := Vector2((x + 0.5) / SIZE, (y + 0.5) / SIZE) - base
			var t: float = p.dot(dir) / length
			if t < 0.0 or t > 1.0:
				continue
			var s: float = p.dot(side)
			var half_w: float = width * 0.5 * pow(sin(PI * pow(t, 0.8)), 0.9)
			if absf(s) > half_w:
				continue
			var o: int = (y * SIZE + x) * 4
			var vein: float = 1.0 - exp(-pow(s / (width * 0.035 + 0.002), 2.0)) * 0.35
			var side_veins: float = 0.92 + 0.08 * sin((t * 9.0 + absf(s) / width * 4.0) * TAU)
			var edge: float = 1.0 - 0.25 * pow(absf(s) / maxf(half_w, 1e-4), 3.0)
			var g: int = clampi(int(200.0 * vein * side_veins * edge), 0, 255)
			data[o] = tint
			data[o + 1] = g
			data[o + 2] = 0
			data[o + 3] = 255


static func needles(seed: int = 5) -> ImageTexture:
	var key: String = "needles_%d" % seed
	if _cache.has(key):
		return _cache[key]
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	var r := RandomNumberGenerator.new()
	r.seed = seed
	# Twig along U (x) at mid-height; needles slanted towards the tip on both sides,
	# shorter towards the frond tip so the card silhouette tapers.
	var count: int = 360
	for i: int in count:
		var t: float = r.randf_range(0.02, 0.97)
		var base := Vector2(t, 0.5 + r.randf_range(-0.03, 0.03))
		var side: float = -1.0 if r.randf() < 0.5 else 1.0
		var ang: float = deg_to_rad(r.randf_range(35.0, 65.0)) * side
		var dir := Vector2(cos(ang), sin(ang))
		var length: float = lerpf(0.42, 0.16, t) * r.randf_range(0.8, 1.1)
		_paint_line(data, base, base + dir * length, 2.4, r.randi_range(60, 200))
	_paint_line(data, Vector2(0.0, 0.5), Vector2(1.0, 0.5), 2.2, 30)
	_cache[key] = _finish(data)
	return _cache[key]


## Grass card: ~50 tapered, slightly curved blades rooted along the bottom edge
## (UV y = 1 at the root). R = per-blade tint, G = brightness.
static func grass_blades(seed: int = 17) -> ImageTexture:
	var key: String = "grass_%d" % seed
	if _cache.has(key):
		return _cache[key]
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	var r := RandomNumberGenerator.new()
	r.seed = seed
	for i: int in 54:
		var x: float = r.randf_range(0.04, 0.96)
		var h: float = r.randf_range(0.45, 0.97)
		var lean: float = r.randf_range(-0.22, 0.22)
		var tint: int = r.randi_range(30, 225)
		var w: float = r.randf_range(2.6, 4.2)
		var prev := Vector2(x, 1.0)
		for sgm: int in 4:
			var t: float = float(sgm + 1) / 4.0
			var p := Vector2(x + lean * t * t, 1.0 - h * t)
			_paint_line(data, prev, p, w * (1.0 - t * 0.7), tint)
			prev = p
	_cache[key] = _finish(data)
	return _cache[key]


static func _paint_line(data: PackedByteArray, a: Vector2, b: Vector2, width_px: float, tint: int) -> void:
	var pa: Vector2 = a * SIZE
	var pb: Vector2 = b * SIZE
	var x0: int = clampi(int(minf(pa.x, pb.x) - width_px), 0, SIZE - 1)
	var x1: int = clampi(int(maxf(pa.x, pb.x) + width_px) + 1, 0, SIZE - 1)
	var y0: int = clampi(int(minf(pa.y, pb.y) - width_px), 0, SIZE - 1)
	var y1: int = clampi(int(maxf(pa.y, pb.y) + width_px) + 1, 0, SIZE - 1)
	var ab: Vector2 = pb - pa
	var len2: float = maxf(ab.length_squared(), 1e-4)
	for y: int in range(y0, y1 + 1):
		for x: int in range(x0, x1 + 1):
			var p := Vector2(x + 0.5, y + 0.5)
			var t: float = clampf((p - pa).dot(ab) / len2, 0.0, 1.0)
			var d: float = p.distance_to(pa + ab * t)
			if d > width_px * 0.5 * (1.0 - t * 0.6):
				continue
			var o: int = (y * SIZE + x) * 4
			data[o] = tint
			data[o + 1] = clampi(int(150 + 60 * t), 0, 255)
			data[o + 2] = 0
			data[o + 3] = 255


static func _finish(data: PackedByteArray) -> ImageTexture:
	# Bleed colour into transparent texels so mip levels do not darken edges.
	var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data)
	img.fix_alpha_edges()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
