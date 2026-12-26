// Package proto implements the core <-> client wire protocol described in
// docs/PROTOCOL.md: frame framing plus an encoder and decoder for every
// message.
//
// Encoders are append-style (AppendPayload / AppendMessage write into a
// caller-owned, reusable buffer and never allocate once it has grown).
// Decoders validate every length against the remaining input before
// allocating, so arbitrary bytes from the wire can never cause a panic or an
// oversized allocation.
package proto

import (
	"encoding/binary"
	"errors"
	"fmt"
	"io"
)

// Version is the protocol version carried in Hello / HelloAck. Version 2
// added in-flight debris (event DebrisMoving, section MOVING, SaveRequest)
// and the delivery order of SaveResult and Bye (see PROTOCOL.md).
const Version uint32 = 2

// HeaderSize is the size of the frame header including the u32 length.
const HeaderSize = 12

// MaxFrame is the largest allowed value of the u32 length field (the bytes
// following it: 8 header bytes + payload).
const MaxFrame = 64 << 20

// Type identifies a message.
type Type uint16

// Client -> core.
const (
	TypeHello        Type = 0x01
	TypeOpenWorld    Type = 0x02
	TypeSetViewer    Type = 0x03
	TypeReportEvents Type = 0x05
	TypeSave         Type = 0x06
	TypeGetStats     Type = 0x07
	TypeEnvControl   Type = 0x08
	TypeReset        Type = 0x09
	TypeShutdown     Type = 0x0A
	TypeTick         Type = 0x0B
	TypeSnapshotOp   Type = 0x0C
)

// Core -> client.
const (
	TypeHelloAck         Type = 0x81
	TypeWorldInfo        Type = 0x82
	TypeStructuralUpdate Type = 0x85
	TypeSaveResult       Type = 0x86
	TypeStats            Type = 0x87
	TypeEnvState         Type = 0x88
	TypeResetResult      Type = 0x89
	TypeBye              Type = 0x8A
	TypeSnapshotResult   Type = 0x8C
	TypeNpcBatch         Type = 0x8D
	TypeNpcIdentity      Type = 0x8E
	TypeNpcPlace         Type = 0x8F
	TypeChunkData        Type = 0x90
	TypeChunkDrop        Type = 0x91
	TypeVehicleBatch     Type = 0x94
)

// DiagFirst..DiagLast is the message type range reserved for diagnostics
// (transport benchmarks and proofs, both directions). Production clients
// never send them; a core without a diagnostics handler ignores them like
// any unknown type.
const (
	DiagFirst Type = 0xF0
	DiagLast  Type = 0xFF
)

var typeNames = map[Type]string{
	TypeHello: "Hello", TypeOpenWorld: "OpenWorld", TypeSetViewer: "SetViewer",
	TypeReportEvents: "ReportEvents", TypeSave: "Save", TypeGetStats: "GetStats",
	TypeEnvControl: "EnvControl", TypeReset: "Reset", TypeShutdown: "Shutdown",
	TypeTick: "Tick", TypeSnapshotOp: "SnapshotOp",
	TypeHelloAck: "HelloAck", TypeWorldInfo: "WorldInfo", TypeStructuralUpdate: "StructuralUpdate",
	TypeSaveResult: "SaveResult", TypeStats: "Stats", TypeEnvState: "EnvState",
	TypeResetResult: "ResetResult", TypeBye: "Bye", TypeSnapshotResult: "SnapshotResult",
	TypeNpcBatch: "NpcBatch", TypeNpcIdentity: "NpcIdentity", TypeNpcPlace: "NpcPlace", TypeVehicleBatch: "VehicleBatch", TypeChunkData: "ChunkData", TypeChunkDrop: "ChunkDrop",
	TypeGetOverview: "GetOverview", TypeOverview: "Overview",
	TypeObstacles: "Obstacles", TypeGetRoute: "GetRoute", TypeRoute: "Route",
	TypeSaveRequest: "SaveRequest",
}

// String returns the message name, or a hex number for unknown types.
func (t Type) String() string {
	if n, ok := typeNames[t]; ok {
		return n
	}
	return fmt.Sprintf("Type(0x%02x)", uint16(t))
}

// Errors returned by frame parsing and payload decoding.
var (
	ErrShort       = errors.New("proto: truncated input")
	ErrFrameSize   = errors.New("proto: frame length out of range")
	ErrUnknownType = errors.New("proto: unknown message type")
	ErrMalformed   = errors.New("proto: malformed payload")
)

// Frame is one decoded frame. Payload aliases the input buffer.
type Frame struct {
	Type    Type
	Flags   uint16
	Req     uint32
	Payload []byte
}

// BeginFrame appends a frame header with a placeholder length and returns
// the extended buffer and the offset of the frame start. Append the payload,
// then call EndFrame.
func BeginFrame(dst []byte, t Type, req uint32) ([]byte, int) {
	start := len(dst)
	dst = binary.LittleEndian.AppendUint32(dst, 0)
	dst = binary.LittleEndian.AppendUint16(dst, uint16(t))
	dst = binary.LittleEndian.AppendUint16(dst, 0)
	dst = binary.LittleEndian.AppendUint32(dst, req)
	return dst, start
}

// EndFrame patches the length field of the frame started at start.
func EndFrame(dst []byte, start int) []byte {
	binary.LittleEndian.PutUint32(dst[start:], uint32(len(dst)-start-4))
	return dst
}

