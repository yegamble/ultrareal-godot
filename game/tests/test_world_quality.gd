extends TestCase
## Up-close world quality: detailed furniture / door / fixture / prop meshes
## (variants by kind, size, material; inside the unit box; sane normals and
## part codes), render parts of windows / doors / roofs, per-instance damage
## data, lit windows from occupancy.

const ALL_DETAIL: Array[int] = [
	DetailMeshes.DOOR, DetailMeshes.DOOR_PAIR, DetailMeshes.DOOR_HORIZONTAL, DetailMeshes.GARAGE_DOOR, DetailMeshes.BED, DetailMeshes.TABLE, DetailMeshes.COFFEE_TABLE,
	DetailMeshes.CHAIR, DetailMeshes.SOFA, DetailMeshes.ARMCHAIR, DetailMeshes.LOW_CABINET, DetailMeshes.COUNTER,
	DetailMeshes.WARDROBE, DetailMeshes.BOOKSHELF, DetailMeshes.SHELVING, DetailMeshes.NIGHTSTAND, DetailMeshes.TOILET,
	DetailMeshes.BASIN, DetailMeshes.BATHTUB, DetailMeshes.SHOWER, DetailMeshes.FRIDGE, DetailMeshes.SINK_UNIT,
	DetailMeshes.STOVE, DetailMeshes.WASHER, DetailMeshes.CLINIC_DRAWERS, DetailMeshes.CLINIC_SUPPLIES,
	DetailMeshes.WORKSTATION, DetailMeshes.PLACE_SETTINGS, DetailMeshes.READING,
]


func _all_variants() -> Array[int]:
	var out: Array[int] = ALL_DETAIL.duplicate()
	for i: int in range(BuildingArchitecture.PORTICO, BuildingArchitecture.GRASSES + 1):
		out.append(i)
	for i: int in range(BuildingFrontage.CONDITIONER, BuildingFrontage.SIGN_BASE + BuildingFrontage.USES.size()):
		out.append(i)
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


func test_entry_layouts_and_geometry_cost() -> void:
	var b: SimBuilding = _synthetic_building()
	var seen := {}
	for id: int in range(1, 49):
		b.id = id
		var door: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), false, 0.3)
		seen[int(door[0][0]) % 1024] = true
	check_eq(seen.size(), 3, "three exterior layouts across the block")
	for shape: int in [DetailMeshes.DOOR, DetailMeshes.DOOR_PAIR, DetailMeshes.DOOR_HORIZONTAL]:
		check(seen.has(shape), "exterior layout %d used" % shape)
		var mesh: ArrayMesh = BuildingShapes.mesh(shape)
		check_eq(mesh.get_surface_count(), 1, "one surface per leaf")
		check(mesh.surface_get_array_index_len(0) <= 180 * 3, "within the original four-panel budget")
		var normals: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
		for side: float in [-1.0, 1.0]:
			var slopes: int = 0
			for n: Vector3 in normals:
				if n.z * side > 0.01 and absf(n.z) < 0.99:
					slopes += 1
			check(slopes >= 32, "at least two bevelled panels per face")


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
	check(door.size() >= 10, "door: leaf, handles, linings, architraves (%d)" % door.size())
	var leaf_closed: Transform3D = door[0][1]
	var door_open: Array = BuildingSystem.render_parts(b, 3, b.local_frame(3), true, 0.3)
	check_eq(door[0][0], door_open[0][0], "swing preserves panel layout")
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
		# Sash divisions vary with the building ID. Compare each window
		# with its own bare frame, both before and after losing support.
		var frame_count := BuildingSystem.render_parts(b, 1, b.local_frame(1), false, 0.3).size()
		var extra: int = owners[1] - frame_count
		check(extra == 0 or extra == 2, "one complete shade or none on building %d" % id)
		seen[extra] = true
		for state: int in [BuildingSystem.STATE_DETACHED, BuildingSystem.STATE_REMOVED]:
			var damaged := BuildingSystem.BuildJob.new()
			damaged.buildings.append(b)
			damaged.states.append(PackedByteArray([state, state]))
			BuildingSystem._build_job(damaged)
			var remaining: Array[int] = [0, 0]
			for group: BuildingSystem.GroupData in damaged.groups:
				for key: int in group.keys:
					remaining[key] += 1
			var detached := state == BuildingSystem.STATE_DETACHED
			check_eq(remaining[0], 1 if detached else 0, "no orphaned roof plant on building %d" % id)
			check_eq(remaining[1], frame_count if detached else 0, "no orphaned shade on building %d" % id)
			check_eq(damaged.instance_count, frame_count + 1 if detached else 0, "no extra instances on building %d" % id)
	check(seen.has(0) and seen.has(2), "building IDs produce varied elevations")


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


