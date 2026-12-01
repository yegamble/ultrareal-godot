extends SceneTree
## Headless test runner: runs every `test_*` method of every res://tests/test_*.gd
## (TestCase subclasses). Exit code 0 = all passed, 1 = failures.
## Usage: godot --headless --path game -s res://tests/run_tests.gd [-- <name filter>]
##
## Isolation from the player's data: every save of the run goes to a fresh
## directory under the OS temp dir ($ULTRAREAL_SAVE_ROOT, see WorldSaves),
## the Settings autoload is reset to defaults and saves into it, and the
## directory is deleted at the end. The user data dir (user://) is listed
## before and after the run: anything new in it (other than the engine's own
## logs and shader caches) fails the run.

## Engine-managed entries of the user data dir that may change during a run.
const USER_DIR_IGNORED: PackedStringArray = ["logs", "shader_cache", "vulkan"]

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var filter: String = ""
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	InputSetup.register()
	var scratch: String = OS.get_temp_dir().path_join("ultrareal-tests-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(scratch)
	OS.set_environment(WorldSaves.ENV_SAVE_ROOT, scratch)
	_isolate_settings(scratch)
	var user_before: PackedStringArray = list_user_dir()
	var files: PackedStringArray = []
	for f: String in DirAccess.get_files_at("res://tests"):
		if f.begins_with("test_") and f.ends_with(".gd") and f != "test_case.gd":
			files.append(f)
	files.sort()
	var passed: int = 0
	var failed: int = 0
	var skipped: int = 0
	var failed_names: PackedStringArray = []
	var t_start: int = Time.get_ticks_msec()
	for f: String in files:
		var script: GDScript = load("res://tests/" + f)
		if script == null or not script.can_instantiate():
			printerr("FAIL  could not load %s" % f)
			failed += 1
			failed_names.append(f)
			continue
		var methods: Array[String] = []
		for m: Dictionary in script.get_script_method_list():
			var mname: String = m["name"]
			if mname.begins_with("test_") and not methods.has(mname):
				methods.append(mname)
		for mname: String in methods:
			var full: String = "%s:%s" % [f.get_basename(), mname]
			if filter != "" and not full.contains(filter):
				continue
			var tc: TestCase = script.new()
			tc.tree = self
			var t0: int = Time.get_ticks_msec()
			await tc.call(mname)
			tc.cleanup()
			await process_frame
			var ms: int = Time.get_ticks_msec() - t0
			if tc.failures.is_empty() and tc.skipped != "":
				skipped += 1
				print("SKIP  %s (%s)" % [full, tc.skipped])
			elif tc.failures.is_empty():
				passed += 1
				print("PASS  %s (%d ms)" % [full, ms])
			else:
				failed += 1
				failed_names.append(full)
				print("FAIL  %s (%d ms)" % [full, ms])
				for msg: String in tc.failures:
					print("        - " + msg)
	SimHarness.remove_dir(scratch)
	var leaked: PackedStringArray = []
	for e: String in list_user_dir():
		if not user_before.has(e):
			leaked.append(e)
	if not leaked.is_empty():
		failed += 1
		failed_names.append("user-data-leak")
		print("FAIL  the test run left files in the user data dir %s: %s" % [OS.get_user_data_dir(), ", ".join(leaked)])
	elif DirAccess.dir_exists_absolute(scratch):
		failed += 1
		failed_names.append("scratch-not-removed")
		print("FAIL  could not remove the scratch dir %s" % scratch)
	print("\n%d passed, %d failed, %d skipped in %.1f s" % [passed, failed, skipped, (Time.get_ticks_msec() - t_start) / 1000.0])
	if failed > 0:
		print("failed: " + ", ".join(failed_names))
	quit(1 if failed > 0 else 0)


## Settings start from the defaults (not the player's settings.cfg) and save
## into the scratch dir.
func _isolate_settings(scratch: String) -> void:
	var st: Node = root.get_node_or_null("Settings")
	if st == null:
		return
	var consts: Dictionary = (st.get_script() as Script).get_script_constant_map()
	var values: Dictionary = (consts["GAMEPLAY_DEFAULTS"] as Dictionary).duplicate()
	values.merge((consts["PRESETS"] as Array)[int((consts["Preset"] as Dictionary)["HIGH"])], true)
	st.set("values", values)
	st.set("save_path", scratch.path_join("settings.cfg"))
	st.call("apply")


## Entries of the user data dir, two levels deep ("saves/foo"), without the
## engine-managed directories.
static func list_user_dir() -> PackedStringArray:
	var out: PackedStringArray = []
	var base: String = OS.get_user_data_dir()
	var d := DirAccess.open(base)
	if d == null:
		return out
	d.include_hidden = true
	for f: String in d.get_files():
		if not f.begins_with("godot") or not f.ends_with(".log"):
			out.append(f)
	for sub: String in d.get_directories():
		if USER_DIR_IGNORED.has(sub):
			continue
		out.append(sub + "/")
		var sd := DirAccess.open(base.path_join(sub))
		if sd == null:
			continue
		sd.include_hidden = true
		for f: String in sd.get_files():
			out.append(sub + "/" + f)
		for f: String in sd.get_directories():
			out.append(sub + "/" + f + "/")
	return out
