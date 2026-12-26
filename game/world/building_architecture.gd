class_name BuildingArchitecture
extends RefCounted
## Fit street-facing additions to the actual component layout. All positions
## are building-local, with the +Z axis facing the street. Planning runs once
## per building on a worker. Each addition shares a mesh and belongs to a
## specific component, so the regular damage / removal path still applies.

const PORTICO: int = 360
const VERANDA: int = 361
const DORMER: int = 362
const ORIEL: int = 363
const GALLERY: int = 364
const HIP_DORMER: int = 365
const GABLE_FACE: int = 366
const VENTED_GABLE: int = 367
const SHUTTER: int = 368
const AWNING: int = 369
const CARRIAGE: int = 370
const POT: int = 371
const BLOOMS: int = 372
const GRASSES: int = 373
const PAINT := Color(0.65, 0.61, 0.50, 0.75)
const FASCIA := Color(0.32, 0.29, 0.24, 0.75)
const SIDING := Color(0.31, 0.35, 0.33, 0.75)
const STONE := Color(0.25, 0.22, 0.18, 0.75)
const SHADOW := Color(0.075, 0.067, 0.048, 0.75)

var roof_material: int = MaterialLibrary.ROOF_TILE
var hip: int = -1
var gables: Dictionary = {}   # front prism -> wall material
var gable_shape: int = GABLE_FACE
var shutters: Dictionary = {}   # frame component -> shutter width in metres
var awnings: Array[int] = []
var border_base: int = -1
var border_shape: int = -1
var border: Transform3D
var entry: int = -1
var entry_clearance: float = INF
var bay: int = -1
var canopy: int = -1
var porch_size: Vector3
var dormers: Dictionary = {}   # roof section -> transform relative to section


static func plan(b: SimBuilding, wall_t: float, role: String, near_detail: bool = true) -> BuildingArchitecture:
	var design := BuildingArchitecture.new()
	var front: Array[int] = []
	var bases: Array[int] = []
	var slopes: Array[int] = []
	for i: int in b.count():
		if b.is_interior(i):
			continue
		match b.kind(i):
			SimBuilding.KIND_FOUNDATION:
				bases.append(i)
			SimBuilding.KIND_WINDOW_FRAME, SimBuilding.KIND_DOOR:
				if b.size(i).x < b.size(i).z or b.pos(i).z <= 0.0:
					continue
				front.append(i)
				if b.kind(i) == SimBuilding.KIND_DOOR and b.size(i).x < 1.5 and b.pos(i).y < 2.0:
					design.entry = i
			SimBuilding.KIND_ROOF_PITCHED, SimBuilding.KIND_ROOF_HIP:
				# Gable-end walls are also prisms, but use wall materials.
				var mat: int = MaterialLibrary.component_material_id(b.kind(i), b.material(i))
				if mat not in [MaterialLibrary.ROOF_TILE, MaterialLibrary.Mat.ROOF_SHINGLE, MaterialLibrary.Mat.METAL_SHEET]:
					continue
				design.roof_material = mat
				if b.kind(i) == SimBuilding.KIND_ROOF_HIP:
					if design.hip < 0 or b.pos(i).y > b.pos(design.hip).y:
						design.hip = i
				elif absf(b.cyaw(i)) < 0.01:
					slopes.append(i)
				elif b.pos(i).z > 0 and (BuildingSystem.roof_ends(b, i) & 1) != 0:
					design._front_gable(b, i)
	if design.entry >= 0 and role not in BuildingFrontage.USES:
		design._porch(b, wall_t, bases, front)
	if role in ["", "rental", "vacant", "office", "cafe", "shop"]:
		design._select_bay(b, wall_t, front, bases)
	if role in ["", "rental", "vacant"]:
		design._fit_windows(b, wall_t, bases, front)
	if near_detail and role in ["", "rental"] and design.entry >= 0:
		design._border(b, wall_t, bases, front)
	if not design.gables.is_empty() and hash([b.id, 633]) % 2 == 0:
		design.gable_shape = VENTED_GABLE
	if hash([b.id, 713]) % 10 < 6:
		design._loft(b, wall_t, front, slopes)
	if design.hip >= 0 and (b.floors > 1 or hash(b.id) % 3 == 0):
		design._hip_dormer(b)
	return design


## The solid roof prism extends 300 mm beyond each free gable. Its
## vertical cap would otherwise carry shingles. Match the actual wall
## immediately under it and finish the end with the same cladding.
func _front_gable(b: SimBuilding, i: int) -> void:
	var plane: float = b.pos(i).z + b.size(i).x * 0.5 - 0.30
	for j: int in range(i + 1, mini(i + 3, b.count())):
		if b.kind(j) != SimBuilding.KIND_ROOF_PITCHED or b.size(j).x > 0.5:
			continue
		if absf(b.pos(j).z + b.size(j).x * 0.5 - plane) < 0.01:
			gables[i] = b.material(j)
			return


func _hip_dormer(b: SimBuilding) -> void:
	var s: Vector3 = b.size(hip)
	if s.y < 2.6 or s.z < 6.5:
		return
	# Align the dormer to the street, including roofs rotated a quarter
	# turn. On a hip, use the actual quantized ridge of the rendered hull.
	var run: float = s.z * 0.5
	var half: float = s.x * 0.5
	var shape: int = BuildingShapes.shape_for(SimBuilding.KIND_ROOF_HIP, s)
	var ridge: float = half * float(shape - BuildingShapes.SHAPE_HIP_BASE) / BuildingShapes.HIP_STEPS
	if b.cyaw(hip) > 1.5:
		run = half
	var rise_run: float = run - (ridge if b.cyaw(hip) > 1.5 else 0.0)
	var h: float = minf(s.y * 0.41, 1.46)
	var start: float = 0.17 * s.y
	var pitch: float = s.y / rise_run
	var depth: float = h / (pitch * 0.9)
	var centre := Vector3(0, -s.y * 0.5 + start + h * 0.5, run - start / pitch - depth * 0.4)
	var size := Vector3(clampf(s.z * 0.32, 2.4, 3.3), h, depth)
	var rot := Transform3D(Basis(Vector3.UP, -b.cyaw(hip)), Vector3.ZERO)
	dormers[hip] = rot * Transform3D(Basis.from_scale(size), centre)


