class_name SimProto
extends RefCounted
## Wire protocol v2 codec (docs/PROTOCOL.md): frame header, encoders for every
## client -> core message (byte-exact with core/proto golden vectors) and
## decoders for every core -> client message.
##
## Bulk data is never decoded per element with decode_float: sections are
## sliced and reinterpreted with to_float32_array / to_vector3_array /
## to_int32_array (docs/reports/native-bridge.md §3.4). Large ChunkData and Overview frames
## are decoded on WorkerThreadPool threads by SimClient; nothing here touches
## the scene tree, so every decoder is thread-safe.

const GeographyDecoder = preload("res://sim_client/geography_decoder.gd")
const VERSION: int = 2
const HEADER: int = 12
const MAX_FRAME: int = 64 << 20

# Client -> core
const HELLO: int = 0x01
const OPEN_WORLD: int = 0x02
const SET_VIEWER: int = 0x03
const REPORT_EVENTS: int = 0x05
const SAVE: int = 0x06
const GET_STATS: int = 0x07
const ENV_CONTROL: int = 0x08
const RESET: int = 0x09
const SHUTDOWN: int = 0x0A
const TICK: int = 0x0B
const SNAPSHOT_OP: int = 0x0C
const GET_OVERVIEW: int = 0x0D
const OBSTACLES: int = 0x0E
const GET_ROUTE: int = 0x0F
# Core -> client
const HELLO_ACK: int = 0x81
const WORLD_INFO: int = 0x82
const STRUCTURAL_UPDATE: int = 0x85
const SAVE_RESULT: int = 0x86
const STATS: int = 0x87
const ENV_STATE: int = 0x88
const RESET_RESULT: int = 0x89
const BYE: int = 0x8A
const SNAPSHOT_RESULT: int = 0x8C
const OVERVIEW: int = 0x8B
const NPC_BATCH: int = 0x8D
const NPC_IDENTITY: int = 0x8E
const VEHICLE_BATCH: int = 0x94
const VEHICLE_BYTES: int = 59
const NPC_PLACE: int = 0x8F
const CHUNK_DATA: int = 0x90
const CHUNK_DROP: int = 0x91
const ROUTE: int = 0x92
const SAVE_REQUEST: int = 0x93

# Obstacles kinds
const OBSTACLE_PLAYER: int = 0
const OBSTACLE_BODY: int = 1
# GetRoute modes
const ROUTE_WALK: int = 0

# OpenWorld modes
const MODE_LOAD: int = 0
const MODE_CREATE: int = 1
const MODE_CREATE_OR_LOAD: int = 2
# Save kinds
const SAVE_MANUAL: int = 0
const SAVE_AUTO: int = 1
const SAVE_SNAPSHOT: int = 2
# Reset scopes
const RESET_CHUNKS: int = 0
const RESET_WORLD: int = 1
# SnapshotOp ops
const SNAP_LIST: int = 0
const SNAP_RESTORE: int = 1
const SNAP_CLONE: int = 2

# Event kinds (ReportEvents)
const EV_OBJECT_MOVED: int = 1
const EV_COMPONENT_DESTROYED: int = 2
const EV_COMPONENT_DAMAGED: int = 3
const EV_TERRAIN_EDIT: int = 4
const EV_OBJECT_SPAWNED: int = 5
const EV_OBJECT_REMOVED: int = 6
const EV_VEGETATION_DESTROYED: int = 7
const EV_DEBRIS_SETTLED: int = 8
const EV_DOOR_STATE: int = 9
const EV_DEBRIS_MOVING: int = 10

# ChunkData section tags
const SEC_TERRAIN: int = 1
const SEC_MESH: int = 2
const SEC_BUILDINGS: int = 3
const SEC_VEGETATION: int = 4
const SEC_PROPS: int = 5
const SEC_POINTS: int = 6
const SEC_DEBRIS: int = 7
const SEC_WATER: int = 8
const SEC_MOVING: int = 9

## MOVING piece flag: its contacts do not damage buildings (repair of a save
## written before in-flight debris existed).
const MOVING_QUIET: int = 1

