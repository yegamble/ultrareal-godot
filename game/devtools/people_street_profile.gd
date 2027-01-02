extends "res://devtools/people_world_preview.gd"
## Replay the same talking pose in shade. Use --fixed-fps 60 --disable-render-loop
## -s res://devtools/people_street_profile.gd -- <directory> suburb:7 Laptop
## Keep the scene, traffic, population and temporal upscaling in the capture.
## Append hold-lid to hold 43° for 48 more draws without resetting history.
## Check street1-11..23, 35..47 and 59..71 independently in a fresh directory.
## Append walker instead for the eyes, closed mouth and tied hair at walking tick 65.

const Cast = preload("res://devtools/people_five_metres.gd")
const POSITION := Vector3(-3.130907, 12.94445, -19.25928)
const HEADING := 0.80598828
const ANGLES := [0.0, 0.75, 1.57, 2.19]
const CROP := Rect2i(640, 360, 320, 224)
const DT := 1.0 / 60.0
const SETTLE := 11
const SAMPLES := 13
const BLOCK_DRAWS := SETTLE + SAMPLES
const HOLD_BLOCKS := 3


func _run(preset: String) -> void:
	var args := OS.get_cmdline_user_args()
	if preset != "Laptop" or args[1] != "suburb:7":
		push_error("The street profile needs suburb:7 Laptop")
		quit(1)
		return
	var settings: Node = root.get_node("Settings")
	settings.apply_preset(settings.PRESET_NAMES.find(preset))
	BenchUtil.set_render_size(Vector2i(1600, 900))
	RenderingServer.render_loop_enabled = false
	RenderingServer.viewport_set_update_mode(root.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_DISABLED)
	await game.world_ready
	var world := game.world
	cam = Camera3D.new()
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.far = 6000.0
	cam.fov = 42.0
	game.add_child(cam)
	cam.make_current()
	game.player.set_physics_process(false)
	game.ui.visible = false
	world.viewer = cam
	var spawn := world.spawn_world
	cam.global_position = world.world_to_local(spawn[0], spawn[1], spawn[2]) + Vector3.UP * 1.7
	game.env_controller.env_control({"set_time_of_day_h": 17.25, "weather": "clear", "time_scale": 1.0})
	for tick: int in 150:
		await process_frame
	var resident := await _outdoor_rig()
	var passed := false
	if resident == null:
		push_error("The outdoor resident was unavailable")
	else:
		paused = true
		RenderingServer.viewport_set_update_mode(root.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ALWAYS)
		passed = await _capture_profile(resident, args[3] if args.size() > 3 else "")
		paused = false
	await game._shutdown()
	quit(0 if passed else 1)


# Approach the resident normally. Only replace their appearance after the
# game has allocated a near rig, so the fixture does not create an extra slot.
func _outdoor_rig() -> Person:
	var id := await _find(func(p: Person) -> bool:
		return (p.params.seed == 3228521558039840543 and p.activity == HumanPose.ACT_WALK
			and not p.indoors and p.visible), 25.0)
	if id == 0:
		return null
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		var p := _people().person(id)
		if p == null:
			return null
		cam.global_position = p.pos + Vector3(0, p.params.eye_y, 5).rotated(Vector3.UP, p.heading)
		if p.tier == 2 and p.rig != null and not p.indoors and p.activity == HumanPose.ACT_WALK:
			print("Playback begins at ", p.pos, " activity ", p.activity)
			return p
		await process_frame
	return null


