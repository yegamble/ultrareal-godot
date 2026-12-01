class_name VegetationSpecies
extends RefCounted
## One vegetation species: generated LOD meshes, impostor, materials and the
## physical proxy used for near collision.

const FOLIAGE_SHADER: Shader = preload("res://materials/foliage.gdshader")

var id: int = 0
var name: String = ""
var kind: int = VegetationMeshGen.KIND_BROADLEAF
var lods: Array[ArrayMesh] = []     # index = LOD (0 full, 1 reduced)
var impostor: ArrayMesh             # crossed quads, null for grass
var impostor_material: ShaderMaterial
var bark_material: ShaderMaterial
var leaf_material: ShaderMaterial
var height: float = 10.0
var crown_radius: float = 4.0
var trunk_radius: float = 0.3
var trunk_height: float = 6.0
var collides: bool = true
var casts_shadow_far: bool = false
## Multiplies the per-instance scale (maps a core species' height_m onto this
## generated mesh; 1 for the built-in ids).
var size_factor: float = 1.0


static func create(species_id: int, species_name: String, kind: int, seed: int, bark_color: Color, leaf_a: Color, leaf_b: Color, leaf_tex: Texture2D, stiffness: float = 1.0) -> VegetationSpecies:
	var s := VegetationSpecies.new()
	s.id = species_id
	s.name = species_name
	s.kind = kind
	s.bark_material = _mat(0, bark_color, bark_color, null, stiffness)
	s.leaf_material = _mat(3 if kind == VegetationMeshGen.KIND_GRASS else 1, leaf_a, leaf_b, leaf_tex, stiffness)
	var lod_count: int = 1 if kind == VegetationMeshGen.KIND_GRASS else 2
	for lod: int in lod_count:
		var g: Dictionary = VegetationMeshGen.generate(kind, lod, seed)
		s.height = g["height"]
		s.trunk_radius = g["trunk_radius"]
		s.trunk_height = g["trunk_height"]
		var mesh := ArrayMesh.new()
		var bark: MeshAccum = g["bark"]
		var leaves: MeshAccum = g["leaves"]
		if not bark.is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bark.to_arrays())
			mesh.surface_set_material(mesh.get_surface_count() - 1, s.bark_material)
		if not leaves.is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, leaves.to_arrays())
			mesh.surface_set_material(mesh.get_surface_count() - 1, s.leaf_material)
		s.lods.append(mesh)
		if lod == 0:
			var aabb: AABB = mesh.get_aabb()
			s.crown_radius = maxf(aabb.size.x, aabb.size.z) * 0.5
	for m: ShaderMaterial in [s.bark_material, s.leaf_material]:
		m.set_shader_parameter("tree_height", s.height)
	s.collides = s.trunk_radius > 0.05
	if kind != VegetationMeshGen.KIND_GRASS:
		s.impostor_material = _mat(2, leaf_a, leaf_b, _fallback_impostor_tex(), stiffness)
		s.impostor_material.set_shader_parameter("tree_height", s.height)
		s.impostor_material.set_shader_parameter("base_color", Vector3(1, 1, 1))
		s.impostor_material.set_shader_parameter("alt_color", Vector3(1, 1, 1))
		s.impostor = _impostor_mesh(s.crown_radius * 1.08, s.height * 1.04, s.impostor_material)
	# Broadleaf trees and bushes follow the seasons (EnvSystem.seasons); conifers stay green.
	var seasonal: float = 1.0 if kind == VegetationMeshGen.KIND_BROADLEAF or kind == VegetationMeshGen.KIND_BUSH else 0.0
	s.leaf_material.set_shader_parameter("deciduous", seasonal)
	if s.impostor_material != null:
		s.impostor_material.set_shader_parameter("deciduous", seasonal)
	return s


## Shallow copy sharing meshes/materials under another id (core species table).
func alias(new_id: int, new_name: String, factor: float, trunk_r: float = -1.0) -> VegetationSpecies:
	var a := VegetationSpecies.new()
	a.id = new_id
	a.name = new_name
	a.kind = kind
	a.lods = lods
	a.impostor = impostor
	a.impostor_material = impostor_material
	a.bark_material = bark_material
	a.leaf_material = leaf_material
	a.height = height * factor
	a.crown_radius = crown_radius * factor
	a.trunk_radius = trunk_r / maxf(factor, 1e-3) if trunk_r > 0.0 else trunk_radius
	a.trunk_height = trunk_height
	a.collides = collides
	a.size_factor = factor
	return a


