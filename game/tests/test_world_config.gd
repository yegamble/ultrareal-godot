extends TestCase
## World-creation UI produces the core's Config JSON; seeds are uint64 decimal strings.

const TYPES_GO: String = "../core/world/types.go"


## JSON field names of core/world/types.go `Config`, read from the Go source
## so a field added to the core fails this test until the client has it.
static func core_config_keys() -> PackedStringArray:
	var path: String = ProjectSettings.globalize_path("res://").path_join(TYPES_GO).simplify_path()
	var text: String = FileAccess.get_file_as_string(path)
	var keys := PackedStringArray()
	var start: int = text.find("type Config struct {")
	if start < 0:
		return keys
	var end: int = text.find("\n}", start)
	var re := RegEx.create_from_string("json:\"([a-z0-9_]+)")
	for m: RegExMatch in re.search_all(text.substr(start, end - start)):
		keys.append(m.get_string(1))
	return keys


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
	var core_keys: PackedStringArray = core_config_keys()
	check(core_keys.size() >= 22, "read the Config fields from core/world/types.go (%d)" % core_keys.size())
	check(core_keys.has("max_active_npcs"), "core Config has max_active_npcs")
	for k: String in core_keys:
		check(parsed.has(k), "json has core field " + k)
		check(WorldConfig.TOOLTIPS.has(k), "tooltip for " + k)
	check_eq(parsed.size(), core_keys.size(), "no extra keys")
	check(c.to_json().contains("\"max_active_npcs\":0"), "max_active_npcs is an integer literal, 0 = core default")
	check(parsed["seed"] is String, "seed is a JSON string")
	check_eq(parsed["seed"], "18446744073709551615", "seed decimal preserved")
	check(c.to_json().contains("\"gen_version\":%d," % WorldConfig.GEN_VERSION), "gen_version is an integer literal")
	var src: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join(TYPES_GO).simplify_path())
	var m: RegExMatch = RegEx.create_from_string("const GenVersion uint32 = (\\d+)").search(src)
	check(m != null and int(m.get_string(1)) == WorldConfig.GEN_VERSION, "WorldConfig.GEN_VERSION matches core/world GenVersion")
	check(c.to_json().contains("\"persistence\":2"), "persistence is an integer literal")


## Verification-2 finding 5: a new player gets the 1 km² suburb, not the
## 128 m "small" world. PRESETS keeps its order (indices are stable).
func test_create_form_defaults_to_the_suburb_slice() -> void:
	check_eq(WorldConfig.PRESETS[0], "small", "preset order unchanged (index 0 is still small)")
	check_eq(WorldConfig.PRESETS.find("suburb"), 4, "suburb keeps index 4")
	var ui := WorldCreateScreen.new()
	add(ui)
	await frames(1)
	var c: WorldConfig = ui.get_config()
	check_eq(str(c.data["preset"]), "suburb", "default preset")
	check_near(float(c.data["size_m"]), 1000.0, 0.0, "default world is 1 km wide")
	check_eq(ui.preset_opt.selected, WorldConfig.PRESETS.find("suburb"), "the preset dropdown shows suburb")
	check(WorldConfig.is_valid_seed(str(c.data["seed"])), "random seed")
	check(c.validate().is_empty(), "default config valid")


