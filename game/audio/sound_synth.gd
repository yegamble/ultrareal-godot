class_name SoundSynth
extends RefCounted
## Procedural one-shot sounds (no samples): footsteps per surface, impacts and
## breaks per material class, thunder per distance. Every generator is a pure
## function of its arguments and a seed (deterministic), returns mono float
## samples in [-1, 1] and is cheap enough to run once at startup on a worker
## thread ([SoundBank]). Also holds the classification and loudness rules
## (surface from TERRAIN aux / building material, impact class from material,
## loudness / pitch from impulse, thunder delay from distance) so they are
## unit-testable without audio hardware.
##
## Building blocks: noise bursts through a TPT state-variable filter (stable
## at any cutoff), exponentially damped sine modes, granular sequences of
## both. Material character comes from the mode frequencies / decay times
## (wood: few low, fast-decaying modes; metal: inharmonic, long; glass: high
## and bright) and the noise band (grass rustle, concrete click, crumble).

const RATE: int = 22050
const THUNDER_RATE: int = 16000
const SPEED_OF_SOUND_KM_S: float = 0.343

## Footstep surfaces.
enum Surface { GRASS, LAWN, DIRT, ASPHALT, CONCRETE, WOOD, TILE, CARPET, METAL, WATER }
const SURFACE_COUNT: int = 10
const SURFACE_NAMES: PackedStringArray = ["grass", "lawn", "dirt", "asphalt", "concrete", "wood", "tile", "carpet", "metal", "water"]

## Impact material classes.
enum Impact { GLASS, WOOD, MASONRY, METAL, SOFT }
const IMPACT_COUNT: int = 5
const IMPACT_NAMES: PackedStringArray = ["glass", "wood", "masonry", "metal", "soft"]

## Impulse (N*s) that plays at full volume per class (lighter classes ring out sooner).
const IMPACT_FULL_NS: PackedFloat32Array = [40.0, 150.0, 400.0, 120.0, 150.0]
## Impulse below which nothing is heard.
const IMPACT_MIN_NS: float = 0.5

# Protocol Material enum (docs/PROTOCOL.md): 0 concrete, 1 reinforced_concrete,
# 2 steel, 3 timber, 4 brick_masonry, 5 glass, 6 gypsum_board, 7 asphalt,
# 8 soil, 9 roof_shingle, 10 stone, 11 fabric, 12 ceramic, 13 plaster_painted,
# 14 vinyl_siding, 15 metal_sheet.
const _MAT_SURFACE: PackedInt32Array = [
	Surface.CONCRETE, Surface.CONCRETE, Surface.METAL, Surface.WOOD, Surface.CONCRETE, Surface.TILE, Surface.WOOD,
	Surface.ASPHALT, Surface.DIRT, Surface.WOOD, Surface.CONCRETE, Surface.CARPET, Surface.TILE, Surface.CONCRETE,
	Surface.WOOD, Surface.METAL,
]
const _MAT_IMPACT: PackedInt32Array = [
	Impact.MASONRY, Impact.MASONRY, Impact.METAL, Impact.WOOD, Impact.MASONRY, Impact.GLASS, Impact.MASONRY,
	Impact.MASONRY, Impact.SOFT, Impact.WOOD, Impact.MASONRY, Impact.SOFT, Impact.MASONRY, Impact.MASONRY,
	Impact.WOOD, Impact.METAL,
]


# --- classification -----------------------------------------------------------------

## Footstep surface of a building / prop material id (protocol Material enum).
static func surface_for_material(mat_id: int) -> int:
	return _MAT_SURFACE[mat_id] if mat_id >= 0 and mat_id < _MAT_SURFACE.size() else Surface.CONCRETE


## Footstep surface of terrain from its TERRAIN aux byte (bits 0-1: 0 natural,
## 1 asphalt road, 2 concrete sidewalk, 3 lawn) and, for natural ground, the
## splat weights (r grass, g soil, b rock, a sand).
static func surface_for_terrain(aux: int, splat: Color) -> int:
	match aux & 3:
		TerrainChunkData.AUX_ROAD:
			return Surface.ASPHALT
		TerrainChunkData.AUX_SIDEWALK:
			return Surface.CONCRETE
		TerrainChunkData.AUX_LAWN:
			return Surface.LAWN
	if splat.r >= maxf(splat.g, maxf(splat.b, splat.a)):
		return Surface.GRASS
	if splat.b > splat.g + splat.a:
		return Surface.CONCRETE   # bare rock: hard, stony steps
	return Surface.DIRT


