extends TestCase
## Procedural audio: synthesized buffers, classification, loudness rules,
## thunder timing, voice pool cap, ambience DSP, footstep timing, volume
## settings, and the suburb end to end with footsteps (both transports).
## Runs on the Dummy audio driver: checks the synthesis and logic, not speakers.


func _valid(s: PackedFloat32Array, expected_len: int, what: String) -> void:
	check_eq(s.size(), expected_len, what + " length")
	var finite: bool = true
	var bounded: bool = true
	for v: float in s:
		if is_nan(v) or is_inf(v):
			finite = false
		if v < -1.0 or v > 1.0:
			bounded = false
	check(finite, what + " finite")
	check(bounded, what + " within [-1, 1]")
	check(SoundSynth.rms(s) > 0.01, what + " not silent (rms %.4f)" % SoundSynth.rms(s))


func test_footstep_buffers_valid_and_deterministic() -> void:
	for surf: int in SoundSynth.SURFACE_COUNT:
		var name: String = "footstep " + SoundSynth.SURFACE_NAMES[surf]
		var a: PackedFloat32Array = SoundSynth.footstep(surf, 1)
		var dur: float = 0.42 if surf == SoundSynth.Surface.WATER else 0.26
		_valid(a, int(dur * SoundSynth.RATE), name)
		check(a == SoundSynth.footstep(surf, 1), name + " deterministic")
		check(a != SoundSynth.footstep(surf, 2), name + " variants differ")
	# Surfaces sound different: hard surfaces are brighter than carpet / lawn.
	var tile: float = SoundSynth.zero_crossing_rate(SoundSynth.footstep(SoundSynth.Surface.TILE, 0), SoundSynth.RATE)
	var carpet: float = SoundSynth.zero_crossing_rate(SoundSynth.footstep(SoundSynth.Surface.CARPET, 0), SoundSynth.RATE)
	check(tile > carpet * 1.5, "tile brighter than carpet (zcr %.0f vs %.0f)" % [tile, carpet])


func test_impact_buffers_valid_and_deterministic() -> void:
	var durs: Dictionary = {
		SoundSynth.Impact.GLASS: [0.4, 1.0], SoundSynth.Impact.WOOD: [0.3, 0.7], SoundSynth.Impact.MASONRY: [0.4, 1.1],
		SoundSynth.Impact.METAL: [1.0, 1.4], SoundSynth.Impact.SOFT: [0.35, 0.35],
	}
	for cls: int in SoundSynth.IMPACT_COUNT:
		for brk: int in 2:
			var name: String = "%s %s" % [SoundSynth.IMPACT_NAMES[cls], "break" if brk == 1 else "hit"]
			var a: PackedFloat32Array = SoundSynth.impact(cls, brk == 1, 3)
			_valid(a, int(float(durs[cls][brk]) * SoundSynth.RATE), name)
			check(a == SoundSynth.impact(cls, brk == 1, 3), name + " deterministic")
	# Glass is bright, masonry dull; metal rings longest.
	var glass: float = SoundSynth.zero_crossing_rate(SoundSynth.impact(SoundSynth.Impact.GLASS, true, 0), SoundSynth.RATE)
	var mas: float = SoundSynth.zero_crossing_rate(SoundSynth.impact(SoundSynth.Impact.MASONRY, false, 0), SoundSynth.RATE)
	check(glass > mas * 2.0, "glass shatter brighter than a masonry thud (%.0f vs %.0f)" % [glass, mas])
	var metal: PackedFloat32Array = SoundSynth.impact(SoundSynth.Impact.METAL, false, 0)
	var wood: PackedFloat32Array = SoundSynth.impact(SoundSynth.Impact.WOOD, false, 0)
	var at: int = int(0.25 * SoundSynth.RATE)
	check(SoundSynth.rms(metal, at, at + 2000) > SoundSynth.rms(wood, mini(at, wood.size() - 2001), wood.size()) * 2.0, "metal still rings after 250 ms, wood does not")
	var w: AudioStreamWAV = SoundSynth.to_wav(metal)
	check_eq(w.data.size(), metal.size() * 2, "16-bit mono wav data size")
	check_eq(w.mix_rate, SoundSynth.RATE, "wav mix rate")


