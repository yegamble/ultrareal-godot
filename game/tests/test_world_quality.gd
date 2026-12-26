extends TestCase
## Up-close world quality: detailed furniture / door / fixture / prop meshes
## (variants by kind, size, material; inside the unit box; sane normals and
## part codes), render parts of windows / doors / roofs, per-instance damage
## data, lit windows from occupancy.

const ALL_DETAIL: Array[int] = [
	DetailMeshes.DOOR, DetailMeshes.GARAGE_DOOR, DetailMeshes.BED, DetailMeshes.TABLE, DetailMeshes.COFFEE_TABLE,
	DetailMeshes.CHAIR, DetailMeshes.SOFA, DetailMeshes.ARMCHAIR, DetailMeshes.LOW_CABINET, DetailMeshes.COUNTER,
	DetailMeshes.WARDROBE, DetailMeshes.BOOKSHELF, DetailMeshes.SHELVING, DetailMeshes.NIGHTSTAND, DetailMeshes.TOILET,
	DetailMeshes.BASIN, DetailMeshes.BATHTUB, DetailMeshes.SHOWER, DetailMeshes.FRIDGE, DetailMeshes.SINK_UNIT,
	DetailMeshes.STOVE, DetailMeshes.WASHER,
]


func _all_variants() -> Array[int]:
	var out: Array[int] = ALL_DETAIL.duplicate()
	for k: int in DetailMeshes.PROP_NAMES.size():
		out.append(DetailMeshes.PROP_BASE + k)
	return out


func test_detail_meshes_in_unit_box_with_finite_normals() -> void:
	for shape: int in _all_variants():
		var m: ArrayMesh = BuildingShapes.mesh(shape)
		var arr: Array = m.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var c: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		check(v.size() >= 36, "variant %d has geometry (%d verts)" % [shape, v.size()])
		check_eq(c.size(), v.size(), "variant %d has a colour per vertex" % shape)
		var bad: int = 0
		var outside: int = 0
		for i: int in v.size():
			var p: Vector3 = v[i]
			if absf(p.x) > 0.5001 or absf(p.y) > 0.5001 or absf(p.z) > 0.5001:
				outside += 1
			var nn: Vector3 = n[i]
			if not (nn.is_finite() and absf(nn.length() - 1.0) < 0.01):
				bad += 1
		check_eq(outside, 0, "variant %d vertices outside the unit box" % shape)
		check_eq(bad, 0, "variant %d non-unit / non-finite normals" % shape)
		var bb: AABB = m.get_aabb()
		# fills its box reasonably (the instance scale maps it onto the component)
		check(bb.size.x > 0.8 and bb.size.y > 0.8 and bb.size.z > 0.6, "variant %d spans its box: %s" % [shape, bb.size])


