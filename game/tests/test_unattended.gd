extends TestCase
## Unattended runs (tests, benchmarks, capture tools) must never capture, hide
## or move the user's mouse, take focus or raise their window (AGENTS.md).

## Calls that take the user's mouse, focus or screen. Only ui/unattended.gd may
## request real capture; bench, devtools and test code may use none of them.
const FORBIDDEN_GD: PackedStringArray = [
	"MOUSE_MODE_CAPTURED", "MOUSE_MODE_CONFINED", "MOUSE_MODE_HIDDEN", "Input.mouse_mode =",
	"warp_mouse", "window_move_to_foreground", "move_to_foreground", "request_attention",
	"WINDOW_FLAG_ALWAYS_ON_TOP", "always_on_top", "WINDOW_MODE_FULLSCREEN", "WINDOW_MODE_EXCLUSIVE_FULLSCREEN",
	"get_window().grab_focus", "root.grab_focus",
]
## Shell-side equivalents: raising windows via AppleScript, faking user activity.
const FORBIDDEN_SH: PackedStringArray = ["osascript", "caffeinate -u", "cliclick", "frontmost", "--always-on-top", "--fullscreen"]
const AUTOMATION_DIRS: PackedStringArray = ["res://bench", "res://devtools", "res://tests"]


func test_detection_rule() -> void:
	var none := PackedStringArray()
	check(Unattended.detect("", PackedStringArray(["--path", "game", "-s", "res://bench/scenario_run.gd"]), none, "macos"), "-s script main loop is unattended")
	check(Unattended.detect("", PackedStringArray(["--script", "res://tests/run_tests.gd"]), none, "macos"), "--script is unattended")
	check(Unattended.detect("", none, PackedStringArray(["--unattended"]), "macos"), "--unattended user arg")
	check(Unattended.detect("1", none, none, "macos"), "env var forces on")
	check(Unattended.detect("", none, none, "headless"), "headless is unattended")
	check(not Unattended.detect("", PackedStringArray(["--path", "game"]), none, "macos"), "a normal launch is attended")
	check(not Unattended.detect("0", PackedStringArray(["-s", "x.gd"]), none, "macos"), "env var 0 forces attended")
	check(not Unattended.detect("", PackedStringArray(["--", "-s"]), none, "macos"), "-s after -- is a user arg, not the script flag")
	check(Unattended.active(), "the test runner itself runs unattended")


func test_game_ui_keeps_cursor_free_unattended() -> void:
	Unattended.override = 1
	Unattended.last_applied_mode = Input.MOUSE_MODE_CAPTURED   # sentinel: must be overwritten
	var ui := GameUI.new()
	add(ui)
	check_eq(Unattended.last_applied_mode, Input.MOUSE_MODE_VISIBLE, "cursor stays visible when the game UI starts")
	ui.set_paused(true)
	ui.set_paused(false)
	check_eq(Unattended.last_applied_mode, Input.MOUSE_MODE_VISIBLE, "cursor stays visible when the pause menu closes")
	ui.map_view.visible = true
	ui._update_mouse()
	ui.map_view.visible = false
	ui._update_mouse()
	check_eq(Unattended.last_applied_mode, Input.MOUSE_MODE_VISIBLE, "cursor stays visible when the map closes")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	ui._unhandled_input(click)
	check_eq(Unattended.last_applied_mode, Input.MOUSE_MODE_VISIBLE, "a click does not capture the cursor")
	check_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE, "real mouse mode")
	tree.paused = false
	Unattended.override = -1


func test_game_ui_captures_for_a_person() -> void:
	# The same UI launched by a person does ask for capture (the headless
	# display server ignores it, so this never touches a real cursor).
	Unattended.override = 0
	var ui := GameUI.new()
	add(ui)
	check_eq(Unattended.last_applied_mode, Input.MOUSE_MODE_CAPTURED, "attended: mouse look on start")
	ui.set_paused(true)
	check_eq(Unattended.last_applied_mode, Input.MOUSE_MODE_VISIBLE, "attended: cursor free in the pause menu")
	ui.set_paused(false)
	tree.paused = false
	Unattended.override = -1
	Unattended.set_pointer_captured(false)


