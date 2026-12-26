class_name DetailMeshes
extends RefCounted
## Procedural meshes for doors, furniture, fixtures and props, authored in
## metres at a nominal size and mapped into the unit box [-0.5, 0.5]^3 (the
## instance scale stretches them to the component / prop box; collision
## stays the box). Parts are told apart by vertex colour (see
## [BuildingShapes]: alpha = part code, rgb = albedo / tint), so every
## variant is one surface and one draw per MultiMesh group.
##
## Orientation: furniture front faces local +Z (the core places items with
## their back against a wall at -Z; chairs face the table); doors are in
## their canonical frame (width X, thickness Z).

const DOOR: int = 300
const GARAGE_DOOR: int = 301
const DOOR_PAIR: int = 302
const DOOR_HORIZONTAL: int = 303
const BED: int = 310
const TABLE: int = 311
const COFFEE_TABLE: int = 312
const CHAIR: int = 313
const SOFA: int = 314
const ARMCHAIR: int = 315
const LOW_CABINET: int = 316
const COUNTER: int = 317
const WARDROBE: int = 318
const BOOKSHELF: int = 319
const SHELVING: int = 320
const NIGHTSTAND: int = 321
const TOILET: int = 330
const BASIN: int = 331
const BATHTUB: int = 332
const SHOWER: int = 333
const FRIDGE: int = 334
const SINK_UNIT: int = 335
const STOVE: int = 336
const WASHER: int = 337
const WORKSTATION: int = 338
const PLACE_SETTINGS: int = 339
const READING: int = 340
const CLINIC_DRAWERS: int = 341
const CLINIC_SUPPLIES: int = 342
const TABLETOP_SIZES: Array[Vector3] = [Vector3(0.95, 0.44, 0.48), Vector3(0.57, 0.1, 0.58), Vector3(0.56, 0.1, 0.32)]
const PROP_BASE: int = 400

## Prop kinds with their own mesh (WorldInfo prop_kinds names, core/settle/props.go).
const PROP_NAMES: PackedStringArray = [
	"wheelie_bin", "wooden_crate", "garden_chair", "garden_table", "football", "plant_pot", "barbecue", "bench",
	"picnic_table", "traffic_cone", "bicycle", "watering_can", "litter_bin", "wheelbarrow", "lawn_mower", "kennel",
]
## Nominal extents (m) the prop meshes are authored at (= the core's sizes).
const PROP_SIZES: Array[Vector3] = [
	Vector3(0.58, 1.07, 0.74), Vector3(0.6, 0.4, 0.4), Vector3(0.55, 0.85, 0.6), Vector3(0.9, 0.72, 0.9),
	Vector3(0.22, 0.22, 0.22), Vector3(0.4, 0.38, 0.4), Vector3(0.6, 1.0, 0.5), Vector3(1.5, 0.8, 0.6),
	Vector3(1.8, 0.75, 1.5), Vector3(0.36, 0.5, 0.36), Vector3(1.75, 1.0, 0.6), Vector3(0.45, 0.3, 0.18),
	Vector3(0.5, 0.9, 0.5), Vector3(1.4, 0.65, 0.6), Vector3(0.55, 1.0, 1.4), Vector3(0.8, 0.9, 1.0),
]

const KIND_DOOR: int = 7
const KIND_FURNITURE: int = 10
const KIND_BED: int = 11
const KIND_TABLE: int = 12
const KIND_CHAIR: int = 13
const KIND_SOFA: int = 14
const KIND_CABINET: int = 16
const KIND_FIXTURE: int = 17
const MAT_STEEL: int = 2
const MAT_CERAMIC: int = 12
const MAT_METAL_SHEET: int = 15

const C_BASE := Color(1, 1, 1, 1.0)
const C_WOOD_DARK := Color(0.2, 0.13, 0.08, 0.75)
const C_WOOD := Color(0.42, 0.29, 0.17, 0.75)
const C_WHITE := Color(0.82, 0.81, 0.78, 0.75)
const C_CREAM := Color(0.78, 0.74, 0.64, 0.75)
const C_SHEET := Color(0.86, 0.86, 0.84, 0.5)
const C_PILLOW := Color(0.9, 0.9, 0.88, 0.5)
const C_CHROME := Color(0.85, 0.85, 0.87, 0.25)
const C_STEEL := Color(0.55, 0.56, 0.58, 0.25)
const C_DARK_METAL := Color(0.12, 0.12, 0.13, 0.25)
const C_GLOSS := Color(0.025, 0.025, 0.03, 0.0)
const C_WORKTOP := Color(0.22, 0.21, 0.2, 0.75)
const C_SHADOW := Color(0.06, 0.06, 0.06, 0.75)
const C_RUBBER := Color(0.035, 0.035, 0.035, 0.75)
const C_CARDBOARD := Color(0.5, 0.38, 0.24, 0.75)


## Detail variant for a building component, or -1 (plain shape).
static func variant_for(kind: int, size: Vector3, mat: int, mass_kg: float) -> int:
	var w: float = size.x
	var h: float = size.y
	var d: float = size.z
	match kind:
		KIND_DOOR:
			return GARAGE_DOOR if mat == MAT_METAL_SHEET else DOOR
		KIND_BED:
			return BED
		KIND_TABLE:
			return COFFEE_TABLE if h < 0.55 else TABLE
		KIND_CHAIR:
			return CHAIR
		KIND_SOFA:
			return ARMCHAIR if w < 1.3 else SOFA
		KIND_CABINET:
			if mat == MAT_STEEL:
				return SHELVING
			if h >= 1.3:
				return BOOKSHELF if d < 0.45 else WARDROBE
			if h < 0.7 and w < 0.6:
				return NIGHTSTAND
			if d >= 0.55 and h > 0.85:
				return COUNTER
			return LOW_CABINET
		KIND_FIXTURE:
			if mat == MAT_CERAMIC:
				if h >= 1.5:
					return SHOWER
				if maxf(w, d) >= 1.2:
					return BATHTUB
				if d > w * 1.4:
					return TOILET
				return BASIN
			if mat == MAT_METAL_SHEET or mat == MAT_STEEL:
				if h >= 1.5:
					return FRIDGE
				if w >= 0.75:
					return SINK_UNIT
				if mass_kg > 45.0 and mass_kg < 60.0:
					return STOVE
				return WASHER
	return -1


## Only known table sizes from settle/interior.go. The desk faces its
## chair at +Z. A garage workbench, or any ambiguous table, stays clear.
static func tabletop_for(size: Vector3, role: String, seed: int) -> int:
	if role in ["vacant", "abandoned"]:
		return -1
	if size.is_equal_approx(Vector3(1.2, 0.75, 0.6)):
		if role in ["office", "school", "clinic"] or seed % 4 != 0:
			return WORKSTATION
		return READING
	if size.is_equal_approx(Vector3(1.1, 0.45, 0.6)):
		if role == "cafe":
			return PLACE_SETTINGS
		return READING if seed % 3 == 0 else -1
	if size.is_equal_approx(Vector3(1.2, 0.75, 0.8)) or size.is_equal_approx(Vector3(1.6, 0.75, 0.9)):
		if role == "cafe" or (role in ["", "rental"] and seed % 4 == 0):
			return PLACE_SETTINGS
		if role in ["school", "clinic", "office"]:
			return READING
	return -1


## Mesh variant id of prop kind name [param prop_name], or -1.
static func prop_variant(prop_name: String) -> int:
	var i: int = PROP_NAMES.find(prop_name)
	return PROP_BASE + i if i >= 0 else -1


