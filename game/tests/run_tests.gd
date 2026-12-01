extends SceneTree
## Headless test runner: runs every `test_*` method of every res://tests/test_*.gd
## (TestCase subclasses). Exit code 0 = all passed, 1 = failures.
## Usage: godot --headless --path game -s res://tests/run_tests.gd [-- <name filter>]

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var filter: String = ""
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	InputSetup.register()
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
	print("\n%d passed, %d failed, %d skipped in %.1f s" % [passed, failed, skipped, (Time.get_ticks_msec() - t_start) / 1000.0])
	if failed > 0:
		print("failed: " + ", ".join(failed_names))
	quit(1 if failed > 0 else 0)
