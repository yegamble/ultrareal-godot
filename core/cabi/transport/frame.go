// Package transport carries protocol frames between a frame-processing engine
// and one of the two integration mechanisms (native C ABI, loopback TCP).
//
// It knows only the frame envelope from docs/PROTOCOL.md (u32 len, u16 type,
// u16 flags, u32 req, payload); message semantics belong to the engine. It
// imports nothing Godot-specific.
package transport

import (
	"encoding/binary"
	"errors"
	"fmt"
	"io"
)

// Frame envelope constants (docs/PROTOCOL.md, "Frame").
const (
	// LenPrefix is the size of the u32 length prefix.
	LenPrefix = 4
	// HeaderSize is the full envelope size: len, type, flags, req.
	HeaderSize = 12
	// MaxFrame is the largest allowed frame including the length prefix.
	MaxFrame = 64 << 20
)

// Message types the transport itself must recognize.
const (
	TypeShutdown uint16 = 0x0A
)

// ErrFrame reports a malformed frame envelope.
var ErrFrame = errors.New("malformed frame")

// FrameType returns the type field of a complete frame (prefix included).
// The frame must have passed CheckFrame.
func FrameType(frame []byte) uint16 { return binary.LittleEndian.Uint16(frame[4:6]) }

// CheckFrame validates that b holds exactly one complete frame: the length
// prefix matches len(b)-4, the envelope is present and the size limit holds.
func CheckFrame(b []byte) error {
	if len(b) < HeaderSize {
		return fmt.Errorf("%w: %d bytes, need at least %d", ErrFrame, len(b), HeaderSize)
	}
	if len(b) > MaxFrame {
		return fmt.Errorf("%w: %d bytes exceeds max %d", ErrFrame, len(b), MaxFrame)
	}
	if n := binary.LittleEndian.Uint32(b); int(n) != len(b)-LenPrefix {
		return fmt.Errorf("%w: length prefix %d, actual %d", ErrFrame, n, len(b)-LenPrefix)
	}
	return nil
}

// ReadFrame reads one frame (prefix included) from r into a newly allocated
// slice owned by the caller.
func ReadFrame(r io.Reader) ([]byte, error) {
	var pre [LenPrefix]byte
	if _, err := io.ReadFull(r, pre[:]); err != nil {
		return nil, err
	}
	n := binary.LittleEndian.Uint32(pre[:])
	if n < HeaderSize-LenPrefix || n > MaxFrame-LenPrefix {
		return nil, fmt.Errorf("%w: length prefix %d", ErrFrame, n)
	}
	frame := make([]byte, LenPrefix+int(n))
	copy(frame, pre[:])
	if _, err := io.ReadFull(r, frame[LenPrefix:]); err != nil {
		return nil, fmt.Errorf("read frame body: %w", err)
	}
	return frame, nil
}
