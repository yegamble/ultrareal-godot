class_name AmbienceSynth
extends RefCounted
## Wind + rain DSP (stereo), filled block by block into a reused
## PackedVector2Array. Pure DSP, no nodes, unit-testable. It is too heavy
## for GDScript to run live every frame (~0.8 ms per 60 Hz frame on an M2),
## so [method render_loop] renders seamless loops offline (SoundBank, worker
## thread) that the AudioSystem modulates live (gusts, level, brightness,
## indoor low-pass); [method fill] can still stream directly if wanted.
##
## Wind: white noise (a precomputed table, decorrelated L/R read offsets)
## through a resonant band-pass (TPT SVF) whose centre rises with wind speed
## (brighter, more whistle at gale force) plus a low rumble; amplitude follows
## a gust LFO (two slow incommensurate sines + a random walk) scaled by speed.
## Rain: dense high-passed hiss for the wash plus random drop transients
## (short decaying noise ticks, panned), density and level from intensity.
## Indoors: both go through an extra low-pass (muffled through walls / on the
## roof) and get quieter. Parameters glide per block; gains ramp per sample.

const BLOCK: int = 256
const NOISE_SIZE: int = 1 << 15

var rate: float = 22050.0
## Targets (set by the audio system from EnvState / interior check).
var wind_speed: float = 0.0     ## m/s
var rain: float = 0.0           ## 0..1
var indoor: float = 0.0         ## 0 outdoors .. 1 inside
## Gust modulation of the wind level (off for loops: the player applies gusts live).
var gusts: bool = true

var _noise := PackedFloat32Array()
var _ni: int = 0
var _rng := RandomNumberGenerator.new()
var _t: float = 0.0
var _walk: float = 0.0
# smoothed parameters
var _ws: float = 0.0
var _rn: float = 0.0
var _in: float = 0.0
var _wind_gain: float = 0.0
var _rain_gain: float = 0.0
# filter states: wind band-pass L/R, wind rumble, rain hiss L/R, indoor LP L/R
var _wl1: float = 0.0
var _wl2: float = 0.0
var _wr1: float = 0.0
var _wr2: float = 0.0
var _rum: float = 0.0
var _hl: float = 0.0
var _hr: float = 0.0
var _ml: float = 0.0
var _mr: float = 0.0
var _drop: float = 0.0
var _drop_pan: float = 0.5
var _drop_lp: float = 0.0


func _init(p_rate: float = 22050.0, seed: int = 1) -> void:
	rate = p_rate
	_rng.seed = seed
	_noise.resize(NOISE_SIZE)
	for i: int in NOISE_SIZE:
		_noise[i] = _rng.randf_range(-1.0, 1.0)


## True when nothing is audible (the caller may push silence without DSP).
func is_silent() -> bool:
	return _wind_gain < 1e-4 and _rain_gain < 1e-4 and _target_wind_gain() < 1e-4 and _target_rain_gain() < 1e-4


func _target_wind_gain() -> float:
	var s: float = clampf(wind_speed / 22.0, 0.0, 1.0)
	return 0.55 * pow(s, 1.25) * lerpf(1.0, 0.3, _in)


func _target_rain_gain() -> float:
	return 0.38 * pow(clampf(rain, 0.0, 1.0), 0.6) * lerpf(1.0, 0.55, _in)


