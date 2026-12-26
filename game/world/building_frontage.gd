class_name BuildingFrontage
extends RefCounted
## Render-only fittings. Placement runs on a worker in the component's frame.
## The component owns all its fittings, so removal hides the entire assembly.
## Special meshes are shared by shape through BuildingShapes on the main thread.

const TRIM: int = MaterialLibrary.PAINTED_TRIM * 1024
const METAL: int = MaterialLibrary.Mat.STEEL * 1024
const WOOD: int = MaterialLibrary.FURNITURE_WOOD * 1024
const CAST_STONE: int = MaterialLibrary.Mat.REINFORCED_CONCRETE * 1024
const CONDITIONER: int = 349
const PLANTER: int = 350
const SIGN_BASE: int = 351
const USES: PackedStringArray = ["shop", "cafe", "clinic", "office", "school"]
const SIGNS: PackedStringArray = ["MARKET", "CAFÉ", "CLINIC", "OFFICES", "SCHOOL"]
const COLOURS: Array[Color] = [
	Color(0.035, 0.15, 0.10, 0.5), Color(0.32, 0.055, 0.035, 0.5),
	Color(0.035, 0.20, 0.25, 0.75), Color(0.04, 0.07, 0.12, 0.75), Color(0.20, 0.10, 0.035, 0.75),
]


## Window treatment selector in INSTANCE_CUSTOM.w (glass.gdshader).
static func glazing(role: String) -> float:
	match role:
		"rental":
			return 2.0
		"vacant":
			return 3.0
		"abandoned":
			return 4.0
		"shop", "cafe":
			return 5.0
		"office", "school", "clinic":
			return 6.0
	return 1.0


static func _part(parts: Array, group: int, frame: Transform3D, pos: Vector3, size: Vector3) -> void:
	parts.append([group, frame * Transform3D(Basis.from_scale(size), pos)])


## Only decorate the pedestrian street entrance. A garage or door at the
## rear has the same component kind as the front door.
static func _entry(parts: Array, b: SimBuilding, i: int, frame: Transform3D, wall_t: float, role: String, near: bool, design: BuildingArchitecture) -> void:
	var s: Vector3 = b.size(i)
	if b.pos(i).z <= 0.0 or s.x < s.z or s.x > 1.5 or b.pos(i).y > 2.0:
		return
	var top: float = s.y * 0.5
	var face: float = wall_t * 0.5
	# The ground floor is 150 mm above the pad. A projecting stone tread
	# stops below the threshold and clears the leaf throughout its swing.
	_part(parts, CAST_STONE, frame, Vector3(0, -top - 0.125, face + 0.145), Vector3(s.x + 0.38, 0.19, 0.31))
	var venue: int = USES.find(role)
	if design != null and i == design.entry and design.canopy >= 0:
		var size: Vector3 = design.porch_size
		var centre := Vector3(0, size.y * 0.5 - 0.18 - b.pos(i).y, face + size.z * 0.5 - 0.025)
		_part(parts, design.roof_material * 1024 + design.canopy, frame, centre, size)
	elif venue >= 0 and near:
		# Fabric awnings over shopfronts, shorter metal canopies over public
		# entrances. The underside stays above a two-metre pedestrian.
		var depth: float = 1.12 if venue < 2 else 0.75
		_part(parts, TRIM + SIGN_BASE + venue, frame, Vector3(0, top + 0.16, face + depth * 0.5), Vector3(1.92, 0.39, depth))
	elif role != "abandoned" and (design == null or design.entry_clearance > 0.81) and (hash(b.id) % 3 != 0 or role == "rental" or venue >= 0):
		# Sheltered entrance with a shallow fall and paired cantilever brackets.
		var bracket_x: float = s.x * 0.5 + 0.11
		var tilt := Transform3D(Basis(Vector3.RIGHT, 0.095), Vector3(0, top + 0.195, face + 0.37))
		_part(parts, TRIM, frame * tilt, Vector3.ZERO, Vector3(s.x + 0.57, 0.085, 0.78))
		for side: float in [-1.0, 1.0]:
			var brace := Transform3D(Basis(Vector3.RIGHT, -0.55), Vector3(side * bracket_x, top - 0.02, face + 0.25))
			_part(parts, METAL, frame * brace, Vector3.ZERO, Vector3(0.045, 0.045, 0.62))
	if not near or role == "abandoned" or role == "vacant":
		return
	if design != null and design.canopy >= 0 and design.entry == i:
		_porch_life(parts, b, frame, face, design)
	# Wall-mounted post box or building directory, lid and handle. The
	# mounting plate is beside the jamb, clear of the swinging leaf.
	var x: float = s.x * 0.5 + 0.215
	if role == "" or role == "rental":
		# Leave at least 35 mm between the lid and the 70 mm casing.
		_postbox(parts, frame.translated_local(Vector3(x + 0.025, 0.12, face)), b.id, role == "rental")
		return
	_part(parts, TRIM, frame, Vector3(x, 0.12, face + 0.055), Vector3(0.25, 0.34, 0.11))
	_part(parts, METAL, frame, Vector3(x, 0.265, face + 0.065), Vector3(0.27, 0.055, 0.13))
	_part(parts, METAL, frame, Vector3(x, 0.055, face + 0.115), Vector3(0.065, 0.025, 0.025))