static func build(shape: int, b: BuildingShapes.Builder) -> void:
	match shape:
		DOOR, DOOR_PAIR, DOOR_HORIZONTAL: _door(b, shape)
		GARAGE_DOOR: _garage_door(b)
		BED: _bed(b)
		TABLE: _table(b, Vector3(1.2, 0.75, 0.8), false)
		COFFEE_TABLE: _table(b, Vector3(1.1, 0.45, 0.6), true)
		CHAIR: _chair(b)
		SOFA: _sofa(b, Vector3(2.1, 0.85, 0.9), 3)
		ARMCHAIR: _sofa(b, Vector3(0.85, 0.9, 0.85), 1)
		LOW_CABINET: _low_cabinet(b, Vector3(1.0, 0.85, 0.5), 3)
		NIGHTSTAND: _low_cabinet(b, Vector3(0.45, 0.55, 0.4), 2)
		COUNTER: _counter(b, false)
		SINK_UNIT: _counter(b, true)
		WARDROBE: _wardrobe(b)
		BOOKSHELF: _bookshelf(b)
		SHELVING: _shelving(b)
		TOILET: _toilet(b)
		BASIN: _basin(b)
		BATHTUB: _bathtub(b)
		SHOWER: _shower(b)
		FRIDGE: _fridge(b)
		STOVE: _stove(b)
		CLINIC_DRAWERS, CLINIC_SUPPLIES: _clinic_casework(b, shape == CLINIC_SUPPLIES)
		WASHER: _washer(b)
		WORKSTATION: _workstation(b)
		PLACE_SETTINGS, READING: _tableware(b, shape)
		_:
			if shape >= PROP_BASE and shape < PROP_BASE + PROP_NAMES.size():
				_prop(shape - PROP_BASE, b)
			else:
				b.box(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, 0.5, 0.5))


# --- doors ---------------------------------------------------------------------------

## Stiles and rails share one leaf envelope with the hinge and handle.
static func _door(b: BuildingShapes.Builder, shape: int) -> void:
	b.set_metric(Vector3(0.9, 2.1, 0.045))
	b.col = C_BASE
	var t: float = 0.0225
	b.bx(-0.435, 0.008, -t, -0.325, 2.075, t)
	b.bx(0.325, 0.008, -t, 0.435, 2.075, t)
	b.bx(-0.325, 1.965, -t, 0.325, 2.075, t)
	b.bx(-0.325, 0.008, -t, 0.325, 0.2, t)
	var rails: Array[float] = [0.95]
	if shape == DOOR_HORIZONTAL:
		rails = [0.7, 1.33]
	elif shape == DOOR_PAIR:
		rails = [0.78]
	var bottom: float = 0.2
	for top: float in rails + [1.965]:
		if shape == DOOR:
			b.bx(-0.035, bottom, -t, 0.035, top, t)
			_door_panel(b, -0.325, bottom, -0.035, top)
			_door_panel(b, 0.035, bottom, 0.325, top)
		else:
			_door_panel(b, -0.325, bottom, 0.325, top)
		if top < 1.965:
			b.bx(-0.325, top, -t, 0.325, top + 0.13, t)
		bottom = top + 0.13


## Mitred slopes catch light on both faces. The rails close the edges,
## so the inset needs no hidden box faces. Tint simulates cavity occlusion.
static func _door_panel(b: BuildingShapes.Builder, left: float, low: float, right: float, high: float) -> void:
	for side: float in [-1.0, 1.0]:
		var z: float = side * 0.01
		var dz: float = side * 0.011
		var a := Vector3(left, low, z)
		var c := Vector3(right, high, z)
		var d := Vector3(left, high, z)
		var e := Vector3(right, low, z)
		var w: float = 0.032
		var ai := a + Vector3(w, w, dz)
		var ci := c + Vector3(-w, -w, dz)
		var di := d + Vector3(w, -w, dz)
		var ei := e + Vector3(-w, w, dz)
		b.col = Color(0.32, 0.32, 0.32)
		b.quad(a, e, ei, ai, Vector3(0, -absf(dz), side * w))
		b.quad(e, c, ci, ei, Vector3(absf(dz), 0, side * w))
		b.quad(c, d, di, ci, Vector3(0, absf(dz), side * w))
		b.quad(d, a, ai, di, Vector3(-absf(dz), 0, side * w))
		b.col = C_BASE
		b.quad(ai, ei, ci, di, Vector3(0, 0, side))


## Sectional garage door (2.4 x 2.1 nominal): horizontal sections with
## grooves, a handle, painted metal (base material).
static func _garage_door(b: BuildingShapes.Builder) -> void:
	var W: float = 2.4
	var H: float = 2.1
	var T: float = 0.05
	b.set_metric(Vector3(W, H, T))
	var n: int = 4
	var sh: float = (H - 0.02) / n
	for k: int in n:
		var ya: float = 0.01 + k * sh
		var yb: float = ya + sh
		b.col = C_BASE
		b.bx(-1.19, ya + 0.012, -0.02, 1.19, yb - 0.012, 0.02)
		b.col = Color(0.55, 0.55, 0.55, 1.0)
		b.bx(-1.19, ya, -0.02, 1.19, ya + 0.012, 0.012)
		b.bx(-1.19, yb - 0.012, -0.02, 1.19, yb, 0.012)
	b.col = C_DARK_METAL
	b.bx(-0.12, 0.3, 0.02, 0.12, 0.34, 0.025)


# --- furniture ---------------------------------------------------------------------

static func _bed(b: BuildingShapes.Builder) -> void:
	var N := Vector3(1.6, 0.55, 2.1)
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	b.col = C_WOOD
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bx(sx * (hx - 0.03), 0.0, sz * (hz - 0.03), sx * (hx - 0.09), 0.09, sz * (hz - 0.09))
	b.bx(-hx, 0.09, -hz + 0.06, hx, 0.27, hz)          # frame
	b.bx(-hx, 0.0, -hz, hx, 0.55, -hz + 0.06)           # headboard
	b.col = C_WOOD_DARK
	b.bx(-hx + 0.04, 0.5, -hz - 0.0, hx - 0.04, 0.55, -hz + 0.065)   # headboard cap
	b.col = C_SHEET
	b.bx(-hx + 0.03, 0.27, -hz + 0.07, hx - 0.03, 0.5, hz - 0.02)   # mattress
	b.col = C_BASE
	# duvet top = component top: the core lays sleepers on the box top
	b.bx(-hx + 0.01, 0.44, -0.25, hx - 0.01, 0.55, hz - 0.005)      # duvet
	b.bx(-hx + 0.0, 0.22, -0.25, -hx + 0.03, 0.55, hz - 0.005)      # duvet overhang sides
	b.bx(hx - 0.03, 0.22, -0.25, hx, 0.55, hz - 0.005)
	b.col = Color(1.0, 1.0, 1.0, 1.0)
	b.bx(-hx + 0.01, 0.5, -0.4, hx - 0.01, 0.55, -0.25)             # folded top
	b.col = C_PILLOW
	var pw: float = (N.x - 0.2) * 0.5
	b.bx(-hx + 0.08, 0.5, -hz + 0.1, -hx + 0.08 + pw - 0.04, 0.55, -hz + 0.5)
	b.bx(hx - 0.08 - pw + 0.04, 0.5, -hz + 0.1, hx - 0.08, 0.55, -hz + 0.5)


static func _table(b: BuildingShapes.Builder, N: Vector3, shelf: bool) -> void:
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	var top: float = 0.035
	b.col = C_BASE
	b.bx(-hx, N.y - top, -hz, hx, N.y, hz)
	var lg: float = 0.055
	var ins: float = 0.04
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bx(sx * (hx - ins), 0.0, sz * (hz - ins), sx * (hx - ins - lg), N.y - top, sz * (hz - ins - lg))
	b.col = Color(0.85, 0.85, 0.85, 1.0)
	var ap: float = 0.08 if not shelf else 0.05
	b.bx(-hx + ins, N.y - top - ap, -hz + ins + 0.01, hx - ins, N.y - top, -hz + ins + 0.03)
	b.bx(-hx + ins, N.y - top - ap, hz - ins - 0.03, hx - ins, N.y - top, hz - ins - 0.01)
	b.bx(-hx + ins + 0.01, N.y - top - ap, -hz + ins, -hx + ins + 0.03, N.y - top, hz - ins)
	b.bx(hx - ins - 0.03, N.y - top - ap, -hz + ins, hx - ins - 0.01, N.y - top, hz - ins)
	if shelf:
		b.col = C_BASE
		b.bx(-hx + ins + lg, 0.09, -hz + ins + lg, hx - ins - lg, 0.11, hz - ins - lg)


