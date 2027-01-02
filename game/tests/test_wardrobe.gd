extends TestCase
## The two rendering tiers share one appearance even when the skeleton is
## replaced by a crowd template. Exercise the exact float path the GPU sees.


func test_pooled_short_locks() -> void:
	var rig := HumanRig.new()
	add(rig)
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	var joints := HumanSkeleton.joints(p)
	var mesh := HumanMesh.to_mesh(HumanMesh.build(p))
	var skin := HumanSkeleton.make_skin(joints)
	var colour := BodyParams.HAIR_COLORS[1]
	p.hair_color = colour
	# Reuse a rig across cuts, holding the geometry and colour fixed.
	for style: int in [BodyParams.HAIR_SHORT, BodyParams.HAIR_MEDIUM, BodyParams.HAIR_LONG,
			BodyParams.HAIR_BALD, BodyParams.HAIR_PONYTAIL, BodyParams.HAIR_CURLY, BodyParams.HAIR_SHORT]:
		p.hair_style = style
		var packed := CrowdRenderer.pack_look(p, 0.5)
		rig.assign(10 + style, p, mesh, skin, joints)
		rig.set_outdoors(false)
		var hair: Color = rig.mesh_instance.get_instance_shader_parameter(&"hair_col")
		var pattern: float = {
			BodyParams.HAIR_SHORT: 0.0, BodyParams.HAIR_BALD: 0.5, BodyParams.HAIR_PONYTAIL: 0.75,
		}.get(style, 1.0)
		check_eq(hair, Color(colour, pattern), "lock pattern follows cut")
		check_eq(p.hair_color, colour, "keep body colour intact")
		check_eq(CrowdRenderer.pack_look(p, 0.5), packed, "keep crowd appearance intact")
	# Dark receding hair has a shorter, sparser layer. Reuse the same
	# rig across the entire palette including both limits of tinting.
	p.hair_style = BodyParams.HAIR_BALD
	for i: int in BodyParams.HAIR_COLORS.size():
		for tint: float in [0.865, 1.135]:
			p.hair_color = Color(BodyParams.HAIR_COLORS[i] * tint, 1.0)
			rig.apply_look(p, true)
			var actual: Color = rig.mesh_instance.get_instance_shader_parameter(&"hair_col")
			check_eq(actual, Color(p.hair_color, 0.5 if i < 3 else 1.0), "receding palette %d" % i)
	# Tinted palette extremes. Pulling back warm hair should leave
	# enough contrast to see pale locks in profile.
	const TINTS := [
		Color(0.64, 0.49, 0.352), Color(0.44, 0.43, 0.407, 0.75),
		Color(0.67, 0.35, 0.14), Color(0.337, 0.18, 0.117),
	]
	for style: int in [BodyParams.HAIR_LONG, BodyParams.HAIR_PONYTAIL]:
		p.hair_style = style
		for expected: Color in TINTS:
			p.hair_color = Color(expected, 1.0)
			rig.apply_look(p, true)
			var hair: Color = rig.mesh_instance.get_instance_shader_parameter(&"hair_col")
			check_eq(hair, expected, "blond and copper stay distinct from silver")


func test_oblique_eye_contrast_follows_glance() -> void:
	const Profile = preload("res://devtools/people_hair_profile.gd")
	var image := Image.create(24, 24, false, Image.FORMAT_RGB8)
	var centre := Vector2i(12, 10)
	for shift: int in [-2, 0, 2]:
		image.fill(Color8(80, 80, 80))
		image.fill_rect(Rect2i(11 + shift, 10, 3, 2), Color8(20, 20, 20))
		check_near(Profile.eye_ratio(image, centre), 0.25, 0.001, "track moving iris")
	image.fill(Color.BLACK)
	check(is_inf(Profile.eye_ratio(image, centre)), "missing cheek")
	check(Profile.eye_contrast_passes(Vector3(0.27, 0.21, 0.22)), "open eyes")
	for bad: Vector3 in [Vector3(0.18, 0.11, 0.22), Vector3(0.28, 0.60, 0.22), Vector3(0.28, 0.21, INF)]:
		check(not Profile.eye_contrast_passes(bad), "blocked, faded or missing eye")


