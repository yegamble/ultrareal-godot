class_name EnvSystem
extends Node3D
## Presents an [EnvState]: sky, sun/moon lights, fog, precipitation, lightning
## and the global shader parameters every material consumes.
##
## Feed it with [method apply_state] (from [EnvDriver] locally, from the sim
## client's EnvState pushes later). Pushes may arrive at ~4 Hz: the system
## smooths towards the latest target every frame and snaps on large jumps.

## One lightning strike [param km] away: the flash starts now (light is
## instant); listeners schedule its thunder from the same event (AudioSystem:
## km / 0.343 s later). [param strength] 0..1 is the flash brightness.
signal lightning_strike(km: float, strength: float)

const SKY_SHADER: Shader = preload("res://env/sky.gdshader")
const PRECIP_SHADER: Shader = preload("res://env/precipitation.gdshader")
const PRECIP_DRAW_SHADER: Shader = preload("res://env/precip_draw.gdshader")

## Observer latitude; only used for the moon and the star field (the sun
## direction comes from the EnvState itself).
@export var latitude_deg: float = 45.0
## Seconds for the smoothed state to cover ~63% of the distance to a new target.
@export var smoothing_s: float = 0.35
## Share of the ambient taken from [constant NIGHT_FLOOR_COLOR] at full night.
const NIGHT_FLOOR: float = 0.03
const NIGHT_FLOOR_COLOR := Color(0.30, 0.36, 0.50)
## Angular diameter of the sun's disc (degrees): the shadow penumbra in a clear sky.
const SUN_ANGULAR_DEG: float = 0.53
## Effective source angle (degrees) behind thick broken cloud (the aureole).
const OVERCAST_ANGULAR_DEG: float = 3.0
## Seed for lightning timing (deterministic flashes for tests/benchmarks).
@export var lightning_seed: int = 1
## Lightning semantics of EnvState.lightning. true (the core, PROTOCOL
## EnvState): the distance in km of a strike since the previous push, 0 = none;
## every push with a strike is one [method strike]. false (the local
## EnvDriver): a storm intensity 0..1 from which strikes are drawn here.
var strikes_from_state: bool = false
## Highland Crossing has sight lines spanning several kilometres.
var highland_crossing: bool = false
var _tree_ranges := Vector2(60.0, 200.0)
var stat_strikes: int = 0
var last_strike_km: float = 0.0

var target: EnvState = EnvState.new()
var current: EnvState = EnvState.new()
var light: Dictionary = {}
var moon_dir: Vector3 = Vector3.DOWN

var world_env: WorldEnvironment
var environment: Environment
var camera_attributes: CameraAttributesPractical
var sky_material: ShaderMaterial
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var lightning_light: DirectionalLight3D
var rain: GPUParticles3D
var snow: GPUParticles3D

var _wind_offset: Vector2 = Vector2.ZERO
## Last values pushed to the global shader parameters (introspection / tests;
## the dummy renderer used headless does not store globals).
var last_globals: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _next_strike_s: float = 3.0
var _flash_t: float = -1.0
var _flash_strength: float = 0.0
var _flash_value: float = 0.0
var _has_state: bool = false
var _settings: Node
var _filtered_shadows: bool = false


func _ready() -> void:
	_rng.seed = lightning_seed
	_build()
	_settings = get_node_or_null("/root/Settings")
	if _settings != null:
		_settings.changed.connect(_on_settings_changed)
		_on_settings_changed()
	_apply_visuals(0.0)


# --- public API ----------------------------------------------------------------

## Sets the environment target. The struct is copied; callers may reuse theirs.
func apply_state(state: EnvState) -> void:
	var big_jump: bool = not _has_state \
		or absf(state.sim_time_s - target.sim_time_s) > 600.0 \
		or state.sun_dir.angle_to(current.sun_dir) > 0.35
	target.copy_from(state)
	if big_jump:
		current.copy_from(state)
	_has_state = true
	_strike_from(state)