static func _chair(b: BuildingShapes.Builder) -> void:
	var N := Vector3(0.45, 0.9, 0.45)
	b.set_metric(N)
	var hx: float = 0.225
	var hz: float = 0.225
	var lg: float = 0.035
	b.col = C_BASE
	b.bx(-hx, 0.42, -hz + 0.01, hx, 0.46, hz)                       # seat
	b.bx(-hx + 0.01, 0.0, hz - 0.045, -hx + 0.01 + lg, 0.42, hz - 0.045 + lg)   # front legs
	b.bx(hx - 0.01 - lg, 0.0, hz - 0.045, hx - 0.01, 0.42, hz - 0.045 + lg)
	b.bx(-hx + 0.01, 0.0, -hz, -hx + 0.01 + lg, 0.9, -hz + lg)                   # back legs / posts
	b.bx(hx - 0.01 - lg, 0.0, -hz, hx - 0.01, 0.9, -hz + lg)
	b.bx(-hx + 0.01, 0.72, -hz + 0.005, hx - 0.01, 0.88, -hz + 0.03)            # back rest
	b.bx(-hx + 0.01, 0.56, -hz + 0.005, hx - 0.01, 0.6, -hz + 0.025)            # back rail
	b.col = Color(0.85, 0.85, 0.85, 1.0)
	b.bx(-hx + 0.02, 0.15, -hz + 0.01, -hx + 0.035, 0.18, hz - 0.03)            # stretchers
	b.bx(hx - 0.035, 0.15, -hz + 0.01, hx - 0.02, 0.18, hz - 0.03)


static func _sofa(b: BuildingShapes.Builder, N: Vector3, cushions: int) -> void:
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	var arm: float = 0.16 if cushions > 1 else 0.14
	b.col = C_WOOD_DARK
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bx(sx * (hx - 0.05), 0.0, sz * (hz - 0.05), sx * (hx - 0.1), 0.08, sz * (hz - 0.1))
	b.col = Color(0.92, 0.92, 0.92, 1.0)
	# seat top at 0.45 m (the core seats people at floor + 0.45)
	b.bx(-hx, 0.08, -hz, hx, 0.33, hz)                                       # base
	b.col = C_BASE
	b.bx(-hx, 0.08, -hz, -hx + arm, 0.62, hz)                                 # arms
	b.bx(hx - arm, 0.08, -hz, hx, 0.62, hz)
	b.bx(-hx + arm, 0.33, -hz, hx - arm, N.y, -hz + 0.2)                      # back
	var cw: float = (N.x - 2.0 * arm) / cushions
	for k: int in cushions:
		var xa: float = -hx + arm + k * cw + 0.008
		var xb: float = xa + cw - 0.016
		b.col = Color(0.97, 0.97, 0.97, 1.0) if k % 2 == 0 else Color(1.0, 1.0, 1.0, 1.0)
		b.bx(xa, 0.33, -hz + 0.2, xb, 0.45, hz - 0.02)                        # seat cushion
		b.bx(xa, 0.45, -hz + 0.18, xb, N.y - 0.05, -hz + 0.34)                # back cushion
	b.col = Color(1.0, 1.0, 1.0, 1.0)
	b.bx(-hx - 0.0, 0.6, -hz, -hx + arm, 0.64, hz)                            # arm tops (rolled)
	b.bx(hx - arm, 0.6, -hz, hx + 0.0, 0.64, hz)


static func _front_panel(b: BuildingShapes.Builder, x0: float, y0: float, x1: float, y1: float, z: float, handle_horizontal: bool, handle_x: float) -> void:
	b.col = C_BASE
	b.bx(x0, y0, z - 0.004, x1, y1, z + 0.016)
	b.col = C_STEEL
	var hy: float = (y0 + y1) * 0.5
	if handle_horizontal:
		var hw: float = minf(0.16, (x1 - x0) * 0.4)
		b.bx(handle_x - hw * 0.5, y1 - 0.05, z + 0.016, handle_x + hw * 0.5, y1 - 0.035, z + 0.03)
	else:
		var hh: float = minf(0.22, (y1 - y0) * 0.35)
		b.bx(handle_x - 0.008, hy - hh * 0.5, z + 0.016, handle_x + 0.008, hy + hh * 0.5, z + 0.03)


static func _low_cabinet(b: BuildingShapes.Builder, N: Vector3, rows: int) -> void:
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	b.col = C_SHADOW
	b.bx(-hx + 0.02, 0.0, -hz + 0.02, hx - 0.02, 0.06, hz - 0.05)             # plinth
	b.col = Color(0.9, 0.9, 0.9, 1.0)
	b.bx(-hx + 0.005, 0.06, -hz, hx - 0.005, N.y - 0.025, hz - 0.035)        # carcass
	b.col = C_BASE
	b.bx(-hx, N.y - 0.025, -hz, hx, N.y, hz)                                  # top
	var fz: float = hz - 0.035 + 0.004
	var rh: float = (N.y - 0.025 - 0.065) / rows
	var cols: int = 2 if N.x > 0.9 else 1
	var cw: float = (N.x - 0.01) / cols
	for r: int in rows:
		for cc: int in cols:
			var xa: float = -hx + 0.005 + cc * cw + 0.003
			var xb: float = xa + cw - 0.006
			var ya: float = 0.065 + r * rh + 0.003
			_front_panel(b, xa, ya, xb, ya + rh - 0.006, fz, true, (xa + xb) * 0.5)


static func _counter(b: BuildingShapes.Builder, sink: bool) -> void:
	var N := Vector3(0.8 if sink else 0.6, 0.9, 0.6)
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	var top: float = 0.88 if sink else 0.86
	b.col = C_SHADOW
	b.bx(-hx, 0.0, -hz, hx, 0.1, hz - 0.08)                                   # recessed plinth
	b.col = C_CREAM
	b.bx(-hx + 0.003, 0.1, -hz, hx - 0.003, 0.86, hz - 0.04)                  # carcass
	var doors: int = 2 if sink else 1
	var dw: float = N.x / doors
	for k: int in doors:
		var xa: float = -hx + 0.003 + k * dw
		var xb: float = xa + dw - 0.006
		var yb: float = 0.855 if sink else 0.68
		b.col = C_CREAM
		b.bx(xa, 0.105, hz - 0.04, xb, yb, hz - 0.02)
		b.col = C_STEEL
		var hxp: float = xb - 0.05 if k == doors - 1 else xa + 0.05
		if sink and k == 0:
			hxp = xb - 0.05
		b.bx(hxp - 0.008, yb - 0.2, hz - 0.02, hxp + 0.008, yb - 0.04, hz - 0.004)
	if not sink:
		b.col = C_CREAM
		b.bx(-hx + 0.003, 0.69, hz - 0.04, hx - 0.003, 0.855, hz - 0.02)      # drawer
		b.col = C_STEEL
		b.bx(-0.07, 0.8, hz - 0.02, 0.07, 0.815, hz - 0.004)
	b.col = C_WORKTOP
	if sink:
		# worktop around a stainless basin
		b.bx(-hx, 0.86, -hz, hx, top, -hz + 0.1)
		b.bx(-hx, 0.86, hz - 0.08, hx, top, hz)
		b.bx(-hx, 0.86, -hz + 0.1, -hx + 0.08, top, hz - 0.08)
		b.bx(hx - 0.08, 0.86, -hz + 0.1, hx, top, hz - 0.08)
		b.col = C_STEEL
		b.bx(-hx + 0.08, 0.72, -hz + 0.1, hx - 0.08, 0.735, hz - 0.08)         # basin floor
		b.bx(-hx + 0.08, 0.72, -hz + 0.1, hx - 0.08, top - 0.005, -hz + 0.11)
		b.bx(-hx + 0.08, 0.72, hz - 0.09, hx - 0.08, top - 0.005, hz - 0.08)
		b.bx(-hx + 0.08, 0.72, -hz + 0.1, -hx + 0.09, top - 0.005, hz - 0.08)
		b.bx(hx - 0.09, 0.72, -hz + 0.1, hx - 0.08, top - 0.005, hz - 0.08)
		b.col = C_CHROME
		b.cyl(Vector3(0, 0, -hz + 0.05), 1, top, 0.9, 0.02, 0.02, 8)          # tap
	else:
		b.bx(-hx, 0.86, -hz, hx, 0.9, hz)