func _capture_profile(p: Person, mode: String) -> bool:
	var walker := mode == "walker"
	var subject: Dictionary = Cast.RESIDENTS[1 if walker else 4].duplicate()
	if not walker:
		subject.skin = 190
	var bp := BodyParams.from_identity(subject)
	var joints := HumanSkeleton.joints(bp)
	p.rig.assign(p.id, bp, HumanMesh.to_mesh(HumanMesh.build(bp)), HumanSkeleton.make_skin(joints), joints)
	var pose := HumanPose.new(bp)
	pose.outdoors = true
	pose.floor_y = POSITION.y
	if walker:
		pose.activity = HumanPose.ACT_WALK
		var step := Vector3(sin(HEADING), 0, cos(HEADING)) * 1.28 * DT
		pose.snap(POSITION - 65 * step, HEADING)
		for tick: int in 65:
			pose.pos += step
			pose.update(DT)
	else:
		pose.activity = HumanPose.ACT_TALK
		pose.snap(POSITION, HEADING)
		for tick: int in 132:
			pose.talk_phase = float(tick) / 480.0
			pose.look_at_dir = Vector3(0.0, -0.33, 1.25)
			pose.update(DT)
	p.rig.global_transform = pose.root
	p.rig.apply_pose(pose)
	var pivot := POSITION + Vector3.UP * bp.eye_y
	print("Visible rigs ", _people().stat_near, " shared ", _people().crowd.count())
	var passed := true
	for i: int in ANGLES.size():
		cam.global_position = pivot + Vector3(0, 0, 5).rotated(Vector3.UP, HEADING + pose._look_yaw + ANGLES[i])
		cam.look_at(pivot)
		var samples: Array[Image] = []
		var blocks := HOLD_BLOCKS if mode == "hold-lid" and i == 1 else 1
		for j: int in BLOCK_DRAWS * blocks:
			await process_frame
			RenderingServer.force_draw(false, DT)
			if j % BLOCK_DRAWS < SETTLE:
				continue
			var frame := root.get_texture().get_image()
			if frame == null or frame.get_size() != Vector2i(1600, 900):
				return false
			var image := frame.get_region(CROP)
			if image.save_png(out_dir.path_join("street%d-%02d.png" % [i, j])) != OK:
				return false
			samples.append(image)
		if walker:
			if i == 0 and not _check_walker_rest(samples):
				passed = false
			if i == 2:
				return _check_walker_mouth(samples) and passed
			# Test both front eyes and the unobstructed eye at 43 degrees.
			for x: int in ([154, 169] if i == 0 else [152]):
				if not _check_walker_eye(samples, Vector2i(x, 108), 1 if x == 154 else -1):
					passed = false
			continue
		# Check each hold separately before trimming to the first block.
		if i <= 1:
			for x: int in ([159, 175] if i == 0 else [151]):
				for block: int in blocks:
					var start := block * SAMPLES
					if not _check_iris(samples.slice(start, start + SAMPLES), Vector2i(x, 99)):
						passed = false
		if blocks > 1:
			if not _check_lid_hold(samples, Vector2i(792, 457) - CROP.position):
				passed = false
			# Keep the original temple check on its first 13 samples.
			samples.resize(SAMPLES)
		if i == 1 or i == 2:
			var bends := PackedFloat32Array()
			var steps := PackedFloat32Array()
			var tips := PackedFloat32Array()
			var rear := PackedFloat32Array()
			var continuous := 0
			for image: Image in samples:
				var edge := temple_edge(image, i == 2)
				bends.append(edge.x)
				steps.append(edge.y)
				if i == 2:
					tips.append(upper_step(image, 140, 149))
					rear.append(upper_step(image, 140, 160))
				else:
					tips.append(upper_step(image, 163, 171))
				if temple_edge_passes(edge):
					continuous += 1
			bends.sort()
			steps.sort()
			tips.sort()
			print("Upper side step ", tips[SAMPLES / 2])
			if not rear.is_empty():
				rear.sort()
				print("Upper rear step ", rear[SAMPLES / 2])
			print("Temple at ", ANGLES[i], " rad, bend px ", bends[SAMPLES / 2],
					" step fraction ", steps[SAMPLES / 2], " passing ", continuous)
			if continuous <= SAMPLES / 2:
				passed = false
		# Sample both front eyes and the unobstructed eye at 43 degrees.
		if i <= 1 and blocks == 1:
			for x: int in ([800, 816] if i == 0 else [792]):
				if not _check_lid(samples, Vector2i(x, 457) - CROP.position, i == 1):
					passed = false
		elif i == 2:
			# The 90° view faces left. The other camera angles put the
			# temple and cheek at different offsets from the visible eye.
			var folds := PackedFloat32Array()
			var visible := 0
			for frame: Image in samples:
				var band := profile_fold(frame, Vector2i(132, 98))
				folds.append(band.z)
				if profile_fold_passes(band):
					visible += 1
			folds.sort()
			print("Profile fold contrast ", folds[SAMPLES / 2], " passing ", visible, "/", SAMPLES)
			if visible <= SAMPLES / 2:
				passed = false
			var seams := PackedFloat32Array()
			var good := 0
			for image: Image in samples:
				seams.append(absf(temple_seam(image)))
				if seams[-1] <= 0.05 and clipped_side_passes(image):
					good += 1
			print("Frames with continuous clipped hair at both heights ", good, "/", SAMPLES)
			if good <= SAMPLES / 2:
				passed = false
			seams.sort()
			print("Profile temple seam ", seams[SAMPLES / 2])
			if seams[SAMPLES / 2] > 0.05:
				passed = false
	return passed