func test_variant_selection_by_kind_size_material() -> void:
	var K := SimBuilding
	var M := MaterialLibrary.Mat
	check_eq(DetailMeshes.variant_for(K.KIND_BED, Vector3(1.6, 0.55, 2.1), M.FABRIC, 75), DetailMeshes.BED, "double bed")
	check_eq(DetailMeshes.variant_for(K.KIND_TABLE, Vector3(1.6, 0.75, 0.9), M.TIMBER, 40), DetailMeshes.TABLE, "dining table")
	check_eq(DetailMeshes.variant_for(K.KIND_TABLE, Vector3(1.1, 0.45, 0.6), M.TIMBER, 15), DetailMeshes.COFFEE_TABLE, "coffee table")
	check_eq(DetailMeshes.variant_for(K.KIND_SOFA, Vector3(2.1, 0.85, 0.9), M.FABRIC, 55), DetailMeshes.SOFA, "sofa")
	check_eq(DetailMeshes.variant_for(K.KIND_SOFA, Vector3(0.85, 0.9, 0.85), M.FABRIC, 28), DetailMeshes.ARMCHAIR, "armchair")
	check_eq(DetailMeshes.variant_for(K.KIND_CABINET, Vector3(1.2, 2.0, 0.6), M.TIMBER, 70), DetailMeshes.WARDROBE, "wardrobe (tall, deep)")
	check_eq(DetailMeshes.variant_for(K.KIND_CABINET, Vector3(0.9, 1.9, 0.35), M.TIMBER, 35), DetailMeshes.BOOKSHELF, "bookshelf (tall, shallow)")
	check_eq(DetailMeshes.variant_for(K.KIND_CABINET, Vector3(0.6, 0.9, 0.6), M.TIMBER, 30), DetailMeshes.COUNTER, "kitchen counter (low, deep)")
	check_eq(DetailMeshes.variant_for(K.KIND_CABINET, Vector3(1.0, 0.85, 0.5), M.TIMBER, 40), DetailMeshes.LOW_CABINET, "dresser")
	check_eq(DetailMeshes.variant_for(K.KIND_CABINET, Vector3(0.45, 0.55, 0.4), M.TIMBER, 12), DetailMeshes.NIGHTSTAND, "nightstand")
	check_eq(DetailMeshes.variant_for(K.KIND_CABINET, Vector3(1.2, 1.8, 0.45), M.STEEL, 25), DetailMeshes.SHELVING, "steel shelving")
	check_eq(DetailMeshes.variant_for(K.KIND_FIXTURE, Vector3(0.4, 0.8, 0.7), M.CERAMIC, 25), DetailMeshes.TOILET, "ceramic low and deep = toilet")
	check_eq(DetailMeshes.variant_for(K.KIND_FIXTURE, Vector3(0.6, 0.85, 0.45), M.CERAMIC, 25), DetailMeshes.BASIN, "ceramic small = basin")
	check_eq(DetailMeshes.variant_for(K.KIND_FIXTURE, Vector3(1.7, 0.55, 0.75), M.CERAMIC, 60), DetailMeshes.BATHTUB, "ceramic long = bathtub")
	check_eq(DetailMeshes.variant_for(K.KIND_FIXTURE, Vector3(0.9, 2.0, 0.9), M.CERAMIC, 45), DetailMeshes.SHOWER, "ceramic tall = shower")
	check_eq(DetailMeshes.variant_for(K.KIND_FIXTURE, Vector3(0.7, 1.85, 0.7), M.METAL_SHEET, 75), DetailMeshes.FRIDGE, "metal tall = fridge")
	check_eq(DetailMeshes.variant_for(K.KIND_FIXTURE, Vector3(0.8, 0.9, 0.6), M.METAL_SHEET, 35), DetailMeshes.SINK_UNIT, "metal wide = sink")
	check_eq(DetailMeshes.variant_for(K.KIND_FIXTURE, Vector3(0.6, 0.9, 0.6), M.METAL_SHEET, 50), DetailMeshes.STOVE, "stove by mass")
	check_eq(DetailMeshes.variant_for(K.KIND_FIXTURE, Vector3(0.6, 0.85, 0.6), M.METAL_SHEET, 70), DetailMeshes.WASHER, "washer by mass")
	check_eq(DetailMeshes.variant_for(K.KIND_DOOR, Vector3(0.9, 2.1, 0.05), M.TIMBER, 30), DetailMeshes.DOOR, "panel door")
	check_eq(DetailMeshes.variant_for(K.KIND_DOOR, Vector3(4.8, 2.1, 0.05), M.METAL_SHEET, 30), DetailMeshes.GARAGE_DOOR, "garage door")
	check_eq(DetailMeshes.variant_for(K.KIND_WALL, Vector3(3, 2.6, 0.3), M.BRICK_MASONRY, 900), -1, "walls stay plain")
	# render shapes never leak into collision
	check_eq(BuildingShapes.shape_for(K.KIND_BED, Vector3(1.6, 0.55, 2.1)), BuildingShapes.SHAPE_BOX, "bed collides as a box")
	check_eq(BuildingShapes.render_shape(K.KIND_BED, Vector3(1.6, 0.55, 2.1), M.FABRIC, 75), DetailMeshes.BED, "bed renders detailed")
	# props by WorldInfo name
	for k: int in DetailMeshes.PROP_NAMES.size():
		check_eq(DetailMeshes.prop_variant(DetailMeshes.PROP_NAMES[k]), DetailMeshes.PROP_BASE + k, "prop %s" % DetailMeshes.PROP_NAMES[k])
	check_eq(DetailMeshes.prop_variant("spaceship"), -1, "unknown prop kind")