static func _wardrobe(b: BuildingShapes.Builder) -> void:
	var N := Vector3(1.2, 2.0, 0.6)
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	b.col = C_SHADOW
	b.bx(-hx + 0.02, 0.0, -hz + 0.02, hx - 0.02, 0.07, hz - 0.05)
	b.col = Color(0.9, 0.9, 0.9, 1.0)
	b.bx(-hx + 0.01, 0.07, -hz, hx - 0.01, N.y - 0.04, hz - 0.035)
	b.col = C_BASE
	b.bx(-hx, N.y - 0.04, -hz, hx, N.y, hz)                                   # cornice
	var fz: float = hz - 0.035 + 0.004
	_front_panel(b, -hx + 0.004, 0.074, -0.003, N.y - 0.045, fz, false, -0.05)
	_front_panel(b, 0.003, 0.074, hx - 0.004, N.y - 0.045, fz, false, 0.05)


static func _bookshelf(b: BuildingShapes.Builder) -> void:
	var N := Vector3(0.9, 1.9, 0.35)
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	var t: float = 0.02
	b.col = C_BASE
	b.bx(-hx, 0.0, -hz, -hx + t, N.y, hz)
	b.bx(hx - t, 0.0, -hz, hx, N.y, hz)
	b.bx(-hx, N.y - t, -hz, hx, N.y, hz)
	b.bx(-hx + t, 0.0, -hz + 0.01, hx - t, 0.07, hz)
	b.col = Color(0.8, 0.8, 0.8, 1.0)
	b.bx(-hx + t, 0.07, -hz, hx - t, N.y - t, -hz + 0.01)                      # back
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var shelves: int = 5
	var sp: float = (N.y - 0.07 - t) / shelves
	var palette: Array[Color] = [Color(0.45, 0.08, 0.06, 0.75), Color(0.1, 0.16, 0.32, 0.75), Color(0.12, 0.26, 0.14, 0.75),
		Color(0.7, 0.62, 0.45, 0.75), Color(0.15, 0.13, 0.12, 0.75), Color(0.6, 0.35, 0.1, 0.75), Color(0.75, 0.73, 0.68, 0.75)]
	for s: int in shelves:
		var y0: float = 0.07 + s * sp
		b.col = C_BASE
		if s > 0:
			b.bx(-hx + t, y0 - t, -hz + 0.01, hx - t, y0, hz)
		var x: float = -hx + t + 0.01
		var stop: float = hx - t - 0.01 - rng.randf_range(0.0, 0.25)
		while x < stop - 0.02:
			var bw: float = rng.randf_range(0.02, 0.045)
			var bh: float = minf(rng.randf_range(0.17, 0.3), sp - 0.04)
			var bd: float = rng.randf_range(0.15, 0.24)
			b.col = palette[rng.randi() % palette.size()]
			b.bx(x, y0, -hz + 0.02, minf(x + bw, stop), y0 + bh, -hz + 0.02 + bd)
			x += bw + 0.002


static func _shelving(b: BuildingShapes.Builder) -> void:
	var N := Vector3(1.2, 1.8, 0.45)
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	b.col = C_BASE
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bx(sx * hx, 0.0, sz * hz, sx * (hx - 0.035), N.y, sz * (hz - 0.035))
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for s: int in 5:
		var y: float = 0.08 + s * 0.42
		b.col = C_BASE
		b.bx(-hx, y, -hz, hx, y + 0.025, hz)
		if s < 4:
			var x: float = -hx + 0.05
			while x < hx - 0.25:
				var w: float = rng.randf_range(0.2, 0.4)
				var h: float = rng.randf_range(0.15, 0.32)
				b.col = C_CARDBOARD if rng.randf() < 0.7 else Color(0.2, 0.3, 0.55, 0.75)
				b.bx(x, y + 0.025, -hz + 0.04, minf(x + w, hx - 0.05), y + 0.025 + h, hz - rng.randf_range(0.04, 0.12))
				x += w + rng.randf_range(0.02, 0.15)


# --- fixtures ----------------------------------------------------------------------

static func _toilet(b: BuildingShapes.Builder) -> void:
	var N := Vector3(0.4, 0.8, 0.7)
	b.set_metric(N)
	b.col = C_BASE
	b.bx(-0.19, 0.42, -0.35, 0.19, 0.78, -0.17)            # cistern
	b.bx(-0.195, 0.78, -0.35, 0.195, 0.8, -0.165)          # cistern lid
	b.cyl(Vector3(0, 0, -0.02), 1, 0.0, 0.3, 0.12, 0.14, 12)   # pedestal
	b.cyl(Vector3(0, 0, 0.03), 1, 0.25, 0.4, 0.15, 0.18, 14)   # bowl
	b.col = C_WHITE
	b.cyl(Vector3(0, 0, 0.04), 1, 0.4, 0.425, 0.185, 0.185, 14)   # seat
	b.col = C_CHROME
	b.bx(0.13, 0.72, -0.17, 0.16, 0.73, -0.155)


static func _basin(b: BuildingShapes.Builder) -> void:
	var N := Vector3(0.6, 0.85, 0.45)
	b.set_metric(N)
	b.col = C_BASE
	b.bx(-0.08, 0.0, -0.215, 0.08, 0.66, -0.06)                     # pedestal
	b.bx(-0.3, 0.66, -0.225, 0.3, 0.72, 0.225)                      # bowl underside
	b.bx(-0.3, 0.72, -0.225, 0.3, 0.8, -0.13)                       # rim back
	b.bx(-0.3, 0.72, 0.17, 0.3, 0.8, 0.225)                         # rim front
	b.bx(-0.3, 0.72, -0.13, -0.24, 0.8, 0.17)
	b.bx(0.24, 0.72, -0.13, 0.3, 0.8, 0.17)
	b.col = Color(0.93, 0.93, 0.93, 1.0)
	b.bx(-0.24, 0.72, -0.13, 0.24, 0.74, 0.17)                      # bowl floor
	b.col = C_CHROME
	b.cyl(Vector3(0, 0, -0.18), 1, 0.8, 0.85, 0.018, 0.018, 8)      # tap
	b.bx(-0.012, 0.83, -0.18, 0.012, 0.845, -0.1)


static func _bathtub(b: BuildingShapes.Builder) -> void:
	var N := Vector3(1.7, 0.55, 0.75)
	b.set_metric(N)
	var hx: float = 0.85
	var hz: float = 0.375
	var t: float = 0.07
	b.col = C_BASE
	b.bx(-hx, 0.0, -hz, hx, 0.15, hz)                               # floor of the tub
	b.bx(-hx, 0.15, -hz, hx, 0.55, -hz + t)
	b.bx(-hx, 0.15, hz - t, hx, 0.55, hz)
	b.bx(-hx, 0.15, -hz + t, -hx + 0.12, 0.55, hz - t)
	b.bx(hx - t, 0.15, -hz + t, hx, 0.55, hz - t)
	b.col = Color(0.94, 0.94, 0.95, 1.0)
	b.bx(-hx + 0.12, 0.15, -hz + t, hx - t, 0.17, hz - t)             # inner bottom
	b.col = C_CHROME
	b.bx(-hx + 0.03, 0.53, -0.03, -hx + 0.09, 0.55, 0.03)
	b.cyl(Vector3(0, 0.5, 0), 0, -hx + 0.02, -hx + 0.14, 0.018, 0.018, 8)   # spout


static func _shower(b: BuildingShapes.Builder) -> void:
	var N := Vector3(0.9, 2.0, 0.9)
	b.set_metric(N)
	var h: float = 0.45
	b.col = C_BASE
	b.bx(-h, 0.0, -h, h, 0.07, h)                                   # tray
	b.col = Color(0.9, 0.9, 0.9, 1.0)
	b.bx(-h + 0.05, 0.07, -h + 0.05, h - 0.05, 0.075, h - 0.05)
	b.col = C_CHROME
	var p: float = 0.02
	b.bx(h - p, 0.07, h - p, h, 1.95, h)                            # frame posts
	b.bx(-h, 0.07, h - p, -h + p, 1.95, h)
	b.bx(h - p, 0.07, -h, h, 1.95, -h + p)
	b.bx(-h, 1.93, h - p, h, 1.95, h)                               # top rails
	b.bx(h - p, 1.93, -h, h, 1.95, h)
	b.bx(-0.015, 1.0, -h + 0.01, 0.015, 1.9, -h + 0.03)             # riser
	b.bx(-0.06, 1.88, -h + 0.03, 0.06, 1.9, -h + 0.2)               # head
	b.col = Color(0.8, 0.85, 0.9, 0.0)
	b.bx(-h + p, 0.07, h - 0.012, h - p, 1.93, h - 0.008)           # glass (dark gloss)
	b.bx(h - 0.012, 0.07, -h + p, h - 0.008, 1.93, h - p)