func test_highland_crossing_can_be_tuned_and_shared() -> void:
	var ui := WorldCreateScreen.new()
	add(ui)
	await frames(1)
	var index: int = WorldConfig.PRESETS.find("highland_crossing")
	ui.preset_opt.item_selected.emit(index)
	check_eq(ui.preset_opt.get_item_text(index), "Highland Crossing", "name in create screen")
	check(ui.crossing_hint.visible, "route directions visible")
	var cfg: WorldConfig = ui.get_config()
	check_near(cfg.data["size_m"], 8192.0, 0.0, "width matches the core")
	check_near(cfg.data["water_coverage"], 0.0, 0.0, "dry corridor")
	(ui.density_sliders["vegetation_density"] as HSlider).value = 0.8
	var back: WorldConfig = WorldConfig.from_share_string(ui.share_edit.text)
	check_eq(back.data["preset"], "highland_crossing", "editing vegetation preserves the layout")
	check_near(back.data["vegetation_density"], 0.8, 1e-6, "share retains tuning")
	ui.size_spin.value = 2048.0
	check_eq(ui.get_config().data["preset"], "custom", "different size leaves the layout")
	check(not ui.crossing_hint.visible, "hide directions for a different layout")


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
	ui.floor_plan_opt.select(1)
	ui.floor_plan_opt.item_selected.emit(1)
	(ui.fidelity_opts["destruction_fidelity"] as OptionButton).item_selected.emit(4)
	ui.persist_opt.item_selected.emit(3)
	ui.npc_spin.value = 300
	var c: WorldConfig = ui.get_config()
	check_eq(str(c.data["seed"]), "9876543210987654321", "seed from text field")
	check_near(float(c.data["gravity"]), 3.71, 1e-6, "gravity from spinbox")
	check_near(float(c.data["vegetation_density"]), 0.83, 1e-6, "density from slider")
	check_eq(str(c.data["arch_style"]), WorldConfig.ARCH_STYLES[2], "arch style")
	check_eq(c.data["connected_rooms"], false, "classic hall selected")
	check_eq(int(c.data["destruction_fidelity"]), 4, "fidelity")
	check_eq(int(c.data["persistence"]), 3, "persistence")
	check_eq(int(c.data["max_active_npcs"]), 300, "max active people from spinbox")
	check_eq(ui.npc_hint.text, "→ 300 people", "effective people budget shown")
	# Every field's row carries help with units.
	check(ui.npc_spin.tooltip_text.contains("4096"), "max active people tooltip")
	check(ui.gravity_spin.tooltip_text.contains("m/s"), "gravity tooltip with units")
	check(ui.size_spin.tooltip_text.contains("metres"), "size tooltip with units")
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
	check_eq(ui2.floor_plan_opt.text, "Classic hall", "share restores the selected floor plan")
	ui2.set_config(WorldConfig.from_preset("forest", "7"))
	check_eq(ui2.seed_edit.text, "7", "set_config updates the seed field")
	check_eq(ui2.floor_plan_opt.text, "Connected rooms", "preset restores the default floor plan")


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
	var npc := WorldConfig.from_preset("small", "5")
	check_eq(npc.effective_max_active_npcs(), 32, "small preset core default 32 people")
	check_eq(WorldConfig.from_preset("suburb", "5").effective_max_active_npcs(), 128, "core default 128 people")
	npc.data["max_active_npcs"] = 4097
	check_eq(npc.validate().size(), 1, "max_active_npcs above 4096 rejected (core rule)")
	npc.data["max_active_npcs"] = -1
	check_eq(npc.validate().size(), 1, "negative max_active_npcs rejected")
	check(int(WorldConfig.from_json("{\"seed\":\"3\"}").data["max_active_npcs"]) == 0, "omitted max_active_npcs (core omitempty) reads as 0")
	check(WorldConfig.from_json("{not json") == null, "garbage rejected")
	check(WorldConfig.from_json("{\"seed\":\"-3\"}") == null, "bad seed rejected")


func test_save_store_round_trip() -> void:
	SaveStore.root_override = SimHarness.scratch_root().path_join("test_saves")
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


