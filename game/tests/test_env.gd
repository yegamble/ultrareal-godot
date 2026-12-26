extends TestCase
## EnvState -> sun direction / light state for known times.


func _elev_deg(d: Vector3) -> float:
	return rad_to_deg(asin(clampf(d.y, -1.0, 1.0)))


func test_sun_direction_known_times() -> void:
	# Summer solstice, 45 N, solar noon: elevation = 90 - 45 + 23.44 = 68.44 deg, due south (+Z).
	var noon: Vector3 = Astro.sun_direction(12.0, 172.0, 45.0)
	check_near(_elev_deg(noon), 68.44, 0.3, "solstice noon elevation at 45N")
	check(noon.z > 0.0 and absf(noon.x) < 1e-3, "noon sun due south")
	# Equinox, equator, 06:00: on the horizon, due east.
	var dawn: Vector3 = Astro.sun_direction(6.0, 80.0, 0.0)
	check_near(_elev_deg(dawn), 0.0, 1.0, "equinox 06:00 on the horizon")
	check(dawn.x > 0.99, "rises in the east (+X)")
	# Winter solstice 45N noon: 90 - 45 - 23.44 = 21.56 deg.
	check_near(_elev_deg(Astro.sun_direction(12.0, 355.0, 45.0)), 21.56, 0.3, "winter noon elevation")
	# Midnight: below the horizon by 90 - 45 - 23.44 at solstice -> -21.56.
	check_near(_elev_deg(Astro.sun_direction(0.0, 172.0, 45.0)), -21.56, 0.3, "solstice midnight depression")
	# Afternoon sun is in the west.
	check(Astro.sun_direction(16.0, 172.0, 45.0).x < 0.0, "afternoon sun west")


func test_light_state_day_night_transitions() -> void:
	var day: Dictionary = Astro.light_state(Astro.sun_direction(12.0, 172.0, 45.0), Vector3.DOWN, 0.5, 0.0, 1.0)
	check(day["sun_visible"], "sun lit at noon")
	check(float(day["sun_energy"]) > 2.0, "strong sun at noon")
	var sc: Color = day["sun_color"]
	check(sc.r >= sc.b, "noon sun slightly warm")
	var low: Dictionary = Astro.light_state(Astro.sun_direction(19.9, 172.0, 45.0), Vector3.DOWN, 0.5, 0.0, 1.0)
	var lc: Color = low["sun_color"]
	check(lc.r > lc.b * 1.3, "low sun is reddened by transmittance")
	check(float(low["sun_energy"]) < float(day["sun_energy"]) * 0.5, "low sun dimmer")
	# Night with a full moon overhead: sun off, moon on.
	var night: Dictionary = Astro.light_state(Astro.sun_direction(0.0, 172.0, 45.0), Vector3(0.1, 0.9, 0.1).normalized(), 0.5, 0.0, 1.0)
	check(not night["sun_visible"], "no sun at midnight")
	check(night["moon_visible"], "full moon lights the night")
	check(float(night["moon_energy"]) < 0.2, "moon much dimmer than sun")
	var new_moon: Dictionary = Astro.light_state(Astro.sun_direction(0.0, 172.0, 45.0), Vector3(0.1, 0.9, 0.1).normalized(), 0.0, 0.0, 1.0)
	check(not new_moon["moon_visible"], "new moon gives no light")
	var overcast: Dictionary = Astro.light_state(Astro.sun_direction(12.0, 172.0, 45.0), Vector3.DOWN, 0.5, 1.0, 1.0)
	check(float(overcast["sun_energy"]) < float(day["sun_energy"]) * 0.3, "overcast attenuates direct sun")


