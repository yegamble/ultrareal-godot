class_name BenchUtil
extends RefCounted
## Helpers shared by the screenshot and benchmark tools.


## Default render resolution of benchmarks and captures (the benchmark contract).
const RENDER_SIZE: Vector2i = Vector2i(1600, 900)
## Default window size: a quarter of the render area, so the run stays out of
## the developer's way. The scene still renders at the render size (content
## scale "viewport" mode), so frame cost and captures are unchanged; pass the
## user arg `window=full` (or `window=WxH`) to show the window at full size.
const WINDOW_SCALE: float = 0.5
const CORNER_MARGIN: int = 8


## Prepares the window of an unattended (bench, capture, test) run. It never
## raises the window, never takes focus and never touches the mouse: the window
## is made unfocusable and parked in the bottom-right corner of its screen at a
## small size. macOS does not draw a window that is fully covered or
## minimized; tools that wait for a frame time out and benchmarks count the
## undrawn frames and mark the run contended. Report that, never fight for the
## screen (see AGENTS.md).
static func keep_window_drawable(render_size: Vector2i = RENDER_SIZE) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	set_render_size(render_size)


## Renders the scene at [param render_size] whatever the window size, and sizes
## and places the window per the `window=` user arg (default: half of the
## render size in each direction, bottom-right corner).
static func set_render_size(render_size: Vector2i) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_size = render_size
	var ws: Vector2i = window_size_for(render_size, OS.get_cmdline_user_args())
	DisplayServer.window_set_size(ws)
	var screen: Rect2i = DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	DisplayServer.window_set_position(screen.end - ws - Vector2i(CORNER_MARGIN, CORNER_MARGIN))


## Window size from the `window=` user arg: `full` = the render size, `WxH`
## explicit, otherwise [constant WINDOW_SCALE] of the render size.
static func window_size_for(render_size: Vector2i, user_args: PackedStringArray) -> Vector2i:
	for a: String in user_args:
		if not a.begins_with("window="):
			continue
		var v: String = a.substr(7)
		if v == "full":
			return render_size
		var parts: PackedStringArray = v.split("x")
		if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
			return Vector2i(maxi(64, int(parts[0])), maxi(64, int(parts[1])))
	return Vector2i(roundi(render_size.x * WINDOW_SCALE), roundi(render_size.y * WINDOW_SCALE))


## Render resolution of the root viewport (the content scale size when the
## window is scaled), for reports.
static func render_resolution(root: Window) -> Vector2i:
	if root.content_scale_mode == Window.CONTENT_SCALE_MODE_VIEWPORT and root.content_scale_size != Vector2i.ZERO:
		return root.content_scale_size
	return root.size


## At a fixed viewpoint, a late chunk can replace already hidden or swapped
## vegetation. Require a continuous idle interval after the last such change.
class ABView:
	const IDLE_FRAMES: int = 30
	var _idle: int = 0
	var _applied: int = -1

	# An empty Godot build queue can also mean the core is still generating
	# the next batch. Check its streaming snapshot and the decoder backlog.
	static func stream_idle(stats: Dictionary, inbox: int) -> bool:
		var tracked: int = int(stats.get("chunks_tracked", 0))
		return tracked > 0 and int(stats.get("chunks_loaded", 0)) == tracked \
			and int(stats.get("queue_depth", -1)) == 0 and int(stats.get("jobs_running", -1)) == 0 \
			and int(stats.get("outbox_bulk", -1)) == 0 and inbox == 0


	func observe(applied: int, ready: bool) -> bool:
		_idle = _idle + 1 if ready and applied == _applied else 0
		_applied = applied
		return _idle >= IDLE_FRAMES


## The core reissues PROPS for moving bodies even at a stationary camera.
## PropSystem keeps these bodies by ID. Only allow a complete, unchanged
## membership list for that chunk, with no other sections on the frame.
class ABChanges:
	var scene_changes: int = 0
	var prop_updates: int = 0
	var warmup_undrawn: int = 0

	func on_drop(_cx: int, _cz: int) -> void:
		scene_changes += 1


	func on_chunk(ch: SimChunkData, owners: Dictionary) -> void:
		if _same_props(ch, owners):
			prop_updates += 1
		else:
			scene_changes += 1


	static func _same_props(ch: SimChunkData, owners: Dictionary) -> bool:
		if not ch.has_props or ch.prop_ids.is_empty() or ch.has_terrain or ch.has_meshes or ch.has_buildings \
				or ch.has_vegetation or ch.has_points or ch.has_debris or ch.has_moving or ch.has_water or not ch.unknown_tags.is_empty():
			return false
		var key: Vector2i = ch.key()
		var expected: Dictionary = {}
		for id: int in owners:
			if owners[id] == key:
				expected[id] = true
		for id: int in ch.prop_ids:
			if not expected.erase(id):
				return false
		return expected.is_empty()