func test_thunder_farther_is_longer_lower_quieter() -> void:
	var near: PackedFloat32Array = SoundSynth.thunder(0.6, 0)
	var mid: PackedFloat32Array = SoundSynth.thunder(5.0, 0)
	var far: PackedFloat32Array = SoundSynth.thunder(12.0, 0)
	_valid(near, int((3.0 + 0.45 * 0.6) * SoundSynth.THUNDER_RATE), "thunder 0.6 km")
	_valid(mid, int((3.0 + 0.45 * 5.0) * SoundSynth.THUNDER_RATE), "thunder 5 km")
	_valid(far, int((3.0 + 0.45 * 12.0) * SoundSynth.THUNDER_RATE), "thunder 12 km")
	check(near.size() < mid.size() and mid.size() < far.size(), "farther thunder lasts longer")
	var zn: float = SoundSynth.zero_crossing_rate(near, SoundSynth.THUNDER_RATE)
	var zm: float = SoundSynth.zero_crossing_rate(mid, SoundSynth.THUNDER_RATE)
	var zf: float = SoundSynth.zero_crossing_rate(far, SoundSynth.THUNDER_RATE)
	check(zn > zm and zm > zf, "farther thunder is lower (zcr %.0f > %.0f > %.0f)" % [zn, zm, zf])
	check(SoundSynth.thunder_volume_db(0.6) > SoundSynth.thunder_volume_db(5.0) and SoundSynth.thunder_volume_db(5.0) > SoundSynth.thunder_volume_db(12.0), "farther thunder is quieter")
	check(near == SoundSynth.thunder(0.6, 0), "thunder deterministic")
	check_eq(SoundBank.thunder_index(0.3), 0, "nearest variant for 0.3 km")
	check_eq(SoundBank.thunder_index(11.0), SoundBank.THUNDER_KM.size() - 1, "nearest variant for 11 km")


func test_thunder_delay_and_scheduling() -> void:
	check_near(SoundSynth.thunder_delay_s(3.43), 10.0, 1e-4, "3.43 km -> 10 s")
	check_near(SoundSynth.thunder_delay_s(1.0), 1.0 / 0.343, 1e-4, "1 km -> 2.915 s")
	check_near(SoundSynth.thunder_delay_s(0.2), 0.2 / 0.343, 1e-4, "0.2 km")
	var t := ThunderScheduler.new()
	check_near(t.schedule(100.0, 1.0), 100.0 + 1.0 / 0.343, 1e-6, "due time")
	t.schedule(100.5, 3.0)
	check_eq(t.pending(), 2, "two rolls pending")
	check_eq(t.pop_due(102.0).size(), 0, "nothing before the sound arrives")
	var a: PackedFloat32Array = t.pop_due(103.0)
	check(a.size() == 1 and is_equal_approx(a[0], 1.0), "the 1 km roll at 102.9 s: %s" % str(a))
	check_eq(t.pop_due(109.0).size(), 0, "3 km roll not yet (due 109.25 s)")
	var b: PackedFloat32Array = t.pop_due(109.3)
	check(b.size() == 1 and is_equal_approx(b[0], 3.0), "the 3 km roll at 109.25 s")
	# Cap: a storm burst keeps the nearest strikes.
	t.max_pending = 3
	for km: float in [10.0, 8.0, 6.0]:
		t.schedule(0.0, km)
	t.schedule(0.0, 1.0)
	t.schedule(0.0, 12.0)
	check_eq(t.pending(), 3, "capped")
	var due: PackedFloat32Array = t.pop_due(1000.0)
	check_eq(Array(due), [1.0, 6.0, 8.0], "farthest dropped, popped in arrival order")
	# The audio system schedules from strike events (EnvSystem.lightning_strike).
	var sys := AudioSystem.new()
	add(sys)
	sys.on_strike(0.0)
	check_eq(sys.thunder.pending(), 0, "no strike -> no thunder")
	sys.on_strike(2.0, 0.9)
	check_eq(sys.thunder.pending(), 1, "strike -> thunder scheduled")


