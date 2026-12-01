extends TestCase
## Settings presets apply to engine state and persist.


func _settings() -> Node:
	return tree.root.get_node("Settings")


func test_presets_apply_values_and_engine_state() -> void:
	var s: Node = _settings()
	var old: Dictionary = s.values.duplicate()
	for p: int in 5:
		s.apply_preset(p)
		var expected: Dictionary = s.preset_values(p)
		for k: String in expected:
			check_eq(s.values[k], expected[k], "preset %d key %s" % [p, k])
		check_eq(s.get_i("preset"), p, "preset id stored")
		check_eq(Engine.physics_ticks_per_second, int(expected["physics_hz"]), "physics tick rate applied for preset %d" % p)
		var env := Environment.new()
		s.apply_to_environment(env)
		check_eq(env.ssao_enabled, bool(expected["ssao"]), "ssao for preset %d" % p)
		check_eq(env.ssr_enabled, bool(expected["ssr"]), "ssr for preset %d" % p)
		check_eq(env.volumetric_fog_enabled, bool(expected["volumetric_fog"]), "volumetric fog for preset %d" % p)
		check_eq(env.ssil_enabled, bool(expected["ssil"]) or int(expected["gi_mode"]) == 1, "ssil for preset %d" % p)
		var vp := SubViewport.new()
		add(vp)
		s.apply_to_viewport(vp)
		check_near(vp.mesh_lod_threshold, float(expected["lod_threshold"]), 1e-4, "lod threshold preset %d" % p)
		var up: int = s.effective_upscaler()
		if up == 0:
			check(vp.use_taa, "TAA on for native+TAA preset %d" % p)
		else:
			check(vp.scaling_3d_scale <= 1.0, "render scale applied for preset %d" % p)
	# Presets differ meaningfully: Low cheaper than Ultra.
	check(s.preset_values(0)["shadow_size"] < s.preset_values(3)["shadow_size"], "low has smaller shadow atlas than ultra")
	check(s.preset_values(0)["terrain_radius"] < s.preset_values(4)["terrain_radius"], "low has smaller draw distance than experimental")
	s.values = old
	s.apply()


func test_changing_an_option_switches_to_custom() -> void:
	var s: Node = _settings()
	var old: Dictionary = s.values.duplicate()
	s.apply_preset(2)
	s.set_value("ssr", false)
	check_eq(s.get_i("preset"), 5, "preset becomes Custom after a manual change")
	s.set_value("fov", 90.0)
	check_eq(s.get_f("fov"), 90.0, "gameplay option stored")
	s.values = old
	s.apply()


func test_persistence_round_trip() -> void:
	var s: Node = _settings()
	var old: Dictionary = s.values.duplicate()
	var old_path: String = s.save_path
	s.save_path = SimHarness.scratch_root().path_join("test_settings.cfg")
	s.apply_preset(1, false)
	s.values["fov"] = 83.0
	check_eq(s.save_to_disk(), OK, "save ok")
	s.apply_preset(3, false)
	s.values["fov"] = 60.0
	check_eq(s.load_from_disk(), OK, "load ok")
	check_eq(s.get_i("preset"), 1, "preset restored")
	check_eq(s.get_f("fov"), 83.0, "fov restored")
	check_eq(s.get_i("shadow_size"), int(s.preset_values(1)["shadow_size"]), "preset value restored")
	DirAccess.remove_absolute(s.save_path)
	s.save_path = old_path
	s.values = old
	s.apply()