func test_verge_trim_only_at_real_gable_ends() -> void:
	var b: SimBuilding = _synthetic_building()
	var raw: PackedByteArray = b.comp_bytes.slice(4 * SimProto.COMPONENT_BYTES, 5 * SimProto.COMPONENT_BYTES)
	var sections := PackedByteArray()
	for i: int in 3:
		sections.append_array(raw)
	for axis: int in [0, 1]:
		for i: int in 3:
			var offset: int = i * SimProto.COMPONENT_BYTES
			sections.encode_float(offset + 4, (i - 1) * 3.2 if axis == 0 else 0.0)
			sections.encode_float(offset + 12, (i - 1) * 3.2 if axis == 1 else 0.0)
			sections.encode_float(offset + 16, axis * PI * 0.5)
			sections.encode_float(offset + 20, 3.2)
		b.set_components(sections)
		for i: int in 3:
			var parts: Array = BuildingSystem.render_parts(b, i, b.local_frame(i), false, 0.3)
			check_eq(parts.size(), 3 if i == 1 else 5, "two barge boards at each exposed end only")
			for k: int in range(3, parts.size()):
				var pos: Vector3 = (parts[k][1] as Transform3D).origin
				check_near(pos.x if axis == 0 else pos.z, (i - 1) * (4.8 - 0.015), 0.001, "boards lie at gable, not section joint")
	sections.encode_float(SimProto.COMPONENT_BYTES + 8, 4.25)
	b.set_components(sections)
	check_eq(BuildingSystem.roof_ends(b, 1), 3, "an adjacent but higher roof has two exposed ends")


func test_property_finish_survives_damage_rebuild_and_rebase() -> void:
	var w := SimWorld.new()
	w.info = {"population": {"building_roles": {"77": "abandoned"}}}
	var bs := BuildingSystem.new()
	bs.world = w
	add(bs)
	var ch := SimChunkData.new()
	ch.has_buildings = true
	var b: SimBuilding = _synthetic_building()
	ch.buildings = [b]
	bs.set_chunk(ch)
	bs.flush()
	var finish: float = BuildingSystem.facade_finish(77, "abandoned")
	check(finish >= 3.0 and finish < 4.0, "abandoned finish range")
	check_near((bs.instance_custom(b.id, 0) as Color).g, finish, 0.00001, "wall finish from role")
	check_near((bs.instance_custom(b.id, 4) as Color).g, finish, 0.00001, "roof shares paint seed")
	check_eq((bs.instance_custom(b.id, 2) as Color).g, 0.0, "glass reserves y for indoor lights")
	check_eq((bs.instance_custom(b.id, 5) as Color).g, 0.0, "furniture is not weathered as an exterior")
	bs.set_origin(Vector3(-4096, 0, 4096))
	bs.apply_structural(b.id, PackedInt32Array([0]), PackedByteArray([1]))
	check_near((bs.instance_custom(b.id, 0) as Color).g, finish, 0.00001, "damage does not change paint")
	bs.flush()
	check_near((bs.instance_custom(b.id, 0) as Color).g, finish, 0.00001, "rebuild preserves finish")
	check(BuildingSystem.facade_finish(78, "") != BuildingSystem.facade_finish(77, ""), "distinct property seed")
	for mat: int in [MaterialLibrary.Mat.BRICK_MASONRY, MaterialLibrary.ROOF_TILE]:
		var shader: ShaderMaterial = MaterialLibrary.render_material(mat)
		check(shader.get_shader_parameter("base_color") is Color, "source_color gets an sRGB Color")
	w.free()


