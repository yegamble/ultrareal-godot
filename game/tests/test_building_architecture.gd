extends TestCase
## Dimensional checks on the street-facing additions. Match the generator's
## storey and apron dimensions and exercise all real instance update paths.

const M := MaterialLibrary.Mat


func _house(roof: int = 0, wing: bool = false) -> SimBuilding:
	# Wall face z=4.50, eave at z=4.95 and y=2.95. Openings are in
	# protocol order, a full-width frame followed by its pane.
	var recs: Array = [
		[SimBuilding.KIND_FOUNDATION, M.REINFORCED_CONCRETE, Vector3(0, -0.1, 0), Vector3(10, 0.5, 9), 0.0],
		[SimBuilding.KIND_DOOR, M.TIMBER, Vector3(0, 1.2, 4.35), Vector3(0.95, 2.1, 0.05), 0.0],
		[SimBuilding.KIND_WINDOW_FRAME, M.TIMBER, Vector3(3.1, 1.625, 4.35), Vector3(1.8, 1.45, 0.1), 0.0],
		[SimBuilding.KIND_WINDOW_GLASS, M.GLASS, Vector3(3.1, 1.625, 4.35), Vector3(1.7, 1.35, 0.008), 0.0],
	]
	if roof == 0:
		recs.append([SimBuilding.KIND_ROOF_PITCHED, M.CERAMIC, Vector3(3.1, 4.65, 0), Vector3(3.1, 3.4, 9.9), 0.0])
	elif roof == 1:
		recs.append([SimBuilding.KIND_ROOF_HIP, M.CERAMIC, Vector3(0, 4.65, 0), Vector3(10.6, 3.4, 9.9), 0.0])
	else:
		recs.append([SimBuilding.KIND_ROOF_PITCHED, M.CERAMIC, Vector3(0, 4.65, 3.3), Vector3(3, 3.4, 10.9), PI * 0.5])
		recs.append([SimBuilding.KIND_ROOF_PITCHED, M.BRICK_MASONRY, Vector3(0, 4.51, 4.35), Vector3(0.3, 3.12, 10), PI * 0.5])
	if wing:
		recs.append([SimBuilding.KIND_FOUNDATION, M.REINFORCED_CONCRETE, Vector3(-2.6, -0.1, 6.0), Vector3(4, 0.5, 3), 0.0])
	var raw := PackedByteArray()
	raw.resize(recs.size() * SimProto.COMPONENT_BYTES)
	for k: int in recs.size():
		var rec: Array = recs[k]
		var o: int = k * SimProto.COMPONENT_BYTES
		raw[o] = rec[0]
		raw[o + 1] = rec[1]
		for axis: int in 3:
			raw.encode_float(o + 4 + axis * 4, rec[2][axis])
			raw.encode_float(o + 20 + axis * 4, rec[3][axis])
		raw.encode_float(o + 16, rec[4])
		raw.encode_float(o + 32, 1.0)
		raw.encode_float(o + 36, 40.0)
	var b := SimBuilding.new()
	b.id = 71
	b.style = 1
	b.floors = 1
	b.set_components(raw)
	return b


func test_building_architecture_variation_and_clearance() -> void:
	var b: SimBuilding = _house()
	var wing: SimBuilding = _house(0, true)
	var forms: Dictionary = {}
	for seed: int in range(1, 64):
		b.id = seed
		wing.id = seed
		var design: BuildingArchitecture = BuildingArchitecture.plan(b, 0.3, "")
		check_eq(BuildingArchitecture.plan(wing, 0.3, "").canopy, -1, "a returning wing leaves only 600 mm on one side")
		check_eq(BuildingArchitecture.plan(b, 0.3, "clinic").canopy, -1, "keep public entrance sign clear")
		if not forms.has(design.canopy):
			forms[design.canopy] = design.porch_size
		if design.dormers.has(4):
			var dormer: Transform3D = design.dormers[4]
			for q: Vector3 in [Vector3(0, -0.5, 0.4), Vector3(0, 0.5, -0.5)]:
				var local: Vector3 = dormer * q
				check_near(local.y, 1.7 - 3.4 * local.z / 4.95, 0.0001, "dormer follows slope at sill and ridge")
			check(absf(dormer.origin.x) + dormer.basis.x.length() * 0.5 < 1.55, "dormer rests on its own section")
	var hip: BuildingArchitecture = BuildingArchitecture.plan(_house(1), 0.3, "")
	forms[hip.canopy] = hip.porch_size
	for shape: int in [BuildingArchitecture.PORTICO, BuildingArchitecture.VERANDA, BuildingArchitecture.GALLERY]:
		check(forms.has(shape), "seeded entry form %d" % shape)
		if not forms.has(shape):
			continue
		var dims: Vector3 = forms[shape]
		var vertices: PackedVector3Array = BuildingShapes.mesh(shape).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var clear: float = INF
		for point: Vector3 in vertices:
			var p: Vector3 = (point + Vector3(0, 0.5, 0.5)) * dims - Vector3(0, 0.18, 0.025)
			if p.y > 0.05 and p.y < 2.0:
				clear = minf(clear, absf(p.x))
		check(clear > 0.68 and dims.z < 2.0, "clear entrance and footings inside level pad")
	var gable: BuildingArchitecture = BuildingArchitecture.plan(_house(2), 0.3, "")
	check_eq(gable.gables.get(4), M.BRICK_MASONRY, "front gable inherits wall cladding")