## Reuse the existing steel and trim box batches. Dimensions in
## metres relative to the wall face, with +Z pointing toward the street.
static func _postbox(parts: Array, mount: Transform3D, id: int, rental: bool) -> void:
	if rental:
		# Two stacked, individually labelled slots on a common backplate.
		_part(parts, METAL, mount, Vector3(0, 0, 0.052), Vector3(0.264, 0.35, 0.104))
		for y: float in [-0.086, 0.086]:
			_part(parts, TRIM, mount, Vector3(0, y + 0.038, 0.113), Vector3(0.232, 0.034, 0.018))
			_part(parts, TRIM, mount, Vector3(-0.05, y - 0.028, 0.106), Vector3(0.094, 0.031, 0.006))
		return
	var style: int = hash([id, 163]) % 3
	var tall: bool = style == 0
	var h: float = 0.315 if tall else (0.198 if style == 1 else 0.255)
	var w: float = 0.215 if tall else 0.25
	var body: int = TRIM if tall else METAL
	var accent: int = METAL if tall else TRIM
	_part(parts, body, mount, Vector3(0, 0, 0.05), Vector3(w, h, 0.10))
	var lid := Transform3D(Basis(Vector3.RIGHT, 0.19), Vector3(0, h * 0.5 + 0.006, 0.067))
	_part(parts, METAL, mount * lid, Vector3.ZERO, Vector3(w + 0.018, 0.026, 0.13))
	_part(parts, accent, mount, Vector3(0, h * 0.24, 0.105), Vector3(w - 0.038, 0.031, 0.014))
	if style == 2:
		# The upper edge slips under the flap. Tilt the free edge outward.
		var tilt := Basis(Vector3.RIGHT, -0.32) * Basis(Vector3.BACK, -0.075)
		var letter := Transform3D(tilt, Vector3(0.008, h * 0.24 - 0.055, 0.122))
		_part(parts, TRIM, mount * letter, Vector3.ZERO, Vector3(0.166, 0.106, 0.003))
	else:
		_part(parts, accent, mount, Vector3(0, -h * 0.24, 0.109), Vector3(0.064, 0.018, 0.022))


## On occupied porches, fit a pot against one jamb and occasionally a
## second across from it. Both stand on the paving, behind the piers.
## Wider galleries have space to sit clear of the approach to the door.
static func _porch_life(parts: Array, b: SimBuilding, frame: Transform3D, face: float, design: BuildingArchitecture) -> void:
	var seed: int = hash([b.id, 604])
	var floor_y: float = 0.03 - b.pos(design.entry).y
	var side: float = -1.0 if seed % 2 else 1.0
	if seed % 5 != 0 and design.porch_size.x >= 2.36:
		for k: int in (2 if seed % 3 == 0 else 1):
			var h: float = 0.58 + float((seed >> (4 + k * 3)) % 24) * 0.01
			var x: float = side * (0.91 if k == 0 else -0.91)
			_part(parts, TRIM + BuildingArchitecture.POT, frame, Vector3(x, floor_y + h * 0.5, face + 0.39), Vector3(0.44, h, 0.5))
	if design.canopy == BuildingArchitecture.GALLERY and seed % 7 != 0:
		for k: int in (2 if (seed >> 5) % 3 != 0 else 1):
			var x: float = side * (design.porch_size.x * 0.29 + (k - 0.5) * 0.84)
			var angle: float = side * (0.19 if k == 0 else -0.34)
			var turn := Transform3D(Basis(Vector3.UP, angle), Vector3(x, floor_y + 0.46, face + 0.65 + k * 0.09))
			_part(parts, WOOD + DetailMeshes.CHAIR, frame * turn, Vector3.ZERO, Vector3(0.53, 0.92, 0.52))


