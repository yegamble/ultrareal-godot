extends TestCase
## Lit windows from occupancy (BuildingSystem.set_occupancy /
## lit_window_count): synthetic occupancy, day vs night, awake vs asleep vs
## empty, deterministic choice, instance data updated at once and kept across
## chunk rebuilds.


func _make_building(id: int, recs: Array) -> SimBuilding:
	var b := SimBuilding.new()
	b.id = id
	b.style = 1
	b.floors = 2
	var raw := PackedByteArray()
	raw.resize(recs.size() * SimProto.COMPONENT_BYTES)
	for r: int in recs.size():
		var e: Array = recs[r]
		var o: int = r * SimProto.COMPONENT_BYTES
		raw[o] = e[0]
		raw[o + 1] = e[1]
		raw[o + 2] = 0
		raw[o + 3] = e[2]
		var p: Vector3 = e[3]
		var sz: Vector3 = e[4]
		raw.encode_float(o + 4, p.x)
		raw.encode_float(o + 8, p.y)
		raw.encode_float(o + 12, p.z)
		raw.encode_float(o + 16, 0.0)
		raw.encode_float(o + 20, sz.x)
		raw.encode_float(o + 24, sz.y)
		raw.encode_float(o + 28, sz.z)
		raw.encode_float(o + 32, 1.0)
		raw.encode_float(o + 36, 50.0)
	b.set_components(raw)
	return b


## Two-storey house: 4 windows per storey (front and back), a sofa at the
## front left downstairs, a kitchen fridge at the back right, a bed upstairs
## at the back left.
func _occupied_house(id: int) -> SimBuilding:
	var recs: Array = []
	for s: int in 2:
		var y: float = 0.15 + s * 2.85 + 1.5
		for x: float in [-3.0, 3.0]:
			for z: float in [-4.0, 4.0]:
				recs.append([6, 5, 4, Vector3(x, y, z), Vector3(1.2, 1.2, 0.008)])
	recs.append([14, 11, 2, Vector3(-3.0, 0.15 + 0.425, 2.8), Vector3(2.1, 0.85, 0.9)])     # sofa  -> 8
	recs.append([17, 15, 2, Vector3(3.0, 0.15 + 0.925, -3.4), Vector3(0.7, 1.85, 0.7)])     # fridge -> 9
	recs.append([11, 11, 2, Vector3(-3.0, 3.0 + 0.425, -2.5), Vector3(1.6, 0.55, 2.1)])     # bed -> 10
	return _make_building(id, recs)


func test_lit_window_choice_logic() -> void:
	var b: SimBuilding = _occupied_house(1001)
	# glass: storey 0: 0 (-3,-4) 1 (-3,4) 2 (3,-4) 3 (3,4); storey 1: 4..7 likewise
	check(BuildingSystem.lit_choice(b, []).is_empty(), "nobody home: dark")
	check_eq(BuildingSystem.lit_choice(b, [{"storey": 0, "room": 1, "awake": true}]).keys(), [1], "living room awake: the window nearest the sofa")
	check_eq(BuildingSystem.lit_choice(b, [{"storey": 0, "room": 2, "awake": true}]).keys(), [2], "kitchen: the window nearest the fridge")
	check_eq(BuildingSystem.lit_choice(b, [{"storey": 1, "room": 4, "awake": true}]).keys(), [4], "bedroom upstairs: the upstairs window by the bed")
	var two: Dictionary = BuildingSystem.lit_choice(b, [{"storey": 0, "room": 1, "awake": true}, {"storey": 1, "room": 4, "awake": true}])
	check(two.has(1) and two.has(4), "two rooms awake: both lit (%s)" % str(two))
	var many: Dictionary = BuildingSystem.lit_choice(b, [{"storey": 0, "room": 1, "awake": true}, {"storey": 0, "room": 2, "awake": true}, {"storey": 1, "room": 4, "awake": true}])
	check(many.size() >= 3 and many.size() > two.size(), "more people awake, more windows (%d)" % many.size())
	var asleep: Dictionary = BuildingSystem.lit_choice(b, [{"storey": 1, "room": 4, "awake": false}, {"storey": 1, "room": 5, "awake": false}])
	check(asleep.size() <= 1, "all asleep: at most one light")
	for k: Variant in asleep:
		check_near(float(asleep[k]), BuildingSystem.DIM_LIGHT, 1e-6, "and it is dim")
	check(BuildingSystem.lit_choice(b, [{"storey": 0, "room": 255, "awake": true}]).is_empty(), "people outdoors light nothing")
	var unknown: Dictionary = BuildingSystem.lit_choice(b, [{"storey": 1, "room": 9, "awake": true}])
	check_eq(unknown.size(), 1, "room without anchor furniture: one window on its storey")
	for k: Variant in unknown:
		check(int(k) >= 4, "on the occupied storey")
	check_eq(BuildingSystem.lit_choice(b, [{"storey": 1, "room": 9, "awake": true}]), unknown, "deterministic")
	var dims: int = 0
	for id: int in 30:
		var h: SimBuilding = _occupied_house(2000 + id)
		var a: Dictionary = BuildingSystem.lit_choice(h, [{"storey": 1, "room": 4, "awake": false}])
		check_eq(BuildingSystem.lit_choice(h, [{"storey": 1, "room": 4, "awake": false}]), a, "stable %d" % id)
		dims += a.size()
	check(dims > 5 and dims < 30, "dim hall lights in some sleeping houses only (%d / 30)" % dims)


