class_name AudioBuses
extends RefCounted
## The game's audio buses, created from code (the project has no bus layout):
## Master <- Effects (impacts, footsteps) and Master <- Ambience (wind, rain,
## thunder; one low-pass effect for indoors). Volumes come from the Settings
## autoload (linear 0..1 sliders, converted to dB; 0 = silent) and
## `audio_mute` mutes Master.

const MASTER: StringName = &"Master"
const EFFECTS: StringName = &"Effects"
const AMBIENCE: StringName = &"Ambience"


## Creates the Effects and Ambience buses if missing. Idempotent.
static func ensure() -> void:
	for bus: StringName in [EFFECTS, AMBIENCE]:
		if AudioServer.get_bus_index(bus) >= 0:
			continue
		AudioServer.add_bus()
		var idx: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus)
		AudioServer.set_bus_send(idx, MASTER)
		if bus == AMBIENCE:
			# Indoor muffling (AudioSystem drives the cutoff, enabled only inside).
			var lp := AudioEffectLowPassFilter.new()
			lp.cutoff_hz = 20000.0
			AudioServer.add_bus_effect(idx, lp, 0)
			AudioServer.set_bus_effect_enabled(idx, 0, false)


## The Ambience bus low-pass (indoor muffling).
static func ambience_lowpass() -> AudioEffectLowPassFilter:
	ensure()
	var idx: int = AudioServer.get_bus_index(AMBIENCE)
	if AudioServer.get_bus_effect_count(idx) == 0:
		return null
	return AudioServer.get_bus_effect(idx, 0) as AudioEffectLowPassFilter


static func linear_db(v: float) -> float:
	return -80.0 if v <= 0.0001 else linear_to_db(clampf(v, 0.0, 1.0))


## Applies linear volumes (0..1) and the mute flag to the buses.
static func apply(master: float, effects: float, ambience: float, mute: bool) -> void:
	ensure()
	var m: int = AudioServer.get_bus_index(MASTER)
	AudioServer.set_bus_volume_db(m, linear_db(master))
	AudioServer.set_bus_mute(m, mute or master <= 0.0001)
	var e: int = AudioServer.get_bus_index(EFFECTS)
	AudioServer.set_bus_volume_db(e, linear_db(effects))
	AudioServer.set_bus_mute(e, effects <= 0.0001)
	var a: int = AudioServer.get_bus_index(AMBIENCE)
	AudioServer.set_bus_volume_db(a, linear_db(ambience))
	AudioServer.set_bus_mute(a, ambience <= 0.0001)