func test_render_materials_per_kind() -> void:
	var M := MaterialLibrary.Mat
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_FIXTURE, M.CERAMIC), MaterialLibrary.SANITARY, "toilet is sanitary ceramic, not floor tiles")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_ROOF_PITCHED, M.CERAMIC), MaterialLibrary.ROOF_TILE, "clay roof tiles")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_FIXTURE, M.METAL_SHEET), MaterialLibrary.APPLIANCE, "appliances enamelled")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_TABLE, M.TIMBER), MaterialLibrary.FURNITURE_WOOD, "furniture wood")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_WINDOW_FRAME, M.TIMBER), MaterialLibrary.PAINTED_TRIM, "painted frames")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_DOOR, M.TIMBER, true), MaterialLibrary.PAINTED_TRIM, "interior doors painted")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_WALL, M.TIMBER), M.TIMBER, "timber walls unchanged")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_FLOOR_SLAB, M.STEEL), M.CONCRETE, "composite deck has a concrete surface")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_FLOOR_SLAB, M.TIMBER), M.TIMBER, "timber floors unchanged")
	check_eq(MaterialLibrary.component_material_id(SimBuilding.KIND_BEAM, M.STEEL), M.STEEL, "exposed beams retain their steel finish")
	for id: int in MaterialLibrary.PSEUDO_PARAMS:
		check(MaterialLibrary.render_material(id) is ShaderMaterial, "pseudo material %d builds" % id)


func test_canonical_planar_frames() -> void:
	# a window frame in a wall running along Z (thin axis X)
	var f := Transform3D(Basis.IDENTITY, Vector3(5, 1.5, 2))
	var cf: Array = BuildingShapes.canonical(f, Vector3(0.1, 1.2, 1.4), Vector3(1, 0, 0))
	var s: Vector3 = cf[1]
	check_vec_near(s, Vector3(1.4, 1.2, 0.1), 1e-5, "thin axis becomes Z")
	var fz: Vector3 = (cf[0] as Transform3D).basis * Vector3(0, 0, 1)
	check_vec_near(fz, Vector3(1, 0, 0), 1e-5, "+Z points outward (+X wall)")
	var cf2: Array = BuildingShapes.canonical(f, Vector3(1.4, 1.2, 0.1), Vector3(0, 0, -1))
	check_vec_near((cf2[0] as Transform3D).basis * Vector3(0, 0, 1), Vector3(0, 0, -1), 1e-5, "+Z points outward (-Z wall)")
	# the same world box either way
	var a: Transform3D = (cf[0] as Transform3D) * Transform3D(Basis.from_scale(cf[1]), Vector3.ZERO)
	var corner: Vector3 = a * Vector3(0.5, 0.5, 0.5) - f.origin
	check_vec_near(corner.abs(), Vector3(0.05, 0.6, 0.7), 1e-5, "canonical box covers the wire box")


func _synthetic_building() -> SimBuilding:
	# one storey: front wall piece, window frame + glass, an exterior door, a
	# gable roof, and an interior bed (building-local, see docs/PROTOCOL.md)
	var b := SimBuilding.new()
	b.id = 77
	b.style = 1
	b.floors = 1
	var recs: Array = [
		# kind, mat, state, flags, pos, yaw, size, health, mass
		[1, 4, 0, 1, Vector3(-2.0, 1.45, 4.0), 0.0, Vector3(2.0, 2.6, 0.3), 1.0, 900.0],
		[20, 3, 0, 4, Vector3(1.0, 1.55, 4.0), 0.0, Vector3(1.4, 1.2, 0.1), 1.0, 20.0],
		[6, 5, 0, 4, Vector3(1.0, 1.55, 4.0), 0.0, Vector3(1.3, 1.1, 0.008), 1.0, 10.0],
		[7, 3, 0, 4, Vector3(4.0, 1.2, 0.0), 0.0, Vector3(0.05, 2.1, 0.9), 1.0, 30.0],
		[15, 9, 0, 1, Vector3(0.0, 4.0, 0.0), 0.0, Vector3(10.9, 2.0, 8.9), 1.0, 5000.0],
		[11, 11, 0, 2, Vector3(-1.0, 0.425, -2.0), PI, Vector3(1.6, 0.55, 2.1), 1.0, 75.0],
		[6, 5, 0, 4, Vector3(-3.0, 4.4, 4.0), 0.0, Vector3(1.0, 1.1, 0.008), 1.0, 10.0],
	]
	var raw := PackedByteArray()
	raw.resize(recs.size() * SimProto.COMPONENT_BYTES)
	for r: int in recs.size():
		var e: Array = recs[r]
		var o: int = r * SimProto.COMPONENT_BYTES
		raw[o] = e[0]
		raw[o + 1] = e[1]
		raw[o + 2] = e[2]
		raw[o + 3] = e[3]
		var p: Vector3 = e[4]
		var sz: Vector3 = e[6]
		raw.encode_float(o + 4, p.x)
		raw.encode_float(o + 8, p.y)
		raw.encode_float(o + 12, p.z)
		raw.encode_float(o + 16, e[5])
		raw.encode_float(o + 20, sz.x)
		raw.encode_float(o + 24, sz.y)
		raw.encode_float(o + 28, sz.z)
		raw.encode_float(o + 32, e[7])
		raw.encode_float(o + 36, e[8])
	b.set_components(raw)
	return b


