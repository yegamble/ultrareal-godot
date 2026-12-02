extends TestCase
## Environment presentation added for world quality: seasons (deciduous leaf
## cover, autumn colour, grass browning) as shader globals and per-species
## material flags, cloud shadow inputs shared with the sky, exposure ranges,
## precipitation occlusion wiring.


func test_seasons_by_day_of_year() -> void:
	var summer: Vector3 = EnvSystem.seasons(190.0, 22.0, 0.6, 45.0)
	var autumn: Vector3 = EnvSystem.seasons(290.0, 10.0, 0.7, 45.0)
	var winter: Vector3 = EnvSystem.seasons(20.0, -3.0, 0.8, 45.0)
	var spring: Vector3 = EnvSystem.seasons(150.0, 14.0, 0.6, 45.0)
	check_near(summer.x, 1.0, 1e-3, "summer: full leaves")
	check(summer.y < 0.05, "summer: no autumn colour (%.2f)" % summer.y)
	check(summer.z < 0.1, "summer (mild, humid): green grass (%.2f)" % summer.z)
	check(autumn.x > 0.5 and autumn.y > 0.8, "October: leaves still on, coloured (%s)" % str(autumn))
	check(winter.x < 0.02, "January: bare deciduous trees (%.2f)" % winter.x)
	check(winter.z > 0.5, "January: dormant grass (%.2f)" % winter.z)
	check(spring.x > 0.95 and spring.y < 0.05, "late May: new leaves (%s)" % str(spring))
	check(EnvSystem.seasons(340.0, 2.0, 0.8, 45.0).x < 0.02, "December: bare")
	# latitude shifts phenology; the tropics stay green
	check(EnvSystem.seasons(118.0, 10.0, 0.7, 60.0).x < EnvSystem.seasons(118.0, 10.0, 0.7, 40.0).x, "spring comes later up north")
	check_near(EnvSystem.seasons(20.0, 26.0, 0.8, 5.0).x, 1.0, 1e-3, "tropics: evergreen in January")
	# a hot dry spell browns grass in summer
	check(EnvSystem.seasons(200.0, 34.0, 0.2, 45.0).z > 0.8, "drought browns grass")


func test_env_system_sets_season_and_cloud_globals() -> void:
	var env := EnvSystem.new()
	env.smoothing_s = 0.0
	add(env)
	var s := EnvState.new()
	s.time_of_day_h = 12.0
	s.day_of_year = 15.0
	s.temperature_c = -2.0
	s.humidity = 0.8
	s.cloud_cover = 0.5
	s.sun_dir = Astro.sun_direction(12.0, 15.0, 45.0)
	env.snap_state(s)
	check(float(env.last_globals.get(&"ur_leaf", 1.0)) < 0.05, "winter leaf global")
	check(float(env.last_globals.get(&"ur_grass_dry", 0.0)) > 0.5, "winter grass global")
	check(env.last_globals.has(&"ur_cloud_time"), "cloud time shared with the sky")
	check_near(float(env.last_globals[&"ur_cloud_cover"]), 0.5, 1e-5, "cloud cover shared with the sky")
	check_near(float(env.sky_material.get_shader_parameter("time_s")), float(env.last_globals[&"ur_cloud_time"]), 1e-4, "sky and ground clouds use the same time")
	# exposure: bright days are not blown out, moonless nights are not lifted to day
	check(env.camera_attributes.auto_exposure_scale <= 0.3, "auto exposure scale")
	check(env.camera_attributes.auto_exposure_max_sensitivity <= 1600.0, "night exposure capped")


func test_deciduous_flag_per_species() -> void:
	var lib: Array[VegetationSpecies] = VegetationLibrary.create_default()
	for sp: VegetationSpecies in lib:
		var want: float = 1.0 if sp.kind == VegetationMeshGen.KIND_BROADLEAF or sp.kind == VegetationMeshGen.KIND_BUSH else 0.0
		check_near(float(sp.leaf_material.get_shader_parameter("deciduous")), want, 1e-6, "%s leaves seasonal=%d" % [sp.name, int(want)])
		if sp.impostor != null:
			# One impostor material for every species: the flag is per instance.
			check_eq(sp.impostor_deciduous, want > 0.5, "%s impostor seasonal" % sp.name)


func test_project_declares_world_quality_globals() -> void:
	for g: String in ["ur_shelter_tex", "ur_shelter_rect", "ur_weather_tex", "ur_cloud_noise", "ur_cloud_time", "ur_leaf", "ur_autumn", "ur_grass_dry"]:
		check(ProjectSettings.has_setting("shader_globals/" + g), "shader global %s declared" % g)
