extends TestCase
## World-creation UI produces the core's Config JSON; seeds are uint64 decimal strings.

const CORE_KEYS: PackedStringArray = ["seed", "gen_version", "preset", "size_m", "planet_radius_m", "gravity",
	"population_density", "urban_density", "building_density", "water_coverage", "terrain_elevation", "climate",
	"geological_age", "vegetation_density", "infrastructure_density", "arch_style", "tech_era",
	"env_complexity", "physics_complexity", "destruction_fidelity", "persistence"]


func test_u64_seed_round_trip() -> void:
	for s: String in ["0", "1", "42", "9223372036854775807", "9223372036854775808", "18446744073709551615", "12345678901234567890"]:
		check_eq(WorldConfig.u64_to_dec(WorldConfig.u64_from_dec(s)), s, "u64 round trip " + s)
	check(WorldConfig.is_valid_seed("18446744073709551615"), "max seed valid")
	check(not WorldConfig.is_valid_seed("18446744073709551616"), "2^64 invalid")
	check(not WorldConfig.is_valid_seed("-1"), "negative invalid")
	check(not WorldConfig.is_valid_seed("abc"), "text invalid as raw seed")
	check(WorldConfig.is_valid_seed(WorldConfig.seed_from_text("hello world")), "text hashes to a valid seed")
	check_eq(WorldConfig.seed_from_text("hello world"), WorldConfig.seed_from_text("hello world"), "text seed deterministic")
	for i: int in 20:
		check(WorldConfig.is_valid_seed(WorldConfig.random_seed()), "random seed valid")


func test_json_has_every_core_field_with_types() -> void:
	var c := WorldConfig.from_preset("suburb", "18446744073709551615")
	var parsed: Dictionary = JSON.parse_string(c.to_json())
	for k: String in CORE_KEYS:
		check(parsed.has(k), "json has " + k)
	check_eq(parsed.size(), CORE_KEYS.size(), "no extra keys")
	check(parsed["seed"] is String, "seed is a JSON string")
	check_eq(parsed["seed"], "18446744073709551615", "seed decimal preserved")
	check(c.to_json().contains("\"gen_version\":1,"), "gen_version is an integer literal")
	check(c.to_json().contains("\"persistence\":2"), "persistence is an integer literal")


func test_ui_round_trip() -> void:
	var ui := WorldCreateScreen.new()
	add(ui)
	await frames(1)
	# Drive the form through its widgets, like a user.
	ui.preset_opt.select(WorldConfig.PRESETS.find("town"))
	ui.preset_opt.item_selected.emit(WorldConfig.PRESETS.find("town"))
	ui.seed_edit.text = "9876543210987654321"
	ui.seed_edit.text_changed.emit(ui.seed_edit.text)
	ui.gravity_spin.value = 3.71
	(ui.density_sliders["vegetation_density"] as HSlider).value = 0.83
	ui.arch_opt.select(2)
	ui.arch_opt.item_selected.emit(2)
	(ui.fidelity_opts["destruction_fidelity"] as OptionButton).item_selected.emit(4)
	ui.persist_opt.item_selected.emit(3)
	var c: WorldConfig = ui.get_config()
	check_eq(str(c.data["seed"]), "9876543210987654321", "seed from text field")
	check_near(float(c.data["gravity"]), 3.71, 1e-6, "gravity from spinbox")
	check_near(float(c.data["vegetation_density"]), 0.83, 1e-6, "density from slider")
	check_eq(str(c.data["arch_style"]), WorldConfig.ARCH_STYLES[2], "arch style")
	check_eq(int(c.data["destruction_fidelity"]), 4, "fidelity")
	check_eq(int(c.data["persistence"]), 3, "persistence")
	check_eq(str(c.data["preset"]), "custom", "editing after a preset marks it custom")
	check(c.validate().is_empty(), "valid config: " + ", ".join(c.validate()))
	var json: String = c.to_json()
	var back: WorldConfig = WorldConfig.from_json(json)
	check(back != null, "parses back")
	if back != null:
		check_eq(back.to_json(), json, "JSON round trip is lossless")
	# Share string round trip through the UI.
	var share: String = ui.share_edit.text
	check(share.begins_with(WorldConfig.SHARE_PREFIX), "share string shown")
	var from_share: WorldConfig = WorldConfig.from_share_string(share)
	check(from_share != null and from_share.to_json() == json, "share string reproduces the full config")
	# Pasting a share string into the form restores everything.
	var ui2 := WorldCreateScreen.new()
	add(ui2)
	await frames(1)
	ui2._apply_share(share)
	check_eq(ui2.get_config().to_json(), json, "paste into a new form")
	ui2.set_config(WorldConfig.from_preset("forest", "7"))
	check_eq(ui2.seed_edit.text, "7", "set_config updates the seed field")


func test_preset_values_and_validation() -> void:
	for p: String in WorldConfig.PRESETS:
		var c := WorldConfig.from_preset(p, "5")
		check(c.validate().is_empty(), "preset %s valid" % p)
		check_eq(str(c.data["preset"]), p, "preset name kept")
	# Mirrors core/world DefaultConfig values.
	check_near(float(WorldConfig.from_preset("small", "5").data["size_m"]), 128.0, 0.0, "small = 128 m")
	check_eq(str(WorldConfig.from_preset("village", "5").data["arch_style"]), "vernacular", "village style")
	check_eq(int(WorldConfig.from_preset("continent", "5").data["persistence"]), 1, "continent seed-only persistence")
	var tiny := WorldConfig.from_preset("small", "5")
	tiny.data["size_m"] = 10.0
	check_eq(tiny.validate().size(), 1, "size below one chunk rejected (core rule)")
	var planet := WorldConfig.from_preset("planet", "5")
	check(float(planet.data["planet_radius_m"]) > 6.0e6, "planet preset has a radius")
	var bad := WorldConfig.from_preset("small", "5")
	bad.data["gravity"] = -1.0
	bad.data["climate"] = 2.0
	check_eq(bad.validate().size(), 2, "invalid values reported")
	check(WorldConfig.from_json("{not json") == null, "garbage rejected")
	check(WorldConfig.from_json("{\"seed\":\"-3\"}") == null, "bad seed rejected")


func test_save_store_round_trip() -> void:
	SaveStore.root_override = "user://test_saves"
	var c := WorldConfig.from_preset("village", "123")
	var st := {"player": {"pos": [1.0, 2.0, 3.0]}, "props": []}
	check_eq(SaveStore.save("t1", c.to_json(), st), OK, "save ok")
	var names: Array = SaveStore.list_saves().map(func(d: Dictionary) -> String: return d["name"])
	check(names.has("t1"), "listed")
	var d: Dictionary = SaveStore.load_save("t1")
	check(not d.is_empty(), "loads")
	if not d.is_empty():
		check_eq((d["config"] as WorldConfig).to_json(), c.to_json(), "config round trip")
		check_eq((d["state"]["player"]["pos"] as Array)[2], 3.0, "state round trip")
	check_eq(SaveStore.delete_save("t1"), OK, "delete ok")
	check(SaveStore.load_save("t1").is_empty(), "gone")
	SaveStore.root_override = ""