func test_footstep_surface_classification() -> void:
	var grass := Color(0.8, 0.1, 0.05, 0.05)
	var soil := Color(0.1, 0.7, 0.1, 0.1)
	var rock := Color(0.05, 0.1, 0.8, 0.05)
	check_eq(SoundSynth.surface_for_terrain(TerrainChunkData.AUX_NATURAL, grass), SoundSynth.Surface.GRASS, "natural grass")
	check_eq(SoundSynth.surface_for_terrain(TerrainChunkData.AUX_NATURAL, soil), SoundSynth.Surface.DIRT, "natural soil")
	check_eq(SoundSynth.surface_for_terrain(TerrainChunkData.AUX_NATURAL, rock), SoundSynth.Surface.CONCRETE, "bare rock is hard")
	check_eq(SoundSynth.surface_for_terrain(TerrainChunkData.AUX_ROAD, grass), SoundSynth.Surface.ASPHALT, "road")
	check_eq(SoundSynth.surface_for_terrain(TerrainChunkData.AUX_SIDEWALK, grass), SoundSynth.Surface.CONCRETE, "sidewalk")
	check_eq(SoundSynth.surface_for_terrain(TerrainChunkData.AUX_LAWN, soil), SoundSynth.Surface.LAWN, "lawn")
	check_eq(SoundSynth.surface_for_terrain(TerrainChunkData.AUX_ROAD | TerrainChunkData.AUX_WET_BIT, grass), SoundSynth.Surface.ASPHALT, "wet bit ignored for the kind")
	check_eq(SoundSynth.surface_for_material(MaterialLibrary.Mat.TIMBER), SoundSynth.Surface.WOOD, "timber floor")
	check_eq(SoundSynth.surface_for_material(MaterialLibrary.Mat.CONCRETE), SoundSynth.Surface.CONCRETE, "concrete floor")
	check_eq(SoundSynth.surface_for_material(MaterialLibrary.Mat.REINFORCED_CONCRETE), SoundSynth.Surface.CONCRETE, "rc slab")
	check_eq(SoundSynth.surface_for_material(MaterialLibrary.Mat.CERAMIC), SoundSynth.Surface.TILE, "ceramic tile")
	check_eq(SoundSynth.surface_for_material(MaterialLibrary.Mat.FABRIC), SoundSynth.Surface.CARPET, "fabric / carpet")
	check_eq(SoundSynth.surface_for_material(MaterialLibrary.Mat.STEEL), SoundSynth.Surface.METAL, "steel")
	check_eq(SoundSynth.surface_for_material(MaterialLibrary.Mat.METAL_SHEET), SoundSynth.Surface.METAL, "metal sheet")
	check_eq(SoundSynth.surface_for_material(MaterialLibrary.Mat.ASPHALT), SoundSynth.Surface.ASPHALT, "asphalt")
	check_eq(SoundSynth.surface_for_material(99), SoundSynth.Surface.CONCRETE, "unknown material falls back")


func test_impact_loudness_monotonic_and_material_selection() -> void:
	check_eq(SoundSynth.impact_class(MaterialLibrary.Mat.GLASS), SoundSynth.Impact.GLASS, "glass")
	check_eq(SoundSynth.impact_class(MaterialLibrary.Mat.TIMBER), SoundSynth.Impact.WOOD, "timber")
	check_eq(SoundSynth.impact_class(MaterialLibrary.Mat.BRICK_MASONRY), SoundSynth.Impact.MASONRY, "brick")
	check_eq(SoundSynth.impact_class(MaterialLibrary.Mat.CONCRETE), SoundSynth.Impact.MASONRY, "concrete")
	check_eq(SoundSynth.impact_class(MaterialLibrary.Mat.STEEL), SoundSynth.Impact.METAL, "steel")
	check_eq(SoundSynth.impact_class(MaterialLibrary.Mat.METAL_SHEET), SoundSynth.Impact.METAL, "metal sheet")
	check_eq(SoundSynth.impact_class(MaterialLibrary.Mat.FABRIC), SoundSynth.Impact.SOFT, "fabric")
	for cls: int in SoundSynth.IMPACT_COUNT:
		check_eq(SoundSynth.impact_loudness(0.2, cls), 0.0, "inaudible below the threshold")
		check_eq(SoundSynth.impact_volume_db(0.2, cls), -80.0, "-80 dB below the threshold")
		var prev_l: float = -1.0
		var prev_db: float = -1000.0
		var prev_p: float = 10.0
		var mono: bool = true
		var j: float = 0.3
		while j < 5000.0:
			var l: float = SoundSynth.impact_loudness(j, cls)
			var db: float = SoundSynth.impact_volume_db(j, cls)
			var p: float = SoundSynth.impact_pitch(j, cls)
			if l < prev_l or db < prev_db or p > prev_p:
				mono = false
			prev_l = l
			prev_db = db
			prev_p = p
			j *= 1.3
		check(mono, "%s: loudness and level non-decreasing, pitch non-increasing in impulse" % SoundSynth.IMPACT_NAMES[cls])
		check_eq(SoundSynth.impact_loudness(1e5, cls), 1.0, "full scale at large impulse")
		check(SoundSynth.impact_loudness(5.0, cls) < SoundSynth.impact_loudness(50.0, cls), "strictly louder over a decade")
	# The same tap is louder on glass than on masonry (lighter to excite).
	check(SoundSynth.impact_loudness(10.0, SoundSynth.Impact.GLASS) > SoundSynth.impact_loudness(10.0, SoundSynth.Impact.MASONRY), "glass rings out sooner")


