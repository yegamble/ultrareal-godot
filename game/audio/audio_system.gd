class_name AudioSystem
extends Node3D
## Procedural game audio (no samples), added by SimWorld:
## - ambience: four seamless stereo loops synthesized offline by
##   [AmbienceSynth] (breeze, gale, light rain, heavy rain; Ambience bus),
##   modulated live each frame: wind level and brightness (pitch) from EnvState
##   wind speed with a gust LFO, breeze/gale cross-fade; rain level and
##   light/heavy cross-fade from EnvState rain; indoors (SimWorld.viewer_inside)
##   quieter and through the Ambience bus low-pass. A few float ops per frame
##   (a live GDScript DSP stream cost ~0.8 ms/frame);
## - thunder: a strike push (EnvState lightning = km) schedules a roll after
##   km / 0.343 s ([ThunderScheduler]); the variant, level and pitch follow
##   the distance;
## - footsteps: the player's (FootstepTracker on the PlayerController, surface
##   from the building component / prop / terrain aux under the feet, or
##   water) and anyone else's through [method play_footstep];
## - impacts and breaks: SimBody contacts (props, debris, fragments) and
##   component hits / breaks from BuildingSystem, scaled by impulse and
##   material, through fixed pools of AudioStreamPlayer3D (never grow; the
##   oldest voice is stolen) with a rate limit and near-duplicate rejection.
## One-shots come from [SoundBank] (synthesized once per process on a worker
## thread); until it is ready one-shots are skipped. Everything works with
## the Dummy audio driver (headless CI).

const IMPACT_VOICES: int = 14
const STEP_VOICES: int = 8
const THUNDER_VOICES: int = 2

var world: SimWorld
## Footsteps are tracked for this body (defaults to the world's viewer when it is a PlayerController).
var player: PlayerController
var bank: SoundBank
## Ambience targets (from EnvState / the interior check; settable for tests).
var wind_speed: float = 0.0
var rain: float = 0.0
var indoor: bool = false
var thunder := ThunderScheduler.new()
var tracker := FootstepTracker.new()

var max_impact_distance: float = 110.0
var max_step_distance: float = 45.0
## At most this many impacts start within [member rate_window_ms].
var max_impacts_per_window: int = 6
var rate_window_ms: int = 100
## A new impact within this distance (m) and time (ms) of a recent one is a duplicate.
var dedupe_distance: float = 0.6
var dedupe_ms: int = 70

## Cost of the per-frame ambience update (ms).
var stat_ambience_ms: float = 0.0
var stat_ambience_ms_max: float = 0.0
var stat_ambience_ms_avg: float = 0.0
## Current linear gains of the beds (breeze, gale, light rain, heavy rain).
var bed_gain := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var wind_pitch: float = 1.0
## Wind level before gusts (0..1).
var wind_level: float = 0.0
var indoor_amount: float = 0.0
var stat_impacts_played: int = 0
var stat_impacts_dropped: int = 0
var stat_steps_played: int = 0
var stat_player_steps: int = 0
var stat_thunder_scheduled: int = 0
## When the last scheduled thunder is due (seconds, Time.get_ticks_msec clock).
var last_strike_due_s: float = -1.0
var stat_thunder_played: int = 0
var last_step_surface: int = -1
var last_impact_class: int = -1
var last_impact_db: float = -80.0

var _beds: Array[AudioStreamPlayer] = []
var _ws: float = 0.0
var _rn: float = 0.0
var _gust_t: float = 0.0
var _walk: float = 0.0
var _lowpass: AudioEffectLowPassFilter
var _lowpass_on: bool = false
var _amb_bus: int = -1
var _bed_db := PackedFloat32Array([-80.0, -80.0, -80.0, -80.0])
var _impact_voices: Array[AudioStreamPlayer3D] = []
var _impact_t := PackedInt64Array()
var _step_voices: Array[AudioStreamPlayer3D] = []
var _step_t := PackedInt64Array()
var _player_voice: AudioStreamPlayer3D
var _thunder_voices: Array[AudioStreamPlayer] = []
var _recent_pos := PackedVector3Array()
var _recent_ms := PackedInt64Array()
var _recent_i: int = 0
var _window_ms: int = 0
var _window_n: int = 0
var _rng := RandomNumberGenerator.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _variant: int = 0


