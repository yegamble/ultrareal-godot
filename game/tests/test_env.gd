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
