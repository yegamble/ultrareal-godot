extends TestCase

const Capture = preload("res://devtools/people_five_metres.gd")
const Street = preload("res://devtools/people_street_profile.gd")


func test_blink_isolation_distinguishes_flecks_from_a_continuous_lash() -> void:
	var strip := Image.create(560, 110, false, Image.FORMAT_RGB8)
	strip.fill(Color8(100, 100, 100))
	strip.fill_rect(Rect2i(62, 42, 9, 1), Color.BLACK)
	strip.fill_rect(Rect2i(504, 38, 1, 6), Color.WHITE)
	check_eq(Capture.blink_isolation(strip), Vector2.ZERO, "connected dark and bright edges")
	# The two diagonal black pixels in the shaded blink share a neighbour,
	# but neither is connected to a lash. Use that neighbour's unrounded luma.
	strip.set_pixel(287, 40, Color.BLACK)
	strip.set_pixel(286, 41, Color.BLACK)
	strip.set_pixel(286, 40, Color8(100, 0, 0))
	# The brightest neighbour of this fleck lies outside the 9×6 patch.
	strip.set_pixel(161, 38, Color.WHITE)
	strip.set_pixel(161, 37, Color8(200, 200, 200))
	var peak := Capture.blink_isolation(strip)
	check_near(peak.x, 29.9, 0.0001, "gap to the darkest direct neighbour")
	check_near(peak.y, 55.0, 0.0001, "gap to the brightest direct neighbour")


func test_lower_lid_reversal_tracks_the_band_below_the_open_eye() -> void:
	var image := Image.create(8, 13, false, Image.FORMAT_RGB8)
	var start := Vector2i(2, 1)
	for level: int in [100, 200]:
		# The drop from the brow into the lash is intentional.
		var rows: Array[float] = [0.7, 0.6, 0.4, 0.5, 0.9, 0.8, 0.7, 0.95, 1.05]
		for y: int in rows.size():
			var v := roundi(level * rows[y])
			image.fill_rect(Rect2i(start + Vector2i(0, y), Vector2i(4, 1)), Color8(v, v, v))
		var result := Capture.lower_lid_falloff(image, start)
		check_near(result.x, 0.20, 0.0001, "two-row line relative to local cheek")
		check_near(result.y, 0.60, 0.0001, "dark iris kept separate from lid")
		# A narrow fleck must be averaged over the four-column patch.
		var skin := Color8(level, level, level)
		image.fill_rect(Rect2i(start + Vector2i(0, 5), Vector2i(4, 2)), skin)
		check_eq(Capture.lower_lid_falloff(image, start).x, 0.0, "continuous return to skin")
		image.set_pixelv(start + Vector2i(3, 6), Color.BLACK)
		check_near(Capture.lower_lid_falloff(image, start).x, 0.25, 0.0001, "single-column dip")


func test_lower_lid_falloff_reports_no_contrast_for_a_missing_eye() -> void:
	var image := Image.create(4, 9, false, Image.FORMAT_RGB8)
	for colour: Color in [Color.BLACK, Color.WHITE]:
		image.fill(colour)
		check_eq(Capture.lower_lid_falloff(image, Vector2i.ZERO), Vector2.ZERO, "empty eye patch")


func test_lower_lid_shadow_distinguishes_the_cheek_from_the_rim() -> void:
	var image := Image.create(7, 8, false, Image.FORMAT_RGB8)
	var eye := Vector2i(3, 1)
	image.fill(Color8(200, 200, 200))
	image.fill_rect(Rect2i(0, 2, 7, 1), Color8(50, 50, 50))
	image.fill_rect(Rect2i(0, 3, 7, 1), Color8(125, 125, 125))
	image.fill_rect(Rect2i(0, 4, 7, 1), Color8(155, 155, 155))
	check_near(Capture.lower_lid_shadow(image, eye).x, 0.50, 0.001, "rim below the iris")
	check_near(Capture.lower_lid_shadow(image, eye, 3).x, 0.30, 0.001, "lighter skin below the rim")


func _frame(core: int, trough: int) -> Image:
	var image := Image.create(4, 9, false, Image.FORMAT_RGB8)
	var levels: Array[int] = [180, 160, core, 150, 180, trough, 190, 200, 200]
	for y: int in levels.size():
		var v := levels[y]
		image.fill_rect(Rect2i(0, y, 4, 1), Color8(v, v, v))
	return image


