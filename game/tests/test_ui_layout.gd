extends TestCase
## Layout of screens that overflowed or ran text together
## (verification-2 findings 7 and 10; docs/reports/ui-robustness.md).


func _save_world(world_name: String) -> void:
	DirAccess.make_dir_recursive_absolute(WorldSaves.dir_of(world_name).path_join("save"))
	WorldSaves.write_meta(world_name, WorldConfig.from_preset("suburb", "7").to_json())


## Finding 10: each world's name and its save date are separate columns, and
## the date column is wide enough for the date.
func test_load_list_separates_name_and_date() -> void:
	WorldSaves.root_override = SimHarness.temp_dir("load_list")
	var names: PackedStringArray = ["verify2s_1796156344", "a_world_with_a_really_long_name_that_will_not_fit_the_column"]
	for n: String in names:
		_save_world(n)
	var screen := LoadWorldScreen.new()
	add(screen)
	await frames(3)
	var rows: Array = screen.row_texts()
	check_eq(rows.size(), 2, "two worlds listed")
	var saves: Array[Dictionary] = WorldSaves.list()
	for i: int in mini(rows.size(), saves.size()):
		var r: PackedStringArray = rows[i]
		var date: String = str(saves[i]["modified"])
		check_eq(r[0], str(saves[i]["name"]), "row %d: the name column holds only the name" % i)
		check_eq(r[1], date, "row %d: the date column holds the date" % i)
		check(not r[0].contains(date.left(10)), "row %d: no date in the name column" % i)
	var tree: Tree = screen.list_control()
	var font: Font = tree.get_theme_font("font")
	var fs: int = tree.get_theme_font_size("font_size")
	var date_w: float = font.get_string_size("2026-12-01 20:19:15", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	check(tree.get_column_width(1) >= date_w, "date column %d px fits a date (%.0f px)" % [tree.get_column_width(1), date_w])
	check(tree.get_column_width(0) >= 180, "name column has room: %d px" % tree.get_column_width(0))
	# Long names are cut with an ellipsis (full name in the tooltip), never
	# run into the date.
	var long_item: TreeItem = tree.get_root().get_child(0) if str(saves[0]["name"]).length() > 30 else tree.get_root().get_child(1)
	check_eq(long_item.get_text_overrun_behavior(0), TextServer.OVERRUN_TRIM_ELLIPSIS, "long names end in an ellipsis")
	check(long_item.get_tooltip_text(0).contains(names[1]), "full name in the tooltip")
	# Selecting a row and loading it still works.
	var got: Array = []
	screen.load_requested.connect(func(n: String) -> void: got.append(n))
	tree.set_selected(tree.get_root().get_child(1), 0)
	screen._on_load()
	check_eq(got, [str(saves[1]["name"])], "load the selected world")
	for n: String in names:
		WorldSaves.delete(n)
	WorldSaves.root_override = ""


## A core Stats document shaped like the real one (sim/stats.go: ~60 fields,
## one nested object), numbers as JSON floats.
static func _core_stats_json() -> String:
	var d: Dictionary = {"world_open": true, "sim_time_s": 836.774268, "persistence": "persistent", "saves": 1.0, "autosaves": 1.0}
	for k: String in ["chunks_generated", "chunk_updates", "chunk_updates_empty", "jobs_cancelled", "jobs_failed", "chunks_dropped", "queue_depth", "jobs_running", "chunks_loaded", "chunks_tracked", "workers", "worker_idle_wakeups", "outbox_control", "outbox_bulk", "frames_sent", "bytes_sent", "frames_received", "bytes_received", "frames_invalid", "save_errors", "last_save_bytes", "corrupt_records", "events_applied", "events_unhandled", "events_invalid", "events_noop", "obstacles_invalid", "chunks_invalidated", "npc_active", "npc_total", "npc_spawned", "npc_despawned", "npc_routes", "npc_route_fail", "npc_obstacles", "npc_avoiding", "npc_waiting", "npc_sleeping", "npc_working", "goroutines", "heap_bytes", "gc_cycles", "gc_pauses"]:
		d[k] = 19126879.0
	for k: String in ["gen_latency_p50_ms", "gen_latency_p95_ms", "gen_latency_max_ms", "last_save_ms", "gc_pause_total_s"]:
		d[k] = 82.049291
	d["erosion_regions"] = {"resident": 9.0, "capacity": 64.0, "computed": 12.0, "hits": 4031.0, "evicted": 0.0, "compute_ms_total": 5123.5}
	return JSON.stringify(d)


func _overlay_in(vp_size: Vector2i) -> DiagnosticsOverlay:
	var vp := SubViewport.new()
	vp.size = vp_size
	vp.disable_3d = true
	add(vp)
	var ov := DiagnosticsOverlay.new()
	vp.add_child(ov)
	ov.extra_lines = func() -> String:
		return "chunks 256 (build 0, queue 0)  buildings 60 (8706 instances, 412 pending sections)  props 318  debris 42  people 128 near / 900 far\ncore: native  pump 0.53 ms (max 98.1)  apply 0.00 ms  inbox 0  events 12\nresidents: obstacles 1  avoiding 0  waiting 0  (invalid 0, sent 1940)  core idle wakeups 6"
	ov.set_core_stats(_core_stats_json())
	return ov


## Finding 7: the F3 overlay (1535x1300 px in a 1600x900 window) stays on
## screen and readable from 1280x720 up; integers print as integers.
func test_diagnostics_overlay_fits_the_window() -> void:
	for sz: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		var ov: DiagnosticsOverlay = _overlay_in(sz)
		await frames(2)
		ov._process(0.3)   # refresh the frame-stat lines now
		await frames(3)
		var r: Rect2 = ov.get_global_rect()
		var screen := Rect2(Vector2.ZERO, Vector2(sz))
		check(screen.encloses(r), "%s: overlay %s inside the window" % [sz, r])
		check(r.end.y <= sz.y - DiagnosticsOverlay.BOTTOM_MARGIN + 1.0, "%s: clear of the tool bar (bottom %.0f)" % [sz, r.end.y])
		check(r.size.x <= 0.4 * sz.x, "%s: overlay width %.0f px leaves the view usable" % [sz, r.size.x])
		var text: String = ov._core_cols[0].text + "\n" + ov._core_cols[1].text
		check(text.contains("saves 1\n") or text.ends_with("saves 1"), "%s: integers print as integers" % sz)
		check(not text.contains("19126879.0"), "%s: no float formatting of counters" % sz)
		check(text.contains("erosion_regions.hits 4031"), "%s: nested stats flattened" % sz)
		check(text.contains("sim_time_s 836.77"), "%s: fractions with two decimals" % sz)
		if sz.y >= 900:
			check(ov.core_stats_fully_visible(), "%s: every core stat visible without scrolling" % sz)
		else:
			check(ov.core_stats_fully_visible() or ov._core_title.text.contains("scroll"), "%s: a clipped list says so" % sz)
		ov.get_parent().queue_free()
		await frames(1)
