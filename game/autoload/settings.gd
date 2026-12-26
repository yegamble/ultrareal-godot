extends Node
## Settings autoload: graphics quality presets, budgets and gameplay options.
##
## Every value lives in [member values] (a flat Dictionary of typed scalars) so
## presets, persistence and UI binding are uniform. [method apply] pushes the
## values into the viewport / RenderingServer / Engine; systems that own their
## own resources (EnvSystem's Environment, terrain, vegetation) listen to
## [signal changed] and read what they need (see [method apply_to_environment]).

signal changed

enum Preset { LOW, MEDIUM, HIGH, ULTRA, EXPERIMENTAL, CUSTOM, LAPTOP }
const PRESET_NAMES: PackedStringArray = ["Low", "Medium", "High", "Ultra", "Experimental", "Custom", "Laptop"]

## Global illumination: OFF = sky ambient only; SSIL = screen-space indirect
## light only (cheap); SDFGI = signed-distance-field GI (expensive, dynamic).
enum GIMode { OFF, SSIL, SDFGI }
const GI_NAMES: PackedStringArray = ["Off (sky ambient)", "SSIL (screen-space)", "SDFGI"]

## Upscaler / anti-aliasing path. TAA is native-resolution temporal AA.
enum Upscaler { NATIVE_TAA, FSR2, METALFX_TEMPORAL, FSR1, NATIVE_NO_AA }
const UPSCALER_NAMES: PackedStringArray = ["Native + TAA", "FSR 2.2", "MetalFX Temporal", "FSR 1", "Native (no AA)"]

const SAVE_PATH_DEFAULT: String = "user://settings.cfg"

