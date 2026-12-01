class_name SandboxProps
extends RefCounted
## Physics test props for the sandbox: rigid bodies whose masses come from real
## densities (kg/m^3) and dimensions (m), with per-material friction/bounce.
## The core will supply its own material table in WorldInfo; values here are
## typical engineering references.

const MATS: Dictionary = {
	"timber": {"density": 500.0, "friction": 0.6, "bounce": 0.1, "mat": MaterialLibrary.Mat.TIMBER},
	"concrete": {"density": 2400.0, "friction": 0.8, "bounce": 0.02, "mat": MaterialLibrary.Mat.CONCRETE},
	"brick": {"density": 1900.0, "friction": 0.75, "bounce": 0.05, "mat": MaterialLibrary.Mat.BRICK_MASONRY},
	"steel": {"density": 7850.0, "friction": 0.45, "bounce": 0.15, "mat": MaterialLibrary.Mat.STEEL},
	"glass": {"density": 2500.0, "friction": 0.35, "bounce": 0.1, "mat": MaterialLibrary.Mat.GLASS},
	"metal_sheet": {"density": 7850.0, "friction": 0.4, "bounce": 0.1, "mat": MaterialLibrary.Mat.METAL_SHEET},
	"stone": {"density": 2600.0, "friction": 0.7, "bounce": 0.05, "mat": MaterialLibrary.Mat.STONE},
	"rubber": {"density": 30.0, "friction": 0.9, "bounce": 0.75, "mat": MaterialLibrary.Mat.FABRIC},
}

## Placeable kinds for the place tool: name -> [material, size(Vector3) or radius(float)].
const PLACE_KINDS: Array = [
	["timber crate", "timber", Vector3(0.6, 0.6, 0.6)],
	["concrete block", "concrete", Vector3(0.4, 0.2, 0.2)],
	["brick", "brick", Vector3(0.215, 0.065, 0.1025)],
	["steel ball", "steel", 0.1],
	["stone slab", "stone", Vector3(1.0, 0.15, 0.6)],
	["rubber ball", "rubber", 0.25],
]

static var _shapes: Dictionary = {}


static func make_box(mat_name: String, size: Vector3) -> RigidBody3D:
	var m: Dictionary = MATS[mat_name]
	var body := RigidBody3D.new()
	body.name = "%s_box" % mat_name
	body.mass = float(m["density"]) * size.x * size.y * size.z
	var pm := PhysicsMaterial.new()
	pm.friction = m["friction"]
	pm.bounce = m["bounce"]
	body.physics_material_override = pm
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = MaterialLibrary.building_material(int(m["mat"]))
	mi.set_instance_shader_parameter("mesh_size", size)
	body.add_child(mi)
	body.continuous_cd = minf(size.x, minf(size.y, size.z)) < 0.15
	body.set_meta("kind_spec", [mat_name, size])
	body.set_meta("material", mat_name)
	body.set_meta("prop", true)
	return body


static func make_ball(mat_name: String, radius: float) -> RigidBody3D:
	var m: Dictionary = MATS[mat_name]
	var body := RigidBody3D.new()
	body.name = "%s_ball" % mat_name
	var volume: float = 4.0 / 3.0 * PI * pow(radius, 3.0)
	# Rubber "ball" is an inflated shell: its density value is already the effective one.
	body.mass = float(m["density"]) * volume
	var pm := PhysicsMaterial.new()
	pm.friction = m["friction"]
	pm.bounce = m["bounce"]
	body.physics_material_override = pm
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = radius
	cs.shape = sh
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	mi.mesh = sm
	if mat_name == "rubber":
		var rm := StandardMaterial3D.new()
		rm.albedo_color = Color(0.7, 0.12, 0.08)
		rm.roughness = 0.6
		mi.material_override = rm
	else:
		mi.material_override = MaterialLibrary.building_material(int(m["mat"]))
	body.add_child(mi)
	body.continuous_cd = radius < 0.15
	body.set_meta("kind_spec", [mat_name, radius])
	body.set_meta("material", mat_name)
	body.set_meta("prop", true)
	return body


## Recreates a prop from its saved kind_spec ([material, size Vector3 | radius float]).
static func from_spec(spec: Array) -> RigidBody3D:
	if spec[1] is Vector3:
		return make_box(spec[0], spec[1])
	return make_ball(spec[0], float(spec[1]))


static func make_kind(kind: int) -> RigidBody3D:
	var k: Array = PLACE_KINDS[clampi(kind, 0, PLACE_KINDS.size() - 1)]
	if k[2] is float:
		return make_ball(k[1], k[2])
	return make_box(k[1], k[2])