## Immediately snaps the presented state (no smoothing), e.g. after a load.
func snap_state(state: EnvState) -> void:
	target.copy_from(state)
	current.copy_from(state)
	_has_state = true
	_strike_from(state)
	_apply_visuals(0.0)


func _strike_from(state: EnvState) -> void:
	if strikes_from_state and state.lightning > 0.0:
		strike(state.lightning)


## A lightning strike [param km] away: starts the flash (brighter when near)
## and emits [signal lightning_strike] so the thunder comes from the same event.
func strike(km: float) -> void:
	var strength: float = clampf(1.15 - km / 15.0, 0.25, 1.0)
	_flash_t = 0.0
	_flash_strength = strength
	var yaw: float = _rng.randf() * TAU
	if lightning_light != null:
		_orient(lightning_light, Vector3(cos(yaw) * 0.5, 1.0, sin(yaw) * 0.5).normalized())
	stat_strikes += 1
	last_strike_km = km
	lightning_strike.emit(km, strength)


## Current flash brightness 0..1 (0 = no flash).
func flash_value() -> float:
	return _flash_value


func get_sun() -> DirectionalLight3D:
	return sun


# --- internals -----------------------------------------------------------------

func _build() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	sky_material.set_shader_parameter("weather_map", NoiseLib.weather())
	sky_material.set_shader_parameter("cloud_noise", NoiseLib.volume())
	# the same textures for cloud shadows on the ground (weather_inc.gdshaderinc)
	RenderingServer.global_shader_parameter_set(&"ur_weather_tex", NoiseLib.weather())
	RenderingServer.global_shader_parameter_set(&"ur_cloud_noise", NoiseLib.volume())
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_sky_contribution = 1.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_white = 6.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.2
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.ssao_radius = 1.2
	environment.ssao_intensity = 1.6
	environment.ssao_power = 1.5
	environment.ssil_radius = 6.0
	environment.ssil_intensity = 0.8
	environment.ssr_fade_in = 0.15
	environment.ssr_fade_out = 2.0
	environment.ssr_depth_tolerance = 0.25
	environment.sdfgi_use_occlusion = true
	environment.sdfgi_cascades = 5
	environment.sdfgi_min_cell_size = 0.2
	environment.sdfgi_energy = 0.9
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	environment.fog_aerial_perspective = 0.7
	environment.fog_sun_scatter = 0.15
	environment.fog_sky_affect = 0.0
	environment.volumetric_fog_anisotropy = 0.55
	environment.volumetric_fog_length = 160.0
	environment.volumetric_fog_ambient_inject = 0.35
	environment.volumetric_fog_sky_affect = 0.0
	environment.volumetric_fog_detail_spread = 1.6
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.12

	camera_attributes = CameraAttributesPractical.new()
	camera_attributes.auto_exposure_enabled = true
	camera_attributes.auto_exposure_scale = 0.26
	camera_attributes.auto_exposure_speed = 1.2
	camera_attributes.auto_exposure_min_sensitivity = 40.0
	camera_attributes.auto_exposure_max_sensitivity = 1200.0

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = environment
	world_env.camera_attributes = camera_attributes
	add_child(world_env)

	sun = _make_light("Sun", true)
	sun.light_angular_distance = SUN_ANGULAR_DEG
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	moon = _make_light("Moon", false)
	moon.light_angular_distance = 0.52
	lightning_light = _make_light("Lightning", false)
	lightning_light.light_color = Color(0.78, 0.84, 1.0)
	lightning_light.visible = false

	rain = _make_precip("Rain", false)
	snow = _make_precip("Snow", true)


func _make_light(n: String, shadows: bool) -> DirectionalLight3D:
	var l := DirectionalLight3D.new()
	l.name = n
	l.shadow_enabled = shadows
	l.light_bake_mode = Light3D.BAKE_DYNAMIC
	l.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY # the sky shader draws discs itself
	add_child(l)
	return l