func test_dark_hair_profile_distinguishes_blocked_and_missing_hair() -> void:
	const Profile = preload("res://devtools/people_hair_profile.gd")
	var image := Image.create(48, 32, false, Image.FORMAT_RGB8)
	var eye := Vector2i(16, 12)
	image.fill(Color8(32, 32, 32))
	image.fill_rect(Rect2i(29, 14, 6, 10), Color8(54, 54, 54))
	for shade: int in [5, 11, 24]:
		image.fill_rect(Rect2i(13, 14, 9, 10), Color8(shade, shade, shade))
		var band := Profile.profile_levels(image, eye)
		check_eq(Profile.profile_passes(band), shade == 11, "hair level %d" % shade)


func test_nape_rise_tracks_the_projected_eye() -> void:
	const Profile = preload("res://devtools/people_hair_profile.gd")
	var image := Image.create(64, 40, false, Image.FORMAT_RGB8)
	for eye: Vector2i in [Vector2i(12, 8), Vector2i(42, 20)]:
		image.fill(Color.BLACK)
		check(not Profile.nape_passes(Profile.profile_nape(image, eye)), "missing profile")
		for x: int in 16:
			var level := 10 + 2 * x
			image.fill_rect(Rect2i(eye.x - 5 + x, eye.y + 1, 1, 9), Color8(level, level, level))
		var ramp := Profile.profile_nape(image, eye)
		check_near(ramp.x, 0.5, 0.001, "halfway through a linear rise")
		check_near(ramp.y, 28.0, 0.001, "mean contrast between pairs")
		check(Profile.nape_passes(ramp), "visible fade toward ear")
		image.fill_rect(Rect2i(eye.x - 3, eye.y + 1, 7, 9), Color8(12, 12, 12))
		var wedge := Profile.profile_nape(image, eye)
		check_near(wedge.y, ramp.y, 0.001, "same endpoints")
		check(not Profile.nape_passes(wedge), "dark wedge")
	check(not Profile.nape_passes(Vector2(0.5, 3.0)), "washed out")
	check(not Profile.nape_passes(Vector2(0.95, 28.0)), "rise ends too early")


func test_temple_fade_separates_a_crease_from_a_gradient() -> void:
	const Profile = preload("res://devtools/people_hair_profile.gd")
	var image := Image.create(96, 96, false, Image.FORMAT_RGB8)
	var eye := Vector2i(48, 48)
	image.fill(Color.WHITE)
	check(is_inf(Profile.temple_fade(image, eye).x), "missing head")
	for top: int in [18, 26]:
		image.fill(Color.WHITE)
		image.fill_rect(Rect2i(24, top, 48, 50), Color8(24, 24, 24))
		var bare := Profile.temple_fade(image, eye)
		check_near(bare.y, 0.0, 0.001, "missing hair")
		for y: int in 23:
			var shade := 24 - clampi(y - 12, 0, 4)
			image.fill_rect(Rect2i(24, top + y, 48, 1), Color8(shade, shade, shade))
		var fade := Profile.temple_fade(image, eye)
		image.fill_rect(Rect2i(24, top + 13, 48, 10), Color8(20, 20, 20))
		var line := Profile.temple_fade(image, eye)
		check_near(line.x, 4.0, 0.001, "one abrupt step")
		check_near(fade.x, 1.0, 0.001, "gradual darkening")
		check_near(fade.y, line.y, 0.001, "same total change")
		check(Profile.temple_passes(fade), "visible gradient")
		check(not Profile.temple_passes(bare) and not Profile.temple_passes(line), "erased or painted hair")


