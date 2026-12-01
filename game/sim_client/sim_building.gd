class_name SimBuilding
extends RefCounted
## One BUILDINGS record. Components stay in wire layout (40-byte records):
## [member comp_bytes] for the four u8 fields and [member comp_f] (the same
## bytes as float32, 10 slots per component: slot 0 = the u8 fields, then
## px,py,pz, yaw, sx,sy,sz, health, mass_kg). Building-local frame: origin
## (world f64, footprint centre on the pad), rotated by [member yaw] about Y
## (Godot Basis(UP, yaw)).

const KIND_FOUNDATION: int = 0
const KIND_WALL: int = 1
const KIND_COLUMN: int = 2
const KIND_BEAM: int = 3
const KIND_FLOOR_SLAB: int = 4
const KIND_ROOF_PANEL: int = 5
const KIND_WINDOW_GLASS: int = 6
const KIND_DOOR: int = 7
const KIND_PARTITION: int = 8
const KIND_STAIR: int = 9
const KIND_FURNITURE: int = 10
const KIND_BED: int = 11
const KIND_TABLE: int = 12
const KIND_CHAIR: int = 13
const KIND_SOFA: int = 14
const KIND_ROOF_PITCHED: int = 15
const KIND_CABINET: int = 16
const KIND_FIXTURE: int = 17
const KIND_CHIMNEY: int = 18
const KIND_FENCE: int = 19
const KIND_WINDOW_FRAME: int = 20
const KIND_ELEVATOR_CAR: int = 21
const KIND_ROOF_HIP: int = 22

const FLAG_LOAD_BEARING: int = 1
const FLAG_INTERIOR: int = 2
const FLAG_OPENING_CHILD: int = 4
## Door left open (DoorState, persisted by the core).
const FLAG_DOOR_OPEN: int = 8

var id: int = 0
var ox: float = 0.0   # f64 world origin
var oy: float = 0.0
var oz: float = 0.0
var yaw: float = 0.0
var style: int = 0
var floors: int = 0
var flags: int = 0
var comp_bytes: PackedByteArray = PackedByteArray()
var comp_f: PackedFloat32Array = PackedFloat32Array()
## Current state per component (starts as the wire state; the client updates
## it from StructuralUpdate and local destruction).
var states: PackedByteArray = PackedByteArray()
## (supporter, supported) pairs.
var links: PackedInt32Array = PackedInt32Array()


## An independent copy for worker jobs: the main thread keeps mutating the
## live object (states from StructuralUpdate / destruction, health from hits).
func snapshot() -> SimBuilding:
	var c := SimBuilding.new()
	c.id = id
	c.ox = ox
	c.oy = oy
	c.oz = oz
	c.yaw = yaw
	c.style = style
	c.floors = floors
	c.flags = flags
	c.comp_bytes = comp_bytes.duplicate()
	c.comp_f = comp_f.duplicate()
	c.states = states.duplicate()
	c.links = links.duplicate()
	return c


func set_components(raw: PackedByteArray) -> void:
	comp_bytes = raw
	comp_f = raw.to_float32_array()
	var n: int = raw.size() / SimProto.COMPONENT_BYTES
	states.resize(n)
	for i: int in n:
		states[i] = raw[i * SimProto.COMPONENT_BYTES + 2]


func count() -> int:
	return states.size()


func kind(i: int) -> int:
	return comp_bytes[i * SimProto.COMPONENT_BYTES]


func material(i: int) -> int:
	return comp_bytes[i * SimProto.COMPONENT_BYTES + 1]


func wire_state(i: int) -> int:
	return comp_bytes[i * SimProto.COMPONENT_BYTES + 2]


func cflags(i: int) -> int:
	return comp_bytes[i * SimProto.COMPONENT_BYTES + 3]


func is_interior(i: int) -> bool:
	return (cflags(i) & FLAG_INTERIOR) != 0


func pos(i: int) -> Vector3:
	var k: int = i * SimProto.COMPONENT_FLOATS
	return Vector3(comp_f[k + 1], comp_f[k + 2], comp_f[k + 3])


func cyaw(i: int) -> float:
	return comp_f[i * SimProto.COMPONENT_FLOATS + 4]


func size(i: int) -> Vector3:
	var k: int = i * SimProto.COMPONENT_FLOATS
	return Vector3(comp_f[k + 5], comp_f[k + 6], comp_f[k + 7])


func health(i: int) -> float:
	return comp_f[i * SimProto.COMPONENT_FLOATS + 8]


func mass(i: int) -> float:
	return comp_f[i * SimProto.COMPONENT_FLOATS + 9]


## Rotation of the building (local -> world), about +Y.
func basis() -> Basis:
	return Basis(Vector3.UP, yaw)


## Component frame in building-local space (rotation only, no scale).
func local_frame(i: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, cyaw(i)), pos(i))


## World position of a building-local point, relative to a float64 reference
## (e.g. the floating origin): returns float32 without losing precision.
func to_relative(local_p: Vector3, ref_x: float, ref_y: float, ref_z: float) -> Vector3:
	var r: Vector3 = basis() * local_p
	return Vector3(float(ox - ref_x) + r.x, float(oy - ref_y) + r.y, float(oz - ref_z) + r.z)


func kind_name(i: int) -> String:
	return KIND_NAMES[kind(i)] if kind(i) < KIND_NAMES.size() else "kind_%d" % kind(i)


const KIND_NAMES: PackedStringArray = [
	"foundation", "wall", "column", "beam", "floor_slab", "roof_panel", "window_glass", "door",
	"partition", "stair", "furniture", "bed", "table", "chair", "sofa", "roof_pitched", "cabinet",
	"fixture", "chimney", "fence", "window_frame", "elevator_car", "roof_hip",
]
