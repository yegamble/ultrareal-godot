extends TestCase
## No dead controls: walks every control of the settings screen, the world
## creation screen and the time & weather panel, operates it like a user and
## checks that something observable changes (engine / viewport / environment
## state or a reader of the setting, the Config JSON, the EnvControl message
## sent to the core). Controls a backend cannot honour must be disabled /
## read-only and say so.

## Settings whose effect has no headless-queryable state are still required
## to have a reader; these must also change engine-side state when edited.
const ENGINE_KEYS: PackedStringArray = ["physics_hz", "max_fps", "msaa", "lod_threshold", "render_scale", "upscaler", "ssao", "ssil",
	"ssr", "ssr_steps", "gi_mode", "volumetric_fog", "glow", "auto_exposure", "shadow_distance", "shadow_splits"]


class RecordingEnv extends SimEnvController:
	var sent: Array[Dictionary] = []

	func _send(out: Dictionary) -> void:
		sent.append(out)


static func _scripts(dir: String, out: PackedStringArray) -> void:
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		if d != "tests" and d != "bench" and d != "devtools" and not d.begins_with("."):
			_scripts(dir.path_join(d), out)


## Source of every game script except the settings definitions and editor.
static func _reader_source() -> String:
	var files := PackedStringArray()
	_scripts("res://", files)
	var src: String = ""
	for f: String in files:
		if f.ends_with("ui/settings_screen.gd"):
			continue
		src += FileAccess.get_file_as_string(f) + "\n"
	return src


func _engine_fingerprint(s: Node) -> String:
	var env := Environment.new()
	s.apply_to_environment(env)
	var vp: Viewport = tree.root
	var sun := DirectionalLight3D.new()
	s.apply_to_sun(sun)
	var attr := CameraAttributesPractical.new()
	s.apply_to_camera_attributes(attr)
	var fp: String = str([Engine.physics_ticks_per_second, Engine.max_fps, vp.scaling_3d_mode, vp.scaling_3d_scale, vp.msaa_3d, vp.mesh_lod_threshold,
		vp.use_taa, vp.screen_space_aa, env.ssao_enabled, env.ssil_enabled, env.ssr_enabled, env.ssr_max_steps, env.sdfgi_enabled,
		env.volumetric_fog_enabled, env.glow_enabled, sun.directional_shadow_max_distance, sun.directional_shadow_mode, attr.auto_exposure_enabled])
	sun.free()
	return fp


## Makes a control take a different value, as a user would. Returns false if it cannot.
static func _operate(c: Control) -> bool:
	if c is OptionButton:
		var o := c as OptionButton
		if o.disabled or o.item_count < 2:
			return false
		var i: int = (o.selected + 1) % o.item_count
		o.select(i)
		o.item_selected.emit(i)
		return true
	if c is CheckBox:
		var cb := c as CheckBox
		if cb.disabled:
			return false
		cb.button_pressed = not cb.button_pressed
		return true
	if c is Range:
		var r := c as Range
		if not r.editable:
			return false
		r.value = r.max_value if absf(r.value - r.max_value) > r.step else r.min_value
		return true
	if c is LineEdit:
		var le := c as LineEdit
		le.text = "12345"
		le.text_changed.emit(le.text)
		return true
	return false


static func _first_control(n: Node) -> Control:
	if n is OptionButton or n is CheckBox or n is Range or n is LineEdit:
		return n
	for ch: Node in n.get_children():
		var c: Control = _first_control(ch)
		if c != null:
			return c
	return null