## Impact class of a material id (protocol Material enum).
static func impact_class(mat_id: int) -> int:
	return _MAT_IMPACT[mat_id] if mat_id >= 0 and mat_id < _MAT_IMPACT.size() else Impact.MASONRY


## Seconds between a strike [param distance_km] away and its thunder
## (PROTOCOL: "delay thunder by distance / 0.343 s").
static func thunder_delay_s(distance_km: float) -> float:
	return maxf(distance_km, 0.0) / SPEED_OF_SOUND_KM_S


## Playback level of thunder: near strikes loud, 15 km about -24 dB.
static func thunder_volume_db(distance_km: float) -> float:
	return -20.0 * log(maxf(distance_km, 0.3) / 0.3) / log(10.0) * 0.72


## Loudness 0..1 of an impact of [param impulse_ns] (N*s) for class [param cls]:
## logarithmic in impulse (perceived loudness), monotonic, 0 below
## [constant IMPACT_MIN_NS], 1 at [constant IMPACT_FULL_NS] and above.
static func impact_loudness(impulse_ns: float, cls: int) -> float:
	if impulse_ns <= IMPACT_MIN_NS:
		return 0.0
	var full: float = IMPACT_FULL_NS[clampi(cls, 0, IMPACT_COUNT - 1)]
	return clampf(log(impulse_ns / IMPACT_MIN_NS) / log(full / IMPACT_MIN_NS), 0.0, 1.0)


static func impact_volume_db(impulse_ns: float, cls: int) -> float:
	var l: float = impact_loudness(impulse_ns, cls)
	return -80.0 if l <= 0.0 else lerpf(-32.0, 0.0, l)


## Pitch scale: harder hits on bigger things sound lower (heavier).
static func impact_pitch(impulse_ns: float, cls: int) -> float:
	return clampf(1.12 - 0.22 * impact_loudness(impulse_ns, cls), 0.85, 1.12)


# --- footsteps ------------------------------------------------------------------------

