extends TestCase


## The shelter map is point sampled. At arbitrary street angles its
## texel centres can sit on alternate sides of an eave over one wall.
func test_plaster_stays_inside_rotated_walls() -> void:
	var shelter := ShelterMap.new()
	shelter.res = 40
	shelter.rect = Vector4(-16, -16, 32, 1.0 / 32.0)
	var roof := SimBuilding.new()
	# A 10 × 8 m house, 45 cm eaves, 30 cm gable overhangs.
	var raw := PackedByteArray()
	raw.resize(SimProto.COMPONENT_BYTES)
	raw[0] = SimBuilding.KIND_ROOF_PITCHED
	raw.encode_float(8, 4.0)
	raw.encode_float(20, 10.6)
	raw.encode_float(24, 2.0)
	raw.encode_float(28, 8.9)
	roof.set_components(raw)
	var outside: int = 0
	var inside: int = 0
	var old_outside: int = 0
	var samples: int = 0
	for angle: int in 32:
		roof.yaw = angle * PI / 32.0
		var basis := Basis(Vector3.UP, roof.yaw)
		shelter.heights = ShelterMap.rasterize([roof], Vector3.ZERO, -16.0, -16.0, shelter.texel_m, shelter.res)
		for side: float in [-1.0, 1.0]:
			var n: Vector3 = basis.z * side
			for j: int in 81:
				var p: Vector3 = basis * Vector3((j - 40) * 0.11, 1.5, 4.0 * side)
				var old: Vector3 = p + n * 0.6
				old_outside += int(shelter.height_at(old.x, old.z) > 1.75)
				outside += int(BuildingSystem.face_reads_interior(0, p, n, shelter))
				inside += int(BuildingSystem.face_reads_interior(0, p - n * 0.2, -n, shelter))
				samples += 1
	shelter.free()
	print("    plaster on outside %d -> %d of %d, inside %d" % [old_outside, outside, samples, inside])
	check(old_outside > 0, "the fixture exposes shelter texels crossing the old probe")
	check_eq(outside, 0, "no plaster bands under eaves")
	check_eq(inside, samples, "interior walls retain their plaster")