func test_dark_hair_ridge_tracks_the_moving_edge() -> void:
	const Profile = preload("res://devtools/people_hair_profile.gd")
	var image := Image.create(112, 96, false, Image.FORMAT_RGB8)
	var eye := Vector2i(56, 42)
	image.fill(Color.WHITE)
	check(is_inf(Profile.hair_ridge(image, eye)), "missing head")
	for rise: int in [12, 29]:
		image.fill(Color.WHITE)
		for y: int in range(rise, rise + 44):
			var edge := 75 + (y - rise) / 3
			image.fill_rect(Rect2i(23, y, edge - 23, 1), Color8(20, 20, 20))
			image.set_pixel(edge - 4, y, Color8(26, 26, 26))
		check_near(Profile.hair_ridge(image, eye), 6.0, 0.01, "ridge follows the silhouette")


func test_crowd_outfits_round_trip() -> void:
	var stage := Node3D.new()
	add(stage)
	var crowd := CrowdRenderer.new()
	crowd.setup(stage.get_world_3d().scenario, 1)
	var cuts := {}
	var bags := {}
	for k in 256:
		var ident := BodyParams.canonical("male" if k % 2 else "female")
		ident.appearance_seed = k * 7919 - 814233
		var p := BodyParams.from_identity(ident)
		var other := BodyParams.from_identity(ident)
		check(p.top == other.top and p.bag == other.bag and p.cuff == other.cuff, "reproducible clothing")
		var words := CrowdRenderer.pack_look(p, 0.5)
		crowd.begin()
		check(crowd.add(0, Transform3D.IDENTITY, words, false, 0.0, 0.0, 0.0, 0.0, 0.0), "reuse outfit slot")
		var wear := _word_bits(crowd._all[14])
		check_eq(wear, words.z, "all unsigned outfit and expression bits survive float32")
		check_eq((wear >> 23) & 1, 0, "resting expression cannot add glasses")
		check_eq((wear >> 18) & 7, p.top, "style survives packing")
		check_eq((wear >> 21) & 3, p.bag, "bag survives packing")
		check_eq(wear & 65535, CrowdRenderer.pack565(p.hair_color), "does not overwrite hair")
		var rest := HumanRig.resting_expression(p.seed)
		var mouth := float((wear >> 24) & 7) * (2.0 / 7.0) - 1.0
		var bias := float((wear >> 27) & 3) * 0.5 - 0.75
		check_eq(wear >> 29, int(rest.y >= 0.5), "brow follows the detailed rig")
		check_near(mouth, rest.x * 2.0 - 1.0, 1.0 / 7.0, "nearest signed mouth height")
		check_near(bias, rest.z * 2.0 - 1.0, 0.25, "signed bias stays in its bin")
		check_eq((words.x >> 16) & 1, int(p.sleeve > 0.9), "sleeve survives packing")
		if p.top >= BodyParams.Top.JACKET:
			check(p.sleeve == 1.0 and p.shirt_y < p.hip_y, "outer layer covers hip and arm")
		cuts[p.top] = true
		bags[p.bag] = true
	crowd.free_rids()
	check_eq(cuts.size(), BodyParams.Top.size(), "seed sample exercises every top")
	check_eq(bags.size(), BodyParams.Bag.size(), "seed sample exercises both bags and empty hands")


# Both shader words have the same exponent bias.
func _word_bits(value: float) -> int:
	return PackedFloat32Array([absf(value)]).to_byte_array().decode_u32(0) - 0x20000000