func test_voice_pool_capped_after_many_impacts() -> void:
	var bank: SoundBank = SoundBank.wait_shared()
	check(bank.ready, "sound bank built")
	print("    sound bank synthesized in %.0f ms (worker thread)" % bank.build_ms)
	var sys := AudioSystem.new()
	add(sys)
	sys.bank = bank
	var children: int = sys.get_child_count()
	check_eq(sys.impact_voice_count(), AudioSystem.IMPACT_VOICES, "impact pool size")
	# Rate limit and de-duplication on: a burst of 300 impacts in one frame.
	var played: int = 0
	for i: int in 300:
		if sys.play_impact(Vector3(i % 7, 0.0, 0.0), i % 16, 50.0, false):
			played += 1
	check_eq(played, sys.max_impacts_per_window, "rate limit: at most %d impacts start per window" % sys.max_impacts_per_window)
	check(sys.stat_impacts_dropped >= 300 - played, "the rest dropped")
	# Limits off: every request plays, voices are stolen, the pool never grows.
	sys.max_impacts_per_window = 100000
	sys.dedupe_distance = 0.0
	for i: int in 500:
		sys.play_impact(Vector3(i * 0.01, 0.0, 0.0), i % 16, 1.0 + i, i % 5 == 0)
		sys.play_footstep(Vector3(0.0, 0.0, i * 0.01), i % SoundSynth.SURFACE_COUNT, 0.5)
	await frames(2)
	check_eq(sys.get_child_count(), children, "no voices added")
	check_eq(sys.impact_voice_count(), AudioSystem.IMPACT_VOICES, "impact pool still capped")
	check(sys.playing_impacts() <= AudioSystem.IMPACT_VOICES, "at most %d impacts sound at once" % AudioSystem.IMPACT_VOICES)
	check(sys.stat_impacts_played >= 500, "all played with limits off (%d)" % sys.stat_impacts_played)
	check(sys.stat_steps_played >= 500, "footsteps played (%d)" % sys.stat_steps_played)
	check_eq(sys.play_impact(Vector3.ZERO, 3, 0.1, false), false, "an inaudible tap is dropped")