func test_street_lid_uses_the_settled_sequence_and_preserves_the_iris() -> void:
	var smooth := _frame(100, 180)
	var lined := _frame(100, 130)
	var faint := _frame(146, 180)
	# Both sequences have the same middle frame. Only one has a visible
	# line for the majority of the thirteen subpixel phases.
	var phases: Array[Image] = []
	for i: int in 13:
		phases.append(smooth if i % 2 == 0 else lined)
	check(Street._check_lid(phases, Vector2i.ZERO), "isolated phases do not dominate")
	phases[0] = lined
	check(not Street._check_lid(phases, Vector2i.ZERO), "one clear middle frame cannot hide a line")
	# Separate medians can look good when only one phase has both
	# a clear iris and an uninterrupted return to the cheek.
	for i: int in range(6):
		phases[i] = faint
		phases[i + 7] = lined
	check(not Street._check_lid(phases, Vector2i.ZERO), "contrast and falloff must pass together")
	phases.fill(smooth)
	for i: int in range(0, 13, 2):
		phases[i] = faint
	check(not Street._check_lid(phases, Vector2i.ZERO), "fading the iris cannot remove a line")
	phases.fill(smooth)
	phases.pop_back()
	check(not Street._check_lid(phases, Vector2i.ZERO), "incomplete replay")


func test_outer_lid_can_darken_while_the_centre_passes() -> void:
	var patch := Image.create(5, 9, false, Image.FORMAT_RGB8)
	var clear := _frame(90, 180)
	patch.blit_rect(clear, Rect2i(0, 0, 4, 9), Vector2i.ZERO)
	patch.blit_rect(clear, Rect2i(3, 0, 1, 9), Vector2i(4, 0))
	var phases: Array[Image] = []
	phases.resize(13)
	phases.fill(patch)
	check(Street._check_lid(phases, Vector2i.ZERO, true), "smooth outer corner")
	patch.set_pixel(4, 5, Color8(130, 130, 130))
	check(Street._check_lid(phases, Vector2i.ZERO), "centre alone misses the line")
	check(not Street._check_lid(phases, Vector2i.ZERO, true), "outer dip over five percent")


func test_late_lid_line_cannot_hide_behind_two_clear_blocks() -> void:
	var smooth := Image.create(5, 9, false, Image.FORMAT_RGB8)
	smooth.fill(Color8(200, 200, 200))
	smooth.blit_rect(_frame(100, 180), Rect2i(0, 0, 4, 9), Vector2i.ZERO)
	var lined := Image.create_from_data(5, 9, false, Image.FORMAT_RGB8, smooth.get_data())
	# The fifth column is only visible to the outer strip. Losing 44
	# levels at row 102 drops the mean by 11 against a cheek of 200.
	lined.set_pixel(4, 5, Color8(156, 156, 156))
	var hold: Array[Image] = []
	hold.resize(39)
	hold.fill(smooth)
	for i: int in range(33, 39):
		hold[i] = lined
	check(Street._check_lid_hold(hold, Vector2i.ZERO), "seven clean draws in the last block")
	hold[32] = lined
	check(not Street._check_lid_hold(hold, Vector2i.ZERO), "only six clean late draws despite 32 clean overall")
	hold.fill(smooth)
	hold.pop_back()
	check(not Street._check_lid_hold(hold, Vector2i.ZERO), "incomplete final block")


func test_eye_warmth_is_relative_to_cheek_and_exposure() -> void:
	var patch := Image.create(3, 7, false, Image.FORMAT_RGB8)
	patch.fill(Color.BLACK)
	check(is_inf(Street.eye_warmth(patch, Vector2i.ZERO)), "clipped shadows")
	for v: int in [20, 40]:
		patch.fill_rect(Rect2i(0, 5, 3, 2), Color8(3 * v, 2 * v, v))
		patch.fill_rect(Rect2i(0, 0, 3, 2), Color8(3 * v / 2, v, v / 2))
		check_near(Street.eye_warmth(patch, Vector2i.ZERO), 0.0, 0.001, "same tint in shadow")
		patch.fill_rect(Rect2i(0, 0, 3, 2), Color8(4 * v, v, v))
		check_near(Street.eye_warmth(patch, Vector2i.ZERO), 1.0 / 3.0, 0.001, "red lash over warm skin")


func test_unbroken_lower_lid_still_rejects_a_red_shadow() -> void:
	var frame := _frame(100, 180)
	var samples: Array[Image] = []
	samples.resize(13)
	samples.fill(frame)
	check(Street._check_lid(samples, Vector2i.ZERO), "neutral shadow")
	frame.fill_rect(Rect2i(0, 2, 4, 1), Color8(172, 70, 64))
	frame.fill_rect(Rect2i(0, 3, 4, 1), Color8(222, 120, 114))
	var pair := Capture.lower_lid_falloff(frame, Vector2i.ZERO)
	check(pair.x <= 0.05 and pair.y >= 0.35, "the brightness profile alone passes")
	check(not Street._check_lid(samples, Vector2i.ZERO), "red cast relative to the cheek")


func test_iris_step_uses_both_edges_and_scales_with_exposure() -> void:
	var patch := Image.create(7, 7, false, Image.FORMAT_RGB8)
	var centre := Vector2i(3, 1)
	patch.fill(Color.BLACK)
	check(is_inf(Street.iris_edge_step(patch, centre)), "clipped cheek")
	for value: int in [100, 200]:
		patch.fill(Color8(value, value, value))
		for x: int in 7:
			var shade := value - (3 - absi(x - 3)) * value / 10
			patch.fill_rect(Rect2i(x, 0, 1, 3), Color8(shade, shade, shade))
		check_near(Street.iris_edge_step(patch, centre), 0.10, 0.001, "gradual roll into the corners")
		for x: int in [0, 6]:
			patch.set_pixel(x, 1, Color.BLACK)
			check_near(Street.iris_edge_step(patch, centre), 1.0 / 3.0 - 0.10, 0.001, "single-row change averaged over the iris")
			patch.set_pixel(x, 1, Color8(value, value, value))