func test_domestic_drapes_follow_window_use() -> void:
	var w := SimWorld.new()
	var bs := BuildingSystem.new()
	bs.world = w
	add(bs)
	var ch := SimChunkData.new()
	ch.has_buildings = true
	ch.buildings = [_synthetic_building()]
	var roles: Array[String] = ["", "rental", "vacant", "abandoned", "shop", "office"]
	for i: int in roles.size():
		w.info = {"population": {"building_roles": {"77": roles[i]}}}
		bs.set_chunk(ch)
		bs.flush()
		var pane: Color = bs.instance_custom(77, 2)
		check_eq(pane.a, float(i + 1), "glazing selector for " + roles[i])
		check_eq(pane.a < 1.5, i == 0, "only domestic windows can gather fabric")
	w.free()


func test_frontage_tracks_use_detail_and_destruction() -> void:
	var w := SimWorld.new()
	var bs := BuildingSystem.new()
	bs.world = w
	add(bs)
	var ch := SimChunkData.new()
	ch.has_buildings = true
	var b: SimBuilding = _synthetic_building()
	ch.buildings = [b]
	check_eq(bs.building_role(b.id), "", "older WorldInfo defaults to a home")
	w.info = {"population": {"building_roles": {"77": "cafe"}}}
	var sides: Array = []
	BuildingFrontage.append(sides, b, 3, b.local_frame(3), 0.3, "cafe", true)
	check(sides.is_empty(), "side door gets no street sign")
	# Turn the narrow entrance toward the street.
	var off: int = SimProto.COMPONENT_FLOATS * 3
	b.comp_f[off + 1] = 0.0
	b.comp_f[off + 3] = 4.0
	b.comp_f[off + 5] = 0.9
	b.comp_f[off + 7] = 0.05
	var sign: int = BuildingFrontage.TRIM + BuildingFrontage.SIGN_BASE + BuildingFrontage.USES.find("cafe")
	var planter: int = BuildingFrontage.TRIM + BuildingFrontage.PLANTER
	bs.set_chunk(ch)
	bs.flush()
	check(not bs.instance_groups(77, 3).has(sign), "no text mesh outside detail range")
	check(not bs.instance_groups(77, 1).has(planter), "no flowers outside detail range")
	ch.detail = 1
	bs.set_chunk(ch)
	bs.flush()
	check(bs.instance_groups(77, 3).has(sign), "café sign over the pedestrian entrance")
	check(bs.instance_groups(77, 1).has(planter), "window box is attached to its frame")
	check_eq((bs.instance_custom(77, 2) as Color).a, 5.0, "clear shopfront")
	bs.set_occupancy(77, [{"storey": 0, "room": 1, "awake": true}])
	check((bs.instance_custom(77, 2) as Color).g > 0.0, "shop occupancy lights the room")
	check_eq((bs.instance_custom(77, 2) as Color).a, 5.0, "light updates retain glazing style")
	bs.apply_structural(77, PackedInt32Array([1, 3]), PackedByteArray([3, 3]))
	check_eq(bs.visible_instances(77, 1), 0, "destroyed frame loses window box immediately")
	check_eq(bs.visible_instances(77, 3), 0, "destroyed entrance loses sign immediately")
	bs.flush()
	check(not bs.instance_groups(77, 3).has(sign), "rebuild does not resurrect awning")
	w.free()


func test_frontage_joins_and_abandonment() -> void:
	var b: SimBuilding = _synthetic_building()
	var planks: Array = []
	BuildingFrontage.append(planks, b, 1, b.local_frame(1), 0.3, "abandoned", true)
	check(planks.size() >= 2 and planks.size() <= 4, "boarded lower-storey opening")
	for plank: Array in planks:
		check_eq(plank[0], BuildingFrontage.WOOD, "timber plank")
		var t: Transform3D = plank[1]
		check(t.origin.z > b.pos(1).z + 0.15, "outside wall")
		check(t.basis.x.x > b.size(1).x, "plank bridges both jambs")
	var gutters: Array = []
	BuildingFrontage.append(gutters, b, 4, b.local_frame(4), 0.3, "", true)
	var elbows: int = 0
	for item: Array in gutters:
		var xf: Transform3D = item[1]
		if absf(xf.basis.z.y) < 0.1:
			continue
		elbows += 1
		var end: Vector3 = Vector3.BACK * 0.5 * signf(xf.origin.z)
		var top: Vector3 = xf * end
		var foot: Vector3 = xf * -end
		check_near(top.y, 3.0 - 0.047, 0.04, "elbow connects to gutter")
		check_near(absf(foot.z), 4.0 + 0.041, 0.015, "return reaches downpipe against wall")
	check_eq(elbows, 2, "one downpipe per eave")