func _make_precip(n: String, is_snow: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = n
	var pm := ShaderMaterial.new()
	pm.shader = PRECIP_SHADER
	pm.set_shader_parameter("fall_speed", 1.1 if is_snow else 8.5)
	pm.set_shader_parameter("flutter", 0.45 if is_snow else 0.0)
	pm.set_shader_parameter("wind_coupling", 0.9 if is_snow else 1.0)
	pm.set_shader_parameter("box_extents", Vector3(16, 10, 16) if is_snow else Vector3(18, 12, 18))
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.03, 0.03) if is_snow else Vector2(0.012, 0.5)
	var dm := ShaderMaterial.new()
	dm.shader = PRECIP_DRAW_SHADER
	dm.set_shader_parameter("is_snow", is_snow)
	quad.material = dm
	p.draw_pass_1 = quad
	p.local_coords = false
	p.lifetime = 600.0
	p.explosiveness = 1.0
	p.one_shot = false
	p.fixed_fps = 0
	p.interpolate = false
	p.visibility_aabb = AABB(Vector3(-40, -30, -40), Vector3(80, 60, 80))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD if is_snow else GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	p.amount = 8000
	p.emitting = false
	p.visible = false
	add_child(p)
	return p


func _on_settings_changed() -> void:
	if _settings == null:
		return
	_settings.apply_to_environment(environment)
	_settings.apply_to_camera_attributes(camera_attributes)
	_settings.apply_to_sun(sun)
	_tree_ranges = Vector2(_settings.get_f("veg_lod0"), _settings.get_f("veg_lod1"))
	# At the two lowest tap counts PCSS breaks the shade of a tree
	# into isolated bright pixels. Use regular filtered depth comparisons
	# on those settings, also avoiding the PCSS blocker search.
	_filtered_shadows = _settings.get_i("shadow_filter") <= 1
	moon.light_angular_distance = 0.0 if _filtered_shadows else 0.52
	var steps: int = _settings.get_i("cloud_steps")
	sky_material.set_shader_parameter("cloud_steps", steps)
	var up: int = _settings.effective_upscaler()
	var temporal: bool = up in [_settings.Upscaler.NATIVE_TAA, _settings.Upscaler.FSR2, _settings.Upscaler.METALFX_TEMPORAL]
	sky_material.set_shader_parameter("temporal_clouds", temporal)
	# Limit variance on long steps. A spatial upscaler has no history to
	# combine the samples that straddle a thin cloud.
	sky_material.set_shader_parameter("cloud_jitter_span", minf(1.0, steps / 16.0) if temporal else 0.04)
	var n: int = int(_settings.get_i("precip_particles"))
	if rain.amount != n:
		rain.amount = n
		snow.amount = n / 2
	var vol: bool = _settings.get_b("volumetric_fog")
	environment.volumetric_fog_length = 96.0 if _settings.get_i("fog_volume_size") <= 64 else 192.0
	environment.volumetric_fog_enabled = vol


func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"env_system.proc", t0)


func _process_body(delta: float) -> void:
	if not _has_state:
		return
	_apply_visuals(delta)


func _smooth_toward(delta: float) -> void:
	var k: float = 1.0 if smoothing_s <= 0.0 else 1.0 - exp(-delta / smoothing_s)
	var c := current
	var t := target
	c.sim_time_s = t.sim_time_s
	c.time_of_day_h = t.time_of_day_h
	c.day_of_year = t.day_of_year
	c.sun_dir = c.sun_dir.slerp(t.sun_dir, k).normalized() if c.sun_dir.angle_to(t.sun_dir) > 1e-5 else t.sun_dir
	c.wind = c.wind.lerp(t.wind, k)
	c.temperature_c = lerpf(c.temperature_c, t.temperature_c, k)
	c.humidity = lerpf(c.humidity, t.humidity, k)
	c.cloud_cover = lerpf(c.cloud_cover, t.cloud_cover, k)
	c.rain = lerpf(c.rain, t.rain, k)
	c.snow = lerpf(c.snow, t.snow, k)
	c.fog = lerpf(c.fog, t.fog, k)
	c.wetness = lerpf(c.wetness, t.wetness, k)
	c.snow_depth_m = lerpf(c.snow_depth_m, t.snow_depth_m, k)
	c.lightning = t.lightning


