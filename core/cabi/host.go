package main

import (
	"sync"
	"sync/atomic"

	"ultrareal/core/cabi/proofengine"
	"ultrareal/core/cabi/transport"
)

// outboxLimit is the backpressure threshold of the native outbox: background
// production pauses while this many bytes wait for the client.
const outboxLimit = 32 << 20

// Return codes of ur_init.
const (
	initOK         int32 = 0
	initAlreadyRun int32 = 1
)

// newEngine builds the engine served by the native transport. This is the
// single line to change when core/sim.Engine replaces the proof engine.
func newEngine(out *transport.Outbox) transport.Engine { return proofengine.New(out) }

// host holds the native transport state. A C ABI is process-global by
// nature, so exactly one host exists (see exports.go); everything else in
// this package is stateless.
type host struct {
	mu        sync.Mutex // serializes init/send/shutdown (Engine.Handle must be serialized)
	eng       transport.Engine
	out       atomic.Pointer[transport.Outbox] // read lock-free by poll/pending
	badFrames atomic.Uint64
}

func (h *host) init() int32 {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.eng != nil {
		return initAlreadyRun
	}
	out := transport.NewOutbox(outboxLimit)
	h.eng = newEngine(out)
	h.out.Store(out)
	return initOK
}

// send hands one frame to the engine, which takes ownership of it. Malformed
// frames and frames sent while not initialized are dropped and counted.
func (h *host) send(frame []byte) {
	if transport.CheckFrame(frame) != nil {
		h.badFrames.Add(1)
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.eng == nil {
		h.badFrames.Add(1)
		return
	}
	h.eng.Handle(frame)
}

// poll copies whole pending frames into dst; dst is never retained.
func (h *host) poll(dst []byte) int {
	out := h.out.Load()
	if out == nil {
		return 0
	}
	return out.PollInto(dst)
}

func (h *host) pending() int {
	out := h.out.Load()
	if out == nil {
		return 0
	}
	return out.Pending()
}

// shutdown stops the engine and drops undelivered frames. Idempotent; init may
// be called again afterwards (the Go runtime itself stays loaded).
func (h *host) shutdown() {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.eng == nil {
		return
	}
	out := h.out.Swap(nil)
	out.Close() // wake producers blocked on backpressure
	h.eng.Close()
	h.eng = nil
}

// main is required by -buildmode=c-archive/c-shared and never runs.
func main() {}