func test_every_setting_is_live() -> void:
	var s: Node = tree.root.get_node_or_null("Settings")
	if not check(s != null, "Settings autoload"):
		return
	var old: Dictionary = s.values.duplicate()
	var screen := SettingsScreen.new()
	add(screen)
	await frames(1)
	var src: String = _reader_source()
	var grid: GridContainer = screen._grid
	var kids: Array[Node] = grid.get_children()
	var keys: Array = s.values.keys()
	keys.sort()
	keys.erase("preset")
	check_eq(kids.size(), keys.size() * 2, "one row per setting")
	for i: int in mini(keys.size(), kids.size() / 2):
		var key: String = keys[i]
		var c: Control = _first_control(kids[i * 2 + 1])
		if not check(c != null, "%s has an editable control" % key):
			continue
		var re := RegEx.create_from_string("get_(f|i|b|value)(\\(|\", )\"%s\"" % key)
		check(re.search(src) != null, "%s is read by the game (get_*(\"%s\") outside the settings screen)" % [key, key])
		var before_v: Variant = s.values[key]
		var before_fp: String = _engine_fingerprint(s)
		if not check(_operate(c), "%s control operable" % key):
			continue
		check(s.values[key] != before_v, "%s: control changes the setting (%s -> %s)" % [key, str(before_v), str(s.values[key])])
		if ENGINE_KEYS.has(key):
			check(_engine_fingerprint(s) != before_fp, "%s: change reaches the engine / viewport / environment" % key)
	s.values = old
	s.apply()


func test_every_world_creation_control_is_live() -> void:
	var ui := WorldCreateScreen.new()
	add(ui)
	await frames(1)
	var grid: GridContainer = ui.preset_opt.get_parent() as GridContainer
	var kids: Array[Node] = grid.get_children()
	var seen: int = 0
	for i: int in range(0, kids.size() - 1, 2):
		var l: Label = kids[i] as Label
		if l == null or not l.has_meta("config_key"):
			continue
		var key: String = l.get_meta("config_key")
		var c: Control = _first_control(kids[i + 1])
		if not check(c != null, "%s row has a control" % key):
			continue
		seen += 1
		if WorldConfig.CORE_UNUSED.has(key):
			check(not _operate(c), "%s is disabled (the core does not use it)" % key)
			check(c.tooltip_text.begins_with("Not used"), "%s explains why: %s" % [key, c.tooltip_text])
			check(l.text.contains("not used"), "%s label says so" % key)
			continue
		ui.set_config(WorldConfig.from_preset("suburb", "7"))
		var before: String = ui.get_config().to_json()
		check(_operate(c), "%s control operable" % key)
		check(ui.get_config().to_json() != before, "%s: control changes the Config JSON" % key)
	check(seen >= WorldConfig.BASE.size() - 1, "every Config field has a row (%d of %d; gen_version comes from the core)" % [seen, WorldConfig.BASE.size()])
	# Presets that promise more than the core builds say so.
	check(ui.preset_opt.get_item_text(WorldConfig.PRESETS.find("planet")).contains("flat"), "planet preset labelled flat")
	# Style / era options show what they change.
	check(ui.arch_opt.get_item_text(WorldConfig.ARCH_STYLES.find("victorian_brick")).contains("brick"), "arch style shows its effect")
	check(ui.era_opt.get_item_text(WorldConfig.TECH_ERAS.find("contemporary")).contains("no utility poles"), "tech era shows its effect")
	check((ui.fidelity_opts["env_complexity"] as OptionButton).get_item_text(0).contains("weather off"), "env complexity levels explained")


func _env_controls(panel: EnvPanel) -> Array[Control]:
	var out: Array[Control] = []
	for n: Node in panel.find_children("*", "", true, false):
		if n is BaseButton or n is HSlider:
			out.append(n as Control)
	return out