func test_lit_windows_day_night_on_building_system() -> void:
	var bs := BuildingSystem.new()
	add(bs)
	var ch := SimChunkData.new()
	ch.detail = 1
	ch.has_buildings = true
	var b: SimBuilding = _occupied_house(3003)
	b.ox = 32.0
	b.oz = 32.0
	ch.buildings = [b]
	# occupancy may arrive before the building does
	bs.set_occupancy(3003, [{"storey": 0, "room": 1, "awake": true}, {"storey": 1, "room": 4, "awake": true}])
	bs.set_chunk(ch)
	bs.flush()
	bs.daylight_override = 1.0
	check_eq(bs.lit_window_count(3003), 0, "day: no lit windows")
	bs.daylight_override = 0.0
	check_eq(bs.lit_window_count(3003), 2, "night: living room + bedroom windows")
	# Room lights behind the lit windows: cube shadows with a small bias, so
	# the thin walls do not let light through onto the lawn (dual-paraboloid
	# shadows with the default bias leaked a patch wider than the window).
	var cam := Camera3D.new()
	add(cam)
	cam.global_position = b.to_relative(Vector3(0, 1.7, 6.0), bs.origin.x, bs.origin.y, bs.origin.z)
	cam.make_current()
	bs._update_room_lights()
	check(not bs._room_lights.is_empty(), "room lights placed behind the lit windows")
	for l: OmniLight3D in bs._room_lights:
		check(l.shadow_enabled and l.omni_shadow_mode == OmniLight3D.SHADOW_CUBE and l.shadow_bias < 0.1, "room light: cube shadows, small bias")
	var cd: Variant = bs.instance_custom(3003, 1)
	check(cd is Color and is_equal_approx((cd as Color).g, 1.0), "lit glass carries light in its instance data (%s)" % str(cd))
	var dark: Variant = bs.instance_custom(3003, 2)
	check(dark is Color and is_zero_approx((dark as Color).g), "other glass dark (%s)" % str(dark))
	bs.set_occupancy(3003, [{"storey": 1, "room": 4, "awake": false}])
	check(bs.lit_window_count(3003) <= 1, "asleep: at most a dim light")
	var cd2: Variant = bs.instance_custom(3003, 1)
	check(cd2 is Color and is_zero_approx((cd2 as Color).g), "previous light switched off at once (%s)" % str(cd2))
	bs.set_occupancy(3003, [])
	check_eq(bs.lit_window_count(3003), 0, "empty: dark")
	bs.set_occupancy(3003, [{"storey": 0, "room": 2, "awake": true}])
	bs.set_chunk(ch)
	bs.flush()
	var cd3: Variant = bs.instance_custom(3003, 2)
	check(cd3 is Color and is_equal_approx((cd3 as Color).g, 1.0), "kitchen window lit after the chunk rebuild (%s)" % str(cd3))
	check_eq(bs.lit_window_count(3003), 1, "one lit window")


## Instance changes (lit windows, hidden components) go to the CPU copy of
## the group buffer and are uploaded whole, once per frame: per-instance
## RenderingServer setters read the MultiMesh back from the GPU first (a full
## GPU sync, 30-45 ms stalls on the walk at High). The upload carries exactly
## the CPU copy.
func test_instance_changes_are_uploaded_in_batches() -> void:
	var bs := BuildingSystem.new()
	add(bs)
	var ch := SimChunkData.new()
	ch.detail = 1
	ch.has_buildings = true
	var b: SimBuilding = _occupied_house(3004)
	b.ox = 32.0
	b.oz = 32.0
	ch.buildings = [b]
	bs.set_chunk(ch)
	bs.flush()
	var up0: int = bs.stat_group_uploads
	bs.set_occupancy(3004, [{"storey": 0, "room": 1, "awake": true}])
	bs.set_occupancy(3004, [{"storey": 0, "room": 1, "awake": true}, {"storey": 1, "room": 4, "awake": true}])
	check_eq(bs.stat_group_uploads, up0, "nothing uploaded until the frame's upload")
	var n: int = bs.upload_instances()
	check(n >= 1, "changed groups uploaded once: %d" % n)
	check_eq(bs.upload_instances(), 0, "nothing left to upload")
	var c: Variant = bs._chunks[bs._bld_chunk[3004]]
	var sl: PackedInt32Array = c.slots[BuildingSystem.ckey(0, 1)]
	var gi: int = sl[0] >> 20
	var ii: int = sl[0] & 0xFFFFF
	var gpu: PackedFloat32Array = RenderingServer.multimesh_get_buffer(c.groups[gi])
	var o: int = ii * BuildingSystem.FLOATS_PER_INSTANCE + 12
	check(gpu.size() == c.group_data[gi].buf.size() and is_equal_approx(gpu[o + 1], 1.0), "the MultiMesh holds the lit window (%s)" % str(gpu.slice(o, o + 4)))
	# Hiding a component zeroes its instance in the same buffer.
	bs._hide(c, BuildingSystem.ckey(0, 2))
	bs.upload_instances()
	var sl2: PackedInt32Array = c.slots[BuildingSystem.ckey(0, 2)]
	var buf2: PackedFloat32Array = RenderingServer.multimesh_get_buffer(c.groups[sl2[0] >> 20])
	var o2: int = (sl2[0] & 0xFFFFF) * BuildingSystem.FLOATS_PER_INSTANCE
	check(is_zero_approx(buf2[o2]) and is_zero_approx(buf2[o2 + 5]) and is_zero_approx(buf2[o2 + 10]), "hidden instance has zero scale")