## Half-width of uninterrupted frontage at this opening. Foundation
## rectangles come first in settle/house_emit. A returning wing may occupy
## part of the ground outside a wall containing the entrance.
static func _clearance(b: SimBuilding, centre: Vector3, face: float, bases: Array[int], depth: float) -> float:
	var extent: float = 0.0
	var limit: float = INF
	for i: int in bases:
		var p: Vector3 = b.pos(i)
		var s: Vector3 = b.size(i)
		var along: float = s.x * 0.5 - absf(p.x - centre.x)
		var delta: float = p.z + s.z * 0.5 - centre.z - face
		if absf(delta) < 0.01:
			extent = maxf(extent, along)
		elif delta > 0.01 and delta - s.z < depth:
			limit = minf(limit, -along)
	return minf(extent, limit)


## The frames and the foundation below tell us how much uninterrupted wall
## exists to each side. Reserve half of any shared pier for the next window.
## An awning cannot share a porch roof, while flat shutters fit beneath it.
func _fit_windows(b: SimBuilding, wall_t: float, bases: Array[int], front: Array[int]) -> void:
	var choice: int = hash([b.id, 419]) % 5
	if choice < 2:
		return
	var shade: bool = choice == 4
	for i: int in front:
		if i == bay or b.kind(i) != SimBuilding.KIND_WINDOW_FRAME:
			continue
		var p: Vector3 = b.pos(i)
		var s: Vector3 = b.size(i)
		if s.y < 1.0 or s.x < 0.95 or (shade and p.y > 2.5):
			continue
		var margin: float = _clearance(b, p, wall_t * 0.5, bases, 0.72 if shade else 0.1) - s.x * 0.5 - 0.17
		for j: int in front:
			if i == j or absf(b.pos(j).z - p.z) > 0.1 or absf(b.pos(j).y - p.y) > 1.6:
				continue
			var edge: float = absf(b.pos(j).x - p.x) - s.x * 0.5
			var gap: float = edge - b.size(j).x * 0.5
			if b.kind(j) == SimBuilding.KIND_DOOR:
				margin = minf(margin, gap - (0.46 if j == entry else 0.14))
				if shade and j == entry:
					margin = minf(margin, edge - maxf(0.85, porch_size.x * 0.5))
			else:
				margin = minf(margin, 0.5 * gap)
		if shade and margin >= 0.19:
			awnings.append(i)
		elif not shade and margin >= 0.36:
			shutters[i] = minf(margin - 0.07, minf(0.45, s.x * 0.31))


## Plant only on the side of the approach opposite the driveway. The
## ground is level for the first 2 m (settle/grade). The drive is centred
## on the garage, or 1.6 m from the right corner of the main foundation
## when there is no garage (settle/house_open). Keep a clear strip to
## the side of the door even where no porch has been built.
func _border(b: SimBuilding, wall_t: float, bases: Array[int], front: Array[int]) -> void:
	if bases.is_empty() or canopy == GALLERY:
		return
	var door: Vector3 = b.pos(entry)
	var face: float = door.z + wall_t * 0.5
	var seed: int = hash([b.id, 1221])
	var drive_x: float = b.pos(bases[0]).x + b.size(bases[0]).x * 0.5 - 1.6
	var drive_radius: float = 1.6
	for i: int in front:
		if b.kind(i) == SimBuilding.KIND_DOOR and b.size(i).x > 2.0:
			drive_x = b.pos(i).x
			drive_radius = 2.8 if b.size(i).x > 4.0 else 1.6
			break
	var side: float = -1.0 if drive_x > door.x else 1.0
	var clearance: float = maxf(1.25, porch_size.x * 0.5 + 0.13)
	for i: int in bases:
		var p: Vector3 = b.pos(i)
		var s: Vector3 = b.size(i)
		if absf(p.z + s.z * 0.5 - face) > 0.015 or absf(p.x - door.x) > s.x * 0.5:
			continue
		var end: float = (p.x - door.x) * side + s.x * 0.5 - 0.24
		var start: float = maxf(clearance, drive_radius + 0.25 - absf(drive_x - door.x))
		# A returning wing can stand in front of part of this wall.
		for j: int in bases:
			if b.pos(j).z + b.size(j).z * 0.5 < face + 0.01:
				continue
			var delta: float = (b.pos(j).x - door.x) * side
			var half: float = b.size(j).x * 0.5
			if delta + half > start:
				end = minf(end, delta - half - 0.18)
		if end - start < 1.04:
			return
		var width: float = minf(end - start, 2.38 + float(seed % 180) * 0.01)
		var x: float = door.x + side * (start + width * 0.5 + float((seed >> 8) % 100) * 0.01 * (end - start - width))
		var depth: float = 0.55 + float((seed >> 9) % 41) * 0.01
		var height: float = 0.54 + float((seed >> 12) % 28) * 0.01
		if bay >= 0 and absf(b.pos(bay).x - x) < (b.size(bay).x + width) * 0.5 + 0.1:
			height = 0.44
		var angle: float = PI if seed % 2 == 0 else 0.0
		var centre := Vector3(x, height * 0.5 - 0.045, face + 0.085 + depth * 0.5)
		border_base = i
		border_shape = BLOOMS if seed % 5 < 3 else GRASSES
		border = Transform3D(Basis(Vector3.UP, angle) * Basis.from_scale(Vector3(width, height, depth)), centre - p)
		return


