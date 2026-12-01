class_name ThunderScheduler
extends RefCounted
## Pending thunder: a strike [code]km[/code] away at time t is heard at
## t + km / 0.343 s (sound travels 343 m/s; PROTOCOL EnvState `lightning`).
## At most [member max_pending] rolls wait at once (a storm burst keeps the
## nearest ones). Times are in seconds of any monotonic clock.

var max_pending: int = 6
var _due := PackedFloat64Array()
var _km := PackedFloat32Array()


## Schedules thunder for a strike [param km] away seen at [param now_s];
## returns the time it is due.
func schedule(now_s: float, km: float) -> float:
	var due: float = now_s + SoundSynth.thunder_delay_s(km)
	if _due.size() >= max_pending:
		# Drop the farthest pending strike if this one is nearer, else ignore it.
		var far: int = 0
		for i: int in _km.size():
			if _km[i] > _km[far]:
				far = i
		if _km[far] <= km:
			return -1.0
		_due.remove_at(far)
		_km.remove_at(far)
	_due.append(due)
	_km.append(km)
	return due


func pending() -> int:
	return _due.size()


## Removes and returns the distances (km) of every roll due at [param now_s],
## in due order.
func pop_due(now_s: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	while true:
		var best: int = -1
		for i: int in _due.size():
			if _due[i] <= now_s and (best < 0 or _due[i] < _due[best]):
				best = i
		if best < 0:
			break
		out.append(_km[best])
		_due.remove_at(best)
		_km.remove_at(best)
	return out


func clear() -> void:
	_due.clear()
	_km.clear()