func test_venue_lettering() -> void:
	for k: int in BuildingFrontage.USES.size():
		var m: ArrayMesh = BuildingShapes.mesh(BuildingFrontage.SIGN_BASE + k)
		var vertices: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var ink: int = 0
		for v: Vector3 in vertices:
			if v.z > 0.545 / 1.12 and v.y > -0.4:
				ink += 1
		check(ink > 18, "%s has raised lettering on its face" % BuildingFrontage.USES[k])


func test_tabletop_selection_and_quality() -> void:
	var w := SimWorld.new()
	add(w)
	var bs: BuildingSystem = w.buildings
	var settings: Node = w.get_node("/root/Settings")
	var saved: Dictionary = settings.values.duplicate(true)
	settings.apply_preset(2)   # High
	var ch := SimChunkData.new()
	ch.has_buildings = true
	ch.detail = 1
	var b: SimBuilding = _synthetic_building()
	# Desk from settle/interior.go with a chair at the local +Z edge.
	var table: PackedByteArray = b.comp_bytes.slice(5 * SimProto.COMPONENT_BYTES, 6 * SimProto.COMPONENT_BYTES)
	table[0] = SimBuilding.KIND_TABLE
	table[1] = MaterialLibrary.Mat.TIMBER
	table.encode_float(20, 1.2)
	table.encode_float(24, 0.75)
	table.encode_float(28, 0.6)
	b.set_components(table)
	ch.buildings = [b]
	w.info = {"population": {"building_roles": {"77": "office"}}}
	bs.set_chunk(ch)
	bs.flush()
	var station: int = BuildingSystem.INTERIOR_BIT + MaterialLibrary.FURNITURE_WOOD * 1024 + DetailMeshes.WORKSTATION
	check(bs.instance_groups(77, 0).has(station), "office desk gets computer")
	var c: BuildingSystem.BChunk = bs._chunks[ch.key()]
	if c.group_keys.has(station):
		var buf: PackedFloat32Array = c.group_data[c.group_keys.find(station)].buf
		check_near(buf[7] - buf[5] * 0.5, b.pos(0).y + 0.375, 0.0001, "monitor sits on desktop")
	settings.apply_preset(0)   # Low
	bs.flush()
	check_eq(bs.visible_instances(77, 0), 1, "lower detail preserves real desk only")
	settings.apply_preset(2)   # High
	bs.flush()
	check_eq(bs.visible_instances(77, 0), 2, "restoring detail schedules near rebuild")
	bs.apply_structural(b.id, PackedInt32Array([0]), PackedByteArray([3]))
	check_eq(bs.visible_instances(77, 0), 0, "destroyed desk leaves no screen floating")
	var dining := Vector3(1.6, 0.75, 0.9)
	check_eq(DetailMeshes.tabletop_for(Vector3(1.1, 0.45, 0.6), "cafe", 3), DetailMeshes.PLACE_SETTINGS, "compact café table")
	check_eq(DetailMeshes.tabletop_for(dining, "cafe", 3), DetailMeshes.PLACE_SETTINGS, "set café table")
	check_eq(DetailMeshes.tabletop_for(dining, "clinic", 3), DetailMeshes.READING, "reading material at clinic")
	check_eq(DetailMeshes.tabletop_for(Vector3(1.8, 0.9, 0.7), "office", 0), -1, "leave workbench free")
	for role: String in ["vacant", "abandoned"]:
		check_eq(DetailMeshes.tabletop_for(b.size(0), role, 0), -1, "no workstation if empty")
		check_eq(DetailMeshes.tabletop_for(dining, role, 0), -1, "no place settings if empty")
	settings.values = saved
	settings.apply()