func test_building_architecture_bay_glass_and_damage() -> void:
	var b: SimBuilding = _house()
	for seed: int in range(1, 256):
		b.id = seed
		var d: BuildingArchitecture = BuildingArchitecture.plan(b, 0.3, "")
		if d.bay == 2 and d.dormers.has(4) and d.canopy == BuildingArchitecture.PORTICO:
			break
	var bs := BuildingSystem.new()
	add(bs)
	var ch := SimChunkData.new()
	ch.has_buildings = true
	ch.lod = 1
	ch.buildings = [b]
	bs.set_chunk(ch)
	bs.flush()
	check_eq(bs.visible_instances(b.id, 3), 3, "one canted bay has three physical render panes")
	check(bs.has_collision(b.id, 3), "the real opening remains solid")
	var panes: Array[Transform3D] = BuildingArchitecture.bay_panes(b.local_frame(3), b.size(2), 0.3)
	for i: int in [1, 2]:
		var side: float = -1.0 if i == 1 else 1.0
		var edge: Vector3 = Vector3.RIGHT * side * 0.5
		check_near((panes[0] * edge).distance_to(panes[i] * -edge), 0.0, 0.0001, "front and return lights meet")
		check_near((panes[i] * edge).z, 4.5, 0.0001, "return fits outer wall plane")
	bs.small_details = false
	bs.flush()
	check_eq(bs.visible_instances(b.id, 3), 1, "compact distant chunk uses the original flat window")
	ch.lod = 0
	bs.set_chunk(ch)
	bs.flush()
	check_eq(bs.visible_instances(b.id, 3), 3, "Laptop still shows the bay at street distance")
	bs.set_occupancy(b.id, [{"storey": 0, "room": 1, "awake": true}])
	check((bs.instance_custom(b.id, 3) as Color).g > 0.0, "real occupant controls bay lighting")
	var roof: int = MaterialLibrary.ROOF_TILE * 1024
	check(bs.instance_groups(b.id, 1).has(roof + BuildingArchitecture.PORTICO), "porch grouped under its door")
	check(bs.instance_groups(b.id, 4).has(roof + BuildingArchitecture.DORMER), "dormer grouped under its roof")
	bs.apply_structural(b.id, PackedInt32Array([1, 2, 3, 4]), PackedByteArray([3, 3, 3, 3]))
	for i: int in range(1, 5):
		check_eq(bs.visible_instances(b.id, i), 0, "no fittings left floating after destruction")
	bs.flush()
	check_eq(bs.visible_instances(b.id, 3), 0, "destroyed bay stays absent")


