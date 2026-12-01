class_name FootstepTracker
extends RefCounted
## Turns a walker's motion into footstep events: one step per stride of
## ground distance (stride grows with speed: ~0.75 m walking, ~1.3 m
## running), a landing after a fall, a scuff on jump take-off and swim
## strokes in water. Pure logic: feed it the body state every physics tick.

enum Event { NONE, STEP, LAND, JUMP, SWIM }

var swim_stroke_m: float = 1.1
## Intensity 0..1 of the last event (walk ~0.45, run ~1, crouch ~0.2).
var last_intensity: float = 0.0
var steps: int = 0

var _dist: float = 0.0
var _was_on_floor: bool = true
var _min_vy: float = 0.0
var _last_pos := Vector3(INF, INF, INF)


static func stride_for_speed(speed: float) -> float:
	return clampf(0.5 + 0.15 * speed, 0.6, 1.35)


static func intensity_for_speed(speed: float, crouching: bool) -> float:
	var i: float = clampf(0.2 + 0.15 * speed, 0.2, 1.0)
	return i * (0.45 if crouching else 1.0)


## Returns the event (if any) for this tick. [param pos] is the feet position.
func update(pos: Vector3, vel: Vector3, on_floor: bool, crouching: bool, swimming: bool) -> int:
	var moved: Vector3 = Vector3.ZERO if _last_pos.x == INF else pos - _last_pos
	_last_pos = pos
	if moved.length() > 5.0:
		moved = Vector3.ZERO   # teleport / rebase
	var ev: int = Event.NONE
	if swimming:
		_was_on_floor = false
		_min_vy = 0.0
		_dist += moved.length()
		if _dist >= swim_stroke_m:
			_dist = 0.0
			last_intensity = clampf(0.3 + vel.length() * 0.25, 0.3, 0.9)
			ev = Event.SWIM
		return ev
	var hspeed: float = Vector2(vel.x, vel.z).length()
	if not on_floor:
		if _was_on_floor and vel.y > 1.5:
			last_intensity = 0.5
			ev = Event.JUMP
		_min_vy = minf(_min_vy, vel.y)
		_was_on_floor = false
		return ev
	if not _was_on_floor:
		_was_on_floor = true
		var fall: float = -_min_vy
		_min_vy = 0.0
		if fall > 1.8:
			last_intensity = clampf(fall / 7.0, 0.35, 1.0)
			_dist = 0.0
			steps += 1
			return Event.LAND
	var stride: float = stride_for_speed(hspeed)
	if hspeed < 0.15:
		# Standing: the next step comes after half a stride.
		_dist = stride * 0.5
		return ev
	_dist += Vector2(moved.x, moved.z).length()
	if _dist >= stride:
		_dist -= stride
		_dist = minf(_dist, stride * 0.5)
		last_intensity = intensity_for_speed(hspeed, crouching)
		steps += 1
		ev = Event.STEP
	return ev


func reset() -> void:
	_dist = 0.0
	_was_on_floor = true
	_min_vy = 0.0
	_last_pos = Vector3(INF, INF, INF)