func test_render_parts_windows_doors_roofs() -> void:
	var b: SimBuilding = _synthetic_building()
	var frame: Transform3D = b.local_frame(1)
	var parts: Array = BuildingSystem.render_parts(b, 1, frame, false, 0.3)
	check(parts.size() >= 10, "window: frame ring, sash ring, mullion, sill, board (%d parts)" % parts.size())
	var sill_out: bool = false
	for p: Array in parts:
		var xf: Transform3D = p[1]
		# a part that sticks out of the facade (z > wall face at 4.0 + 0.15)
		if (xf * Vector3(0, 0, 0.5)).z > 4.0 + 0.15 + 0.01 or (xf * Vector3(0, 0, -0.5)).z > 4.0 + 0.15 + 0.01:
			sill_out = true
	check(sill_out, "the sill projects outside the facade")
	var door: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), false, 0.3)
	check_eq(int(door[0][0]) % 1024, DetailMeshes.DOOR, "door leaf is the panel door mesh")
	check(door.size() >= 10, "door: leaf, handles, linings, architraves (%d)" % door.size())
	var leaf_closed: Transform3D = door[0][1]
	var door_open: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), true, 0.3)
	var leaf_open: Transform3D = door_open[0][1]
	check(leaf_open.origin.distance_to(leaf_closed.origin) > 0.3, "open leaf swings about its hinge")
	check_vec_near((door_open[door_open.size() - 1][1] as Transform3D).origin, (door[door.size() - 1][1] as Transform3D).origin, 1e-5, "casing stays put")
	# the leaf keeps the opening's width along Z (wall along Z), thickness along X
	var leaf_w: Vector3 = leaf_closed.basis * Vector3(1, 0, 0)
	check_near(absf(leaf_w.z), 0.9, 1e-4, "leaf width spans the opening")
	var roof: Array = BuildingSystem.render_parts(b, 4, b.local_frame(4), false, 0.3)
	check_eq(roof.size(), 7, "gable roof + 2 fascia + 4 barge boards")
	var fascia: Transform3D = roof[1][1]
	check(fascia.origin.y < 3.0 + 0.05 and fascia.origin.y > 2.7, "fascia hangs under the eave (y %.2f)" % fascia.origin.y)


func test_midrise_openings_match_bearing_walls() -> void:
	var b: SimBuilding = _synthetic_building()
	b.floors = 5
	for finish: int in 3:
		check_near(BuildingSystem.exterior_wall_thickness((1 << 8) | finish), BuildingSystem.WALL_T[finish], 1e-5, "house wall follows finish")
		b.style = (8 << 8) | finish
		var thickness: float = BuildingSystem.exterior_wall_thickness(b.style)
		check_near(thickness, 0.3, 1e-5, "precast panel thickness is independent of finish")
		var parts: Array = BuildingSystem.render_parts(b, 1, b.local_frame(1), false, thickness)
		var sill_z: float = -INF
		for part: Array in parts:
			var xf: Transform3D = part[1]
			sill_z = maxf(sill_z, (xf * Vector3(0, 0, 0.5)).z)
		check_near(sill_z, 4.2, 1e-5, "sill extends 50 mm beyond the panel")
	# The side door's casing sits against a 200 mm hall wall in either pose.
	b.comp_bytes[3 * SimProto.COMPONENT_BYTES + 3] |= SimBuilding.FLAG_INTERIOR
	for opened: bool in [false, true]:
		var door: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), opened, BuildingSystem.exterior_wall_thickness(b.style))
		var casing: Transform3D = door.back()[1]
		check_near(absf(casing.origin.x - b.pos(3).x), 0.11, 1e-5, "20 mm casing fits the hall wall")


