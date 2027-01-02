extends "res://devtools/people_preview.gd"
## Paused five-metre walk. Pass <directory> [walk|residents|curls|age] [Laptop|Medium]
## Use "curls" for the five walk identities with the same curly cut.
## Append "pan" to "residents Laptop" to check hair stability at walking distance.
## Use "shade" to isolate skylight, or "side" for alternate headings in low sun.
## Append "check-temple" to "residents Medium side" for the lighting regression.
## Append "check-jaw" to "residents Medium side" for the jaw shadow.
## Append "check-mouth" to "curls Medium side" or "curls Laptop side" to pan across a profile.
## Run residents with Medium (sun) or Laptop (shade) and blink-open, blink-shut
## or blink-pulse in separate processes with --fixed-fps 60 --disable-render-loop.
## Blink-pulse checks for isolated dark and bright pixels during closure and reopening.
## Use "residents Medium check-lid" for the lower eyelid and open iris contrast.
## Append "check-tied" to "residents Medium check-lid" for the gathered hair
## or to "residents Laptop shade" for the dark crown, side and ponytail.
## Append "check-rest" to "residents Medium check-lid" for two resting mouths.
## Use "residents Laptop speech" to check five open mouths in shade.
## Use "residents Laptop moustache" to check the dark tips above a speaking lip.
## Use "residents Laptop shade check-socket" for the shadow area, tint and return to skin in shade.
## Use "age Medium check-age" for the cheek. Insert "side" before
## "check-age" for the temple and nape pan on Medium or Laptop.
## Use "age Medium skyline" to check the scalp against a bright sky in shade.
## Use "age Laptop silver" to inspect the upper edge of a pale beard.
## Use "age Laptop receding" or "age Medium receding" to check scalp shading and thinning hair.
## Use "age Medium bridge" or "age Laptop bridge" for a frontal nose and open eyes in diffuse light.
## Use "age Laptop forelock" or "age Medium forelock" for the cropped hairline and stubble in a frontal pan.
## Use "age Laptop nape" or "age Medium nape" for the same pan in profile.
## Use "oblique" or "crown" instead of "nape" for front or rear three-quarter pans.
## Append "check-dark" to forelock or oblique for the black cut instead of silver.
## The four silver pans report the continuous crown span and vertical movement.
## The forelock and oblique pans also check the hooded top for folds and flicker.
## Use "age Medium glance" or "age Laptop glance" to check the lip and follow a spontaneous look.
## Use "residents Medium trim" in side light or "residents Laptop trim" in shade
## for five cropped styles. Track the centre neckline across a nine-frame pan.
## Use "stride" to track the centre walker for another 0.4 s.
## Use "turn" for a profile glance while tracking the second walker.
## Use "trees" to compare the same walkers against streamed vegetation.
## For a fixed head run "gaze Medium" once per direction, appending
## left, centre, right, closed-left or closed-right in separate launches.
## Run with --fixed-fps 60 --disable-render-loop. Omit preset for the original light.

# Append "residents" to replay appearance fields from the native suburb
# seed 7 at 08:15. Use local slots in place of world IDs. Three of the
# five share a trouser colour. This also exercises curly and tied hair.
const RESIDENTS: Array[Dictionary] = [
	{"id": 24, "appearance_seed": 2701165020404226016, "sex": 0, "age_years": 38, "occupation": 2,
		"height_m": 1.6065884, "build": 122, "skin": 32, "hair_style": 5, "hair_color": 5, "flags": 0,
		"top_rgb": Color8(150, 40, 50), "bottom_rgb": Color8(150, 130, 100)},
	{"id": 5, "appearance_seed": -4267738453944991564, "sex": 0, "age_years": 22, "occupation": 2,
		"height_m": 1.6265987, "build": 77, "skin": 162, "hair_style": 4, "hair_color": 0, "flags": 0,
		"top_rgb": Color8(40, 40, 44), "bottom_rgb": Color8(90, 80, 70)},
	{"id": 19, "appearance_seed": -221004274964534385, "sex": 1, "age_years": 36, "occupation": 2,
		"height_m": 1.7780534, "build": 96, "skin": 97, "hair_style": 0, "hair_color": 3, "flags": 2,
		"top_rgb": Color8(60, 60, 66), "bottom_rgb": Color8(90, 80, 70)},
	{"id": 3, "appearance_seed": 8754299810890903505, "sex": 0, "age_years": 42, "occupation": 2,
		"height_m": 1.5637444, "build": 195, "skin": 78, "hair_style": 2, "hair_color": 4, "flags": 0,
		"top_rgb": Color8(230, 230, 226), "bottom_rgb": Color8(90, 80, 70)},
	{"id": 1, "appearance_seed": -4971822072499945712, "sex": 1, "age_years": 35, "occupation": 6,
		"height_m": 1.7179351, "build": 93, "skin": 130, "hair_style": 3, "hair_color": 1, "flags": 0,
		"top_rgb": Color8(60, 120, 190), "bottom_rgb": Color8(150, 130, 100)},
]


# First walker uses the appearance of a resident walking through suburb 7 at 17:15.
# Include both light and dark receding hair, a younger control, and full cuts.
const AGE_CAST: Array[Dictionary] = [
	{"id": 61, "appearance_seed": 3228521558039840543, "sex": 1, "age_years": 61, "occupation": 2,
		"height_m": 1.85610938, "build": 166, "skin": 116, "hair_style": 3, "hair_color": 6, "flags": 0,
		"top_rgb": Color8(150, 40, 50), "bottom_rgb": Color8(90, 80, 70)},
	{"id": 62, "appearance_seed": 119, "sex": 1, "age_years": 72, "occupation": 5,
		"height_m": 1.70, "build": 115, "skin": 36, "hair_style": 3, "hair_color": 7, "flags": 1,
		"top_rgb": Color8(115, 107, 89), "bottom_rgb": Color8(77, 72, 64)},
	{"id": 63, "appearance_seed": 51, "sex": 0, "age_years": 67, "occupation": 5,
		"height_m": 1.65, "build": 130, "skin": 91, "hair_style": 0, "hair_color": 6, "flags": 0,
		"top_rgb": Color8(147, 82, 84), "bottom_rgb": Color8(90, 80, 70)},
	{"id": 64, "appearance_seed": 72, "sex": 1, "age_years": 35, "occupation": 2,
		"height_m": 1.82, "build": 115, "skin": 184, "hair_style": 3, "hair_color": 0, "flags": 0,
		"top_rgb": Color8(130, 150, 185), "bottom_rgb": Color8(71, 71, 75)},
	{"id": 65, "appearance_seed": 247, "sex": 0, "age_years": 77, "occupation": 5,
		"height_m": 1.60, "build": 187, "skin": 196, "hair_style": 4, "hair_color": 6, "flags": 0,
		"top_rgb": Color8(93, 118, 115), "bottom_rgb": Color8(87, 72, 81)},
]

# Over two seconds the walkers cover 2.56 m. Keep the tracked path and
# give the other four room to drift without crossing their neighbours.
const WALK_SPACING := 0.95
const WALK_SPEED := 1.28
const GLANCE_YAWS: Array[float] = [0.26, 0.19, 0.12, 0.33, 0.25]