## One footstep (heel + toe) on [param surface]; [param seed] picks the variant.
static func footstep(surface: int, seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(surface * 7919 + 17, seed))
	var dur: float = 0.42 if surface == Surface.WATER else 0.26
	var out := PackedFloat32Array()
	out.resize(int(dur * RATE))
	var toe: int = int(rng.randf_range(0.055, 0.085) * RATE)
	match surface:
		Surface.GRASS:
			_thud(out, 0, 75.0, 0.03, 0.25)
			_grains(out, 0, 0.07, 9, 1800.0, 5200.0, 0.006, 0.025, 0.5, rng)
			_grains(out, toe, 0.06, 6, 1500.0, 4500.0, 0.006, 0.02, 0.35, rng)
			_burst(out, 0, 0.004, 0.09, 3000.0, 0.5, 1, 0.12, rng)
		Surface.LAWN:
			_thud(out, 0, 70.0, 0.03, 0.3)
			_grains(out, 0, 0.05, 6, 1500.0, 4000.0, 0.005, 0.018, 0.35, rng)
			_grains(out, toe, 0.04, 4, 1300.0, 3500.0, 0.005, 0.015, 0.25, rng)
		Surface.DIRT:
			_thud(out, 0, 85.0, 0.035, 0.45)
			_grains(out, 0, 0.08, 12, 700.0, 2600.0, 0.004, 0.02, 0.45, rng)
			_grains(out, toe, 0.06, 8, 800.0, 3000.0, 0.004, 0.015, 0.35, rng)
		Surface.ASPHALT:
			_thud(out, 0, 82.0, 0.035, 0.55)
			_burst(out, 0, 0.001, 0.03, 2200.0, 0.7, 1, 0.5, rng)
			_burst(out, toe, 0.003, 0.05, 3500.0, 0.6, 2, 0.22, rng)   # gritty scuff
			_grains(out, 0, 0.06, 5, 3000.0, 7000.0, 0.002, 0.006, 0.15, rng)
		Surface.CONCRETE:
			_thud(out, 0, 95.0, 0.03, 0.5)
			_burst(out, 0, 0.0005, 0.016, 2600.0, 0.9, 1, 0.75, rng)    # heel click
			_mode(out, 0, 260.0, 0.03, 0.12)
			_burst(out, toe, 0.0005, 0.012, 3200.0, 0.9, 1, 0.45, rng)
		Surface.WOOD:
			_thud(out, 0, 110.0, 0.04, 0.35)
			_mode(out, 0, rng.randf_range(150.0, 190.0), 0.07, 0.45)
			_mode(out, 0, rng.randf_range(330.0, 420.0), 0.045, 0.3)
			_mode(out, 0, rng.randf_range(800.0, 950.0), 0.025, 0.12)
			_burst(out, 0, 0.0005, 0.01, 2000.0, 0.8, 1, 0.35, rng)
			_mode(out, toe, rng.randf_range(170.0, 210.0), 0.05, 0.25)
			_burst(out, toe, 0.0005, 0.008, 2400.0, 0.8, 1, 0.2, rng)
		Surface.TILE:
			_burst(out, 0, 0.0003, 0.008, 3800.0, 1.0, 2, 0.8, rng)
			_mode(out, 0, rng.randf_range(1800.0, 2100.0), 0.035, 0.12)
			_mode(out, 0, rng.randf_range(3000.0, 3400.0), 0.02, 0.08)
			_thud(out, 0, 120.0, 0.02, 0.3)
			_burst(out, toe, 0.0003, 0.006, 4200.0, 1.0, 2, 0.5, rng)
		Surface.CARPET:
			_thud(out, 0, 65.0, 0.045, 0.5)
			_burst(out, 0, 0.004, 0.05, 320.0, 0.7, 0, 0.6, rng)
			_burst(out, toe, 0.004, 0.04, 380.0, 0.7, 0, 0.35, rng)
		Surface.METAL:
			_burst(out, 0, 0.0005, 0.01, 3000.0, 0.8, 1, 0.5, rng)
			var f0: float = rng.randf_range(380.0, 460.0)
			for r: float in [1.0, 2.76, 5.4, 8.9]:
				_mode(out, 0, f0 * r, 0.16 / sqrt(r), 0.22 / r)
			_thud(out, 0, 90.0, 0.03, 0.4)
			_mode(out, toe, f0 * 1.04, 0.1, 0.12)
		Surface.WATER:
			_burst(out, 0, 0.01, 0.14, 900.0, 0.6, 1, 0.55, rng)
			_burst(out, 0, 0.005, 0.1, 2600.0, 0.7, 1, 0.35, rng)
			for i: int in rng.randi_range(3, 6):
				_chirp(out, int(rng.randf_range(0.02, 0.25) * RATE), rng.randf_range(350.0, 600.0), rng.randf_range(800.0, 1400.0), rng.randf_range(0.015, 0.04), rng.randf_range(0.08, 0.2))
		_:
			_thud(out, 0, 90.0, 0.03, 0.5)
	_finish(out, 0.9, 0.004)
	return out


# --- impacts ----------------------------------------------------------------------------