# In this frontal crop the ends sit four pixels to either side of
# the centre. A strong centre alone can be a pursed dot or a flat bar.
static func walker_rest_passes(dip: Vector3) -> bool:
	return dip.y >= 20.0 and dip.y <= 47.0 and minf(dip.x, dip.z) >= 0.50 * dip.y and maxf(dip.x, dip.z) <= 0.85 * dip.y


static func _check_walker_rest(samples: Array[Image]) -> bool:
	var shaped := 0
	for frame: Image in samples:
		if walker_rest_passes(Cast.lip_crease(frame, Vector2i(161, 125))):
			shaped += 1
	print("Walker resting mouth passing ", shaped, "/", samples.size())
	return samples.size() == SAMPLES and shaped > SAMPLES / 2


# A dark centre can pass the lid check while looking like a dot.
# Require a visible iris, a gentle edge and both upper lid shadows together.
static func _check_walker_eye(samples: Array[Image], eye: Vector2i, toward_nose: int) -> bool:
	if samples.size() != SAMPLES:
		return false
	var lit := 0
	var shaped := 0
	for image: Image in samples:
		if not walker_eye_passes(image, eye, toward_nose):
			continue
		lit += 1
		var contrast := Cast.iris_patch(image, eye).x
		if contrast >= 0.08 and contrast <= 0.22 and iris_edge_step(image, eye) <= 0.25:
			shaped += 1
	print("Walker brow and pupil at ", eye.x, " passing ", lit, "/", samples.size())
	print("Walker iris and lids at ", eye.x, " passing ", shaped, "/", samples.size())
	return shaped > SAMPLES / 2


# Compare the upper lid on either side of the pupil with the cheek in
# the same three columns. A dark band across the whole eye should fail.
static func walker_eye_passes(image: Image, eye: Vector2i, toward_nose: int) -> bool:
	var inner := eye.x + 3 * toward_nose
	var outer := eye.x - 3 * toward_nose
	var inside := _walker_contrast(image, inner, eye.y, false)
	var outside := _walker_contrast(image, outer, eye.y, false)
	var pupil := _walker_contrast(image, eye.x, eye.y, true)
	return (inside >= 0.20 and inside <= 0.35 and outside >= 0.03 and outside <= 0.15
			and pupil >= 0.40 and pupil <= 0.65)


static func _walker_contrast(image: Image, x: int, y: int, pupil: bool) -> float:
	var cheek := _patch_light(image, x - 1, y + 4, 3, 2) / 6.0
	if cheek <= 0.0:
		return 0.0
	if pupil:
		return 1.0 - _patch_light(image, x - 1, y - 1, 3, 3) / (9.0 * cheek)
	return 1.0 - _patch_light(image, x - 1, y - 3, 3, 2) / (6.0 * cheek)


# The walker's lips sit next to the silhouette. A dark background can
# mimic a crease, so also check one column farther into the cheek.
static func _check_walker_mouth(samples: Array[Image]) -> bool:
	var visible := 0
	var lip := Vector2i(140, 124)
	for frame: Image in samples:
		var edge := Cast.profile_crease(frame, lip).x
		var inner := Cast.profile_crease(frame, lip + Vector2i.RIGHT).y
		if Cast.profile_mouth_passes(edge, inner):
			visible += 1
	print("Visible closed mouth in profile ", visible, "/", samples.size())
	return visible > samples.size() / 2