func _run(mode: String) -> void:
	_env()
	BenchUtil.set_render_size(Vector2i(1600, 900))
	var args := OS.get_cmdline_user_args()
	var variant: String = args[3] if args.size() > 3 else ""
	var valid := variant in ["", "shade", "side", "pan", "stride", "trees", "turn"]
	if variant in ["bridge", "glance", "receding", "forelock", "nape", "crown", "oblique"]:
		valid = mode == "age" and args[2].capitalize() in ["Laptop", "Medium"]
	if variant == "skyline":
		valid = mode == "age" and args[2].capitalize() == "Medium"
	if variant == "silver":
		valid = mode == "age" and args[2].capitalize() == "Laptop"
	var blink_test := variant in ["blink-open", "blink-shut", "blink-pulse"]
	if variant == "trim" or blink_test:
		valid = mode == "residents" and args[2].capitalize() in ["Laptop", "Medium"]
	if variant == "check-lid":
		valid = mode == "residents" and args[2].capitalize() == "Medium"
	if variant in ["speech", "moustache"]:
		valid = mode == "residents" and args[2].capitalize() == "Laptop"
	var verify_dark := args.has("check-dark")
	if verify_dark and (mode != "age" or variant not in ["forelock", "oblique"]):
		push_error("Black hair check needs an age forelock or oblique pan")
		quit(1)
		return
	var laptop_shade := mode == "residents" and variant == "shade" and args[2].capitalize() == "Laptop"
	var verify_tied := args.has("check-tied")
	if verify_tied and not (laptop_shade or (variant == "check-lid" and valid)):
		push_error("Tied hair needs residents Medium check-lid or residents Laptop shade")
		quit(1)
		return
	var verify_rest := args.has("check-rest")
	if verify_rest and (variant != "check-lid" or not valid):
		push_error("Resting mouths need residents Medium check-lid")
		quit(1)
		return
	var verify_socket := args.has("check-socket")
	if verify_socket and not laptop_shade:
		push_error("Socket regression needs residents Laptop shade")
		quit(1)
		return
	if mode == "gaze":
		valid = variant in ["left", "centre", "right", "closed-left", "closed-right"]
	var verify_age := args.has("check-age")
	if verify_age:
		var side_view := variant == "side" and args[2].capitalize() in ["Medium", "Laptop"]
		var front_view := variant == "check-age" and args[2].capitalize() == "Medium"
		if mode != "age" or not (side_view or front_view):
			push_error("Age regression needs age Medium or a side view on Medium or Laptop")
			quit(1)
			return
		valid = true
	var verify_jaw := args.has("check-jaw")
	var verify_mouth := args.has("check-mouth")
	if verify_mouth and (mode != "curls" or variant != "side" or args[2].capitalize() not in ["Laptop", "Medium"]):
		push_error("Mouth regression needs curls with Laptop or Medium side light")
		quit(1)
		return
	if verify_jaw and (mode != "residents" or variant != "side" or args[2].capitalize() != "Medium"):
		push_error("Jaw regression needs residents Medium side")
		quit(1)
		return
	if not valid:
		push_error("Unknown five-metre variant " + variant)
		quit(1)
		return
	if args.size() > 2:
		var settings: Node = root.get_node("Settings")
		var preset: int = settings.PRESET_NAMES.find(args[2].capitalize())
		if not settings.is_preset(preset):
			push_error("Unknown preset " + args[2])
			quit(1)
			return
		settings.apply_preset(preset)
		for node in root.get_children():
			if node is WorldEnvironment:
				settings.apply_to_environment(node.environment)
				if variant == "skyline":
					# Hold sky lighting constant and place the actors against
					# a bright horizon to expose screen-space diffusion bands.
					node.environment.background_mode = Environment.BG_COLOR
					node.environment.background_color = Color(1.12, 1.16, 1.20)
				if variant in ["bridge", "receding", "forelock", "nape", "crown", "oblique"]:
					# Fill from the street around the subject, without direct sun.
					node.environment.ambient_light_sky_contribution = 0.35
					node.environment.ambient_light_color = Color.WHITE
			elif node is DirectionalLight3D:
				settings.apply_to_sun(node)
				var shaded := variant in ["shade", "skyline", "speech", "moustache", "bridge",
						"receding", "forelock", "nape", "crown", "oblique"]
				if shaded or ((variant == "trim" or blink_test) and args[2].capitalize() == "Laptop"):
					node.visible = false
				elif variant in ["side", "turn", "trim", "silver"]:
					node.rotation = Vector3(deg_to_rad(-24.0), deg_to_rad(74.0), 0.0)
		print("Preset ", settings.PRESET_NAMES[preset], " scale ", root.scaling_3d_scale,
			" upscaler ", settings.Upscaler.keys()[settings.effective_upscaler()])
	RenderingServer.render_loop_enabled = false
	if variant == "receding":
		var passed := await _receding()
		if not passed:
			push_error("Repeated dark notches in the receding hair behind the ear")
		quit(0 if passed else 1)
		return
	if variant in ["speech", "moustache"]:
		var passed := await _speech(variant == "moustache")
		if not passed:
			push_error("Lost lip separation or a heavy opening across the speaking cast")
		quit(0 if passed else 1)
		return
	if variant in ["forelock", "nape", "crown", "oblique"]:
		var passed := await _short_pan(variant, args[2].capitalize() == "Laptop", verify_dark)
		if not passed:
			push_error("Short haircut failed the %s pan" % variant)
		quit(0 if passed else 1)
		return
	if mode == "gaze":
		await _gaze(variant)
		quit()
		return
	var steps := PackedVector3Array()
	for i: int in 5:
		var d: Dictionary
		if mode == "residents":
			d = RESIDENTS[i]
		elif mode == "age":
			# Centre the same suburb walker under the frontal camera.
			var slot: int = 2 - i if variant == "bridge" and i <= 2 else i
			if variant == "silver" and i in [1, 2]:
				slot = 3 - i
			d = AGE_CAST[slot]
		else:
			d = BodyParams.canonical(["male", "female", "male", "female", "elder"][i])
			d.appearance_seed = [52, 51, 43, 442, 119][i]
			if mode == "curls":
				d.hair_style = BodyParams.HAIR_CURLY
		var yaw: float = [0.76, -0.35, 0.0, 0.33, -1.2][i]
		if variant in ["side", "turn"]:
			yaw = [-1.03, 1.23, 0.78, -0.87, 0.48][i]
		if variant == "silver" and i == 2:
			# Keep the glasses and add a full beard on the centre walker.
			d = d.duplicate()
			d.flags = int(d.flags) | BodyParams.FLAG_BEARD
			yaw = 1.38
		if variant == "trim":
			d = d.duplicate()
			d.hair_style = BodyParams.HAIR_SHORT
			d.hair_color = [0, 1, 2, 3, 5][i]
			yaw = [1.90, -1.9, 2.9, -1.42, 1.46][i]
		if variant == "glance":
			yaw = GLANCE_YAWS[i]
		var end := Vector3((i - 2) * WALK_SPACING, 0, 0)
		var step := Vector3(sin(yaw), 0, cos(yaw)) * WALK_SPEED / 60.0
		steps.append(step)
		var ticks := 56 + i * 9
		if variant == "glance":
			# Four ticks before each walker's first spontaneous look.
			# Leave look_at_dir unset so the eyes can lead the neck.
			ticks = [98, 34, 24, 27, 54][i]
		_person(d, end - step * ticks, yaw)
		var pose := poses[i]
		pose.activity = HumanPose.ACT_WALK
		for t: int in ticks:
			pose.pos += step
			pose.update(1.0 / 60)
		rigs[i].global_transform = pose.root
		rigs[i].apply_pose(pose)
	cam.position = Vector3(0, 1.55, 5)
	cam.fov = 42
	cam.look_at(Vector3(0, 0.94, 0))
	if blink_test:
		quit(0 if await _blink_strip(variant) else 1)
		return
	if variant == "trees":
		_tree_line()
	for i: int in 8:
		await process_frame
		RenderingServer.force_draw(false, 1.0 / 60)
	var image := root.get_texture().get_image()
	BenchUtil.save_image(image, out_dir.path_join("walk42.png"))
	if variant == "skyline":
		if image.get_size() != Vector2i(1600, 900):
			push_error("Skyline regression needs a 1600×900 capture")
			quit(1)
			return
		var passed := true
		for x: int in [351, 1024]:
			var ridge := scalp_ridge(image, Vector2i(x, 200), 100)
			print("Scalp at x=%d, median ridge %.2f" % [x, ridge])
			passed = passed and ridge <= 3.0
		if not passed:
			push_error("Bright band or missing scalp against the sky")
		quit(0 if passed else 1)
		return
	if variant == "silver":
		if image.get_size() != Vector2i(1600, 900):
			push_error("Silver beard regression needs a 1600×900 capture")
			quit(1)
			return
		var edge := silver_edge(image, Rect2i(812, 318, 10, 17))
		print("Silver beard step %.2f, cheek contrast %.2f" % [edge.x, edge.y])
		if edge.x > 12.0 or edge.y < 22.0:
			push_error("Abrupt or missing silver beard")
			quit(1)
			return
		quit()
		return
	if variant == "trim":
		if image.get_size() != Vector2i(1600, 900) or not await _pan(image, "trim"):
			push_error("Missing, hard or unstable neckline at five metres")
			quit(1)
			return
		quit()
		return
	if laptop_shade and (verify_tied or verify_socket) and image.get_size() != Vector2i(1600, 900):
		push_error("Shade regression needs a 1600×900 capture")
		quit(1)
		return
	if laptop_shade and verify_tied:
		var crown := shaded_tied_crown(image)
		print("Shaded crown to forehead %.3f, lock contrast %.1f%%" % [crown.x, 100.0 * crown.y])
		if crown.x < 0.17 or crown.x > 0.34 or crown.y < 0.075 or crown.y > 0.24:
			push_error("Dark tied hair lost its shade or lock contrast")
			quit(1)
			return
		var side_level := shaded_tied_side(image)
		print("Hair above the ear to forehead %.3f" % side_level)
		if side_level < 0.13 or side_level > 0.34:
			push_error("Dark tied hair above the ear is crushed or washed out")
			quit(1)
			return
		var tail := shaded_ponytail(image)
		print("Ponytail to forehead, upper and middle ", tail)
		if minf(tail.x, tail.y) < 0.13 or maxf(tail.x, tail.y) > 0.30:
			push_error("Ponytail disappears into shadow or catches too much light")
			quit(1)
			return
	# Only the centre walker is frontal. Report contrast on normal captures.
	# The optional regression needs the calibrated cast, light and preset.
	var verify_temple := args.has("check-temple")
	if mode == "residents" and variant == "side" and args[2].capitalize() == "Medium" and image.get_size() == Vector2i(1600, 900):
		var worst := 0.0
		for patch: Rect2i in [Rect2i(794, 300, 6, 10), Rect2i(1244, 293, 6, 27)]:
			var step := temple_step(image, patch)
			print("Temple at %s, largest row step in luma %.2f and red minus blue %.2f" % [patch.position, step.x, step.y])
			worst = maxf(worst, maxf(step.x, step.y))
		if verify_temple:
			# Reject a missing or washed-out face as well as a hard seam.
			var eye := minf(eye_shadow(image, Vector2i(810, 298)).x, eye_shadow(image, Vector2i(1259, 309)).x)
			if worst >= 5.0 or eye < 0.15:
				push_error("Temple step %.2f, weaker eye contrast %.2f" % [worst, eye])
				quit(1)
				return
	elif verify_temple:
		push_error("Temple regression needs residents Medium side at 1600×900")
		quit(1)
		return
	if verify_age:
		if image.get_size() != Vector2i(1600, 900):
			push_error("Age regression needs a 1600×900 capture")
			quit(1)
			return
		if variant == "side":
			var bands := temple_bands(image, Vector2i(363, 265))
			print("Grey temple bands %.1f%%, local variation %.1f%%" % [100.0 * bands.x, 100.0 * bands.y])
			if bands.x > 0.06 or bands.y < 0.025 or bands.y > 0.11:
				push_error("Striped or featureless hair above the ear")
				quit(1)
				return
		else:
			var high := hair_sample(image, Vector2i(353, 278)).y
			var low := hair_sample(image, Vector2i(348, 284)).y
			print("Upper cheek minus lower cheek luma %.2f" % (high - low))
			if high - low < 5.0 or high - low > 20.0:
				push_error("Flat or sharply hollowed cheek on the older walker")
				quit(1)
				return
	if verify_jaw:
		if image.get_size() != Vector2i(1600, 900):
			push_error("Jaw regression needs residents Medium side at 1600×900")
			quit(1)
			return
		var profile := jaw_dip(image, Vector2i(349, 348), Vector2i(5, 5))
		var tied := jaw_dip(image, Vector2i(575, 354), Vector2i(-4, 5))
		print("Jaw shadow in profile %.1f%% and on tied walker %.1f%%" % [profile * 100.0, tied * 100.0])
		if profile < 0.09 or profile > 0.24 or tied < 0.16 or tied > 0.35:
			push_error("Jaw shadow missing or too strong")
			quit(1)
			return
		# Stay inside the bearded walker's silhouette, including the shifts.
		var patch := beard_shadow(image, Vector2i(803, 324))
		print("Beard low band %.0f of 195 px, floor %.1f%% of neck light" % [patch.x, 100.0 * patch.y])
		if patch.x > 48.0 or patch.y < 0.24 or patch.y > 0.52:
			push_error("Flat or washed-out beard below the jaw")
			quit(1)
			return
	if verify_mouth:
		if image.get_size() != Vector2i(1600, 900):
			push_error("Mouth regression needs a 1600×900 capture")
			quit(1)
			return
	# Six open eyes with a visible cheek below, across the five residents.
	const EYES := [Vector2i(356, 327), Vector2i(572, 333), Vector2i(792, 298),
		Vector2i(807, 298), Vector2i(1031, 338), Vector2i(1236, 308)]
	if variant == "check-lid":
		if image.get_size() != Vector2i(1600, 900):
			push_error("Lid regression needs a 1600×900 capture")
			quit(1)
			return
		# The near eye of the red-haired walker. Require a curved falloff
		# without letting a faded iris or a thin line pass the same check.
		var centre := Vector2i(356, 326)
		var step := lower_lid_step(image, centre)
		var band := eye_band(image, centre)
		print("Lower lid step %.1f%%, centre contrast %.1f%%, width %d px" % [100.0 * step, 100.0 * band.x, band.y])
		if step > 0.31 or band.x < 0.50 or band.y < 5:
			push_error("Lower lid step too steep or eye too faint in the Medium walk")
			quit(1)
			return
		# The black jacket's near eye had a bright strip between brow
		# and lash. Measure both against the same forehead patch so a
		# faded brow alone cannot fix the gap.
		var brow := brow_profile(image, EYES[1])
		var upper_shadow := brow.x - brow.y
		print("Upper lid shade %.1f%%, lift from brow %.1f%%" % [100.0 * upper_shadow, 100.0 * brow.y])
		if upper_shadow < 0.10 or upper_shadow > 0.25 or absf(brow.y) > 0.10:
			push_error("Upper lid too bright or lost in shadow in the Medium walk")
			quit(1)
			return
		var contrasts: Array[float] = []
		for at: Vector2i in EYES:
			contrasts.append(iris_patch(image, at).x)
		contrasts.sort()
		var typical := 0.5 * (contrasts[2] + contrasts[3])
		print("Iris contrast, median %.1f%%, weakest %.1f%%" % [100.0 * typical, 100.0 * contrasts[0]])
		if typical < 0.11 or contrasts[0] < 0.045:
			push_error("The open iris blends into its corners in the Medium walk")
			quit(1)
			return
		if verify_tied:
			var locks := tied_bands(image, Vector2i(561, 311))
			print("Tied hair variation %.1f%% and highlight %.1f%%" % [100.0 * locks.x, 100.0 * locks.y])
			if locks.x > 0.080 or locks.x < 0.030 or locks.y < 0.15:
				push_error("Grooved or featureless tied hair")
				quit(1)
				return
			var loose := tied_bands(image, Vector2i(1016, 316))
			print("Loose hair variation %.1f%% and highlight %.1f%%" % [100.0 * loose.x, 100.0 * loose.y])
			if loose.x < 0.030 or loose.y < 0.075:
				push_error("Missing locks on loose blond hair")
				quit(1)
				return
		if verify_rest:
			# Two relaxed mouths in the same light. Keep the central opening
			# readable without turning the oblique lip into a dark stripe.
			var front := lip_crease(image, Vector2i(799, 315)).y
			var oblique := lip_crease(image, Vector2i(564, 348)).y
			print("Resting lip dip, front %.1f and oblique %.1f" % [front, oblique])
			if front < 33.0 or front > 53.0 or oblique < 36.0 or oblique > 58.0:
				push_error("Resting lip contrast outside the Medium range")
				quit(1)
				return
	if mode == "curls" and variant in ["", "side"] and args.size() > 2 and args[2].capitalize() == "Medium":
		var side := variant == "side"
		var lit := hair_sample(image, Vector2i(1263, 287) if side else Vector2i(1244, 286))
		var shade := hair_sample(image, Vector2i(1230, 302) if side else Vector2i(1267, 306))
		print("White hair, sheltered minus lit %.1f pp, luma %.1f to %.1f" % [
			100.0 * (shade.x - lit.x), lit.y, shade.y])
	if variant not in ["side", "turn"] and args.size() > 2 and image.get_size() == Vector2i(1600, 900):
		if mode == "residents" and args[2].capitalize() == "Laptop":
			_report_lids(image, 792, 807, 298)
			if variant in ["", "pan", "shade"]:
				var start := Vector2i(569, 332)
				print("Gaze contrast at %s, %.1f%% of cheek luma" % [start, 100.0 * gaze_contrast(image, start)])
			if variant in ["shade", "pan"]:
				var dark: Array[int] = []
				var blue: Array[float] = []
				var tints: Array[float] = []
				var remaining := 0.0
				var deepest := 0.0
				var trough := 0.0
				var weakest := 1.0
				for centre: Vector2i in EYES:
					dark.append(dark_eye_pixels(image, centre))
					blue.append(iris_patch(image, centre).y)
					tints.append(iris_tint(image, centre))
					var lid := lower_lid_shadow(image, centre)
					remaining += lid.x
					weakest = minf(weakest, lid.y)
					deepest = maxf(deepest, lid.x)
					trough = maxf(trough, lower_lid_shadow(image, centre, 3).x)
					var shadow := eye_shadow(image, centre)
					var band := eye_band(image, centre)
					print("Eye at %s: centre/skin %.1f%%, ends/centre %.1f%%" % [
						centre, 100.0 * shadow.x, 100.0 * shadow.y])
					print("    two-row contrast %.1f%%, width %d px" % [100.0 * band.x, band.y])
				remaining /= EYES.size()
				print("Lower lid shadow %.1f%%, weakest eye contrast %.1f%%" % [100.0 * remaining, 100.0 * weakest])
				# The mean can hide a pooled shadow on just one eye.
				print("Deepest lower lid shadow %.1f%%" % (100.0 * deepest))
				# By the next row the rim should blend into the cheek.
				# Check each eye so brightening the rest cannot hide a line.
				print("Deepest cheek-side shadow %.1f%%" % (100.0 * trough))
				if verify_socket and trough > 0.31:
					push_error("Lower lid shadow spreads onto the cheek")
					quit(1)
					return
				# With light reaching the corners, even the darkest lower
				# rim should lose at least half the contrast of the lash.
				if verify_socket and deepest > 0.50:
					push_error("A lower lid still merges into the socket in shade")
					quit(1)
					return
				if verify_socket and (remaining < 0.32 or remaining > 0.495 or weakest < 0.55):
					push_error("Abrupt, pooled or faded eye shadow in shade")
					quit(1)
					return
				if verify_socket:
					# In shade either frontal eye can already be darker than
					# the brow. Protect that side from pooling as well.
					for i: int in [1, 2, 3]:
						var profile := brow_profile(image, EYES[i])
						if profile.y > 0.10 or profile.x - profile.y > 0.50:
							push_error("Uneven upper lid shadow at %s in shade" % EYES[i])
							quit(1)
							return
					var shifts: Array[float] = []
					for at: Vector2i in EYES:
						shifts.append(eye_blue_shift(image, at))
					shifts.sort()
					var shift := 0.5 * (shifts[2] + shifts[3])
					print("Median eye minus surround blue share %.2f pp" % (100.0 * shift))
					# In the same diffuse light, some cheeks are barely
					# flushed and others carry noticeably more red.
					const CHEEKS := [Vector2i(353, 332), Vector2i(574, 339), Vector2i(789, 304),
						Vector2i(1028, 344), Vector2i(1240, 314)]
					const BRIDGES := [364, 564, 799, 1037, 1229]
					var colour: Array[float] = []
					for i: int in CHEEKS.size():
						var cheek: Vector2i = CHEEKS[i]
						var bridge := Vector2i(BRIDGES[i], cheek.y)
						colour.append(red_share(image, cheek) - red_share(image, bridge))
					colour.sort()
					print("Cheek minus bridge red share %.2f to %.2f pp" % [100.0 * colour.front(), 100.0 * colour.back()])
					if colour.front() > 0.015 or colour.back() < 0.022:
						push_error("Missing muted or flushed cheeks in the shaded cast")
						quit(1)
						return
					if shift < -0.035 or shift > 0.006:
						push_error("Eye too warm or blue relative to the surrounding skin in shade")
						quit(1)
						return
					# The two frontal eyes face the same light. Check each
					# outer lid separately so one cannot cancel the other.
					var left := outer_lid_light(image, EYES[2], -1)
					var right := outer_lid_light(image, EYES[3], 1)
					print("Outer lid lift %.1f%% and %.1f%% of cheek" % [100.0 * left, 100.0 * right])
					if minf(left, right) < 0.135 or maxf(left, right) > 0.32:
						push_error("Even socket shadow or bright patch at the outer lid")
						quit(1)
						return
				dark.sort()
				blue.sort()
				tints.sort()
				var area := 0.5 * (dark[2] + dark[3])
				var cast := 0.5 * (blue[2] + blue[3])
				print("Median dark area %.1f of 21 px, median blue minus red %.1f" % [area, cast])
				var tint := 0.5 * (tints[2] + tints[3])
				print("Median relative blue excess %.1f%%" % (100.0 * tint))
				if verify_socket and (area > 8.0 or cast > 5.5 or tint > 0.04):
					push_error("The eye shadow pools or turns blue in shade")
					quit(1)
					return
			var edge := beard_edge(image, Rect2i(788, 315, 6, 8))
			print("Beard cheek edge, mean steepest step %.2f, mean contrast %.2f" % [edge.x, edge.y])
		elif mode == "curls" and args[2].capitalize() == "Medium" and variant == "":
			for centre: Vector2i in [Vector2i(571, 343), Vector2i(799, 317)]:
				print("Lip crease at ", centre, " left / centre / right luma dip ", lip_crease(image, centre))
			for centre: Vector2i in [Vector2i(571, 336), Vector2i(800, 310)]:
				print("Nose at %s, central separation %.1f%% of tip" % [
					centre, 100.0 * nose_separation(image, centre)])
			for start: Vector2i in [Vector2i(576, 334), Vector2i(805, 310)]:
				var falloff := cheek_transition(image, start, 10)
				print("Cheek at %s, steepest two pixels %.1f%%, total drop %.1f%%" % [
					start, 100.0 * falloff.x, 100.0 * falloff.y])
		elif mode == "walk" and args[2].capitalize() == "Medium":
			_report_lids(image, 793, 807, 300)
	print("draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		" primitives ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	if variant == "glance":
		if image.get_size() != Vector2i(1600, 900):
			push_error("Glance check needs 1600×900")
			quit(1)
			return
		var centre := Vector2i(350, 290)
		var excess := lip_redness(image, centre)
		var dip := lip_crease(image, centre).y
		print("Lip red excess %.1f, centre luma dip %.1f" % [excess, dip])
		if excess > 14.0 or excess < -2.0 or dip < 20.0:
			push_error("Closed lip looks painted or has lost its seam")
			quit(1)
			return
	if variant == "bridge":
		if image.get_size() != Vector2i(1600, 900):
			push_error("Nasal bridge check needs 1600×900")
			quit(1)
			return
		for centre: Vector2i in [Vector2i(793, 283), Vector2i(810, 283)]:
			var shadow := eye_shadow(image, centre)
			print("Eye core and corner ratio ", shadow)
			if shadow.x < 0.55 or shadow.y < 0.19 or shadow.y > 0.44:
				push_error("Eye lost its dark centre or tapered corners")
				quit(1)
				return
		var under := tip_shadow(image, Vector2i(801, 293))
		var split := nose_separation(image, Vector2i(801, 293))
		print("Under tip %.1f%%, nostril separation %.1f%%" % [100.0 * under, 100.0 * split])
		if under < 0.19 or under > 0.37 or split < 0.03:
			push_error("Nose tip needs shelter above two distinct nostril shadows")
			quit(1)
			return
		if not await _pan(image, "bridge"):
			push_error("Temple, brow, eye centre or nasal side plane outside the diffuse light range")
			quit(1)
			return
	elif verify_age and variant == "side":
		if not await _pan(image, "age"):
			push_error("Unstable temple or ear relief outside the profile range")
			quit(1)
			return
	elif verify_mouth:
		var passed := await _pan(image, "mouth")
		if not passed:
			push_error("Missing crease, dark spot or flash on the stubbled profile")
			quit(1)
			return
	elif variant == "pan":
		if mode != "residents" or args[2].capitalize() != "Laptop" or image.get_size() != Vector2i(1600, 900):
			push_error("Pan measurement needs residents Laptop at 1600×900")
			quit(1)
			return
		await _pan(image)
	elif variant in ["stride", "turn", "glance"]:
		var subject := 0 if variant == "glance" else 2
		if variant == "turn":
			subject = 0 if mode == "age" else 1
			poses[subject].look_at_dir = Vector3(-0.07 if mode == "age" else 0.34, 0, 1)
		var calibrated := mode == "curls" and args[2].capitalize() == "Medium" and variant == "turn"
		var check_turn := mode == "residents" and args[2].capitalize() == "Medium" and variant == "turn"
		if check_turn and image.get_size() != Vector2i(1600, 900):
			push_error("Turn measurement needs a 1600×900 capture")
			quit(1)
			return
		if not await _stride(steps, subject, calibrated, variant == "glance", check_turn):
			push_error("The moving iris disappears during the five-metre turn")
			quit(1)
			return
	quit()


# Keep the walk pose fixed and drive just the eyes. Compare each pulse frame
# to the same gaze and jitter at zero and full turn blink. The spontaneous
# blink clock still runs in all three captures.
func _blink_strip(variant: String) -> bool:
	const CENTRES := [Vector2i(346, 327), Vector2i(579, 333), Vector2i(800, 298),
		Vector2i(1023, 338), Vector2i(1240, 308)]
	const SIZE := Vector2i(112, 110)
	var passed := true
	for frame: int in 30:
		var phase := clampf((frame - 10.0) / 4.0, 0.0, 1.0) - smoothstep(16.0, 23.0, float(frame))
		if variant != "blink-pulse":
			phase = 0.0 if variant == "blink-open" else 1.0
		var offset := lerpf(-0.015, 0.021, smoothstep(10.0, 17.0, float(frame)))
		for i: int in CENTRES.size():
			poses[i].turn_blink = phase
			poses[i].attention = Vector4(offset, 0, 0, 1)
			rigs[i].apply_pose(poses[i])
		await process_frame
		RenderingServer.force_draw(false, 1.0 / 60)
		if frame not in [10, 12, 14, 15, 16, 18, 20, 23, 29]:
			continue
		var raw := root.get_texture().get_image()
		if raw == null or raw.get_size() != Vector2i(1600, 900):
			push_error("Expected a 1600 by 900 frame for the eye strips")
			return false
		var strip := Image.create(SIZE.x * CENTRES.size(), SIZE.y, false, raw.get_format())
		for i: int in CENTRES.size():
			var crop := Rect2i(CENTRES[i] - Vector2i(56, 40), SIZE)
			strip.blit_rect(raw, crop, Vector2i(SIZE.x * i, 0))
		if strip.save_png(out_dir.path_join("blink%d.png" % frame)) != OK:
			push_error("Could not write eye strip")
			return false
		# At frame 12 the narrowing gap can leave a single isolated pupil
		# before either lid reaches its closed position. Also check the
		# open eye while temporal reconstruction retains the blink.
		if variant == "blink-pulse" and frame in [12, 14, 15, 16, 18, 20, 23, 29]:
			var peak := blink_isolation(strip)
			print("Blink frame %d isolated dark %.1f, bright %.1f" % [frame, peak.x, peak.y])
			if maxf(peak.x, peak.y) > 25.0:
				push_error("Isolated pixel in a moving lid at frame %d" % frame)
				passed = false
	return passed


# Six 9×6 eye patches in the five-resident strip. A lash can be much
# darker than the skin but continues into at least one adjacent pixel.
# Count a fleck only by how far it falls outside all four neighbours.
static func blink_isolation(strip: Image) -> Vector2:
	const OFFSETS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
	if strip.get_size() != Vector2i(560, 110):
		return Vector2(INF, INF)
	var peak := Vector2.ZERO
	for centre: int in [66, 161, 272, 287, 400, 500]:
		for y: int in range(38, 44):
			for x: int in range(centre - 4, centre + 5):
				var at := Vector2i(x, y)
				var value := _display_luma(strip.get_pixelv(at))
				var low := INF
				var high := -INF
				for offset: Vector2i in OFFSETS:
					var level := _display_luma(strip.get_pixelv(at + offset))
					low = minf(low, level)
					high = maxf(high, level)
				peak.x = maxf(peak.x, low - value)
				peak.y = maxf(peak.y, value - high)
	return peak


# Replay the street walker's glance with the short cut, holding the head
# still while the camera moves sideways one output pixel at a time.
func _short_pan(variant: String, laptop: bool, dark: bool) -> bool:
	const DT := 1.0 / 60.0
	var ident := AGE_CAST[0].duplicate()
	ident.hair_style = BodyParams.HAIR_SHORT
	if dark:
		ident.hair_color = 0
	_person(ident, Vector3.ZERO, 0.0)
	var rig := rigs[0]
	var pose := HumanPose.new(rig.params)
	pose.activity = HumanPose.ACT_WALK
	pose.outdoors = true
	pose.reported_speed = 1.49225807189941
	var step := Vector3.BACK * pose.reported_speed * DT
	pose.snap(-step * 122, 0.0)
	for tick: int in 122:
		pose.pos += step
		pose.update(DT)
	rig.global_transform = pose.root
	rig.apply_pose(pose)
	var pivot := Vector3.UP * rig.params.eye_y
	cam.fov = 42.0
	var yaw := pose._look_yaw
	if variant == "oblique":
		yaw -= 0.7
	elif variant == "nape":
		yaw -= 1.5
	elif variant == "crown":
		yaw -= 2.27
	cam.position = pivot + Vector3.BACK.rotated(Vector3.UP, yaw) * 5.0
	cam.look_at(pivot)
	var pitch := 10.0 * tan(deg_to_rad(cam.fov * 0.5)) / 900.0
	var peak := 0
	var shade: Array[float] = []
	var balance: Array[float] = []
	var nape: Array[float] = []
	var grooves: Array[int] = []
	var chin: Array[float] = []
	var seams: Array[float] = []
	var coherence: Array[float] = []
	var strength: Array[float] = []
	var corners: Array[float] = []
	var troughs: Array[float] = []
	var lip_ends: Array[float] = []
	var cheeks: Array[float] = []
	var gaze: Array[float] = []
	var grain: Array[float] = []
	var throat: Array[float] = []
	var depths: Array[float] = []
	var tips: Array[float] = []
	const CROWN_X := {"forelock": 800, "oblique": 802, "nape": 804, "crown": 801}
	var black_levels: Array[float] = []
	var lock_variation: Array[float] = []
	var temples: Array[float] = []
	var spans: Array[float] = []
	var apex: Array[float] = []
	# Keep the shoulder samples inside the red panels, away from the
	# neckline, centre zipper, moving outline and sleeve edge.
	var shoulders: Array[Vector2i] = []
	if variant == "forelock":
		shoulders = [Vector2i(754, 526), Vector2i(814, 526)]
	elif variant == "oblique":
		shoulders = [Vector2i(765, 528)]
	var fabric: Array[float] = []
	var fabric_peak := 0.0
	var widths: Array[int] = []
	var previous: Image
	for frame: int in range(-9, 9):
		if frame > 0:
			cam.translate_object_local(Vector3.RIGHT * pitch)
		await process_frame
		RenderingServer.force_draw(false, DT)
		if frame < 0:
			continue
		var image := root.get_texture().get_image()
		if image.get_size() != Vector2i(1600, 900):
			return false
		BenchUtil.save_image(image, out_dir.path_join("%s%d.png" % [variant, frame]))
		if dark:
			# Black hair disappears into the dark background of the
			# silver silhouette test. Track interior patches instead.
			var patches := dark_hair_patches(image, variant == "oblique", frame)
			black_levels.append(patches.x)
			lock_variation.append(patches.y)
			lock_variation.append(patches.z)
			temples.append(patches.z)
			continue
		var silhouette := crown_silhouette(image, Vector2i(CROWN_X[variant] - frame, 438), laptop)
		if silhouette.x > 0.0:
			spans.append(silhouette.x)
			apex.append(silhouette.y)
		for shoulder: Vector2i in shoulders:
			var origin := shoulder - Vector2i(frame, 0)
			fabric.append(shoulder_contrast(image, origin))
			if previous != null:
				var panel := Rect2i(origin, Vector2i(24, 24))
				fabric_peak = maxf(fabric_peak, pan_stats(previous, image, panel).y)
		if not shoulders.is_empty():
			previous = image
		if variant == "oblique":
			seams.append(temple_seam(image, Vector2i(798 - frame, 453)))
			var eye := Vector2i(810 - frame, 470)
			corners.append(eye_spread(image, eye))
			troughs.append(lower_lid_shadow(image, _eye_row(image, eye), 3).x)
			var locks := temple_texture(image, Vector2i(790 - frame, 454))
			coherence.append(locks.x)
			strength.append(locks.y)
		elif variant == "crown":
			var patch := Rect2i(788 - frame, 447, 24, 16)
			shade.append(crown_contrast(image, patch))
			nape.append(nape_width(image, Vector2i(791 - frame, 483)))
			var detail := rear_detail(image, Rect2i(779 - frame, 462, 14, 12))
			grooves.append(int(detail.x))
			grain.append(detail.y)
			# Check the band immediately above the ear separately. Broad
			# stripes here can survive even when the whole crown looks soft.
			var top := crown_contrast(image, Rect2i(790 - frame, 446, 10, 10))
			var ear := crown_contrast(image, Rect2i(801 - frame, 454, 10, 10))
			if top == 0.0:
				return false
			balance.append(ear / top)
			if previous != null:
				peak = maxi(peak, roundi(pan_stats(previous, image, patch).y))
			previous = image
		elif variant == "nape":
			shade.append(nape_shadow(image, Vector2i(782 - frame, 470)))
			throat.append(throat_step(image, Vector2i(807 - frame, 496)))
			# Keep the cheek sample on the face at this angle.
			corners.append(eye_spread(image, Vector2i(820 - frame, 470)))
			gaze.append(gaze_contrast(image, Vector2i(817 - frame, 470)))
		else:
			var patch := Rect2i(787 - frame, 438, 30, 25)
			var edge: Array[float] = []
			peak = maxi(peak, forelock_step(image, patch, edge))
			if peak > 6:
				print("Hairline step %d pixels at frame %d" % [peak, frame])
				return false
			# Keep the centre visible as the weaker corner fades.
			var mouth := Vector2i(803 - frame, 487)
			cheeks.append(stubble_level(image, mouth))
			var crease := lip_crease(image, mouth)
			if crease.y < 20.0 or crease.y > 47.0:
				push_error("Lost or overdrawn contact between the lips")
				return false
			lip_ends.append(minf(crease.x, crease.z) / crease.y)
			var profile := forelock_profile(edge, 16)
			throat.append(collar_step(image, Vector2i(794 - frame, 496)))
			chin.append(chin_step_share(image, Vector2i(802 - frame, 494)))
			depths.append(profile.x)
			widths.append(int(profile.y))
			tips.append(profile.z)
	# Report only complete pans. Never turn a missed edge into a perfect hold.
	if dark:
		black_levels.sort()
		lock_variation.sort()
		temples.sort()
		var texture := 0.5 * (lock_variation[8] + lock_variation[9])
		print("Short lock variation %.1f%% overall, %.1f%% at temple" % [100.0 * texture, 100.0 * temples[4]])
		# A textured crown can conceal a flat temple in the oblique pan.
		if texture < 0.065 or texture > 0.15 or temples[4] < 0.065:
			push_error("Short dark locks are flat or carved into ridges")
			return false
		print("Dark hair to forehead luma ratio %.3f to %.3f" % [black_levels[0], black_levels[8]])
		return black_levels[0] > 0.09 and black_levels[8] < 0.34 and black_levels[8] - black_levels[0] < 0.05
	if spans.size() == 9:
		spans.sort()
		print("Crown span %.0f px, vertical range %.2f px" % [spans[4], apex.max() - apex.min()])
	else:
		print("Crown span unavailable (%d/9 usable frames)" % spans.size())
	if not fabric.is_empty():
		print("Shoulder contrast %.2f%% to %.2f%%, peak step %.0f" % [
			100.0 * fabric.min(), 100.0 * fabric.max(), fabric_peak])
		var minimum := 0.015 if variant == "oblique" else 0.018
		if fabric.min() < minimum or fabric.max() > 0.05 or fabric_peak > 7.0:
			push_error("Flat, striped or flickering hoodie shoulder")
			return false
	if variant == "oblique":
		seams.sort()
		corners.sort()
		coherence.sort()
		strength.sort()
		print("Temple gradient coherence %.3f, RMS %.2f" % [coherence[4], strength[4]])
		# Long silver streaks reached 0.675 even on the softer Laptop pan.
		if coherence[4] > 0.65 or strength[4] < 8.0:
			push_error("Parallel grooves or lost texture over the ear")
			return false
		troughs.sort()
		print("Shadow three rows below the near eye %.1f%%" % (100.0 * troughs[4]))
		if troughs[4] < 0.02 or troughs[4] > 0.31:
			push_error("Washed out or merging lower lid on the older walker")
			return false
		print("Temple depression %.1f%%, near eye spread %.2f px" % [100.0 * seams[4], corners[4]])
		if seams[4] > 0.125 or corners[4] < 0.96 or corners[4] > 1.65:
			push_error("A dark seam at the temple, a pin-like iris or a heavy lash")
			return false
		return true
	if variant == "crown":
		shade.sort()
		print("Crown contrast %.2f%%, peak step %d" % [100.0 * shade[4], peak])
		nape.sort()
		print("Nape 20–80%% transition %.2f px" % nape[4])
		if nape[0] == 0.0 or nape[4] < 1.0 or nape[4] > 2.1:
			push_error("Nape edge is missing, hard or blurred")
			return false
		grooves.sort()
		grain.sort()
		print("Longest nape groove %d px, fine detail %.2f%%" % [grooves[4], 100.0 * grain[4]])
		if grooves[4] > 4 or grain[4] < 0.045:
			push_error("Deep horizontal groove or missing fine detail at the nape")
			return false
		balance.sort()
		print("Contrast above ear / upper crown %.2f" % balance[4])
		if balance[4] < 0.78 or balance[4] > 1.42:
			push_error("Hair above the ear is flat or striped relative to the crown")
			return false
		return shade[0] > 0.075 and shade[4] < 0.122 and peak <= 15
	if variant == "nape":
		corners.sort()
		gaze.sort()
		print("Profile eye spread %.2f px, gaze contrast %.1f%%" % [corners[4], 100.0 * gaze[4]])
		if corners[4] < 0.65 or corners[4] > 1.2 or gaze[4] < 0.20:
			push_error("Pin-like eye, heavy crease or lost pupil in profile")
			return false
		throat.sort()
		print("Upper throat step %.2f levels" % throat[4])
		if throat[4] > 6.0 or throat[4] < -25.0:
			push_error("Bright seam or heavy band below the jaw")
			return false
		print("Nape below crown %.1f%% to %.1f%%" % [100.0 * shade.min(), 100.0 * shade.max()])
		return shade.min() >= 0.18 and shade.max() <= 0.47 and shade.max() - shade.min() < 0.04
	throat.sort()
	print("Frontal throat to collar step %.2f levels" % throat[4])
	if throat[4] > 24.0:
		push_error("Shadow ends in a straight band above the collar")
		return false
	chin.sort()
	print("Sharpest two rows carry %.1f%% of chin contrast" % (100.0 * chin[4]))
	if chin[4] < 0.20 or chin[4] > 0.88:
		push_error("Flat chin or narrow stripe under the jaw")
		return false
	cheeks.sort()
	print("Median lower cheek luma %.1f%% of upper cheek on the weaker side" % (100.0 * cheeks[4]))
	if cheeks[4] < 0.84 or cheeks[4] > 0.97:
		push_error("Dark stubble band or lost shading beside the mouth")
		return false
	lip_ends.sort()
	print("Weaker mouth corner %.1f%% of the centre dip" % (100.0 * lip_ends[4]))
	if lip_ends[4] < 0.10 or lip_ends[4] > 0.70:
		push_error("Missing corner or untapered lip on the older walker")
		return false
	print("Largest hairline step %d pixels" % peak)
	depths.sort()
	widths.sort()
	print("Median forelock depth %.2f px, %d columns within a pixel of the tip" % [depths[4], widths[4]])
	var drift := 0.0
	for i: int in range(1, tips.size()):
		drift = maxf(drift, absf(tips[i] - tips[i - 1]))
	tips.sort()
	print("Lowest lock %.2f px below the temples, peak change %.2f px" % [tips[4], drift])
	if tips[4] > 5.5 or drift > 1.0:
		push_error("A pointed lock or an unstable fringe during the pan")
		return false
	return peak > 0 and depths[4] > 1.0 and depths[4] < 5.5 and widths[4] <= 9


# The Laptop backdrop is lighter than the hair. Medium reverses the edge.
# Keep subpixel crossings until the final readout. Zero means no usable outline.
static func crown_silhouette(image: Image, centre: Vector2i, laptop: bool) -> Vector2:
	var spans: Array[int] = []
	var tops: Array[float] = []
	var thresholds := [130, 135, 140] if laptop else [65, 70, 75]
	for level: int in thresholds:
		var edge: Array[float] = []
		for x: int in range(centre.x - 16, centre.x + 17):
			var height := float(centre.y + 11)
			var previous := 0.0
			var before := 0.0
			for y: int in range(centre.y - 7, centre.y + 12):
				var c := image.get_pixel(x, y)
				var light := 0.299 * c.r8 + 0.587 * c.g8 + 0.114 * c.b8
				var delta := level - light if laptop else light - level
				# Require two consecutive hair samples to reject stray pixels.
				if previous > 0.0 and delta > 0.0:
					if y == centre.y - 6:
						return Vector2.ZERO
					height = y - 1.0 - previous / (previous - before)
					break
				before = previous
				previous = delta
			edge.append(height)
		# Average adjacent triples. Count only a continuous run near the
		# highest point, so two separated locks cannot bridge a gap.
		var smoothed: Array[float] = []
		for i: int in range(1, edge.size() - 1):
			smoothed.append((edge[i - 1] + edge[i] + edge[i + 1]) / 3.0)
		var top: float = smoothed.min()
		if smoothed[0] <= top + 1.0 or smoothed[-1] <= top + 1.0:
			return Vector2.ZERO
		var run := 0
		var longest := 0
		for y: float in smoothed:
			run = run + 1 if y <= top + 1.0 else 0
			longest = maxi(longest, run)
		spans.append(longest)
		tops.append(top)
	spans.sort()
	tops.sort()
	return Vector2(spans[1], tops[1])
# Within a 24×24 panel, average 3×3 so the weave alone cannot pass.
# Subtract four neighbours a fold-width away to cancel broad shading,
# then normalize RMS by mean luma for the two lighting presets.
static func shoulder_contrast(image: Image, origin: Vector2i) -> float:
	const SIDE := 22
	const STEP := 4
	var levels := PackedFloat32Array()
	levels.resize(SIDE * SIDE)
	var total := 0.0
	for y: int in SIDE:
		for x: int in SIDE:
			var level := 0.0
			for dy: int in 3:
				for dx: int in 3:
					level += _luma(image.get_pixel(origin.x + x + dx, origin.y + y + dy))
			levels[y * SIDE + x] = level
			total += level
	var squares := 0.0
	for y: int in range(STEP, SIDE - STEP):
		for x: int in range(STEP, SIDE - STEP):
			var i := y * SIDE + x
			var neighbours := levels[i - STEP] + levels[i + STEP] + levels[i - STEP * SIDE] + levels[i + STEP * SIDE]
			var delta := levels[i] - 0.25 * neighbours
			squares += delta * delta
	# Both terms use box sums, so the 3×3 area cancels in the ratio.
	var mean := total / levels.size()
	return sqrt(squares) / ((SIDE - 2 * STEP) * mean) if mean > 0.0 else 0.0


# A diagonal patch inside the short cut. Subtract the mean gradient to
# ignore broad changes in lighting. The eigenvalue gap divided by the
# trace is one for parallel lines. Also return RMS so blur cannot pass.
static func temple_texture(image: Image, centre: Vector2i) -> Vector2:
	var sx := 0.0
	var sy := 0.0
	var xx := 0.0
	var xy := 0.0
	var yy := 0.0
	var count := 0
	for x: int in range(-7, 8):
		for y: int in range(-7, 8):
			if absi(x + y) > 5 or absi(x - y) > 9:
				continue
			var p := centre + Vector2i(x, y)
			var dx := 0.5 * (_luma(image.get_pixel(p.x + 1, p.y)) - _luma(image.get_pixel(p.x - 1, p.y)))
			var dy := 0.5 * (_luma(image.get_pixel(p.x, p.y + 1)) - _luma(image.get_pixel(p.x, p.y - 1)))
			sx += dx
			sy += dy
			xx += dx * dx
			xy += dx * dy
			yy += dy * dy
			count += 1
	xx -= sx * sx / count
	xy -= sx * sy / count
	yy -= sy * sy / count
	var energy := xx + yy
	if energy <= 0.0:
		return Vector2.ZERO
	return Vector2(Vector2(xx - yy, 2.0 * xy).length() / energy, sqrt(energy / count))


# Follow the diagonal hairline on the silver walker. A narrow groove is
# darker than both the adjacent skin and the adjacent locks.
static func temple_seam(image: Image, start: Vector2i) -> float:
	var depths: Array[float] = []
	for row: int in 9:
		var x := start.x - roundi(0.6 * row)
		var y := start.y + row
		var hair := 0.0
		var skin := 0.0
		for dx: int in range(3, 6):
			hair += _luma(image.get_pixel(x - dx, y))
			skin += _luma(image.get_pixel(x + dx, y))
		var flank := minf(hair, skin) / 3.0
		if flank == 0.0:
			return 1.0
		var previous := _luma(image.get_pixel(x - 2, y))
		var darkest := INF
		for dx: int in range(-1, 3):
			var value := _luma(image.get_pixel(x + dx, y))
			darkest = minf(darkest, 0.5 * (previous + value))
			previous = value
		depths.append(1.0 - darkest / flank)
	depths.sort()
	return depths[4]


# Horizontal RMS radius of the dark core plus its lash. Weight by
# contrast beyond half depth to exclude the broader socket shadow.
static func eye_spread(image: Image, centre: Vector2i) -> float:
	var eye := _eye_row(image, centre)
	var cheek := _cheek_luma(image, eye + Vector2i.DOWN)
	var darkest := cheek
	for dy: int in range(-2, 3):
		for dx: int in range(-3, 4):
			darkest = minf(darkest, _luma(image.get_pixel(eye.x + dx, eye.y + dy)))
	var half := 0.5 * (cheek + darkest)
	var total := 0.0
	var moment := 0.0
	var square := 0.0
	for dx: int in range(-3, 4):
		var weight := 0.0
		for dy: int in range(-2, 3):
			weight += maxf(0.0, half - _luma(image.get_pixel(eye.x + dx, eye.y + dy)))
		total += weight
		moment += dx * weight
		square += dx * dx * weight
	if total == 0.0:
		return 0.0
	var mean := moment / total
	return sqrt(maxf(0.0, square / total - mean * mean))


# Follow a five-column strip from the projecting chin into the hollow.
# A single hard line contains almost the entire change in two pixels.
static func chin_step_share(image: Image, centre: Vector2i) -> float:
	var levels: Array[float] = []
	var step := 0.0
	for dy: int in 7:
		var row := 0.0
		for dx: int in range(-2, 3):
			row += _luma(image.get_pixel(centre.x + dx, centre.y + dy))
		levels.append(row)
		if dy >= 2:
			step = maxf(step, levels[dy - 2] - row)
	var span: float = levels.max() - levels.min()
	return step / span if span > 0.0 and levels[0] > levels[6] else 0.0


# A narrow stripe that spans the front of the neck survives averaging
# across the throat. Find the strongest rise over any three rows.
static func collar_step(image: Image, start: Vector2i) -> float:
	var peak := 0.0
	for dy: int in 11:
		var row := start + Vector2i(0, dy)
		var rise := throat_step(image, row) + throat_step(image, row + Vector2i(6, 0))
		peak = maxf(peak, 0.5 * rise)
	return peak


# In the fixed silver profile, compare the recess under the jaw with
# the upper throat three pixels lower. A bright jump reveals the UV seam.
static func throat_step(image: Image, start: Vector2i) -> float:
	var delta := 0.0
	for x: int in range(start.x, start.x + 6):
		delta += _luma(image.get_pixel(x, start.y + 3)) - _luma(image.get_pixel(x, start.y))
	return delta / 6.0


# Project each column onto its local hair-to-skin colour axis. This also
# works for light hair on darker skin. Reject flat or missing transitions.
static func nape_width(image: Image, centre: Vector2i) -> float:
	var widths: Array[float] = []
	var column := PackedVector3Array()
	column.resize(8)
	var levels := PackedFloat32Array()
	levels.resize(8)
	for x: int in range(centre.x - 7, centre.x + 7):
		for y: int in 8:
			var c := image.get_pixel(x, centre.y - 4 + y)
			column[y] = Vector3(c.r8, c.g8, c.b8)
		var hair := 0.5 * (column[0] + column[1])
		var axis := 0.5 * (column[6] + column[7]) - hair
		if axis.length_squared() < 18.0 * 18.0:
			continue
		for y: int in 8:
			levels[y] = (column[y] - hair).dot(axis) / axis.length_squared()
		for y: int in 7:
			if levels[y] >= 0.5 or levels[y + 1] < 0.5:
				continue
			var a := y
			var b := y
			while a > 0 and levels[a] > 0.2:
				a -= 1
			while b < 6 and levels[b + 1] < 0.8:
				b += 1
			if levels[a] <= 0.2 and levels[b + 1] >= 0.8:
				var left := a + inverse_lerp(levels[a], levels[a + 1], 0.2)
				var right := b + inverse_lerp(levels[b], levels[b + 1], 0.8)
				widths.append(right - left)
			break
	if widths.size() < 10:
		return 0.0
	widths.sort()
	return 0.5 * (widths[(widths.size() - 1) / 2] + widths[widths.size() / 2])


# Measure a dark groove across the lower locks, independently of the
# silhouette. Compare two rows with both flanks three pixels away so
# a slope into shadow alone does not count. Also require fine variation
# relative to the patch mean to reject a blurred or solid cap.
static func rear_detail(image: Image, patch: Rect2i) -> Vector2:
	var longest := 0
	var mean := 0.0
	var squared := 0.0
	for y: int in range(patch.position.y, patch.end.y):
		var run := 0
		for x: int in range(patch.position.x, patch.end.x):
			var level := _luma(image.get_pixel(x, y))
			mean += level
			if y >= patch.position.y + 3 and y < patch.end.y - 4:
				var mid := level + _luma(image.get_pixel(x, y + 1))
				var top := _luma(image.get_pixel(x, y - 3)) + _luma(image.get_pixel(x, y - 2))
				var bottom := _luma(image.get_pixel(x, y + 3)) + _luma(image.get_pixel(x, y + 4))
				run = run + 1 if mid < 0.80 * minf(top, bottom) else 0
				longest = maxi(longest, run)
			if x > patch.position.x and x < patch.end.x - 1 and y > patch.position.y and y < patch.end.y - 1:
				var sides := _luma(image.get_pixel(x - 1, y)) + _luma(image.get_pixel(x + 1, y))
				var ends := _luma(image.get_pixel(x, y - 1)) + _luma(image.get_pixel(x, y + 1))
				var high := level - 0.25 * (sides + ends)
				squared += high * high
	mean /= patch.get_area()
	var rms := sqrt(squared / patch.grow(-1).get_area())
	return Vector2(longest, rms / mean if mean > 0.0 else 0.0)


# The second resident wears black hair tied back from the face. Stay
# inside the sweep, clear of sky and exposed roots. A flat bright cap
# can match the mean, so also check the variation across broad locks.
static func shaded_tied_crown(image: Image) -> Vector2:
	var forehead := _lock_luma(image, Vector2i(568, 323))
	if forehead <= 0.0:
		return Vector2.ZERO
	var total := 0.0
	for x: int in [568, 572, 576]:
		total += _lock_luma(image, Vector2i(x, 313))
	return Vector2(total / (3.0 * forehead), crown_contrast(image, Rect2i(566, 311, 12, 4)))


# The upper sweep can show bright locks while the side above the
# ear goes black. Check two interior 4×4 patches against the same
# forehead. A single lit lock must not hide the darker patch.
static func shaded_tied_side(image: Image) -> float:
	var forehead := _lock_luma(image, Vector2i(568, 323))
	if forehead <= 0.0:
		return 0.0
	var front := _lock_luma(image, Vector2i(584, 320))
	var rear := _lock_luma(image, Vector2i(588, 320))
	return minf(front, rear) / forehead


# Follow the second walker's tail down the neck. Stay inside the
# silhouette and stop above the jacket where both fabrics are dark.
static func shaded_ponytail(image: Image) -> Vector2:
	var forehead := _lock_luma(image, Vector2i(568, 323))
	if forehead <= 0.0:
		return Vector2.ZERO
	return Vector2(_lock_luma(image, Vector2i(591, 350)),
			_lock_luma(image, Vector2i(592, 354))) / forehead


# Coarse variation over a nearly evenly lit part of the crown.
# Average overlapping 2×2 groups first to exclude individual strands.
static func crown_contrast(image: Image, patch: Rect2i) -> float:
	var count := 0
	var total := 0.0
	var squared := 0.0
	for y: int in range(patch.position.y, patch.end.y - 1):
		for x: int in range(patch.position.x, patch.end.x - 1):
			var level := _luma(image.get_pixel(x, y)) + _luma(image.get_pixel(x + 1, y))
			level += _luma(image.get_pixel(x, y + 1)) + _luma(image.get_pixel(x + 1, y + 1))
			total += level
			squared += level * level
			count += 1
	return sqrt(maxf(0.0, count * squared / (total * total) - 1.0)) if total > 0.0 else 0.0


# The same walker, one output pixel to the left each frame. Normalize
# against the adjacent forehead to catch crushed blacks and washed-out cuts.
# Return the relative brightness and the two local contrasts.
static func dark_hair_patches(image: Image, oblique: bool, frame: int) -> Vector3:
	var shift := Vector2i(frame, 0)
	var crown := Vector2i(803, 444) if oblique else Vector2i(800, 444)
	var temple := Vector2i(789, 455) if oblique else Vector2i(813, 444)
	var skin := Vector2i(805, 456) if oblique else Vector2i(800, 455)
	var top := lock_profile(image, crown - shift)
	var side := lock_profile(image, temple - shift)
	var level := 0.5 * (top.x + side.x) / maxf(_lock_luma(image, skin - shift), 1.0)
	return Vector3(level, top.y, side.y)


# Variation around the best fitting plane in a 4×4 patch. A smooth
# change in light across the skull should not count as lock texture.
static func lock_profile(image: Image, centre: Vector2i) -> Vector2:
	var total := 0.0
	var square := 0.0
	var slope := Vector2.ZERO
	for y: int in range(-2, 2):
		for x: int in range(-2, 2):
			var value := _luma(image.get_pixelv(centre + Vector2i(x, y)))
			total += value
			square += value * value
			slope += Vector2(2 * x + 1, 2 * y + 1) * value
	# Each centred coordinate has squared sum 4 × (9 + 1 + 1 + 9).
	var residual := square - total * total / 16.0 - slope.length_squared() / 80.0
	var contrast := 4.0 * sqrt(maxf(0.0, residual)) / total if total > 0.0 else 0.0
	return Vector2(total / 16.0, contrast)


static func _lock_luma(image: Image, centre: Vector2i) -> float:
	var sum := 0.0
	for y: int in range(-2, 2):
		for x: int in range(-2, 2):
			sum += _luma(image.get_pixelv(centre + Vector2i(x, y)))
	return sum / 16.0


# Compare three 4×4 patches inside each region, away from ear and sky.
# Use the median over one-pixel shifts to limit the effect of a bright
# strand passing through the corner of a patch.
static func nape_shadow(image: Image, origin: Vector2i) -> float:
	const LOWER := [Vector2i.ZERO, Vector2i(3, 3), Vector2i(1, 7)]
	const UPPER := [Vector2i(11, -19), Vector2i(16, -22), Vector2i(21, -19)]
	var values: Array[float] = []
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var at := origin + Vector2i(dx, dy)
			var lower := 0.0
			var upper := 0.0
			for i: int in 3:
				lower += _lock_luma(image, at + LOWER[i])
				upper += _lock_luma(image, at + UPPER[i])
			values.append(1.0 - lower / upper if upper > 0.0 else 0.0)
	values.sort()
	return values[4]


# Only for silver hair over warm skin. Average four crossings for the
# outline but keep the largest step at any threshold. Missing edges fail.
static func forelock_step(image: Image, patch: Rect2i, edge: Array[float] = []) -> int:
	var peak := 0
	edge.resize(patch.size.x)
	edge.fill(0.0)
	for cutoff: int in [16, 20, 24, 28]:
		var previous := -1
		for x: int in range(patch.position.x, patch.end.x):
			var y := patch.position.y
			while y < patch.end.y:
				var c := image.get_pixel(x, y)
				if c.r8 - c.b8 > cutoff:
					break
				y += 1
			if y == patch.end.y or y == patch.position.y:
				return patch.size.y
			edge[x - patch.position.x] += 0.25 * (y - patch.position.y)
			if previous >= 0:
				peak = maxi(peak, absi(y - previous))
			previous = y
	return peak


# The centre should stand below the temples without forming a flat tab.
# Compare three columns at the centre to those nine pixels either side.
# A lock hanging off centre can escape the average. Measure its depth
# against the same flanks even when the lowest column moves.
static func forelock_profile(edge: Array[float], centre: int) -> Vector3:
	var middle := 0.0
	var flanks := 0.0
	for x: int in range(centre - 1, centre + 2):
		middle += edge[x]
		flanks += 0.5 * (edge[x - 9] + edge[x + 9])
	var tip := edge.slice(centre - 9, centre + 10)
	var low: float = tip.max()
	var width := 0
	for y: float in tip:
		if y >= low - 1.0:
			width += 1
	return Vector3((middle - flanks) / 3.0, width, low - flanks / 3.0)


# Start each gaze with the same pose, shader clock and empty upscaler history.
func _gaze(direction: String) -> void:
	const SPEED := 1.42518746852875
	const DT := 1.0 / 60.0
	cam.position = Vector3(0, 1.55, 5)
	cam.fov = 42
	cam.look_at(Vector3(0, 0.94, 0))
	var p := BodyParams.from_identity(RESIDENTS[0])
	var pose := HumanPose.new(p)
	pose.activity = HumanPose.ACT_WALK
	pose.outdoors = true
	pose.reported_speed = SPEED
	pose.snap(Vector3.ZERO, 0.0)
	# Replay the resident's approach and the same stride after promotion.
	for tick: int in 150:
		pose.pos.z += SPEED * DT
		pose.update_crowd(DT)
	pose.phase = 0.125
	var rig := HumanRig.new()
	root.add_child(rig)
	var joints := HumanSkeleton.joints(p)
	rig.assign(p.id, p, HumanMesh.to_mesh(HumanMesh.build(p)), HumanSkeleton.make_skin(joints), joints)
	for tick: int in 87:
		pose.pos.z += SPEED * DT
		pose.update(DT)
	var staged := pose.root
	staged.origin.z -= pose.pos.z
	rig.global_transform = staged
	var offset := 0.0 if direction == "centre" else (-0.025 if direction.ends_with("left") else 0.025)
	pose.attention = Vector4(offset, 0.0, 0.0, 1.0)
	pose.turn_blink = float(direction.begins_with("closed-"))
	rig.apply_pose(pose)
	for draw: int in 9:
		await process_frame
		RenderingServer.force_draw(false, DT)
	BenchUtil.save_image(root.get_texture().get_image(), out_dir.path_join("gaze-" + direction + ".png"))


# Match camera travel to the selected walker at 60 Hz. Their initial
# five-metre depth stays fixed through the stride and glance.
func _stride(steps: PackedVector3Array, subject: int, calibrated: bool, spontaneous: bool, check_turn: bool) -> bool:
	# Screen-right eye of the second walker. The head also rises and
	# falls within the camera's tracking frame.
	const GLANCE := [Vector2i(585, 327), Vector2i(591, 320), Vector2i(589, 314), Vector2i(587, 321)]
	# Save the complete turn even if one sample fails. A single dim
	# frame and a pupil lost for the rest of the turn look different.
	var visible_throughout := true
	for frame: int in range(1, 121 if spontaneous else 25):
		await process_frame
		for i: int in poses.size():
			var pose := poses[i]
			pose.pos += steps[i]
			pose.update(1.0 / 60)
			rigs[i].global_transform = pose.root
			rigs[i].apply_pose(pose)
		cam.position += steps[subject]
		RenderingServer.force_draw(false, 1.0 / 60)
		if frame % 6 == 0 and (frame <= 42 or frame % 12 == 0):
			var image := root.get_texture().get_image()
			BenchUtil.save_image(image, out_dir.path_join("stride%d.png" % frame))
			if calibrated and image.get_size() == Vector2i(1600, 900):
				var band := eye_band(image, GLANCE[frame / 6 - 1])
				print("Eye at tick %d: two-row contrast %.1f%%, width %d px" % [frame, 100.0 * band.x, band.y])
			if check_turn:
				const EYE := [Vector2i(585, 330), Vector2i(578, 323), Vector2i(576, 317), Vector2i(575, 326)]
				var contrast := moving_iris(image, EYE[frame / 6 - 1])
				print("Moving iris contrast at tick %d is %.1f%%" % [frame, 100.0 * contrast])
				if contrast < 0.11:
					visible_throughout = false
	return visible_throughout


# In a turn the darkest two columns can shift within the eye. Compare
# a 2×2 core to flanks three pixels away in the same rows. Take the
# median over nine nearby alignments to tolerate tracking error.
static func moving_iris(image: Image, centre: Vector2i) -> float:
	var samples: Array[float] = []
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var at := centre + Vector2i(dx, dy)
			var cheek := 0.0
			for x: int in range(at.x - 3, at.x + 4):
				cheek += _luma(image.get_pixel(x, at.y + 5)) + _luma(image.get_pixel(x, at.y + 6))
			var peak := 0.0
			for y: int in range(at.y - 2, at.y + 1):
				for x: int in range(at.x - 3, at.x + 3):
					var sides := _iris_square(image, x - 3, y) + _iris_square(image, x + 3, y)
					peak = maxf(peak, 0.5 * sides - _iris_square(image, x, y))
			samples.append(14.0 * peak / cheek if cheek > 0.0 else 0.0)
	samples.sort()
	return samples[4]


static func _iris_square(image: Image, x: int, y: int) -> float:
	var top := _luma(image.get_pixel(x, y)) + _luma(image.get_pixel(x + 1, y))
	var bottom := _luma(image.get_pixel(x, y + 1)) + _luma(image.get_pixel(x + 1, y + 1))
	return (top + bottom) * 0.25


# Estimate the width of the transition between 20% and 80% of the
# local hair-to-skin contrast. Use two rows on each side as anchors.
static func trim_width(image: Image, at: Vector2i) -> float:
	var widths: Array[float] = []
	for x: int in range(at.x - 8, at.x + 8):
		var hair := 0.5 * (_luma(image.get_pixel(x, at.y - 4)) + _luma(image.get_pixel(x, at.y - 3)))
		var neck := 0.5 * (_luma(image.get_pixel(x, at.y + 3)) + _luma(image.get_pixel(x, at.y + 4)))
		if neck - hair < 20.0:
			return 0.0
		var low := lerpf(hair, neck, 0.2)
		var high := lerpf(hair, neck, 0.8)
		var previous := hair
		var row := -3.5
		var start := 0.0
		for dy: int in range(-2, 4):
			var y := 3.5 if dy == 3 else float(dy)
			var level := neck if dy == 3 else _luma(image.get_pixel(x, at.y + dy))
			if previous < low and level >= low:
				start = remap(low, previous, level, row, y)
			if level >= high:
				widths.append(remap(high, previous, level, row, y) - start)
				break
			previous = maxf(previous, level)
			row = y
	widths.sort()
	return 0.5 * (widths[7] + widths[8])


# A one-pixel lateral step in the depth plane of the walkers. Keep the
# pose fixed. Parallax and FSR2 reconstruction both contribute to change.
func _pan(previous: Image, target: String = "residents") -> bool:
	var pitch := 10.0 * tan(deg_to_rad(cam.fov * 0.5)) / previous.get_height()
	# The crown patches miss isolated flashes where short hair meets skin.
	const TEMPLES := [Vector2i(333, 310), Vector2i(367, 310), Vector2i(581, 326),
		Vector2i(778, 289), Vector2i(813, 289), Vector2i(1006, 333)]
	const PATCH_SIZE := Vector2i(9, 13)
	const BEARD := Rect2i(788, 309, 24, 18)
	# Include the held frame, then sample eight one-pixel camera steps.
	var edges := PackedFloat32Array()
	var interiors := PackedFloat32Array()
	var beard_error := 0.0
	var beard_peak := 0.0
	var temple_error := 0.0
	var peak := 0.0
	var isolation := 0.0
	var brows := Vector4(1.0, 0.0, 1.0, 1.0)
	var arch := Vector2.ONE
	var locks := PackedVector2Array()
	var total := 0.0
	if target == "trim":
		edges.append(trim_width(previous, Vector2i(795, 311)))
	if target == "age":
		interiors.append(ear_relief(previous, Vector2i(354, 273)))
	if target == "bridge":
		locks.append(lock_gradients(previous, Vector2i(340, 294)))
		brows = _brow_range(previous, 0, brows)
		arch = _arch_minima(previous, 0)
		isolation = _eye_isolation(previous, 0)
		var front := nasal_planes(previous, Vector2i(801, 288))
		edges.append(front.x)
		interiors.append(front.y)
	if target == "mouth":
		edges.append(profile_crease(previous, Vector2i(330, 302)).x)
		interiors.append(profile_crease(previous, Vector2i(331, 302)).y)
	for frame: int in range(1, 9):
		cam.position.x = pitch * frame
		await process_frame
		RenderingServer.force_draw(false, 1.0 / 60)
		var current := root.get_texture().get_image()
		BenchUtil.save_image(current, out_dir.path_join("pan%d.png" % frame))
		if target == "trim":
			edges.append(trim_width(current, Vector2i(795 - frame, 311)))
			peak = maxf(peak, pan_stats(previous, current, Rect2i(787 - frame, 307, 16, 9)).y)
			previous = current
			continue
		if target == "bridge":
			locks.append(lock_gradients(current, Vector2i(340 - frame, 294)))
			brows = _brow_range(current, frame, brows)
			arch = arch.min(_arch_minima(current, frame))
			isolation = maxf(isolation, _eye_isolation(current, frame))
			var planes := nasal_planes(current, Vector2i(801 - frame, 288))
			edges.append(planes.x)
			interiors.append(planes.y)
			peak = maxf(peak, pan_stats(previous, current, Rect2i(793 - frame, 287, 18, 6)).y)
			previous = current
			continue
		if target == "age":
			interiors.append(ear_relief(current, Vector2i(354 - frame, 273)))
			# Include the front rim as well as the hair behind the ear.
			var nape := Rect2i(351 - frame, 258, 22, 26)
			peak = maxf(peak, pan_stats(previous, current, nape).y)
			previous = current
			continue
		if target == "mouth":
			# A silhouette alone can pass on background contrast. Look
			# a pixel into the cheek for a dip against both flanks.
			edges.append(profile_crease(current, Vector2i(330 - frame, 302)).x)
			interiors.append(profile_crease(current, Vector2i(331 - frame, 302)).y)
			peak = maxf(peak, pan_stats(previous, current, Rect2i(329 - frame, 299, 8, 8)).y)
			previous = current
			continue
		# Red curls, dark ponytail, short fringe and blonde crown.
		var error := 0.0
		var pixels := 0
		for patch: Rect2i in [Rect2i(341, 299, 30, 9), Rect2i(560, 312, 19, 6),
				Rect2i(791, 274, 16, 7), Rect2i(1017, 310, 21, 12)]:
			patch.position.x -= frame
			error += pan_stats(previous, current, patch).x
			pixels += patch.get_area()
		total += error / pixels
		for corner: Vector2i in TEMPLES:
			var patch := Rect2i(corner - Vector2i(frame, 0), PATCH_SIZE)
			var stats := pan_stats(previous, current, patch)
			temple_error += stats.x
			peak = maxf(peak, stats.y)
		var jaw := BEARD
		jaw.position.x -= frame
		var beard := pan_stats(previous, current, jaw)
		beard_error += beard.x
		beard_peak = maxf(beard_peak, beard.y)
		previous = current
	if target == "trim":
		edges.sort()
		print("Trim width %.2f to %.2f px, median %.2f, peak step %.0f" % [edges[0], edges[8], edges[4], peak])
		return edges[0] > 0.0 and edges[4] >= 1.10 and edges[4] <= 1.8 and peak <= 18.0
	if target == "bridge":
		edges.sort()
		interiors.sort()
		print("Median nose contrast left %.1f%%, right %.1f%%, peak step %.0f" % [
			100.0 * edges[4], 100.0 * interiors[4], peak])
		print("Peak two-pixel eye isolation %.1f%%" % (100.0 * isolation))
		print("Brow minimum centre %.1f%%, peak inner %.1f%%, smallest inner minus centre %.1f pp" % [
			100.0 * brows.x, 100.0 * brows.y, 100.0 * brows.z])
		print("Minimum light between the inner brow and lid %.1f%%" % (100.0 * brows.w))
		var strength := PackedFloat32Array()
		var coherence := PackedFloat32Array()
		for sample: Vector2 in locks:
			strength.append(sample.x)
			coherence.append(sample.y)
		strength.sort()
		coherence.sort()
		print("Grey temple gradient %.1f, coherence %.2f" % [strength[4], coherence[4]])
		if strength[4] < 8.0 or strength[4] > 18.0 or coherence[4] > 0.78:
			return false
		print("Minimum outer arch contrast %.1f%%, centre lid separation %.1f%%" % [100.0 * arch.x, 100.0 * arch.y])
		if arch.x < 0.13 or arch.y < 0.04:
			return false
		if brows.x < 0.18 or brows.y > 0.40 or brows.z < -0.03 or brows.w < 0.08:
			return false
		return minf(edges[4], interiors[4]) >= 0.08 and maxf(edges[4], interiors[4]) <= 0.17 and peak <= 16.0 and isolation <= 0.42
	if target == "age":
		interiors.sort()
		print("Peak luma step from ear to nape ", peak)
		print("Median ear recess %.1f%%" % (interiors[4] * 100.0))
		return peak <= 18.0 and interiors[4] >= 0.09 and interiors[4] <= 0.18
	if target == "mouth":
		edges.sort()
		interiors.sort()
		var edge := edges[4]
		var inner := interiors[4]
		print("Median lip contrast %.1f%%, interior against darker side %.1f%%, peak step %.0f" % [
			100.0 * edge, 100.0 * inner, peak])
		return profile_mouth_passes(edge, inner) and peak <= 20.0
	var samples := 8 * TEMPLES.size() * PATCH_SIZE.x * PATCH_SIZE.y
	print("Motion-compensated temple luma RMSE ", sqrt(temple_error / samples), " peak ", peak)
	print("Motion-compensated hair luma RMSE ", sqrt(total / 8.0))
	print("Motion-compensated beard luma RMSE ", sqrt(beard_error / (8 * BEARD.get_area())), " peak ", beard_peak)
	return true


# Across the gathered locks, subtract the change due to the overall
# lighting gradient. Keep the centre highlight clear of the silhouette.
static func tied_bands(image: Image, start: Vector2i) -> Vector2:
	var variation: Array[float] = []
	var highlight: Array[float] = []
	for y: int in range(start.y, start.y + 4):
		var first := _luma(image.get_pixel(start.x, y))
		var previous := first
		var total := first
		var change := 0.0
		var crest := 0.0
		for x: int in range(1, 20):
			var light := _luma(image.get_pixel(start.x + x, y))
			total += light
			change += absf(light - previous)
			previous = light
			if x >= 3 and x < 17:
				crest = maxf(crest, light)
		var mean := maxf(1.0, total / 20.0)
		variation.append((change - absf(previous - first)) / (19.0 * mean))
		highlight.append(maxf(0.0, crest / mean - 1.0))
	variation.sort()
	highlight.sort()
	return 0.5 * Vector2(variation[1] + variation[2], highlight[1] + highlight[2])


# In a 10×8 patch compare each interior pixel with its neighbours
# two columns away. Long stripes persist when averaged down a column.
# Keep the unaveraged variation too so a blank swatch cannot pass.
static func temple_bands(image: Image, start: Vector2i) -> Vector2:
	var light := 0.0
	var stripes := 0.0
	var local := 0.0
	for x: int in 10:
		var column := 0.0
		for y: int in 8:
			var at := start + Vector2i(x, y)
			var centre := _luma(image.get_pixelv(at))
			light += centre
			if x >= 2 and x < 8:
				var sides := _luma(image.get_pixel(at.x - 2, at.y)) + _luma(image.get_pixel(at.x + 2, at.y))
				var delta := centre - 0.5 * sides
				local += delta * delta
				column += delta
		stripes += column * column
	if light <= 0.0:
		return Vector2.ZERO
	return Vector2(sqrt(stripes / 6.0) / 8.0, sqrt(local / 48.0)) / (light / 80.0)


# Average five rows through the concha. Compare two central columns
# with the darker of the two flanks so a gradient alone cannot pass.
# Allow one pixel of horizontal drift as the camera moves.
static func ear_relief(image: Image, centre: Vector2i) -> float:
	var columns := PackedFloat32Array()
	for x: int in range(-3, 5):
		var total := 0.0
		for y: int in range(-2, 3):
			total += _luma(image.get_pixelv(centre + Vector2i(x, y)))
		columns.append(total)
	var relief := 0.0
	for i: int in range(2, 5):
		var darker := minf(columns[i - 2] + columns[i - 1], columns[i + 2] + columns[i + 3])
		if darker > 0.0:
			relief = maxf(relief, 1.0 - (columns[i] + columns[i + 1]) / darker)
	return relief


static func profile_mouth_passes(edge: float, inner: float) -> bool:
	return edge >= 0.105 and edge <= 0.26 and inner >= 0.02 and inner <= 0.18


# A profile shows only a few pixels between the lip tip and corner.
# Compare the darkest of three rows to the mean and darker flanks.
static func profile_crease(image: Image, centre: Vector2i) -> Vector2:
	var above := 0.0
	var below := 0.0
	var seam := INF
	for y: int in range(-3, 4):
		var row := 0.0
		for x: int in range(-1, 2):
			row += _luma(image.get_pixelv(centre + Vector2i(x, y)))
		if y < -1:
			above += row * 0.5
		elif y > 1:
			below += row * 0.5
		else:
			seam = minf(seam, row)
	var darker := minf(above, below)
	if darker <= 0.0:
		return Vector2.ZERO
	return Vector2(1.0 - 2.0 * seam / (above + below), 1.0 - seam / darker)


# Change in red minus green between the lip and the skin just above.
# Average two 9×3 strips before the walker turns away.
static func lip_redness(image: Image, centre: Vector2i) -> float:
	var delta := 0.0
	for y: int in 3:
		for x: int in range(-4, 5):
			var pos := centre + Vector2i(x, y)
			var lip := image.get_pixelv(pos)
			var skin := image.get_pixelv(pos - Vector2i(0, 4))
			delta += (lip.r8 - lip.g8) - (skin.r8 - skin.g8)
	return delta / 27.0


# A tilted mouth can cross rows. Find the strongest local dip in
# each three-column strip separately. Keep centre and both ends
# so fading the entire mouth cannot be mistaken for taper.
static func lip_crease(image: Image, centre: Vector2i) -> Vector3:
	var dips := Vector3.ZERO
	for i: int in 3:
		var x := centre.x + (i - 1) * 4
		for y: int in range(centre.y - 2, centre.y + 3):
			var dip := 0.0
			for col: int in range(x - 1, x + 2):
				dip += _luma(image.get_pixel(col, y - 2)) + _luma(image.get_pixel(col, y + 2))
				dip -= 2.0 * _luma(image.get_pixel(col, y))
			dips[i] = maxf(dips[i], dip / 6.0)
	return dips


# At mouth height compare each 3×3 patch to the same cheek above it.
# A bright cheek on one side must not conceal a dark band on the other.
static func stubble_level(image: Image, mouth: Vector2i) -> float:
	var weaker := INF
	for dx: int in [-11, 11]:
		var lower := mouth + Vector2i(dx, 0)
		var upper := hair_sample(image, lower + Vector2i.UP * 11).y
		if upper <= 0.0:
			return 0.0
		weaker = minf(weaker, hair_sample(image, lower).y / upper)
	return weaker


# The darkest fibres and the lit neck both need to survive. Count the
# bottom tenth of the local light range, trimming isolated outliers.
# Take the median across one-pixel shifts of the 15×13 patch.
static func beard_shadow(image: Image, centre: Vector2i) -> Vector2:
	var sizes: Array[int] = []
	var ratios: Array[float] = []
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var values: Array[float] = []
			for y: int in range(-6, 7):
				for x: int in range(-7, 8):
					values.append(_luma(image.get_pixelv(centre + Vector2i(x + dx, y + dy))))
			values.sort()
			var dark := values[10]
			var light := values[-11]
			sizes.append(values.bsearch(lerpf(dark, light, 0.10), false))
			ratios.append(dark / light if light > 0.0 else 0.0)
	sizes.sort()
	ratios.sort()
	return Vector2(sizes[4], ratios[4])


# Three 3×3 patches on an oblique line across cheek, jaw and neck.
# A linear lighting gradient alone should register no hollow.
static func jaw_dip(image: Image, centre: Vector2i, axis: Vector2i) -> float:
	var ends := hair_sample(image, centre - axis).y + hair_sample(image, centre + axis).y
	return 1.0 - 2.0 * hair_sample(image, centre).y / ends if ends > 0.0 else 0.0


# Signed blue cast and brightness of a 3 by 3 patch in the display image.
# Read both so a flat or overexposed crown cannot pass for a softer shadow.
static func hair_sample(image: Image, centre: Vector2i) -> Vector2:
	var sum := Vector3i.ZERO
	for y: int in range(centre.y - 1, centre.y + 2):
		for x: int in range(centre.x - 1, centre.x + 2):
			var c := image.get_pixel(x, y)
			sum += Vector3i(c.r8, c.g8, c.b8)
	var total := sum.x + sum.y + sum.z
	var luma := Vector3(sum).dot(Vector3(0.299, 0.587, 0.114)) / 9.0
	return Vector2(float(sum.z - sum.x) / maxi(1, total), luma)


# Match the pose and view of the speaking resident in suburb 7. Diffuse
# light keeps the test independent of streaming, weather and shutters.
func _receding() -> bool:
	const DT := 1.0 / 60.0
	const HEADING := 0.80598828
	_person(AGE_CAST[0], Vector3.ZERO, 0.0)
	var rig := rigs[0]
	var pose := HumanPose.new(rig.params)
	pose.activity = HumanPose.ACT_TALK
	pose.outdoors = true
	pose.snap(Vector3.ZERO, HEADING)
	for tick: int in 49:
		pose.talk_phase = float(tick) / 480.0
		pose.look_at_dir = Vector3(0, 0.31, 1.3)
		pose.update(DT)
	rig.global_transform = pose.root
	rig.apply_pose(pose)
	var pivot := Vector3.UP * rig.params.eye_y
	cam.fov = 42.0
	cam.position = pivot + Vector3.BACK.rotated(Vector3.UP, HEADING + pose._look_yaw + 1.57) * 5.0
	cam.look_at(pivot)
	for frame: int in 12:
		await process_frame
		RenderingServer.force_draw(false, DT)
	var image := root.get_texture().get_image()
	if image.get_size() != Vector2i(1600, 900):
		return false
	BenchUtil.save_image(image, out_dir.path_join("profile.png"))
	var excess := hairline_variation(image, Vector2i(806, 451))
	print("Median excess luma behind ear ", excess)
	var scalp := scalp_profile(image, Vector2i(789, 430))
	print("Scalp luma front, centre, rear and peak column step ", scalp)
	# Reject a blank capture. The side check also requires texture.
	return excess > 0.0 and excess < 50.0 and scalp_passes(scalp)


# Average three adjacent 8 by 9 patches above the temple. Also compare
# neighbouring columns across patch boundaries to catch a narrow seam.
static func scalp_profile(image: Image, at: Vector2i) -> Vector4:
	var profile := Vector4.ZERO
	var previous := 0.0
	for x: int in 24:
		var column := 0.0
		for y: int in 9:
			column += _luma(image.get_pixel(at.x + x, at.y + y))
		profile[x >> 3] += column
		if x > 0:
			profile.w = maxf(profile.w, absf(column - previous))
		previous = column
	return profile / Vector4(72.0, 72.0, 72.0, 9.0)


static func scalp_passes(profile: Vector4) -> bool:
	if profile.x <= profile.y or profile.y <= profile.z or profile.w > 4.0:
		return false
	var drop := profile.x - profile.z
	return drop >= 0.02 * profile.x and drop <= 0.12 * profile.x


# A gradient around the skull can be steep. Subtract its net change
# and count only the reversals. One isolated wisp should not dominate.
static func hairline_variation(image: Image, at: Vector2i) -> float:
	var rows := PackedFloat32Array()
	for y: int in 7:
		var first := _luma(image.get_pixel(at.x, at.y + y))
		var previous := first
		var total := 0.0
		for x: int in range(1, 16):
			var current := _luma(image.get_pixel(at.x + x, at.y + y))
			total += absf(current - previous)
			previous = current
		rows.append(total - absf(previous - first))
	rows.sort()
	return rows[3]


# Hold the same syllable under skylight. Each eye line is five metres
# from the camera. Turn each torso relative to its own camera ray.
func _speech(moustache: bool) -> bool:
	cam.position = Vector3.UP * 1.55
	cam.fov = 42.0
	var focal := 450.0 / tan(deg_to_rad(cam.fov * 0.5))
	for i: int in RESIDENTS.size():
		var identity: Dictionary = RESIDENTS[i]
		var check_tips := moustache and i == 1
		if check_tips:
			identity = RESIDENTS[4].duplicate()
			identity.flags = int(identity.flags) | BodyParams.FLAG_BEARD
			identity.skin = 36
		_person(identity, Vector3.ZERO, 0.0)
		# Start directly in conversation, without the preview's idle tick.
		var pose := HumanPose.new(poses[i].p)
		pose.activity = HumanPose.ACT_TALK
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		pose.look_at_dir = Vector3(0, [0.23, -0.33, 0.42, -0.38, 0.0][i], 1.25)
		for tick: int in 132:
			pose.talk_phase = tick / 480.0
			pose.update(1.0 / 60.0)
		if pose.speech.x < 0.4:
			print("Unexpected speech opening for slot ", i, " at tick 132 ", pose.speech.x)
			return false
		var angle := atan((i - 2) * 270.0 / focal)
		var height := pose.p.eye_y - cam.position.y
		var at := Vector3(sin(angle), 0, -cos(angle)) * sqrt(25.0 - height * height)
		var facing := Basis(Vector3.UP, (-0.13 if check_tips else 0.65) - angle)
		rigs[i].global_transform = Transform3D(facing, at - facing * pose.pos) * pose.root
		rigs[i].apply_pose(pose)
	for frame: int in 12:
		await process_frame
		RenderingServer.force_draw(false, 1.0 / 60.0)
	var image := root.get_texture().get_image()
	if image.get_size() != Vector2i(1600, 900):
		return false
	BenchUtil.save_image(image, out_dir.path_join("speech.png"))
	if moustache:
		# Average each lobe over three columns and two rows, skipping
		# the parting. Keep both the tips and the opening distinct from
		# the intervening upper lip.
		var passed := true
		for side: int in 2:
			var tips := 0.0
			var rim := 0.0
			var opening := 0.0
			for dx: int in 3:
				var x := 538 + side * 5 + dx
				tips += _luma(image.get_pixel(x, 460)) + _luma(image.get_pixel(x, 461))
				rim += _luma(image.get_pixel(x, 462)) + _luma(image.get_pixel(x, 463))
				opening += _luma(image.get_pixel(539 + side * 3 + dx, 464))
			if rim <= 0.0:
				return false
			var hair := tips / rim
			var gap := 2.0 * opening / rim
			print("Side ", side, " moustache and opening relative to upper lip ", hair, " ", gap)
			passed = passed and hair > 0.55 and hair < 0.86 and gap > 0.30 and gap < 0.80
		return passed
	var ratios: Array[float] = []
	const MOUTHS := [Vector2i(262, 479), Vector2i(544, 483), Vector2i(823, 435),
			Vector2i(1073, 497), Vector2i(1372, 458)]
	const RADII := [3, 3, 1, 3, 2]
	var darkest := INF
	for i: int in MOUTHS.size():
		var levels := speaking_lip_levels(image, MOUTHS[i], RADII[i], i == 2)
		ratios.append(levels.x)
		darkest = minf(darkest, levels.y)
	print("Speaking lip luma relative to surround ", ratios, ", darkest row ", darkest)
	ratios.sort()
	return darkest > 0.22 and ratios[2] > 0.30 and ratios[2] < 0.65 and ratios[4] < 0.82


# Compare with skin four rows above and below. On the bearded profile
# that would sample the moustache and the hollow under the lip. At tick
# 132 the dark band spans rows 435 and 436, with rims on 434 and 437.
# Return the mean and the darkest row so a bright row cannot hide a black seam.
static func speaking_lip_levels(image: Image, centre: Vector2i, radius: int, bearded: bool) -> Vector2:
	var upper := 0.0
	var lower := 0.0
	var surround := 0.0
	for dx: int in range(-radius, radius + 1):
		var point := centre + Vector2i(dx, 0)
		upper += _luma(image.get_pixelv(point))
		if bearded:
			lower += _luma(image.get_pixelv(point + Vector2i.DOWN))
			surround += _luma(image.get_pixelv(point + Vector2i.UP))
			surround += _luma(image.get_pixelv(point + Vector2i.DOWN * 2))
		else:
			surround += _luma(image.get_pixelv(point + Vector2i.UP * 4))
			surround += _luma(image.get_pixelv(point + Vector2i.DOWN * 4))
	if not bearded:
		lower = upper
	return Vector2(upper + lower, 2.0 * minf(upper, lower)) / maxf(surround, 1.0)


static func _display_luma(c: Color) -> float:
	return 0.299 * c.r8 + 0.587 * c.g8 + 0.114 * c.b8


static func _luma(c: Color) -> float:
	return roundf(_display_luma(c))


# The hard edge of the face mask can show in brightness or skin tone.
# Average across each row first so isolated pixels have less influence.
static func temple_step(image: Image, patch: Rect2i) -> Vector2:
	var peak := Vector2.ZERO
	var previous := Vector2.ZERO
	for y: int in range(patch.position.y, patch.end.y):
		var row := Vector2.ZERO
		for x: int in range(patch.position.x, patch.end.x):
			var c := image.get_pixel(x, y)
			row += Vector2(_luma(c), c.r8 - c.b8)
		if y > patch.position.y:
			peak = peak.max((row - previous).abs())
		previous = row
	return peak / patch.size.x


# Cross the cheek from light to shade. Report the largest two-pixel
# drop alongside the full contrast so a flat cheek is easy to spot.
static func cheek_transition(image: Image, start: Vector2i, span: int) -> Vector2:
	var levels := PackedFloat32Array()
	for x: int in range(start.x, start.x + span):
		var column := 0.0
		for y: int in range(start.y - 1, start.y + 2):
			column += _luma(image.get_pixel(x, y))
		levels.append(column / 3.0)
	var light := 0.5 * (levels[0] + levels[1])
	var shade := 0.5 * (levels[-1] + levels[-2])
	var peak := 0.0
	for i: int in range(2, span):
		peak = maxf(peak, levels[i - 2] - levels[i])
	return Vector2(peak, light - shade) / light if light > 0.0 else Vector2.ZERO


# Short grey hair above the ear of the oblique walker. Measure contrast
# and gradient alignment together so a flat patch cannot hide long stripes.
static func lock_gradients(image: Image, start: Vector2i) -> Vector2:
	var xx := 0.0
	var yy := 0.0
	var xy := 0.0
	for y: int in 8:
		for x: int in 10:
			var at := start + Vector2i(x, y)
			var dx := _luma(image.get_pixelv(at + Vector2i.RIGHT)) - _luma(image.get_pixelv(at + Vector2i.LEFT))
			var dy := _luma(image.get_pixelv(at + Vector2i.DOWN)) - _luma(image.get_pixelv(at + Vector2i.UP))
			xx += dx * dx
			yy += dy * dy
			xy += dx * dy
	var energy := xx + yy
	if energy <= 0.0:
		return Vector2.ZERO
	# Difference of eigenvalues over their sum. Central differences span two pixels.
	return Vector2(sqrt(energy / 320.0), Vector2(xx - yy, 2.0 * xy).length() / energy)


# Compare the darkest pair of rows above the eye with the forehead
# directly above it. A single noisy pixel should not define the brow.
static func brow_shadow(image: Image, eye: Vector2i) -> float:
	return brow_profile(image, eye).x


# Report the shadow and the return to skin two rows above the eye.
# Normalize both by the same patch of forehead to compare exposures.
static func brow_profile(image: Image, eye: Vector2i) -> Vector2:
	var skin := 0.0
	var previous := INF
	var lowest := INF
	for dy: int in range(-11, -2):
		var row := 0.0
		for dx: int in range(-1, 2):
			row += _luma(image.get_pixelv(eye + Vector2i(dx, dy)))
		if dy < -8:
			skin += row
		else:
			lowest = minf(lowest, row + previous)
			previous = row
	if skin <= 0.0:
		return Vector2.ZERO
	var lid := 0.0
	for dx: int in range(-1, 2):
		lid += _luma(image.get_pixelv(eye + Vector2i(dx, -2)))
	return Vector2(1.0 - 1.5 * lowest / skin, 3.0 * (lid - 0.5 * lowest) / skin)


# A dark inner point alone can pass the centre test. Follow the arch
# two pixels out and check for light above the iris on both sides.
static func _arch_minima(image: Image, frame: int) -> Vector2:
	var left := Vector2i(793 - frame, 282)
	var right := Vector2i(810 - frame, 283)
	var outer := minf(brow_shadow(image, left + 2 * Vector2i.LEFT), brow_shadow(image, right + 2 * Vector2i.RIGHT))
	var light := minf(brow_profile(image, left).y, brow_profile(image, right).y)
	return Vector2(outer, light)


# In the diffuse frontal fixture both inner ends should carry some
# of the shadow, without losing the arch or blackening the bridge.
static func _brow_range(image: Image, frame: int, extremes: Vector4) -> Vector4:
	for eye: Vector2i in [Vector2i(793, 282), Vector2i(810, 283)]:
		var offset := Vector2i(4 if eye.x < 800 else -4, 0)
		eye.x -= frame
		var centre := brow_shadow(image, eye)
		var inner := brow_profile(image, eye + offset)
		extremes.x = minf(extremes.x, centre)
		extremes.y = maxf(extremes.y, inner.x)
		extremes.z = minf(extremes.z, inner.x - centre)
		extremes.w = minf(extremes.w, inner.y)
	return extremes


# A two-pixel square can read as an isolated dot inside an otherwise
# well-shaped socket. Compare it with the two adjacent columns. Search
# a small neighbourhood because the darkest pair moves during the pan.
static func _eye_isolation(image: Image, frame: int) -> float:
	const WEIGHTS := Vector3(0.2126, 0.7152, 0.0722)
	var peak := 0.0
	for centre: int in [793 - frame, 810 - frame]:
		for y: int in range(281, 286):
			var columns := PackedFloat32Array()
			for x: int in range(centre - 3, centre + 5):
				var pair := image.get_pixel(x, y) + image.get_pixel(x, y + 1)
				columns.append(WEIGHTS.dot(Vector3(pair.r, pair.g, pair.b)))
			for i: int in 5:
				var sides := columns[i] + columns[i + 3]
				if sides > 0.0:
					peak = maxf(peak, 1.0 - (columns[i + 1] + columns[i + 2]) / sides)
	return peak


# Five 2×4 patches above the nostrils. Compare each wall to the mean
# of the ridge and adjacent cheek so a sideways gradient cancels out.
static func nasal_planes(image: Image, ridge: Vector2i) -> Vector2:
	var strips := PackedFloat32Array()
	for i: int in range(-2, 3):
		var light := 0.0
		for y: int in range(ridge.y, ridge.y + 4):
			var x := ridge.x + 4 * i
			light += _luma(image.get_pixel(x, y)) + _luma(image.get_pixel(x + 1, y))
		strips.append(light)
	var left := strips[0] + strips[2]
	var right := strips[4] + strips[2]
	# A single broad shadow also dips against both cheeks. Require
	# the central ridge to rise above the two side planes.
	if strips[1] + strips[3] >= 1.96 * strips[2]:
		return Vector2.ZERO
	if minf(left, right) <= 0.0:
		return Vector2.ZERO
	return Vector2(1.0 - 2.0 * strips[1] / left, 1.0 - 2.0 * strips[3] / right)


# Look for a shadow directly below the tip while the two darker
# nostrils remain distinguishable on either side. Use 3×2 patches.
static func tip_shadow(image: Image, centre: Vector2i) -> float:
	var tip := 0.0
	var base := 0.0
	for dx: int in range(-1, 2):
		for dy: int in 2:
			tip += _luma(image.get_pixel(centre.x + dx, centre.y + dy - 3))
			base += _luma(image.get_pixel(centre.x + dx, centre.y + dy))
	return 1.0 - base / tip if tip > 0.0 else 0.0


# On a frontal view, require two darker wings beside the septum. A
# single hard shadow can give a deep dip but leaves no central ridge.
static func nose_separation(image: Image, centre: Vector2i) -> float:
	var tip := 0.0
	for dy: int in range(-5, -1):
		var row := 0.0
		for dx: int in range(-2, 3):
			row += _luma(image.get_pixel(centre.x + dx, centre.y + dy))
		tip = maxf(tip, row / 5.0)
	if tip == 0.0:
		return 0.0
	# Three adjacent 2x2 patches, from the left wing across to the right.
	var band := Vector3.ZERO
	for dx: int in 6:
		for dy: int in 2:
			band[dx >> 1] += 0.25 * _luma(image.get_pixel(centre.x - 3 + dx, centre.y + dy))
	return maxf(0.0, minf(tip, band.y) - maxf(band.x, band.z)) / tip


# Sum of squared luma differences and largest absolute single-pixel change.
static func pan_stats(previous: Image, current: Image, patch: Rect2i) -> Vector2:
	var peak := 0.0
	var error := 0.0
	for y: int in range(patch.position.y, patch.end.y):
		for x: int in range(patch.position.x, patch.end.x):
			var delta := _luma(previous.get_pixel(x + 1, y)) - _luma(current.get_pixel(x, y))
			error += delta * delta
			peak = maxf(peak, absf(delta))
	return Vector2(error, peak)


# Track the curved silhouette independently in each column. The bright
# ridge moves inward with render scale. Ignore the antialiased edge.
static func scalp_ridge(image: Image, start: Vector2i, height: int) -> float:
	var peaks := PackedFloat32Array()
	for x: int in range(start.x - 10, start.x + 11):
		var y := start.y
		if _luma(image.get_pixel(x, y)) < 100.0:
			return INF
		while y < start.y + height and _luma(image.get_pixel(x, y)) >= 80.0:
			y += 1
		if y == start.y + height or _luma(image.get_pixel(x, y + 12)) >= 60.0:
			return INF
		var peak := 0.0
		for row: int in range(y + 3, y + 12):
			var adjacent := _luma(image.get_pixel(x, row - 1)) + _luma(image.get_pixel(x, row + 1))
			peak = maxf(peak, _luma(image.get_pixel(x, row)) - 0.5 * adjacent)
		peaks.append(peak)
	peaks.sort()
	return peaks[10]


# Across a pale beard the sign of the luma change reverses with the
# lighting. Measure the drop in warmth from skin into grey hair instead.
static func silver_edge(image: Image, patch: Rect2i) -> Vector2:
	var total := Vector2.ZERO
	for x: int in range(patch.position.x, patch.end.x):
		var previous := 0
		var largest := 0
		var contrast := 0
		for y: int in range(patch.position.y, patch.end.y):
			var c := image.get_pixel(x, y)
			var warmth := c.r8 - c.b8
			if y > patch.position.y:
				largest = maxi(largest, previous - warmth)
			if y < patch.position.y + 2:
				contrast += warmth
			elif y >= patch.end.y - 2:
				contrast -= warmth
			previous = warmth
		total += Vector2(largest, 0.5 * contrast)
	return total / patch.size.x


# Scan from the lit cheek into the beard. Track the largest one-pixel
# drop and total contrast separately so erasing the beard is visible.
static func beard_edge(image: Image, patch: Rect2i) -> Vector2:
	var total := Vector2.ZERO
	for y: int in range(patch.position.y, patch.end.y):
		var skin := _luma(image.get_pixel(patch.position.x, y))
		var previous := skin
		var lowest := skin
		var step := 0.0
		for x: int in range(patch.position.x + 1, patch.end.x):
			var level := _luma(image.get_pixel(x, y))
			step = maxf(step, previous - level)
			lowest = minf(lowest, level)
			previous = level
		total += Vector2(step, skin - lowest)
	return total / patch.size.y


static func _cheek_luma(image: Image, centre: Vector2i) -> float:
	var skin := 0.0
	for y: int in [centre.y + 4, centre.y + 5]:
		for x: int in range(centre.x - 3, centre.x + 4):
			skin += _luma(image.get_pixel(x, y))
	return skin / 14.0


# The darkest adjacent pair can move across the six-pixel eye.
# Compare it with the remaining four pixels and normalize by the cheek.
static func gaze_contrast(image: Image, start: Vector2i) -> float:
	var eye := 0.0
	var skin := 0.0
	var previous := INF
	var pair := INF
	for x: int in range(start.x, start.x + 6):
		var level := _luma(image.get_pixel(x, start.y))
		pair = minf(pair, previous + level)
		previous = level
		eye += level
		skin += _luma(image.get_pixel(x, start.y + 4))
	var rest := (eye - pair) / 4.0
	return (rest - pair / 2.0) / (skin / 6.0) if skin > 0.0 else 0.0


# Compare the dark centre with the tapered ends. The cheek is a
# steadier reference than the forehead when a fringe crosses the brow.
static func eye_shadow(image: Image, centre: Vector2i) -> Vector2:
	var skin := _cheek_luma(image, centre)
	var core := 0.0
	var ends := 0.0
	for dx: int in range(-5, 6):
		var lowest := skin
		for y: int in range(centre.y - 2, centre.y + 3):
			lowest = minf(lowest, _luma(image.get_pixel(centre.x + dx, y)))
		if absi(dx) <= 1:
			core += skin - lowest
		elif absi(dx) >= 3:
			ends += skin - lowest
	if core == 0.0:
		return Vector2.ZERO
	return Vector2(core / (3.0 * skin), ends / (2.0 * core))


# Keep the iris sample fixed so a dark lash cannot stand in for a faded
# iris. Compare the middle 3×3 patch with two columns on each side.
static func iris_patch(image: Image, centre: Vector2i) -> Vector2:
	var cheek := _cheek_luma(image, centre + Vector2i.DOWN)
	if cheek == 0.0:
		return Vector2.ZERO
	var core := 0.0
	var ends := 0.0
	var blue := 0.0
	for dy: int in range(-1, 2):
		for dx: int in range(-3, 4):
			var pixel := image.get_pixelv(centre + Vector2i(dx, dy))
			if absi(dx) <= 1:
				core += _luma(pixel)
				blue += pixel.b8 - pixel.r8
			else:
				ends += _luma(pixel)
	return Vector2((ends / 12.0 - core / 9.0) / cheek, blue / 9.0)


# In deep shade a small absolute blue excess can dominate the iris.
# Sum the fixed 3×3 patch before dividing so black samples have no weight.
static func iris_tint(image: Image, centre: Vector2i) -> float:
	var red := 0.0
	var blue := 0.0
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var pixel := image.get_pixelv(centre + Vector2i(dx, dy))
			red += pixel.r8
			blue += pixel.b8
	return (blue - red) / (blue + red) if blue + red > 0.0 else 0.0


# Use a small patch to stay above the beard and below the eye.
static func red_share(image: Image, centre: Vector2i) -> float:
	var red := 0
	var total := 0
	for y: int in range(-1, 2):
		for x: int in range(-1, 2):
			var c := image.get_pixelv(centre + Vector2i(x, y))
			red += c.r8
			total += c.r8 + c.g8 + c.b8
	return float(red) / total if total > 0 else 0.0


# Compare the blue share of the 5×3 eye to its 11×9 surround, excluding
# the eye itself. Take the median across one-pixel shifts in both axes.
static func eye_blue_shift(image: Image, centre: Vector2i) -> float:
	var samples: Array[float] = []
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var at := centre + Vector2i(dx, dy)
			var core := Vector2.ZERO
			var surround := Vector2.ZERO
			for y: int in range(-4, 5):
				for x: int in range(-5, 6):
					var c := image.get_pixel(at.x + x, at.y + y)
					var light := Vector2(c.b8, c.r8 + c.g8 + c.b8)
					if absi(x) <= 2 and absi(y) <= 1:
						core += light
					else:
						surround += light
			samples.append(core.x / core.y - surround.x / surround.y if core.y > 0 and surround.y > 0 else 0.0)
	samples.sort()
	return samples[4]


# Align the 7×3 shadow sample to the darkest row near the eye. Use
# the same offset for the cheek so the ratio follows the head.
static func _eye_row(image: Image, centre: Vector2i) -> Vector2i:
	var darkest := INF
	var eye := centre
	for dy: int in range(-2, 3):
		var row := 0.0
		for dx: int in range(-3, 4):
			row += _luma(image.get_pixelv(centre + Vector2i(dx, dy)))
		if row < darkest:
			darkest = row
			eye.y = centre.y + dy
	return eye


# At the moving crease, compare two columns towards the temple with
# the same two towards the nose. Orient each side of the face outwards.
static func outer_lid_light(image: Image, centre: Vector2i, outward: int) -> float:
	var eye := _eye_row(image, centre)
	var cheek := _cheek_luma(image, eye + Vector2i.DOWN)
	var lift := 0.0
	for distance: int in [2, 3]:
		lift += _luma(image.get_pixel(eye.x + distance * outward, eye.y - 2))
		lift -= _luma(image.get_pixel(eye.x - distance * outward, eye.y - 2))
	return 0.5 * lift / cheek if cheek > 0.0 else 0.0


static func dark_eye_pixels(image: Image, centre: Vector2i) -> int:
	var eye := _eye_row(image, centre)
	var threshold := 0.40 * _cheek_luma(image, eye + Vector2i.DOWN)
	var count := 0
	for dy: int in range(-1, 2):
		for dx: int in range(-3, 4):
			if _luma(image.get_pixelv(eye + Vector2i(dx, dy))) < threshold:
				count += 1
	return count


# Fraction of the eye's darkness left two or three rows below the centre,
# paired with the original contrast. Track the darkest nearby row only
# for contrast so a tie between two lash rows cannot move the sample.
static func lower_lid_shadow(image: Image, centre: Vector2i, offset: int = 2) -> Vector2:
	var core := INF
	var lid := 0.0
	var cheek := 0.0
	for dy: int in [-1, 0, 1, offset, 5, 6]:
		var row := 0.0
		for dx: int in range(-3, 4):
			row += _luma(image.get_pixelv(centre + Vector2i(dx, dy)))
		if dy < 2:
			core = minf(core, row)
		elif dy == offset:
			lid = row
		else:
			cheek += 0.5 * row
	if core >= cheek:
		return Vector2.ZERO
	return Vector2((cheek - lid) / (cheek - core), (cheek - core) / cheek)


# From the iris down to the cheek, find the steepest rise in brightness.
# Average five columns before differencing so the moving pupil stays inside.
static func lower_lid_step(image: Image, centre: Vector2i) -> float:
	var skin := _cheek_luma(image, centre)
	if skin == 0.0:
		return 0.0
	var peak := 0.0
	var previous := 0.0
	for y: int in range(centre.y, centre.y + 5):
		var row := 0.0
		for x: int in range(centre.x - 2, centre.x + 3):
			row += _luma(image.get_pixel(x, y))
		if y > centre.y:
			peak = maxf(peak, row - previous)
		previous = row
	return peak / (5.0 * skin)


# In the paused street shot, the lash spans rows 0–3 and skin recovers
# over rows 3–6. Measure the largest *drop* after that recovery starts,
# including a line spread over two rows. Return core contrast alongside
# it so an eye blurred into the cheek cannot pass as a smooth lid.
static func lower_lid_falloff(image: Image, start: Vector2i) -> Vector2:
	var core := INF
	var peak := 0.0
	var drop := 0.0
	var cheek := 0.0
	for y: int in 9:
		var row := 0.0
		for x: int in 4:
			row += _luma(image.get_pixelv(start + Vector2i(x, y)))
		if y <= 3:
			core = minf(core, row)
		if y >= 7:
			cheek += 0.5 * row
		elif y >= 3:
			peak = maxf(peak, row)
			drop = maxf(drop, peak - row)
	if cheek <= 0.0:
		return Vector2.ZERO
	return Vector2(drop / cheek, (cheek - core) / cheek)


# A single dark sample can survive even when a moving eye disappears.
# Find the darkest central 3x2 patch, then measure the longest continuous
# run at least 30% darker than the cheek across those same two rows.
static func eye_band(image: Image, centre: Vector2i) -> Vector2:
	var pair := 2.0 * _cheek_luma(image, centre)
	if pair == 0.0:
		return Vector2.ZERO
	var best := INF
	var row := centre.y
	for y: int in range(centre.y - 2, centre.y + 2):
		var total := 0.0
		for x: int in range(centre.x - 1, centre.x + 2):
			total += _luma(image.get_pixel(x, y)) + _luma(image.get_pixel(x, y + 1))
		if total < best:
			best = total
			row = y
	var run := 0
	var width := 0
	for x: int in range(centre.x - 3, centre.x + 4):
		var level := _luma(image.get_pixel(x, row)) + _luma(image.get_pixel(x, row + 1))
		run = run + 1 if level <= 0.70 * pair else 0
		width = maxi(width, run)
	return Vector2(1.0 - best / (3.0 * pair), width)


# Brightest ridge between two darker rows in a 3 by 10 pixel column.
# Use display luma so PNG captures and decoded street frames are comparable.
static func lid_contrast(image: Image, x: int, y: int) -> float:
	var rows: Array[float] = []
	for j: int in range(y - 8, y + 2):
		var total := 0.0
		for i: int in range(x - 1, x + 2):
			total += _luma(image.get_pixel(i, j))
		rows.append(total / 3.0)
	var peak := 0.0
	var above := rows[0]
	for i: int in range(1, rows.size() - 1):
		var below: float = rows.slice(i + 1).min()
		peak = maxf(peak, rows[i] - maxf(above, below))
		above = minf(above, rows[i])
	return peak


# Normalize against the nearby forehead and cheek. A ten-level ridge on
# shaded skin is far more conspicuous than the same difference in sunlight.
static func relative_lid_contrast(image: Image, x: int, y: int) -> float:
	var total := 0.0
	for dy: int in [-10, -9, 4, 5]:
		for i: int in range(x - 3, x + 4):
			total += _luma(image.get_pixel(i, y + dy))
	return lid_contrast(image, x, y) * 28.0 / total if total > 0.0 else 0.0


func _report_lids(image: Image, left: int, right: int, y: int) -> void:
	print("Lid contrast ", lid_contrast(image, left, y), ", ", lid_contrast(image, right, y))
	print("Lid contrast / skin %.1f%%, %.1f%%" % [
		100.0 * relative_lid_contrast(image, left, y), 100.0 * relative_lid_contrast(image, right, y)])


# Exercise a distant and a near build of the same two chunks before
# capturing the walkers. No extra scenery in the neutral control views.
func _tree_line() -> void:
	var trees := VegetationSystem.new()
	root.add_child(trees)
	for species: VegetationSpecies in VegetationLibrary.create_default():
		trees.register_species(species)
	trees.update_viewer(Vector3(600, 0, 600))
	for x: int in [-1, 0]:
		var edge := 64.0 if x < 0 else 0.0
		var side := -1.0 if x < 0 else 1.0
		trees.set_chunk(x, -1, {
			"species": PackedInt32Array([VegetationLibrary.BIRCH, VegetationLibrary.HAZEL_BUSH, VegetationLibrary.OAK]),
			"state": PackedByteArray([0, 0, 0]),
			"positions": PackedVector3Array([Vector3(edge + side * 3.6, 0, 59),
				Vector3(edge + side * 1.4, 0, 56 + x), Vector3(edge + side * 1.9, 0, 49 - x * 2)]),
			"yaw": PackedFloat32Array([side * 1.8, side, side * 0.7]),
			"scale": PackedFloat32Array([0.9 + 0.25 * x, 1.2 - x * 0.18, 1.1]),
		})
	trees.flush()
	trees.update_viewer(cam.global_position)
	trees.flush()
	print("Trees ", trees.instance_count(), " collision bodies ", trees.collision_body_count(), " pending ", trees.pending_builds())
