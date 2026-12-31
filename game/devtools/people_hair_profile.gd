extends "res://devtools/people_preview.gd"
## Check shaded eyes and dark receding hair at five metres in morning sun and in shade.
## Run with --fixed-fps 60 --disable-render-loop and pass <directory> Laptop
## for the sunlit profile or <directory> Medium for the 37-frame walk.
## Pass <directory> Laptop eyes to check eye contrast with an oblique view.

const Cast = preload("res://devtools/people_five_metres.gd")
const DT := 1.0 / 60.0
const LOOK_HEIGHTS := [0.23, -0.33, 0.42, -0.38, 0.0]


func _run(preset: String) -> void:
	if preset not in ["Laptop", "Medium"]:
		push_error("Expected Laptop or Medium")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var oblique := args.size() > 2 and args[2] == "eyes"
	var shade := preset == "Medium"
	if oblique and shade:
		push_error("The oblique eye check needs Laptop")
		quit(1)
		return
	var settings: Node = root.get_node("Settings")
	settings.apply_preset(settings.PRESET_NAMES.find(preset))
	BenchUtil.set_render_size(Vector2i(1600, 900))
	RenderingServer.render_loop_enabled = false
	cam = Camera3D.new()
	root.add_child(cam)
	cam.fov = 42.0
	cam.position = Vector3.UP * 1.55
	cam.far = maxf(settings.get_f("view_distance"), 500.0)
	cam.make_current()
	var env := EnvSystem.new()
	root.add_child(env)
	var day := EnvState.new()
	day.time_of_day_h = 9.0
	day.sun_dir = Astro.sun_direction(day.time_of_day_h, day.day_of_year, env.latitude_deg)
	day.cloud_cover = 0.0
	env.snap_state(day)
	env.set_process(false)
	env.sun.visible = not shade
	# Scene luminance drives the game's automatic exposure. Keep the
	# pavement and the three control walkers in both captures.
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(140, 140)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.42, 0.4)
	mat.roughness = 0.9
	ground.material_override = mat
	root.add_child(ground)

	# Pin the eye-height anchors to their original off-axis projections.
	# Keep the stride and head bob while tracking each walker's root.
	var eyes := PackedVector2Array()
	var anchors: Array[Transform3D] = []
	var angle := -0.66 if oblique else (-1.62 if shade else 1.38)
	var focal := 450.0 / tan(deg_to_rad(cam.fov * 0.5))
	var cast: Array[Dictionary] = [Cast.AGE_CAST[1], Cast.RESIDENTS[4], Cast.RESIDENTS[2], Cast.AGE_CAST[3], Cast.AGE_CAST[0]]
	for i: int in cast.size():
		var person: Dictionary = cast[i].duplicate()
		if i != 4:
			person.flags = int(person.flags) | BodyParams.FLAG_BEARD
		if i == 1:
			person.skin = 36 if oblique else 190
		if oblique and i == 3:
			person.skin = 112
			person.age_years = 70
		_person(person, Vector3.ZERO, 0.0)
		var p := rigs[i].params
		var bearing := atan((i - 2) * 270.0 / focal)
		var dy := p.eye_y - cam.position.y
		var at := Vector3(sin(bearing), 0, -cos(bearing)) * sqrt(25.0 - dy * dy)
		eyes.append(cam.unproject_position(at + Vector3.UP * p.eye_y).round())
		var pose := HumanPose.new(p)
		pose.activity = HumanPose.ACT_WALK if shade else HumanPose.ACT_TALK
		pose.outdoors = true
		pose.snap(Vector3.ZERO, 0.0)
		poses[i] = pose
		var heading := angle - bearing
		anchors.append(Transform3D(Basis(Vector3.UP, heading), at))

	var peaks: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
	var steps := PackedFloat32Array()
	var drops := PackedFloat32Array()
	var shading := PackedFloat32Array()
	for tick: int in (169 if shade else 133):
		for i: int in poses.size():
			var pose := poses[i]
			pose.talk_phase = tick / 480.0
			pose.look_at_dir = Vector3(0, LOOK_HEIGHTS[i], 1.25)
			if shade:
				pose.pos.z = (tick + 1) * 1.28 * DT
				pose.look_at_dir = Vector3(0.36 * sin((tick - 132) * 0.081), 0.018, 1.25)
			pose.update(DT)
		if tick < 132:
			continue
		for i: int in rigs.size():
			var rig := rigs[i]
			var pose := poses[i]
			var anchor := anchors[i]
			anchor.origin -= anchor.basis * pose.pos
			rig.transform = anchor * pose.root
			rig.apply_pose(pose)
		for draw: int in (12 if tick == 132 else 1):
			await process_frame
			RenderingServer.force_draw(false, DT)
		var image := root.get_texture().get_image()
		if image.get_size() != Vector2i(1600, 900):
			push_error("Expected 1600×900")
			quit(1)
			return
		if oblique:
			BenchUtil.save_image(image, out_dir.path_join("eyes.png"))
			var left := eye_ratio(image, Vector2i(eyes[1]) + Vector2i(-16, 10))
			var right := eye_ratio(image, Vector2i(eyes[1]) + Vector2i(-2, 10))
			var older := eye_ratio(image, Vector2i(eyes[3]) + Vector2i(-33, 12))
			var ratios := Vector3(left, right, older)
			print("Eye to cheek ratios ", ratios)
			quit(0 if eye_contrast_passes(ratios) else 1)
			return
		if tick in [132, 156, 168]:
			BenchUtil.save_image(image, out_dir.path_join("profile-%02d.png" % (tick - 132)))
		if not shade:
			var band := profile_levels(image, Vector2i(eyes[1]))
			print("Near-black pixels, median hair, ear, ear separation ", band)
			var low := profile_corner(image, Vector2i(eyes[1]) + Vector2i(32, 10))
			var high := profile_corner(image, Vector2i(eyes[2]) + Vector2i(16, -5))
			print("Eye corner contrast, downward and upward ", Vector2(low, high))
			var edge := profile_beard(image, Vector2i(eyes[1]))
			print("Beard step and contrast ", edge)
			var ok_profile := profile_passes(band) and corner_passes(low) and corner_passes(high)
			var nape := profile_nape(image, Vector2i(eyes[1]))
			print("Nape midpoint rise and contrast ", nape)
			quit(0 if ok_profile and beard_passes(edge) and nape_passes(nape) else 1)
			return
		for i: int in 2:
			peaks[i].append(hair_ridge(image, Vector2i(eyes[1 + 2 * i])))
		var temple := temple_fade(image, Vector2i(eyes[1]))
		steps.append(temple.x)
		drops.append(temple.y)
		shading.append(shaded_hair_contrast(image, Vector2i(eyes[1])))
	var ok := true
	for series: PackedFloat32Array in peaks:
		series.sort()
		print("Nape ridge median %.2f, max %.2f" % [series[18], series[36]])
		ok = ok and series[18] <= 1.5 and series[36] <= 4.0
	var fade := Vector2(_median(steps), _median(drops))
	print("Temple median step %.2f, total drop %.2f" % [fade.x, fade.y])
	var contrast := _median(shading)
	print("Shaded hair contrast %.2f%%" % (100.0 * contrast))
	quit(0 if ok and temple_passes(fade) and shaded_hair_passes(contrast) else 1)


