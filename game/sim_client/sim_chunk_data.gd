class_name SimChunkData
extends RefCounted
## One decoded ChunkData frame (0x90). Every section is optional: `has_*`
## tells whether the frame carried it (absent = keep what the client has;
## present with zero entries = clear). Bulk arrays come straight from the wire
## via slice().to_*_array(); thread-safe (decoded on WorkerThreadPool).

var cx: int = 0
var cz: int = 0
var lod: int = 0
var detail: int = 0
var version: int = 0
var byte_size: int = 0

var has_terrain: bool = false
var terrain: TerrainChunkData

## MESH sections (all replaced when any is present):
## [{material, flags, pos: PackedVector3Array, nrm, uv: PackedVector2Array, col: PackedColorArray, idx: PackedInt32Array}]
var has_meshes: bool = false
var meshes: Array[Dictionary] = []

var has_buildings: bool = false
var buildings: Array[SimBuilding] = []

## VEGETATION in VegetationSystem's format: species, state, positions, yaw, scale.
var has_vegetation: bool = false
var vegetation: Dictionary = {}

## PROPS: ids (u64 as int), kinds, flags, pos (f64 xyz triples, world), rot (xyzw).
var has_props: bool = false
var prop_ids: PackedInt64Array = PackedInt64Array()
var prop_kinds: PackedInt32Array = PackedInt32Array()
var prop_flags: PackedInt32Array = PackedInt32Array()
var prop_pos: PackedFloat64Array = PackedFloat64Array()
var prop_rot: PackedFloat32Array = PackedFloat32Array()

## POINTS (street furniture): kinds, chunk-local positions, yaw.
var has_points: bool = false
var point_kinds: PackedInt32Array = PackedInt32Array()
var point_pos: PackedVector3Array = PackedVector3Array()
var point_yaw: PackedFloat32Array = PackedFloat32Array()

## DEBRIS (tag 7): exact resting poses of settled detached components.
var has_debris: bool = false
var debris_building: PackedInt64Array = PackedInt64Array()
var debris_component: PackedInt32Array = PackedInt32Array()
var debris_pos: PackedFloat64Array = PackedFloat64Array()
var debris_rot: PackedFloat32Array = PackedFloat32Array()

## MOVING (tag 9): detached components in flight at the last report (save,
## quit, chunk unload): world pose, linear / angular velocity, flags
## (SimProto.MOVING_QUIET). Belongs to BUILDINGS like DEBRIS.
var has_moving: bool = false
var moving_building: PackedInt64Array = PackedInt64Array()
var moving_component: PackedInt32Array = PackedInt32Array()
var moving_pos: PackedFloat64Array = PackedFloat64Array()
var moving_rot: PackedFloat32Array = PackedFloat32Array()
var moving_lin: PackedVector3Array = PackedVector3Array()
var moving_ang: PackedVector3Array = PackedVector3Array()
var moving_flags: PackedByteArray = PackedByteArray()

## WATER (tag 8): water surface per TERRAIN sample (n = 0: none in this
## chunk); level NaN = no water body; kind 0 none, 1 sea, 2 lake, 3 river.
var has_water: bool = false
var water_n: int = 0
var water_levels: PackedFloat32Array = PackedFloat32Array()
var water_kinds: PackedByteArray = PackedByteArray()

## Tags of sections this client does not know (skipped by length).
var unknown_tags: PackedInt32Array = PackedInt32Array()


func key() -> Vector2i:
	return Vector2i(cx, cz)