## The core accepts a config with non-default values in every field the UI
## edits, including max_active_npcs, and echoes it in WorldInfo.
func test_ipc_core_accepts_every_field() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var c := WorldConfig.from_preset("village", "4242")
	var edits: Dictionary = {"gravity": 3.71, "population_density": 0.4, "urban_density": 0.2, "building_density": 0.25,
		"water_coverage": 0.05, "terrain_elevation": 0.2, "climate": 0.7, "geological_age": 0.3, "vegetation_density": 0.6,
		"infrastructure_density": 0.3, "arch_style": "european_brick", "tech_era": "postwar", "env_complexity": 3,
		"physics_complexity": 1, "destruction_fidelity": 3, "persistence": 0, "max_active_npcs": 77, "size_m": 640.0,
		"planet_radius_m": 0.0}
	c.data.merge(edits, true)
	c.data["preset"] = "custom"
	check(c.validate().is_empty(), "config valid: " + ", ".join(c.validate()))
	var cl: SimClient = await SimHarness.connect_client(self, "ipc")
	if cl == null:
		return
	c.data["gen_version"] = int(cl.hello.get("gen_version", WorldConfig.GEN_VERSION))
	var req: int = cl.open_world(SimProto.MODE_CREATE, "", c.to_json())
	var m: Dictionary = await cl.wait_reply(req, 60000)
	if check(bool(m.get("ok", false)), "core accepted the config: %s" % str(m.get("error", "no reply"))):
		var back: WorldConfig = WorldConfig.from_json(str(m["config_json"]))
		check(back != null, "config_json parses")
		if back != null:
			for k: String in edits:
				if edits[k] is String:
					check_eq(str(back.data[k]), edits[k], "core echoed " + k)
				else:
					check_near(float(back.data[k]), float(edits[k]), 1e-9, "core echoed " + k)
			check_eq(back.to_json(), c.to_json(), "core config_json round-trips through WorldConfig")
		var info: Variant = JSON.parse_string(str(m["info_json"]))
		var pop: Variant = (info as Dictionary).get("population") if info is Dictionary else null
		if pop is Dictionary:
			check_eq(int((pop as Dictionary).get("max_active", -1)), 77, "population max_active follows max_active_npcs")
	await cl.shutdown_and_close()
	# The core's own list of accepted-but-unimplemented values matches what
	# the create screen disables (WorldConfig.CORE_UNUSED / PRESET_NOTES).
	var cl3: SimClient = await SimHarness.connect_client(self, "ipc")
	if cl3 == null:
		return
	var planet := WorldConfig.from_preset("planet", "11")
	planet.data["gen_version"] = int(cl3.hello.get("gen_version", WorldConfig.GEN_VERSION))
	planet.data["persistence"] = 0
	var m3: Dictionary = await cl3.wait_reply(cl3.open_world(SimProto.MODE_CREATE, "", planet.to_json()), 120000)
	if check(bool(m3.get("ok", false)), "planet world opens: %s" % str(m3.get("error", "no reply"))):
		var i3: Dictionary = JSON.parse_string(str(m3["info_json"]))
		var fields := PackedStringArray()
		for u: Dictionary in i3.get("unsupported", []):
			fields.append(str(u.get("field", "")))
			if str(u.get("field", "")) == "preset":
				check(WorldConfig.PRESET_NOTES.has(str(u.get("value", ""))), "preset %s marked in the preset list" % str(u.get("value", "")))
			elif str(u.get("field", "")) == "tech_era":
				check(WorldConfig.ERA_GENERATED_AS.has(str(u.get("value", ""))), "era %s marked in the era list" % str(u.get("value", "")))
			else:
				check(WorldConfig.CORE_UNUSED.has(str(u.get("field", ""))), "%s (reported unsupported by the core) is disabled in the create screen" % str(u.get("field", "")))
		check(fields.has("planet_radius_m"), "core reports planet_radius_m unsupported: %s" % str(fields))
		for k: String in WorldConfig.CORE_UNUSED:
			check(fields.has(k), "%s disabled in the UI is really unsupported by the core" % k)
		check(i3.get("fidelity") is Dictionary, "WorldInfo carries fidelity budgets")
	# tech_era: the eras the core generates like another one (WorldInfo
	# `unsupported`, field tech_era) are exactly the ones the create screen marks.
	for era: String in WorldConfig.TECH_ERAS:
		var ec := WorldConfig.from_preset("suburb", "3")
		ec.data["gen_version"] = int(cl3.hello.get("gen_version", WorldConfig.GEN_VERSION))
		ec.data["persistence"] = 0
		ec.data["tech_era"] = era
		var me: Dictionary = await cl3.wait_reply(cl3.open_world(SimProto.MODE_CREATE, "", ec.to_json()), 120000)
		if not check(bool(me.get("ok", false)), "%s world opens" % era):
			continue
		var ie: Dictionary = JSON.parse_string(str(me["info_json"]))
		var reported: bool = false
		for u: Dictionary in ie.get("unsupported", []):
			if str(u.get("field", "")) == "tech_era":
				reported = true
		check_eq(reported, WorldConfig.ERA_GENERATED_AS.has(era), "era %s reported unsupported by the core iff marked in the UI" % era)
		check(WorldConfig.era_effect(era).begins_with("not implemented") == WorldConfig.ERA_GENERATED_AS.has(era), "era %s label" % era)
	await cl3.shutdown_and_close()
	# A value outside the core's range is refused by the core too.
	var cl2: SimClient = await SimHarness.connect_client(self, "ipc")
	if cl2 == null:
		return
	var bad := WorldConfig.from_preset("small", "1")
	bad.data["max_active_npcs"] = 5000
	var m2: Dictionary = await cl2.wait_reply(cl2.open_world(SimProto.MODE_CREATE, "", bad.to_json()), 60000)
	check(not bool(m2.get("ok", true)) and str(m2.get("error", "")).contains("max_active_npcs"), "core rejects max_active_npcs 5000: %s" % str(m2.get("error", "")))
	await cl2.shutdown_and_close()


## A save from an older generator: the core migrates it when it has steps
## (3 -> 4 since core wave 3) and refuses with a reason otherwise, so the load
## screen no longer says building changes are always refused.
func test_older_generator_load_text() -> void:
	var t: String = LoadWorldScreen.older_generator_text(3)
	check(t.contains("v3") and t.contains("v%d" % WorldConfig.GEN_VERSION), "names both generator versions: " + t)
	check(t.contains("upgrades"), "says the core upgrades it")
	check(not t.contains("refused"), "no longer claims every changed save is refused")


func test_legacy_floor_plan_round_trip() -> void:
	var c := WorldConfig.from_preset("suburb", "7")
	check(c.to_dict()["connected_rooms"] == true, "new floor plans")
	var legacy: Dictionary = c.to_dict()
	legacy.erase("connected_rooms")
	var loaded := WorldConfig.from_json(JSON.stringify(legacy))
	check(loaded.to_dict()["connected_rooms"] == false, "old shares keep wall indices")
	check(WorldConfig.from_share_string(loaded.to_share_string()).to_dict()["connected_rooms"] == false, "legacy share remains explicit")