func _ready() -> void:
	AudioBuses.ensure()
	_rng.seed = 0x5EED
	bank = SoundBank.shared()
	_lowpass = AudioBuses.ambience_lowpass()
	_amb_bus = AudioServer.get_bus_index(AudioBuses.AMBIENCE)
	for i: int in SoundBank.BEDS.size():
		var b := AudioStreamPlayer.new()
		b.name = "Bed%d" % i
		b.bus = AudioBuses.AMBIENCE
		b.volume_db = -80.0
		add_child(b)
		_beds.append(b)
	for i: int in IMPACT_VOICES:
		_impact_voices.append(_voice3d("Impact%d" % i, 7.0, max_impact_distance))
		_impact_t.append(-100000)
	for i: int in STEP_VOICES:
		_step_voices.append(_voice3d("Step%d" % i, 2.5, max_step_distance))
		_step_t.append(-100000)
	_player_voice = _voice3d("PlayerStep", 3.0, max_step_distance)
	for i: int in THUNDER_VOICES:
		var t := AudioStreamPlayer.new()
		t.name = "Thunder%d" % i
		t.bus = AudioBuses.AMBIENCE
		add_child(t)
		_thunder_voices.append(t)
	for i: int in 8:
		_recent_pos.append(Vector3(INF, INF, INF))
		_recent_ms.append(-100000)
	_ray.collision_mask = 1 | 2
	_connect_world()


func _voice3d(n: String, unit: float, max_d: float) -> AudioStreamPlayer3D:
	var v := AudioStreamPlayer3D.new()
	v.name = n
	v.bus = AudioBuses.EFFECTS
	v.unit_size = unit
	v.max_distance = max_d
	v.attenuation_filter_cutoff_hz = 6000.0
	v.attenuation_filter_db = -12.0
	v.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	v.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(v)
	return v


func _connect_world() -> void:
	if world == null:
		return
	if world.env != null:
		world.env.lightning_strike.connect(on_strike)
	if world.debris != null:
		world.debris.body_hit.connect(_on_body_hit)
	if world.props != null:
		world.props.body_hit.connect(_on_body_hit)
	if world.buildings != null:
		world.buildings.component_broken.connect(_on_component_broken)
		world.buildings.component_hit.connect(_on_component_hit)


func _exit_tree() -> void:
	SoundBank.shared()   # joins the worker task if it finished


# --- per frame ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_process_body(delta)
	FrameProbe.end(&"audio_system.proc", t0)


func _process_body(delta: float) -> void:
	if world != null:
		var s: EnvState = world.last_env
		if s != null:
			wind_speed = Vector2(s.wind.x, s.wind.z).length()
			rain = s.rain
		indoor = world.viewer_inside
	update_ambience(delta)
	var now: float = Time.get_ticks_msec() * 0.001
	for km: float in thunder.pop_due(now):
		_play_thunder(km)


