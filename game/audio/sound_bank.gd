class_name SoundBank
extends RefCounted
## The synthesized one-shots as AudioStreamWAV, built once per process from
## fixed seeds (deterministic) on a WorkerThreadPool task: footsteps
## (surface x [constant STEP_VARIANTS]), impacts (class x hit/break x
## [constant IMPACT_VARIANTS]) and thunder (one per distance bucket). Pure
## data: no scene tree access, so building off the main thread is safe.
## [method shared] returns the process-wide bank (building it in the
## background on first use); [member ready] turns true when it is complete.

const STEP_VARIANTS: int = 4
const IMPACT_VARIANTS: int = 2
## Thunder variants are synthesized at these distances (km); a strike uses the nearest.
const THUNDER_KM: PackedFloat32Array = [0.6, 2.0, 5.0, 10.0]
## Ambience loops: [wind m/s, rain 0..1, seconds]. The AudioSystem cross-fades
## breeze/gale by wind speed and light/heavy by rain intensity.
const BED_BREEZE: int = 0
const BED_GALE: int = 1
const BED_RAIN_LIGHT: int = 2
const BED_RAIN_HEAVY: int = 3
const BEDS: Array = [[5.0, 0.0, 6.0], [20.0, 0.0, 6.0], [0.0, 0.25, 4.0], [0.0, 1.0, 4.0]]

var steps: Array = []          # [surface][variant] -> AudioStreamWAV
var impacts: Array = []        # [class][0 hit / 1 break][variant] -> AudioStreamWAV
var thunders: Array[AudioStreamWAV] = []
## Seamless stereo ambience loops, see [constant BEDS].
var beds: Array[AudioStreamWAV] = []
var ready: bool = false
var build_ms: float = 0.0

static var _shared: SoundBank
static var _task: int = -1


## The process-wide bank; starts the background build on first call.
static func shared() -> SoundBank:
	if _shared == null:
		_shared = SoundBank.new()
		_task = WorkerThreadPool.add_task(_shared.build, false, "sound bank")
	elif _shared.ready and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	return _shared


## Blocks until the shared bank is complete (tests, loading screens).
static func wait_shared() -> SoundBank:
	var b: SoundBank = shared()
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	return b


## Synthesizes everything (synchronously, on the calling thread).
func build() -> void:
	var t0: int = Time.get_ticks_usec()
	var st: Array = []
	for s: int in SoundSynth.SURFACE_COUNT:
		var vs: Array[AudioStreamWAV] = []
		for v: int in STEP_VARIANTS:
			vs.append(SoundSynth.to_wav(SoundSynth.footstep(s, v)))
		st.append(vs)
	var im: Array = []
	for c: int in SoundSynth.IMPACT_COUNT:
		var hb: Array = []
		for brk: int in 2:
			var vs: Array[AudioStreamWAV] = []
			for v: int in IMPACT_VARIANTS:
				vs.append(SoundSynth.to_wav(SoundSynth.impact(c, brk == 1, v)))
			hb.append(vs)
		im.append(hb)
	var th: Array[AudioStreamWAV] = []
	for i: int in THUNDER_KM.size():
		th.append(SoundSynth.to_wav(SoundSynth.thunder(THUNDER_KM[i], i), SoundSynth.THUNDER_RATE))
	var bd: Array[AudioStreamWAV] = []
	for i: int in BEDS.size():
		var spec: Array = BEDS[i]
		bd.append(SoundSynth.to_wav_loop(AmbienceSynth.render_loop(float(spec[0]), float(spec[1]), float(spec[2]), 11 + i)))
	beds = bd
	steps = st
	impacts = im
	thunders = th
	build_ms = float(Time.get_ticks_usec() - t0) * 0.001
	ready = true


func step(surface: int, variant: int) -> AudioStreamWAV:
	if not ready:
		return null
	var vs: Array = steps[clampi(surface, 0, SoundSynth.SURFACE_COUNT - 1)]
	return vs[posmod(variant, vs.size())]


func impact(cls: int, breaking: bool, variant: int) -> AudioStreamWAV:
	if not ready:
		return null
	var vs: Array = impacts[clampi(cls, 0, SoundSynth.IMPACT_COUNT - 1)][1 if breaking else 0]
	return vs[posmod(variant, vs.size())]


## Index of the thunder variant for a strike [param km] away.
static func thunder_index(km: float) -> int:
	var best: int = 0
	for i: int in THUNDER_KM.size():
		if absf(THUNDER_KM[i] - km) < absf(THUNDER_KM[best] - km):
			best = i
	return best


func thunder(km: float) -> AudioStreamWAV:
	return thunders[thunder_index(km)] if ready else null