## Verification-2 finding 3: under full overcast the sun kept 15 % of its
## energy and full-opacity shadows, so crisp shadows lay under a grey sky.
## Overcast daylight is diffuse: the direct beam must fall off smoothly with
## cloud cover (Kasten & Czeplak) to ~0, the diffuse term must stay.
func test_light_state_overcast_is_diffuse() -> void:
	var sun: Vector3 = Astro.sun_direction(11.0, 172.0, 45.0)
	var clear: float = float(Astro.light_state(sun, Vector3.DOWN, 0.5, 0.0, 1.0)["sun_energy"])
	var t: Color = Astro.transmittance(sun, 1.0)
	var lum: float = t.r * 0.2126 + t.g * 0.7152 + t.b * 0.0722
	check_near(clear, 3.2 * lum, 1e-4, "clear sky: direct sun unchanged")
	var full: Dictionary = Astro.light_state(sun, Vector3.DOWN, 0.5, 1.0, 1.0)
	check(float(full["sun_energy"]) < clear * 0.02, "full overcast: no direct beam (%.3f of clear %.3f)" % [float(full["sun_energy"]), clear])
	var half: float = float(Astro.light_state(sun, Vector3.DOWN, 0.5, 0.5, 1.0)["sun_energy"])
	check(half > clear * 0.55 and half < clear * 0.85, "half cover: most of the beam still through (%.2f)" % (half / clear))
	var prev: float = clear
	var max_step: float = 0.0
	for i: int in range(1, 21):
		var e: float = float(Astro.light_state(sun, Vector3.DOWN, 0.5, i / 20.0, 1.0)["sun_energy"])
		check(e <= prev + 1e-6, "direct beam never rises with more cloud (cover %.2f)" % (i / 20.0))
		max_step = maxf(max_step, prev - e)
		prev = e
	check(max_step < clear * 0.15, "smooth through partial cloud (largest 5 %% step %.2f of clear)" % (max_step / clear))
	# Diffuse light carries the scene: about 0.83 of the clear-sky diffuse
	# under full overcast, more under broken cloud; total ~1/4 of clear.
	check_near(Astro.cloud_diffuse(1.0), 0.833, 0.01, "overcast diffuse")
	check(Astro.cloud_diffuse(0.6) > 1.0, "broken cloud brightens the diffuse term")
	check_near(Astro.cloud_global(1.0), 0.25, 1e-6, "overcast global irradiance a quarter of clear")
	# Moonlight goes the same way: no hard moon shadows under overcast.
	var moon_up: Vector3 = Vector3(0.1, 0.9, 0.1).normalized()
	var midnight: Vector3 = Astro.sun_direction(0.0, 172.0, 45.0)
	var moon_clear: float = float(Astro.light_state(midnight, moon_up, 0.5, 0.0, 1.0)["moon_energy"])
	var moon_over: float = float(Astro.light_state(midnight, moon_up, 0.5, 1.0, 1.0)["moon_energy"])
	check(moon_over < moon_clear * 0.02, "overcast night: no direct moonlight")


func test_env_system_overcast_softens_and_removes_sun_shadows() -> void:
	var env := EnvSystem.new()
	env.smoothing_s = 0.0
	add(env)
	var s := EnvState.new()
	s.time_of_day_h = 11.0
	s.day_of_year = 172.0
	s.sun_dir = Astro.sun_direction(11.0, 172.0, 45.0)
	s.humidity = 0.6
	s.cloud_cover = 0.0
	env.snap_state(s)
	var clear_e: float = env.sun.light_energy
	check(env.sun.visible and clear_e > 2.0, "clear noon: strong sun")
	check_near(env.sun.light_angular_distance, EnvSystem.SUN_ANGULAR_DEG, 1e-4, "clear: penumbra of the solar disc")
	s.cloud_cover = 0.5
	env.snap_state(s)
	var half_e: float = env.sun.light_energy
	var half_ang: float = env.sun.light_angular_distance
	check(half_e < clear_e and half_e > clear_e * 0.5, "half cover: dimmer, still direct")
	check(half_ang > EnvSystem.SUN_ANGULAR_DEG and half_ang < EnvSystem.OVERCAST_ANGULAR_DEG, "half cover: softer shadows")
	s.cloud_cover = 1.0
	env.snap_state(s)
	check(env.sun.light_energy < clear_e * 0.02, "overcast: direct sun ~0 (%.3f)" % env.sun.light_energy)
	check_near(env.sun.light_angular_distance, EnvSystem.OVERCAST_ANGULAR_DEG, 1e-4, "overcast: widest penumbra")
	check(env.environment.ambient_light_sky_contribution > 0.99 and env.environment.ambient_light_energy >= 1.0, "overcast: the sky ambient carries the scene")