## Decodes a whole frame (with length prefix). Returns "" or an error message.
func decode_frame(f: PackedByteArray) -> String:
	byte_size = f.size()
	var o: int = SimProto.HEADER
	if f.size() < o + 16:
		return "short ChunkData header"
	cx = f.decode_s32(o)
	cz = f.decode_s32(o + 4)
	lod = f[o + 8]
	detail = f[o + 9]
	version = f.decode_u32(o + 10)
	var ns: int = f.decode_u16(o + 14)
	o += 16
	for i: int in ns:
		if o + 6 > f.size():
			return "truncated section header"
		var tag: int = f.decode_u16(o)
		var length: int = f.decode_u32(o + 2)
		o += 6
		if o + length > f.size():
			return "section %d overruns the frame" % tag
		var e: String = _section(tag, f, o, length)
		if e != "":
			return e
		o += length
	return ""


func _section(tag: int, f: PackedByteArray, o: int, length: int) -> String:
	match tag:
		SimProto.SEC_TERRAIN:
			terrain = TerrainChunkData.decode_section(f.slice(o, o + length), cx, cz, lod, version)
			if terrain == null:
				return "bad TERRAIN section"
			has_terrain = true
		SimProto.SEC_MESH:
			if not has_meshes:
				meshes.clear()
			has_meshes = true
			var m: Dictionary = decode_mesh(f, o, length)
			if m.is_empty():
				return "bad MESH section"
			meshes.append(m)
		SimProto.SEC_BUILDINGS:
			has_buildings = true
			return _buildings(f, o, length)
		SimProto.SEC_VEGETATION:
			has_vegetation = true
			vegetation = decode_vegetation(f, o, length)
			if vegetation.is_empty():
				return "bad VEGETATION section"
		SimProto.SEC_PROPS:
			has_props = true
			return _props(f, o, length)
		SimProto.SEC_POINTS:
			has_points = true
			return _points(f, o, length)
		SimProto.SEC_DEBRIS:
			has_debris = true
			return _debris(f, o, length)
		SimProto.SEC_MOVING:
			has_moving = true
			return _moving(f, o, length)
		SimProto.SEC_WATER:
			if length < 2:
				return "short WATER"
			var wn: int = f.decode_u16(o)
			if length < 2 + wn * wn * 5:
				return "truncated WATER"
			has_water = true
			water_n = wn
			water_levels = f.slice(o + 2, o + 2 + wn * wn * 4).to_float32_array()
			water_kinds = f.slice(o + 2 + wn * wn * 4, o + 2 + wn * wn * 5)
		_:
			unknown_tags.append(tag)
	return ""


## MESH: u16 material, u16 flags, u32 vcount, u32 icount, f32 pos[v*3], f32 nrm[v*3], [f32 uv[v*2]], [u8 col[v*4]], u32 idx[i].
static func decode_mesh(f: PackedByteArray, o: int, length: int) -> Dictionary:
	var end: int = o + length
	if length < 12:
		return {}
	var mat: int = f.decode_u16(o)
	var flags: int = f.decode_u16(o + 2)
	var vc: int = f.decode_u32(o + 4)
	var ic: int = f.decode_u32(o + 8)
	o += 12
	var need: int = vc * 24 + (vc * 8 if flags & SimProto.MESH_HAS_UV else 0) + (vc * 4 if flags & SimProto.MESH_HAS_COLOR else 0) + ic * 4
	if o + need > end:
		return {}
	var m: Dictionary = {"material": mat, "flags": flags}
	m["pos"] = f.slice(o, o + vc * 12).to_vector3_array(); o += vc * 12
	m["nrm"] = f.slice(o, o + vc * 12).to_vector3_array(); o += vc * 12
	if flags & SimProto.MESH_HAS_UV:
		m["uv"] = f.slice(o, o + vc * 8).to_vector2_array(); o += vc * 8
	if flags & SimProto.MESH_HAS_COLOR:
		var raw: PackedByteArray = f.slice(o, o + vc * 4); o += vc * 4
		var col := PackedColorArray()
		col.resize(vc)
		for i: int in vc:
			col[i] = Color8(raw[i * 4], raw[i * 4 + 1], raw[i * 4 + 2], raw[i * 4 + 3])
		m["col"] = col
	m["idx"] = f.slice(o, o + ic * 4).to_int32_array()
	return m