func test_env_panel_local_driver_every_control_acts() -> void:
	var drv := EnvDriver.new()
	add(drv)
	var panel := EnvPanel.new()
	panel.controller = drv
	add(panel)
	await frames(1)
	var n: int = 0
	for c: Control in _env_controls(panel):
		# Perturb the driver so any command is visible.
		drv.weather_target = {"probe": true}
		drv.time_scale = 7.0
		var before: String = str([drv.time_scale, drv.paused, snappedf(drv.state.time_of_day_h, 0.001), snappedf(drv.state.day_of_year, 0.001), drv.weather_target])
		if c is HSlider and not (c as HSlider).editable:
			fail_readonly(c)
			continue
		if c is Button and not (c is CheckBox):
			(c as Button).pressed.emit()
		else:
			check(_operate(c), "control operable: %s" % c.name)
		var after: String = str([drv.time_scale, drv.paused, snappedf(drv.state.time_of_day_h, 0.001), snappedf(drv.state.day_of_year, 0.001), drv.weather_target])
		check(after != before, "local driver reacts to %s %s" % [c.get_class(), (c as Button).text if c is Button else c.name])
		n += 1
	check(n >= 25, "walked the panel (%d controls)" % n)
	Engine.time_scale = 1.0


func fail_readonly(c: Control) -> void:
	check(false, "the local driver can set every quantity, but %s is read-only" % c.name)


func test_env_panel_core_every_control_sends_the_right_bytes() -> void:
	var rec := RecordingEnv.new(null)
	var panel := EnvPanel.new()
	panel.controller = rec
	add(panel)
	await frames(1)
	var labels := PackedStringArray()
	var by_slider: Dictionary = {}
	for key: String in panel._weather_sliders:
		by_slider[panel._weather_sliders[key]] = key
	var quantities_sent: int = 0
	for c: Control in _env_controls(panel):
		check(not (c is HSlider) or (c as HSlider).editable, "no read-only control on this core (%s)" % c.name)
		var n0: int = rec.sent.size()
		var expected: Dictionary = {}
		if c is Button and not (c is CheckBox):
			var t: String = (c as Button).text
			labels.append(t)
			(c as Button).pressed.emit()
			if t.ends_with("x"):
				expected = {"time_scale": float(t.trim_suffix("x"))}
			else:
				expected = {"weather": t.to_lower()}
		else:
			check(_operate(c), "control operable")
			if by_slider.has(c):
				var key: String = by_slider[c]
				var r: Array = SimEnvController.QUANTITY_RANGES[key]
				expected = {"weather": {key: clampf((c as HSlider).value, r[0], r[1])}}
		if not check(rec.sent.size() == n0 + 1 and not rec.sent.back().is_empty(), "one EnvControl sent for %s %s" % [c.get_class(), (c as Button).text if c is Button else c.name]):
			continue
		if not expected.is_empty():
			var got: PackedByteArray = SimProto.encode_env_control(0, JSON.stringify(rec.sent.back()))
			var want: PackedByteArray = SimProto.encode_env_control(0, JSON.stringify(expected))
			check(got == want, "EnvControl bytes: sent %s, want %s" % [JSON.stringify(rec.sent.back()), JSON.stringify(expected)])
			if expected.get("weather") is Dictionary:
				quantities_sent += 1
	check_eq(quantities_sent, EnvPanel.QUANTITIES.size(), "every quantity slider sends its override")
	check(labels.has("Auto"), "Auto button")
	check(labels.has("Cloudy") and labels.has("Overcast"), "cloudy and overcast are distinct presets")
	var weathers := PackedStringArray()
	for d: Dictionary in rec.sent:
		if d.get("weather") is String:
			weathers.append(str(d["weather"]))
	check(weathers.has("auto") and weathers.has("cloudy"), "auto (release) and cloudy sent as such: %s" % str(weathers))
	check(panel._readonly_note == null, "no read-only note: every quantity is settable")
	# Releasing one quantity and out-of-range values follow the protocol.
	check_eq(JSON.stringify(SimEnvController.to_core({"weather": {"rain": null, "fog": "auto", "wind_speed": 99.0, "bogus": 1.0}})),
		JSON.stringify({"weather": {"rain": null, "fog": "auto", "wind_speed": 60.0}}), "per-quantity release and clamping")
	Engine.time_scale = 1.0