static func _y(pixel: Color) -> float:
	return 0.2126 * pixel.r8 + 0.7152 * pixel.g8 + 0.0722 * pixel.b8


static func _median(values: PackedFloat32Array) -> float:
	values.sort()
	return 0.5 * (values[(values.size() - 1) / 2] + values[values.size() / 2])


static func _patch(image: Image, start: Vector2i, size: Vector2i) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for y: int in size.y:
		for x: int in size.x:
			values.append(_y(image.get_pixel(start.x + x, start.y + y)))
	return values


# In this profile the cheek lies to the right of the beard. Mirror
# only the sample so the shared measure starts on the lit skin.
static func profile_beard(image: Image, eye: Vector2i) -> Vector2:
	var patch := image.get_region(Rect2i(eye + Vector2i(15, 15), Vector2i(10, 6)))
	patch.flip_x()
	return Cast.beard_edge(patch, Rect2i(Vector2i.ZERO, patch.get_size()))


static func beard_passes(edge: Vector2) -> bool:
	# Original sunlit profile lost 45% of the local contrast in one pixel.
	return edge.y >= 26.0 and edge.x <= 0.36 * edge.y


static func profile_levels(image: Image, eye: Vector2i) -> Vector4:
	var hair := _patch(image, eye + Vector2i(-3, 2), Vector2i(9, 10))
	var ear := _patch(image, eye + Vector2i(13, 2), Vector2i(6, 10))
	var edge := _patch(image, eye + Vector2i(8, 3), Vector2i(3, 8))
	var dark := 0
	for level: float in hair:
		if level < 8.0:
			dark += 1
	var rim := _median(ear)
	return Vector4(dark, _median(hair), rim, rim - _median(edge))