## Per-frame ambience: glides toward the targets and sets the bed levels,
## wind pitch and the indoor low-pass. Measures its own cost.
func update_ambience(delta: float) -> void:
	if bank != null and bank.ready and _beds[0].stream == null:
		for i: int in _beds.size():
			_beds[i].stream = bank.beds[i]
			_beds[i].play(_rng.randf() * 3.0)
	var t0: int = Time.get_ticks_usec()
	var k: float = 1.0 - exp(-delta / 0.6)
	_ws += (maxf(wind_speed, 0.0) - _ws) * k
	_rn += (clampf(rain, 0.0, 1.0) - _rn) * k
	indoor_amount = move_toward(indoor_amount, 1.0 if indoor else 0.0, delta * 3.0)
	# Gusts: two slow incommensurate sines plus a bounded random walk.
	_gust_t += delta
	_walk = clampf(_walk + _rng.randf_range(-1.0, 1.0) * sqrt(maxf(delta, 0.0)) * 0.7, -1.0, 1.0)
	var gust: float = clampf(0.65 + 0.2 * sin(_gust_t * 0.37) + 0.12 * sin(_gust_t * 1.13 + 1.7) + 0.25 * _walk, 0.2, 1.25)
	var wn: float = clampf(_ws / 22.0, 0.0, 1.0)
	wind_level = 0.95 * pow(wn, 1.1) * lerpf(1.0, 0.35, indoor_amount)
	var wg: float = wind_level * gust
	var gale: float = smoothstep(5.0, 18.0, _ws)
	bed_gain[SoundBank.BED_BREEZE] = wg * (1.0 - gale)
	bed_gain[SoundBank.BED_GALE] = wg * gale
	var rg: float = 0.8 * pow(_rn, 0.6) * lerpf(1.0, 0.6, indoor_amount)
	var heavy: float = smoothstep(0.2, 0.75, _rn)
	bed_gain[SoundBank.BED_RAIN_LIGHT] = rg * (1.0 - heavy)
	bed_gain[SoundBank.BED_RAIN_HEAVY] = rg * heavy
	# Faster, brighter whoosh with speed and in gusts.
	wind_pitch = clampf(0.82 + 0.012 * _ws + 0.3 * (gust - 0.65), 0.6, 1.35)
	# Touch the players / bus only on audible changes (setters lock the mixer).
	for i: int in _beds.size():
		var db: float = AudioBuses.linear_db(bed_gain[i])
		if absf(db - _bed_db[i]) > 0.25:
			_bed_db[i] = db
			_beds[i].volume_db = db
		if i <= SoundBank.BED_GALE and absf(_beds[i].pitch_scale - wind_pitch) > 0.004:
			_beds[i].pitch_scale = wind_pitch
	if _lowpass != null:
		var on: bool = indoor_amount > 0.01
		if on:
			var fc: float = lerpf(20000.0, 650.0, indoor_amount)
			if absf(_lowpass.cutoff_hz - fc) > 10.0:
				_lowpass.cutoff_hz = fc
		if on != _lowpass_on:
			_lowpass_on = on
			_lowpass.cutoff_hz = lerpf(20000.0, 650.0, indoor_amount)
			AudioServer.set_bus_effect_enabled(_amb_bus, 0, on)
	stat_ambience_ms = float(Time.get_ticks_usec() - t0) * 0.001
	stat_ambience_ms_max = maxf(stat_ambience_ms_max, stat_ambience_ms)
	stat_ambience_ms_avg = lerpf(stat_ambience_ms_avg, stat_ambience_ms, 0.05)


func _physics_process(delta: float) -> void:
	var t0: int = FrameProbe.begin()
	_physics_process_body(delta)
	FrameProbe.end(&"audio_system.phys", t0)


func _physics_process_body(_delta: float) -> void:
	var p: PlayerController = _player()
	if p == null or p.mode == PlayerController.CameraMode.FREE_FLIGHT or p.mode == PlayerController.CameraMode.SPECTATOR:
		tracker.reset()
		return
	var ev: int = tracker.update(p.global_position, p.velocity, p.is_on_floor(), p.crouching, p.swimming)
	if ev == FootstepTracker.Event.NONE:
		return
	var surf: int = SoundSynth.Surface.WATER if p.swimming else surface_at(p.global_position, p.get_rid())
	var inten: float = tracker.last_intensity
	if ev == FootstepTracker.Event.LAND:
		inten = minf(inten * 1.2, 1.0)
	stat_player_steps += 1
	_play_step(_player_voice, p.global_position, surf, inten, 0.94 if ev == FootstepTracker.Event.LAND else 1.0)


func _player() -> PlayerController:
	if player != null and is_instance_valid(player):
		return player
	if world != null and world.viewer is PlayerController:
		return world.viewer as PlayerController
	return null


# --- surfaces ----------------------------------------------------------------------------