## VEGETATION: u32 n, n x (u16 species, u8 state, u8 pad, f32 x,y,z, f32 yaw, f32 scale).
## Bulk: the 24-byte records are reinterpreted as 6 float32 / int32 slots.
static func decode_vegetation(f: PackedByteArray, o: int, length: int) -> Dictionary:
	if length < 4:
		return {}
	var n: int = f.decode_u32(o)
	if length < 4 + n * 24:
		return {}
	var raw: PackedByteArray = f.slice(o + 4, o + 4 + n * 24)
	var fl: PackedFloat32Array = raw.to_float32_array()
	var head: PackedInt32Array = raw.to_int32_array()
	var sp := PackedInt32Array()
	var st := PackedByteArray()
	var pos := PackedVector3Array()
	var yw := PackedFloat32Array()
	var sc := PackedFloat32Array()
	sp.resize(n); st.resize(n); pos.resize(n); yw.resize(n); sc.resize(n)
	for i: int in n:
		var k: int = i * 6
		var h: int = head[k]
		sp[i] = h & 0xFFFF
		st[i] = (h >> 16) & 0xFF
		pos[i] = Vector3(fl[k + 1], fl[k + 2], fl[k + 3])
		yw[i] = fl[k + 4]
		sc[i] = fl[k + 5]
	return {"species": sp, "state": st, "positions": pos, "yaw": yw, "scale": sc}


func _buildings(f: PackedByteArray, o: int, length: int) -> String:
	var end: int = o + length
	if length < 4:
		return "short BUILDINGS"
	var nb: int = f.decode_u32(o)
	o += 4
	buildings.clear()
	for b: int in nb:
		if o + 48 > end:
			return "truncated building header"
		var sb := SimBuilding.new()
		sb.id = f.decode_u64(o)
		sb.ox = f.decode_double(o + 8)
		sb.oy = f.decode_double(o + 16)
		sb.oz = f.decode_double(o + 24)
		sb.yaw = f.decode_float(o + 32)
		sb.style = f.decode_u16(o + 36)
		sb.floors = f[o + 38]
		sb.flags = f[o + 39]
		var nc: int = f.decode_u32(o + 40)
		o += 44
		if o + nc * SimProto.COMPONENT_BYTES + 4 > end:
			return "truncated components"
		sb.set_components(f.slice(o, o + nc * SimProto.COMPONENT_BYTES))
		o += nc * SimProto.COMPONENT_BYTES
		var nl: int = f.decode_u32(o)
		o += 4
		if o + nl * 8 > end:
			return "truncated links"
		sb.links = f.slice(o, o + nl * 8).to_int32_array()
		o += nl * 8
		buildings.append(sb)
	return ""


## PROPS: u32 n, n x (u64 id, u16 kind, u16 flags, f64 x,y,z, f32 qx,qy,qz,qw) = 52 bytes.
func _props(f: PackedByteArray, o: int, length: int) -> String:
	if length < 4:
		return "short PROPS"
	var n: int = f.decode_u32(o)
	if length < 4 + n * 52:
		return "truncated PROPS"
	o += 4
	prop_ids.resize(n); prop_kinds.resize(n); prop_flags.resize(n); prop_pos.resize(n * 3); prop_rot.resize(n * 4)
	for i: int in n:
		prop_ids[i] = f.decode_u64(o)
		prop_kinds[i] = f.decode_u16(o + 8)
		prop_flags[i] = f.decode_u16(o + 10)
		prop_pos[i * 3] = f.decode_double(o + 12)
		prop_pos[i * 3 + 1] = f.decode_double(o + 20)
		prop_pos[i * 3 + 2] = f.decode_double(o + 28)
		prop_rot[i * 4] = f.decode_float(o + 36)
		prop_rot[i * 4 + 1] = f.decode_float(o + 40)
		prop_rot[i * 4 + 2] = f.decode_float(o + 44)
		prop_rot[i * 4 + 3] = f.decode_float(o + 48)
		o += 52
	return ""