func test_crowd_reuses_unchanged_template_buffers() -> void:
	var stage := Node3D.new()
	add(stage)
	var crowd := CrowdRenderer.new()
	crowd.setup(stage.get_world_3d().scenario, 2)
	var probing := FrameProbe.enabled
	FrameProbe.set_enabled(true)
	var xf := Transform3D.IDENTITY
	var look := Vector3i.ZERO
	for frame: int in 2:
		crowd.begin()
		for kind: int in CrowdRenderer.KINDS.size():
			for slot: int in 2:
				# Non-binary angles and packed knees repeat exactly after float32 rounding.
				check(crowd.add(kind, xf, look, true, 31.0, 0.3, 0.4, 0.5, 0.6,
						-0.7, 0.2, 0.0, Vector3.ONE, 0.2, 0.1), "submit every slot")
				var flags := 0 if frame else CrowdRenderer.WRITE_BASIS | CrowdRenderer.WRITE_LOOK
				check_eq(crowd.last_write_flags, flags | CrowdRenderer.WRITE_TILT, "trace exact cache path")
			check(not crowd.add(kind, xf, look, true, 31.0, 0.3, 0.4, 0.5, 0.6), "capacity retained")
			check_eq(crowd.last_write_flags, CrowdRenderer.WRITE_FULL, "trace rejected slot")
		crowd.commit()
		check_eq(crowd.stat_instances, 8, "reused slots stay visible")
		check_eq(crowd.stat_uploads, 0 if frame else 4, "only first frame needs uploads")
	# A single float32 step in the second slot must dirty just its template.
	var next := 0.5 + pow(2.0, -24)
	crowd.begin()
	for hip: float in [0.5, next]:
		crowd.add(2, xf, look, true, 31.0, 0.3, 0.4, hip, 0.6, -0.7, 0.2, 0.0, Vector3.ONE, 0.2, 0.1)
	check_eq(crowd._all[5 * CrowdRenderer.STRIDE + 18], next, "update the changed hip")
	# Abandon the frame, hide everyone, then show the changed slots.
	crowd.begin()
	crowd.commit()
	check_eq(crowd.stat_instances, 0, "empty templates hidden")
	check_eq(crowd._uploaded[2][CrowdRenderer.STRIDE + 18], 0.5, "empty commit must keep last submission")
	for hip: float in [0.5, next]:
		crowd.add(2, xf, look, true, 31.0, 0.3, 0.4, hip, 0.6, -0.7, 0.2, 0.0, Vector3.ONE, 0.2, 0.1)
		check_eq(crowd.last_write_flags, CrowdRenderer.WRITE_TILT, "unchanged basis and appearance")
	crowd.commit()
	check_eq(crowd.stat_uploads, 1, "upload pending change when visible")
	check_eq(crowd._uploaded[2][CrowdRenderer.STRIDE + 18], next, "one-bit change reaches the upload")
	crowd.begin()
	crowd.add(2, xf, look, true, 31.0, 0.3, 0.4, 0.5, 0.6, -0.7, 0.2, 0.0, Vector3.ONE, 0.2, 0.1)
	crowd.commit()
	check_eq(crowd.stat_uploads, 0, "identical prefix reuses uploaded data")
	check_eq(crowd._last[2], 1, "shrink visibility even without uploading")
	crowd.begin()
	crowd.add(2, xf, look, true, 31.0, 0.3, 0.4, 0.5, 0.6, -0.7, 0.2, 0.01, Vector3.ONE, 0.2, 0.1)
	check_eq(crowd.last_write_flags, CrowdRenderer.WRITE_LOOK | CrowdRenderer.WRITE_TILT, "gaze alone changes the look")
	crowd.commit()
	check_eq(crowd.stat_uploads, 1, "submit a gaze-only change")
	# With a zero payload oval glasses flip only the sign of the
	# smallest green word. Approximate comparison would lose this bit.
	var green := crowd._uploaded[2][13]
	crowd.begin()
	look.y = ~look.y
	crowd.add(2, xf, look, true, 31.0, 0.3, 0.4, 0.5, 0.6, -0.7, 0.2, 0.01, Vector3.ONE, 0.2, 0.1)
	crowd.commit()
	check_eq(crowd.stat_uploads, 1, "upload a sign-only change")
	check(green > 0.0 and crowd._uploaded[2][13] == -green, "preserve the frame shape bit")
	FrameProbe.set_enabled(probing)
	crowd.free_rids()


