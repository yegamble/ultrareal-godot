class_name EnvState
extends RefCounted
## Plain data mirror of the protocol's EnvState (0x88) push.
##
## Field order and units follow docs/PROTOCOL.md exactly so the sim client can
## decode a frame straight into this struct ([method decode_payload]) and hand
## it to [method EnvSystem.apply_state]. The local [EnvDriver] produces the
## same struct, so the two sources are interchangeable.

const PAYLOAD_SIZE: int = 8 + 4 + 4 + 12 + 12 + 4 * 9 # = 76 bytes

var sim_time_s: float = 0.0          ## f64 simulation seconds since world start
var time_of_day_h: float = 12.0      ## 0..24 local solar hours
var day_of_year: float = 172.0       ## 0..365
var sun_dir: Vector3 = Vector3.UP    ## unit vector from the ground TOWARDS the sun (+X east, -Z north, +Y up)
var wind: Vector3 = Vector3.ZERO     ## m/s, world space air velocity (the direction the air moves TOWARD)
var temperature_c: float = 15.0
var humidity: float = 0.5            ## 0..1 relative humidity
var cloud_cover: float = 0.3         ## 0..1 fraction of sky
var rain: float = 0.0                ## 0..1 intensity (1 ~ 25 mm/h heavy rain)
var snow: float = 0.0                ## 0..1 intensity of snowfall
var fog: float = 0.0                 ## 0..1 (1 ~ 50 m visibility)
var wetness: float = 0.0             ## 0..1 surface wetness
var snow_depth_m: float = 0.0        ## lying snow depth in meters
var lightning: float = 0.0           ## 0..1 strike activity


## Wind direction as players see it everywhere (HUD, F2 panel): the
## meteorological convention, the compass bearing the wind blows FROM in
## degrees [0, 360), clockwise from north (-Z; 90 = east, +X). A west wind
## (270) moves air toward +X.
static func wind_from_deg(w: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(-w.x, w.z)), 360.0)


## The protocol's EnvControl `wind_dir_deg` (direction the wind blows
## TOWARD, as the core and EnvState.wind define it) for a "from" bearing.
static func toward_deg_from(from_deg: float) -> float:
	return fposmod(from_deg + 180.0, 360.0)


func duplicate_state() -> EnvState:
	var s := EnvState.new()
	s.copy_from(self)
	return s


func copy_from(o: EnvState) -> void:
	sim_time_s = o.sim_time_s
	time_of_day_h = o.time_of_day_h
	day_of_year = o.day_of_year
	sun_dir = o.sun_dir
	wind = o.wind
	temperature_c = o.temperature_c
	humidity = o.humidity
	cloud_cover = o.cloud_cover
	rain = o.rain
	snow = o.snow
	fog = o.fog
	wetness = o.wetness
	snow_depth_m = o.snow_depth_m
	lightning = o.lightning


## Decodes the EnvState payload (everything after the 12-byte frame header).
## Returns null if the buffer is too short.
static func decode_payload(bytes: PackedByteArray, offset: int = 0) -> EnvState:
	if bytes.size() - offset < PAYLOAD_SIZE:
		return null
	var s := EnvState.new()
	var o: int = offset
	s.sim_time_s = bytes.decode_double(o); o += 8
	s.time_of_day_h = bytes.decode_float(o); o += 4
	s.day_of_year = bytes.decode_float(o); o += 4
	s.sun_dir = Vector3(bytes.decode_float(o), bytes.decode_float(o + 4), bytes.decode_float(o + 8)); o += 12
	s.wind = Vector3(bytes.decode_float(o), bytes.decode_float(o + 4), bytes.decode_float(o + 8)); o += 12
	s.temperature_c = bytes.decode_float(o); o += 4
	s.humidity = bytes.decode_float(o); o += 4
	s.cloud_cover = bytes.decode_float(o); o += 4
	s.rain = bytes.decode_float(o); o += 4
	s.snow = bytes.decode_float(o); o += 4
	s.fog = bytes.decode_float(o); o += 4
	s.wetness = bytes.decode_float(o); o += 4
	s.snow_depth_m = bytes.decode_float(o); o += 4
	s.lightning = bytes.decode_float(o)
	return s


## Encodes in protocol layout (used by tests and by a future local loopback).
func encode_payload() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(PAYLOAD_SIZE)
	var o: int = 0
	b.encode_double(o, sim_time_s); o += 8
	b.encode_float(o, time_of_day_h); o += 4
	b.encode_float(o, day_of_year); o += 4
	for v: Vector3 in [sun_dir, wind]:
		b.encode_float(o, v.x); b.encode_float(o + 4, v.y); b.encode_float(o + 8, v.z); o += 12
	for f: float in [temperature_c, humidity, cloud_cover, rain, snow, fog, wetness, snow_depth_m, lightning]:
		b.encode_float(o, f); o += 4
	return b


func to_dict() -> Dictionary:
	return {
		"sim_time_s": sim_time_s, "time_of_day_h": time_of_day_h, "day_of_year": day_of_year,
		"sun_dir": [sun_dir.x, sun_dir.y, sun_dir.z], "wind": [wind.x, wind.y, wind.z],
		"temperature_c": temperature_c, "humidity": humidity, "cloud_cover": cloud_cover,
		"rain": rain, "snow": snow, "fog": fog, "wetness": wetness,
		"snow_depth_m": snow_depth_m, "lightning": lightning,
	}