static func _window(parts: Array, b: SimBuilding, i: int, frame: Transform3D, wall_t: float, role: String, near: bool) -> void:
	var p: Vector3 = b.pos(i)
	var s: Vector3 = b.size(i)
	var seed: int = hash([b.id, i])
	if role == "abandoned" and (p.y < 3.0 or seed % 3 == 0):
		var cf: Array = BuildingShapes.canonical(frame, s, Vector3(p.x, 0.0, p.z))
		var size: Vector3 = cf[1]
		var n: int = 2 + seed % 3
		for k: int in n:
			var y: float = ((k + 0.5) / n - 0.5) * size.y * 0.87
			var tilt: float = (float(hash([seed, k]) % 101) - 50.0) * 0.002
			var plank := Transform3D(Basis(Vector3.BACK, tilt), Vector3(0, y, wall_t * 0.5 + 0.016 + k * 0.002))
			_part(parts, WOOD, (cf[0] as Transform3D) * plank, Vector3.ZERO, Vector3(size.x + 0.18, minf(0.21, size.y * 0.71 / n), 0.035))
	elif near and role not in ["vacant", "abandoned"] and maxf(s.x, s.z) > 1.55 and seed % 9 < (2 if role in ["rental", "office"] else 1):
		# A compressor fitted into one bay of a divided window. Mount its
		# base on the sill and tuck the inner end under the lower sash.
		var cf: Array = BuildingShapes.canonical(frame, s, Vector3(p.x, 0.0, p.z))
		var size: Vector3 = cf[1]
		var x: float = size.x * (0.25 if seed % 2 else -0.25)
		_part(parts, TRIM + CONDITIONER, cf[0], Vector3(x, -s.y * 0.5 + 0.2, wall_t * 0.5 + 0.115), Vector3(0.62, 0.4, 0.43))
	elif near and p.z > 0.0 and s.x >= 0.9 and p.y < 3.0 and role in ["", "rental", "cafe"]:
		if role == "cafe" or (seed % 5 < 2 and hash(b.id) % 4 != 0):
			var z: float = wall_t * 0.5 + 0.11
			_part(parts, TRIM + PLANTER, frame, Vector3(0, -s.y * 0.5 + 0.195, z), Vector3(minf(s.x - 0.08, 1.2), 0.39, 0.22))


## Rainwater goods per section, with a single return and downpipe near
## each end of a full run. The 450 mm overhang is from settle/house_emit.
static func _eaves(parts: Array, b: SimBuilding, i: int, frame: Transform3D, near: bool) -> void:
	var s: Vector3 = b.size(i)
	var ends: int = 3 if b.kind(i) == SimBuilding.KIND_ROOF_HIP else BuildingSystem.roof_ends(b, i)
	var eave: float = -s.y * 0.5
	for side: float in [-1.0, 1.0]:
		if b.kind(i) == SimBuilding.KIND_ROOF_HIP:
			_part(parts, TRIM, frame, Vector3(side * (s.x * 0.5 + 0.052), eave - 0.047, 0), Vector3(0.115, 0.095, s.z + 0.22))
		var z: float = side * (s.z * 0.5 + 0.052)
		_part(parts, TRIM, frame, Vector3(0, eave - 0.047, z), Vector3(s.x, 0.095, 0.115))
		if not near or (ends & (1 if side < 0 else 2)) == 0:
			continue
		var x: float = side * maxf(s.x * 0.5 - 0.51, 0.0)
		var h: float = b.pos(i).y + eave - 0.28
		if h < 0.5:
			continue
		var elbow := Transform3D(Basis(Vector3.RIGHT, -side * 0.35), Vector3(x, eave - 0.16, z - side * 0.224))
		_part(parts, TRIM, frame * elbow, Vector3.ZERO, Vector3(0.08, 0.08, 0.49))
		_part(parts, TRIM, frame, Vector3(x, eave - 0.22 - h * 0.5, z - side * 0.461), Vector3(0.082, h, 0.082))
		for k: int in range(1, ceili(h / 2.0) + 1):
			_part(parts, TRIM, frame, Vector3(x, eave - 0.22 - (k - 0.5) * h / ceili(h / 2.0), z - side * 0.461), Vector3(0.11, 0.035, 0.10))