# Component states
const STATE_INTACT: int = 0
const STATE_DAMAGED: int = 1
const STATE_DETACHED: int = 2
const STATE_REMOVED: int = 3

const MESH_HAS_UV: int = 1
const MESH_HAS_COLOR: int = 2
const MESH_COLLIDABLE: int = 4

const COMPONENT_BYTES: int = 40   # u8 kind, material, state, flags + 9 x f32
const COMPONENT_FLOATS: int = 10  # same record as float32 slots (slot 0 = the 4 bytes)


static func type_name(t: int) -> String:
	match t:
		HELLO: return "Hello"
		OPEN_WORLD: return "OpenWorld"
		SET_VIEWER: return "SetViewer"
		REPORT_EVENTS: return "ReportEvents"
		SAVE: return "Save"
		GET_STATS: return "GetStats"
		ENV_CONTROL: return "EnvControl"
		RESET: return "Reset"
		SHUTDOWN: return "Shutdown"
		TICK: return "Tick"
		SNAPSHOT_OP: return "SnapshotOp"
		GET_OVERVIEW: return "GetOverview"
		OVERVIEW: return "Overview"
		OBSTACLES: return "Obstacles"
		GET_ROUTE: return "GetRoute"
		ROUTE: return "Route"
		HELLO_ACK: return "HelloAck"
		WORLD_INFO: return "WorldInfo"
		STRUCTURAL_UPDATE: return "StructuralUpdate"
		SAVE_RESULT: return "SaveResult"
		STATS: return "Stats"
		ENV_STATE: return "EnvState"
		RESET_RESULT: return "ResetResult"
		BYE: return "Bye"
		SNAPSHOT_RESULT: return "SnapshotResult"
		NPC_BATCH: return "NpcBatch"
		NPC_IDENTITY: return "NpcIdentity"
		VEHICLE_BATCH: return "VehicleBatch"
		NPC_PLACE: return "NpcPlace"
		CHUNK_DATA: return "ChunkData"
		CHUNK_DROP: return "ChunkDrop"
		SAVE_REQUEST: return "SaveRequest"
	return "0x%02x" % t


# --- frame header ------------------------------------------------------------------

static func frame_type(f: PackedByteArray) -> int:
	return f.decode_u16(4)


static func frame_req(f: PackedByteArray) -> int:
	return f.decode_u32(8)


## Appends a frame header with a zero length to [param w]; returns the frame
## start for [method end_frame].
static func begin_frame(w: Writer, type: int, req: int) -> int:
	var start: int = w.size
	w.u32(0)
	w.u16(type)
	w.u16(0)
	w.u32(req)
	return start


static func end_frame(w: Writer, start: int) -> void:
	w.buf.encode_u32(start, w.size - start - 4)


## Little-endian append-only writer over a reusable PackedByteArray. The
## buffer only grows (capacity doubling); [member size] is the logical length.
class Writer:
	var buf: PackedByteArray = PackedByteArray()
	var size: int = 0

	func _init(capacity: int = 256) -> void:
		buf.resize(capacity)

	func clear() -> void:
		size = 0

	func _grow(n: int) -> void:
		if size + n > buf.size():
			var cap: int = maxi(buf.size() * 2, size + n)
			buf.resize(cap)

	func u8(v: int) -> void:
		_grow(1)
		buf[size] = v & 0xFF
		size += 1

	func u16(v: int) -> void:
		_grow(2)
		buf.encode_u16(size, v)
		size += 2

	func u32(v: int) -> void:
		_grow(4)
		buf.encode_u32(size, v)
		size += 4

	func i32(v: int) -> void:
		_grow(4)
		buf.encode_s32(size, v)
		size += 4

	func u64(v: int) -> void:
		_grow(8)
		buf.encode_u64(size, v)
		size += 8

	func f32(v: float) -> void:
		_grow(4)
		buf.encode_float(size, v)
		size += 4

	func f64(v: float) -> void:
		_grow(8)
		buf.encode_double(size, v)
		size += 8

	func bytes(b: PackedByteArray) -> void:
		buf.resize(size)
		buf.append_array(b)
		size += b.size()

	## u16 length + UTF-8, truncated to 65535 bytes.
	func string(s: String) -> void:
		var b: PackedByteArray = s.to_utf8_buffer()
		if b.size() > 65535:
			b = b.slice(0, 65535)
		u16(b.size())
		bytes(b)

	func to_bytes() -> PackedByteArray:
		return buf.slice(0, size)