## Keys shared by all presets. Gameplay keys are not touched by presets.
## New players start on Medium: the target is 60 FPS at Medium on the M2
## (DECISIONS.md); High ran at 13-16 FPS there.
const PRESETS: Array[Dictionary] = [
	{ # LOW
		"render_scale": 0.67, "upscaler": Upscaler.FSR1, "msaa": 0,
		"ssao": false, "ssao_quality": 0, "ssil": false, "ssr": false, "ssr_steps": 16,
		"gi_mode": GIMode.OFF, "volumetric_fog": false, "fog_volume_size": 48,
		"glow": true, "auto_exposure": true,
		"shadow_size": 2048, "shadow_filter": 1, "shadow_distance": 120.0, "shadow_splits": 2,
		"view_distance": 1500.0, "terrain_radius": 384.0, "lod_threshold": 4.0,
		"veg_crown": 0.4, "veg_density": 0.4, "veg_lod0": 30.0, "veg_lod1": 90.0, "veg_far": 450.0, "grass_radius": 25.0,
		"cloud_steps": 6, "precip_particles": 4000, "debris_cap": 32, "mesh_budget_ms": 2.0, "physics_hz": 60,
	},
	{ # MEDIUM: temporal upscaling from 80% (MetalFX on Apple, FSR 2.2 elsewhere).
		"render_scale": 0.8, "upscaler": Upscaler.METALFX_TEMPORAL, "msaa": 0,
		"ssao": true, "ssao_quality": 1, "ssil": false, "ssr": false, "ssr_steps": 24,
		"gi_mode": GIMode.OFF, "volumetric_fog": true, "fog_volume_size": 64,
		"glow": true, "auto_exposure": true,
		"shadow_size": 4096, "shadow_filter": 2, "shadow_distance": 200.0, "shadow_splits": 4,
		"view_distance": 3000.0, "terrain_radius": 640.0, "lod_threshold": 2.0,
		"veg_crown": 0.45, "veg_density": 0.7, "veg_lod0": 45.0, "veg_lod1": 140.0, "veg_far": 700.0, "grass_radius": 40.0,
		"cloud_steps": 10, "precip_particles": 8000, "debris_cap": 64, "mesh_budget_ms": 3.0, "physics_hz": 60,
	},
	{ # HIGH: temporal upscaling from 85% (MetalFX on Apple, FSR 2.2 elsewhere).
		"render_scale": 0.85, "upscaler": Upscaler.METALFX_TEMPORAL, "msaa": 0,
		"ssao": true, "ssao_quality": 2, "ssil": true, "ssr": true, "ssr_steps": 48,
		"gi_mode": GIMode.SSIL, "volumetric_fog": true, "fog_volume_size": 96,
		"glow": true, "auto_exposure": true,
		"shadow_size": 4096, "shadow_filter": 3, "shadow_distance": 300.0, "shadow_splits": 4,
		"view_distance": 5000.0, "terrain_radius": 896.0, "lod_threshold": 1.0,
		"veg_crown": 0.5, "veg_density": 1.0, "veg_lod0": 60.0, "veg_lod1": 200.0, "veg_far": 1000.0, "grass_radius": 55.0,
		"cloud_steps": 16, "precip_particles": 12000, "debris_cap": 128, "mesh_budget_ms": 4.0, "physics_hz": 60,
	},
	{ # ULTRA
		"render_scale": 1.0, "upscaler": Upscaler.NATIVE_TAA, "msaa": 0,
		"ssao": true, "ssao_quality": 3, "ssil": true, "ssr": true, "ssr_steps": 64,
		"gi_mode": GIMode.SSIL, "volumetric_fog": true, "fog_volume_size": 128,
		"glow": true, "auto_exposure": true,
		"shadow_size": 8192, "shadow_filter": 3, "shadow_distance": 400.0, "shadow_splits": 4,
		"view_distance": 8000.0, "terrain_radius": 1280.0, "lod_threshold": 0.75,
		"veg_crown": 1.0, "veg_density": 1.0, "veg_lod0": 80.0, "veg_lod1": 280.0, "veg_far": 1500.0, "grass_radius": 70.0,
		"cloud_steps": 24, "precip_particles": 20000, "debris_cap": 256, "mesh_budget_ms": 5.0, "physics_hz": 60,
	},
	{ # EXPERIMENTAL: everything maxed, higher physics rate.
		"render_scale": 1.0, "upscaler": Upscaler.NATIVE_TAA, "msaa": 2,
		"ssao": true, "ssao_quality": 4, "ssil": true, "ssr": true, "ssr_steps": 128,
		"gi_mode": GIMode.SDFGI, "volumetric_fog": true, "fog_volume_size": 192,
		"glow": true, "auto_exposure": true,
		"shadow_size": 16384, "shadow_filter": 5, "shadow_distance": 700.0, "shadow_splits": 4,
		"view_distance": 16000.0, "terrain_radius": 2048.0, "lod_threshold": 0.5,
		"veg_crown": 1.0, "veg_density": 1.0, "veg_lod0": 120.0, "veg_lod1": 400.0, "veg_far": 2500.0, "grass_radius": 100.0,
		"cloud_steps": 40, "precip_particles": 40000, "debris_cap": 512, "mesh_budget_ms": 6.0, "physics_hz": 120,
	},
]

## Custom keeps its saved ID (5). Laptop starts with Low's two shadow splits
## and avoids volumetric fog and screen-space effects. Spend the savings on
## temporal reconstruction, nearby foliage, and a denser mid-distance band.
const LAPTOP_OVERRIDES: Dictionary = {
	"render_scale": 0.75, "upscaler": Upscaler.METALFX_TEMPORAL,
	"lod_threshold": 2.5, "veg_crown": 0.5, "veg_density": 0.65,
	"veg_lod0": 40.0, "veg_lod1": 120.0, "veg_far": 550.0, "grass_radius": 35.0,
	"shadow_distance": 110.0, "cloud_steps": 8, "mesh_budget_ms": 2.5,
}

const GAMEPLAY_DEFAULTS: Dictionary = {
	"preset": Preset.MEDIUM,
	"fov": 75.0,
	"mouse_sensitivity": 0.0025,
	"gamepad_look_speed": 2.6,
	"invert_y": false,
	"vsync": true,
	"max_fps": 0,
	"show_diagnostics": false,
	# Core transport: "auto" (native library when built, else IPC), "native", "ipc".
	"sim_transport": "auto",
	# Audio (linear 0..1, applied to the Master / Effects / Ambience buses).
	"master_volume": 0.8,
	"effects_volume": 1.0,
	"ambience_volume": 0.8,
	"audio_mute": false,
}

