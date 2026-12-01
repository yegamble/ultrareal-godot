class_name WorldGravity
extends RefCounted
## World gravity is a creation setting (Config.gravity, m/s²). It is set on
## the physics space of the scene's World3D, so every Jolt body in it (props,
## debris, fragments, anything a tool spawns) falls with it, and the player's
## own integration uses the same value. Leaving the world restores the
## project default (physics/3d/default_gravity) for whatever runs next.


static func project_default() -> float:
	return float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.80665))


## Sets the gravity of [param world]'s space to [param g] m/s², pointing down.
static func apply(world: World3D, g: float) -> void:
	if world == null:
		return
	PhysicsServer3D.area_set_param(world.space, PhysicsServer3D.AREA_PARAM_GRAVITY, g)
	PhysicsServer3D.area_set_param(world.space, PhysicsServer3D.AREA_PARAM_GRAVITY_VECTOR, Vector3.DOWN)


static func reset(world: World3D) -> void:
	apply(world, project_default())


## Current gravity magnitude of [param world]'s space (m/s²).
static func of(world: World3D) -> float:
	return float(PhysicsServer3D.area_get_param(world.space, PhysicsServer3D.AREA_PARAM_GRAVITY)) if world != null else project_default()