## Porch footings stay inside the two-metre level apron (settle/grade).
## There is no platform across the path. Clear the front leaf and posts
## of any garage, projecting wing and adjacent windows.
func _porch(b: SimBuilding, wall_t: float, bases: Array[int], front: Array[int]) -> void:
	var door: Vector3 = b.pos(entry)
	entry_clearance = _clearance(b, door, wall_t * 0.5, bases, 1.85)
	var free: float = entry_clearance - 0.16
	var opening: float = free
	for i: int in front:
		if i == entry or b.pos(i).y > 2.6 or b.pos(i).z < door.z - 0.1:
			continue
		var gap: float = absf(b.pos(i).x - door.x) - b.size(i).x * 0.5
		if b.kind(i) == SimBuilding.KIND_DOOR:
			free = minf(free, gap - 0.32)
		opening = minf(opening, gap)
	if free < 1.12 or opening < 1.02:
		return
	# Full galleries occur on the compact hipped and gable-front houses.
	# Position the piers on the narrow solid ends of the facade.
	if free >= 3.6 and (hip >= 0 or not gables.is_empty()) and hash([b.id, 219]) % 3 != 0:
		var half: float = minf(free, 4.98)
		var clear: bool = true
		for i: int in front:
			if i == entry or b.pos(i).y > 2.6 or absf(b.pos(i).z - door.z) > 0.1:
				continue
			var offset: float = absf(b.pos(i).x - door.x)
			if absf(offset - half * 0.92) < b.size(i).x * 0.5 + 0.14 or absf(offset - half * 0.34) < b.size(i).x * 0.5 + 0.13:
				clear = false
				break
		if clear:
			canopy = GALLERY
			porch_size = Vector3(half * 2.0, 3.0, 1.85)
			return
	var seed: int = hash([b.id, 391])
	if seed % 10 in [0, 8, 9]:
		return
	var depth: float = 1.32 + float(seed % 43) * 0.01
	if free >= 1.7 and seed % 10 <= 4:
		# The wider hip roof shelters a stretch of the facade. Keep its
		# outer piers over solid wall, clear of the sightline through glass.
		var half: float = minf(free, 2.48)
		while half >= 1.7:
			var clear: bool = true
			for i: int in front:
				if b.kind(i) != SimBuilding.KIND_WINDOW_FRAME or b.pos(i).y > 2.6 or absf(b.pos(i).z - door.z) > 0.1:
					continue
				if absf(absf(b.pos(i).x - door.x) - half * 0.85) < b.size(i).x * 0.5 + 0.12:
					clear = false
					break
			if clear:
				canopy = VERANDA
				porch_size = Vector3(half * 2.0, 3.0, depth)
				return
			half -= 0.12
	canopy = PORTICO
	porch_size = Vector3(minf(minf(free, opening + 0.04) * 2.0, 2.42 + (seed % 75) * 0.01), 3.39, depth)


## Select one broad front room, allowing trim to project past the jamb
## and staying beyond the porch, planters beside the door and garage drive.
func _select_bay(b: SimBuilding, wall_t: float, front: Array[int], bases: Array[int]) -> void:
	if hash([b.id, 187]) % 5 >= (4 if canopy < 0 else 3):
		return
	var widest: float = 1.52
	for i: int in front:
		if b.kind(i) != SimBuilding.KIND_WINDOW_FRAME or i + 1 >= b.count() or b.kind(i + 1) != SimBuilding.KIND_WINDOW_GLASS:
			continue
		var p: Vector3 = b.pos(i)
		var sz: Vector3 = b.size(i)
		if p.y > 2.0 or sz.x < widest or sz.y < 1.22 or sz.x > 2.55 or not p.is_equal_approx(b.pos(i + 1)):
			continue
		if _clearance(b, p, wall_t * 0.5, bases, 0.65) < sz.x * 0.5 + 0.27:
			continue
		var clear: bool = true
		for j: int in front:
			if j == i or b.pos(j).y > 2.6 or absf(b.pos(j).z - p.z) > 0.1:
				continue
			var gap: float = absf(p.x - b.pos(j).x) - sz.x * 0.5
			var buffer: float = 0.58 if b.kind(j) == SimBuilding.KIND_DOOR else 0.21
			if gap < b.size(j).x * 0.5 + buffer or (j == entry and gap < porch_size.x * 0.5 + 0.2):
				clear = false
				break
		if clear:
			bay = i
			widest = sz.x
	if bay >= 0 and b.states[bay] >= BuildingSystem.STATE_DETACHED:
		bay = -1


## The original opening remains the collision plane. A deep reveal bridges
## the inner plaster to the three canted lights. All three panes keep the
## real glass component's identity, occupancy, damage and shatter behaviour.
static func bay_parts(frame: Transform3D, size: Vector3, wall_t: float, mat: int) -> Array:
	var parts: Array = []
	var scale := Vector3(size.x / 2.0, size.y / 1.45, 1.0)
	var centre := Vector3(0, 0.025 * scale.y, wall_t * 0.5 + 0.27)
	var extents := Vector3(2.16, 2.12, 0.62)
	parts.append([mat * 1024 + ORIEL, frame * Transform3D(Basis.from_scale(extents * scale), centre)])
	for side: float in [-1.0, 1.0]:
		var jamb := Transform3D(Basis.from_scale(Vector3(0.065, size.y, wall_t)), Vector3(side * (size.x * 0.5 - 0.0325), 0, 0))
		var rail := Transform3D(Basis.from_scale(Vector3(size.x - 0.13, 0.065, wall_t)), Vector3(0, side * (size.y * 0.5 - 0.0325), 0))
		parts.append([BuildingFrontage.TRIM, frame * jamb])
		parts.append([BuildingFrontage.TRIM, frame * rail])
	return parts


