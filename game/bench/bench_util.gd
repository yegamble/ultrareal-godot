class_name BenchUtil
extends RefCounted
## Helpers shared by the screenshot and benchmark tools.


## macOS stops drawing occluded windows (no frame_post_draw), which would stall
## capture tools when the window is behind other apps. Keep it on top.
static func keep_window_drawable() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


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
