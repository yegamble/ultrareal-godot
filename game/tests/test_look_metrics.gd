extends TestCase
## Visual scoring harness metrics (devtools/look_metrics.gd) on synthetic frames.


func _img(w: int, h: int, c: Color) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(c)
	return img


func test_mask_from_pair_marks_only_changed_pixels() -> void:
	var sky := Color(0.5, 0.7, 0.9)
	var a: Image = _img(8, 6, sky)
	var b: Image = _img(8, 6, sky)
	a.fill_rect(Rect2i(2, 1, 3, 2), Color(0.2, 0.4, 0.1))
	# Below-threshold noise must not count.
	a.set_pixel(7, 5, Color(sky.r + 2.0 / 255.0, sky.g, sky.b))
	var m: PackedByteArray = LookMetrics.mask_from_pair(a, b, 0.05)
	var n: int = 0
	for v: int in m:
		n += v
	check_eq(n, 6, "changed pixels")
	check_eq(m[1 * 8 + 2], 1, "corner of the changed block")
	check_eq(m[5 * 8 + 7], 0, "noise pixel")


func test_mask_from_image_reads_white_as_crown() -> void:
	var img: Image = _img(4, 4, Color.BLACK)
	img.fill_rect(Rect2i(0, 0, 2, 4), Color.WHITE)
	var m: PackedByteArray = LookMetrics.mask_from_image(img)
	check_eq(m[0], 1, "white")
	check_eq(m[3], 0, "black")
	check_eq(Array(m).count(1), 8, "half the frame")


func test_despeckle_drops_isolated_pixels_and_keeps_blocks() -> void:
	var w: int = 10
	var m := PackedByteArray()
	m.resize(w * w)
	m[5 * w + 1] = 1   # lone pixel
	for y: int in range(4, 8):
		for x: int in range(5, 9):
			m[y * w + x] = 1
	var out: PackedByteArray = LookMetrics.despeckle(m, w, w)
	check_eq(out[5 * w + 1], 0, "lone pixel removed")
	check_eq(Array(out).count(1), 16, "block kept")


func test_crown_stats_coverage_luma_hue() -> void:
	# A 10 x 10 crown bbox, half filled with pure green, plus a trunk below
	# the crown base row that must be ignored.
	var img: Image = _img(20, 20, Color(0.6, 0.8, 1.0))
	var m := PackedByteArray()
	m.resize(400)
	# Fill rows 2..11, columns 5..14 in a checkerboard (exact half).
	for y: int in range(2, 12):
		for x: int in range(5, 15):
			if (x + y) % 2 == 0:
				m[y * 20 + x] = 1
				img.set_pixel(x, y, Color(0.0, 1.0, 0.0))
	for y: int in range(12, 20):
		m[y * 20 + 10] = 1
		img.set_pixel(10, y, Color(0.3, 0.2, 0.1))
	var s: Dictionary = LookMetrics.crown_stats(img, m, 11)
	check_eq(int(s["pixels"]), 50, "crown pixels")
	check_eq(s["bbox"], [5, 2, 14, 11], "crown bbox ignores the trunk")
	check_near(float(s["coverage"]), 0.5, 1e-6, "coverage")
	check_near(float(s["sky_share"]), 0.5, 1e-6, "sky share")
	check_near(float(s["mean_luma"]), 0.7152, 1e-3, "luma of pure green")
	check_near(float(s["mean_hue_deg"]), 120.0, 0.5, "hue of pure green")
	check_near(float(s["mean_saturation"]), 1.0, 1e-6, "saturation")
	var hist: Array = s["luma_hist"]
	check_eq(hist.size(), LookMetrics.BINS, "bins")
	check_near(float(hist[22]), 1.0, 1e-6, "all mass in the 0.7152 bin")


func test_crown_stats_empty_mask() -> void:
	var img: Image = _img(4, 4, Color.WHITE)
	var m := PackedByteArray()
	m.resize(16)
	var s: Dictionary = LookMetrics.crown_stats(img, m, 3)
	check_eq(int(s["pixels"]), 0, "no crown")
	check_eq(float(s["coverage"]), 0.0, "coverage")


func test_iou() -> void:
	var a := PackedByteArray([1, 1, 0, 0])
	var b := PackedByteArray([0, 1, 1, 0])
	check_near(LookMetrics.iou(a, b), 1.0 / 3.0, 1e-6, "one of three")
	check_near(LookMetrics.iou(a, a), 1.0, 1e-6, "identical")
	check_near(LookMetrics.iou(PackedByteArray([0, 0]), PackedByteArray([0, 0])), 0.0, 1e-6, "both empty")


func test_emd() -> void:
	var lo: Array = [1.0, 0.0, 0.0, 0.0]
	var hi: Array = [0.0, 0.0, 0.0, 1.0]
	var mid: Array = [0.0, 1.0, 0.0, 0.0]
	check_near(LookMetrics.emd(lo, lo), 0.0, 1e-9, "identical")
	check_near(LookMetrics.emd(lo, hi), 0.75, 1e-9, "opposite ends: three bins of four")
	check_near(LookMetrics.emd(lo, mid), 0.25, 1e-9, "one bin apart")
	check_near(LookMetrics.emd(lo, mid), LookMetrics.emd(mid, lo), 1e-9, "symmetric")


func test_check_thresholds() -> void:
	var scores: Dictionary = {"eye": {"coverage": 0.6, "mean_luma": 0.3}}
	var ok: Dictionary = {"eye": {"coverage": {"min": 0.55}, "mean_luma": {"min": 0.25, "max": 0.35}}}
	check(LookMetrics.check_thresholds(scores, ok).is_empty(), "inside every band")
	var bad: Dictionary = {"eye": {"coverage": {"min": 0.65}, "mean_luma": {"max": 0.2}}, "up": {"sky_share": {"max": 0.5}}}
	var f: PackedStringArray = LookMetrics.check_thresholds(scores, bad)
	check_eq(f.size(), 3, "coverage low, luma high, view missing")
	var missing: PackedStringArray = LookMetrics.check_thresholds(scores, {"eye": {"iou": {"min": 0.5}}})
	check_eq(missing.size(), 1, "a thresholded metric without a score fails")