static func bay_panes(frame: Transform3D, size: Vector3, wall_t: float) -> Array[Transform3D]:
	var scale: float = size.x / 2.0
	var face: float = wall_t * 0.5
	var front := Transform3D(Basis.from_scale(Vector3(1.2 * scale, size.y - 0.08, 0.008)), Vector3(0, 0, face + 0.47))
	var panes: Array[Transform3D] = [frame * front]
	var dx: float = 0.38 * scale
	var length: float = Vector2(dx, 0.47).length()
	for side: float in [-1.0, 1.0]:
		var rot := Basis(Vector3.UP, atan2(0.47, dx) * side)
		var centre := Vector3(side * 0.79 * scale, 0, face + 0.235)
		panes.append(frame * Transform3D(rot * Basis.from_scale(Vector3(length, size.y - 0.08, 0.008)), centre))
	return panes


## On steep roofs, centre a dormer over a top-storey opening. Its cheeks
## follow the actual pitch. Leave a metre of bare slope between neighbours
## and keep each dormer entirely on its own breakable roof section.
func _loft(b: SimBuilding, wall_t: float, front: Array[int], slopes: Array[int]) -> void:
	var last_x: float = -INF
	for i: int in slopes:
		var s: Vector3 = b.size(i)
		var p: Vector3 = b.pos(i)
		if s.y < 2.35 or s.x < 1.8 or s.z < 5.0:
			continue
		var eave_y: float = p.y - s.y * 0.5
		if eave_y < 2.9 + (b.floors - 1) * 2.85:
			continue
		var wall_z: float = p.z + s.z * 0.5 - 0.45 - wall_t * 0.5
		var centre: float = INF
		for frame: int in front:
			var w: Vector3 = b.pos(frame)
			if b.kind(frame) != SimBuilding.KIND_WINDOW_FRAME or absf(w.z - wall_z) > 0.02:
				continue
			if absf(w.x - p.x) > s.x * 0.5 or eave_y - w.y > 2.0 or w.y >= eave_y:
				continue
			if absf(w.x - p.x) < absf(centre - p.x):
				centre = w.x
		if not is_finite(centre):
			continue
		var width: float = minf(s.x - 0.1, 1.55 + 0.1 * (hash(b.id) % 6))
		var x: float = clampf(centre - p.x, (width - s.x) * 0.5 + 0.04, (s.x - width) * 0.5 - 0.04)
		if absf(centre - p.x - x) > 0.67 or absf(p.x + x - last_x) < width + 1.0:
			continue
		var h: float = minf(s.y * 0.55, 1.65)
		var pitch: float = s.y * 2.0 / s.z
		# Mesh front is 10% of the depth behind the projecting verge.
		var d: float = h / (pitch * 0.9)
		var y: float = s.y * 0.24
		var origin := Vector3(x, -s.y * 0.5 + y + h * 0.5, s.z * 0.5 - y / pitch - 0.4 * d)
		dormers[i] = Transform3D(Basis.from_scale(Vector3(width, h, d)), origin)
		last_x = p.x + x


## One normalized mesh per form. Surface colours distinguish painted wood,
## stone and glazing, with the building's own roof material on the slopes.
static func build(shape: int, b: BuildingShapes.Builder) -> void:
	if shape == GALLERY:
		_gallery(b)
		return
	if shape == HIP_DORMER:
		_hip_light(b)
		return
	if shape == BLOOMS or shape == GRASSES:
		_border_mesh(b, shape == BLOOMS)
		return
	if shape == POT:
		_pot(b)
		return
	if shape == CARRIAGE:
		_carriage(b)
		return
	if shape == AWNING:
		_awning(b)
		return
	if shape == SHUTTER:
		_shutter(b)
		return
	if shape == GABLE_FACE or shape == VENTED_GABLE:
		_gable_face(b, shape == VENTED_GABLE)
		return
	if shape == ORIEL:
		_oriel(b)
		return
	if shape == DORMER:
		_dormer(b)
		return
	var hip: bool = shape == VERANDA
	var half: float = 2.0 if hip else 1.3
	b.set_metric(Vector3(half * 2.0, 3.0 if hip else 3.39, 1.6))
	_paving(b, half, 0.8, 3 if hip else 2)
	# Floor is at y=0.18 in these coordinates. Leave the centre fully open.
	var post: float = half * 0.85
	for side: float in [-1.0, 1.0]:
		var x: float = side * post
		b.col = STONE
		b.bx(x - 0.16, 0, 0.38, x + 0.16, 0.71, 0.70)
		b.col = FASCIA
		b.bx(x - 0.18, 0.65, 0.36, x + 0.18, 0.74, 0.72)
		b.col = PAINT
		b.bx(x - 0.085, 0.74, 0.455, x + 0.085, 2.47, 0.625)
		b.bx(x - 0.12, 0.74, 0.42, x + 0.12, 0.83, 0.66)
		b.bx(x - 0.13, 2.32, 0.41, x + 0.13, 2.48, 0.67)
		b.bx(x - 0.08, 2.45, -0.8, x + 0.08, 2.56, 0.63)
		_brace(b, Vector3(x, 2.06, 0.54), Vector3(x - side * 0.37, 2.47, 0.54), 0.075)
		_brace(b, Vector3(x, 2.03, 0.54), Vector3(x, 2.47, 0.10), 0.075)
	b.bx(-post - 0.11, 2.43, 0.45, post + 0.11, 2.56, 0.64)
	b.col = SHADOW
	b.bx(-half + 0.04, 2.55, -0.8, half - 0.04, 2.59, 0.76)
	if hip:
		_hip(b, half, 0.8, 2.58, 3.0)
	else:
		_gable(b, half, 0.8, 2.58, 3.39, -0.8)
		# Recessed siding behind the open timber truss.
		b.col = SIDING
		b.tri(Vector3(-1.22, 2.56, 0.46), Vector3(0, 3.31, 0.46), Vector3(1.22, 2.56, 0.46), Vector3.BACK)
		b.col = PAINT
		b.bx(-0.049, 2.54, 0.55, 0.049, 3.29, 0.64)
		for side: float in [-1.0, 1.0]:
			_brace(b, Vector3(0, 2.56, 0.6), Vector3(0.67 * side, 2.91, 0.6), 0.06)