## POINTS: u32 n, n x (u16 kind, f32 x,y,z, f32 yaw) = 18 bytes.
func _points(f: PackedByteArray, o: int, length: int) -> String:
	if length < 4:
		return "short POINTS"
	var n: int = f.decode_u32(o)
	if length < 4 + n * 18:
		return "truncated POINTS"
	o += 4
	point_kinds.resize(n); point_pos.resize(n); point_yaw.resize(n)
	for i: int in n:
		point_kinds[i] = f.decode_u16(o)
		point_pos[i] = Vector3(f.decode_float(o + 2), f.decode_float(o + 6), f.decode_float(o + 10))
		point_yaw[i] = f.decode_float(o + 14)
		o += 18
	return ""


## DEBRIS: u32 n, n x (u64 building, u32 component, f64 x,y,z, f32 qx,qy,qz,qw) = 52 bytes.
func _debris(f: PackedByteArray, o: int, length: int) -> String:
	if length < 4:
		return "short DEBRIS"
	var n: int = f.decode_u32(o)
	if length < 4 + n * 52:
		return "truncated DEBRIS"
	o += 4
	debris_building.resize(n); debris_component.resize(n); debris_pos.resize(n * 3); debris_rot.resize(n * 4)
	for i: int in n:
		debris_building[i] = f.decode_u64(o)
		debris_component[i] = f.decode_u32(o + 8)
		debris_pos[i * 3] = f.decode_double(o + 12)
		debris_pos[i * 3 + 1] = f.decode_double(o + 20)
		debris_pos[i * 3 + 2] = f.decode_double(o + 28)
		debris_rot[i * 4] = f.decode_float(o + 36)
		debris_rot[i * 4 + 1] = f.decode_float(o + 40)
		debris_rot[i * 4 + 2] = f.decode_float(o + 44)
		debris_rot[i * 4 + 3] = f.decode_float(o + 48)
		o += 52
	return ""


## MOVING: u32 n, n x (u64 building, u32 component, f64 x,y,z, f32 qx,qy,qz,qw,
## f32 vx,vy,vz, f32 wx,wy,wz, u8 flags) = 77 bytes.
func _moving(f: PackedByteArray, o: int, length: int) -> String:
	if length < 4:
		return "short MOVING"
	var n: int = f.decode_u32(o)
	if length < 4 + n * 77:
		return "truncated MOVING"
	o += 4
	moving_building.resize(n); moving_component.resize(n); moving_pos.resize(n * 3); moving_rot.resize(n * 4)
	moving_lin.resize(n); moving_ang.resize(n); moving_flags.resize(n)
	for i: int in n:
		moving_building[i] = f.decode_u64(o)
		moving_component[i] = f.decode_u32(o + 8)
		for a: int in 3:
			moving_pos[i * 3 + a] = f.decode_double(o + 12 + a * 8)
		for a: int in 4:
			moving_rot[i * 4 + a] = f.decode_float(o + 36 + a * 4)
		moving_lin[i] = Vector3(f.decode_float(o + 52), f.decode_float(o + 56), f.decode_float(o + 60))
		moving_ang[i] = Vector3(f.decode_float(o + 64), f.decode_float(o + 68), f.decode_float(o + 72))
		moving_flags[i] = f[o + 76]
		o += 77
	return ""


func prop_world_pos(i: int) -> Vector3:
	return Vector3(prop_pos[i * 3], prop_pos[i * 3 + 1], prop_pos[i * 3 + 2])


func prop_quat(i: int) -> Quaternion:
	return Quaternion(prop_rot[i * 4], prop_rot[i * 4 + 1], prop_rot[i * 4 + 2], prop_rot[i * 4 + 3])