static func append(parts: Array, b: SimBuilding, i: int, frame: Transform3D, wall_t: float, role: String, near: bool, design: BuildingArchitecture = null) -> void:
	match b.kind(i):
		SimBuilding.KIND_CHIMNEY:
			# Projecting crown, raised flue and ventilated rain hood on the
			# existing masonry stack. They all reuse existing box batches.
			var s: Vector3 = b.size(i)
			var y: float = s.y * 0.5
			_part(parts, CAST_STONE, frame, Vector3(0, y + 0.05, 0), Vector3(s.x + 0.12, 0.1, s.z + 0.12))
			_part(parts, METAL, frame, Vector3(0, y + 0.2, 0), Vector3(0.29, 0.2, 0.33))
			_part(parts, METAL, frame, Vector3(0, y + 0.41, 0), Vector3(0.41, 0.045, 0.45))
			for dx: float in [-0.12, 0.12]:
				_part(parts, METAL, frame, Vector3(dx, y + 0.35, 0), Vector3(0.032, 0.1, 0.28))
		SimBuilding.KIND_DOOR:
			_entry(parts, b, i, frame, wall_t, role, near, design)
		SimBuilding.KIND_WINDOW_FRAME:
			if design != null and design.shutters.has(i):
				var s: Vector3 = b.size(i)
				var width: float = design.shutters[i]
				for side: float in [-1.0, 1.0]:
					var x: float = side * (s.x * 0.5 + 0.045 + width * 0.5)
					_part(parts, WOOD + BuildingArchitecture.SHUTTER, frame, Vector3(x, 0, wall_t * 0.5 + 0.027), Vector3(width, s.y, 0.055))
			elif design != null and i in design.awnings:
				var s: Vector3 = b.size(i)
				_part(parts, TRIM + BuildingArchitecture.AWNING, frame, Vector3(0, s.y * 0.5 - 0.11, wall_t * 0.5 + 0.358), Vector3(s.x + 0.26, 0.54, 0.72))
			_window(parts, b, i, frame, wall_t, role, near)
		SimBuilding.KIND_ROOF_PITCHED, SimBuilding.KIND_ROOF_HIP:
			_eaves(parts, b, i, frame, near)
			if design != null and design.dormers.has(i):
				var shape: int = BuildingArchitecture.HIP_DORMER if design.hip == i else BuildingArchitecture.DORMER
				parts.append([design.roof_material * 1024 + shape, frame * design.dormers[i]])
			if design != null and design.gables.has(i):
				var s: Vector3 = b.size(i)
				var end := Transform3D(Basis(Vector3.UP, -b.cyaw(i)), Vector3(-s.x * 0.5 - 0.134, 0, 0))
				_part(parts, design.gables[i] * 1024 + design.gable_shape, frame * end, Vector3.ZERO, Vector3(s.z, s.y, 0.25))