var values: Dictionary = {}
var save_path: String = SAVE_PATH_DEFAULT


func _init() -> void:
	values = GAMEPLAY_DEFAULTS.duplicate()
	values.merge(PRESETS[Preset.MEDIUM], true)


func _ready() -> void:
	InputSetup.register()
	if load_from_disk() == ERR_FILE_NOT_FOUND and OS.get_name() == "macOS":
		apply_preset(first_run_preset(RenderingServer.get_video_adapter_name()), false)
	get_tree().root.size_changed.connect(_resize_laptop)
	apply()


## Restrict automatic selection to known base Apple chips and the Neo.
## Other laptops can select the same preset from the graphics menu.
static func first_run_preset(adapter: String) -> int:
	if adapter.strip_edges().to_lower() in ["apple m1", "apple m2", "apple a18 pro"]:
		return Preset.LAPTOP
	return GAMEPLAY_DEFAULTS.preset


## Bound the 3D pixel budget on large displays. The UI still renders at its
## normal resolution. Temporal upscalers need at least half resolution.
static func laptop_scale(size: Vector2i) -> float:
	var pixels: int = maxi(1, size.x * size.y)
	return clampf(sqrt(1280.0 * 720.0 / pixels), 0.5, float(LAPTOP_OVERRIDES.render_scale))


func _resize_laptop() -> void:
	if get_i("preset") == Preset.LAPTOP:
		apply_to_viewport(get_tree().root)


# --- access ------------------------------------------------------------------

func get_value(key: String, fallback: Variant = null) -> Variant:
	return values.get(key, fallback)


func get_f(key: String) -> float:
	return float(values.get(key, 0.0))


func get_i(key: String) -> int:
	return int(values.get(key, 0))


func get_b(key: String) -> bool:
	return bool(values.get(key, false))


## Sets one value. Changing a preset-controlled key switches preset to CUSTOM.
func set_value(key: String, value: Variant, apply_now: bool = true) -> void:
	values[key] = value
	if PRESETS[0].has(key):
		values["preset"] = Preset.CUSTOM
	if apply_now:
		apply()


func apply_preset(preset: int, apply_now: bool = true) -> void:
	assert(is_preset(preset), "invalid preset")
	values.merge(preset_values(preset), true)
	values["preset"] = preset
	if apply_now:
		apply()


static func is_preset(preset: int) -> bool:
	return preset == Preset.LAPTOP or (preset >= 0 and preset < PRESETS.size())


func preset_values(preset: int) -> Dictionary:
	if preset == Preset.LAPTOP:
		return PRESETS[Preset.LOW].merged(LAPTOP_OVERRIDES, true)
	return PRESETS[preset]


# --- applying ----------------------------------------------------------------