func test_ambience_wind_and_rain_dsp() -> void:
	var buf := PackedVector2Array()
	buf.resize(AmbienceSynth.BLOCK)
	var a := AmbienceSynth.new(22050.0, 3)
	check(a.is_silent(), "calm and dry: silent")
	var calm: Array = _render(a, buf, 0.0, 0.0, 0.0)
	check(calm[0] < 1e-4, "calm: no output (%.6f)" % calm[0])
	var breeze: Array = _render(AmbienceSynth.new(22050.0, 3), buf, 4.0, 0.0, 0.0)
	var gale: Array = _render(AmbienceSynth.new(22050.0, 3), buf, 20.0, 0.0, 0.0)
	check(breeze[0] > 0.003, "breeze audible (rms %.4f)" % breeze[0])
	check(gale[0] > breeze[0] * 2.0, "gale much louder than breeze (%.4f vs %.4f)" % [gale[0], breeze[0]])
	check(gale[1] > breeze[1], "gale brighter (zcr %.0f vs %.0f)" % [gale[1], breeze[1]])
	var gale_in: Array = _render(AmbienceSynth.new(22050.0, 3), buf, 20.0, 0.0, 1.0)
	check(gale_in[0] < gale[0] * 0.6, "wind quieter indoors (%.4f vs %.4f)" % [gale_in[0], gale[0]])
	check(gale_in[1] < gale[1], "wind muffled indoors")
	var drizzle: Array = _render(AmbienceSynth.new(22050.0, 3), buf, 0.0, 0.15, 0.0)
	var pour: Array = _render(AmbienceSynth.new(22050.0, 3), buf, 0.0, 1.0, 0.0)
	check(drizzle[0] > 0.005, "drizzle audible")
	check(pour[0] > drizzle[0] * 1.5, "downpour louder than drizzle (%.4f vs %.4f)" % [pour[0], drizzle[0]])
	check(pour[1] > 2000.0, "rain is a bright hiss (zcr %.0f)" % pour[1])
	var pour_in: Array = _render(AmbienceSynth.new(22050.0, 3), buf, 0.0, 1.0, 1.0)
	check(pour_in[0] < pour[0] and pour_in[1] < pour[1] * 0.5, "rain muffled indoors (rms %.4f zcr %.0f)" % [pour_in[0], pour_in[1]])
	check(gale[2] and pour[2], "samples finite and within [-1, 1]")
	# Cost of running this DSP live (why the game plays pre-rendered loops instead).
	var c := AmbienceSynth.new(22050.0, 5)
	c.wind_speed = 12.0
	c.rain = 0.8
	var t0: int = Time.get_ticks_usec()
	for i: int in 22050 / AmbienceSynth.BLOCK:
		c.fill(buf, AmbienceSynth.BLOCK)
	var ms: float = float(Time.get_ticks_usec() - t0) * 0.001
	print("    live ambience DSP would cost %.3f ms per 60 Hz frame (not used live)" % (ms / 60.0))


func test_ambience_loops_seamless() -> void:
	var loop: PackedVector2Array = AmbienceSynth.render_loop(12.0, 0.0, 1.0, 4)
	check_eq(loop.size(), 22050, "one second loop")
	var e: float = 0.0
	var jump: float = 0.0
	for i: int in loop.size():
		e += loop[i].length_squared()
		if i > 0:
			jump = maxf(jump, (loop[i] - loop[i - 1]).length())
	var rms: float = sqrt(e / (2.0 * loop.size()))
	check_near(rms, 0.16, 0.02, "normalized level")
	var seam: float = (loop[0] - loop[loop.size() - 1]).length()
	check(seam <= jump * 1.01, "the seam is no bigger than any step inside the loop (%.4f vs %.4f)" % [seam, jump])
	check(loop == AmbienceSynth.render_loop(12.0, 0.0, 1.0, 4), "deterministic")
	var w: AudioStreamWAV = SoundSynth.to_wav_loop(loop)
	check(w.stereo and w.loop_mode == AudioStreamWAV.LOOP_FORWARD and w.loop_end == loop.size(), "looping stereo wav")
	check_eq(w.data.size(), loop.size() * 4, "16-bit stereo data size")


func test_ambience_modulation_from_weather() -> void:
	var sys := AudioSystem.new()
	add(sys)
	var levels: Callable = func(wind: float, rain: float, inside: bool) -> Array:
		sys.wind_speed = wind
		sys.rain = rain
		sys.indoor = inside
		var wsum: float = 0.0
		var pitch: float = 0.0
		for i: int in 600:    # 10 s at 60 Hz: past the glides, averaged over gusts
			sys.update_ambience(1.0 / 60.0)
			if i >= 300:
				wsum += sys.wind_level
				pitch += sys.wind_pitch
		return [wsum / 300.0, pitch / 300.0, sys.bed_gain[2] + sys.bed_gain[3], sys.bed_gain.duplicate(), sys.indoor_amount]
	var calm: Array = levels.call(0.0, 0.0, false)
	check(calm[0] < 1e-3 and calm[2] < 1e-3 and calm[3][0] + calm[3][1] < 1e-3, "calm and dry: silent")
	var breeze: Array = levels.call(4.0, 0.0, false)
	var gale: Array = levels.call(20.0, 0.0, false)
	check(breeze[0] > 0.02, "breeze audible (%.3f)" % breeze[0])
	check(gale[0] > breeze[0] * 2.5, "gale much louder (%.3f vs %.3f)" % [gale[0], breeze[0]])
	check(gale[1] > breeze[1], "gale brighter (pitch %.2f vs %.2f)" % [gale[1], breeze[1]])
	check(breeze[3][0] > breeze[3][1], "breeze uses the breeze loop")
	check(gale[3][1] > gale[3][0], "gale uses the gale loop")
	var gale_in: Array = levels.call(20.0, 0.0, true)
	check(gale_in[0] < gale[0] * 0.5, "wind quieter indoors")
	check(gale_in[4] > 0.99, "indoors")
	var lp: AudioEffectLowPassFilter = AudioBuses.ambience_lowpass()
	check(lp != null and lp.cutoff_hz < 1000.0, "ambience low-pass closed indoors")
	check(AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index(AudioBuses.AMBIENCE), 0), "low-pass enabled indoors")
	var drizzle: Array = levels.call(0.0, 0.15, false)
	var pour: Array = levels.call(0.0, 1.0, false)
	check(drizzle[2] > 0.05 and pour[2] > drizzle[2] * 1.5, "rain level with intensity (%.3f vs %.3f)" % [drizzle[2], pour[2]])
	check(drizzle[3][2] > drizzle[3][3] and pour[3][3] > pour[3][2], "light / heavy rain loops")
	check(not AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index(AudioBuses.AMBIENCE), 0), "low-pass open outdoors")
	# Per-frame cost.
	var t0: int = Time.get_ticks_usec()
	for i: int in 1000:
		sys.update_ambience(1.0 / 60.0)
	var us: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("    ambience update: %.1f us per frame" % us)
	check(us < 200.0, "ambience update is cheap (%.1f us)" % us)