# --- client -> core encoders ---------------------------------------------------------

static func _simple(type: int, req: int) -> PackedByteArray:
	var w := Writer.new(HEADER)
	var s: int = begin_frame(w, type, req)
	end_frame(w, s)
	return w.to_bytes()


static func encode_hello(req: int, proto_version: int = VERSION) -> PackedByteArray:
	var w := Writer.new(16)
	var s: int = begin_frame(w, HELLO, req)
	w.u32(proto_version)
	end_frame(w, s)
	return w.to_bytes()


static func encode_open_world(req: int, mode: int, save_dir: String, config_json: String) -> PackedByteArray:
	var w := Writer.new(64 + config_json.length())
	var s: int = begin_frame(w, OPEN_WORLD, req)
	w.u8(mode)
	w.string(save_dir)
	w.string(config_json)
	end_frame(w, s)
	return w.to_bytes()


static func encode_set_viewer(req: int, x: float, y: float, z: float, load_radius_m: float, detail_radius_m: float) -> PackedByteArray:
	var w := Writer.new(44)
	var s: int = begin_frame(w, SET_VIEWER, req)
	w.f64(x)
	w.f64(y)
	w.f64(z)
	w.f32(load_radius_m)
	w.f32(detail_radius_m)
	end_frame(w, s)
	return w.to_bytes()


## ReportEvents from an [EventBatch].
static func encode_report_events(req: int, batch: EventBatch) -> PackedByteArray:
	var w := Writer.new(HEADER + 4 + batch.w.size)
	var s: int = begin_frame(w, REPORT_EVENTS, req)
	w.u32(batch.count)
	w.bytes(batch.w.buf.slice(0, batch.w.size))
	end_frame(w, s)
	return w.to_bytes()


static func encode_save(req: int, kind: int, save_name: String) -> PackedByteArray:
	var w := Writer.new(32)
	var s: int = begin_frame(w, SAVE, req)
	w.u8(kind)
	w.string(save_name)
	end_frame(w, s)
	return w.to_bytes()


static func encode_get_stats(req: int) -> PackedByteArray:
	return _simple(GET_STATS, req)


static func encode_env_control(req: int, json: String) -> PackedByteArray:
	var w := Writer.new(32 + json.length())
	var s: int = begin_frame(w, ENV_CONTROL, req)
	w.string(json)
	end_frame(w, s)
	return w.to_bytes()


## [param chunks] holds (cx, cz) pairs.
static func encode_reset(req: int, scope: int, chunks: PackedInt32Array) -> PackedByteArray:
	var n: int = chunks.size() / 2
	var w := Writer.new(HEADER + 5 + n * 8)
	var s: int = begin_frame(w, RESET, req)
	w.u8(scope)
	w.u32(n)
	for i: int in n:
		w.i32(chunks[i * 2])
		w.i32(chunks[i * 2 + 1])
	end_frame(w, s)
	return w.to_bytes()


static func encode_shutdown(req: int) -> PackedByteArray:
	return _simple(SHUTDOWN, req)


static func encode_tick(req: int, dt_seconds: float) -> PackedByteArray:
	var w := Writer.new(20)
	var s: int = begin_frame(w, TICK, req)
	w.f64(dt_seconds)
	end_frame(w, s)
	return w.to_bytes()


static func encode_snapshot_op(req: int, op: int, name_or_dir: String) -> PackedByteArray:
	var w := Writer.new(32)
	var s: int = begin_frame(w, SNAPSHOT_OP, req)
	w.u8(op)
	w.string(name_or_dir)
	end_frame(w, s)
	return w.to_bytes()