func _apply_visuals(delta: float) -> void:
	_smooth_toward(delta)
	var s := current
	moon_dir = Astro.moon_direction(s.time_of_day_h, s.day_of_year, latitude_deg)
	var phase: float = Astro.moon_phase(s.day_of_year, s.time_of_day_h)
	var turbidity: float = 1.0 + 2.5 * s.humidity * s.humidity + 3.0 * s.fog
	light = Astro.light_state(s.sun_dir, moon_dir, phase, s.cloud_cover, turbidity)

	# Lights. DirectionalLight3D shines along its -Z.
	_orient(sun, s.sun_dir)
	_orient(moon, moon_dir)
	sun.light_color = light["sun_color"]
	sun.light_energy = light["sun_energy"]
	sun.visible = light["sun_visible"]
	# Thin and broken cloud forward-scatters the beam into a bright aureole
	# around the disc, so the effective source widens and shadows soften
	# (penumbra ~ source angle) as the direct beam fades out.
	var soft: float = smoothstep(0.2, 0.9, s.cloud_cover)
	sun.light_angular_distance = 0.0 if _filtered_shadows else lerpf(SUN_ANGULAR_DEG, OVERCAST_ANGULAR_DEG, soft)
	sun.shadow_blur = lerpf(1.0, 2.5, soft) if _filtered_shadows else 1.0
	moon.light_color = light["moon_color"]
	moon.light_energy = light["moon_energy"]
	moon.visible = light["moon_visible"]
	moon.shadow_enabled = moon.visible and not sun.visible
	_update_lightning(delta, s)

	# Sky.
	var t_sun: Color = Astro.transmittance(s.sun_dir, turbidity)
	sky_material.set_shader_parameter("sun_dir", s.sun_dir)
	sky_material.set_shader_parameter("moon_dir", moon_dir)
	sky_material.set_shader_parameter("sun_tint", Vector3(t_sun.r, t_sun.g, t_sun.b))
	sky_material.set_shader_parameter("moon_intensity", 0.06 * float(light["moon_illumination"]))
	sky_material.set_shader_parameter("moon_phase", phase)
	sky_material.set_shader_parameter("turbidity", turbidity)
	sky_material.set_shader_parameter("star_rotation", Astro.sky_rotation(s.time_of_day_h, s.day_of_year, latitude_deg))
	sky_material.set_shader_parameter("star_brightness", 1.0 - s.cloud_cover * 0.5)
	var cloud_t: float = float(Time.get_ticks_msec()) * 0.001
	sky_material.set_shader_parameter("time_s", cloud_t)
	_set_global(&"ur_cloud_time", cloud_t)
	sky_material.set_shader_parameter("ur_cloud_cover", s.cloud_cover)
	sky_material.set_shader_parameter("ur_wind_offset", _wind_offset)
	sky_material.set_shader_parameter("ur_lightning", _flash_value)
	sky_material.set_shader_parameter("cloud_density", lerpf(0.02, 0.06, s.cloud_cover) * (1.0 + s.rain))

	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var clear_light: float = 0.0
	var valley_haze: float = 0.0
	if highland_crossing:
		# The direct beam fades under cloud and at dusk. Leave dense mist
		# and precipitation to the weather terms below.
		clear_light = smoothstep(0.2, 2.5, sun.light_energy) * (1.0 - smoothstep(0.0, 0.12, s.fog))
		clear_light *= (1.0 - s.rain) * (1.0 - s.snow)
		# At clear preset humidity (0.5) the base haze is 0.000070/m.
		# Bring it to -ln(0.02)/20 km at sea level, then thin the extra
		# aerosol layer with the same scale height as the sky. Rebases
		# shift only XZ, so eye Y remains elevation above sea level.
		var elevation: float = maxf(cam.global_position.y, 0.0) if cam != null else 0.0
		valley_haze = 0.000126 * clear_light * exp(-elevation / Astro.H_M)

	# Ambient: overcast skies are flatter; night keeps a tiny floor so the
	# scene is not pitch black (auto exposure lifts it).
	var night: float = light["night"]
	# A little extra diffuse sky light keeps shaded foliage legible in full sun.
	environment.ambient_light_energy = lerpf(1.0, 1.25, s.cloud_cover) + 0.16 * clear_light
	# Night floor (starlight + airglow): a moonless sky is nearly black, so
	# its sky ambient alone left gardens away from street lights pure black
	# (capture luma p10 0.1 / 255). A small blue-grey ambient term, about a
	# fifth of full-moon light, keeps shapes readable at new moon; the moon
	# still clearly brightens a full-moon night.
	environment.ambient_light_color = NIGHT_FLOOR_COLOR
	environment.ambient_light_sky_contribution = 1.0 - NIGHT_FLOOR * night
	environment.background_energy_multiplier = 1.0

	# Fog: exponential haze for aerial perspective + volumetric fog for mist.
	var haze: float = 0.00004 + 0.00012 * s.humidity * s.humidity + 0.00025 * s.rain
	environment.fog_density = haze + valley_haze + 0.05 * s.fog * s.fog
	# Sample more of the directional sky towards the sun and the horizon.
	environment.fog_aerial_perspective = lerpf(0.7, 0.9, clear_light)
	environment.fog_sky_affect = clampf(s.fog * 1.2, 0.0, 1.0)
	var fog_col: Color = Color(0.55, 0.62, 0.72).lerp(Color(0.7, 0.72, 0.75), s.cloud_cover)
	var day: float = clampf(float(light["sun_energy"]) / 3.0 + float(light["twilight"]) * 0.2, 0.0, 1.0)
	environment.fog_light_color = fog_col * maxf(day, 0.02)
	environment.fog_light_energy = 1.0
	environment.volumetric_fog_density = 0.0005 * s.humidity + 0.035 * s.fog + 0.006 * s.rain
	environment.volumetric_fog_albedo = Color(0.9, 0.92, 0.95)

	# Precipitation follows the active camera.
	_update_precip(rain, s.rain, s, cam)
	_update_precip(snow, s.snow, s, cam)

	# Global shader parameters consumed by materials.
	_wind_offset += Vector2(s.wind.x, s.wind.z) * delta
	if _wind_offset.length() > 1.0e6:
		_wind_offset = Vector2.ZERO
	_set_global(&"ur_wind", s.wind)
	_set_global(&"ur_wind_offset", _wind_offset)
	_set_global(&"ur_wetness", clampf(s.wetness, 0.0, 1.0))
	_set_global(&"ur_snow_cover", clampf(s.snow_depth_m / 0.08, 0.0, 1.0))
	_set_global(&"ur_rain", s.rain)
	_set_global(&"ur_temperature_c", s.temperature_c)
	var sea: Vector3 = seasons(s.day_of_year, s.temperature_c, s.humidity, latitude_deg)
	_set_global(&"ur_leaf", sea.x)
	_set_global(&"ur_autumn", sea.y)
	_set_global(&"ur_grass_dry", sea.z)
	_set_global(&"ur_cloud_cover", s.cloud_cover)
	_set_global(&"ur_humidity", s.humidity)
	_set_global(&"ur_fog", s.fog)
	_set_global(&"ur_lightning", _flash_value)
	_set_global(&"ur_sun_dir", s.sun_dir)
	_set_global(&"ur_daylight", clampf(day + (1.0 - night) * 0.05, 0.0, 1.0))
	# Mid-distance trees cast from an opaque hull. Lose its footprint
	# gradually before the switch to non-casting distant crowns.
	var shade := Vector3.ZERO
	if highland_crossing:
		shade = Vector3(_tree_ranges.x, _tree_ranges.y * 0.94, 0.13 * clear_light)
	_set_global(&"ur_forest_light", shade)