// Message is implemented by every protocol message.
type Message interface {
	// MsgType returns the frame type of the message.
	MsgType() Type
	// AppendPayload appends the encoded payload (without frame header).
	AppendPayload(dst []byte) []byte
	// DecodePayload replaces the receiver's contents with the decoded payload.
	DecodePayload(p []byte) error
}

// AppendMessage appends a complete frame carrying m.
func AppendMessage(dst []byte, req uint32, m Message) []byte {
	dst, start := BeginFrame(dst, m.MsgType(), req)
	dst = m.AppendPayload(dst)
	return EndFrame(dst, start)
}

// ParseFrame parses the frame at the start of b. It returns the frame, the
// number of bytes it occupies, and ErrShort if b does not yet hold the whole
// frame (more data needed) or ErrFrameSize if the length field is invalid.
func ParseFrame(b []byte) (Frame, int, error) {
	if len(b) < 4 {
		return Frame{}, 0, ErrShort
	}
	n := binary.LittleEndian.Uint32(b)
	if n < HeaderSize-4 || n > MaxFrame {
		return Frame{}, 0, fmt.Errorf("%w: %d", ErrFrameSize, n)
	}
	total := int(n) + 4
	if len(b) < total {
		return Frame{}, 0, ErrShort
	}
	return Frame{
		Type:    Type(binary.LittleEndian.Uint16(b[4:])),
		Flags:   binary.LittleEndian.Uint16(b[6:]),
		Req:     binary.LittleEndian.Uint32(b[8:]),
		Payload: b[HeaderSize:total:total],
	}, total, nil
}

// Reader reads frames from a stream, reusing one buffer.
type Reader struct {
	r   io.Reader
	buf []byte
}

// NewReader returns a Reader on r. Wrap r in a bufio.Reader if it is a
// socket and frames are small.
func NewReader(r io.Reader) *Reader { return &Reader{r: r} }

// Next reads the next frame. The returned frame (including Payload) is only
// valid until the next call. Use Raw for the full frame bytes.
func (r *Reader) Next() (Frame, error) {
	if cap(r.buf) < HeaderSize {
		r.buf = make([]byte, 0, 64<<10)
	}
	r.buf = r.buf[:4]
	if _, err := io.ReadFull(r.r, r.buf); err != nil {
		return Frame{}, err
	}
	n := binary.LittleEndian.Uint32(r.buf)
	if n < HeaderSize-4 || n > MaxFrame {
		return Frame{}, fmt.Errorf("%w: %d", ErrFrameSize, n)
	}
	total := int(n) + 4
	if cap(r.buf) < total {
		nb := make([]byte, total)
		copy(nb, r.buf[:4])
		r.buf = nb
	}
	r.buf = r.buf[:total]
	if _, err := io.ReadFull(r.r, r.buf[4:]); err != nil {
		if err == io.EOF {
			err = io.ErrUnexpectedEOF
		}
		return Frame{}, err
	}
	f, _, err := ParseFrame(r.buf)
	return f, err
}

// Raw returns the complete bytes (with length prefix) of the frame most
// recently returned by Next. Valid until the next call.
func (r *Reader) Raw() []byte { return r.buf }

// Decode decodes a frame into a freshly allocated message of the right type.
// Hot paths should instead keep a message value and call DecodePayload.
func Decode(f Frame) (Message, error) {
	m := NewMessage(f.Type)
	if m == nil {
		return nil, fmt.Errorf("%w: %s", ErrUnknownType, f.Type)
	}
	if err := m.DecodePayload(f.Payload); err != nil {
		return nil, fmt.Errorf("decode %s: %w", f.Type, err)
	}
	return m, nil
}

// NewMessage returns a new zero message for t, or nil if t is unknown.
func NewMessage(t Type) Message {
	switch t {
	case TypeHello:
		return &Hello{}
	case TypeOpenWorld:
		return &OpenWorld{}
	case TypeSetViewer:
		return &SetViewer{}
	case TypeReportEvents:
		return &ReportEvents{}
	case TypeSave:
		return &Save{}
	case TypeGetStats:
		return &GetStats{}
	case TypeEnvControl:
		return &EnvControl{}
	case TypeReset:
		return &Reset{}
	case TypeShutdown:
		return &Shutdown{}
	case TypeTick:
		return &Tick{}
	case TypeSnapshotOp:
		return &SnapshotOp{}
	case TypeHelloAck:
		return &HelloAck{}
	case TypeWorldInfo:
		return &WorldInfo{}
	case TypeStructuralUpdate:
		return &StructuralUpdate{}
	case TypeSaveResult:
		return &SaveResult{}
	case TypeStats:
		return &Stats{}
	case TypeEnvState:
		return &EnvState{}
	case TypeResetResult:
		return &ResetResult{}
	case TypeBye:
		return &Bye{}
	case TypeSnapshotResult:
		return &SnapshotResult{}
	case TypeNpcBatch:
		return &NpcBatch{}
	case TypeNpcIdentity:
		return &NpcIdentity{}
	case TypeVehicleBatch:
		return &VehicleBatch{}
	case TypeNpcPlace:
		return &NpcPlace{}
	case TypeChunkData:
		return &ChunkData{}
	case TypeChunkDrop:
		return &ChunkDrop{}
	case TypeSaveRequest:
		return &SaveRequest{}
	case TypeGetOverview:
		return &GetOverview{}
	case TypeOverview:
		return &Overview{}
	case TypeObstacles:
		return &Obstacles{}
	case TypeGetRoute:
		return &GetRoute{}
	case TypeRoute:
		return &Route{}
	}
	return nil
}