## Renders ~1.5 s (after a 1 s settle) and returns [rms, zcr, finite&bounded].
func _render(a: AmbienceSynth, buf: PackedVector2Array, wind: float, rain: float, indoor: float) -> Array:
	a.wind_speed = wind
	a.rain = rain
	a.indoor = indoor
	a.snap()
	var n: int = AmbienceSynth.BLOCK
	for i: int in 86:
		a.fill(buf, n)
	var mono := PackedFloat32Array()
	var ok: bool = true
	for i: int in 130:
		a.fill(buf, n)
		for v: Vector2 in buf:
			if is_nan(v.x) or is_nan(v.y) or absf(v.x) > 1.0 or absf(v.y) > 1.0:
				ok = false
			mono.append((v.x + v.y) * 0.5)
	return [SoundSynth.rms(mono), SoundSynth.zero_crossing_rate(mono, 22050), ok]


func test_footstep_tracker_timing() -> void:
	var walk: int = _walk_steps(1.6, 10.0, false)
	var run: int = _walk_steps(5.5, 10.0, false)
	var stride_w: float = FootstepTracker.stride_for_speed(1.6)
	var stride_r: float = FootstepTracker.stride_for_speed(5.5)
	check(absi(walk - int(10.0 / stride_w + 0.5)) <= 1, "walking 10 m: %d steps (stride %.2f m)" % [walk, stride_w])
	check(absi(run - int(10.0 / stride_r + 0.5)) <= 1, "running 10 m: %d steps (stride %.2f m)" % [run, stride_r])
	check(run < walk, "running takes fewer, longer strides")
	check(FootstepTracker.intensity_for_speed(5.5, false) > FootstepTracker.intensity_for_speed(1.6, false), "running is louder")
	check(FootstepTracker.intensity_for_speed(1.0, true) < FootstepTracker.intensity_for_speed(1.0, false) * 0.6, "crouching is quieter")
	check(FootstepTracker.intensity_for_speed(1.0, true) < FootstepTracker.intensity_for_speed(1.6, false), "crouch-walk quieter than walking")
	# Jump: take-off scuff, then landing.
	var t := FootstepTracker.new()
	var p := Vector3.ZERO
	t.update(p, Vector3.ZERO, true, false, false)
	check_eq(t.update(p + Vector3(0, 0.05, 0), Vector3(0, 3.6, 0), false, false, false), FootstepTracker.Event.JUMP, "take-off")
	t.update(p + Vector3(0, 0.6, 0), Vector3(0, -3.0, 0), false, false, false)
	check_eq(t.update(p, Vector3.ZERO, true, false, false), FootstepTracker.Event.LAND, "landing")
	var soft: float = t.last_intensity
	t.update(p + Vector3(0, 2, 0), Vector3(0, -7.5, 0), false, false, false)
	t.update(p, Vector3.ZERO, true, false, false)
	check(t.last_intensity > soft, "a longer fall lands harder")
	t.update(p, Vector3(0, -0.5, 0), false, false, false)
	check_eq(t.update(p, Vector3.ZERO, true, false, false), FootstepTracker.Event.NONE, "stepping off a curb is no landing")
	# Swimming strokes.
	var sw := FootstepTracker.new()
	var strokes: int = 0
	for i: int in 300:
		if sw.update(Vector3(0, 0, -i * 1.2 / 60.0), Vector3(0, 0, -1.2), false, false, true) == FootstepTracker.Event.SWIM:
			strokes += 1
	check(strokes >= 4 and strokes <= 6, "swimming 6 m: %d strokes" % strokes)


