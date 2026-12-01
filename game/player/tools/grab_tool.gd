class_name GrabTool
extends PlayerTool
## Grab / carry / throw rigid bodies with a critically damped spring force
## (not a teleport): the hold force is capped at [member max_force], so heavy
## objects sag, drag or cannot be lifted at all (mass-aware). Throw impulse is
## capped both in N*s and in resulting speed.

signal grabbed(body: RigidBody3D)
signal released(body: RigidBody3D)
signal thrown(body: RigidBody3D, impulse: Vector3)

var reach: float = 3.5
var hold_distance: float = 2.0
var stiffness: float = 80.0        # 1/s^2
var damping: float = 16.0          # 1/s (~critical for stiffness 80 with margin)
var max_force: float = 900.0       # N: a strong adult lifts ~60-90 kg briefly
var max_torque: float = 60.0
var throw_impulse: float = 45.0    # N*s
var max_throw_speed: float = 18.0  # m/s
var break_distance: float = 2.5

var held: RigidBody3D


func _init() -> void:
	tool_name = "Grab"
	description = "LMB grab/release, RMB throw"


func primary(pressed: bool) -> void:
	if not pressed:
		return
	if held != null:
		release()
		return
	var hit: Dictionary = ray(reach)
	var body := hit.get("collider") as RigidBody3D
	if body == null:
		return
	held = body
	held.sleeping = false
	hold_distance = clampf((hit["position"] as Vector3).distance_to(belt.view_origin()), 1.2, reach)
	belt.add_body_exception(held)
	grabbed.emit(held)
	used.emit(&"grabbed", {"body": held, "mass": held.mass})


func secondary(pressed: bool) -> void:
	if not pressed or held == null:
		return
	var body := held
	release(false)
	var dir: Vector3 = belt.view_forward()
	var j: float = minf(throw_impulse, body.mass * max_throw_speed)
	var impulse: Vector3 = dir * j
	body.apply_central_impulse(impulse)
	thrown.emit(body, impulse)
	used.emit(&"thrown", {"body": body, "impulse": impulse})


func release(emit: bool = true) -> void:
	if held == null:
		return
	var body := held
	held = null
	belt.remove_body_exception(body)
	if emit:
		released.emit(body)
		used.emit(&"released", {"body": body})
	else:
		released.emit(body)


func deactivated() -> void:
	release()


func adjust(steps: int) -> void:
	hold_distance = clampf(hold_distance - steps * 0.25, 1.0, reach)


## Force the spring applies for a body at [param pos] with velocity [param vel]
## to reach [param target] (also used by tests).
static func spring_force(mass: float, pos: Vector3, vel: Vector3, target: Vector3, k: float, c: float, gravity: Vector3, cap: float) -> Vector3:
	var acc: Vector3 = (target - pos) * k - vel * c - gravity
	var f: Vector3 = acc * mass
	if f.length() > cap:
		f = f.normalized() * cap
	return f


func physics_step(_delta: float) -> void:
	if held == null:
		return
	if not is_instance_valid(held) or not held.is_inside_tree():
		held = null
		return
	var target: Vector3 = belt.view_origin() + belt.view_forward() * hold_distance
	var pos: Vector3 = held.global_transform * held.center_of_mass
	if pos.distance_to(target) > break_distance + hold_distance:
		release()
		return
	var g: Vector3 = held.get_gravity()
	var f: Vector3 = spring_force(held.mass, pos, held.linear_velocity, target, stiffness, damping, g, max_force)
	held.apply_central_force(f)
	var tq: Vector3 = -held.angular_velocity * held.mass * 0.8
	if tq.length() > max_torque:
		tq = tq.normalized() * max_torque
	held.apply_torque(tq)


func status() -> String:
	if held != null:
		return "Holding %s (%.1f kg)" % [held.name, held.mass]
	return description