func test_vertical_looks_reuse_the_shirt_word() -> void:
	var stage := Node3D.new()
	add(stage)
	var crowd := CrowdRenderer.new()
	crowd.setup(stage.get_world_3d().scenario, 1)
	for kind: int in CrowdRenderer.KINDS.size():
		var pivot := HumanSkeleton.joints(crowd.templates[kind])[HumanSkeleton.HEAD]
		check_eq(crowd.materials[kind].get_shader_parameter(&"head_hinge"), pivot, "pitch about atlas")
	# Alternate between the integer and fractional formats in one slot.
	# Include the two extreme signed shirts, even the zero-payload case.
	for low: int in [0, 1, 0x0fffff, 0x055aab]:
		for cut: int in [0, -1, 0]:
			var look := Vector3i(low + (cut << 24), 0, 0)
			# A gaze of -1 sets all three high bits, reaching 0xffffff
			# with the brightest outdoor shirt and every flag set.
			for x: int in range(-3, 4):
				for outside: bool in [false, true]:
					var shirt := look.x | (int(outside) << 20) | ((x & 7) << 21)
					for key: int in range(57) + [28, 28]:
						var pitch := key / 3 - 9
						var y := key % 3 - 1
						crowd.begin()
						crowd.add(0, Transform3D.IDENTITY, look, outside, 0.0, 0.0, 0.0, 0.0, 0.0,
								0.0, 0.0, x / 128.0, Vector3.ONE, 0.0, pitch / 40.0, y / 128.0)
						var red := crowd._all[12]
						if key == 28:
							check_eq(red, float(shirt), "return to the original integer")
						else:
							check(is_finite(red) and absf(red) < 1.0 and (red < 0.0) == (cut < 0), "signed tilt")
							var decoded := PackedFloat32Array([absf(red)]).to_byte_array().decode_u32(0) - 0x02000000
							check_eq(decoded >> 24, key, "neck and eye direction")
							check_eq(decoded & 0xffffff, shirt & 0xffffff, "shirt, sleeves, cut, light and gaze")
	crowd.free_rids()


func test_speech_keeps_all_arm_angles_and_releases_the_slot() -> void:
	var stage := Node3D.new()
	add(stage)
	var crowd := CrowdRenderer.new()
	crowd.setup(stage.get_world_3d().scenario, 1)
	for k: int in CrowdRenderer.KINDS.size():
		var p := crowd.templates[k]
		var pose := HumanPose.new(p)
		var look := CrowdRenderer.pack_look(p, 0.44)
		var hinge := HumanSkeleton.joints(p)[HumanSkeleton.JAW]
		check_eq(crowd.materials[k].get_shader_parameter(&"jaw_pivot"), hinge, "template jaw joint")
		for arm: int in [0, 0x7fffff, 0x800000, 0xa4c036, 0xffffff]:
			pose.crowd_arm = float(arm)
			# Include the return to the original, nonnegative word.
			for sample: int in 17:
				var aperture := sample % 16
				pose.crowd_jaw = aperture / 15.0
				crowd.begin()
				check(pose.add_to_crowd(crowd, k, look, Vector3.ONE), "reuse the gesture slot")
				var alpha := crowd._all[k * CrowdRenderer.STRIDE + 15]
				check(is_finite(alpha), "finite gesture word")
				if aperture == 0:
					check_eq(alpha, pose.crowd_arm, "silent gesture unchanged")
				else:
					check(alpha < 0.0, "speaking gesture sign")
					var bits := PackedFloat32Array([-alpha]).to_byte_array().decode_u32(0) - 0x4b000000
					check_eq(bits >> 24, aperture, "jaw opening survives upload")
					check_eq(bits & 0xffffff, arm, "all four arm angles survive upload")
	crowd.free_rids()