## GetOverview: square [x0, x0+size_m] x [z0, z0+size_m] sampled n x n
## (size_m 0 = whole bounded world, n 0 = 256).
static func encode_get_overview(req: int, x0: float, z0: float, size_m: float, n: int) -> PackedByteArray:
	var w := Writer.new(40)
	var s: int = begin_frame(w, GET_OVERVIEW, req)
	w.f64(x0)
	w.f64(z0)
	w.f32(size_m)
	w.u16(n)
	end_frame(w, s)
	return w.to_bytes()


## Obstacles: replaces the core's set of client obstacles (the player first;
## upright cylinders standing on their base point). kinds[i] (OBSTACLE_*),
## pos[3i..3i+2] world base position, radius[i] / height[i] in meters. Empty
## arrays clear the set.
static func encode_obstacles(req: int, kinds: PackedByteArray, pos: PackedFloat64Array, radius: PackedFloat32Array, height: PackedFloat32Array) -> PackedByteArray:
	var n: int = kinds.size()
	var w := Writer.new(HEADER + 4 + n * 33)
	var s: int = begin_frame(w, OBSTACLES, req)
	w.u32(n)
	for i: int in n:
		w.u8(kinds[i])
		w.f64(pos[i * 3])
		w.f64(pos[i * 3 + 1])
		w.f64(pos[i * 3 + 2])
		w.f32(radius[i])
		w.f32(height[i])
	end_frame(w, s)
	return w.to_bytes()


## GetRoute: walkable route from world (from_x, from_z) to (to_x, to_z).
static func encode_get_route(req: int, from_x: float, from_z: float, to_x: float, to_z: float, mode: int = ROUTE_WALK) -> PackedByteArray:
	var w := Writer.new(HEADER + 33)
	var s: int = begin_frame(w, GET_ROUTE, req)
	w.f64(from_x)
	w.f64(from_z)
	w.f64(to_x)
	w.f64(to_z)
	w.u8(mode)
	end_frame(w, s)
	return w.to_bytes()


## Accumulates ReportEvents events (one batch per physics tick at most).
class EventBatch:
	var w: Writer = Writer.new(1024)
	var count: int = 0

	func clear() -> void:
		w.clear()
		count = 0

	func is_empty() -> bool:
		return count == 0

	func object_moved(id: int, x: float, y: float, z: float, q: Quaternion, sleeping: bool) -> void:
		w.u8(EV_OBJECT_MOVED)
		w.u64(id)
		w.f64(x); w.f64(y); w.f64(z)
		w.f32(q.x); w.f32(q.y); w.f32(q.z); w.f32(q.w)
		w.u8(1 if sleeping else 0)
		count += 1

	func component_destroyed(building: int, component: int, impulse_ns: float) -> void:
		w.u8(EV_COMPONENT_DESTROYED)
		w.u64(building)
		w.u32(component)
		w.f32(impulse_ns)
		count += 1

	func component_damaged(building: int, component: int, damage: float) -> void:
		w.u8(EV_COMPONENT_DAMAGED)
		w.u64(building)
		w.u32(component)
		w.f32(damage)
		count += 1

	func terrain_edit(x: float, y: float, z: float, radius_m: float, delta_m: float) -> void:
		w.u8(EV_TERRAIN_EDIT)
		w.f64(x); w.f64(y); w.f64(z)
		w.f32(radius_m)
		w.f32(delta_m)
		count += 1

	func object_spawned(id: int, kind: int, x: float, y: float, z: float, q: Quaternion) -> void:
		w.u8(EV_OBJECT_SPAWNED)
		w.u64(id)
		w.u16(kind)
		w.f64(x); w.f64(y); w.f64(z)
		w.f32(q.x); w.f32(q.y); w.f32(q.z); w.f32(q.w)
		count += 1

	func object_removed(id: int) -> void:
		w.u8(EV_OBJECT_REMOVED)
		w.u64(id)
		count += 1

	func vegetation_destroyed(cx: int, cz: int, index: int) -> void:
		w.u8(EV_VEGETATION_DESTROYED)
		w.i32(cx)
		w.i32(cz)
		w.u32(index)
		count += 1

	func debris_settled(building: int, component: int, x: float, y: float, z: float, q: Quaternion) -> void:
		w.u8(EV_DEBRIS_SETTLED)
		w.u64(building)
		w.u32(component)
		w.f64(x); w.f64(y); w.f64(z)
		w.f32(q.x); w.f32(q.y); w.f32(q.z); w.f32(q.w)
		count += 1

	## A detached component still moving (event 10): world pose and linear /
	## angular velocity (m/s, rad/s); [param flags] MOVING_QUIET.
	func debris_moving(building: int, component: int, x: float, y: float, z: float, q: Quaternion, lin: Vector3, ang: Vector3, flags: int) -> void:
		w.u8(EV_DEBRIS_MOVING)
		w.u64(building)
		w.u32(component)
		w.f64(x); w.f64(y); w.f64(z)
		w.f32(q.x); w.f32(q.y); w.f32(q.z); w.f32(q.w)
		w.f32(lin.x); w.f32(lin.y); w.f32(lin.z)
		w.f32(ang.x); w.f32(ang.y); w.f32(ang.z)
		w.u8(flags)
		count += 1

	## Door left open (true) or closed; persisted by the core (event 9).
	func door_state(building: int, component: int, open: bool) -> void:
		w.u8(EV_DOOR_STATE)
		w.u64(building)
		w.u32(component)
		w.u8(1 if open else 0)
		count += 1


