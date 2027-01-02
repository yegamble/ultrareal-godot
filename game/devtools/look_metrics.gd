class_name LookMetrics
extends RefCounted
## Image metrics of the visual scoring harness (TASKS.md tier 1 #6,
## tools/look_score.sh). Pure functions over Images and byte masks, so they
## run headless in tests; devtools/look_score.gd renders the frames.
##
## A mask is a PackedByteArray of width * height bytes, row-major, 1 where
## the pixel belongs to the tree and 0 elsewhere.
## Luma is Rec. 709 on the stored (sRGB) values, 0..1.

const BINS: int = 32


## The pixels where [param with_tree] and [param without_tree] differ by more
## than [param threshold] (0..1, largest channel difference). The second frame
## is the same view with the tree drawn shadows-only, so the ground keeps the
## tree's shadow and only the tree itself differs.
static func mask_from_pair(with_tree: Image, without_tree: Image, threshold: float) -> PackedByteArray:
	var a: PackedByteArray = _rgb8(with_tree).get_data()
	var b: PackedByteArray = _rgb8(without_tree).get_data()
	var n: int = with_tree.get_width() * with_tree.get_height()
	var out := PackedByteArray()
	out.resize(n)
	if b.size() != a.size():
		push_error("LookMetrics.mask_from_pair: frame sizes differ")
		return out
	var t: int = int(ceilf(threshold * 255.0))
	for i: int in n:
		var o: int = i * 3
		var d: int = maxi(absi(a[o] - b[o]), maxi(absi(a[o + 1] - b[o + 1]), absi(a[o + 2] - b[o + 2])))
		if d > t:
			out[i] = 1
	return out


## A reference mask drawn by hand: white (luma above 0.5) is the crown.
static func mask_from_image(img: Image) -> PackedByteArray:
	var d: PackedByteArray = _rgb8(img).get_data()
	var n: int = img.get_width() * img.get_height()
	var out := PackedByteArray()
	out.resize(n)
	for i: int in n:
		var o: int = i * 3
		if d[o] * 2126 + d[o + 1] * 7152 + d[o + 2] * 722 > 1275000:
			out[i] = 1
	return out


## Removes mask pixels with fewer than [param min_neighbours] of their eight
## neighbours set (single-pixel noise of temporal anti-aliasing).
static func despeckle(mask: PackedByteArray, w: int, h: int, min_neighbours: int = 2) -> PackedByteArray:
	var out: PackedByteArray = mask.duplicate()
	for y: int in range(1, h - 1):
		for x: int in range(1, w - 1):
			var i: int = y * w + x
			if mask[i] == 0:
				continue
			var c: int = mask[i - w - 1] + mask[i - w] + mask[i - w + 1] + mask[i - 1] + mask[i + 1] + mask[i + w - 1] + mask[i + w] + mask[i + w + 1]
			if c < min_neighbours:
				out[i] = 0
	return out


