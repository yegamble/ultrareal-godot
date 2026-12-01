package sim

import (
	"context"
)

// Diagnostics handles frames of the reserved diagnostics type range
// (proto.DiagFirst..proto.DiagLast): transport benchmarks and proofs that
// must run against the real engine on both transports. The engine hands
// such frames over without decoding them.
type Diagnostics interface {
	// Handle processes one complete frame (with its length prefix); it owns
	// frame. It is called on the engine goroutine and must not block.
	Handle(frame []byte)
	// Close stops every goroutine the handler started and waits for them.
	Close()
}

// DiagnosticsFactory builds the diagnostics handler of an engine; sink
// publishes into the engine's outbox.
type DiagnosticsFactory func(sink DiagSink) Diagnostics

// DiagSink publishes diagnostic frames: replies on the control lane,
// background frames on the bulk lane with the same backpressure as chunk
// data.
type DiagSink struct{ e *Engine }

// PushReply queues a reply without blocking; the sink takes ownership.
func (s DiagSink) PushReply(frame []byte) { s.e.out.PushControl(frame) }

// Push queues a background frame, blocking while the client is behind. It
// fails once ctx ends or the engine closes.
func (s DiagSink) Push(ctx context.Context, frame []byte) error {
	if err := s.e.out.Reserve(ctx); err != nil {
		return err
	}
	s.e.out.PushReserved(frame)
	return nil
}