func test_blue_word_survives_crowd_slot_reuse() -> void:
	var stage := Node3D.new()
	add(stage)
	var crowd := CrowdRenderer.new()
	crowd.setup(stage.get_world_3d().scenario, 1)
	# Change only the six expression bits, crossing the split exponent
	# and returning to neutral clothing after the largest possible word.
	for low: int in [0, 0x7fffff, 0x800000, -0x800000, 0xffffff, -0xffffff, 0]:
		for code: int in 64:
			var raw := absi(low) | (code << 24)
			var look := Vector3i(0, 0, -raw if low < 0 else raw)
			crowd.begin()
			check(crowd.add(0, Transform3D.IDENTITY, look, false, 0.0, 0.0, 0.0, 0.0, 0.0), "reuse one slot")
			var blue := crowd._all[14]
			check(is_finite(blue) and (blue < 0.0) == (low < 0), "finite blue with original frame sign")
			check_eq(_word_bits(blue), raw, "all 30 colour, clothing, frame and expression bits")
	crowd.free_rids()


func test_crowd_facial_hair_by_age() -> void:
	for sex: int in [BodyParams.SEX_MALE, BodyParams.SEX_FEMALE]:
		var ident := BodyParams.canonical("male")
		ident.sex = sex
		for age: int in [3, 8, 13, 15, 16, 17, 18, 80]:
			ident.age_years = age
			for beard: bool in [false, true]:
				ident.flags = BodyParams.FLAG_BEARD if beard else 0
				for code: int in [-3, -1, 0, 1, 2, 3, 4]:
					ident.appearance_seed = code
					var p := BodyParams.from_identity(ident)
					var expected := 0
					if sex == BodyParams.SEX_MALE and beard and age >= 16:
						expected = 6 if code in [-3, 0, 3] else 7
					elif sex == BodyParams.SEX_MALE and age >= 18:
						expected = 1 + ((code + 5) % 5)
					var green := CrowdRenderer.pack_look(p, 0.0).y
					check_eq((green >> 27) & 1, code & 1, "part follows the detailed cut")
					check_eq(green >> 28, clampi(roundi(p.stoop * 3.8), 0, 3), "spine bend follows identity")
					check_eq((green >> 24) & 7, expected, "match near facial hair at age %d" % age)


func test_green_word_survives_crowd_slot_reuse() -> void:
	var stage := Node3D.new()
	add(stage)
	var crowd := CrowdRenderer.new()
	crowd.setup(stage.get_world_3d().scenario, 1)
	# Isolate the green word, even for combinations of facial hair and
	# frames that share a seed. Start on an untouched zero slot.
	for low: int in [0, 0x7fffff, 0x800000, 0x80a55b, 0xffffff, 0]:
		for oval: bool in [false, true]:
			for mode: int in range(64) + [63, 0, 7, 7, 15, 15, 0]:
				var raw := (mode << 24) | low
				var look := Vector3i(0, ~raw if oval else raw, 0)
				crowd.begin()
				check(crowd.add(0, Transform3D.IDENTITY, look, false, 0.0, 0.0, 0.0, 0.0, 0.0), "reuse one slot")
				var green := crowd._all[13]
				check_eq(green < 0.0, oval, "oval sign survives zero and all bits set")
				check(is_finite(green) and green != 0.0, "normal green magnitude")
				check_eq(_word_bits(green), raw, "all 30 skin, trouser, facial hair, part and posture bits")
	crowd.free_rids()