# --- core -> client decoders ----------------------------------------------------------

## Reads a protocol str at [param o]; returns [text, next_offset] or [] if truncated.
static func read_str(b: PackedByteArray, o: int) -> Array:
	if o + 2 > b.size():
		return []
	var n: int = b.decode_u16(o)
	if o + 2 + n > b.size():
		return []
	return [b.slice(o + 2, o + 2 + n).get_string_from_utf8(), o + 2 + n]


## Decodes a complete frame (with the u32 length prefix) into a Dictionary:
## {type, req, ...fields} or {type, req, decode_error} when malformed. ChunkData
## yields {"chunk": SimChunkData}; EnvState {"state": EnvState}.
static func decode(f: PackedByteArray) -> Dictionary:
	if f.size() < HEADER:
		return {"type": -1, "req": 0, "decode_error": "short frame"}
	var t: int = f.decode_u16(4)
	var out: Dictionary = {"type": t, "req": f.decode_u32(8)}
	var o: int = HEADER
	match t:
		HELLO_ACK:
			if f.size() < o + 8:
				return _err(out, "short HelloAck")
			out["proto_version"] = f.decode_u32(o)
			out["gen_version"] = f.decode_u32(o + 4)
			var s: Array = read_str(f, o + 8)
			if s.is_empty():
				return _err(out, "bad HelloAck string")
			out["core_version"] = s[0]
		WORLD_INFO:
			if f.size() < o + 1:
				return _err(out, "short WorldInfo")
			out["ok"] = f[o] != 0
			var r: Array = _strs(f, o + 1, 3)
			if r.is_empty():
				return _err(out, "bad WorldInfo strings")
			out["error"] = r[0]
			out["config_json"] = r[1]
			out["info_json"] = r[2]
		STRUCTURAL_UPDATE:
			if f.size() < o + 12:
				return _err(out, "short StructuralUpdate")
			out["building"] = f.decode_u64(o)
			var n: int = f.decode_u32(o + 8)
			if f.size() < o + 12 + n * 5:
				return _err(out, "truncated StructuralUpdate")
			var comps := PackedInt32Array()
			var states := PackedByteArray()
			comps.resize(n)
			states.resize(n)
			var p: int = o + 12
			for i: int in n:
				comps[i] = f.decode_u32(p)
				states[i] = f[p + 4]
				p += 5
			out["components"] = comps
			out["states"] = states
		SAVE_RESULT:
			if f.size() < o + 1:
				return _err(out, "short SaveResult")
			out["ok"] = f[o] != 0
			var s: Array = read_str(f, o + 1)
			if s.is_empty() or f.size() < int(s[1]) + 12:
				return _err(out, "bad SaveResult")
			out["error"] = s[0]
			out["bytes_written"] = f.decode_u64(int(s[1]))
			out["ms"] = f.decode_float(int(s[1]) + 8)
		STATS:
			var s: Array = read_str(f, o)
			if s.is_empty():
				return _err(out, "bad Stats")
			out["json"] = s[0]
		ENV_STATE:
			var es: EnvState = EnvState.decode_payload(f, o)
			if es == null:
				return _err(out, "short EnvState")
			out["state"] = es
		RESET_RESULT:
			if f.size() < o + 1:
				return _err(out, "short ResetResult")
			out["ok"] = f[o] != 0
			var s: Array = read_str(f, o + 1)
			if s.is_empty():
				return _err(out, "bad ResetResult")
			out["error"] = s[0]
		BYE:
			pass
		SAVE_REQUEST:
			if f.size() < o + 1:
				return _err(out, "short SaveRequest")
			out["kind"] = f[o]
		SNAPSHOT_RESULT:
			if f.size() < o + 1:
				return _err(out, "short SnapshotResult")
			out["ok"] = f[o] != 0
			var r: Array = _strs(f, o + 1, 2)
			if r.is_empty():
				return _err(out, "bad SnapshotResult")
			out["error"] = r[0]
			out["json"] = r[1]
		NPC_BATCH:
			var npc: Dictionary = decode_npc_batch(f, o)
			if npc.is_empty():
				return _err(out, "bad NpcBatch")
			out.merge(npc)
		NPC_IDENTITY:
			var people: Array = decode_npc_identity(f, o)
			if people.size() == 1 and people[0] == null:
				return _err(out, "bad NpcIdentity")
			out["people"] = people
		VEHICLE_BATCH:
			if f.size() < o + 12 or f.size() != o + 12 + f.decode_u32(o + 8) * VEHICLE_BYTES:
				return _err(out, "bad VehicleBatch")
			out["calendar"] = f.decode_double(o)
			out["vehicles"] = f.slice(o + 12)
		NPC_PLACE:
			if f.size() < o + 4:
				return _err(out, "short NpcPlace")
			var n: int = f.decode_u32(o)
			if f.size() < o + 4 + n * 19:
				return _err(out, "truncated NpcPlace")
			var places: Array[Dictionary] = []
			var p: int = o + 4
			for i: int in n:
				places.append({"id": f.decode_u64(p), "building": f.decode_u64(p + 8), "purpose": f[p + 16], "storey": f[p + 17], "room": f[p + 18]})
				p += 19
			out["places"] = places
		CHUNK_DATA:
			var c := SimChunkData.new()
			var e: String = c.decode_frame(f)
			if e != "":
				return _err(out, e)
			out["chunk"] = c
		CHUNK_DROP:
			if f.size() < o + 8:
				return _err(out, "short ChunkDrop")
			out["cx"] = f.decode_s32(o)
			out["cz"] = f.decode_s32(o + 4)
		OVERVIEW:
			return _decode_overview(f, o, out)
		ROUTE:
			return _decode_route(f, o, out)
		_:
			out["unknown"] = true
	return out


