class_name SandboxInteraction
extends WorldInteraction
## PRESENTATION TEST implementation of the tool interface: applies tool intents
## locally so the tools are exercisable without the core. The sim client will
## implement the same interface by emitting ReportEvents instead.

var world: SandboxWorld
## Impulse (N*s) above which a prop breaks apart in this local stand-in.
var break_impulse: float = 1500.0
var messages: Array[String] = []


func _init(w: SandboxWorld) -> void:
	world = w


func place_kind_names() -> PackedStringArray:
	var out := PackedStringArray()
	for k: Array in SandboxProps.PLACE_KINDS:
		out.append(k[0])
	return out


func terrain_edit(pos: Vector3, radius: float, delta: float) -> void:
	world.apply_terrain_edit(pos, radius, delta)


func destroy(hit: Dictionary, impulse: Vector3) -> void:
	var col: Object = hit.get("collider")
	var point: Vector3 = hit.get("position", Vector3.ZERO)
	if col is RigidBody3D:
		var body := col as RigidBody3D
		if impulse.length() >= break_impulse and body.has_meta("kind_spec"):
			_break_apart(body, impulse)
		else:
			body.apply_impulse(impulse, point - body.global_position)
		return
	var veg: Dictionary = world.vegetation.lookup_hit(hit.get("rid", RID()), int(hit.get("shape", 0)))
	if not veg.is_empty():
		world.vegetation.destroy_instance(veg["cx"], veg["cz"], veg["index"])
		return
	messages.append("destroy: no local destructible at %s (building destruction is core-driven)" % str(point))


## Splits a box prop into 8 octant pieces (simple local stand-in for core debris).
func _break_apart(body: RigidBody3D, impulse: Vector3) -> void:
	var spec: Array = body.get_meta("kind_spec")
	if not spec[1] is Vector3:
		body.apply_central_impulse(impulse)
		return
	var size: Vector3 = spec[1]
	if size.length() < 0.12:
		body.apply_central_impulse(impulse)
		return
	var xf: Transform3D = body.global_transform
	var parent: Node = body.get_parent()
	var v: Vector3 = body.linear_velocity
	body.queue_free()
	var half: Vector3 = size * 0.5
	for i: int in 8:
		var o := Vector3((i & 1) - 0.5, ((i >> 1) & 1) - 0.5, ((i >> 2) & 1) - 0.5) * half
		var piece := SandboxProps.make_box(spec[0], half * 0.98)
		parent.add_child(piece)
		piece.global_transform = Transform3D(xf.basis, xf * o)
		piece.linear_velocity = v
		piece.apply_central_impulse(impulse / 8.0 + (xf.basis * o).normalized() * impulse.length() * 0.02)


func place_object(kind: int, xform: Transform3D) -> void:
	var b := SandboxProps.make_kind(kind)
	world.props_root.add_child(b)
	b.global_transform = xform


func remove_object(collider: Object, rid: RID, shape: int) -> void:
	if collider is Node and (collider as Node).has_meta("prop"):
		(collider as Node).queue_free()
		return
	var veg: Dictionary = world.vegetation.lookup_hit(rid, shape)
	if not veg.is_empty():
		world.vegetation.destroy_instance(veg["cx"], veg["cz"], veg["index"])


func water_height_at(pos: Vector3) -> float:
	var wx: float = pos.x + world.terrain.origin.x
	var wz: float = pos.z + world.terrain.origin.z
	var d: TerrainChunkData = world.terrain.get_chunk_data(floori(wx / TerrainChunkData.CHUNK_SIZE_M), floori(wz / TerrainChunkData.CHUNK_SIZE_M))
	if d == null or is_nan(d.water_level):
		return NAN
	return d.water_level - world.terrain.origin.y
