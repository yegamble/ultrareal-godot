extends TestCase
## DebrisSystem timers run on physics time and physics state, not wall-clock
## (docs/reports/game-stability.md, item 2).


func _scene() -> Array:
	var root := Node3D.new()
	add(root)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.position = Vector3(0, -0.5, 0)
	root.add_child(floor_body)
	var d := DebrisSystem.new()
	root.add_child(d)
	return [root, d]


## A slow machine: the main thread stalls 100 ms per frame and only one
## physics step (16.7 ms) runs per frame, so wall-clock runs 6x faster than
## simulated time. With a wall-clock timer of 3 s the falling body used to be
## frozen in mid-air after 3 s of real time (0.5 s simulated, still ~58 m
## up). It must keep falling and come to rest on the floor by itself.
func test_debris_timer_uses_physics_time_not_wall_clock() -> void:
	var s: Array = _scene()
	var d: DebrisSystem = s[1]
	d.max_awake_ms = 3000
	var steps0: int = Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 1
	var size := Vector3(1.0, 0.5, 1.0)
	var b: SimBody = d.spawn_component(1, 1, SimBuilding.KIND_WALL, 0, size, Transform3D(Basis.IDENTITY, Vector3(0, 60.0, 0)), 50.0)
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 4000:
		await tree.process_frame
		OS.delay_msec(100)
	Engine.max_physics_steps_per_frame = steps0
	check(not b.freeze, "not frozen after 4 s of wall-clock but %.2f s of physics (y %.1f, forced %d)" % [b.age_s, b.global_position.y, d.stat_forced])
	check(b.global_position.y > 5.0, "still in the air at this point (y %.1f): the test exercises a falling body" % b.global_position.y)
	check(b.age_s < 1.0, "physics time behind wall-clock: %.2f s" % b.age_s)
	var rested: bool = await SimHarness.wait_until(self, func() -> bool: return b.sleeping and b.reported_settled, 15000)
	check(rested, "fell and came to rest by itself (sleeping %s freeze %s y %.2f)" % [b.sleeping, b.freeze, b.global_position.y])
	check(not b.freeze, "rest is Jolt sleep, not a forced freeze")
	check_near(b.global_position.y, size.y * d.shrink * 0.5, 0.05, "on the floor")
	check_eq(d.stat_forced, 0, "no forced settle")


## The safety net still works on physics time: a body that rests on the
## floor but never falls asleep (jitter; here can_sleep off) is settled once
## it has rested max_awake_ms of simulated time.
func test_debris_jitter_is_settled_after_physics_timeout() -> void:
	var s: Array = _scene()
	var d: DebrisSystem = s[1]
	d.max_awake_ms = 500
	var size := Vector3(1.0, 0.5, 1.0)
	var b: SimBody = d.spawn_component(1, 2, SimBuilding.KIND_WALL, 0, size, Transform3D(Basis.IDENTITY, Vector3(0, 0.26, 0)), 50.0)
	b.can_sleep = false
	var settled: bool = await SimHarness.wait_until(self, func() -> bool: return b.freeze, 10000)
	check(settled, "a resting body that never sleeps is force-settled (awake %.2f s)" % b.awake_s)
	check(b.rest_s >= 0.5 and b.rest_s < 1.5, "after ~0.5 s of resting physics time: %.2f s" % b.rest_s)
	check(b.reported_settled, "reported settled")
	b.can_sleep = true


## A body in free fall is never frozen by the timer, even when its physics
## awake time is past the limit.
func test_debris_falling_body_not_frozen_by_timer() -> void:
	var s: Array = _scene()
	var d: DebrisSystem = s[1]
	d.max_awake_ms = 100
	var b: SimBody = d.spawn_component(1, 3, SimBuilding.KIND_WALL, 0, Vector3.ONE, Transform3D(Basis.IDENTITY, Vector3(0, 200.0, 0)), 50.0)
	await physics_frames(40)
	check(b.awake_s > 0.5, "awake %.2f s of physics time (limit 0.1 s)" % b.awake_s)
	check(not b.freeze, "falling body not frozen (y %.1f, v %.1f)" % [b.global_position.y, b.linear_velocity.length()])
	check(b.linear_velocity.y < -3.0, "still falling: vy %.1f" % b.linear_velocity.y)


## A burst of detaches over a full cap (a StructuralUpdate detaching dozens of
## components at once): the bodies over the cap wait frozen at their pose
## and fall when slots free; none is frozen and reported in mid-air (the old
## policy froze the oldest awake body wherever it was, so most of a burst was
## stored as debris hanging in the air).
func test_debris_burst_over_cap_waits_then_falls() -> void:
	var s: Array = _scene()
	var d: DebrisSystem = s[1]
	d.max_active = 4
	d.max_bodies = 64
	var bodies: Array[SimBody] = []
	for i: int in 24:
		var p := Vector3(-12.0 + (i % 6) * 4.0, 5.0, -12.0 + (i / 6) * 4.0)
		bodies.append(d.spawn_component(7, i, SimBuilding.KIND_WALL, 0, Vector3(1.0, 0.5, 1.0), Transform3D(Basis.IDENTITY, p), 40.0))
	check(d.active_count() <= 4, "at most the cap simulated (%d)" % d.active_count())
	check_eq(d.waiting_count(), 20, "the rest waits for a slot")
	check_eq(d.stat_settled_reports, 0, "nothing reported in the burst")
	var done: bool = await SimHarness.wait_until(self, func() -> bool:
		check(d.active_count() <= 4, "cap held (%d)" % d.active_count())
		return d.waiting_count() == 0 and d.active_count() == 0, 60000)
	check(done, "all got a slot and came to rest (waiting %d, active %d)" % [d.waiting_count(), d.active_count()])
	var high: Array = []
	for b: SimBody in bodies:
		if b.global_position.y > 0.6 or not b.reported_settled:
			high.append("%d y=%.2f reported=%s" % [b.component, b.global_position.y, b.reported_settled])
	check(high.is_empty(), "every body ended on the floor and was reported there: %s" % str(high))
	check_eq(d.stat_forced_midair, 0, "no settle in mid-air")


## Fragments are cosmetic: a burst of removals in one frame spawns at most
## max_active fragments that frame (it used to spawn every one and recycle
## them at once: bodies created for nothing, O(burst) main-thread time).
func test_fragment_burst_bounded_per_frame() -> void:
	var s: Array = _scene()
	var d: DebrisSystem = s[1]
	d.max_active = 16
	await physics_frames(1)
	var made: int = 0
	for i: int in 40:
		made += d.spawn_fragments(Transform3D(Basis.IDENTITY, Vector3(i * 2.0 - 40.0, 3.0, 0.0)), Vector3(2.0, 2.0, 0.3), 0, Vector3.ZERO, false, 200.0)
	check(made <= 16, "at most max_active fragments in one frame (%d)" % made)
	check_eq(d.stat_spawned, made, "no body created and recycled in the same frame")
	check(d.active_count() <= 16, "cap held (%d)" % d.active_count())
	await physics_frames(2)
	var more: int = d.spawn_fragments(Transform3D(Basis.IDENTITY, Vector3(0, 3, 5)), Vector3(2.0, 2.0, 0.3), 0, Vector3.ZERO, false, 200.0)
	check(more > 0, "the next frame spawns fragments again (%d)" % more)
