class_name WorldInteraction
extends RefCounted
## Interface the player tools call into. Tools never contain world logic: they
## raycast, then report intent here (and through their own signals).
##
## Implementations:
## - SandboxInteraction: local test behaviour (presentation test scene).
## - Next wave: the sim client, which turns these calls into ReportEvents
##   (TerrainEdit, ComponentDestroyed/Damaged, ObjectSpawned, ObjectRemoved,
##   VegetationDestroyed) per docs/PROTOCOL.md.


## Raise (delta > 0) or lower (delta < 0) terrain around [param pos] (local space).
func terrain_edit(_pos: Vector3, _radius: float, _delta: float) -> void:
	pass


## A destruction hit: [param hit] is the raycast result Dictionary
## (collider, collider_id, rid, shape, position, normal); [param impulse] in N*s.
func destroy(_hit: Dictionary, _impulse: Vector3) -> void:
	pass


## Spawn an object of [param kind] (index into [method place_kind_names]).
func place_object(_kind: int, _xform: Transform3D) -> void:
	pass


## Remove the object behind a collider (node or RID-only body).
func remove_object(_collider: Object, _rid: RID, _shape: int) -> void:
	pass


func place_kind_names() -> PackedStringArray:
	return PackedStringArray()


## Water surface height at a local position, NAN if no water (swimming hook).
func water_height_at(_pos: Vector3) -> float:
	return NAN
