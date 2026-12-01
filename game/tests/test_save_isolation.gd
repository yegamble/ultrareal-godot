extends TestCase
## Tests, benchmarks and the milestone flow never write into the player's
## saves (docs/reports/game-stability.md, item 5).

const RUNNER: Script = preload("res://tests/run_tests.gd")


func test_saves_go_to_the_run_scratch_dir() -> void:
	var scratch: String = OS.get_environment(WorldSaves.ENV_SAVE_ROOT)
	check(scratch != "", "the runner set %s" % WorldSaves.ENV_SAVE_ROOT)
	check(scratch.begins_with(OS.get_temp_dir()), "scratch under the OS temp dir: %s" % scratch)
	var user: String = OS.get_user_data_dir()
	var wdir: String = WorldSaves.dir_of("isolation-probe")
	check(wdir.begins_with(scratch), "core world saves under the scratch dir: %s" % wdir)
	check(not wdir.begins_with(user), "not in the user data dir")
	check(ProjectSettings.globalize_path(SaveStore.root()).begins_with(scratch), "sandbox saves under the scratch dir: %s" % SaveStore.root())
	check(SimHarness.temp_dir("probe").begins_with(scratch), "test temp dirs under the scratch dir")
	var st: Node = tree.root.get_node_or_null("Settings")
	if st != null:
		check(str(st.get("save_path")).begins_with(scratch), "settings save into the scratch dir: %s" % st.get("save_path"))
	# Without the variable the player's folder is used (the game itself).
	OS.set_environment(WorldSaves.ENV_SAVE_ROOT, "")
	check_eq(WorldSaves.root(), WorldSaves.ROOT, "game default without the variable")
	OS.set_environment(WorldSaves.ENV_SAVE_ROOT, scratch)
	# Bench/devtools helper: keeps a root someone else set, else makes one.
	check_eq(BenchUtil.isolate_saves(), "", "isolate_saves keeps an existing root")
	OS.set_environment(WorldSaves.ENV_SAVE_ROOT, "")
	var own: String = BenchUtil.isolate_saves()
	check(own != "" and own.begins_with(OS.get_temp_dir()) and DirAccess.dir_exists_absolute(own), "isolate_saves makes a temp root: %s" % own)
	check(WorldSaves.dir_of("x").begins_with(own), "and saves go there")
	BenchUtil.cleanup_saves(own)
	check(not DirAccess.dir_exists_absolute(own), "cleanup removes it")
	OS.set_environment(WorldSaves.ENV_SAVE_ROOT, scratch)


## The runner's leak check sees anything new in the user data dir.
func test_leak_check_detects_new_user_files() -> void:
	var before: PackedStringArray = RUNNER.list_user_dir()
	var probe: String = "user://zz_leak_probe_%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(probe)
	var after: PackedStringArray = RUNNER.list_user_dir()
	var new_entries: Array = []
	for e: String in after:
		if not before.has(e):
			new_entries.append(e)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(probe))
	check(new_entries.has(probe.get_file() + "/"), "a new dir in user:// is reported: %s" % str(new_entries))
	check(not RUNNER.list_user_dir().has(probe.get_file() + "/"), "probe removed again")


## The leak check judges only this process's leftovers: entries another
## Godot process (another worktree's suite) names with its own PID are
## reported as foreign, not as a leak; anything with this run's PID, or with
## no PID at all, is still a leak (docs/reports/ui-robustness.md, item 6).
func test_leak_check_ignores_other_processes() -> void:
	var own: int = 4242
	var before := PackedStringArray(["saves/", "test_saves/", "settings.cfg"])
	var after := PackedStringArray(before)
	after.append_array([
		"test_saves/autosave_ipc_16747_870092863",   # other process, existing dir
		"test_saves/door_native_16747_852411227",
		"test_world_saves/", "test_world_saves/flow_31337_1",  # other process, new container
		"test_saves/autosave_ipc_4242_870092863",    # this process
		"zz_leak_probe_4242/",                       # this process
		"stray.cfg",                                 # no PID: this process's
		"saves/world_99999999999/",                  # not a plausible PID
		"empty_dir/",                                # new, empty, no PID
	])
	var r: Dictionary = RUNNER.leak_report(before, after, own)
	var leaked: PackedStringArray = r["leaked"]
	var foreign: PackedStringArray = r["foreign"]
	for e: String in ["test_saves/autosave_ipc_16747_870092863", "test_saves/door_native_16747_852411227", "test_world_saves/", "test_world_saves/flow_31337_1"]:
		check(foreign.has(e) and not leaked.has(e), "another process's entry is not a leak: %s" % e)
	for e: String in ["test_saves/autosave_ipc_4242_870092863", "zz_leak_probe_4242/", "stray.cfg", "saves/world_99999999999/", "empty_dir/"]:
		check(leaked.has(e) and not foreign.has(e), "own / unattributable entry is a leak: %s" % e)
	check_eq(leaked.size() + foreign.size(), after.size() - before.size(), "every new entry is judged")
	# Nothing new: nothing to report.
	var none: Dictionary = RUNNER.leak_report(before, before, own)
	check((none["leaked"] as PackedStringArray).is_empty() and (none["foreign"] as PackedStringArray).is_empty(), "no new entries, no report")