func _walk_steps(speed: float, dist: float, crouch: bool) -> int:
	var t := FootstepTracker.new()
	var n: int = 0
	var ticks: int = int(dist / speed * 60.0)
	t.update(Vector3.ZERO, Vector3.ZERO, true, crouch, false)
	for i: int in ticks:
		var p := Vector3(0, 0, -speed * (i + 1) / 60.0)
		if t.update(p, Vector3(0, 0, -speed), true, crouch, false) == FootstepTracker.Event.STEP:
			n += 1
	return n


func test_volume_settings_persist_and_drive_buses() -> void:
	var st: Node = tree.root.get_node("Settings")
	var old: Dictionary = st.values.duplicate()
	var old_path: String = st.save_path
	st.save_path = SimHarness.scratch_root().path_join("test_audio_settings.cfg")
	st.set_value("master_volume", 0.5, false)
	st.set_value("effects_volume", 0.25, false)
	st.set_value("ambience_volume", 0.0, false)
	st.set_value("audio_mute", false)
	var m: int = AudioServer.get_bus_index(AudioBuses.MASTER)
	var e: int = AudioServer.get_bus_index(AudioBuses.EFFECTS)
	var a: int = AudioServer.get_bus_index(AudioBuses.AMBIENCE)
	check(e > 0 and a > 0, "Effects and Ambience buses exist")
	check_eq(AudioServer.get_bus_send(e), AudioBuses.MASTER, "effects -> master")
	check_eq(AudioServer.get_bus_send(a), AudioBuses.MASTER, "ambience -> master")
	check_near(AudioServer.get_bus_volume_db(m), linear_to_db(0.5), 0.01, "master volume")
	check_near(AudioServer.get_bus_volume_db(e), linear_to_db(0.25), 0.01, "effects volume")
	check(AudioServer.is_bus_mute(a), "ambience at 0 is muted")
	check(not AudioServer.is_bus_mute(m), "master not muted")
	st.set_value("audio_mute", true)
	check(AudioServer.is_bus_mute(m), "mute mutes master")
	check_eq(st.get_i("preset"), int(old["preset"]), "audio options do not switch the quality preset to Custom")
	check_eq(st.save_to_disk(), OK, "saved")
	# A fresh Settings instance loads them back.
	var fresh: Node = (st.get_script() as GDScript).new()
	fresh.save_path = st.save_path
	check_eq(fresh.load_from_disk(), OK, "loaded")
	check_near(fresh.get_f("master_volume"), 0.5, 1e-6, "master persisted")
	check_near(fresh.get_f("effects_volume"), 0.25, 1e-6, "effects persisted")
	check_near(fresh.get_f("ambience_volume"), 0.0, 1e-6, "ambience persisted")
	check_eq(fresh.get_b("audio_mute"), true, "mute persisted")
	fresh.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(st.save_path))
	st.save_path = old_path
	st.values = old
	st.apply()
	check(not AudioServer.is_bus_mute(m), "restored")
	# The settings screen offers sliders for the three volumes.
	for k: String in ["master_volume", "effects_volume", "ambience_volume"]:
		check(SettingsScreen.RANGES.has(k), "settings screen range for " + k)


# --- end to end -------------------------------------------------------------------------

func test_ipc_suburb_audio_footsteps() -> void:
	await _suburb_audio("ipc")


func test_native_suburb_audio_footsteps() -> void:
	await _suburb_audio("native")


