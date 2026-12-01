class_name TerrainBrushTool
extends PlayerTool
## Terrain raise (LMB) / lower (RMB) brush. While held it emits edits at a
## fixed rate (protocol TerrainEdit: position, radius, delta) and shows a ring
## marker at the aimed point. Modifier + wheel changes the radius.

signal terrain_edit_requested(position: Vector3, radius: float, delta: float)

var reach: float = 60.0
var radius: float = 3.0
var rate_m_per_s: float = 1.2
var interval: float = 0.1
var terrain_mask: int = 1

var _dir: int = 0
var _accum: float = 0.0
var marker: MeshInstance3D


func _init() -> void:
	tool_name = "Terrain"
	description = "LMB raise, RMB lower, Alt+wheel radius"


func activated() -> void:
	if marker == null and belt != null:
		marker = MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.96
		torus.outer_radius = 1.0
		marker.mesh = torus
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.85, 0.3)
		m.no_depth_test = true
		marker.material_override = m
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker.top_level = true
		belt.add_child(marker)
	if marker != null:
		marker.visible = true


func deactivated() -> void:
	_dir = 0
	if marker != null:
		marker.visible = false


func primary(pressed: bool) -> void:
	_dir = 1 if pressed else (0 if _dir == 1 else _dir)
	if pressed:
		_accum = interval


func secondary(pressed: bool) -> void:
	_dir = -1 if pressed else (0 if _dir == -1 else _dir)
	if pressed:
		_accum = interval


func adjust(steps: int) -> void:
	radius = clampf(radius + steps * 0.5, 0.5, 20.0)


func frame_step(_delta: float) -> void:
	if marker == null:
		return
	var hit: Dictionary = ray(reach, terrain_mask)
	marker.visible = not hit.is_empty()
	if not hit.is_empty():
		marker.global_transform = Transform3D(Basis.from_scale(Vector3(radius, 1.0, radius)), hit["position"] + Vector3(0, 0.05, 0))


func physics_step(delta: float) -> void:
	if _dir == 0:
		return
	_accum += delta
	if _accum < interval:
		return
	var dt: float = _accum
	_accum = 0.0
	var hit: Dictionary = ray(reach, terrain_mask)
	if hit.is_empty():
		return
	var d: float = float(_dir) * rate_m_per_s * dt
	var p: Vector3 = hit["position"]
	terrain_edit_requested.emit(p, radius, d)
	used.emit(&"terrain_edit_requested", {"position": p, "radius": radius, "delta": d})
	if world != null:
		world.terrain_edit(p, radius, d)


func status() -> String:
	return "%s  (r = %.1f m)" % [description, radius]