## Prime every configuration once in its original order (round -1), then
## rotate the first slot so each configuration goes first once per cycle.
## Keep the stored segments in view/round order for paired comparisons.
static func ab_order(count: int, rep: int) -> PackedInt32Array:
	var order := PackedInt32Array()
	for slot: int in count:
		order.append((slot + maxi(rep, 0)) % count)
	return order


## Each A/B comparison needs a measured segment for every configuration,
## viewpoint and round. A covered window can spoil just one side of a pair.
static func ab_status(segments: Dictionary, expected_per_config: int, load_start: float, load_end: float, load_limit: float, warmup_undrawn: int = 0) -> Dictionary:
	var complete: bool = expected_per_config > 0 and not segments.is_empty()
	var undrawn: int = warmup_undrawn
	var frames: int = 0
	var peak: float = maxf(load_start, load_end)
	for group: Array in segments.values():
		complete = complete and group.size() == expected_per_config
		for segment: Dictionary in group:
			peak = maxf(peak, float(segment.get("load_1m_round", -1.0)))
			undrawn += int(segment["iterations_undrawn"])
			frames += int(segment["frames"])
			complete = complete and int(segment["frames"]) > 0 and float(segment["median_ms"]) > 0.0
	return {
		"ok": complete, "contended": undrawn > 0 or peak > load_limit, "load_1m_peak": peak,
		"contended_threshold": load_limit, "load_1m_start": load_start, "load_1m_end": load_end,
		"window_occluded": undrawn > 0, "iterations_undrawn": undrawn, "warmup_undrawn": warmup_undrawn, "frames_drawn": frames,
	}


## Captures the root viewport after the next drawn frame. Returns null on timeout.
static func capture(tree: SceneTree, timeout_s: float = 10.0) -> Image:
	var drawn: Array[bool] = [false]
	var cb := func() -> void: drawn[0] = true
	RenderingServer.frame_post_draw.connect(cb, CONNECT_ONE_SHOT)
	var t0: int = Time.get_ticks_msec()
	while not drawn[0]:
		await tree.process_frame
		if Time.get_ticks_msec() - t0 > int(timeout_s * 1000.0):
			push_warning("capture: no frame drawn (window occluded?)")
			if RenderingServer.frame_post_draw.is_connected(cb):
				RenderingServer.frame_post_draw.disconnect(cb)
			return null
	return tree.root.get_texture().get_image()


static func save_image(img: Image, path: String, max_width: int = 0) -> void:
	if img == null:
		return
	if max_width > 0 and img.get_width() > max_width:
		img.resize(max_width, int(float(img.get_height()) * max_width / img.get_width()), Image.INTERPOLATE_LANCZOS)
	if path.ends_with(".jpg"):
		img.save_jpg(path, 0.85)
	else:
		img.save_png(path)


## Benchmarks and capture tools never write into the player's saves: unless
## $ULTRAREAL_SAVE_ROOT is already set (e.g. by tools/run_milestone.sh), it
## is pointed at a fresh directory under the OS temp dir for this process.
## Returns the directory that [method cleanup_saves] removes ("" if the
## caller set the variable itself and owns it).
static func isolate_saves() -> String:
	if OS.get_environment(WorldSaves.ENV_SAVE_ROOT) != "":
		return ""
	var d: String = OS.get_temp_dir().path_join("ultrareal-bench-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(d)
	OS.set_environment(WorldSaves.ENV_SAVE_ROOT, d)
	return d


static func cleanup_saves(dir: String) -> void:
	if dir != "":
		_remove_tree(dir)


static func _remove_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.include_hidden = true
	for sub: String in d.get_directories():
		_remove_tree(path.path_join(sub))
	for f: String in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
