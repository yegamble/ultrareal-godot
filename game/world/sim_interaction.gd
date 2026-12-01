class_name SimInteraction
extends WorldInteraction
## WorldInteraction on the real core: tool intents become ReportEvents
## (batched by SimClient, one frame per physics tick) and immediate local
## reactions (hidden component, fragments, removed body). Grab / push / throw
## act on the Jolt bodies directly; their outcome is reported by PropSystem.

var world: SimWorld
var last_result: String = ""


func _init(w: SimWorld) -> void:
	world = w


func place_kind_names() -> PackedStringArray:
	return world.props.kind_names()


func terrain_edit(pos: Vector3, radius: float, delta: float) -> void:
	var w: PackedFloat64Array = world.local_to_world(pos)
	world.client.events.terrain_edit(w[0], w[1], w[2], radius, delta)
	last_result = "terrain_edit"


func destroy(hit: Dictionary, impulse: Vector3) -> void:
	var col: Object = hit.get("collider")
	var point: Vector3 = hit.get("position", Vector3.ZERO)
	last_result = ""
	if col == world.buildings:
		last_result = world.buildings.strike(hit, impulse)
		return
	if col is SimBody:
		var b := col as SimBody
		b.sleeping = false
		b.apply_impulse(impulse.limit_length(b.mass * 30.0), point - b.global_position)
		last_result = "impulse"
		return
	if col is RigidBody3D:
		(col as RigidBody3D).apply_impulse(impulse, point - (col as RigidBody3D).global_position)
		return
	if _destroy_vegetation(hit.get("rid", RID()), int(hit.get("shape", 0))):
		last_result = "vegetation"


func _destroy_vegetation(rid: RID, shape: int) -> bool:
	var veg: Dictionary = world.vegetation.lookup_hit(rid, shape)
	if veg.is_empty():
		return false
	world.vegetation.destroy_instance(veg["cx"], veg["cz"], veg["index"])
	world.client.events.vegetation_destroyed(veg["cx"], veg["cz"], veg["index"])
	return true


func place_object(kind: int, xform: Transform3D) -> void:
	if world.props.kinds.is_empty():
		return
	world.props.spawn_new(clampi(kind, 0, world.props.kinds.size() - 1), xform)
	last_result = "spawned"


func remove_object(collider: Object, rid: RID, shape: int) -> void:
	if collider is SimBody and (collider as SimBody).role == SimBody.Role.PROP:
		world.props.remove((collider as SimBody).entity_id)
		last_result = "removed"
		return
	if _destroy_vegetation(rid, shape):
		last_result = "vegetation"


## Interact (F): opens / closes the door under the crosshair.
func interact(hit: Dictionary) -> bool:
	if hit.get("collider") == world.buildings:
		return world.buildings.toggle_door(hit)
	return false


## Inspect: a person on the ray in front of the first solid hit (needs
## SimWorld.people), else the building component / debris / prop / plant /
## terrain that was hit.
func describe(hit: Dictionary, from: Vector3, to: Vector3) -> Dictionary:
	var people: Variant = world.get("people")
	if people != null and (people as Object).has_method("pick"):
		var end: Vector3 = hit.get("position", to) if not hit.is_empty() else to
		var pid: int = int((people as Object).call("pick", from, end))
		if pid != 0:
			var d: Dictionary = (people as Object).call("describe", pid)
			if not d.is_empty():
				if not d.has("id"):
					d["id"] = pid
				return InspectFormat.person(d)
	if hit.is_empty():
		return {}
	var col: Object = hit.get("collider")
	if col == world.buildings:
		var h: Dictionary = world.buildings.lookup(hit.get("rid", RID()), int(hit.get("shape", -1)))
		if not h.is_empty():
			return InspectFormat.component(h["building"], int(h["component"]), world.materials)
	if col is SimBody:
		var sb := col as SimBody
		if sb.role == SimBody.Role.DEBRIS:
			var b: SimBuilding = world.buildings.get_building(sb.entity_id)
			if b != null and sb.component >= 0 and sb.component < b.count():
				return InspectFormat.component(b, sb.component, world.materials)
		if sb.role == SimBody.Role.PROP:
			var names: PackedStringArray = world.props.kind_names()
			var lines := PackedStringArray()
			lines.append("object %d" % sb.entity_id)
			lines.append("material: %s" % InspectFormat.material_name(sb.material_id, world.materials).replace("_", " "))
			lines.append("mass: %s" % InspectFormat.mass_text(sb.mass))
			return {"title": names[sb.prop_kind].replace("_", " ").capitalize() if sb.prop_kind >= 0 and sb.prop_kind < names.size() else "Object", "lines": lines, "kind": "prop"}
		return {"title": "Fragment", "lines": PackedStringArray(["mass: %s" % InspectFormat.mass_text(sb.mass)]), "kind": "fragment"}
	var veg: Dictionary = world.vegetation.lookup_hit(hit.get("rid", RID()), int(hit.get("shape", 0)))
	if not veg.is_empty():
		return {"title": "Tree", "lines": PackedStringArray(["chunk %d, %d   plant %d" % [veg["cx"], veg["cz"], veg["index"]]]), "kind": "plant"}
	var p: Vector3 = hit.get("position", Vector3.ZERO)
	var k: Vector2i = world.chunk_of_local(p)
	var t: TerrainChunkData = world.terrain.get_chunk_data(k.x, k.y)
	if t != null:
		var wp: PackedFloat64Array = world.local_to_world(p)
		return InspectFormat.surface(t.aux_at_local(float(wp[0] - k.x * 64.0), float(wp[2] - k.y * 64.0)), wp[1])
	return super.describe(hit, from, to)


## Water surface above / below [param pos] (Godot local Y): the WATER
## section's bilinear level (sea, lakes, rivers), else the chunk's TERRAIN
## water level; NaN when dry.
func water_height_at(pos: Vector3) -> float:
	if world.water != null and world.water.chunk_count() > 0:
		var l: float = world.water.level_at(pos)
		if not is_nan(l):
			return l
	var k: Vector2i = world.chunk_of_local(pos)
	var d: TerrainChunkData = world.terrain.get_chunk_data(k.x, k.y)
	if d == null or is_nan(d.water_level):
		return NAN
	return d.water_level - world.origin.y