## Geometry is built once per use, including actual raised lettering.
## All colours share the trim material and the building shader.
static func build(shape: int, b: BuildingShapes.Builder) -> void:
	if shape == CONDITIONER:
		_conditioner(b)
		return
	if shape == PLANTER:
		_planter(b)
		return
	var use: int = shape - SIGN_BASE
	b.set_metric(Vector3(1.92, 0.39, 1.12))
	var ink := Color(0.87, 0.82, 0.65, 0.75)
	var dark := Color(0.042, 0.045, 0.047, 0.75)
	b.col = dark
	b.bx(-0.93, 0.31, -0.56, 0.93, 0.39, -0.5)
	for side: float in [-1.0, 1.0]:
		b.bx(side * 0.69, 0.16, -0.56, side * 0.74, 0.21, 0.49)
		b.bx(side * 0.69, 0.01, -0.56, side * 0.74, 0.37, -0.52)
	b.col = COLOURS[use]
	b.bx(-0.96, 0.0, 0.48, 0.96, 0.265, 0.54)
	var count: int = 13 if use < 2 else 1
	for k: int in count:
		var x0: float = -0.96 + 1.92 * k / count
		var x1: float = -0.96 + 1.92 * (k + 1) / count
		b.col = COLOURS[use] if k % 2 == 0 else ink
		b.quad(Vector3(x0, 0.39, -0.54), Vector3(x1, 0.39, -0.54), Vector3(x1, 0.265, 0.54), Vector3(x0, 0.265, 0.54), Vector3(0, 1, 0.116).normalized())
		b.quad(Vector3(x0, 0.39, -0.54), Vector3(x1, 0.39, -0.54), Vector3(x1, 0.265, 0.54), Vector3(x0, 0.265, 0.54), Vector3(0, -1, -0.116).normalized())
	b.col = ink
	b.bx(-0.96, 0.012, 0.54, 0.96, 0.021, 0.545)
	var text := TextMesh.new()
	text.font = ThemeDB.fallback_font
	text.font_size = 40
	text.pixel_size = 0.005
	text.text = SIGNS[use]
	text.depth = 0.009
	text.curve_step = 2.0
	var arrays: Array = text.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var centre: Vector3 = text.get_aabb().get_center()
	var offset := Vector3(0, 0.14, 0.544)
	for k: int in range(0, indices.size(), 3):
		var a: int = indices[k]
		var j: int = indices[k + 1]
		var c: int = indices[k + 2]
		if normals[a].z < -0.9:
			continue
		b.tri(vertices[a] - centre + offset, vertices[j] - centre + offset, vertices[c] - centre + offset, normals[a])


## Shallow terracotta window box. Two rows of arching leaves pick up the
## sun at different angles, with small flower heads breaking the outline.
static func _planter(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(1.2, 0.39, 0.22))
	b.col = Color(0.32, 0.11, 0.06, 0.75)
	b.bx(-0.55, 0.0, -0.1, 0.55, 0.135, 0.10)
	b.bx(-0.565, 0.12, -0.11, 0.565, 0.145, 0.11)
	b.col = Color(0.05, 0.032, 0.018, 0.75)
	b.bx(-0.54, 0.145, -0.09, 0.54, 0.148, 0.09)
	for k: int in 30:
		var x: float = -0.48 + 0.96 * k / 29.0
		var yaw: float = k * 2.39996
		var p := Vector3(x, 0.14, cos(yaw) * 0.03)
		var tip := p + Vector3(cos(yaw) * 0.074, 0.14 + 0.065 * sin(3.3 * yaw), sin(yaw) * 0.058)
		var mid: Vector3 = p.lerp(tip, 0.55)
		var wing := Vector3(0.041, 0.0, 0.011 * cos(yaw))
		b.col = Color(0.038, 0.10 + 0.035 * cos(yaw), 0.018, 0.5)
		var normal: Vector3 = (tip - p).cross(wing).normalized()
		b.quad(p, mid + wing, tip, mid - wing, normal)
		b.quad(p, mid + wing, tip, mid - wing, -normal)
		if k % 3 == 0:
			b.col = Color(0.6, 0.05, 0.035, 0.5) if k % 2 else Color(0.85, 0.54, 0.38, 0.5)
			b.cyl(tip, 1, tip.y - 0.017, tip.y + 0.025, 0.015, 0.042, 6)


## Enamelled window unit with inset fan screen, cross bars and side vents.
static func _conditioner(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(0.62, 0.4, 0.43))
	var enamel := Color(0.53, 0.52, 0.43, 0.75)
	var screen := Color(0.029, 0.037, 0.038, 0.75)
	b.col = enamel
	b.bx(-0.30, 0.0, -0.215, 0.30, 0.39, 0.195)
	b.bx(-0.31, 0.38, -0.215, 0.31, 0.40, 0.204)
	b.col = screen
	b.bx(-0.275, 0.031, 0.194, 0.275, 0.357, 0.20)
	for side: float in [-1.0, 1.0]:
		for k: int in 6:
			var z: float = -0.041 + k * 0.032
			b.bx(side * 0.3, 0.088, z, side * 0.302, 0.31, z + 0.015)
	b.col = Color(0.25, 0.25, 0.21, 0.75)
	for k: int in 10:
		var y: float = 0.043 + k * 0.032
		b.bx(-0.28, y, 0.199, 0.28, y + 0.011, 0.21)
	b.col = enamel
	for x: float in [-0.16, 0.0, 0.16]:
		b.bx(x - 0.006, 0.015, 0.199, x + 0.006, 0.364, 0.215)