func _exit_tree() -> void:
	if highland_crossing:
		RenderingServer.global_shader_parameter_set(&"ur_forest_light", Vector3.ZERO)


## Vegetation season state from the day of year (northern hemisphere,
## phenology shifted ~1.5 days per degree of latitude from 45 N; the tropics
## stay green), the air temperature and humidity:
## x = deciduous leaf cover (1 full .. 0 bare: bud burst Apr-May, leaf fall
## Oct-Nov), y = autumn colouring 0..1 (Sep-Nov), z = grass browning 0..1
## (winter dormancy, hot dry spells). Conifers ignore it.
static func seasons(doy: float, temp_c: float, humidity: float, lat_deg: float) -> Vector3:
	var shift: float = (lat_deg - 45.0) * 1.5   # later spring / earlier autumn up north
	var tropic: float = 1.0 - smoothstep(15.0, 28.0, lat_deg)
	var d: float = fposmod(doy, 365.0)
	var spring: float = smoothstep(100.0 + shift, 135.0 + shift, d)
	var fall: float = 1.0 - smoothstep(292.0 - shift, 322.0 - shift, d)
	var leaf: float = spring * fall
	var autumn: float = smoothstep(248.0 - shift, 285.0 - shift, d) * (1.0 - smoothstep(322.0 - shift, 335.0 - shift, d))
	# a hard frost colours early
	autumn = maxf(autumn, (1.0 - smoothstep(-2.0, 4.0, temp_c)) * smoothstep(220.0, 260.0, d) * leaf)
	var dormant: float = 1.0 - smoothstep(80.0 + shift, 125.0 + shift, d) + smoothstep(305.0 - shift, 340.0 - shift, d)
	var drought: float = smoothstep(25.0, 33.0, temp_c) * (1.0 - smoothstep(0.35, 0.7, humidity))
	var dry: float = clampf(maxf(dormant * 0.7, drought), 0.0, 1.0)
	leaf = lerpf(leaf, 1.0, tropic)
	autumn *= 1.0 - tropic
	dry *= lerpf(1.0, 0.4, tropic)
	return Vector3(clampf(leaf, 0.0, 1.0), clampf(autumn, 0.0, 1.0), dry)