## Conversions keep the same footprint, mass, damage and collision. Only
## clinic fit-outs replace kitchen appliances in the public ground floor.
static func fixture_for(shape: int, role: String, height: float) -> int:
	if role == "clinic" and height < 2.5:
		if shape == FRIDGE:
			return CLINIC_SUPPLIES
		if shape == STOVE:
			return CLINIC_DRAWERS
	return shape


static func _clinic_casework(b: BuildingShapes.Builder, tall: bool) -> void:
	var h: float = 1.85 if tall else 0.9
	var r: float = 0.35 if tall else 0.3
	b.set_metric(Vector3(r * 2.0, h, r * 2.0))
	var teal := Color(0.055, 0.32, 0.34, 0.5)
	var shell := Color(0.74, 0.81, 0.82, 0.5)
	b.col = C_SHADOW
	b.bx(-r + 0.02, 0, -r, r - 0.02, 0.08, r - 0.06)
	b.col = shell
	b.bx(-r, 0.08, -r, r, 0.86, r - 0.05)
	# Four drawers with inset label holders and raised metal pulls.
	for i: int in 4:
		var y: float = 0.085 + 0.193 * i
		b.col = shell if i < 3 else teal
		b.bx(-r + 0.005, y, r - 0.05, r - 0.005, y + 0.185, r - 0.028)
		b.col = C_STEEL
		b.bx(-0.09, y + 0.117, r - 0.03, 0.09, y + 0.13, r)
		b.bx(-r + 0.03, y + 0.095, r - 0.028, -r + 0.121, y + 0.145, r - 0.02)
		b.col = C_SHEET
		b.bx(-r + 0.036, y + 0.101, r - 0.02, -r + 0.115, y + 0.139, r - 0.018)
	b.col = C_WORKTOP
	b.bx(-r, 0.86, -r, r, 0.9, r)
	if not tall:
		return
	# Open upper shelves. Cartons and binders share the cabinet's surface.
	b.col = shell
	b.bx(-r, 0.9, -r, r, h, -r + 0.025)
	b.bx(-r, 0.9, -r, -r + 0.025, h, r - 0.03)
	b.bx(r - 0.025, 0.9, -r, r, h, r - 0.03)
	for y: float in [1.25, 1.56, h]:
		b.bx(-r, y - 0.025, -r, r, y, r - 0.03)
	for i: int in 6:
		var x: float = -0.3 + i * 0.07
		var z: float = 0.285 - 0.011 * (i % 3)
		b.col = teal if i < 4 else C_DARK_METAL
		b.bx(x, 0.9, 0, x + 0.064, 1.218, z)
		b.col = C_SHEET
		b.bx(x + 0.006, 1.02, z, x + 0.058, 1.19, z + 0.003)
	for i: int in 5:
		var y: float = 1.25 if i < 3 else 1.56
		var x: float = -0.31 + (i % 3) * 0.21
		b.col = C_SHEET
		b.bx(x, y, -0.06, x + 0.193, y + 0.145, 0.255)
		b.col = teal if i % 2 else Color(0.15, 0.32, 0.59, 0.5)
		b.bx(x, y + 0.022, 0.255, x + 0.193, y + 0.053, 0.258)


static func _fridge(b: BuildingShapes.Builder) -> void:
	var N := Vector3(0.7, 1.85, 0.7)
	b.set_metric(N)
	var hx: float = 0.35
	var hz: float = 0.35
	b.col = C_SHADOW
	b.bx(-hx + 0.03, 0.0, -hz, hx - 0.03, 0.04, hz - 0.05)
	b.col = Color(0.92, 0.92, 0.92, 1.0)
	b.bx(-hx, 0.04, -hz, hx, 1.85, hz - 0.05)
	b.col = C_BASE
	b.bx(-hx, 0.045, hz - 0.05, hx, 0.66, hz - 0.02)                # freezer door
	b.bx(-hx, 0.675, hz - 0.05, hx, 1.845, hz - 0.02)               # fridge door
	b.col = C_STEEL
	b.bx(hx - 0.07, 0.42, hz - 0.02, hx - 0.05, 0.62, hz)
	b.bx(hx - 0.07, 0.72, hz - 0.02, hx - 0.05, 1.05, hz)


static func _stove(b: BuildingShapes.Builder) -> void:
	var N := Vector3(0.6, 0.9, 0.6)
	b.set_metric(N)
	var hx: float = 0.3
	var hz: float = 0.3
	b.col = C_SHADOW
	b.bx(-hx, 0.0, -hz, hx, 0.08, hz - 0.04)
	b.col = C_BASE
	b.bx(-hx, 0.08, -hz, hx, 0.88, hz - 0.02)
	b.col = C_GLOSS
	b.bx(-hx + 0.05, 0.18, hz - 0.02, hx - 0.05, 0.62, hz - 0.005)  # oven window
	b.bx(-hx, 0.875, -hz, hx, 0.895, hz)                            # hob
	b.col = C_STEEL
	b.bx(-hx + 0.05, 0.66, hz - 0.005, hx - 0.05, 0.675, hz)        # handle
	b.col = C_DARK_METAL
	for k: int in 4:
		b.bx(-0.2 + k * 0.13, 0.75, hz - 0.02, -0.17 + k * 0.13, 0.79, hz - 0.002)
	b.col = Color(0.15, 0.15, 0.15, 0.25)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.cyl(Vector3(sx * 0.13, 0, sz * 0.13), 1, 0.895, 0.9, 0.08, 0.08, 14, true)


static func _washer(b: BuildingShapes.Builder) -> void:
	var N := Vector3(0.6, 0.85, 0.6)
	b.set_metric(N)
	var hx: float = 0.3
	var hz: float = 0.3
	b.col = C_BASE
	b.bx(-hx, 0.0, -hz, hx, 0.85, hz - 0.02)
	b.col = Color(0.85, 0.85, 0.85, 0.75)
	b.bx(-hx, 0.72, hz - 0.02, hx, 0.84, hz - 0.01)                 # control panel
	b.col = C_DARK_METAL
	b.cyl(Vector3(0.18, 0.78, 0), 2, hz - 0.01, hz, 0.03, 0.03, 10) # knob
	b.col = C_STEEL
	b.cyl(Vector3(0, 0.4, 0), 2, hz - 0.02, hz - 0.006, 0.2, 0.2, 20) # door ring
	b.col = C_GLOSS
	b.cyl(Vector3(0, 0.4, 0), 2, hz - 0.006, hz, 0.15, 0.15, 20)


# --- props -------------------------------------------------------------------------