## Slanted, square-section framing timber.
static func _brace(b: BuildingShapes.Builder, a: Vector3, end: Vector3, width: float) -> void:
	var axis: Vector3 = (end - a).normalized()
	var side: Vector3 = axis.cross(Vector3.BACK if absf(axis.z) < 0.1 else Vector3.RIGHT).normalized()
	var up: Vector3 = side.cross(axis)
	for sign_value: float in [-1.0, 1.0]:
		for v: Vector3 in [side, up]:
			var offset: Vector3 = v * (sign_value * width * 0.5)
			var tangent: Vector3 = axis.cross(v) * (width * 0.5)
			b.quad(a + offset - tangent, a + offset + tangent, end + offset + tangent, end + offset - tangent, v * sign_value)


static func _hip(b: BuildingShapes.Builder, half: float, depth: float, low: float, high: float) -> void:
	var back_l := Vector3(-half * 0.55, high, -depth)
	var back_r := Vector3(half * 0.55, high, -depth)
	var front_l := Vector3(-half, low, depth)
	var front_r := Vector3(half, low, depth)
	b.col = Color.WHITE
	b.quad(front_l, front_r, back_r, back_l, Vector3(0, 2.0 * depth, high - low).normalized())
	for side: float in [-1.0, 1.0]:
		b.tri(Vector3(side * half, low, -depth), Vector3(side * half, low, depth), Vector3(side * half * 0.55, high, -depth), Vector3(side * (high - low), half * 0.45, 0).normalized())
	b.col = FASCIA
	b.bx(-half, low - 0.09, depth - 0.045, half, low, depth)
	for side: float in [-1.0, 1.0]:
		b.bx(side * half, low - 0.09, -depth, side * (half - 0.045), low, depth)


static func _gable(b: BuildingShapes.Builder, half: float, front: float, low: float, high: float, back: float) -> void:
	for side: float in [-1.0, 1.0]:
		var a := Vector3(side * half, low, front)
		var peak := Vector3(0, high, front)
		var normal := Vector3(side * (high - low), half, 0)
		b.col = Color.WHITE
		b.quad(a, peak, Vector3(0, high, back), Vector3(side * half, low, back), normal.normalized())
		b.col = FASCIA
		b.bx(side * half, low - 0.085, back, side * (half - 0.04), low, front)
		for z: float in [front - 0.025, back + 0.025]:
			b.quad(a + Vector3(0, 0, z - front), peak + Vector3(0, 0, z - front), peak + Vector3(0, -0.105, z - front), a + Vector3(0, -0.105, z - front), Vector3(0, 0, signf(z)))
		b.col = PAINT
		b.quad(a, peak, peak - Vector3.UP * 0.07, a - Vector3.UP * 0.07, Vector3.BACK)
		b.col = SHADOW
		b.quad(a - Vector3.UP * 0.075, peak - Vector3.UP * 0.075, Vector3(0, high - 0.075, back), Vector3(side * half, low - 0.075, back), -normal.normalized())


static func _dormer(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(1.8, 1.6, 2.0))
	_gable(b, 0.9, 1.0, 1.14, 1.6, -1.0)
	b.col = SIDING
	b.bx(-0.74, 0, 0.72, 0.74, 1.11, 0.80)
	b.tri(Vector3(-0.79, 1.1, 0.8), Vector3(0, 1.5, 0.8), Vector3(0.79, 1.1, 0.8), Vector3.BACK)
	for side: float in [-1.0, 1.0]:
		var x: float = side * 0.74
		b.col = SIDING
		b.tri(Vector3(x, 0, 0.8), Vector3(x, 1.13, 0.8), Vector3(x, 1.13, -0.47), Vector3.RIGHT * side)
		# Side flashing follows the intersection of cheek and roof.
		_brace(b, Vector3(x, 0.04, 0.8), Vector3(x, 1.13, -0.44), 0.055)
		b.col = PAINT
		b.bx(x - 0.033, 0, 0.77, x + 0.033, 1.14, 0.85)
	# Divided attic lights set back beneath the verge.
	b.col = Color(0.027, 0.044, 0.056, 0.0)
	b.bx(-0.53, 0.14, 0.8, 0.53, 1.03, 0.815)
	b.col = PAINT
	for x: float in [-0.52, 0.0, 0.52]:
		b.bx(x - 0.032, 0.12, 0.813, x + 0.032, 1.07, 0.872)
	for y: float in [0.14, 0.7, 1.04]:
		b.bx(-0.55, y - 0.03, 0.813, 0.55, y + 0.03, 0.87)
	b.bx(-0.63, 0.068, 0.8, 0.63, 0.125, 0.93)


