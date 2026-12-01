// Package proofengine is a small frame echo / generator engine used to prove
// and measure the Godot<->Go integration mechanisms before the real
// simulation engine (core/sim) is plugged in behind the same
// transport.Engine interface.
//
// It speaks the real Hello/HelloAck, GetStats/Stats and Shutdown/Bye
// messages of docs/PROTOCOL.md plus a few proof-only diagnostic messages in
// the 0xF0..0xFF type range (ignored by real clients and cores, since unknown
// types are ignored):
//
//	0xF0 Echo      client->core  arbitrary payload           -> 0xF1 EchoReply (same payload, same req)
//	0xF2 Generate  client->core  u32 count, u32 nfloats, u32 seed
//	               -> count pushes of 0xF3 Blob produced on a background goroutine
//	0xF3 Blob      core->client  u32 gen_id (req of Generate), u32 seq, u32 seed, u32 nfloats, f32[nfloats]
//	               value k = float32((seed + seq*7919 + k*31) mod 2^20) * 0.125 (exact in float32)
//	0xF4 Stress    client->core  u8 on, u32 live_mib, u32 alloc_mib_per_s -> 0xF5 StressAck (req echoed)
//	               starts/stops a background goroutine that allocates pointer-rich garbage
//
// The package imports nothing Godot-specific.
package proofengine

import (
	"encoding/binary"
	"math"
)

// Message types.
const (
	TypeHello     uint16 = 0x01
	TypeGetStats  uint16 = 0x07
	TypeShutdown  uint16 = 0x0A
	TypeHelloAck  uint16 = 0x81
	TypeStats     uint16 = 0x87
	TypeBye       uint16 = 0x8A
	TypeEcho      uint16 = 0xF0
	TypeEchoReply uint16 = 0xF1
	TypeGenerate  uint16 = 0xF2
	TypeBlob      uint16 = 0xF3
	TypeStress    uint16 = 0xF4
	TypeStressAck uint16 = 0xF5
)

// ProtoVersion is the protocol version this engine speaks.
const ProtoVersion uint32 = 1

// CoreVersion is reported in HelloAck.
const CoreVersion = "ultrareal-proof-engine/1"

const headerSize = 12

// newFrame allocates a frame with room for payloadLen bytes and fills the envelope.
func newFrame(typ uint16, req uint32, payloadLen int) []byte {
	f := make([]byte, headerSize+payloadLen)
	binary.LittleEndian.PutUint32(f[0:], uint32(len(f)-4))
	binary.LittleEndian.PutUint16(f[4:], typ)
	binary.LittleEndian.PutUint16(f[6:], 0)
	binary.LittleEndian.PutUint32(f[8:], req)
	return f
}

// header decodes the envelope of a frame that passed transport.CheckFrame.
func header(f []byte) (typ uint16, req uint32, payload []byte) {
	return binary.LittleEndian.Uint16(f[4:]), binary.LittleEndian.Uint32(f[8:]), f[headerSize:]
}

// BlobValue returns float k of Blob seq for a generator seeded with seed.
func BlobValue(seed, seq, k uint32) float32 {
	return float32((uint64(seed)+uint64(seq)*7919+uint64(k)*31)%(1<<20)) * 0.125
}

// encodeBlob builds one 0xF3 Blob push frame.
func encodeBlob(genID, seq, seed, nfloats uint32) []byte {
	f := newFrame(TypeBlob, 0, 16+4*int(nfloats))
	p := f[headerSize:]
	binary.LittleEndian.PutUint32(p[0:], genID)
	binary.LittleEndian.PutUint32(p[4:], seq)
	binary.LittleEndian.PutUint32(p[8:], seed)
	binary.LittleEndian.PutUint32(p[12:], nfloats)
	d := p[16:]
	for k := range nfloats {
		binary.LittleEndian.PutUint32(d[4*k:], math.Float32bits(BlobValue(seed, seq, k)))
	}
	return f
}

// encodeHelloAck builds HelloAck: u32 proto_version, u32 gen_version, str core_version.
func encodeHelloAck(req, genVersion uint32) []byte {
	f := newFrame(TypeHelloAck, req, 4+4+2+len(CoreVersion))
	p := f[headerSize:]
	binary.LittleEndian.PutUint32(p[0:], ProtoVersion)
	binary.LittleEndian.PutUint32(p[4:], genVersion)
	putStr(p[8:], CoreVersion)
	return f
}

// encodeStr builds a frame whose payload is a single protocol str.
func encodeStr(typ uint16, req uint32, s string) []byte {
	f := newFrame(typ, req, 2+len(s))
	putStr(f[headerSize:], s)
	return f
}

func putStr(dst []byte, s string) {
	binary.LittleEndian.PutUint16(dst, uint16(len(s)))
	copy(dst[2:], s)
}