func test_env_system_applies_state() -> void:
	var env := EnvSystem.new()
	env.smoothing_s = 0.0
	add(env)
	var s := EnvState.new()
	s.time_of_day_h = 12.0
	s.day_of_year = 172.0
	s.sun_dir = Astro.sun_direction(12.0, 172.0, 45.0)
	s.wind = Vector3(4, 0, -2)
	s.wetness = 0.7
	s.snow_depth_m = 0.04
	s.rain = 0.5
	env.snap_state(s)
	# DirectionalLight3D shines along -Z: its -Z must equal -sun_dir.
	var light_dir: Vector3 = -env.sun.global_basis.z
	check_vec_near(light_dir, -s.sun_dir, 1e-3, "sun light points from the sun")
	check(env.sun.visible, "sun visible at noon")
	check(not env.moon.shadow_enabled, "moon casts no shadow by day")
	check_near(env.environment.ambient_light_sky_contribution, 1.0, 1e-5, "day: ambient from the sky only")
	check_vec_near(env.last_globals[&"ur_wind"], s.wind, 1e-5, "wind global")
	check_near(float(env.last_globals[&"ur_wetness"]), 0.7, 1e-5, "wetness global")
	check_near(float(env.last_globals[&"ur_snow_cover"]), 0.5, 1e-5, "snow cover global (4 cm / 8 cm)")
	check(env.rain.visible, "rain particles on")
	check(not env.snow.visible, "no snow particles")
	s.time_of_day_h = 0.5
	s.sun_dir = Astro.sun_direction(0.5, 172.0, 45.0)
	s.rain = 0.0
	env.snap_state(s)
	check(not env.sun.visible, "sun off at night")
	check(not env.rain.visible, "rain off")
	# Night floor (starlight / airglow): a small fixed ambient term so a
	# moonless night is not pure black away from street lights.
	check_near(env.environment.ambient_light_sky_contribution, 1.0 - EnvSystem.NIGHT_FLOOR, 1e-3, "night: ambient floor mixed in")
	check(env.environment.ambient_light_color.is_equal_approx(EnvSystem.NIGHT_FLOOR_COLOR), "night floor colour")


func test_crossing_aerial_perspective_tracks_elevation() -> void:
	var cam := Camera3D.new()
	add(cam)
	cam.make_current()
	var env := EnvSystem.new()
	add(env)
	var s := EnvState.new()
	s.sun_dir = Astro.sun_direction(12.0, 172.0, 45.0)
	s.cloud_cover = 0.05
	s.humidity = 0.5
	env.snap_state(s)
	var e: Environment = env.environment
	var base_haze: float = e.fog_density
	var base_ambient: float = e.ambient_light_energy
	var base_sky: float = e.fog_aerial_perspective
	check_near(base_haze, 0.000070, 1e-8, "other worlds retain their clear preset")
	env.highland_crossing = true
	e.volumetric_fog_enabled = false
	env.snap_state(s)
	var valley: float = e.fog_density
	check(e.fog_enabled and e.fog_mode == Environment.FOG_MODE_EXPONENTIAL, "distance haze enabled")
	check(not e.volumetric_fog_enabled, "respects the volumetric setting")
	check(exp(-valley * 50.0) > 0.99, "street detail retains contrast")
	check_near(exp(-valley * 20000.0), 0.02, 0.002, "clear visibility is about 20 km")
	check(e.fog_aerial_perspective > base_sky, "distant ridges take on more sky colour")
	check(e.ambient_light_energy > base_ambient and e.ambient_light_energy < 1.25, "modest clear-sky fill")
	cam.position.y = Astro.H_M
	env.snap_state(s)
	check_near(e.fog_density - base_haze, (valley - base_haze) * exp(-1.0), 1e-8, "thinner aerosol layer on high ground")


func test_crossing_shadow_taper_tracks_tree_ranges() -> void:
	var env := EnvSystem.new()
	add(env)
	var s := EnvState.new()
	s.sun_dir = Astro.sun_direction(12.0, 172.0, 45.0)
	s.cloud_cover = 0.05
	env.highland_crossing = true
	for ranges: Vector2 in [Vector2(30, 90), Vector2(60, 200), Vector2(120, 400)]:
		env._tree_ranges = ranges
		env.snap_state(s)
		var shade: Vector3 = env.last_globals[&"ur_forest_light"]
		check_eq(shade.x, ranges.x, "near shadows stay at full width")
		check(shade.y > ranges.x and shade.y <= ranges.y * 0.94, "hulls taper before the cell drops")
		check(shade.z > 0.0 and shade.z < 0.15, "bounded canopy bounce")
	env.highland_crossing = false
	env.snap_state(s)
	check_eq(env.last_globals[&"ur_forest_light"], Vector3.ZERO, "ordinary worlds keep the original shadows")