func test_midrise_facades_and_roof_trim() -> void:
	var b: SimBuilding = _synthetic_building()
	b.style = (8 << 8) | 1
	check_eq(BuildingSystem.panel_finish(b.style, 1.2), MaterialLibrary.Mat.STONE, "stone plinth")
	check_eq(BuildingSystem.panel_finish(b.style, 4.0), MaterialLibrary.Mat.BRICK_MASONRY, "upper brick veneer")
	check_eq(BuildingSystem.panel_finish(8 << 8, 5.0), MaterialLibrary.Mat.TIMBER, "board cladding")
	var closed: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), false, 0.3)
	var opened: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), true, 0.3)
	var soffit: Transform3D = closed.back()[1]
	check_eq(soffit, opened.back()[1], "opening door leaves canopy in place")
	check(soffit.origin.x > 4.6 and soffit.origin.y > 2.3, "canopy projects outward above the door")
	var section := Vector3(3.6, 0.25, 11.0)
	var middle: Array = BuildingSystem.roof_edges(0, section, Transform3D.IDENTITY)
	var side: Array = BuildingSystem.roof_edges(-3.6, section, Transform3D.IDENTITY)
	check_eq(middle.size(), 4, "two capped ends on middle slab")
	check_eq(side.size(), 6, "one extra capped return on side slab")
	var end: Transform3D = side.back()[1]
	check(end.origin.x < -1.6 and end.origin.y > 0.48, "flashing on outer edge above deck")


func test_midrise_roof_services_stay_on_their_slab() -> void:
	var section := Vector3(3.4, 0.25, 10.0)
	for layout: int in [0, 5, 10, 63]:
		var count: int = 0
		var occupied: int = 0
		for x: float in [-3.5, 0.0, 3.5]:
			var parts: Array = BuildingSystem.roof_services(layout, x, section, Transform3D.IDENTITY)
			if parts.is_empty():
				continue
			occupied += 1
			count += parts.size()
			var lowest: float = INF
			for part: Array in parts:
				var xf: Transform3D = part[1]
				var half: Vector3 = xf.basis.get_scale() * 0.5
				lowest = minf(lowest, xf.origin.y - half.y)
				check(absf(xf.origin.x) + half.x < section.x * 0.5, "fitting stays clear of slab joint")
				check(absf(xf.origin.z) + half.z < section.z * 0.5 - 0.24, "fitting clears parapet")
			check_near(lowest, section.y * 0.5, 1e-5, "supports meet roof deck")
		check_eq(occupied, 2, "central plant and one bank of stacks")
		check(count >= 12 and count <= 24, "roof services cost at most 24 boxes per building")


func test_midrise_detail_ownership_and_damage() -> void:
	var b: SimBuilding = _synthetic_building()
	b.floors = 5
	b.style = 8 << 8
	# Isolate a rear window on an upper floor and a central roof slab.
	var raw: PackedByteArray = b.comp_bytes.slice(0, 2 * SimProto.COMPONENT_BYTES)
	raw[0] = SimBuilding.KIND_FLOOR_SLAB
	raw[1] = MaterialLibrary.Mat.STEEL
	raw.encode_float(4, 0.0)
	raw.encode_float(8, b.floors * BuildingSystem.STOREY_H + 0.025)
	raw.encode_float(12, 0.0)
	raw.encode_float(20, 3.4)
	raw.encode_float(24, 0.25)
	raw.encode_float(28, 10.0)
	raw.encode_float(SimProto.COMPONENT_BYTES + 8, 4.4)
	raw.encode_float(SimProto.COMPONENT_BYTES + 12, -5.0)
	b.set_components(raw)
	var bare: int = BuildingSystem.render_parts(b, 1, b.local_frame(1), false, 0.3).size()
	var shaded: Array = BuildingSystem.render_parts(b, 1, b.local_frame(1), false, 0.3, 2)
	check_eq(shaded.size(), bare + 2, "one folded sunshade on the selected elevation")
	var lip: Transform3D = shaded.back()[1]
	check(lip.origin.z < -5.5 and lip.origin.y < 5.0, "rear shade slopes outward from the head")
	var seen: Dictionary = {}
	for id: int in 16:
		b.id = id
		var job := BuildingSystem.BuildJob.new()
		job.buildings.append(b)
		job.states.append(b.states)
		job.want_collision = true
		BuildingSystem._build_job(job)
		check_eq(job.col_owner.size(), 1, "only the load-bearing slab collides")
		var owners: Array[int] = [0, 0]
		for group: BuildingSystem.GroupData in job.groups:
			for key: int in group.keys:
				owners[key] += 1
		check(owners[0] == 14 or owners[0] == 23, "slab owns its coping and one or two air handlers")
		seen[owners[1]] = true
	check(seen.has(bare) and seen.has(bare + 2), "building IDs produce varied elevations")
	for state: int in [BuildingSystem.STATE_DETACHED, BuildingSystem.STATE_REMOVED]:
		var job := BuildingSystem.BuildJob.new()
		job.buildings.append(b)
		job.states.append(PackedByteArray([state, state]))
		BuildingSystem._build_job(job)
		check_eq(job.instance_count, bare + 1 if state == BuildingSystem.STATE_DETACHED else 0, "no orphaned shades or plant")