static func _prop(k: int, b: BuildingShapes.Builder) -> void:
	var N: Vector3 = PROP_SIZES[k]
	b.set_metric(N)
	var hx: float = N.x * 0.5
	var hz: float = N.z * 0.5
	match PROP_NAMES[k]:
		"wheelie_bin":
			var body := Color(0.13, 0.28, 0.15, 0.75)
			b.col = body
			# tapered body: wider at the top
			_taper_box(b, Vector3(-0.25, 0.06, -0.3), Vector3(0.25, 0.06, 0.3), Vector3(-0.28, 0.98, -0.34), Vector3(0.28, 0.98, 0.34))
			b.col = Color(0.11, 0.24, 0.13, 0.75)
			b.bx(-hx, 0.98, -hz, hx, 1.03, hz - 0.02)                    # lid
			b.bx(-hx, 0.94, hz - 0.06, hx, 1.03, hz)                     # lid lip
			b.col = C_RUBBER
			b.bx(-0.24, 0.96, -hz, 0.24, 1.07, -hz + 0.06)               # handle bar
			b.cyl(Vector3(0, 0.1, -0.27), 0, -0.29, -0.23, 0.1, 0.1, 14)  # wheels
			b.cyl(Vector3(0, 0.1, -0.27), 0, 0.23, 0.29, 0.1, 0.1, 14)
			b.cyl(Vector3(0, 0.1, -0.27), 0, -0.23, 0.23, 0.015, 0.015, 6)
		"wooden_crate":
			b.col = C_BASE
			for y: float in [0.0, 0.135, 0.27]:
				b.bx(-hx + 0.02, y + 0.005, -hz, hx - 0.02, y + 0.125, -hz + 0.015)
				b.bx(-hx + 0.02, y + 0.005, hz - 0.015, hx - 0.02, y + 0.125, hz)
				b.bx(-hx, y + 0.005, -hz + 0.015, -hx + 0.015, y + 0.125, hz - 0.015)
				b.bx(hx - 0.015, y + 0.005, -hz + 0.015, hx, y + 0.125, hz - 0.015)
			b.col = Color(0.75, 0.75, 0.75, 1.0)
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					b.bx(sx * (hx - 0.005), 0.0, sz * (hz - 0.005), sx * (hx - 0.05), N.y, sz * (hz - 0.05))
			b.bx(-hx + 0.02, 0.0, -hz + 0.02, hx - 0.02, 0.015, hz - 0.02)
		"garden_chair":
			var white := Color(0.85, 0.85, 0.82, 0.75)
			b.col = white
			b.bx(-hx, 0.4, -hz + 0.05, hx, 0.44, hz)                      # seat
			for sx: float in [-1.0, 1.0]:
				b.bx(sx * (hx - 0.01), 0.0, hz - 0.06, sx * (hx - 0.05), 0.62, hz - 0.02)      # front legs + arms
				b.bx(sx * (hx - 0.01), 0.0, -hz + 0.04, sx * (hx - 0.05), 0.85, -hz + 0.08)   # back legs
				b.bx(sx * (hx - 0.0), 0.6, -hz + 0.06, sx * (hx - 0.06), 0.63, hz - 0.01)     # arm rests
			b.bx(-hx + 0.04, 0.46, -hz + 0.02, hx - 0.04, 0.85, -hz + 0.06)                   # back
		"garden_table":
			b.col = Color(0.85, 0.85, 0.82, 0.75)
			b.cyl(Vector3(0, 0, 0), 1, 0.69, 0.72, hx, hx, 20)
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					b.bx(sx * 0.28, 0.0, sz * 0.28, sx * 0.32, 0.69, sz * 0.32)
		"football":
			b.col = Color(0.92, 0.92, 0.9, 0.75)
			_sphere(b, Vector3(0, N.y * 0.5, 0), N.x * 0.5, 12, 8)
		"plant_pot":
			b.col = Color(0.55, 0.25, 0.14, 0.75)
			b.cyl(Vector3.ZERO, 1, 0.0, 0.27, 0.14, 0.19, 16)
			b.cyl(Vector3.ZERO, 1, 0.27, 0.3, 0.2, 0.2, 16)
			b.col = Color(0.18, 0.12, 0.08, 0.75)
			b.cyl(Vector3.ZERO, 1, 0.28, 0.285, 0.18, 0.18, 16, true)
			b.col = Color(0.12, 0.3, 0.08, 0.75)
			_sphere(b, Vector3(0.0, 0.3, 0.0), 0.08, 8, 5)
			_sphere(b, Vector3(0.08, 0.3, 0.04), 0.07, 8, 5)
			_sphere(b, Vector3(-0.07, 0.29, -0.06), 0.07, 8, 5)
		"barbecue":
			b.col = C_DARK_METAL
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					b.bx(sx * 0.2, 0.0, sz * 0.15, sx * 0.23, 0.62, sz * 0.18)
			b.bx(-0.22, 0.2, -0.17, 0.22, 0.22, 0.17)                     # shelf
			b.col = Color(0.05, 0.05, 0.05, 0.25)
			b.bx(-0.28, 0.62, -0.22, 0.28, 0.82, 0.22)                    # kettle body
			_sphere_cap(b, Vector3(0, 0.82, 0), Vector3(0.28, 0.16, 0.22))
			b.col = C_STEEL
			b.bx(-0.12, 0.96, -0.02, 0.12, 0.99, 0.02)                    # lid handle
			b.bx(-hx, 0.7, -0.03, -0.28, 0.73, 0.03)                     # side handles
			b.bx(0.28, 0.7, -0.03, hx, 0.73, 0.03)
		"bench":
			b.col = C_BASE
			for k2: int in 3:
				b.bx(-hx, 0.42, -0.22 + k2 * 0.1, hx, 0.45, -0.14 + k2 * 0.1)   # seat slats
			for k2: int in 3:
				b.bx(-hx, 0.5 + k2 * 0.1, -hz + 0.02, hx, 0.58 + k2 * 0.1, -hz + 0.05)   # back slats
			b.col = C_DARK_METAL
			for sx: float in [-1.0, 1.0]:
				b.bx(sx * (hx - 0.1), 0.0, -0.22, sx * (hx - 0.14), 0.42, 0.14)
				b.bx(sx * (hx - 0.1), 0.0, -hz, sx * (hx - 0.14), N.y, -hz + 0.05)
				b.bx(sx * (hx - 0.1), 0.62, -hz, sx * (hx - 0.14), 0.66, 0.1)    # arm
		"picnic_table":
			b.col = C_BASE
			for k2: int in 5:
				b.bx(-hx, 0.71, -0.4 + k2 * 0.16, hx, 0.75, -0.26 + k2 * 0.16)   # top
			for sz: float in [-1.0, 1.0]:
				b.bx(-hx, 0.42, sz * 0.5, hx, 0.45, sz * hz)                     # benches
			b.col = Color(0.8, 0.8, 0.8, 1.0)
			for sx: float in [-1.0, 1.0]:
				b.bx(sx * (hx - 0.25), 0.36, -hz + 0.02, sx * (hx - 0.3), 0.42, hz - 0.02)   # cross bearer
				b.bx(sx * (hx - 0.25), 0.0, -0.1, sx * (hx - 0.3), 0.71, 0.1)
				b.bx(sx * (hx - 0.25), 0.0, -hz + 0.05, sx * (hx - 0.3), 0.36, -hz + 0.15)
				b.bx(sx * (hx - 0.25), 0.0, hz - 0.15, sx * (hx - 0.3), 0.36, hz - 0.05)
		"traffic_cone":
			b.col = C_RUBBER
			b.bx(-hx, 0.0, -hz, hx, 0.03, hz)
			b.col = Color(0.9, 0.3, 0.03, 0.75)
			b.cyl(Vector3.ZERO, 1, 0.03, 0.2, 0.13, 0.1, 14, false)
			b.col = Color(0.9, 0.9, 0.9, 0.75)
			b.cyl(Vector3.ZERO, 1, 0.2, 0.3, 0.1, 0.075, 14, false)
			b.col = Color(0.9, 0.3, 0.03, 0.75)
			b.cyl(Vector3.ZERO, 1, 0.3, 0.5, 0.075, 0.025, 14, true)
		"bicycle":
			var r: float = 0.33
			b.col = C_RUBBER
			b.ring(Vector3(-0.53, r + 0.01, 0), 2, r - 0.02, 0.02, 20, 5)
			b.ring(Vector3(0.53, r + 0.01, 0), 2, r - 0.02, 0.02, 20, 5)
			var fc := Color(0.55, 0.06, 0.05, 0.25)
			b.col = fc
			_tube(b, Vector3(-0.53, r, 0), Vector3(-0.08, r - 0.02, 0), 0.015)   # chain stay
			_tube(b, Vector3(-0.53, r, 0), Vector3(-0.15, 0.82, 0), 0.015)       # seat stay
			_tube(b, Vector3(-0.08, r - 0.02, 0), Vector3(-0.15, 0.82, 0), 0.02)  # seat tube
			_tube(b, Vector3(-0.08, r - 0.02, 0), Vector3(0.38, 0.78, 0), 0.022)  # down tube
			_tube(b, Vector3(-0.15, 0.8, 0), Vector3(0.38, 0.82, 0), 0.02)        # top tube
			_tube(b, Vector3(0.38, 0.76, 0), Vector3(0.53, r, 0), 0.016)          # fork
			b.col = C_STEEL
			_tube(b, Vector3(0.38, 0.82, 0), Vector3(0.36, 0.96, 0), 0.014)       # stem
			b.bx(0.34, 0.95, -0.28, 0.38, 0.98, 0.28)                             # handlebar
			_tube(b, Vector3(-0.15, 0.82, 0), Vector3(-0.17, 0.92, 0), 0.012)
			b.col = C_RUBBER
			b.bx(-0.28, 0.92, -0.06, -0.08, 0.96, 0.06)                           # saddle
			b.bx(0.34, 0.95, -0.3, 0.38, 0.98, -0.2)
			b.bx(0.34, 0.95, 0.2, 0.38, 0.98, 0.3)
			b.col = C_STEEL
			b.cyl(Vector3(-0.08, r - 0.02, 0), 2, -0.05, 0.05, 0.08, 0.08, 12)  # chainring
		"watering_can":
			var g := Color(0.15, 0.4, 0.2, 0.75)
			b.col = g
			b.cyl(Vector3(-0.05, 0, 0), 1, 0.0, 0.22, 0.085, 0.085, 14)
			_tube(b, Vector3(0.02, 0.06, 0), Vector3(0.2, 0.25, 0), 0.015)       # spout
			b.col = Color(0.12, 0.33, 0.17, 0.75)
			b.bx(-0.16, 0.22, -0.015, 0.06, 0.28, 0.015)                         # handle
			b.cyl(Vector3(0, 0.25, 0), 0, 0.19, 0.225, 0.03, 0.03, 10)           # rose
		"litter_bin":
			b.col = Color(0.08, 0.18, 0.12, 0.25)
			b.cyl(Vector3.ZERO, 1, 0.0, 0.05, 0.2, 0.2, 18)
			b.cyl(Vector3.ZERO, 1, 0.05, 0.82, 0.23, 0.25, 18, false)
			b.col = Color(0.1, 0.22, 0.14, 0.25)
			_sphere_cap(b, Vector3(0, 0.82, 0), Vector3(0.25, 0.08, 0.25))
			b.col = C_GLOSS
			b.bx(-0.12, 0.7, 0.2, 0.12, 0.8, 0.25)                              # slot
		"wheelbarrow":
			b.col = Color(0.12, 0.35, 0.55, 0.25)
			_taper_box(b, Vector3(-0.35, 0.3, -0.18), Vector3(0.3, 0.3, 0.18), Vector3(-0.5, 0.62, -0.29), Vector3(0.42, 0.62, 0.29))
			b.col = Color(0.2, 0.17, 0.13, 0.75)
			b.bx(-0.48, 0.61, -0.29, 0.42, 0.65, -0.26)
			b.bx(-0.48, 0.61, 0.26, 0.42, 0.65, 0.29)
			b.col = C_DARK_METAL
			_tube(b, Vector3(-hx + 0.02, 0.55, -0.22), Vector3(0.45, 0.2, -0.12), 0.015)    # handles / frame
			_tube(b, Vector3(-hx + 0.02, 0.55, 0.22), Vector3(0.45, 0.2, 0.12), 0.015)
			_tube(b, Vector3(-0.3, 0.3, -0.18), Vector3(-0.32, 0.016, -0.2), 0.015)   # legs
			_tube(b, Vector3(-0.3, 0.3, 0.18), Vector3(-0.32, 0.016, 0.2), 0.015)
			b.col = C_RUBBER
			b.cyl(Vector3(0.52, 0.18, 0), 2, -0.05, 0.05, 0.18, 0.18, 16)
			b.col = C_STEEL
			b.cyl(Vector3(0.52, 0.18, 0), 2, -0.12, 0.12, 0.015, 0.015, 6)
		"lawn_mower":
			b.col = Color(0.75, 0.12, 0.08, 0.75)
			b.bx(-0.25, 0.08, 0.05, 0.25, 0.3, hz - 0.02)                       # deck
			b.col = C_DARK_METAL
			b.bx(-0.15, 0.3, 0.2, 0.15, 0.42, 0.5)                              # engine
			b.col = C_RUBBER
			for sx: float in [-1.0, 1.0]:
				for zz: float in [0.15, 0.6]:
					b.cyl(Vector3(0, 0.09, zz), 0, sx * 0.24, sx * 0.275, 0.09, 0.09, 12)
			b.col = C_DARK_METAL
			_tube(b, Vector3(-0.2, 0.3, 0.1), Vector3(-0.22, 0.98, -hz + 0.05), 0.014)  # handle
			_tube(b, Vector3(0.2, 0.3, 0.1), Vector3(0.22, 0.98, -hz + 0.05), 0.014)
			b.col = C_RUBBER
			b.bx(-0.24, 0.96, -hz + 0.02, 0.24, 1.0, -hz + 0.07)
		"kennel":
			b.col = C_BASE
			b.bx(-hx, 0.0, -hz, hx, 0.05, hz)                                    # floor
			b.bx(-hx, 0.05, -hz, hx, 0.6, -hz + 0.03)                            # back
			b.bx(-hx, 0.05, -hz + 0.03, -hx + 0.03, 0.6, hz)
			b.bx(hx - 0.03, 0.05, -hz + 0.03, hx, 0.6, hz)
			b.bx(-hx + 0.03, 0.05, hz - 0.03, -0.18, 0.6, hz)                    # front around the opening
			b.bx(0.18, 0.05, hz - 0.03, hx - 0.03, 0.6, hz)
			b.bx(-0.18, 0.45, hz - 0.03, 0.18, 0.6, hz)
			b.col = Color(0.55, 0.2, 0.12, 0.75)
			# gable roof: two slabs
			var ridge := 0.87
			_slab(b, Vector3(0, ridge, -hz), Vector3(-hx + 0.04, 0.58, -hz), Vector3(0, ridge, hz), 0.03)
			_slab(b, Vector3(0, ridge, -hz), Vector3(hx - 0.04, 0.58, -hz), Vector3(0, ridge, hz), 0.03)
			b.col = C_BASE
			b.tri(Vector3(-hx + 0.03, 0.6, hz - 0.015), Vector3(hx - 0.03, 0.6, hz - 0.015), Vector3(0, 0.88, hz - 0.015), Vector3.BACK)
			b.tri(Vector3(-hx + 0.03, 0.6, -hz + 0.015), Vector3(hx - 0.03, 0.6, -hz + 0.015), Vector3(0, 0.88, -hz + 0.015), Vector3.FORWARD)
		_:
			b.col = C_BASE
			b.bx(-hx, 0.0, -hz, hx, N.y, hz)