func test_glasses_survive_crowd_slot_reuse() -> void:
	var stage := Node3D.new()
	add(stage)
	var crowd := CrowdRenderer.new()
	crowd.setup(stage.get_world_3d().scenario, 1)
	var p := BodyParams.from_identity(BodyParams.canonical("male"))
	p.hair_color = Color.WHITE  # All low bits set, including the last bit of blue.
	p.top = BodyParams.Top.VEST
	for bag: int in BodyParams.Bag.values():
		p.bag = bag as BodyParams.Bag
		for outdoors: bool in [true, false]:
			for frame: int in [0, 1, -1, 2, -2, 0]:
				p.glasses = frame != 0
				var oval := absi(frame) == 2
				p.seed = (12 if frame < 0 else 9) if oval else (119 if frame < 0 else 11)
				p.bottom_color = Color.WHITE if outdoors else Color.BLACK
				var look := CrowdRenderer.pack_look(p, 1.0 if outdoors else 0.0)
				crowd.begin()
				check(crowd.add(0, Transform3D.IDENTITY, look, outdoors, 0.0,
					0.0, 0.0, 0.0, 0.0, 0.0, 0.0, -2.0 / 128.0), "reuse first slot")
				var flags := int(crowd._all[12]) >> 16
				var green := crowd._all[13]
				check_eq(green < 0.0, oval, "round frames")
				var skin := _word_bits(green)
				check_eq(skin & 0xffffff, 0xffffff if outdoors else 0, "skin and trousers")
				check_eq((skin >> 27) & 1, p.seed & 1, "frame shape leaves part unchanged")
				check_eq((skin >> 24) & 7, 1 + posmod(p.seed, 5), "frames leave stubble intact")
				var blue := crowd._all[14]
				var wear := _word_bits(blue)
				check_eq(-wear if blue < 0.0 else wear, look.z, "signed word survives float32 storage")
				check_eq(((wear >> 23) & 1) * signi(look.z), signi(frame), "clear, dark or brass frame")
				check_eq((wear >> 21) & 3, bag, "frame leaves bag intact")
				check_eq((wear >> 18) & 7, p.top, "frame leaves top intact")
				check_eq(wear & 65535, 65535, "preserve all hair bits")
				check_eq(flags >> 5, 6, "preserve signed gaze")
				check_eq((flags >> 4) & 1, int(outdoors), "preserve outdoor visibility")
	crowd.free_rids()


func test_curls_preserve_shirt_and_glance_in_reused_slot() -> void:
	var stage := Node3D.new()
	add(stage)
	var crowd := CrowdRenderer.new()
	crowd.setup(stage.get_world_3d().scenario, 1)
	var p := BodyParams.from_identity(BodyParams.canonical("female"))
	p.glasses = true
	p.seed = 12  # Round brass frames use both other signs.
	for colour: Color in [Color.BLACK, Color.WHITE]:
		p.top_color = colour
		p.hem = 0.45 if colour == Color.BLACK else 1.0
		p.sleeve = 0.42 if colour == Color.BLACK else 1.0
		var shirt := 0 if colour == Color.BLACK else 0x3ffff
		for outdoors: bool in [false, true]:
			for gaze: int in range(-3, 4):
				var expected := shirt | (int(outdoors) << 20) | ((gaze & 7) << 21)
				for curly: bool in [true, false, true]:
					p.hair_style = BodyParams.HAIR_CURLY if curly else BodyParams.HAIR_SHORT
					var look := CrowdRenderer.pack_look(p, 0.4)
					crowd.begin()
					check(crowd.add(1, Transform3D.IDENTITY, look, outdoors, 0.0,
						0.0, 0.0, 0.0, 0.0, 0.0, 0.0, gaze / 128.0), "reuse female slot")
					var start := CrowdRenderer.STRIDE + 12
					var red := crowd._all[start]
					check_eq(red < 0.0, curly, "curl flag survives float32")
					check_eq(int(red + 16777216.0 if red < 0.0 else red), expected, "shirt, sleeves, hem, outdoors and gaze")
					check(crowd._all[start + 1] < 0.0 and crowd._all[start + 2] < 0.0, "round brass frames retained")
	crowd.free_rids()