## Projecting three-light oriel. Nominal 2.00 x 1.45 m opening with
## the glass elbows at (+/- 0.60, 0.20) in the horizontal plane.
static func _oriel(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(2.16, 2.12, 0.62))
	var a := Vector3(-1.08, 0, -0.31)
	var c := Vector3(-0.64, 0, 0.31)
	var d := Vector3(0.64, 0, 0.31)
	var e := Vector3(1.08, 0, -0.31)
	var outline: Array[Vector3] = [a, c, d, e]
	for y: float in [0.19, 1.76]:
		var lo: Vector3 = Vector3.UP * y
		var hi: Vector3 = Vector3.UP * (y + 0.1)
		b.col = FASCIA
		b.quad(a + lo, c + lo, d + lo, e + lo, Vector3.DOWN)
		b.col = PAINT
		b.quad(a + hi, c + hi, d + hi, e + hi, Vector3.UP)
		for j: int in 3:
			var u: Vector3 = outline[j]
			var v: Vector3 = outline[j + 1]
			b.quad(u + lo, v + lo, v + hi, u + hi, (v - u).cross(Vector3.UP).normalized())
	var low: Vector3 = Vector3.UP * 1.86
	var left := Vector3(-0.61, 2.12, -0.31)
	var right := Vector3(0.61, 2.12, -0.31)
	b.col = Color.WHITE
	b.quad(c + low, d + low, right, left, Vector3(0, 0.62, 0.26).normalized())
	b.tri(a + low, c + low, left, Vector3(-0.26, 0.47, 0.18).normalized())
	b.tri(e + low, d + low, right, Vector3(0.26, 0.47, 0.18).normalized())
	b.col = PAINT
	for side: float in [-1.0, 1.0]:
		b.bx(side * 0.56, 0.29, 0.155, side * 0.64, 1.76, 0.245)
		b.bx(side * 0.94, 0.29, -0.31, side * 1.02, 1.76, -0.23)
		_brace(b, Vector3(0.52 * side, 0.04, -0.27), Vector3(0.52 * side, 0.22, 0.18), 0.08)
		for y: float in [0.329, 1.33, 1.73]:
			_brace(b, Vector3(0.6 * side, y, 0.2), Vector3(0.98 * side, y, -0.27), 0.06)
	for y: float in [0.329, 1.33, 1.73]:
		b.bx(-0.6, y - 0.03, 0.17, 0.6, y + 0.03, 0.23)
	b.bx(-0.026, 1.33, 0.17, 0.026, 1.76, 0.23)


## Low flags set into the level apron. The walking surface is only 30 mm
## above grade, under the physical entrance threshold.
static func _paving(b: BuildingShapes.Builder, half: float, depth: float, count: int) -> void:
	var span: float = (half * 2.0 - 0.18) / count
	for i: int in count:
		var x: float = -half + 0.09 + i * span
		b.col = Color(0.30, 0.28, 0.25, 0.75) if i % 2 == 0 else Color(0.28, 0.26, 0.23, 0.75)
		b.bx(x, 0.07, -depth, x + span - 0.01, 0.21, depth - 0.025)


## Foursquare porch. Paired columns on stone plinths, hipped return and
## short balustrades. Leave the middle third open for the entrance route.
static func _gallery(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(8.0, 3.0, 1.8))
	_paving(b, 4.0, 0.9, 6)
	_hip(b, 4.0, 0.9, 2.59, 3.0)
	b.col = SHADOW
	b.bx(-3.98, 2.55, -0.9, 3.98, 2.59, 0.88)
	b.col = PAINT
	b.bx(-3.94, 2.41, 0.45, 3.94, 2.56, 0.7)
	for side: float in [-1.0, 1.0]:
		for dist: float in [1.36, 3.68]:
			var x: float = side * dist
			b.col = STONE
			b.bx(x - 0.215, 0, 0.34, x + 0.215, 1.05, 0.77)
			b.col = FASCIA
			b.bx(x - 0.25, 1.03, 0.31, x + 0.25, 1.105, 0.8)
			b.col = PAINT
			for dx: float in [-0.107, 0.107]:
				b.cyl(Vector3(x + dx, 0, 0.56), 1, 1.1, 2.42, 0.087, 0.071, 8, false)
				b.bx(x + dx - 0.093, 2.33, 0.46, x + dx + 0.093, 2.43, 0.66)
		for y: float in [0.38, 0.98]:
			b.bx(side * 1.55, y - 0.035, 0.52, side * 3.48, y + 0.035, 0.6)
		for k: int in 13:
			var x: float = side * (1.66 + k * 0.143)
			_brace(b, Vector3(x, 0.4, 0.56), Vector3(x, 0.96, 0.56), 0.038)


static func _hip_light(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(3.0, 1.5, 2.0))
	_hip(b, 1.5, 1.0, 1.06, 1.5)
	b.col = FASCIA
	b.bx(-1.46, 1.01, -1, 1.46, 1.05, 0.99)
	b.col = SIDING
	b.bx(-1.21, 0, 0.75, 1.21, 1.02, 0.8)
	for side: float in [-1.0, 1.0]:
		var x: float = 1.21 * side
		b.tri(Vector3(x, 0, 0.8), Vector3(x, 1.02, 0.8), Vector3(x, 1.02, -0.42), Vector3.RIGHT * side)
	b.col = Color(0.035, 0.049, 0.064, 0.0)
	b.bx(-0.93, 0.12, 0.80, 0.93, 0.89, 0.82)
	b.col = PAINT
	for x: float in [-0.93, 0.0, 0.93]:
		b.bx(x - 0.049, 0.09, 0.81, x + 0.049, 0.94, 0.88)
	for y: float in [0.12, 0.91]:
		b.bx(-0.99, y - 0.04, 0.81, 0.99, y + 0.04, 0.92)