## Overview: ok, error, x0, z0, cell_m, n, heights (n*n), flags (n*n: bits 0-1
## surface, bit 2 water), roads [{class, width_m, bulb_r, pts (x, z pairs
## relative to x0, z0)}], buildings [{id, pos: Vector2, yaw, half: Vector2, floors}].
static func _decode_overview(f: PackedByteArray, o: int, out: Dictionary) -> Dictionary:
	if f.size() < o + 1:
		return _err(out, "short Overview")
	out["ok"] = f[o] != 0
	var s: Array = read_str(f, o + 1)
	if s.is_empty():
		return _err(out, "bad Overview string")
	out["error"] = s[0]
	o = s[1]
	if f.size() < o + 22:
		return _err(out, "short Overview header")
	out["x0"] = f.decode_double(o)
	out["z0"] = f.decode_double(o + 8)
	out["cell_m"] = f.decode_float(o + 16)
	var n: int = f.decode_u16(o + 20)
	out["n"] = n
	o += 22
	if f.size() < o + n * n * 5 + 4:
		return _err(out, "truncated Overview grid")
	out["heights"] = f.slice(o, o + n * n * 4).to_float32_array()
	o += n * n * 4
	out["flags"] = f.slice(o, o + n * n)
	o += n * n
	var roads: Array[Dictionary] = []
	var nr: int = f.decode_u32(o)
	o += 4
	for i: int in nr:
		if f.size() < o + 13:
			return _err(out, "truncated Overview road")
		var np: int = f.decode_u32(o + 9)
		if f.size() < o + 13 + np * 8:
			return _err(out, "truncated Overview road points")
		roads.append({"class": f[o], "width_m": f.decode_float(o + 1), "bulb_r": f.decode_float(o + 5),
			"pts": f.slice(o + 13, o + 13 + np * 8).to_float32_array()})
		o += 13 + np * 8
	out["roads"] = roads
	if f.size() < o + 4:
		return _err(out, "truncated Overview buildings")
	var nb: int = f.decode_u32(o)
	o += 4
	if f.size() < o + nb * 29:
		return _err(out, "truncated Overview buildings")
	var bs: Array[Dictionary] = []
	for i: int in nb:
		bs.append({"id": f.decode_u64(o), "pos": Vector2(f.decode_float(o + 8), f.decode_float(o + 12)),
			"yaw": f.decode_float(o + 16), "half": Vector2(f.decode_float(o + 20), f.decode_float(o + 24)), "floors": f[o + 28]})
		o += 29
	out["buildings"] = bs
	if o < f.size():
		var layer: Array = read_str(f, o)
		if not out["ok"] or layer.is_empty() or layer[1] != f.size():
			return _err(out, "bad Overview geography length")
		var geography: Dictionary = GeographyDecoder.decode(layer[0], out["x0"], out["z0"], float(out["cell_m"]) * (n - 1))
		if geography.is_empty():
			return _err(out, "invalid Overview geography")
		out["geography"] = geography
	return out