## Pushes the current values into engine state and notifies listeners.
func apply() -> void:
	var hz: int = get_i("physics_hz")
	Engine.physics_ticks_per_second = hz
	Engine.max_physics_steps_per_frame = maxi(8, hz / 15)
	Engine.max_fps = get_i("max_fps")
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if get_b("vsync") else DisplayServer.VSYNC_DISABLED)
	var tree: SceneTree = get_tree() if is_inside_tree() else null
	if tree != null and tree.root != null:
		apply_to_viewport(tree.root)
	RenderingServer.directional_shadow_atlas_set_size(get_i("shadow_size"), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(get_i("shadow_filter") as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(clampi(get_i("shadow_filter") - 1, 0, 5) as RenderingServer.ShadowQuality)
	RenderingServer.environment_set_ssao_quality(get_i("ssao_quality") as RenderingServer.EnvironmentSSAOQuality, get_i("ssao_quality") < 3, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(get_i("ssao_quality") as RenderingServer.EnvironmentSSILQuality, get_i("ssao_quality") < 3, 0.5, 4, 50.0, 300.0)
	RenderingServer.environment_set_ssr_roughness_quality((RenderingServer.ENV_SSR_ROUGHNESS_QUALITY_HIGH if get_i("ssr_steps") >= 64 else RenderingServer.ENV_SSR_ROUGHNESS_QUALITY_LOW) as RenderingServer.EnvironmentSSRRoughnessQuality)
	var fv: int = get_i("fog_volume_size")
	RenderingServer.environment_set_volumetric_fog_volume_size(fv, fv)
	apply_audio()
	changed.emit()


## Pushes the volume settings into the audio buses (creating them if needed).
func apply_audio() -> void:
	AudioBuses.apply(get_f("master_volume"), get_f("effects_volume"), get_f("ambience_volume"), get_b("audio_mute"))


## Resolves the requested upscaler to one the current renderer supports.
func effective_upscaler() -> int:
	var up: int = get_i("upscaler")
	var driver: String = RenderingServer.get_current_rendering_driver_name()
	var method: String = RenderingServer.get_current_rendering_method()
	if method != "forward_plus" and (up == Upscaler.FSR2 or up == Upscaler.METALFX_TEMPORAL):
		return Upscaler.FSR1
	if up == Upscaler.METALFX_TEMPORAL and driver != "metal":
		return Upscaler.FSR2
	return up


func apply_to_viewport(vp: Viewport) -> void:
	var up: int = effective_upscaler()
	var scale: float = get_f("render_scale")
	if get_i("preset") == Preset.LAPTOP:
		scale = minf(scale, laptop_scale(Vector2i(vp.get_visible_rect().size)))
	vp.use_taa = false
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	match up:
		Upscaler.NATIVE_TAA:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.use_taa = true
		Upscaler.FSR2:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 # FSR2 does its own temporal AA
		Upscaler.METALFX_TEMPORAL:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
		Upscaler.FSR1:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		_:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale if up != Upscaler.NATIVE_TAA and up != Upscaler.NATIVE_NO_AA else 1.0
	vp.msaa_3d = get_i("msaa") as Viewport.MSAA
	vp.mesh_lod_threshold = get_f("lod_threshold")
	vp.use_debanding = true


## Applies the environment-related settings to an Environment owned by EnvSystem.
func apply_to_environment(env: Environment) -> void:
	env.ssao_enabled = get_b("ssao")
	env.ssil_enabled = get_b("ssil") or get_i("gi_mode") == GIMode.SSIL
	env.ssr_enabled = get_b("ssr")
	env.ssr_max_steps = get_i("ssr_steps")
	env.sdfgi_enabled = get_i("gi_mode") == GIMode.SDFGI and RenderingServer.get_current_rendering_method() == "forward_plus"
	env.volumetric_fog_enabled = get_b("volumetric_fog")
	env.glow_enabled = get_b("glow")


## Applies auto exposure to camera attributes.
func apply_to_camera_attributes(attr: CameraAttributesPractical) -> void:
	attr.auto_exposure_enabled = get_b("auto_exposure")


func apply_to_sun(light: DirectionalLight3D) -> void:
	light.directional_shadow_max_distance = get_f("shadow_distance")
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if get_i("shadow_splits") >= 4 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS


# --- persistence -------------------------------------------------------------

func save_to_disk() -> Error:
	var cfg := ConfigFile.new()
	for key: String in values:
		cfg.set_value("settings", key, values[key])
	return cfg.save(save_path)


func load_from_disk() -> Error:
	var cfg := ConfigFile.new()
	var err: Error = cfg.load(save_path)
	if err != OK:
		return err
	var preset: int = int(cfg.get_value("settings", "preset", GAMEPLAY_DEFAULTS.preset))
	if is_preset(preset):
		values.merge(preset_values(preset), true)
	for key: String in cfg.get_section_keys("settings"):
		if values.has(key) and typeof(cfg.get_value("settings", key)) == typeof(values[key]):
			values[key] = cfg.get_value("settings", key)
		elif values.has(key) and typeof(values[key]) == TYPE_FLOAT:
			values[key] = float(cfg.get_value("settings", key))
	return OK