static func _mat(part: int, a: Color, b: Color, tex: Texture2D, stiffness: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FOLIAGE_SHADER
	m.set_shader_parameter("part", part)
	m.set_shader_parameter("base_color", Vector3(a.r, a.g, a.b))
	m.set_shader_parameter("alt_color", Vector3(b.r, b.g, b.b))
	m.set_shader_parameter("stiffness", stiffness)
	m.set_shader_parameter("detail_tex", NoiseLib.detail())
	m.set_shader_parameter("detail_nrm", NoiseLib.detail_normal())
	if tex != null:
		m.set_shader_parameter("albedo_tex", tex)
	return m


## Two crossed vertical quads; UVs map the baked side view.
static func _impostor_mesh(half_w: float, h: float, mat: Material) -> ArrayMesh:
	var acc := MeshAccum.new()
	for i: int in 2:
		var ax: Vector3 = Vector3.RIGHT if i == 0 else Vector3.BACK
		var n: Vector3 = (Vector3.UP * 0.45 + ax.cross(Vector3.UP) * 0.55).normalized()
		var c := Vector3(0.0, h * 0.5, 0.0)
		acc.add_card(c, ax * half_w, Vector3.UP * h * 0.5, n, Color(0.6, 0.3, float(i) * 0.5, 1.0))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, acc.to_arrays())
	mesh.surface_set_material(0, mat)
	return mesh


static var _fallback: ImageTexture


## Soft crown silhouette used until (or instead of) a baked impostor (headless).
static func _fallback_impostor_tex() -> ImageTexture:
	if _fallback == null:
		var s: int = 64
		var img := Image.create(s, s, true, Image.FORMAT_RGBA8)
		for y: int in s:
			for x: int in s:
				var u: float = (x + 0.5) / s * 2.0 - 1.0
				var v: float = (y + 0.5) / s
				var crown: float = 1.0 - Vector2(u / 0.9, (v - 0.4) / 0.42).length()
				var trunk: float = 1.0 if absf(u) < 0.05 and v > 0.7 else 0.0
				var a: float = 1.0 if crown > 0.0 or trunk > 0.0 else 0.0
				img.set_pixel(x, y, Color(0.18, 0.26, 0.1, a) if trunk == 0.0 else Color(0.25, 0.2, 0.15, a))
		img.generate_mipmaps()
		_fallback = ImageTexture.create_from_image(img)
	return _fallback


## Renders LOD0 from the side into a texture (unshaded albedo + alpha) and
## assigns it to the impostor material. Needs a rendering display (skipped headless).
func bake_impostor(tree: SceneTree, px: int = 256) -> void:
	if impostor == null or DisplayServer.get_name() == "headless":
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(px, px)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var mi := MeshInstance3D.new()
	mi.mesh = lods[0]
	# Bake the summer crown (the impostor shader applies the season itself).
	var seasonal: Variant = leaf_material.get_shader_parameter("deciduous")
	leaf_material.set_shader_parameter("deciduous", 0.0)
	vp.add_child(mi)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var half_w: float = crown_radius * 1.08
	var h: float = height * 1.04
	cam.size = h
	cam.position = Vector3(0.0, h * 0.5, 50.0)
	cam.near = 1.0
	cam.far = 100.0
	vp.add_child(cam)
	tree.root.add_child(vp)
	cam.make_current()
	# The quad is (2*half_w) x h but the capture is square: we keep a square
	# texture of side h and remap the impostor UVs to the centred slice.
	for i: int in 3:
		await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	leaf_material.set_shader_parameter("deciduous", seasonal)
	vp.queue_free()
	if img == null:
		return
	var crop_w: int = clampi(int(float(px) * (2.0 * half_w) / h), 4, px)
	var x0: int = (px - crop_w) / 2
	var cropped: Image = img.get_region(Rect2i(x0, 0, crop_w, px))
	cropped.convert(Image.FORMAT_RGBA8)
	cropped.fix_alpha_edges()
	cropped.generate_mipmaps()
	impostor_material.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(cropped))