## Box whose bottom rectangle (lo0..hi0) and top rectangle (lo1..hi1) differ (tapered bins, tubs).
static func _taper_box(b: BuildingShapes.Builder, lo0: Vector3, hi0: Vector3, lo1: Vector3, hi1: Vector3) -> void:
	var p: Array[Vector3] = [
		Vector3(lo0.x, lo0.y, lo0.z), Vector3(hi0.x, lo0.y, lo0.z), Vector3(hi0.x, lo0.y, hi0.z), Vector3(lo0.x, lo0.y, hi0.z),
		Vector3(lo1.x, lo1.y, lo1.z), Vector3(hi1.x, lo1.y, lo1.z), Vector3(hi1.x, lo1.y, hi1.z), Vector3(lo1.x, lo1.y, hi1.z),
	]
	b.quad(p[0], p[1], p[2], p[3], Vector3.DOWN)
	b.quad(p[4], p[5], p[6], p[7], Vector3.UP)
	var faces: Array = [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]
	var ctr: Vector3 = (lo0 + hi0 + lo1 + hi1) * 0.25
	for f: Array in faces:
		var a: Vector3 = p[f[0]]
		var bb: Vector3 = p[f[1]]
		var cc: Vector3 = p[f[2]]
		var nn: Vector3 = (bb - a).cross(cc - a).normalized()
		if nn.dot((a + cc) * 0.5 - ctr) < 0.0:
			nn = -nn
		b.quad(a, bb, cc, p[f[3]], nn)


## Slab of thickness [param t] on the parallelogram a, b, c (+ b + c - a).
static func _slab(b: BuildingShapes.Builder, a: Vector3, bb: Vector3, cc: Vector3, t: float) -> void:
	var d: Vector3 = bb + cc - a
	var nn: Vector3 = (bb - a).cross(cc - a).normalized()
	if nn.y < 0.0:
		nn = -nn
	var o: Vector3 = nn * t
	b.quad(a + o, bb + o, d + o, cc + o, nn)
	b.quad(a, bb, d, cc, -nn)
	b.quad(bb, d, d + o, bb + o, (bb - a).normalized())