func test_crossing_keeps_weather_and_night_lighting() -> void:
	var env := EnvSystem.new()
	add(env)
	var e: Environment = env.environment
	for condition: String in ["night", "rain", "snow", "fog", "overcast"]:
		var s := EnvState.new()
		s.time_of_day_h = 0.0 if condition == "night" else 12.0
		s.sun_dir = Astro.sun_direction(s.time_of_day_h, 172.0, 45.0)
		s.cloud_cover = 0.95 if condition == "overcast" else 0.05
		s.rain = 1.0 if condition == "rain" else 0.0
		s.snow = 1.0 if condition == "snow" else 0.0
		s.fog = 0.9 if condition == "fog" else 0.0
		env.highland_crossing = false
		env.snap_state(s)
		var density: float = e.fog_density
		var sky: float = e.fog_aerial_perspective
		var ambient: float = e.ambient_light_energy
		env.highland_crossing = true
		env.snap_state(s)
		var shade: Vector3 = env.last_globals[&"ur_forest_light"]
		check_near(shade.z, 0.0, 1e-6, condition + " no daylight bounce")
		check_near(e.fog_density, density, 1e-8, condition + " density unchanged")
		check_near(e.fog_aerial_perspective, sky, 1e-6, condition + " sky blend unchanged")
		check_near(e.ambient_light_energy, ambient, 1e-6, condition + " ambient unchanged")


func test_env_state_protocol_round_trip() -> void:
	var s := EnvState.new()
	s.sim_time_s = 123456.789
	s.time_of_day_h = 17.25
	s.day_of_year = 200.0
	s.sun_dir = Vector3(0.1, 0.2, -0.97).normalized()
	s.wind = Vector3(3, 0, -1)
	s.temperature_c = -3.5
	s.humidity = 0.81
	s.cloud_cover = 0.6
	s.rain = 0.2
	s.snow = 0.3
	s.fog = 0.1
	s.wetness = 0.4
	s.snow_depth_m = 0.12
	s.lightning = 0.05
	var b: PackedByteArray = s.encode_payload()
	check_eq(b.size(), EnvState.PAYLOAD_SIZE, "payload size per protocol (76 bytes)")
	var d: EnvState = EnvState.decode_payload(b)
	check(d != null, "decodes")
	check_near(d.sim_time_s, s.sim_time_s, 1e-9, "f64 sim time")
	check_near(d.temperature_c, s.temperature_c, 1e-5, "temperature")
	check_vec_near(d.sun_dir, s.sun_dir, 1e-6, "sun dir")
	check_near(d.lightning, s.lightning, 1e-6, "last field")
	check(EnvState.decode_payload(b.slice(0, 40)) == null, "short buffer rejected")


func test_env_driver_controls() -> void:
	var drv := EnvDriver.new()
	add(drv)
	drv.env_control({"set_time_of_day_h": 6.0, "set_day_of_year": 80.0, "weather": "storm"})
	check_near(drv.state.time_of_day_h, 6.0, 1e-6, "time set")
	drv.weather_blend_s = 0.001
	drv.advance(0.1)
	check(drv.state.rain > 0.9 and drv.state.lightning > 0.5, "storm preset applied")
	drv.env_control({"time_scale": 100.0})
	var t0: float = drv.state.time_of_day_h
	drv.advance(36.0) # 36 s real at 100x = 1 h
	check_near(drv.state.time_of_day_h - t0, 1.0, 1e-3, "fast forward 100x")
	drv.env_control({"time_scale": 0.25})
	check_near(Engine.time_scale, 0.25, 1e-6, "slow motion scales the engine")
	drv.env_control({"paused": true, "time_scale": 1.0})
	var t1: float = drv.state.time_of_day_h
	drv.advance(10.0)
	check_eq(drv.state.time_of_day_h, t1, "paused time does not advance")
	check_near(Engine.time_scale, 1.0, 1e-6, "engine back to real time")
	drv.env_control({"weather": {"snow_depth_m": 0.2}})
	drv.advance(1.0)
	check_near(drv.state.snow_depth_m, 0.2, 0.01, "weather override dictionary")