func test_walker_iris_needs_lid_shade_and_a_soft_visible_centre_together() -> void:
	var eye := Vector2i(4, 3)
	var good := Image.create(9, 10, false, Image.FORMAT_RGB8)
	good.fill(Color8(200, 200, 200))
	good.fill_rect(Rect2i(0, 0, 9, 2), Color8(180, 180, 180))
	good.fill_rect(Rect2i(6, 0, 3, 2), Color8(150, 150, 150))
	good.fill_rect(Rect2i(1, 2, 7, 3), Color8(136, 136, 136))
	good.fill_rect(Rect2i(3, 2, 3, 3), Color8(100, 100, 100))
	var samples: Array[Image] = []
	samples.resize(Street.SAMPLES)
	samples.fill(good)
	var bad := good.duplicate() as Image
	for i: int in 6:
		samples[i] = bad
	# Inner then outer flank. Test excess isolation, lost iris and a sharp edge
	# independently. The sharp pair has the same mean contrast as the good one.
	for pair: Vector2i in [Vector2i(144, 160), Vector2i(108, 108), Vector2i(160, 112)]:
		for x: int in [2, 6]:
			bad.fill_rect(Rect2i(x, 2, 1, 3), Color8(pair.x, pair.x, pair.x))
		for x: int in [1, 7]:
			bad.fill_rect(Rect2i(x, 2, 1, 3), Color8(pair.y, pair.y, pair.y))
		check(Street.walker_eye_passes(bad, eye, 1), "the brow and pupil alone still pass")
		check(Street._check_walker_eye(samples, eye, 1), "seven matching draws")
		var wrong_lid := good.duplicate() as Image
		wrong_lid.fill_rect(Rect2i(6, 0, 3, 2), Color8(180, 180, 180))
		samples[6] = wrong_lid
		check(not Street._check_walker_eye(samples, eye, 1), "separate majorities cannot pass")
		samples[6] = good
	samples.fill(good)
	samples.pop_back()
	check(not Street._check_walker_eye(samples, eye, 1), "incomplete hold")


func test_iris_step_needs_a_majority_of_soft_edges() -> void:
	var sharp := Image.create(7, 7, false, Image.FORMAT_RGB8)
	sharp.fill(Color8(100, 100, 100))
	sharp.fill_rect(Rect2i(2, 0, 3, 3), Color8(60, 60, 60))
	var soft := sharp.duplicate() as Image
	for x: int in [1, 5]:
		soft.fill_rect(Rect2i(x, 0, 1, 3), Color8(80, 80, 80))
	var samples: Array[Image] = []
	for i: int in Street.SAMPLES:
		samples.append(soft if i % 2 == 0 else sharp)
	check(Street._check_iris(samples, Vector2i(3, 1)), "seven frames retain a soft edge")
	samples[0] = sharp
	check(not Street._check_iris(samples, Vector2i(3, 1)), "a square edge in seven frames")


func test_profile_fold_needs_a_taper_beyond_the_eye() -> void:
	var frame := Image.create(6, 8, false, Image.FORMAT_RGB8)
	for level: int in [100, 200]:
		var skin := Color8(level, level, level)
		var core := skin * Color(0.6, 0.6, 0.6)
		var eye := Vector2i(0, 1)
		frame.fill(skin)
		frame.fill_rect(Rect2i(0, 0, 3, 3), core)
		frame.fill_rect(Rect2i(3, 0, 1, 3), Color.BLACK)
		check(not Street.profile_fold_passes(Street.profile_fold(frame, eye)), "single dark column")
		frame.fill_rect(Rect2i(3, 0, 3, 3), core)
		check(not Street.profile_fold_passes(Street.profile_fold(frame, eye)), "uniform dark bar")
		for x: int in range(2, 6):
			var v := roundi(level * (14 + x) / 20.0)
			frame.fill_rect(Rect2i(x, 0, 1, 3), Color8(v, v, v))
		var band := Street.profile_fold(frame, eye)
		check_near(band.x, 0.40, 0.001, "iris against cheek")
		check_near(band.y, 0.20, 0.001, "corner next to iris")
		check_near(band.z, 0.10, 0.001, "median of three outer columns")
		check(Street.profile_fold_passes(band), "taper across multiple columns")
		frame.flip_x()
		check_eq(Street.profile_fold(frame, Vector2i(5, 1), -1), band, "opposite profile")
		frame.fill_rect(Rect2i(3, 0, 1, 3), skin)
		check(not Street.profile_fold_passes(Street.profile_fold(frame, Vector2i(5, 1), -1)), "gap before fold")