func test_street_window_clearances_and_lod() -> void:
	var b: SimBuilding = _house(2)
	var cramped: SimBuilding = _house(2)
	# Less than 100 mm remains to the right of this opening.
	for i: int in [2, 3]:
		cramped.comp_f[SimProto.COMPONENT_FLOATS * i + 1] = 4.03
	var styles: Dictionary = {}
	var shapes: Dictionary = {}
	for id: int in range(1, 65):
		b.id = id
		cramped.id = id
		var design: BuildingArchitecture = BuildingArchitecture.plan(b, 0.3, "")
		var narrow: BuildingArchitecture = BuildingArchitecture.plan(cramped, 0.3, "")
		check(narrow.shutters.is_empty() and narrow.awnings.is_empty(), "no fittings across a corner")
		check(design.bay != 2 or (design.shutters.is_empty() and design.awnings.is_empty()), "keep projected lights clear")
		var front: Array = []
		BuildingFrontage.append(front, b, 2, b.local_frame(2), 0.3, "", false, design)
		for part: Array in front:
			var shape: int = int(part[0]) % 1024
			shapes[shape] = true
			var xf: Transform3D = part[1]
			check(xf.origin.x + xf.basis.x.length() * 0.5 < 5.0, "fitting clears return")
			if shape == BuildingArchitecture.SHUTTER:
				check_eq(front.size(), 2, "matching pair of shutters")
				check(absf(xf.origin.x - 3.1) - xf.basis.x.length() * 0.5 > 0.9, "entire opening clear")
		var a: Array = BuildingSystem.render_parts(b, 2, b.local_frame(2), false, 0.3)
		var d: Array = BuildingSystem.render_parts(b, 2, b.local_frame(2), false, 0.3, 0, false)
		check_eq(a.size(), d.size() + 4, "distant frames save four boxes")
		for k: int in range(4, d.size()):
			check_eq(a[k + 4], d[k], "muntin and sill placements survive the LOD change")
		var frame: Transform3D = d[0][1]
		var sash: Transform3D = a[4][1]
		check_near(frame.origin.y - frame.basis.y.length() * 0.5, sash.origin.y - sash.basis.y.length() * 0.5, 0.0001, "same sightline")
		styles[str([design.gable_shape, design.canopy, design.bay, design.shutters.size(), design.awnings.size()])] = true
	check(shapes.has(BuildingArchitecture.AWNING) and shapes.has(BuildingArchitecture.SHUTTER), "both treatments appear on Laptop")
	check(styles.size() >= 12, "same plan, varied silhouettes and window fittings")


func test_furnished_porch_has_a_clear_approach() -> void:
	var b: SimBuilding = _house(1)
	var shapes: Dictionary = {}
	for id: int in range(1, 49):
		b.id = id
		for role: String in ["", "rental", "vacant", "abandoned"]:
			var design: BuildingArchitecture = BuildingArchitecture.plan(b, 0.3, role)
			var front: Array = []
			BuildingFrontage.append(front, b, 1, b.local_frame(1), 0.3, role, true, design)
			for part: Array in front:
				var shape: int = int(part[0]) % 1024
				if shape not in [BuildingArchitecture.POT, DetailMeshes.CHAIR]:
					continue
				shapes[shape] = true
				check(role in ["", "rental"], "no personal effects at empty homes")
				var xf: Transform3D = part[1]
				check_near(xf.origin.y - xf.basis.y.length() * 0.5, 0.03, 0.0001, "stands on porch paving")
				check(absf(xf.origin.x) - 0.5 * (absf(xf.basis.x.x) + absf(xf.basis.z.x)) > 0.68, "clear approach and swing")
	check(shapes.has(BuildingArchitecture.POT) and shapes.has(DetailMeshes.CHAIR), "occupied porch furnishings")


func test_garage_patterns_and_shutter_removal() -> void:
	var b: SimBuilding = _house()
	var garage: SimBuilding = _house()
	var raw: PackedByteArray = garage.comp_bytes.duplicate()
	raw[SimProto.COMPONENT_BYTES + 1] = M.METAL_SHEET
	raw.encode_float(SimProto.COMPONENT_BYTES + 20, 2.8)
	garage.set_components(raw)
	var patterns: Dictionary = {}
	var frame: Transform3D = garage.local_frame(1)
	for id: int in range(1, 33):
		garage.id = id
		var closed: Array = BuildingSystem.render_parts(garage, 1, frame, false, 0.3)
		var opened: Array = BuildingSystem.render_parts(garage, 1, frame, true, 0.3)
		patterns[int(closed[0][0]) % 1024] = true
		check_eq(closed[0][0], opened[0][0], "garage leaf retains its variant")
		check_eq(opened[0][1], BuildingSystem.door_open_frame(frame, garage.size(1)) * Transform3D(Basis.from_scale(garage.size(1)), Vector3.ZERO), "garage leaf follows collision frame")
	check(patterns.has(DetailMeshes.GARAGE_DOOR) and patterns.has(BuildingArchitecture.CARRIAGE), "both garage forms")
	for id: int in range(1, 128):
		b.id = id
		if BuildingArchitecture.plan(b, 0.3, "").shutters.has(2):
			break
	var bs := BuildingSystem.new()
	bs.small_details = false
	add(bs)
	var ch := SimChunkData.new()
	ch.has_buildings = true
	ch.detail = 1
	ch.buildings = [b]
	bs.set_chunk(ch)
	bs.flush()
	var group: int = BuildingFrontage.WOOD + BuildingArchitecture.SHUTTER
	check_eq(bs.instance_groups(b.id, 2).count(group), 2, "both shutters batch under their frame")
	bs.apply_structural(b.id, PackedInt32Array([2]), PackedByteArray([3]))
	check_eq(bs.visible_instances(b.id, 2), 0, "both disappear with their frame")
	bs.flush()
	check(not bs.instance_groups(b.id, 2).has(group), "rebuild preserves damage")


