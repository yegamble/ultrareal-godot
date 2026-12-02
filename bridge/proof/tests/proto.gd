## Frame helpers for the proof (subset of docs/PROTOCOL.md plus the
## diagnostic messages 0xF0..0xF5 of the reserved range, answered by
## core/cabi/proofengine inside the real engine on both transports).
extends RefCounted

const HEADER := 12
const T_HELLO := 0x01
const T_OPEN_WORLD := 0x02
const T_SET_VIEWER := 0x03
const T_GET_STATS := 0x07
const T_SHUTDOWN := 0x0A
const T_HELLO_ACK := 0x81
const T_WORLD_INFO := 0x82
const T_STATS := 0x87
const T_BYE := 0x8A
const T_CHUNK_DATA := 0x90
const T_CHUNK_DROP := 0x91
const T_ECHO := 0xF0
const T_ECHO_REPLY := 0xF1
const T_GENERATE := 0xF2
const T_BLOB := 0xF3
const T_STRESS := 0xF4
const T_STRESS_ACK := 0xF5

## The real engine reports "ultrareal-core <revision>" (IPC) or
## "ultrareal-core native"; GEN_VERSION is core/world.GenVersion.
const CORE_VERSION_PREFIX := "ultrareal-core"
const GEN_VERSION := 4
## core/proto.Version (docs/PROTOCOL.md, Versioning).
const PROTO_VERSION := 2


static func str_bytes(s: String) -> PackedByteArray:
	var b := s.to_utf8_buffer()
	var out := PackedByteArray()
	out.resize(2)
	out.encode_u16(0, b.size())
	out.append_array(b)
	return out


## OpenWorld: mode (1 create), in-memory (empty save_dir), config JSON.
static func open_world(req: int, config_json: String) -> PackedByteArray:
	var p := PackedByteArray([1])
	p.append_array(str_bytes(""))
	p.append_array(str_bytes(config_json))
	return frame(T_OPEN_WORLD, req, p)


static func set_viewer(x: float, z: float, load_r: float, detail_r: float) -> PackedByteArray:
	var p := PackedByteArray()
	p.resize(32)
	p.encode_double(0, x)
	p.encode_double(8, 0.0)
	p.encode_double(16, z)
	p.encode_float(24, load_r)
	p.encode_float(28, detail_r)
	return frame(T_SET_VIEWER, 0, p)


static func frame(type: int, req: int, payload: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var f := PackedByteArray()
	f.resize(HEADER)
	f.encode_u32(0, HEADER - 4 + payload.size())
	f.encode_u16(4, type)
	f.encode_u16(6, 0)
	f.encode_u32(8, req)
	f.append_array(payload)
	return f


static func ftype(f: PackedByteArray) -> int:
	return f.decode_u16(4)


static func freq(f: PackedByteArray) -> int:
	return f.decode_u32(8)


static func hello(req: int) -> PackedByteArray:
	var p := PackedByteArray()
	p.resize(4)
	p.encode_u32(0, PROTO_VERSION)
	return frame(T_HELLO, req, p)


static func generate(req: int, count: int, nfloats: int, seed: int) -> PackedByteArray:
	var p := PackedByteArray()
	p.resize(12)
	p.encode_u32(0, count)
	p.encode_u32(4, nfloats)
	p.encode_u32(8, seed)
	return frame(T_GENERATE, req, p)


static func stress(req: int, on: bool, live_mib: int, rate_mib_s: int) -> PackedByteArray:
	var p := PackedByteArray()
	p.resize(9)
	p.encode_u8(0, 1 if on else 0)
	p.encode_u32(1, live_mib)
	p.encode_u32(5, rate_mib_s)
	return frame(T_STRESS, req, p)


static func read_str(b: PackedByteArray, off: int) -> String:
	var n := b.decode_u16(off)
	return b.slice(off + 2, off + 2 + n).get_string_from_utf8()


## Expected float k of Blob seq (must match proofengine.BlobValue).
static func blob_value(seed: int, seq: int, k: int) -> float:
	return float((seed + seq * 7919 + k * 31) % 1048576) * 0.125


## Splits a byte stream into whole frames. The native transport always
## delivers whole frames; TCP delivers arbitrary chunks.
class Assembler:
	var _buf := PackedByteArray()
	var _off := 0

	func feed(chunk: PackedByteArray) -> void:
		if chunk.is_empty():
			return
		if _off >= _buf.size():
			_buf = chunk
			_off = 0
			return
		if _off > 0:
			_buf = _buf.slice(_off)
			_off = 0
		_buf.append_array(chunk)

	## Appends complete frames to out; returns how many.
	func drain(out: Array[PackedByteArray]) -> int:
		var count := 0
		var size := _buf.size()
		while size - _off >= 4:
			var n := _buf.decode_u32(_off) + 4
			if size - _off < n:
				break
			if _off == 0 and n == size:
				out.append(_buf)  # exactly one frame: no copy
			else:
				out.append(_buf.slice(_off, _off + n))
			_off += n
			count += 1
		if _off >= size:
			_buf = PackedByteArray()
			_off = 0
		return count
