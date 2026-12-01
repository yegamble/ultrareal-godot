package transport

// Engine is the frame processor behind both transports. It is the seam where
// the real simulation engine (core/sim) plugs in; the transports only move
// bytes and never interpret messages beyond the envelope (and Shutdown, to
// know when to stop).
//
// An Engine is built around the Outbox it publishes to (see NewEngineFunc).
type Engine interface {
	// Handle processes one complete client frame whose envelope passed
	// CheckFrame. The engine takes ownership of frame. Calls are serialized
	// by the transport. Handle must never block on the outbox: replies go
	// through Outbox.PushReply; bulk/background output is produced on the
	// engine's own goroutines with Outbox.Push.
	Handle(frame []byte)
	// Close stops every goroutine the engine started. No pushes happen after
	// it returns. It is idempotent.
	Close()
}

// NewEngineFunc constructs an engine that publishes to out.
type NewEngineFunc func(out *Outbox) Engine