# Seven rows just above the ear in the 43° and profile crops. The two
# samples at each end give local skin and clipped hair brightness.
# Sum fractional coverage across the row so a single lock crossing
# half brightness cannot move the measured edge by several pixels.
static func temple_edge(image: Image, profile: bool) -> Vector3:
	var left := 138 if profile else 163
	var right := 150 if profile else 173
	var skin_sum := 0.0
	var drop_sum := 0.0
	var steps := PackedFloat32Array()
	var widths := PackedFloat32Array()
	var bend := 0.0
	for y: int in range(82, 89):
		var skin := 0.5 * (image.get_pixel(left, y).get_luminance() + image.get_pixel(left + 1, y).get_luminance())
		var hair := 0.5 * (image.get_pixel(right - 2, y).get_luminance() + image.get_pixel(right - 1, y).get_luminance())
		var drop := skin - hair
		if drop <= 0.0:
			return Vector3(INF, INF, 0.0)
		skin_sum += skin
		drop_sum += drop
		var width := 0.0
		var peak := 0.0
		var last := 1.0
		for x: int in range(left, right):
			var fraction := clampf((skin - image.get_pixel(x, y).get_luminance()) / drop, 0.0, 1.0)
			width += fraction
			peak = maxf(peak, fraction - last)
			last = fraction
		steps.append(peak)
		widths.append(width)
		if widths.size() >= 3:
			bend = maxf(bend, absf(widths[-2] - 0.5 * (widths[-1] + widths[-3])))
	steps.sort()
	return Vector3(bend, steps[steps.size() / 2], drop_sum / skin_sum)


static func temple_edge_passes(edge: Vector3) -> bool:
	# Reject a full-pixel hook, a hard cut or a disappearing side.
	return edge.x <= 1.0 and edge.y <= 0.75 and edge.z >= 0.15


# Above the ear the cropped side can meet skin in a horizontal line
# even when its leading edge is soft. Measure the largest increase in
# contrast over one row. Try five adjacent strips so the edge cannot
# escape by shifting one pixel. Follow the skin brightness on each row.
static func upper_step(image: Image, temple_x: int, hair_x: int) -> float:
	var peak := 0.0
	for x: int in range(hair_x - 2, hair_x + 3):
		var last := 0.0
		for y: int in range(78, 86):
			var skin := _patch_light(image, temple_x - 1, y, 3, 1)
			var hair := _patch_light(image, x - 1, y, 3, 1)
			if skin <= 0.0:
				return INF
			var contrast := 1.0 - hair / skin
			if y > 78:
				peak = maxf(peak, contrast - last)
			last = contrast
	return peak


# Compare equal patches in the 90° crop. The bare temple, upper
# tufts and side behind the ear share the same shade. Check both
# heights so a dark nape cannot hide a missing upper band.
static func clipped_side_passes(image: Image) -> bool:
	var temple := _patch_light(image, 137, 82)
	if temple <= 0.0:
		return false
	for y: int in [83, 93]:
		var contrast := 1.0 - _patch_light(image, 161, y) / temple
		if contrast < 0.20 or contrast > 0.60:
			return false
	return true


static func _patch_light(image: Image, x: int, y: int, width: int = 5, height: int = 4) -> float:
	var total := 0.0
	for row: int in range(y, y + height):
		for col: int in range(x, x + width):
			total += image.get_pixel(col, row).get_luminance()
	return total


# In the fixed 90° crop, compare the three columns above the ear to the
# short hair on either side. Skip the highlight on the upper ear rim.
static func temple_seam(image: Image) -> float:
	var band := 0.0
	var sides := 0.0
	for y: int in range(86, 89):
		for x: int in range(149, 167):
			if x >= 157 and x < 162:
				continue
			var c := image.get_pixel(x, y)
			var value := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			if x >= 154 and x < 157:
				band += value
			else:
				sides += value
	return (band / 9.0) / (sides / 30.0) - 1.0 if sides > 0.0 else INF


# The late dip from crop row 101 to 102 can disappear in a pooled median.
# Keep both strips and the same iris and falloff limits in every block.
static func _check_lid_hold(samples: Array[Image], at: Vector2i) -> bool:
	if samples.size() != HOLD_BLOCKS * SAMPLES:
		return false
	var passed := true
	for block: int in HOLD_BLOCKS:
		var start := block * SAMPLES
		print("43° lid draws ", block * BLOCK_DRAWS + SETTLE, "–", (block + 1) * BLOCK_DRAWS - 1)
		if not _check_lid(samples.slice(start, start + SAMPLES), at, true):
			passed = false
	return passed