## An impact (hit) or a break of a component of class [param cls].
static func impact(cls: int, breaking: bool, seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(cls * 131 + 7, int(breaking), seed))
	var dur: float = 0.35
	match cls:
		Impact.GLASS:
			dur = 1.0 if breaking else 0.4
		Impact.WOOD:
			dur = 0.7 if breaking else 0.3
		Impact.MASONRY:
			dur = 1.1 if breaking else 0.4
		Impact.METAL:
			dur = 1.4 if breaking else 1.0
	var out := PackedFloat32Array()
	out.resize(int(dur * RATE))
	match cls:
		Impact.GLASS:
			if breaking:
				_burst(out, 0, 0.0005, 0.03, 4500.0, 0.8, 2, 1.0, rng)          # crack
				_thud(out, 0, 140.0, 0.03, 0.25)
				var n: int = rng.randi_range(28, 40)
				for i: int in n:
					var t: float = pow(rng.randf(), 2.2) * (dur - 0.15)    # dense first, then sparse
					var a: float = rng.randf_range(0.15, 0.5) * (1.0 - t / dur)
					var f: float = rng.randf_range(2200.0, 8500.0)
					_mode(out, int(t * RATE), f, rng.randf_range(0.02, 0.09), a)
					_burst(out, int(t * RATE), 0.0003, 0.004, f, 1.2, 2, a * 0.6, rng)
			else:
				_burst(out, 0, 0.0003, 0.006, 4000.0, 1.0, 2, 0.6, rng)
				var g0: float = rng.randf_range(2300.0, 2900.0)
				for r: float in [1.0, 1.59, 2.31]:
					_mode(out, 0, g0 * r, 0.18 / r, 0.35 / r)
				_thud(out, 0, 160.0, 0.02, 0.2)
		Impact.WOOD:
			var w0: float = rng.randf_range(170.0, 230.0)
			_thud(out, 0, 95.0, 0.05, 0.5)
			_mode(out, 0, w0, 0.09, 0.55)
			_mode(out, 0, w0 * 2.3, 0.06, 0.35)
			_mode(out, 0, w0 * 4.4, 0.035, 0.18)
			_burst(out, 0, 0.0005, 0.012, 1800.0, 0.8, 1, 0.5, rng)
			if breaking:
				var t: float = 0.0
				for i: int in rng.randi_range(4, 7):                       # splinters
					t += rng.randf_range(0.008, 0.035)
					_burst(out, int(t * RATE), 0.0003, rng.randf_range(0.004, 0.012), rng.randf_range(1500.0, 4500.0), 1.0, 1, rng.randf_range(0.4, 0.9), rng)
				_burst(out, int(0.02 * RATE), 0.02, 0.25, 900.0, 0.5, 1, 0.25, rng)   # creaking tear
				_mode(out, int(t * RATE), w0 * 0.8, 0.12, 0.35)
		Impact.MASONRY:
			_thud(out, 0, rng.randf_range(55.0, 75.0), 0.12, 0.9)
			_burst(out, 0, 0.002, 0.08, 500.0, 0.6, 0, 0.7, rng)
			_burst(out, 0, 0.0005, 0.02, 1800.0, 0.7, 1, 0.35, rng)
			if breaking:
				var n: int = rng.randi_range(70, 110)
				for i: int in n:                                         # crumble
					var t: float = pow(rng.randf(), 1.6) * (dur - 0.08)
					var a: float = rng.randf_range(0.08, 0.4) * (1.0 - t / dur)
					_burst(out, int(t * RATE), 0.0005, rng.randf_range(0.004, 0.02), rng.randf_range(400.0, 2800.0), 0.8, 1, a, rng)
				_burst(out, 0, 0.02, 0.5, 220.0, 0.6, 0, 0.5, rng)       # rumble
		Impact.METAL:
			var m0: float = rng.randf_range(210.0, 260.0) if breaking else rng.randf_range(300.0, 380.0)
			_burst(out, 0, 0.0005, 0.01, 3500.0, 0.8, 1, 0.6, rng)
			_thud(out, 0, 100.0, 0.04, 0.4)
			var ratios: Array[float] = [1.0, 2.76, 5.4, 8.93, 13.34]
			for k: int in ratios.size():
				var r: float = ratios[k] * rng.randf_range(0.985, 1.015)
				_mode(out, 0, m0 * r, (0.9 if breaking else 0.6) / sqrt(r), 0.4 / sqrt(r))
			if breaking:
				for i: int in 5:                                         # rattle
					var t: float = 0.1 + i * rng.randf_range(0.06, 0.12)
					_mode(out, int(t * RATE), m0 * rng.randf_range(1.8, 3.2), 0.08, 0.2 / (i + 1))
		_:
			_thud(out, 0, 60.0, 0.06, 0.8)
			_burst(out, 0, 0.004, 0.07, 260.0, 0.7, 0, 0.7, rng)
	_finish(out, 0.95, 0.003)
	return out


# --- thunder ----------------------------------------------------------------------------