func _set_global(n: StringName, v: Variant) -> void:
	last_globals[n] = v
	RenderingServer.global_shader_parameter_set(n, v)


func _orient(l: DirectionalLight3D, towards: Vector3) -> void:
	var d: Vector3 = -towards.normalized()
	var up: Vector3 = Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD
	l.basis = Basis.looking_at(d, up)


func _update_precip(p: GPUParticles3D, amount: float, s: EnvState, cam: Camera3D) -> void:
	var on: bool = amount > 0.01
	if p.visible != on:
		p.visible = on
		p.emitting = on
	if not on:
		return
	if cam != null:
		p.global_position = cam.global_position + Vector3(s.wind.x, 0.0, s.wind.z) * 0.6
	var pm := p.process_material as ShaderMaterial
	pm.set_shader_parameter("intensity", clampf(amount, 0.0, 1.0))


func _update_lightning(delta: float, s: EnvState) -> void:
	if not strikes_from_state and s.lightning > 0.01:
		# Local storm intensity: draw strikes here (the core sends each strike).
		_next_strike_s -= delta
		if _next_strike_s <= 0.0:
			# Mean interval shrinks with activity: ~20 s at 0.1, ~3 s at 1.0.
			_next_strike_s = _rng.randf_range(0.5, 1.5) * lerpf(20.0, 3.0, clampf(s.lightning, 0.0, 1.0))
			strike(_rng.randf_range(0.5, 12.0) / clampf(s.lightning * 1.5, 0.3, 1.0))
	_flash_value = 0.0
	if _flash_t >= 0.0:
		_flash_t += delta
		# Return strokes: a few pulses over ~0.6 s.
		var t: float = _flash_t
		var env: float = exp(-t * 7.0) + 0.7 * exp(-pow((t - 0.18) * 30.0, 2.0)) + 0.5 * exp(-pow((t - 0.34) * 25.0, 2.0))
		_flash_value = clampf(env * _flash_strength, 0.0, 1.0)
		if _flash_t > 0.8:
			_flash_t = -1.0
	lightning_light.visible = _flash_value > 0.01
	lightning_light.light_energy = _flash_value * 4.0