## Lays out the physics test area around [param at] (local space, xz used).
## [param ground] = Callable(x, z) -> terrain height; every group is placed on
## the highest ground under its footprint so nothing starts inside the terrain.
static func spawn_test_area(parent: Node3D, at: Vector3, ground: Callable) -> void:
	var g := func(dx: float, dz: float, half_w: float) -> Vector3:
		var x: float = at.x + dx
		var z: float = at.z + dz
		var h: float = -INF
		for o: Vector2 in [Vector2.ZERO, Vector2(half_w, half_w), Vector2(-half_w, half_w), Vector2(half_w, -half_w), Vector2(-half_w, -half_w)]:
			h = maxf(h, float(ground.call(x + o.x, z + o.y)))
		return Vector3(x, h + 0.01, z)
	# Stack of timber crates (stability test).
	for i: int in 5:
		var b := make_box("timber", Vector3(0.6, 0.6, 0.6))
		b.position = g.call(-4.0, 0.0, 0.6) + Vector3(0.0, 0.3 + i * 0.6, 0.0)
		parent.add_child(b)
	# Pyramid of concrete blocks.
	var pyr: Vector3 = g.call(-0.4, 0.0, 1.0)
	for layer: int in 4:
		for i: int in 4 - layer:
			var b := make_box("concrete", Vector3(0.4, 0.2, 0.2))
			b.position = pyr + Vector3(-0.6 + i * 0.42 + layer * 0.21, 0.1 + layer * 0.2, 0.0)
			parent.add_child(b)
	# Brick wall (dry-stacked, running bond).
	var wall_base: Vector3 = g.call(2.9, 0.0, 1.0)
	for course: int in 8:
		for i: int in 8:
			var off: float = 0.11 if course % 2 == 1 else 0.0
			var b := make_box("brick", Vector3(0.215, 0.065, 0.1025))
			b.position = wall_base + Vector3(-0.9 + i * 0.225 + off, 0.0325 + course * 0.066, 0.0)
			parent.add_child(b)
	# Heavy and light objects side by side.
	var slab := make_box("stone", Vector3(1.0, 0.15, 0.6))
	var slab_base: Vector3 = g.call(0.5, 3.0, 0.6)
	slab.position = slab_base + Vector3(0.0, 0.075, 0.0)
	parent.add_child(slab)
	var plate := make_box("steel", Vector3(1.0, 0.02, 0.5))
	plate.position = slab_base + Vector3(0.0, 0.3, 0.0)
	parent.add_child(plate)
	for i: int in 3:
		var ball := make_ball("steel", 0.1)
		ball.position = g.call(-2.0 + i * 0.3, 3.0, 0.1) + Vector3(0.0, 0.1, 0.0)
		parent.add_child(ball)
	var rb := make_ball("rubber", 0.25)
	rb.position = g.call(-3.0, 3.5, 0.25) + Vector3(0.0, 0.25, 0.0)
	parent.add_child(rb)
	var glass := make_box("glass", Vector3(0.8, 0.6, 0.006))
	glass.position = g.call(3.5, 3.0, 0.4) + Vector3(0.0, 0.3, 0.0)
	parent.add_child(glass)
	var sheet := make_box("metal_sheet", Vector3(1.2, 0.004, 0.8))
	sheet.position = g.call(-1.0, 5.0, 0.6) + Vector3(0.0, 0.01, 0.0)
	parent.add_child(sheet)
	# A static concrete wall section to show building materials at scale.
	var wall := StaticBody3D.new()
	wall.name = "MaterialWall"
	parent.add_child(wall)
	var mats: Array[int] = [MaterialLibrary.Mat.BRICK_MASONRY, MaterialLibrary.Mat.CONCRETE, MaterialLibrary.Mat.PLASTER_PAINTED,
		MaterialLibrary.Mat.VINYL_SIDING, MaterialLibrary.Mat.TIMBER, MaterialLibrary.Mat.STONE, MaterialLibrary.Mat.METAL_SHEET,
		MaterialLibrary.Mat.ROOF_SHINGLE, MaterialLibrary.Mat.GLASS, MaterialLibrary.Mat.CERAMIC]
	for i: int in mats.size():
		var size := Vector3(2.0, 3.0, 0.25)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		mi.mesh = bm
		mi.scale = size
		mi.position = g.call(-9.0 + i * 2.05, -6.0, 1.0) + Vector3(0.0, 1.4, 0.0)
		mi.material_override = MaterialLibrary.building_material(mats[i])
		wall.add_child(mi)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		cs.position = mi.position
		wall.add_child(cs)
	# Roof sample: sloped shingle panel.
	var roof := MeshInstance3D.new()
	roof.mesh = BoxMesh.new()
	roof.scale = Vector3(4.0, 0.1, 3.0)
	roof.position = g.call(14.0, -5.0, 2.0) + Vector3(0.0, 1.4, 0.0)
	roof.rotation.x = deg_to_rad(30.0)
	roof.material_override = MaterialLibrary.building_material(MaterialLibrary.Mat.ROOF_SHINGLE)
	wall.add_child(roof)