func test_facades_clear_eaves_at_all_texel_phases() -> void:
	var b: SimBuilding = _synthetic_building()
	var shelter := ShelterMap.new()
	shelter.res = 32
	# Synthetic roof projects 45 cm beyond both walls. Slide the grid a
	# whole texel and turn the building through the worst diagonal case.
	for yaw: float in [0.0, 0.25 * PI, 0.5 * PI]:
		b.yaw = yaw
		for phase: int in 16:
			var start: float = -12.8 + phase * 0.05
			shelter.rect = Vector4(start, start, 25.6, 1.0 / 25.6)
			shelter.heights = ShelterMap.rasterize([b], Vector3.ZERO, start, start, 0.8, 32)
			var p: Vector3 = b.basis() * Vector3(0, 1.6, 4)
			var n: Vector3 = b.basis().z
			check(not BuildingSystem.face_reads_interior(-1, p, n, shelter), "overhang never paints exterior plaster")
			check(BuildingSystem.face_reads_interior(-1, p, -n, shelter), "plaster remains inside")
	shelter.free()


func test_sectioned_gables_share_courses_and_only_finish_their_ends() -> void:
	var b: SimBuilding = _synthetic_building()
	var piece: PackedByteArray = b.comp_bytes.slice(4 * SimProto.COMPONENT_BYTES, 5 * SimProto.COMPONENT_BYTES)
	var layout: int = 127 << 16
	for yaw: float in [0.0, PI * 0.5]:
		var raw := PackedByteArray()
		for j: int in 3:
			piece.encode_float(4 if yaw == 0.0 else 12, (j - 1) * 3.05)
			piece.encode_float(4 if yaw != 0.0 else 12, 0.0)
			piece.encode_float(16, yaw)
			piece.encode_float(20, 3.05)
			raw.append_array(piece)
		b.set_components(raw)
		for i: int in 3:
			var parts: Array = BuildingSystem.render_parts(b, i, b.local_frame(i), false, 0.3)
			check_eq(parts.size(), 3 if i == 1 else 5, "fascia everywhere, barge boards at free ends only")
			var code: float = -BuildingSystem.facade_z(b, i, b.kind(i), false, layout)
			check_eq(floori(code), 128, "single batch of shingles")
			check_near((fposmod(code, 1.0) - 0.5) * 128.0, (i - 1) * (3.05 if yaw == 0.0 else -3.05), 0.002, "unbroken metric offset along local X")
			check_near(BuildingSystem.weather_offset(b, i, b.kind(i)), 1.0, 0.0, "eave has no ground moss")


func test_house_trim_orientation_and_ownership() -> void:
	var b: SimBuilding = _synthetic_building()
	var n: int = SimProto.COMPONENT_BYTES
	var raw: PackedByteArray = b.comp_bytes.duplicate()
	raw.encode_float(3 * n + 4, 0.0)
	raw.encode_float(3 * n + 12, 4.0)
	raw.encode_float(3 * n + 20, 0.90)
	raw.encode_float(3 * n + 28, 0.05)
	b.set_components(raw)
	var closed: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), false, 0.3)
	var opened: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), true, 0.3)
	for i: int in range(-4, 0):
		var part: Transform3D = closed[i][1]
		check_eq(part, opened[i][1], "porch hood and brackets stay on the wall")
		check(part.origin.z > 4.15, "hood sits on the street face")
	var plain: int = BuildingSystem.render_parts(b, 1, b.local_frame(1), false, 0.3).size()
	for layout: int in [1, 2]:
		var parts: Array = BuildingSystem.render_parts(b, 1, b.local_frame(1), false, 0.3, layout)
		check_eq(parts.size(), plain + 3, "two jambs and a head")
		for j: int in [-3, -2]:
			var xf: Transform3D = parts[j][1]
			var x: float = absf(xf.origin.x - b.pos(1).x)
			check(x - xf.basis.x.length() * 0.5 > 0.70 and x + xf.basis.x.length() * 0.5 < 0.925, "shutters clear opening and next bay")
			check_eq(int(parts[j][0]) / 1024, MaterialLibrary.Mat.TIMBER if layout == 1 else MaterialLibrary.PAINTED_TRIM, "alternate shutters and trim")
	var variants: Dictionary = {}
	var system := BuildingSystem.new()
	for id: int in 8:
		b.id = id
		var wall: Color = system.component_custom(b, 0)
		var frame: Color = system.component_custom(b, 1)
		check_eq(floori(-frame.b), floori(-wall.b) + 128, "window bank matches facade colour")
		variants[floori(-wall.b)] = true
		var job := BuildingSystem.BuildJob.new()
		job.buildings.append(b)
		job.states.append(b.states)
		job.want_collision = true
		BuildingSystem._build_job(job)
		check_eq(job.col_owner.size(), b.count() - 1, "no new colliders on fittings")
		for group: BuildingSystem.GroupData in job.groups:
			for i: int in group.keys.size():
				var owner: int = group.keys[i]
				var z: float = group.buf[i * BuildingSystem.FLOATS_PER_INSTANCE + 14]
				check_eq(z, system.component_custom(b, owner).b, "worker and main thread agree on finish")
	check(variants.size() >= 3, "neighbouring IDs receive varied palettes")
	system.free()