## Fills [param frames] (<= buf.size()) stereo frames of [param buf].
func fill(buf: PackedVector2Array, frames: int) -> void:
	var dt: float = float(frames) / rate
	_t += dt
	# Parameter glide (~0.5 s) and gust model, once per block.
	var k: float = 1.0 - exp(-dt / 0.5)
	_ws += (maxf(wind_speed, 0.0) - _ws) * k
	_rn += (clampf(rain, 0.0, 1.0) - _rn) * k
	_in += (clampf(indoor, 0.0, 1.0) - _in) * (1.0 - exp(-dt / 0.25))
	_walk = clampf(_walk + _rng.randf_range(-1.0, 1.0) * sqrt(dt) * 0.8, -1.0, 1.0)
	var gust: float = clampf(0.62 + 0.22 * sin(_t * 0.37) + 0.14 * sin(_t * 1.13 + 1.7) + 0.25 * _walk, 0.15, 1.25) if gusts else 0.8
	var wg_to: float = _target_wind_gain() * gust
	var rg_to: float = _target_rain_gain()
	var wg: float = _wind_gain
	var rg: float = _rain_gain
	var dwg: float = (wg_to - wg) / frames
	var drg: float = (rg_to - rg) / frames
	_wind_gain = wg_to
	_rain_gain = rg_to
	# Wind band-pass: centre with speed and gust, narrower (whistling) when strong.
	var fc: float = clampf((140.0 + 38.0 * _ws) * (0.75 + 0.45 * gust), 80.0, 2400.0)
	var g: float = tan(PI * fc / rate)
	var kd: float = lerpf(1.3, 0.45, clampf(_ws / 25.0, 0.0, 1.0))
	var a1: float = 1.0 / (1.0 + g * (g + kd))
	var a2: float = g * a1
	var a3: float = g * a2
	var rum_a: float = 1.0 - exp(-TAU * 70.0 / rate)
	# Rain hiss: one-pole high-pass around 2.5 kHz; drops at intensity-scaled density.
	var hp_a: float = exp(-TAU * 2500.0 / rate)
	var p_drop: float = _rn * 120.0 / rate
	var drop_decay: float = exp(-1.0 / (0.006 * rate))
	# Indoor muffling: one-pole low-pass from ~9 kHz (open) down to ~500 Hz.
	var lp_fc: float = lerpf(9000.0, 500.0, _in)
	var lp_a: float = 1.0 - exp(-TAU * lp_fc / rate)
	var noise: PackedFloat32Array = _noise
	var mask: int = NOISE_SIZE - 1
	var ni: int = _ni
	var wl1: float = _wl1
	var wl2: float = _wl2
	var wr1: float = _wr1
	var wr2: float = _wr2
	var rum: float = _rum
	var hl: float = _hl
	var hr: float = _hr
	var ml: float = _ml
	var mr: float = _mr
	var drop: float = _drop
	var pan: float = _drop_pan
	var dlp: float = _drop_lp
	for i: int in frames:
		var nl: float = noise[ni]
		var nr: float = noise[(ni + 9973) & mask]
		var nh: float = noise[(ni + 20011) & mask]
		ni = (ni + 1) & mask
		# wind L
		var v3: float = nl - wl2
		var v1: float = a1 * wl1 + a2 * v3
		var v2: float = wl2 + a2 * wl1 + a3 * v3
		wl1 = 2.0 * v1 - wl1
		wl2 = 2.0 * v2 - wl2
		var bl: float = v1 * kd
		# wind R
		v3 = nr - wr2
		var u1: float = a1 * wr1 + a2 * v3
		var u2: float = wr2 + a2 * wr1 + a3 * v3
		wr1 = 2.0 * u1 - wr1
		wr2 = 2.0 * u2 - wr2
		var br: float = u1 * kd
		rum += (nh - rum) * rum_a
		var r: float = rum * 3.0
		# rain hiss (high-pass = x - lowpass)
		hl = hl * hp_a + nh * (1.0 - hp_a)
		hr = hr * hp_a + nl * (1.0 - hp_a)
		var sl: float = (nh - hl) * 0.55
		var sr: float = (nl - hr) * 0.55
		# drops
		if p_drop > 0.0 and _rng.randf() < p_drop:
			drop = _rng.randf_range(0.6, 1.8)
			pan = _rng.randf()
		drop *= drop_decay
		dlp += (nr - dlp) * 0.6
		var d: float = dlp * drop
		sl += d * (1.0 - pan)
		sr += d * pan
		wg += dwg
		rg += drg
		var l: float = (bl * 2.2 + r) * wg + sl * rg
		var rr: float = (br * 2.2 + r) * wg + sr * rg
		ml += (l - ml) * lp_a
		mr += (rr - mr) * lp_a
		buf[i] = Vector2(clampf(ml, -1.0, 1.0), clampf(mr, -1.0, 1.0))
	_ni = ni
	_wl1 = wl1
	_wl2 = wl2
	_wr1 = wr1
	_wr2 = wr2
	_rum = rum
	_hl = hl
	_hr = hr
	_ml = ml
	_mr = mr
	_drop = drop
	_drop_pan = pan
	_drop_lp = dlp


## Renders a seamless stereo loop of [param seconds] at fixed wind / rain
## (no gusts, outdoors), normalized to [param target_rms]: the last
## [param xfade_s] are cross-faded into the start so it loops without a click.
static func render_loop(wind: float, rain_amount: float, seconds: float, seed: int, p_rate: float = 22050.0, target_rms: float = 0.16, xfade_s: float = 0.4) -> PackedVector2Array:
	var a := AmbienceSynth.new(p_rate, seed)
	a.gusts = false
	a.wind_speed = wind
	a.rain = rain_amount
	a.snap()
	var buf := PackedVector2Array()
	buf.resize(BLOCK)
	for i: int in 16:   # settle the filters
		a.fill(buf, BLOCK)
	var n: int = int(seconds * p_rate)
	var x: int = int(xfade_s * p_rate)
	var raw := PackedVector2Array()
	raw.resize(n + x + BLOCK)
	var o: int = 0
	while o < n + x:
		a.fill(buf, BLOCK)
		for i: int in BLOCK:
			raw[o + i] = buf[i]
		o += BLOCK
	var out := PackedVector2Array()
	out.resize(n)
	var e: float = 0.0
	for i: int in n:
		var v: Vector2 = raw[i]
		if i < x:
			var t: float = float(i) / x
			v = raw[i] * t + raw[n + i] * (1.0 - t)
		out[i] = v
		e += v.x * v.x + v.y * v.y
	var r: float = sqrt(e / (2.0 * n))
	var g: float = target_rms / r if r > 1e-6 else 0.0
	for i: int in n:
		out[i] = (out[i] * g).clamp(Vector2(-1, -1), Vector2(1, 1))
	return out


## Snaps the smoothed parameters to the targets (tests, teleports).
func snap() -> void:
	_ws = maxf(wind_speed, 0.0)
	_rn = clampf(rain, 0.0, 1.0)
	_in = clampf(indoor, 0.0, 1.0)
