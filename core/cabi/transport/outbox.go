package transport

import (
	"context"
	"errors"
	"sync"
)

// ErrClosed is returned by Outbox.Push after Close.
var ErrClosed = errors.New("outbox closed")

// Outbox is the bounded FIFO of frames travelling from the engine to the
// client. Producers (engine goroutines) push complete frames; the transport
// drains them by copying into caller-owned buffers. It is safe for concurrent
// use by any number of producers and one consumer.
//
// Backpressure: Push blocks while the queued bytes exceed the limit, so a slow
// client pauses background production. PushReply never blocks; it is meant
// for replies produced synchronously while handling a client request, which
// may run on the very thread that drains the outbox (the Godot main thread in
// the native transport) and therefore must not wait for it.
type Outbox struct {
	mu     sync.Mutex
	frames [][]byte // FIFO; frames[head:] are pending
	head   int
	bytes  int // pending bytes
	limit  int
	closed bool

	space chan struct{} // buffered(1): signalled when bytes decrease
	done  chan struct{} // closed by Close
	ready chan struct{} // buffered(1): signalled when a frame is queued or on close
}

// NewOutbox returns an outbox that applies backpressure above limitBytes.
func NewOutbox(limitBytes int) *Outbox {
	return &Outbox{
		limit: limitBytes,
		space: make(chan struct{}, 1),
		done:  make(chan struct{}),
		ready: make(chan struct{}, 1),
	}
}

func signal(c chan struct{}) {
	select {
	case c <- struct{}{}:
	default:
	}
}

// Push queues frame, taking ownership of it. It blocks while the outbox is
// over its limit (a frame is always admitted into an empty outbox, so frames
// larger than the limit still pass). It returns ctx.Err() or ErrClosed if it
// gives up.
func (o *Outbox) Push(ctx context.Context, frame []byte) error {
	for {
		o.mu.Lock()
		if o.closed {
			o.mu.Unlock()
			return ErrClosed
		}
		if o.bytes == 0 || o.bytes+len(frame) <= o.limit {
			o.appendLocked(frame)
			o.mu.Unlock()
			return nil
		}
		o.mu.Unlock()
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-o.space:
		case <-o.done:
		}
	}
}

// PushReply queues frame without waiting for space, taking ownership of it.
// Frames pushed after Close are dropped.
func (o *Outbox) PushReply(frame []byte) {
	o.mu.Lock()
	if !o.closed {
		o.appendLocked(frame)
	}
	o.mu.Unlock()
}

func (o *Outbox) appendLocked(frame []byte) {
	if o.head > 0 && o.head == len(o.frames) {
		// Fully drained: reuse the backing array from the start.
		clear(o.frames)
		o.frames = o.frames[:0]
		o.head = 0
	}
	o.frames = append(o.frames, frame)
	o.bytes += len(frame)
	signal(o.ready)
}

// Pending returns the size in bytes of the next pending frame, 0 if none.
func (o *Outbox) Pending() int {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.head == len(o.frames) {
		return 0
	}
	return len(o.frames[o.head])
}

// Stats returns the number of pending frames and bytes.
func (o *Outbox) Stats() (frames, bytes int) {
	o.mu.Lock()
	defer o.mu.Unlock()
	return len(o.frames) - o.head, o.bytes
}

// PollInto copies as many whole pending frames as fit into dst, in order, and
// returns the number of bytes written (0 if none pending or the next frame
// does not fit). The outbox never retains dst.
func (o *Outbox) PollInto(dst []byte) int {
	o.mu.Lock()
	n := 0
	for o.head < len(o.frames) {
		f := o.frames[o.head]
		if len(f) > len(dst)-n {
			break
		}
		n += copy(dst[n:], f)
		o.frames[o.head] = nil
		o.head++
		o.bytes -= len(f)
	}
	o.mu.Unlock()
	if n > 0 {
		signal(o.space)
	}
	return n
}

// Ready is signalled whenever a frame is queued and on Close. Consumers must
// re-check Pending after receiving from it; the signal coalesces.
func (o *Outbox) Ready() <-chan struct{} { return o.ready }

// Close wakes all blocked producers, makes further pushes fail and keeps
// already queued frames available for draining. It is idempotent.
func (o *Outbox) Close() {
	o.mu.Lock()
	if o.closed {
		o.mu.Unlock()
		return
	}
	o.closed = true
	o.mu.Unlock()
	close(o.done)
	signal(o.ready)
}