## Lightning flash and thunder come from the same core strike: an EnvState
## push with lightning = km starts exactly one flash at once and schedules
## exactly one thunder roll km / 0.343 s later; pushes without a strike (even
## in a full storm) never flash. Old behaviour: the flash was drawn at random
## from a timer whenever lightning > 0 and was unrelated to the thunder.
func test_lightning_flash_and_thunder_share_the_strike() -> void:
	var env := EnvSystem.new()
	env.strikes_from_state = true
	add(env)
	var audio := AudioSystem.new()
	add(audio)
	env.lightning_strike.connect(audio.on_strike)
	var strikes: Array = []
	env.lightning_strike.connect(func(km: float, strength: float) -> void: strikes.append([km, strength, Time.get_ticks_msec()]))
	var s := EnvState.new()
	s.cloud_cover = 1.0
	s.rain = 1.0
	s.time_of_day_h = 23.0
	s.sun_dir = Vector3(0.3, -0.8, 0.2).normalized()
	env.snap_state(s)
	# A storm without strikes in the pushes: 2 s of 4 Hz pushes, no flash.
	var max_flash: float = 0.0
	for i: int in 120:
		if i % 15 == 0:
			s.sim_time_s += 0.25
			env.apply_state(s)
		await tree.process_frame
		max_flash = maxf(max_flash, env.flash_value())
	check_eq(strikes.size(), 0, "no strike pushed -> no strike event")
	check_eq(max_flash, 0.0, "no flash without a strike")
	check_eq(audio.thunder.pending(), 0, "no thunder without a strike")
	# One push carrying a strike 3 km away, then pushes without.
	s.lightning = 3.0
	var t_push: float = Time.get_ticks_msec() * 0.001
	env.apply_state(s)
	s.lightning = 0.0
	await tree.process_frame
	check_eq(strikes.size(), 1, "one strike event per strike push")
	check(env.flash_value() > 0.1, "flash starts at once (%.2f)" % env.flash_value())
	check_eq(audio.thunder.pending(), 1, "one thunder roll scheduled by the same event")
	check_near(audio.last_strike_due_s - t_push, 3.0 / 0.343, 0.2, "thunder due km / 0.343 s after the flash")
	# 1.5 s of 4 Hz pushes without a strike (the flash lasts 0.8 s of frame
	# time; wall-clock based so a fast headless frame rate cannot cut it short).
	var flashing_frames: int = 0
	var t_end: int = Time.get_ticks_msec() + 1500
	var t_next_push: int = 0
	while Time.get_ticks_msec() < t_end:
		if Time.get_ticks_msec() >= t_next_push:
			t_next_push = Time.get_ticks_msec() + 250
			s.sim_time_s += 0.25
			env.apply_state(s)
		await tree.process_frame
		if env.flash_value() > 0.01:
			flashing_frames += 1
	check_eq(strikes.size(), 1, "later pushes without a strike add none")
	check(env.flash_value() == 0.0, "the flash has ended")
	check(flashing_frames > 0, "flash visible for a while after the strike")
	# Nearer strikes flash brighter.
	s.lightning = 0.5
	env.apply_state(s)
	s.lightning = 12.0
	env.apply_state(s)
	check_eq(strikes.size(), 3, "two more strikes")
	check(float(strikes[1][1]) > float(strikes[2][1]), "0.5 km brighter than 12 km")


func test_shadow_filter_on_low_tap_budgets() -> void:
	var settings: Node = tree.root.get_node("Settings")
	var old: Dictionary = settings.values.duplicate()
	var env := EnvSystem.new()
	add(env)
	var state := EnvState.new()
	for preset: int in [settings.Preset.LOW, settings.Preset.LAPTOP]:
		settings.apply_preset(preset)
		state.cloud_cover = 0.0
		env.snap_state(state)
		check_eq(env.sun.light_angular_distance, 0.0, "filtered sun shadows without a sparse blocker search")
		check_eq(env.moon.light_angular_distance, 0.0, "filtered moon shadows on the same budget")
		var clear: float = env.sun.shadow_blur
		state.cloud_cover = 0.74
		env.snap_state(state)
		check(env.sun.shadow_blur > clear, "cloud cover still softens shadows")
	settings.apply_preset(settings.Preset.HIGH)
	env.snap_state(state)
	check(env.sun.light_angular_distance > EnvSystem.SUN_ANGULAR_DEG and env.moon.light_angular_distance > 0.0, "large filters restore angular lighting")
	check_eq(env.sun.shadow_blur, 1.0, "no residual blur after a live change")
	settings.values = old
	settings.apply()


func test_cloud_jitter_follows_reconstruction() -> void:
	var settings: Node = tree.root.get_node("Settings")
	var old: Dictionary = settings.values.duplicate()
	var env := EnvSystem.new()
	add(env)
	settings.apply_preset(settings.Preset.LOW)
	check_eq(env.sky_material.get_shader_parameter("temporal_clouds"), false, "no rotating noise on FSR1")
	check_near(env.sky_material.get_shader_parameter("cloud_jitter_span"), 0.04, 1e-5, "static dither limited to four percent of a step")
	settings.apply_preset(settings.Preset.LAPTOP)
	check(env.sky_material.get_shader_parameter("cloud_jitter_span") <= 0.5, "long steps limit sample variance")
	settings.apply_preset(settings.Preset.ULTRA)
	check_eq(env.sky_material.get_shader_parameter("temporal_clouds"), true, "TAA integrates moving cloud samples")
	check_near(env.sky_material.get_shader_parameter("cloud_jitter_span"), 1.0, 1e-5, "full sampling on short steps with TAA")
	settings.values = old
	settings.apply()