## Footstep surface at feet position [param pos] (local space): water when
## wading, else the building component / prop under the feet (short down
## ray), else the terrain (aux surface kind, splat for natural ground).
func surface_at(pos: Vector3, exclude: RID = RID()) -> int:
	if world == null:
		return SoundSynth.Surface.GRASS
	var k: Vector2i = world.chunk_of_local(pos)
	var d: TerrainChunkData = world.terrain.get_chunk_data(k.x, k.y)
	if d != null and not is_nan(d.water_level) and pos.y < d.water_level - world.origin.y - 0.05:
		return SoundSynth.Surface.WATER
	if is_inside_tree():
		_ray.from = pos + Vector3(0.0, 0.25, 0.0)
		_ray.to = pos - Vector3(0.0, 0.5, 0.0)
		_ray.exclude = [exclude] if exclude.is_valid() else []
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(_ray)
		if not hit.is_empty():
			var col: Object = hit.get("collider")
			if col == world.buildings:
				var h: Dictionary = world.buildings.lookup(hit["rid"], int(hit["shape"]))
				if not h.is_empty():
					return SoundSynth.surface_for_material((h["building"] as SimBuilding).material(int(h["component"])))
			elif col is SimBody:
				return SoundSynth.surface_for_material((col as SimBody).material_id)
	if d == null:
		return SoundSynth.Surface.GRASS
	var lx: float = float(pos.x) + world.origin.x - k.x * TerrainChunkData.CHUNK_SIZE_M
	var lz: float = float(pos.z) + world.origin.z - k.y * TerrainChunkData.CHUNK_SIZE_M
	return SoundSynth.surface_for_terrain(d.aux_at_local(lx, lz), d.splat_at_local(lx, lz))


# --- one-shots ---------------------------------------------------------------------------

## A footstep at [param pos] (Godot local space, feet) on [param surface]
## (SoundSynth.Surface) with [param intensity] 0..1 (0.2 sneaking, 0.45
## walking, 1 running / landing). For NPCs and anything else that walks.
## Returns false when it was culled (too far, bank not ready).
func play_footstep(pos: Vector3, surface: int, intensity: float) -> bool:
	if not _audible(pos, max_step_distance):
		return false
	var v: int = _oldest(_step_t, _step_voices)
	_step_t[v] = Time.get_ticks_msec()
	return _play_step(_step_voices[v], pos, surface, intensity, 1.0)


func _play_step(voice: AudioStreamPlayer3D, pos: Vector3, surface: int, intensity: float, pitch: float) -> bool:
	if bank == null or not bank.ready:
		return false
	_variant += 1 + _rng.randi_range(0, 1)
	voice.stream = bank.step(surface, _variant)
	voice.global_position = pos + Vector3(0.0, 0.05, 0.0)
	var i: float = clampf(intensity, 0.0, 1.0)
	voice.volume_db = lerpf(-24.0, -3.0, i)
	voice.pitch_scale = pitch * _rng.randf_range(0.93, 1.07) * lerpf(1.04, 0.96, i)
	voice.play()
	last_step_surface = surface
	stat_steps_played += 1
	return true


## An impact of [param impulse_ns] (N*s) on material [param material_id]
## (protocol Material enum) at [param pos]; [param breaking] plays the break
## variant (shatter, crack, crumble). Returns false when dropped (inaudible,
## far, rate limit, duplicate, bank not ready).
func play_impact(pos: Vector3, material_id: int, impulse_ns: float, breaking: bool) -> bool:
	var cls: int = SoundSynth.impact_class(material_id)
	var db: float = SoundSynth.impact_volume_db(impulse_ns, cls)
	if breaking:
		db = maxf(db, -20.0) + 3.0
	if db <= -79.0 or bank == null or not bank.ready or not _audible(pos, max_impact_distance):
		stat_impacts_dropped += 1
		return false
	var now: int = Time.get_ticks_msec()
	if now - _window_ms >= rate_window_ms:
		_window_ms = now
		_window_n = 0
	if _window_n >= max_impacts_per_window and not breaking:
		stat_impacts_dropped += 1
		return false
	for r: int in _recent_pos.size():
		if now - _recent_ms[r] < dedupe_ms and _recent_pos[r].distance_to(pos) < dedupe_distance:
			stat_impacts_dropped += 1
			return false
	_window_n += 1
	_recent_pos[_recent_i] = pos
	_recent_ms[_recent_i] = now
	_recent_i = (_recent_i + 1) % _recent_pos.size()
	var v: int = _oldest(_impact_t, _impact_voices)
	_impact_t[v] = now
	var voice: AudioStreamPlayer3D = _impact_voices[v]
	voice.stream = bank.impact(cls, breaking, _rng.randi())
	voice.global_position = pos
	voice.volume_db = minf(db, 3.0)
	voice.pitch_scale = SoundSynth.impact_pitch(impulse_ns, cls) * _rng.randf_range(0.94, 1.06)
	voice.play()
	last_impact_class = cls
	last_impact_db = voice.volume_db
	stat_impacts_played += 1
	return true