static func profile_passes(band: Vector4) -> bool:
	# Reject both blocked shadows and a missing haircut. A bare head
	# measures ~22 in the hair patch and ~10 across the ear boundary.
	return (band.x <= 22 and band.y >= 8.0 and band.y <= 16.0
		and band.z >= 48.0 and band.z <= 62.0 and band.w >= 16.0)


# The sunlit profile used to stay nearly black until just behind the ear.
# Compare the middle two columns with the ends of a 16 × 9 strip.
static func profile_nape(image: Image, eye: Vector2i) -> Vector2:
	var start := eye + Vector2i(-5, 1)
	var levels := Vector3.ZERO
	for y: int in 9:
		for x: int in 2:
			var at := start + Vector2i(x, y)
			levels.x += _y(image.get_pixelv(at))
			levels.y += _y(image.get_pixelv(at + Vector2i(7, 0)))
			levels.z += _y(image.get_pixelv(at + Vector2i(14, 0)))
	var span := levels.z - levels.x
	var rise := (levels.y - levels.x) / span if span > 0.0 else 0.0
	return Vector2(rise, span / 18.0)


static func nape_passes(band: Vector2) -> bool:
	# Keep visible shading on both sides of the midpoint. The old
	# wedge rose by only 11% at halfway despite 29 levels of contrast.
	return band.y >= 20.0 and band.x >= 0.20 and band.x <= 0.80


static func _crown(image: Image, eye: Vector2i) -> int:
	var top := eye.y - 42
	while top < eye.y and _y(image.get_pixel(eye.x - 2, top)) >= 70.0:
		top += 1
	return -1 if top == eye.y or top == eye.y - 42 else top


# On the second walker, follow the short cut above the ear as the
# head bobs. A painted edge loses most of the light in one row.
# Measure the full change too, so erasing the hair cannot pass.
static func temple_fade(image: Image, eye: Vector2i) -> Vector2:
	var top := _crown(image, eye)
	if top < 0:
		return Vector2(INF, 0.0)
	var steps := PackedFloat32Array()
	var drops := PackedFloat32Array()
	for x: int in range(eye.x + 8, eye.x + 15):
		var first := _y(image.get_pixel(x, top + 8))
		var last := first
		var peak := 0.0
		for y: int in range(top + 9, top + 23):
			var level := _y(image.get_pixel(x, y))
			peak = maxf(peak, last - level)
			last = level
		steps.append(peak)
		drops.append(first - last)
	return Vector2(_median(steps), _median(drops))