# A single subpixel phase can hide a bright rim. Measure a sequence after
# the history has settled and require the eye itself to remain distinct.
static func _check_lid(samples: Array[Image], at: Vector2i, include_outer: bool = false) -> bool:
	if samples.size() != SAMPLES:
		return false
	var drops := PackedFloat32Array()
	var contrast := PackedFloat32Array()
	var warmth := PackedFloat32Array()
	var good := 0
	for frame: Image in samples:
		var pair := Cast.lower_lid_falloff(frame, at)
		# At 43 degrees a line can survive just outside the iris. Check
		# both strips on the same draw, keeping contrast at the iris.
		if include_outer:
			pair.x = maxf(pair.x, Cast.lower_lid_falloff(frame, at + Vector2i.RIGHT).x)
		drops.append(pair.x)
		contrast.append(pair.y)
		var lash := Vector2i(maxi(0, at.x - 2), at.y + 2)
		var tint := eye_warmth(frame, lash)
		warmth.append(tint)
		# In this shaded replay the old red lash exceeded the cheek
		# by roughly 0.13 to 0.16 even when the lid was continuous.
		if pair.x <= 0.05 and pair.y >= 0.35 and tint <= 0.13:
			good += 1
	drops.sort()
	contrast.sort()
	warmth.sort()
	var mid := samples.size() / 2
	print("Eye minus cheek warmth ", warmth[mid])
	print("Eye ", at, " median drop ", drops[mid], " median contrast ", contrast[mid], " passing ", good)
	return good > mid


# At five metres the lash, iris and adjacent skin share pixels. Compare
# the 3×2 patch with the same area on the cheek. Summing before division
# reduces the influence of dark individual samples.
static func eye_warmth(frame: Image, corner: Vector2i) -> float:
	var delta := 0.0
	for offset: int in [0, 5]:
		var rgb := Color(0, 0, 0)
		for y: int in 2:
			for x: int in 3:
				rgb += frame.get_pixelv(corner + Vector2i(x, y + offset))
		var total := rgb.r + rgb.g + rgb.b
		if total <= 0.0:
			return INF
		var red := (rgb.r - rgb.g) / total
		delta += red if offset == 0 else -red
	return delta


# A boxy iris can pass the vertical checks. Average three rows through
# the iris and compare adjacent columns relative to the cheek below.
static func iris_edge_step(image: Image, centre: Vector2i) -> float:
	var cheek := _patch_light(image, centre.x - 3, centre.y + 4, 7, 2) / 14.0
	if cheek <= 0.0:
		return INF
	var peak := 0.0
	var previous := _patch_light(image, centre.x - 3, centre.y - 1, 1, 3)
	for x: int in range(centre.x - 2, centre.x + 4):
		var value := _patch_light(image, x, centre.y - 1, 1, 3)
		peak = maxf(peak, absf(value - previous))
		previous = value
	return peak / (3.0 * cheek)


static func _check_iris(samples: Array[Image], centre: Vector2i) -> bool:
	if samples.size() != SAMPLES:
		return false
	var steps := PackedFloat32Array()
	for frame: Image in samples:
		steps.append(iris_edge_step(frame, centre))
	steps.sort()
	var median := steps[SAMPLES / 2]
	print("Iris at ", centre, " median step ", median)
	# In this replay the square edge reached 27–29% of cheek brightness.
	# Keep the vertical contrast and colour checks independent.
	return median <= 0.25


# Start on the visible eye, stepping towards the ear. Sampling in the
# other direction can include the background at the bridge of the nose.
# Compare each strip to the same columns on the cheek five rows lower.
static func profile_fold(image: Image, eye: Vector2i, toward_ear: int = 1) -> Vector3:
	var start := eye.x + mini(0, toward_ear)
	var skin := _patch_light(image, start, eye.y + 4, 2, 3)
	if skin <= 0.0:
		return Vector3.ZERO
	var iris := 1.0 - _patch_light(image, start, eye.y - 1, 2, 3) / skin
	var corner := 0.0
	var fold := PackedFloat32Array()
	for step: int in range(2, 6):
		var x := eye.x + step * toward_ear
		skin = _patch_light(image, x, eye.y + 4, 1, 3)
		if skin <= 0.0:
			return Vector3.ZERO
		var shade := 1.0 - _patch_light(image, x, eye.y - 1, 1, 3) / skin
		if step == 2:
			corner = shade
		else:
			fold.append(shade)
	# An isolated dark column beyond the corner cannot carry the fold.
	fold.sort()
	return Vector3(iris, corner, fold[1])


static func profile_fold_passes(band: Vector3) -> bool:
	# Keep the iris distinct. The old fold at 90 degrees carried less
	# than four percent of cheek brightness across three street replays.
	return (band.x >= 0.18 and band.x <= 0.65 and band.y >= 0.05
		and band.z >= 0.05 and band.z <= band.x - 0.05)