func test_foundation_beds_clear_the_approach() -> void:
	var b: SimBuilding = _house()
	var wing: SimBuilding = _house(0, true)
	# A left-side garage reverses the free side of the front walk.
	var left: SimBuilding = _house()
	var raw: PackedByteArray = left.comp_bytes.duplicate()
	var door: PackedByteArray = raw.slice(SimProto.COMPONENT_BYTES, 2 * SimProto.COMPONENT_BYTES)
	door[1] = M.METAL_SHEET
	door.encode_float(4, -3.4)
	door.encode_float(20, 2.5)
	raw.append_array(door)
	left.set_components(raw)
	var forms: Dictionary = {}
	for id: int in range(1, 48):
		for home: SimBuilding in [b, left]:
			home.id = id
			var d: BuildingArchitecture = BuildingArchitecture.plan(home, 0.3, "")
			check_eq(d.border_base, 0, "bed attached to front foundation")
			var shape: int = d.border_shape
			forms[shape] = true
			var extent: Vector3 = d.border.basis.get_scale().abs()
			var centre: Vector3 = home.pos(d.border_base) + d.border.origin
			var clearance: float = maxf(1.25, d.porch_size.x * 0.5 + 0.13)
			check(centre.x * (1.0 if home == left else -1.0) - extent.x * 0.5 >= clearance - 0.001, "bed opposite parking and clear of the porch")
			check(absf(centre.x) + extent.x * 0.5 < 5.0, "within foundation width")
			check(centre.z - extent.z * 0.5 > 4.5 and centre.z + extent.z * 0.5 < 6.5, "on level apron")
			check_near(centre.y - extent.y * 0.5, -0.045, 0.001, "mulch edge buried")
		wing.id = id
		check_eq(BuildingArchitecture.plan(wing, 0.3, "").border_base, -1, "returning wing takes precedence")
	check(forms.has(BuildingArchitecture.GRASSES) and forms.has(BuildingArchitecture.BLOOMS), "both planting styles")
	for role: String in ["clinic", "shop", "abandoned", "vacant"]:
		check_eq(BuildingArchitecture.plan(b, 0.3, role).border_base, -1, "no maintained domestic garden at %s" % role)
	check_eq(BuildingArchitecture.plan(b, 0.3, "", false).border_base, -1, "skip the border outside the detail radius")
	var bs := BuildingSystem.new()
	bs.small_details = false
	add(bs)
	var ch := SimChunkData.new()
	ch.has_buildings = true
	ch.detail = 1
	ch.buildings = [b]
	bs.set_chunk(ch)
	bs.flush()
	check_eq(bs.visible_instances(b.id, 0), 2, "one extra instance under the foundation on Laptop")
	bs.apply_structural(b.id, PackedInt32Array([0]), PackedByteArray([3]))
	check_eq(bs.visible_instances(b.id, 0), 0, "removed foundation clears bed")


func test_residential_postboxes() -> void:
	var b := _house()
	var heights := {}
	var door := b.local_frame(1)
	var half := b.size(1).x * 0.5
	for id: int in range(1, 33):
		b.id = id
		for role: String in ["", "rental", "abandoned", "vacant"]:
			for near: bool in [false, true]:
				var parts: Array = []
				BuildingFrontage.append(parts, b, 1, door, 0.3, role, near)
				var count := 0
				for part: Array in parts:
					var xf: Transform3D = door.affine_inverse() * part[1]
					if absf(xf.origin.y) > 0.4:
						continue
					count += 1
					check(part[0] in [BuildingFrontage.TRIM, BuildingFrontage.METAL], "postbox uses existing door batches")
					var bounds := xf * AABB(-Vector3.ONE * 0.5, Vector3.ONE)
					check(bounds.position.x >= half + 0.104 and bounds.end.x < half + 0.38, "clear of casing and adjacent shutters")
					check(bounds.position.z >= 0.1499 and bounds.end.z <= 0.295, "postbox fits against wall")
					if count == 1:
						check_near(bounds.position.z, 0.15, 0.0001, "back touches wall")
						if role == "":
							heights[roundi(bounds.size.y * 1000.0)] = true
				var expected := 0
				if near and role in ["", "rental"]:
					expected = 5 if role == "rental" else 4
				check_eq(count, expected, "occupied entrances only at near detail")
	check_eq(heights.size(), 3, "three household profiles")