## Crown statistics of one view. The crown is the part of [param mask] at or
## above row [param crown_bottom_row] (the projected crown base; pass h - 1
## for a view looking up into the canopy). Returns
## {pixels, bbox [x0, y0, x1, y1], coverage, sky_share, mean_luma,
## luma_hist (BINS shares summing to 1), mean_hue_deg, mean_saturation}.
## coverage: share of crown-bbox pixels that are tree; sky_share = 1 - coverage
## (what shows through the crown). Empty crown: pixels 0, all values 0.
static func crown_stats(img: Image, mask: PackedByteArray, crown_bottom_row: int) -> Dictionary:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var d: PackedByteArray = _rgb8(img).get_data()
	var bottom: int = clampi(crown_bottom_row, 0, h - 1)
	var x0: int = w
	var y0: int = h
	var x1: int = -1
	var y1: int = -1
	var hist := PackedFloat64Array()
	hist.resize(BINS)
	var n: int = 0
	var luma_sum: float = 0.0
	var sat_sum: float = 0.0
	var hx: float = 0.0
	var hy: float = 0.0
	for y: int in bottom + 1:
		var row: int = y * w
		for x: int in w:
			if mask[row + x] == 0:
				continue
			var o: int = (row + x) * 3
			var r: float = d[o] / 255.0
			var g: float = d[o + 1] / 255.0
			var b: float = d[o + 2] / 255.0
			var l: float = 0.2126 * r + 0.7152 * g + 0.0722 * b
			luma_sum += l
			hist[mini(int(l * BINS), BINS - 1)] += 1.0
			var c := Color(r, g, b)
			sat_sum += c.s
			# Hue as a saturation-weighted unit vector: grey pixels have no hue.
			hx += cos(c.h * TAU) * c.s
			hy += sin(c.h * TAU) * c.s
			n += 1
			x0 = mini(x0, x)
			x1 = maxi(x1, x)
			y0 = mini(y0, y)
			y1 = maxi(y1, y)
	if n == 0:
		return {"pixels": 0, "bbox": [0, 0, 0, 0], "coverage": 0.0, "sky_share": 0.0, "mean_luma": 0.0,
			"luma_hist": Array(hist), "mean_hue_deg": 0.0, "mean_saturation": 0.0}
	var box: float = float((x1 - x0 + 1) * (y1 - y0 + 1))
	for i: int in BINS:
		hist[i] /= n
	var hue: float = fposmod(rad_to_deg(atan2(hy, hx)), 360.0)
	var cover: float = n / box
	return {"pixels": n, "bbox": [x0, y0, x1, y1], "coverage": cover, "sky_share": 1.0 - cover,
		"mean_luma": luma_sum / n, "luma_hist": Array(hist), "mean_hue_deg": hue, "mean_saturation": sat_sum / n}


## Intersection over union of two masks of the same size (0 when both are empty).
static func iou(a: PackedByteArray, b: PackedByteArray) -> float:
	if a.size() != b.size():
		push_error("LookMetrics.iou: mask sizes differ")
		return 0.0
	var inter: int = 0
	var uni: int = 0
	for i: int in a.size():
		var p: int = a[i]
		var q: int = b[i]
		inter += p & q
		uni += p | q
	return float(inter) / uni if uni > 0 else 0.0


## Earth mover's distance between two normalised histograms over 0..1
## (in luma units: 0 for identical, up to 1 for all mass at opposite ends).
static func emd(h1: Array, h2: Array) -> float:
	if h1.size() != h2.size() or h1.is_empty():
		return 1.0
	var acc: float = 0.0
	var dist: float = 0.0
	for i: int in h1.size():
		acc += float(h1[i]) - float(h2[i])
		dist += absf(acc)
	return dist / h1.size()


## The failures of [param scores] against [param thresholds]
## ({view: {metric: {"min": v, "max": v}}}): a metric outside its band, or a
## thresholded view or metric missing from the scores. Empty means pass.
static func check_thresholds(scores: Dictionary, thresholds: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for view: String in thresholds:
		var tv: Dictionary = thresholds[view]
		if not scores.has(view):
			out.append("%s: view missing" % view)
			continue
		var sv: Dictionary = scores[view]
		for metric: String in tv:
			var band: Dictionary = tv[metric]
			if not sv.has(metric) or not (sv[metric] is float or sv[metric] is int):
				out.append("%s.%s: metric missing" % [view, metric])
				continue
			var v: float = float(sv[metric])
			if band.has("min") and v < float(band["min"]):
				out.append("%s.%s: %.4f below min %.4f" % [view, metric, v, float(band["min"])])
			if band.has("max") and v > float(band["max"]):
				out.append("%s.%s: %.4f above max %.4f" % [view, metric, v, float(band["max"])])
	return out


static func _rgb8(img: Image) -> Image:
	if img.get_format() == Image.FORMAT_RGB8:
		return img
	var c: Image = img.duplicate()
	c.convert(Image.FORMAT_RGB8)
	return c