func _suburb_audio(transport: String) -> void:
	var why: String = SimHarness.unavailable(transport)
	if why != "":
		skip(why)
		return
	var h := SimWorldHarness.new(self)
	if not await h.start(transport, SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		await h.stop()
		return
	check(h.world.audio != null and h.world.audio.get_parent() == h.world, "SimWorld adds the audio system")
	var settled: bool = await h.settle(90000)
	check(settled, "suburb streamed")
	SoundBank.wait_shared()
	var audio: AudioSystem = h.world.audio
	check(audio.bank.ready, "sound bank ready")
	# The spawn is on a sidewalk: concrete underfoot.
	var spawn: Vector3 = h.local_spawn()
	check_eq(audio.surface_at(spawn + Vector3(0, 0.02, 0)), SoundSynth.Surface.CONCRETE, "sidewalk at the spawn sounds like concrete")
	# Swap the viewer camera for the player rig and walk.
	var player := PlayerController.new()
	player.name = "Player"
	player.world = SimInteraction.new(h.world)
	h.world.add_child(player)
	player.teleport(spawn + Vector3(0, 0.05, 0), 0.0)
	h.world.viewer = player
	player.camera.current = true
	await physics_frames(20)
	var p0: Vector3 = player.global_position
	var travelled: float = 0.0
	var surfaces: Dictionary = {}
	var steps0: int = audio.stat_player_steps
	Input.action_press("move_forward")
	var last: Vector3 = p0
	for i: int in 420:
		if i % 105 == 0:
			player.yaw += PI * 0.5 if i > 0 else 0.0
		if i == 210:
			Input.action_press("sprint")
		await tree.physics_frame
		travelled += Vector2(player.global_position.x - last.x, player.global_position.z - last.z).length()
		last = player.global_position
		if audio.last_step_surface >= 0:
			surfaces[audio.last_step_surface] = true
	Input.action_release("move_forward")
	Input.action_release("sprint")
	var steps: int = audio.stat_player_steps - steps0
	print("    %s: walked %.1f m, %d footsteps, surfaces %s, %s" % [transport, travelled, steps, str(surfaces.keys().map(func(s: int) -> String: return SoundSynth.SURFACE_NAMES[s])), audio.summary()])
	check(travelled > 4.0, "the player walked (%.1f m)" % travelled)
	check(steps >= int(travelled / 1.4), "footsteps from distance walked (%d for %.1f m)" % [steps, travelled])
	check(audio.stat_steps_played >= steps, "footstep sounds started")
	# Weather reaches the ambience; a strike schedules thunder.
	var s := EnvState.new()
	s.wind = Vector3(9.0, 0.0, 0.0)
	s.rain = 0.7
	s.lightning = 1.5
	# Detach the core's 4 Hz EnvState pushes while the synthetic state is
	# checked: on a slow machine a real push landed within the 3 frames.
	h.client.env_state.disconnect(h.world._on_env)
	h.world._on_env(s)
	await frames(3)
	check_near(audio.wind_speed, 9.0, 1e-3, "wind speed from EnvState")
	check_near(audio.rain, 0.7, 1e-3, "rain from EnvState")
	h.client.env_state.connect(h.world._on_env)
	check(audio.stat_thunder_scheduled >= 1, "strike scheduled thunder")
	check(h.world.env.stat_strikes >= 1 and h.world.env.flash_value() > 0.0, "the same strike flashed (%d strikes, flash %.2f)" % [h.world.env.stat_strikes, h.world.env.flash_value()])
	# Breaking a component near the player makes a break sound.
	var played0: int = audio.stat_impacts_played
	var b: SimBuilding = h.world.buildings.nearest_building(player.global_position)
	var broke: bool = false
	if b != null:
		for i: int in b.count():
			if b.states[i] == 0 and b.kind(i) == SimBuilding.KIND_WINDOW_GLASS and h.world.buildings.has_collision(b.id, i):
				broke = h.world.buildings.destroy_component(b.id, i, Vector3(0, 0, 30))
				break
	if broke:
		check(audio.stat_impacts_played > played0 or audio.stat_impacts_dropped > 0, "window break produced a sound (or was culled by distance)")
		check_eq(audio.last_impact_class, SoundSynth.Impact.GLASS, "glass shatter selected")
	await physics_frames(30)
	# Average, not max: single-frame wall-clock spikes on a shared machine are scheduling noise.
	check(audio.stat_ambience_ms_avg < 0.2, "ambience update stayed cheap (avg %.3f ms, max %.3f)" % [audio.stat_ambience_ms_avg, audio.stat_ambience_ms_max])
	check(audio.bed_gain[0] + audio.bed_gain[1] > 0.0 and audio.bed_gain[2] + audio.bed_gain[3] > 0.0, "wind and rain beds playing")
	await h.stop()