## Clad face, projecting verge, attic lights and eave brackets. A nominal
## pair occupies just over a quarter of the gable width.
static func _gable_face(b: BuildingShapes.Builder, vent: bool) -> void:
	b.set_metric(Vector3(8, 3.2, 0.25))
	var peak := Vector3(0, 3.2, -0.125)
	b.col = Color.WHITE
	b.tri(Vector3(-4, 0, -0.125), Vector3(4, 0, -0.125), peak, Vector3.BACK)
	b.col = PAINT
	b.bx(-3.95, 0.0, -0.12, 3.95, 0.14, -0.05)
	for side: float in [-1.0, 1.0]:
		var x: float = 4 * side
		var low := Vector3(x, 0, 0.08)
		var high := Vector3(0, 3.2, 0.08)
		b.quad(low, high, peak, Vector3(x, 0, -0.125), Vector3(side, 1.25, 0).normalized())
		b.quad(low, high, high - Vector3.UP * 0.15, Vector3(x * 0.953, 0, 0.08), Vector3.BACK)
		_brace(b, Vector3(x * 0.7, 0.49, -0.08), Vector3(x * 0.7, 0.91, 0.082), 0.09)
	b.col = Color(0.035, 0.045, 0.056, 0.0)
	if vent:
		# Louvered attic vent with a heavy sill instead of the paired lights.
		b.bx(-0.42, 1.16, -0.12, 0.42, 2.12, -0.105)
		b.col = PAINT
		for x: float in [-0.45, 0.45]:
			b.bx(x - 0.05, 1.11, -0.12, x + 0.05, 2.22, -0.045)
		b.bx(-0.57, 1.06, -0.12, 0.57, 1.16, 0.025)
		b.bx(-0.4, 2.12, -0.12, 0.4, 2.22, -0.045)
		b.col = FASCIA
		for k: int in 8:
			var y: float = 1.16 + k * 0.12
			b.quad(Vector3(-0.4, y, -0.04), Vector3(0.4, y, -0.04), Vector3(0.4, y + 0.09, -0.1), Vector3(-0.4, y + 0.09, -0.1), Vector3(0, 2, 3).normalized())
		return
	b.bx(-0.97, 0.78, -0.12, 0.97, 1.96, -0.1)
	b.col = PAINT
	for x: float in [-0.98, 0, 0.98]:
		b.bx(x - 0.056, 0.73, -0.105, x + 0.056, 2.01, -0.045)
	for y: float in [0.76, 1.35, 1.98]:
		b.bx(-1.05, y - 0.041, -0.1, 1.05, y + 0.041, -0.02)


## These are fixed decorative shutters, narrower than working shutters.
## Recess the louvres behind the rails and stiles. Only the outward blade
## faces are visible against the back, so each slat takes two triangles.
static func _shutter(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(0.4, 1.3, 0.055))
	b.col = Color(0.51, 0.51, 0.51, 1)
	b.bx(-0.2, 0, -0.0275, 0.2, 1.3, -0.01)
	b.col = Color.WHITE
	for x: float in [-0.2, 0.155]:
		b.bx(x, 0, -0.01, x + 0.045, 1.3, 0.0275)
	for y: float in [0, 0.62, 1.24]:
		b.bx(-0.155, y, -0.01, 0.155, y + 0.06, 0.0275)
	for y: float in [0.06, 0.68]:
		for k: int in 10:
			var h: float = y + 0.056 * k
			b.quad(Vector3(-0.155, h, 0.021), Vector3(0.155, h, 0.021), Vector3(0.155, h + 0.047, -0.009), Vector3(-0.155, h + 0.047, -0.009), Vector3(0, 0.03, 0.047).normalized())


## Shed awning with a dropped valance, stretched only along its width.
static func _awning(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(2, 0.54, 0.72))
	var normal := Vector3(0, 0.72, 0.4).normalized()
	for side: float in [-1.0, 1.0]:
		var x: float = side * 0.95
		b.col = Color(0.12, 0.115, 0.1, 0.25)
		_brace(b, Vector3(x, 0.48, -0.34), Vector3(x, 0.1, 0.33), 0.027)
		b.bx(x - 0.015, 0.085, -0.36, x + 0.015, 0.115, 0.33)
	for k: int in 11:
		var left: float = -1.0 + k * 2.0 / 11
		var right: float = left + 2.0 / 11
		b.col = Color(0.038, 0.115, 0.092, 0.5) if k % 2 == 0 else Color(0.68, 0.60, 0.43, 0.5)
		var a := Vector3(left, 0.14, 0.36)
		var c := Vector3(right, 0.14, 0.36)
		for side: float in [-1.0, 1.0]:
			b.quad(a, c, Vector3(right, 0.54, -0.36), Vector3(left, 0.54, -0.36), normal * side)
			b.quad(a, c, Vector3(right, 0, 0.36), Vector3(left, 0, 0.36), Vector3.BACK * side)