func test_indexed_quads_preserve_hard_edges_and_winding() -> void:
	var box: ArrayMesh = BuildingShapes.mesh(BuildingShapes.SHAPE_BOX)
	check_eq(box.surface_get_array_len(0), 24, "four vertices per box face")
	check_eq(box.surface_get_array_index_len(0), 36, "twelve triangles per box")
	var a := Vector3(-1, 0, 1)
	var b := Vector3(1, 0, 1)
	var c := Vector3(0.4, 1, -1)
	var d := Vector3(-0.3, 1, -1)
	for side: float in [-1.0, 1.0]:
		var direct := BuildingShapes.Builder.new()
		var indexed := BuildingShapes.Builder.new()
		for builder: BuildingShapes.Builder in [direct, indexed]:
			builder.set_metric(Vector3(2, 1, 3))
			builder.col = Color(0.2, 0.4, 0.5, 0.75)
		var normal: Vector3 = Vector3(0, 2, 1).normalized() * side
		direct.tri(a, b, c, normal)
		direct.tri(a, c, d, normal)
		indexed.quad(a, b, c, d, normal)
		check_eq(indexed.v.size(), 4, "single shared diagonal")
		for k: int in 6:
			var j: int = indexed.idx[k]
			check_eq(indexed.v[j], direct.v[k], "same wound triangle position")
			check_eq(indexed.n[j], direct.n[k], "same face normal")
			check_eq(indexed.c[j], direct.c[k], "same surface colour")


func test_clinic_casework() -> void:
	var d := DetailMeshes
	check_eq(d.fixture_for(d.STOVE, "clinic", 0.6), d.CLINIC_DRAWERS, "replace hob with clinical drawers")
	check_eq(d.fixture_for(d.FRIDGE, "clinic", 1.075), d.CLINIC_SUPPLIES, "supply shelves in former appliance footprint")
	for shape: int in [d.FRIDGE, d.STOVE, d.SINK_UNIT]:
		check_eq(d.fixture_for(shape, "rental", 0.6), shape, "working domestic kitchen")
		check_eq(d.fixture_for(shape, "clinic", 3.65), shape, "preserve upstairs")
	check_eq(d.fixture_for(d.SINK_UNIT, "clinic", 0.6), d.SINK_UNIT, "keep sink")


# Hold a worker until the streaming thread can retire its key. The timeout
# prevents a regression that synchronously joins it from hanging the suite.
static func _hold_build(release: Semaphore) -> void:
	var deadline: int = Time.get_ticks_msec() + 1000
	while not release.try_wait() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(1)


func test_unload_during_build_and_same_key_reload() -> void:
	var bs := BuildingSystem.new()
	add(bs)
	bs.max_jobs = 1
	var ch := SimChunkData.new()
	ch.has_buildings = true
	ch.buildings = [_synthetic_building()]
	bs.set_chunk(ch)
	var old: BuildingSystem.BChunk = bs._chunks[ch.key()]
	var release := Semaphore.new()
	old.task = ThreadGuard.task(_hold_build.bind(release), "held building snapshot")
	old.dirty = false
	bs.drop_chunk(ch.key())
	check(bs.get_building(77) == null and bs.chunk_count() == 0, "dropped key disappears immediately")
	check_eq(bs.pending_count(), 1, "unfinished worker remains accounted for")
	var replacement: SimBuilding = _synthetic_building()
	replacement.id = 78
	ch.buildings = [replacement]
	bs.set_chunk(ch)
	bs.pump(10.0)
	var current: BuildingSystem.BChunk = bs._chunks[ch.key()]
	check(current.task < 0 and current.dirty, "worker cap includes a retired job")
	release.post()
	bs.flush()
	check_eq(bs.pending_count(), 0, "explicit flush drains both jobs")
	check_eq(bs.stat_builds, 1, "only the replacement committed")
	check(bs.get_building(78) == replacement and bs.visible_instances(78, 3) > 0, "replacement retained its door")
	# Exercise ordinary frame collection with an actual snapshot as well.
	bs.set_chunk(ch)
	bs.pump(10.0)
	bs.drop_chunk(ch.key())
	var deadline: int = Time.get_ticks_msec() + 3000
	while bs.pending_count() > 0 and Time.get_ticks_msec() < deadline:
		await frames(1)
	check_eq(bs.pending_count(), 0, "background result collected by normal frame pump")
	check_eq(bs.stat_builds, 1, "no late commit after dropping the second snapshot")