func test_midrise_bands_follow_the_slab_perimeter() -> void:
	var foundation := Vector3(12.0, 0.5, 10.0)
	var outer := Vector3(4.0, 0.25, 10.0)
	var front := Vector3(4.0, 0.25, 3.0)
	var identity: Transform3D = Transform3D.IDENTITY
	var edges: Array = BuildingSystem.string_course(0, 1, 5, foundation, Vector3(-4, 3, 0), outer, identity)
	check_eq(edges.size(), 6, "front, back and one side on full-depth strip")
	for part: Array in edges:
		var xf: Transform3D = part[1]
		check(xf.origin.x < -2.0 or absf(xf.origin.z) > 5.0, "edge trim faces away from hall")
	var hall: Vector3 = Vector3(0, 3, 3.5)
	check_eq(BuildingSystem.string_course(0, 1, 5, foundation, hall, front, identity).size(), 2, "hall lands at a single external edge")
	check(BuildingSystem.string_course(1, 1, 5, foundation, Vector3.ZERO, front, identity).is_empty(), "no string course at stairwell")
	check(BuildingSystem.string_course(0, 2, 5, foundation, hall, front, identity).is_empty(), "plinth only")
	check_eq(BuildingSystem.string_course(2, 4, 5, foundation, hall, front, identity).size(), 2, "penthouse course")
	check_eq(BuildingSystem.string_course(1, 2, 5, foundation, hall, front, identity).size(), 2, "all storeys")


func test_ground_weathering_does_not_repeat_up_a_facade() -> void:
	var b: SimBuilding = _synthetic_building()
	check_near(BuildingSystem.weather_offset(b, 0, b.kind(0)), 0.0, 1e-5, "wall at grade receives splash")
	var raw: PackedByteArray = b.comp_bytes.duplicate()
	raw.encode_float(8, 2.05)
	b.set_components(raw)
	check_near(BuildingSystem.weather_offset(b, 0, b.kind(0)), 0.5, 1e-5, "raised wall fades continuously")
	raw.encode_float(8, 4.3)
	b.set_components(raw)
	check_near(BuildingSystem.weather_offset(b, 0, b.kind(0)), 1.0, 1e-5, "upper walls never restart moss")
	check_near(BuildingSystem.weather_offset(b, 6, b.kind(6)), 0.0, 0.0, "glass keeps its light channel")


func test_damage_custom_data() -> void:
	check_near(BuildingSystem.component_damage(0, 1.0), 0.0, 1e-6, "intact")
	check_near(BuildingSystem.component_damage(0, 0.4), 0.6, 1e-6, "health 0.4")
	check_near(BuildingSystem.component_damage(1, 1.0), BuildingSystem.STATE1_DAMAGE, 1e-6, "state 1 always shows damage")
	check_near(BuildingSystem.component_damage(1, 0.2), 0.8, 1e-6, "state 1 + low health")