static func temple_passes(band: Vector2) -> bool:
	# The old line dropped 3.79 levels in one row on this shaded walk.
	# Keep a visible darkening from the exposed scalp to the short hair.
	return band.x <= 2.7 and band.y >= 1.0


# Compare exposed scalp and clipped hair behind the second walker's ear.
# Follow the head bob to sample the upper fibres above the darker nape.
# The broad shadow lower down remains visible even if these fibres vanish.
static func shaded_hair_contrast(image: Image, eye: Vector2i) -> float:
	var top := _crown(image, eye)
	if top < 0:
		return 0.0
	var scalp := 0.0
	var hair := 0.0
	for y: int in range(top + 12, top + 16):
		for x: int in range(eye.x + 7, eye.x + 14):
			scalp += _y(image.get_pixel(x, y))
			hair += _y(image.get_pixel(x, y + 8))
	return 1.0 - hair / scalp if scalp > 0.0 else 0.0


static func shaded_hair_passes(contrast: float) -> bool:
	return contrast >= 0.15 and contrast <= 0.35


# Follow the visible edge through the head bob. A line runs parallel
# to the silhouette for several rows, unlike individual short fibres.
static func hair_ridge(image: Image, eye: Vector2i) -> float:
	var x := eye.x - 2
	var top := _crown(image, eye)
	if top < 0:
		return INF
	var edges := PackedInt32Array()
	for y: int in range(top + 18, top + 28):
		var edge := x - 10
		while edge < x + 45 and _y(image.get_pixel(edge, y)) <= 65.0:
			edge += 1
		if edge <= x - 9 or edge == x + 45:
			return INF
		edges.append(edge)
	var peak := 0.0
	for depth: int in range(3, 10):
		var line := PackedFloat32Array()
		for row: int in 10:
			var y := top + 18 + row
			var col := edges[row] - depth
			var sides := _y(image.get_pixel(col - 1, y)) + _y(image.get_pixel(col + 1, y))
			line.append(_y(image.get_pixel(col, y)) - 0.5 * sides)
		peak = maxf(peak, _median(line))
	return peak


# Bounds for this fixture. Lift the two blocked pupils without washing
# them into the cheek. The older walker's one visible eye is a control.
static func eye_contrast_passes(ratios: Vector3) -> bool:
	return (ratios.x >= 0.22 and ratios.x <= 0.44
		and ratios.y >= 0.15 and ratios.y <= 0.40
		and ratios.z >= 0.14 and ratios.z <= 0.36)


# The corner sits next to the sky. Keep the sample inside the face
# so the search cannot pick up a dark background.
static func profile_corner(image: Image, start: Vector2i) -> float:
	var cheek := _mean_eye_patch(image, start + Vector2i(0, 4))
	return 1.0 - _mean_eye_patch(image, start) / cheek if cheek > 0.0 else -INF


static func corner_passes(contrast: float) -> bool:
	# On this Laptop profile the unshadowed corners measured 0.16
	# and 0.12. Reject a fully black mark and a single black pixel.
	return contrast >= 0.18 and contrast <= 0.50


# Mean luma in the darkest 3 × 2 patch within two pixels of the
# expected pupil, relative to the same area on the upper cheek.
static func eye_ratio(image: Image, centre: Vector2i) -> float:
	var eye := INF
	var best := centre
	for dx: int in range(-2, 3):
		for dy: int in range(-2, 3):
			var at := centre + Vector2i(dx - 1, dy)
			var level := _mean_eye_patch(image, at)
			if level < eye:
				eye = level
				best = at
	var cheek := _mean_eye_patch(image, best + Vector2i(0, 4))
	return eye / cheek if cheek > 0.0 else INF


static func _mean_eye_patch(image: Image, at: Vector2i) -> float:
	var value := 0.0
	for y: int in 2:
		for x: int in 3:
			value += _y(image.get_pixelv(at + Vector2i(x, y)))
	return value / 6.0