func test_wardrobe_silhouette_and_budget() -> void:
	var ident := BodyParams.canonical("male")
	ident.appearance_seed = 87
	var p := BodyParams.from_identity(ident)
	p.bag = BodyParams.Bag.SATCHEL
	p.hem = 1.0
	for crowd in [false, true]:
		var arrays: Array = HumanMesh.build(p, crowd)
		var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var tags: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var bags := {}
		var cuff := 0.0
		var hip_front := -INF
		var through_shirt := -INF
		var hem := HumanRig.look_cloth(p).w * p.height
		var ankle := p.ankle_joint(1.0)
		for i in pos.size():
			var part := tags[4 * i]
			if part == HumanMesh.PART_BAG:
				bags[int(uv[i].x)] = true
			elif part == HumanMesh.PART_TRUNK and absf(pos[i].y - hem) < 0.02:
				hip_front = maxf(hip_front, pos[i].z)
			elif part == HumanMesh.PART_LEG:
				if pos[i].y >= hem:
					through_shirt = maxf(through_shirt, pos[i].z)
				if tags[4 * i + 1] > 0.91 and pos[i].x > 0.0:
					cuff = maxf(cuff, absf(pos[i].x - ankle.x))
		check(bags.has(BodyParams.Bag.SATCHEL) and bags.has(BodyParams.Bag.PACK) == crowd, "near bakes only the selected bag")
		check(cuff > 0.04, "trousers hang away from ankle")
		if not crowd:
			check(hip_front > through_shirt + 0.012, "room for thigh under shirt")
		check(pos.size() < (2600 if crowd else 9000), "outfit vertex budget")
		print("wardrobe crowd=%s vertices=%d cuff=%.1f mm" % [crowd, pos.size(), cuff * 1000.0])


func test_pale_hair_stays_neutral() -> void:
	var d := BodyParams.canonical("elder")
	for index: int in [4, 5, 6, 7]:
		d.hair_color = index
		for k: int in range(-32, 32):
			d.appearance_seed = k
			var p := BodyParams.from_identity(d)
			var c := p.hair_color
			# The near hair shader uses linear blue to preserve blonde detail.
			var scatter := smoothstep(0.11, 0.40, c.srgb_to_linear().b)
			if index == 7:
				check(is_equal_approx(scatter, 1.0), "white receives full scatter")
			elif index == 6:
				check(scatter > 0.0 and scatter < 1.0, "grey retains pigment")
			else:
				check(is_zero_approx(scatter), "pigmented strands retain detail")
			if index >= 6:
				check(maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b)) < 0.105, "grey and white stay near neutral")
			else:
				check(c.r > c.g and c.g > c.b, "blond and copper retain warmth")
			check_eq(absi(CrowdRenderer.pack_look(p, 0.5).z) & 65535, CrowdRenderer.pack565(c), "crowd carries the same hair colour")


func test_crowd_collar_ring() -> void:
	# The crowd shader folds just this ring out for a raised collar.
	for kind: String in CrowdRenderer.KINDS:
		var p := BodyParams.from_identity(BodyParams.canonical(kind))
		var mesh := HumanMesh.new()
		mesh.p = p
		mesh.j = HumanSkeleton.joints(p)
		mesh.crowd = true
		mesh.detail = HumanMesh.DETAIL_CROWD
		mesh._trunk(14)
		var base := p.neck_y / p.height
		var ring := 0
		var below := 0.0
		var above := 1.0
		var jaw := 1.0
		for i: int in mesh._v.size():
			if mesh._c0[i * 4] != HumanMesh.PART_TRUNK:
				continue
			var coord := mesh._c0[i * 4 + 1]
			if coord <= base:
				below = maxf(below, coord)
			else:
				above = minf(above, coord)
				if coord < base + 0.009:
					ring += 1
				else:
					jaw = minf(jaw, coord)
		check_eq(ring, 14, "%s has one complete ring at the collar" % kind)
		check(above - below < 0.033, "%s samples the shoulder below the collar" % kind)
		var lift := 0.005 * mesh.j[HumanSkeleton.L_UPPER_ARM].y
		check(jaw < 1.0 and (jaw - above) * p.height > lift, "%s raised collar clears the jaw" % kind)