func test_ipc_detail_instances_and_damage_data() -> void:
	var why: String = SimHarness.unavailable("ipc")
	if why != "" and skip(why):
		return
	var h := SimWorldHarness.new(self)
	if not await h.start("ipc", SimProto.MODE_CREATE, "", SimHarness.config_json("suburb", "7")):
		return
	check(await h.settle(90000), "streamed")
	var w: SimWorld = h.world
	var b: SimBuilding = w.buildings.nearest_building(h.local_spawn())
	if not check(b != null, "building near the spawn"):
		await h.stop()
		return
	var seen: Dictionary = {}
	var wall: int = -1
	for i: int in b.count():
		var k: int = b.kind(i)
		var g: PackedInt32Array = w.buildings.instance_groups(b.id, i)
		if g.is_empty():
			continue
		var shape: int = (g[0] & (BuildingSystem.INTERIOR_BIT - 1)) % 1024
		for gk: int in g:
			if BuildingShapes.is_detail((gk & (BuildingSystem.INTERIOR_BIT - 1)) % 1024):
				shape = (gk & (BuildingSystem.INTERIOR_BIT - 1)) % 1024
		if k in [SimBuilding.KIND_BED, SimBuilding.KIND_TABLE, SimBuilding.KIND_CHAIR, SimBuilding.KIND_SOFA, SimBuilding.KIND_CABINET, SimBuilding.KIND_FIXTURE, SimBuilding.KIND_DOOR]:
			check(BuildingShapes.is_detail(shape), "kind %d renders a detailed mesh (shape %d)" % [k, shape])
			seen[k] = true
		if k == SimBuilding.KIND_WINDOW_FRAME:
			check(g.size() >= 10, "window frame renders a profiled frame (%d instances)" % g.size())
		if k == SimBuilding.KIND_WALL and not b.is_interior(i) and wall < 0 and b.states[i] == 0:
			wall = i
	check(seen.has(SimBuilding.KIND_DOOR) and seen.has(SimBuilding.KIND_BED), "doors and beds seen: %s" % str(seen.keys()))
	if check(wall >= 0, "an intact exterior wall"):
		var c0: Variant = w.buildings.instance_custom(b.id, wall)
		check(c0 is Color and is_equal_approx((c0 as Color).a, 1.0) and (c0 as Color).r < 0.01, "intact wall: no damage, MultiMesh marker set (%s)" % str(c0))
		var hit: Dictionary = w.buildings.hit_for(b.id, wall)
		var jc: float = w.buildings.critical_impulse(b, wall)
		check_eq(w.buildings.strike(hit, Vector3(0, 0, -jc * 0.5)), "damaged", "half-critical strike damages")
		var c1: Variant = w.buildings.instance_custom(b.id, wall)
		check(c1 is Color and absf((c1 as Color).r - (1.0 - b.health(wall))) < 1e-4 and (c1 as Color).r > 0.3, "damage shows immediately (%s, health %.2f)" % [str(c1), b.health(wall)])
	# StructuralUpdate state 1 on an undamaged component
	var other: int = -1
	for i: int in b.count():
		if i != wall and b.kind(i) == SimBuilding.KIND_WALL and b.states[i] == 0 and b.health(i) > 0.99:
			other = i
			break
	if check(other >= 0, "another intact wall"):
		w.buildings.apply_structural(b.id, PackedInt32Array([other]), PackedByteArray([1]))
		var c2: Variant = w.buildings.instance_custom(b.id, other)
		check(c2 is Color and (c2 as Color).r >= BuildingSystem.STATE1_DAMAGE - 1e-4, "state 1 shows damage at once (%s)" % str(c2))
		w.buildings.flush()
		var c3: Variant = w.buildings.instance_custom(b.id, other)
		check(c3 is Color and (c3 as Color).r >= BuildingSystem.STATE1_DAMAGE - 1e-4, "and after the chunk rebuild (%s)" % str(c3))
	for i: int in b.count():
		if b.kind(i) == SimBuilding.KIND_BED:
			var cb: Variant = w.buildings.instance_custom(b.id, i)
			check(cb is Color and (cb as Color).b > 0.99, "interior flag on furniture (%s)" % str(cb))
			break
	await h.stop()


## Height (metres at nominal height) where a vertical ray from above at
## unit-space (0.03, [param z]) first hits the variant's mesh.
func _top_at_front(shape: int, nominal_h: float, z: float) -> float:
	var arr: Array = BuildingShapes.mesh(shape).surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var top: float = -INF
	var o := Vector3(0.03, 2.0, z)
	for t: int in range(0, idx.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(o, Vector3.DOWN, v[idx[t]], v[idx[t + 1]], v[idx[t + 2]])
		if hit != null:
			top = maxf(top, ((hit as Vector3).y + 0.5) * nominal_h)
	return top


func test_seat_and_bed_heights_match_core_spots() -> void:
	# core/pop seats people at floor + 0.45 m and lays sleepers on the bed box top
	check_near(_top_at_front(DetailMeshes.SOFA, 0.85, 0.2), 0.45, 0.01, "sofa seat top")
	check_near(_top_at_front(DetailMeshes.ARMCHAIR, 0.9, 0.2), 0.45, 0.01, "armchair seat top")
	check_near(_top_at_front(DetailMeshes.CHAIR, 0.9, 0.1), 0.46, 0.015, "chair seat top")
	check_near(_top_at_front(DetailMeshes.BED, 0.55, 0.1), 0.55, 0.005, "bed top = box top")