## Index of a free voice, else of the one started longest ago.
static func _oldest(times: PackedInt64Array, voices: Array[AudioStreamPlayer3D]) -> int:
	var best: int = 0
	for i: int in voices.size():
		if not voices[i].playing:
			return i
		if times[i] < times[best]:
			best = i
	return best


func _audible(pos: Vector3, max_d: float) -> bool:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return true
	return cam.global_position.distance_squared_to(pos) <= max_d * max_d


func voice_count() -> int:
	return _impact_voices.size() + _step_voices.size() + 1 + _thunder_voices.size()


func impact_voice_count() -> int:
	return _impact_voices.size()


func playing_impacts() -> int:
	var n: int = 0
	for v: AudioStreamPlayer3D in _impact_voices:
		if v.playing:
			n += 1
	return n


# --- thunder -----------------------------------------------------------------------------

## One lightning strike (EnvSystem.lightning_strike, the same event that
## starts the flash): its thunder arrives km / 0.343 s later.
func on_strike(km: float, _strength: float = 1.0) -> void:
	if km > 0.0:
		last_strike_due_s = thunder.schedule(Time.get_ticks_msec() * 0.001, km)
		stat_thunder_scheduled += 1


func _play_thunder(km: float) -> void:
	if bank == null or not bank.ready:
		return
	var best: AudioStreamPlayer = _thunder_voices[0]
	for t: AudioStreamPlayer in _thunder_voices:
		if not t.playing:
			best = t
			break
	best.stream = bank.thunder(km)
	var ref_km: float = SoundBank.THUNDER_KM[SoundBank.thunder_index(km)]
	# Between buckets: farther than the variant -> a little lower.
	best.pitch_scale = clampf(sqrt(ref_km / maxf(km, 0.2)), 0.85, 1.1) * _rng.randf_range(0.96, 1.04)
	best.volume_db = SoundSynth.thunder_volume_db(km) - 6.0 * indoor_amount
	best.play()
	stat_thunder_played += 1


# --- world signals -----------------------------------------------------------------------

func _on_body_hit(pos: Vector3, impulse_ns: float, material_id: int, _role: int) -> void:
	play_impact(pos, material_id, impulse_ns, false)


func _on_component_broken(pos: Vector3, material_id: int, impulse_ns: float, mass_kg: float) -> void:
	# Core-driven failures carry no impulse: use the mass falling at ~3 m/s.
	play_impact(pos, material_id, maxf(impulse_ns, mass_kg * 3.0), true)


func _on_component_hit(pos: Vector3, material_id: int, impulse_ns: float) -> void:
	play_impact(pos, material_id, impulse_ns, false)


func summary() -> String:
	return "audio ambience %.3f ms (avg %.3f, max %.3f)  impacts %d (dropped %d)  steps %d  thunder %d/%d  bank %s" % [
		stat_ambience_ms, stat_ambience_ms_avg, stat_ambience_ms_max, stat_impacts_played, stat_impacts_dropped, stat_steps_played,
		stat_thunder_played, stat_thunder_scheduled, "ready %.0f ms" % bank.build_ms if bank != null and bank.ready else "building"]