## Thin cylinder between two points (frames, handles).
static func _tube(b: BuildingShapes.Builder, a: Vector3, c: Vector3, r: float, seg: int = 6) -> void:
	var ax: Vector3 = (c - a)
	var len: float = ax.length()
	if len < 1e-5:
		return
	var z: Vector3 = ax / len
	var x: Vector3 = z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT).normalized()
	var y: Vector3 = z.cross(x)
	for k: int in seg:
		var t0: float = TAU * k / seg
		var t1: float = TAU * (k + 1) / seg
		var n0: Vector3 = x * cos(t0) + y * sin(t0)
		var n1: Vector3 = x * cos(t1) + y * sin(t1)
		var face: Vector3 = (n0 + n1).normalized()
		b._tri_n(a + n0 * r, a + n1 * r, c + n1 * r, face, n0, n1, n1)
		b._tri_n(a + n0 * r, c + n1 * r, c + n0 * r, face, n0, n1, n0)


static func _sphere(b: BuildingShapes.Builder, ctr: Vector3, r: float, seg: int, rings: int) -> void:
	_ellipsoid(b, ctr, Vector3(r, r, r), seg, rings, 0.0)


## Upper half ellipsoid (lids, domes) sitting on [param ctr].
static func _sphere_cap(b: BuildingShapes.Builder, ctr: Vector3, radii: Vector3) -> void:
	_ellipsoid(b, ctr, radii, 14, 4, 0.5)


static func _ellipsoid(b: BuildingShapes.Builder, ctr: Vector3, radii: Vector3, seg: int, rings: int, from: float) -> void:
	for r: int in rings:
		var v0: float = lerpf(from, 1.0, float(r) / rings)
		var v1: float = lerpf(from, 1.0, float(r + 1) / rings)
		var a0: float = PI * v0 - PI * 0.5   # latitude
		var a1: float = PI * v1 - PI * 0.5
		for k: int in seg:
			var t0: float = TAU * k / seg
			var t1: float = TAU * (k + 1) / seg
			var u00 := Vector3(cos(a0) * cos(t0), sin(a0), cos(a0) * sin(t0))
			var u10 := Vector3(cos(a0) * cos(t1), sin(a0), cos(a0) * sin(t1))
			var u11 := Vector3(cos(a1) * cos(t1), sin(a1), cos(a1) * sin(t1))
			var u01 := Vector3(cos(a1) * cos(t0), sin(a1), cos(a1) * sin(t0))
			var face: Vector3 = (u00 + u10 + u11 + u01).normalized()
			b._tri_n(ctr + u00 * radii, ctr + u10 * radii, ctr + u11 * radii, face / radii, u00 / radii, u10 / radii, u11 / radii)
			b._tri_n(ctr + u00 * radii, ctr + u11 * radii, ctr + u01 * radii, face / radii, u00 / radii, u11 / radii, u01 / radii)


# --- tabletop assemblies --------------------------------------------------------------

## Monitor facing the desk chair, raised keyboard rows, mouse and a file.
static func _workstation(b: BuildingShapes.Builder) -> void:
	b.set_metric(TABLETOP_SIZES[0])
	b.col = C_DARK_METAL
	b.bx(-0.12, 0, -0.227, 0.12, 0.018, -0.064)
	b.bx(-0.034, 0.01, -0.19, 0.034, 0.24, -0.15)
	b.col = C_RUBBER
	b.bx(-0.27, 0.115, -0.153, 0.27, 0.44, -0.115)
	b.bx(-0.213, 0, 0.06, 0.21, 0.018, 0.209)
	b.bx(0.274, 0, 0.115, 0.34, 0.027, 0.16)
	for z: float in [0.115, 0.16]:
		b.cyl(Vector3(0.307, 0, z), 1, 0, 0.026, 0.033, 0.031, 10)
	b.col = C_GLOSS
	b.bx(-0.258, 0.136, -0.116, 0.258, 0.428, -0.111)
	b.col = C_SHADOW
	for k: int in 5:
		var z: float = 0.066 + k * 0.028
		b.bx(-0.202, 0.017, z, 0.102, 0.024, z + 0.023)
		b.bx(0.116, 0.017, z, 0.2, 0.024, z + 0.023)
	# Narrow dark gaps divide the keys with two triangles per column.
	b.col = C_GLOSS
	for i: int in range(1, 19):
		var x: float = -0.2 + i * 0.021
		var end: float = 0.173 if absf(x + 0.043) < 0.066 else 0.201
		b.quad(Vector3(x, 0.0245, 0.066), Vector3(x + 0.003, 0.0245, 0.066), Vector3(x + 0.003, 0.0245, end), Vector3(x, 0.0245, end), Vector3.UP)
	b.col = Color(0.12, 0.21, 0.28, 0.75)
	b.bx(-0.47, 0, -0.095, -0.238, 0.007, 0.224)
	b.col = C_SHEET
	b.bx(-0.455, 0.007, -0.078, -0.245, 0.016, 0.219)
	b.col = C_CHROME
	b.bx(-0.39, 0.016, -0.086, -0.31, 0.021, -0.063)
	b.col = C_WORKTOP
	for k: int in 8:
		var z: float = -0.052 + k * 0.015
		var x: float = -0.28 - (k * 7 % 5) * 0.013
		b.quad(Vector3(-0.44, 0.0165, z), Vector3(x, 0.0165, z), Vector3(x, 0.0165, z + 0.005), Vector3(-0.44, 0.0165, z + 0.005), Vector3.UP)
	_mug(b, Vector3(0.392, 0, -0.1), 1.0)


## Two place settings opposite one another, or books and a mug.
static func _tableware(b: BuildingShapes.Builder, shape: int) -> void:
	b.set_metric(TABLETOP_SIZES[shape - WORKSTATION])
	if shape == READING:
		for i: int in 2:
			var x: float = -0.28 + i * 0.028
			var y: float = i * 0.031
			b.col = C_WOOD_DARK if i == 0 else Color(0.033, 0.12, 0.15, 0.75)
			b.bx(x, y, -0.14, x + 0.22, y + 0.031, 0.144)
			b.col = C_SHEET
			b.bx(x + 0.006, y + 0.004, -0.14, x + 0.221, y + 0.027, 0.145)
	for side: float in [-1.0, 1.0]:
		if shape == READING and side < 0.0:
			continue
		if shape == PLACE_SETTINGS:
			var plate := Vector3(-0.06 * side, 0, 0.166 * side)
			b.col = C_WHITE
			b.cyl(plate, 1, 0, 0.022, 0.084, 0.118, 24, false)
			_dish(b, plate, 0.118, 0.084, 0.022, 0.008, C_CREAM)
			b.col = C_STEEL
			b.bx(0.08 * side, 0, plate.z - 0.075, 0.09 * side, 0.006, plate.z + 0.075)
			b.cyl(Vector3(0.085 * side, 0, plate.z - 0.074 * side), 1, 0.002, 0.009, 0.01, 0.017, 10)
		_mug(b, Vector3(0.196 * side, 0, 0.066 * side), side)


## Inside of the rim down to the plate well or coffee surface.
static func _dish(b: BuildingShapes.Builder, centre: Vector3, radius: float, inner: float, lip: float, base: float, fill: Color) -> void:
	for k: int in 24:
		var a: float = TAU * k / 24.0
		var p := Vector3(cos(a), 0, sin(a))
		var q := Vector3(cos(a + TAU / 24.0), 0, sin(a + TAU / 24.0))
		var normal: Vector3 = (Vector3.UP * (radius - inner) - (p + q) * (0.5 * (lip - base))).normalized()
		var top: Vector3 = centre + Vector3.UP * lip
		var bottom: Vector3 = centre + Vector3.UP * base
		b.quad(top + p * radius, top + q * radius, bottom + q * inner, bottom + p * inner, normal)
		b.col = fill
		b.tri(bottom, bottom + q * inner, bottom + p * inner, Vector3.UP)
		b.col = C_WHITE


static func _mug(b: BuildingShapes.Builder, cup: Vector3, side: float) -> void:
	b.col = C_WHITE
	b.cyl(cup, 1, 0, 0.097, 0.036, 0.043, 24, false)
	b.ring(cup + Vector3(side * 0.045, 0.055, 0), 2, 0.026, 0.0055, 10, 4)
	_dish(b, cup, 0.043, 0.038, 0.097, 0.086, Color(0.052, 0.022, 0.01, 0.75))