func test_bench_window_defaults_small() -> void:
	var r := Vector2i(1600, 900)
	check_eq(BenchUtil.window_size_for(r, PackedStringArray()), Vector2i(800, 450), "default window is a quarter of the render area")
	check_eq(BenchUtil.window_size_for(r, PackedStringArray(["window=full"])), r, "window=full")
	check_eq(BenchUtil.window_size_for(r, PackedStringArray(["window=1280x720"])), Vector2i(1280, 720), "window=WxH")


func test_ab_view_waits_for_core_and_decoder() -> void:
	var stats: Dictionary = {"chunks_tracked": 8, "chunks_loaded": 8, "queue_depth": 0, "jobs_running": 0, "outbox_bulk": 0}
	check(not BenchUtil.ABView.stream_idle({}, 0), "no core stats yet")
	check(BenchUtil.ABView.stream_idle(stats, 0), "all tracked chunks delivered")
	check(not BenchUtil.ABView.stream_idle(stats, 1), "the client has a pending decode")
	for key: String in ["queue_depth", "jobs_running", "outbox_bulk", "chunks_loaded"]:
		var busy: Dictionary = stats.duplicate()
		busy[key] = 1
		check(not BenchUtil.ABView.stream_idle(busy, 0), "empty local builds while streaming in %s" % key)


func test_ab_only_allows_reissued_props_with_unchanged_membership() -> void:
	var changes := BenchUtil.ABChanges.new()
	var ch := SimChunkData.new()
	ch.cx = -3
	ch.cz = -7
	var owners: Dictionary = {1: ch.key(), 2: ch.key(), 3: Vector2i.ZERO}
	ch.has_props = true
	ch.prop_ids = PackedInt64Array([2, 1])
	changes.on_chunk(ch, owners)
	check_eq(changes.prop_updates, 1, "a reordered list keeps the same bodies")
	check_eq(changes.scene_changes, 0, "a prop update leaves the comparison valid")
	for ids: Array in [[1], [1, 1], [1, 3], [1, 2, 4], []]:
		ch.prop_ids = PackedInt64Array(ids)
		changes.on_chunk(ch, owners)
	check_eq(changes.scene_changes, 5, "missing, duplicate, replaced, added and cleared bodies")
	ch.prop_ids = PackedInt64Array([1, 2])
	ch.has_vegetation = true
	changes.on_chunk(ch, owners)
	ch.has_vegetation = false
	ch.unknown_tags.append(99)
	changes.on_chunk(ch, owners)
	changes.on_drop(ch.cx, ch.cz)
	check_eq(changes.scene_changes, 8, "mixed vegetation, unknown sections and drops invalidate the comparison")
	check_eq(changes.prop_updates, 1, "only count unchanged prop lists")


func test_ab_view_waits_for_streaming_and_rotates_first_slot() -> void:
	var view := BenchUtil.ABView.new()
	for i: int in BenchUtil.ABView.IDLE_FRAMES:
		check(not view.observe(10, true), "initial viewpoint still settling")
	check(not view.observe(11, true), "a late chunk resets settling even if its build finished")
	for i: int in BenchUtil.ABView.IDLE_FRAMES - 1:
		check(not view.observe(11, true), "waiting after the last chunk")
	check(not view.observe(11, false), "missing terrain or pending builds reset settling")
	for i: int in BenchUtil.ABView.IDLE_FRAMES:
		check_eq(view.observe(11, true), i == BenchUtil.ABView.IDLE_FRAMES - 1, "needs consecutive ready frames")
	var first := PackedInt32Array()
	check_eq(BenchUtil.ab_order(4, -1), PackedInt32Array([0, 1, 2, 3]), "prime every configuration before round zero")
	for rep: int in 4:
		var order: PackedInt32Array = BenchUtil.ab_order(4, rep)
		first.append(order[0])
		order.sort()
		check_eq(order, PackedInt32Array([0, 1, 2, 3]), "each round samples every configuration once")
	check_eq(first, PackedInt32Array([0, 1, 2, 3]), "distribute first-slot bias across four rounds")