## Route: ok, error, length_m, points (x, y, z world, PackedFloat64Array),
## kinds (PackedByteArray: 0 start, 1 sidewalk, 2 crossing, 3 path, 4 off network).
static func _decode_route(f: PackedByteArray, o: int, out: Dictionary) -> Dictionary:
	if f.size() < o + 1:
		return _err(out, "short Route")
	out["ok"] = f[o] != 0
	var s: Array = read_str(f, o + 1)
	if s.is_empty():
		return _err(out, "bad Route string")
	out["error"] = s[0]
	o = s[1]
	if f.size() < o + 8:
		return _err(out, "short Route header")
	out["length_m"] = f.decode_float(o)
	var n: int = f.decode_u32(o + 4)
	o += 8
	if f.size() < o + n * 25:
		return _err(out, "truncated Route points")
	var pts := PackedFloat64Array()
	pts.resize(n * 3)
	var kinds := PackedByteArray()
	kinds.resize(n)
	for i: int in n:
		pts[i * 3] = f.decode_double(o)
		pts[i * 3 + 1] = f.decode_double(o + 8)
		pts[i * 3 + 2] = f.decode_double(o + 16)
		kinds[i] = f[o + 24]
		o += 25
	out["points"] = pts
	out["kinds"] = kinds
	return out


static func _err(out: Dictionary, msg: String) -> Dictionary:
	out["decode_error"] = msg
	return out


static func _strs(f: PackedByteArray, o: int, n: int) -> Array:
	var r: Array = []
	for i: int in n:
		var s: Array = read_str(f, o)
		if s.is_empty():
			return []
		r.append(s[0])
		o = s[1]
	return r


