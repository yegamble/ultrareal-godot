class_name NoiseLib
extends RefCounted
## Runtime-generated, tileable noise textures shared by every procedural
## material (no texture assets on disk). Generated once per process and cached.
##
## detail (RGBA8, 512^2, seamless, mipmapped):
##   R = Perlin fBm (5 oct)        - general variation
##   G = cellular F1 distance      - pebbles, stones, cells
##   B = ridged fBm                - cracks, veins
##   A = high-frequency value fBm  - grain / micro detail
## detail_normal: normal map derived from a bump mix of R/G/B.
## weather (L8, 256^2): very low frequency fBm for cloud coverage / macro variation.
## volume (L8 3D, 64^3, seamless): Worley-Perlin mix for volumetric clouds.

const SIZE: int = 512

static var _detail: ImageTexture
static var _detail_normal: ImageTexture
static var _weather: ImageTexture
static var _volume: ImageTexture3D


static func _fbm(seed: int, freq: float, fractal: FastNoiseLite.FractalType, noise: FastNoiseLite.NoiseType = FastNoiseLite.TYPE_PERLIN, octaves: int = 5) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = noise
	n.frequency = freq
	n.fractal_type = fractal
	n.fractal_octaves = octaves
	return n


static func _seamless(n: Noise, size: int) -> PackedByteArray:
	var img: Image = n.get_seamless_image(size, size, false, false, 0.15, true)
	if img.get_format() != Image.FORMAT_L8:
		img.convert(Image.FORMAT_L8)
	return img.get_data()


static func detail() -> ImageTexture:
	if _detail == null:
		_build_detail()
	return _detail


static func detail_normal() -> ImageTexture:
	if _detail_normal == null:
		_build_detail()
	return _detail_normal


static func _build_detail() -> void:
	var r: PackedByteArray = _seamless(_fbm(11, 1.0 / 48.0, FastNoiseLite.FRACTAL_FBM), SIZE)
	var cell := _fbm(23, 1.0 / 24.0, FastNoiseLite.FRACTAL_NONE, FastNoiseLite.TYPE_CELLULAR)
	cell.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	var g: PackedByteArray = _seamless(cell, SIZE)
	var b: PackedByteArray = _seamless(_fbm(37, 1.0 / 96.0, FastNoiseLite.FRACTAL_RIDGED), SIZE)
	var a: PackedByteArray = _seamless(_fbm(41, 1.0 / 6.0, FastNoiseLite.FRACTAL_FBM, FastNoiseLite.TYPE_VALUE_CUBIC, 3), SIZE)
	var count: int = SIZE * SIZE
	var rgba := PackedByteArray()
	rgba.resize(count * 4)
	var bump := PackedByteArray()
	bump.resize(count)
	for i: int in count:
		var o: int = i * 4
		rgba[o] = r[i]
		rgba[o + 1] = g[i]
		rgba[o + 2] = b[i]
		rgba[o + 3] = a[i]
		bump[i] = (int(r[i]) * 2 + int(g[i]) + int(a[i])) >> 2
	var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, rgba)
	img.generate_mipmaps()
	_detail = ImageTexture.create_from_image(img)
	var nimg := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_L8, bump)
	nimg.convert(Image.FORMAT_RGBA8)
	nimg.bump_map_to_normal_map(6.0)
	nimg.generate_mipmaps()
	_detail_normal = ImageTexture.create_from_image(nimg)


static func weather() -> ImageTexture:
	if _weather == null:
		var n := _fbm(97, 1.0 / 64.0, FastNoiseLite.FRACTAL_FBM, FastNoiseLite.TYPE_PERLIN, 4)
		var img: Image = n.get_seamless_image(256, 256, false, false, 0.2, true)
		img.convert(Image.FORMAT_L8)
		img.generate_mipmaps()
		_weather = ImageTexture.create_from_image(img)
	return _weather


static func volume() -> ImageTexture3D:
	if _volume == null:
		var s: int = 64
		var perlin := _fbm(5, 1.0 / 16.0, FastNoiseLite.FRACTAL_FBM, FastNoiseLite.TYPE_PERLIN, 3)
		var worley := _fbm(9, 1.0 / 10.0, FastNoiseLite.FRACTAL_FBM, FastNoiseLite.TYPE_CELLULAR, 3)
		worley.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		var pl: Array[Image] = perlin.get_seamless_image_3d(s, s, s, false, 0.15, true)
		var wl: Array[Image] = worley.get_seamless_image_3d(s, s, s, true, 0.15, true)
		var layers: Array[Image] = []
		for z: int in s:
			var pd: PackedByteArray = _l8(pl[z])
			var wd: PackedByteArray = _l8(wl[z])
			var out := PackedByteArray()
			out.resize(s * s)
			for i: int in s * s:
				# Perlin-Worley: billowy shapes with crisp cell edges.
				out[i] = clampi(int(pd[i]) * 6 / 10 + int(wd[i]) * 5 / 10 - 16, 0, 255)
			layers.append(Image.create_from_data(s, s, false, Image.FORMAT_L8, out))
		_volume = ImageTexture3D.new()
		_volume.create(Image.FORMAT_L8, s, s, s, false, layers)
	return _volume


static func _l8(img: Image) -> PackedByteArray:
	if img.get_format() != Image.FORMAT_L8:
		img.convert(Image.FORMAT_L8)
	return img.get_data()