## Thunder heard [param distance_km] from the strike at [constant THUNDER_RATE]:
## near = sharp crack then bright rolling rumble; far = low-passed, longer,
## softer rolls (air absorbs highs; the stroke's length spreads arrival times).
## Normalized; the level comes from [method thunder_volume_db].
static func thunder(distance_km: float, seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(int(distance_km * 100.0), seed))
	var km: float = clampf(distance_km, 0.2, 15.0)
	var dur: float = 3.0 + 0.45 * km
	var n: int = int(dur * THUNDER_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var fc: float = lerpf(1400.0, 120.0, sqrt(km / 15.0))
	# Envelope: a few rolls (gaussian bumps) at random times, decaying overall.
	var rolls: int = rng.randi_range(4, 8)
	var roll_t := PackedFloat32Array()
	var roll_a := PackedFloat32Array()
	var roll_w := PackedFloat32Array()
	var onset: float = lerpf(0.02, 0.6, km / 15.0)
	for i: int in rolls:
		roll_t.append(onset + pow(rng.randf(), 1.4) * dur * 0.6)
		roll_a.append(rng.randf_range(0.4, 1.0))
		roll_w.append(rng.randf_range(0.15, 0.5) * (1.0 + km / 8.0))
	# Brown-ish noise through a 2-pole low-pass (TPT SVF), amplitude-modulated.
	var g: float = tan(PI * fc / THUNDER_RATE)
	var k: float = 1.2
	var a1: float = 1.0 / (1.0 + g * (g + k))
	var a2: float = g * a1
	var a3: float = g * a2
	var ic1: float = 0.0
	var ic2: float = 0.0
	var brown: float = 0.0
	var env_step: int = 64
	var env: float = 0.0
	for i: int in n:
		if i % env_step == 0:
			var t: float = float(i) / THUNDER_RATE
			var e: float = 0.0
			for r: int in rolls:
				var d: float = (t - roll_t[r]) / roll_w[r]
				if d > -3.0 and d < 6.0:
					e += roll_a[r] * (exp(-d * d) if d < 0.0 else exp(-d * 0.7))
			env = e * exp(-t / (dur * 0.45)) * minf(t / maxf(onset, 0.02), 1.0)
		brown = brown * 0.985 + rng.randf_range(-1.0, 1.0) * 0.25
		var v3: float = brown - ic2
		var v1: float = a1 * ic1 + a2 * v3
		var v2: float = ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
		out[i] = v2 * env
	if km < 3.0:
		# The crack: a broadband burst at the start, stronger the nearer.
		var crack := PackedFloat32Array()
		crack.resize(int(0.25 * THUNDER_RATE))
		var cr := RandomNumberGenerator.new()
		cr.seed = rng.seed + 1
		_burst(crack, 0, 0.002, 0.06, 2500.0, 0.5, 1, 1.0, cr, THUNDER_RATE)
		_burst(crack, int(0.03 * THUNDER_RATE), 0.002, 0.09, 1200.0, 0.5, 1, 0.7, cr, THUNDER_RATE)
		var peak: float = _peak(out)
		var w: float = (1.0 - km / 3.0) * maxf(peak, 0.1) * 1.4 / maxf(_peak(crack), 1e-6)
		var off: int = int(onset * THUNDER_RATE)
		for i: int in crack.size():
			if off + i < n:
				out[off + i] += crack[i] * w
	_finish(out, 0.9, 0.02, THUNDER_RATE)
	return out


# --- AudioStreamWAV --------------------------------------------------------------------

## 16-bit mono AudioStreamWAV from float samples (clamped to [-1, 1]).
static func to_wav(samples: PackedFloat32Array, rate: int = RATE) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i: int in samples.size():
		pcm.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = pcm
	return w


## 16-bit stereo looping AudioStreamWAV (ambience beds).
static func to_wav_loop(frames: PackedVector2Array, rate: int = RATE) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(frames.size() * 4)
	for i: int in frames.size():
		var f: Vector2 = frames[i]
		pcm.encode_s16(i * 4, int(clampf(f.x, -1.0, 1.0) * 32767.0))
		pcm.encode_s16(i * 4 + 2, int(clampf(f.y, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = true
	w.data = pcm
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = frames.size()
	return w


## Root mean square (tests, diagnostics).
static func rms(samples: PackedFloat32Array, from: int = 0, to: int = -1) -> float:
	var e: int = samples.size() if to < 0 else mini(to, samples.size())
	var s: float = 0.0
	for i: int in range(from, e):
		s += samples[i] * samples[i]
	return sqrt(s / maxf(float(e - from), 1.0))


## Zero crossings per second: a cheap brightness measure (tests).
static func zero_crossing_rate(samples: PackedFloat32Array, rate: int) -> float:
	var z: int = 0
	for i: int in range(1, samples.size()):
		if (samples[i - 1] < 0.0) != (samples[i] < 0.0):
			z += 1
	return float(z) * rate / maxf(float(samples.size()), 1.0)


# --- building blocks (all add into [param out]) -----------------------------------------

## Noise burst with attack/decay envelope through a TPT state-variable filter
## (mode 0 low-pass, 1 band-pass, 2 high-pass) at [param fc] Hz, damping [param k].
static func _burst(out: PackedFloat32Array, start: int, attack: float, decay: float, fc: float, k: float, mode: int, amp: float, rng: RandomNumberGenerator, rate: int = RATE) -> void:
	var n: int = mini(int((attack + decay * 5.0) * rate), out.size() - start)
	if n <= 0:
		return
	var g: float = tan(PI * minf(fc, rate * 0.45) / rate)
	var a1: float = 1.0 / (1.0 + g * (g + k))
	var a2: float = g * a1
	var a3: float = g * a2
	var ic1: float = 0.0
	var ic2: float = 0.0
	var na: int = maxi(int(attack * rate), 1)
	var dk: float = exp(-1.0 / (decay * rate))
	var env: float = 1.0
	var gain: float = amp * (2.0 if mode == 1 else 1.0) * (k if mode == 1 else 1.0)
	for i: int in n:
		var x: float = rng.randf_range(-1.0, 1.0)
		var v3: float = x - ic2
		var v1: float = a1 * ic1 + a2 * v3
		var v2: float = ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
		var y: float = v2 if mode == 0 else (v1 if mode == 1 else x - k * v1 - v2)
		var e: float
		if i < na:
			e = float(i) / na
		else:
			env *= dk
			e = env
		out[start + i] += y * e * gain


## Exponentially damped sine at [param freq] Hz (decay = time constant, s).
static func _mode(out: PackedFloat32Array, start: int, freq: float, decay: float, amp: float, rate: int = RATE) -> void:
	if freq >= rate * 0.48:
		return
	var n: int = mini(int(decay * 6.0 * rate), out.size() - start)
	var w: float = TAU * freq / rate
	# Recursive oscillator: y[n] = 2 r cos(w) y[n-1] - r^2 y[n-2].
	var r: float = exp(-1.0 / (decay * rate))
	var c: float = 2.0 * r * cos(w)
	var r2: float = r * r
	var y1: float = 0.0
	var y2: float = 0.0
	# Impulse response to x[0] = amp sin(w) is amp r^n sin((n+1) w).
	var a: float = amp * sin(w)
	for i: int in n:
		var y: float = c * y1 - r2 * y2 + (a if i == 0 else 0.0)
		out[start + i] += y
		y2 = y1
		y1 = y


## Low thump: a sine sweeping down an octave with a fast decay (foot / body mass).
static func _thud(out: PackedFloat32Array, start: int, freq: float, decay: float, amp: float, rate: int = RATE) -> void:
	var n: int = mini(int(decay * 6.0 * rate), out.size() - start)
	var ph: float = 0.0
	for i: int in n:
		var t: float = float(i) / rate
		var f: float = freq * (1.0 + exp(-t / (decay * 0.5)))
		ph += TAU * f / rate
		out[start + i] += sin(ph) * exp(-t / decay) * amp * minf(t * 2000.0, 1.0)


## Rising sine blip (water bubbles).
static func _chirp(out: PackedFloat32Array, start: int, f0: float, f1: float, dur: float, amp: float, rate: int = RATE) -> void:
	var n: int = mini(int(dur * rate), out.size() - start)
	var ph: float = 0.0
	for i: int in n:
		var u: float = float(i) / maxf(n, 1)
		ph += TAU * lerpf(f0, f1, u) / rate
		out[start + i] += sin(ph) * amp * sin(PI * u)


## [param count] short band-passed grains spread over [param span] seconds.
static func _grains(out: PackedFloat32Array, start: int, span: float, count: int, f_lo: float, f_hi: float, d_lo: float, d_hi: float, amp: float, rng: RandomNumberGenerator) -> void:
	for i: int in count:
		var t: float = rng.randf() * span
		_burst(out, start + int(t * RATE), 0.0005, rng.randf_range(d_lo, d_hi), rng.randf_range(f_lo, f_hi), 1.0, 1, amp * rng.randf_range(0.4, 1.0), rng)


static func _peak(s: PackedFloat32Array) -> float:
	var p: float = 0.0
	for v: float in s:
		p = maxf(p, absf(v))
	return p


## Normalizes to [param peak], fades the tail out, clamps.
static func _finish(out: PackedFloat32Array, peak: float, fade_s: float, rate: int = RATE) -> void:
	var p: float = _peak(out)
	if p <= 1e-9:
		return
	var s: float = peak / p
	var nf: int = mini(int(fade_s * rate), out.size())
	var n: int = out.size()
	for i: int in n:
		var v: float = out[i] * s
		if i >= n - nf:
			v *= float(n - i) / nf
		out[i] = clampf(v, -1.0, 1.0)