func test_ab_benchmark_requires_drawn_pairs() -> void:
	var drawn: Dictionary = {"frames": 50, "median_ms": 50.0, "iterations_undrawn": 0}
	var other: Dictionary = drawn.duplicate()
	var segments: Dictionary = {"base": [drawn, drawn], "other": [drawn, other]}
	var status: Dictionary = BenchUtil.ab_status(segments, 2, 2.0, 3.0, 4.0)
	check(status["ok"] and not status["contended"], "complete pairs on a quiet machine")
	check_eq(status["frames_drawn"], 200, "steady frames from all configurations")
	status = BenchUtil.ab_status(segments, 2, 2.0, 3.0, 4.0, 2)
	check(status["contended"] and status["window_occluded"], "occlusion during warm-up counts")
	check_eq(status["iterations_undrawn"], 2, "undrawn warm-up iterations included exactly once")
	check(BenchUtil.ab_status(segments, 2, 5.0, 3.0, 4.0)["contended"], "load high at start")
	check(BenchUtil.ab_status(segments, 2, 2.0, 5.0, 4.0)["contended"], "load high at end")
	other["load_1m_round"] = 5.0
	status = BenchUtil.ab_status(segments, 2, 2.0, 3.0, 4.0)
	check(status["ok"] and status["contended"] and not status["window_occluded"], "load rose between quiet endpoints")
	check_eq(status["load_1m_peak"], 5.0, "retain the highest sample across all rounds")
	other["load_1m_round"] = 4.0
	check(not BenchUtil.ab_status(segments, 2, 2.0, 3.0, 4.0)["contended"], "peak exactly at threshold")
	other["iterations_undrawn"] = 1
	status = BenchUtil.ab_status(segments, 2, 2.0, 3.0, 4.0)
	check(status["ok"] and status["contended"] and status["window_occluded"], "a partly covered segment marks the run contended")
	check_eq(status["iterations_undrawn"], 1, "undrawn iterations are counted separately")
	other["frames"] = 0
	other["median_ms"] = -1.0
	check(not BenchUtil.ab_status(segments, 2, 2.0, 3.0, 4.0)["ok"], "a timed-out segment invalidates the comparison")
	segments["other"] = [drawn]
	check(not BenchUtil.ab_status(segments, 2, 2.0, 3.0, 4.0)["ok"], "a missing round invalidates the comparison")


func test_no_forbidden_focus_or_mouse_calls() -> void:
	var files: PackedStringArray = []
	_collect("res://", ".gd", files)
	for f: String in files:
		if f == "res://ui/unattended.gd" or f == "res://tests/test_unattended.gd":
			continue
		var text: String = FileAccess.get_file_as_string(f)
		var automation: bool = false
		for d: String in AUTOMATION_DIRS:
			automation = automation or f.begins_with(d + "/")
		for pat: String in FORBIDDEN_GD:
			if text.contains(pat) and (automation or pat.begins_with("MOUSE_MODE_C") or pat == "Input.mouse_mode =" or pat == "warp_mouse"):
				check(false, "%s uses %s (use Unattended / BenchUtil; see AGENTS.md)" % [f, pat])
	var tools_dir: String = ProjectSettings.globalize_path("res://").path_join("../tools").simplify_path()
	if not DirAccess.dir_exists_absolute(tools_dir):
		return
	for f: String in DirAccess.get_files_at(tools_dir):
		if not f.ends_with(".sh"):
			continue
		var text: String = FileAccess.get_file_as_string(tools_dir.path_join(f))
		for pat: String in FORBIDDEN_SH:
			check(not text.contains(pat), "tools/%s uses %s (automated runs never raise windows or fake activity)" % [f, pat])


func _collect(dir: String, ext: String, out: PackedStringArray) -> void:
	for sub: String in DirAccess.get_directories_at(dir):
		if sub.begins_with(".") or sub == "addons":
			continue
		_collect(dir.path_join(sub), ext, out)
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(ext):
			out.append(dir.path_join(f))