## Stamped carriage pattern on a single metal garage leaf. Paint, dark
## transom inserts and strap hardware all move with that leaf.
static func _carriage(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(3, 2.1, 0.05))
	b.col = Color(0.68, 0.68, 0.68, 1)
	b.bx(-1.49, 0.01, -0.025, 1.49, 2.09, 0.004)
	for side: float in [-1.0, 1.0]:
		b.col = Color.WHITE
		for x: float in [0.01, 0.7, 1.37]:
			b.bx(side * x, 0.01, 0.004, side * (x + 0.12), 2.09, 0.017)
		for y: float in [0.01, 0.74, 1.43, 1.97]:
			b.bx(side * 0.13, y, 0.004, side * 1.37, y + 0.12, 0.014)
		# Painted glazing bars between the dark quarter lights.
		for x: float in [0.13, 0.82]:
			b.col = Color(0.021, 0.037, 0.051, 0.0)
			b.bx(side * x, 1.55, 0.004, side * (x + 0.55), 1.97, 0.007)
			b.col = Color.WHITE
			b.bx(side * (x + 0.255), 1.55, 0.007, side * (x + 0.295), 1.97, 0.013)
		b.col = Color(0.043, 0.04, 0.037, 0.25)
		b.bx(side * 0.06, 0.89, 0.017, side * 0.095, 1.12, 0.025)
		for y: float in [0.045, 1.46]:
			b.bx(side * 1.04, y, 0.017, side * 1.49, y + 0.047, 0.023)


## Tapered earthenware rim over a dark soil disc. Broad leaves curl down
## at the ends in alternating directions so the silhouette has no rings.
static func _pot(b: BuildingShapes.Builder) -> void:
	b.set_metric(Vector3(0.5, 0.78, 0.5))
	b.col = Color(0.31, 0.09, 0.044, 0.75)
	b.cyl(Vector3.ZERO, 1, 0, 0.30, 0.115, 0.16, 10, false)
	b.col = Color(0.45, 0.19, 0.091, 0.75)
	b.cyl(Vector3.ZERO, 1, 0.25, 0.31, 0.173, 0.174, 10)
	b.col = Color(0.045, 0.026, 0.014, 0.75)
	b.cyl(Vector3.ZERO, 1, 0.31, 0.313, 0.15, 0.15, 10)
	for k: int in 19:
		var a: float = k * 2.39996
		var dir := Vector3(cos(a), 0, sin(a))
		var axis: Vector3 = dir.cross(Vector3.UP)
		var base: Vector3 = dir * 0.055 + Vector3.UP * 0.308
		var arc: Vector3 = base + dir * 0.067 + Vector3.UP * (0.19 + 0.012 * k)
		var tip: Vector3 = arc + dir * 0.104 + Vector3.UP * (-0.10 + 0.009 * k)
		var wing: Vector3 = axis * (0.033 + 0.012 * sin(a))
		b.col = Color(0.026 + k * 0.002, 0.083 + k * 0.006, 0.022, 0.75)
		for side: float in [-1.0, 1.0]:
			b.tri(base, arc + wing, arc - wing, (arc - base).cross(axis).normalized() * side)
			b.tri(tip, arc + wing, arc - wing, (tip - arc).cross(axis).normalized() * side)


## Two shared, double-sided plantings. The bed is an irregular mound with
## its lower edge below grade. All foliage uses the existing painted trim
## batch material and inherits its wetness, snow and damage handling.
static func _border_mesh(b: BuildingShapes.Builder, flowers: bool) -> void:
	b.set_metric(Vector3(3, 0.8, 0.8))
	var centre := Vector3(0, 0.17, 0)
	for k: int in 16:
		var a: float = TAU * k / 16
		var c: float = TAU * (k + 1) / 16
		var u := Vector3(1.49 * cos(a), 0, 0.39 * sin(a))
		var v := Vector3(1.49 * cos(c), 0, 0.39 * sin(c))
		var p: Vector3 = u * 0.89 + Vector3.UP * (0.095 + 0.016 * sin(5 * a))
		var q: Vector3 = v * 0.89 + Vector3.UP * (0.095 + 0.016 * sin(5 * c))
		b.col = Color(0.069, 0.041, 0.022, 0.75)
		b.quad(u, v, q, p, (q - u).cross(v - u).normalized())
		b.col = Color(0.048, 0.029, 0.019, 0.75)
		b.tri(p, q, centre, (centre - p).cross(q - p).normalized())
	for k: int in 11:
		var angle: float = k * 2.39996
		var root := Vector3(-1.17 + k * 0.234, 0.095, 0.123 * cos(angle))
		var height: float = 0.31 + 0.10 * sin(angle * 1.3)
		for j: int in 8:
			var yaw: float = angle + j * 2.39996
			var dir := Vector3(sin(yaw), 0, cos(yaw))
			var length_m: float = height * (0.82 + 0.23 * sin(yaw))
			var wing: Vector3 = dir.cross(Vector3.UP) * (0.073 if flowers else 0.048)
			var mid: Vector3 = root + dir * 0.113 + Vector3.UP * length_m * 0.7
			var tip: Vector3 = root + dir * 0.216 + Vector3.UP * length_m * (0.82 if flowers else 1.41)
			var normal: Vector3 = (tip - root).cross(wing).normalized()
			b.col = Color(0.028 + 0.021 * sin(angle), 0.087 + 0.046 * sin(yaw), 0.018, 0.75) if flowers else Color(0.083, 0.126 + 0.071 * sin(yaw), 0.042, 0.75)
			b.quad(root, mid + wing, tip, mid - wing, normal)
			b.quad(root, mid + wing, tip, mid - wing, -normal)
		if k % 3 == 0:
			continue
		var head: Vector3 = root + Vector3(0.064 * sin(angle), 0.504 + 0.108 * sin(1.36 * angle), -0.032)
		b.col = Color(0.059, 0.11, 0.017, 0.75)
		_brace(b, root, head, 0.014)
		b.col = Color(0.65, 0.35, 0.071, 0.75) if flowers else Color(0.39, 0.27, 0.12, 0.75)
		if flowers and k % 2 == 0:
			b.col = Color(0.78, 0.66, 0.49, 0.75)
		var r: float = 0.084 if flowers else 0.026
		b.cyl(head, 1, head.y - 0.07, head.y + (0.025 if flowers else 0.08), r * 0.43, r, 5)