## NpcBatch: u32 n, n x (u64 id, f64 x,y,z, f32 heading, f32 speed, u8 activity, u8 flags).
static func decode_npc_batch(f: PackedByteArray, o: int) -> Dictionary:
	if f.size() < o + 4:
		return {}
	var n: int = f.decode_u32(o)
	o += 4
	if f.size() < o + n * 42:
		return {}
	var ids := PackedInt64Array()
	var pos := PackedFloat64Array()
	var heading := PackedFloat32Array()
	var speed := PackedFloat32Array()
	var activity := PackedByteArray()
	var flags := PackedByteArray()
	ids.resize(n); pos.resize(n * 3); heading.resize(n); speed.resize(n); activity.resize(n); flags.resize(n)
	for i: int in n:
		ids[i] = f.decode_u64(o)
		pos[i * 3] = f.decode_double(o + 8)
		pos[i * 3 + 1] = f.decode_double(o + 16)
		pos[i * 3 + 2] = f.decode_double(o + 24)
		heading[i] = f.decode_float(o + 32)
		speed[i] = f.decode_float(o + 36)
		activity[i] = f[o + 40]
		flags[i] = f[o + 41]
		o += 42
	return {"ids": ids, "pos": pos, "heading": heading, "speed": speed, "activity": activity, "flags": flags}


## NpcIdentity: u32 n, n x (u64 id, household, home_building, appearance_seed,
## u8 sex, age_years, occupation, build, skin, hair_color, hair_style, flags,
## f32 height_m, u8 top_rgb[3], u8 bottom_rgb[3], str name). Returns an array
## of dictionaries, or [null] when malformed.
static func decode_npc_identity(f: PackedByteArray, o: int) -> Array:
	if f.size() < o + 4:
		return [null]
	var n: int = f.decode_u32(o)
	o += 4
	var out: Array = []
	for i: int in n:
		if f.size() < o + 50:
			return [null]
		var d: Dictionary = {"id": f.decode_u64(o), "household": f.decode_u64(o + 8), "home_building": f.decode_u64(o + 16),
			"appearance_seed": f.decode_u64(o + 24), "sex": f[o + 32], "age_years": f[o + 33], "occupation": f[o + 34],
			"build": f[o + 35], "skin": f[o + 36], "hair_color": f[o + 37], "hair_style": f[o + 38], "flags": f[o + 39],
			"height_m": f.decode_float(o + 40), "top_rgb": Color8(f[o + 44], f[o + 45], f[o + 46]), "bottom_rgb": Color8(f[o + 47], f[o + 48], f[o + 49])}
		var s: Array = read_str(f, o + 50)
		if s.is_empty():
			return [null]
		d["name"] = s[0]
		o = s[1]
		out.append(d)
	return out


## Reassembles whole frames from a byte stream (IPC socket, native poll).
## Frames are sliced out once; the internal buffer is compacted lazily.
class Assembler:
	var _buf: PackedByteArray = PackedByteArray()
	var _start: int = 0
	var error: String = ""

	func feed(data: PackedByteArray) -> void:
		if _start > 0 and _start >= _buf.size():
			_buf = data.duplicate()
			_start = 0
			return
		if _start > (1 << 20) and _start * 2 > _buf.size():
			_buf = _buf.slice(_start)
			_start = 0
		_buf.append_array(data)

	func buffered() -> int:
		return _buf.size() - _start

	## Appends complete frames to [param out]; returns how many.
	func drain(out: Array[PackedByteArray], max_frames: int = 1 << 30) -> int:
		var n: int = 0
		while n < max_frames and _buf.size() - _start >= 4:
			var flen: int = _buf.decode_u32(_start)
			if flen < 8 or flen > MAX_FRAME:
				error = "invalid frame length %d" % flen
				_buf = PackedByteArray()
				_start = 0
				return n
			if _buf.size() - _start < 4 + flen:
				break
			out.append(_buf.slice(_start, _start + 4 + flen))
			_start += 4 + flen
			n += 1
		if _start >= _buf.size():
			_buf = PackedByteArray()
			_start = 0
		return n
