// Package stream decides which chunks a viewer needs, generates them on a
// bounded prioritized worker pool and queues the resulting frames in a
// bounded outbox.
package stream

import (
	"context"
	"errors"
	"slices"
	"sync"
	"sync/atomic"

	"ultrareal/core/world"
)

// ErrClosed is returned by Outbox operations after Close.
var ErrClosed = errors.New("stream: outbox closed")

// Outbox is the queue of frames waiting to be sent to the client. It has two
// FIFO lanes:
//
//   - control: replies and small pushes; never blocks the producer (its size
//     is bounded by the client's own request rate);
//   - bulk: ChunkData and ChunkDrop, in one FIFO so that a drop can never
//     overtake the data of the same chunk. ChunkData frames need a
//     reservation (at most MaxBulk outstanding): generation stalls when the
//     client falls behind instead of queueing frames without bound. Drops
//     are tiny and do not count against the bound.
//
// Control frames are delivered before bulk frames.
type Outbox struct {
	maxBulk int

	mu       sync.Mutex
	changed  chan struct{} // closed and replaced on every state change
	ctrl     fifo
	bulk     fifo
	reserved int // ChunkData frames reserved or queued
	closed   bool

	pool     bufPool
	sent     atomic.Int64
	sentByte atomic.Int64
}

// NewOutbox returns an outbox whose bulk lane holds at most maxBulk
// ChunkData frames (minimum 1).
func NewOutbox(maxBulk int) *Outbox {
	return &Outbox{maxBulk: max(1, maxBulk), changed: make(chan struct{})}
}

func (o *Outbox) signalLocked() {
	close(o.changed)
	o.changed = make(chan struct{})
}

// PushControl queues a control frame. The outbox takes ownership of f.
func (o *Outbox) PushControl(f []byte) {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.closed {
		return
	}
	o.ctrl.push(f, chunkTag{})
	o.signalLocked()
}

// PushControlAfter queues a small control frame about chunks cs (a
// StructuralUpdate of a building) so that it never overtakes a frame of
// those chunks queued before it: it goes into the bulk lane right after
// the last queued frame tagged with one of cs (frames and earlier fenced
// control frames), or into the control lane when there is none. The
// client thus never applies the update and then an older chunk frame of
// the same chunk. No reservation is used (like drops).
func (o *Outbox) PushControlAfter(f []byte, cs []world.ChunkCoord) {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.closed {
		return
	}
	if i := o.bulk.lastTagged(cs); i >= 0 {
		o.bulk.insertAfter(i, f, o.bulk.tag[i])
	} else {
		o.ctrl.push(f, chunkTag{})
	}
	o.signalLocked()
}

// Reserve blocks until a ChunkData frame may be queued, ctx ends or the
// outbox closes. Every successful Reserve must be followed by exactly one
// PushReserved or Unreserve.
func (o *Outbox) Reserve(ctx context.Context) error {
	for {
		o.mu.Lock()
		if o.closed {
			o.mu.Unlock()
			return ErrClosed
		}
		if o.reserved < o.maxBulk {
			o.reserved++
			o.mu.Unlock()
			return nil
		}
		ch := o.changed
		o.mu.Unlock()
		select {
		case <-ch:
		case <-ctx.Done():
			return ctx.Err()
		}
	}
}

// Unreserve returns a reservation that will not be used.
func (o *Outbox) Unreserve() {
	o.mu.Lock()
	o.reserved--
	o.signalLocked()
	o.mu.Unlock()
}

// PushReserved queues a ChunkData frame using a reservation. Never blocks.
func (o *Outbox) PushReserved(f []byte) { o.pushReserved(f, chunkTag{}) }

// PushReservedFor is PushReserved for a frame of chunk c (see
// PushControlAfter).
func (o *Outbox) PushReservedFor(f []byte, c world.ChunkCoord) { o.pushReserved(f, chunkTag{c, true}) }

func (o *Outbox) pushReserved(f []byte, t chunkTag) {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.closed {
		o.reserved--
		return
	}
	o.bulk.push(f, t)
	o.signalLocked()
}

// PushDrop queues a small bulk-lane frame (ChunkDrop) without reservation.
func (o *Outbox) PushDrop(f []byte) { o.pushDrop(f, chunkTag{}) }

// PushDropFor is PushDrop for the drop of chunk c.
func (o *Outbox) PushDropFor(f []byte, c world.ChunkCoord) { o.pushDrop(f, chunkTag{c, true}) }

func (o *Outbox) pushDrop(f []byte, t chunkTag) {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.closed {
		return
	}
	o.bulk.pushDrop(f, t)
	o.signalLocked()
}

// PurgeBulk discards every queued bulk frame (world switch). Reservations
// held by producers stay valid.
func (o *Outbox) PurgeBulk() {
	o.mu.Lock()
	defer o.mu.Unlock()
	for {
		f, isData, ok := o.bulk.pop()
		if !ok {
			break
		}
		if isData {
			o.reserved--
		}
		o.recycle(f)
	}
	o.signalLocked()
}

func (o *Outbox) popLocked() ([]byte, bool) {
	if f, _, ok := o.ctrl.pop(); ok {
		return f, true
	}
	if f, isData, ok := o.bulk.pop(); ok {
		if isData {
			o.reserved--
		}
		o.signalLocked()
		return f, true
	}
	return nil, false
}

// TryNext returns the next frame without blocking. The caller owns it and
// may hand it back with Recycle once written.
func (o *Outbox) TryNext() ([]byte, bool) {
	o.mu.Lock()
	defer o.mu.Unlock()
	f, ok := o.popLocked()
	if ok {
		o.sent.Add(1)
		o.sentByte.Add(int64(len(f)))
	}
	return f, ok
}

// Next blocks until a frame is available, ctx ends or the outbox is closed
// and empty.
func (o *Outbox) Next(ctx context.Context) ([]byte, error) {
	for {
		o.mu.Lock()
		f, ok := o.popLocked()
		closed := o.closed
		ch := o.changed
		o.mu.Unlock()
		if ok {
			o.sent.Add(1)
			o.sentByte.Add(int64(len(f)))
			return f, nil
		}
		if closed {
			return nil, ErrClosed
		}
		select {
		case <-ch:
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
}

// PollInto copies as many whole frames as fit into dst, in delivery order,
// recycles their buffers and returns the bytes written (0 if none is queued
// or the next frame does not fit: see PeekLen). It never blocks and does not
// allocate. The outbox never retains dst.
func (o *Outbox) PollInto(dst []byte) int {
	n := 0
	o.mu.Lock()
	for {
		f, ok := o.ctrl.peek()
		if !ok {
			f, ok = o.bulk.peek()
		}
		if !ok || len(f) > len(dst)-n {
			break
		}
		f, _ = o.popLocked()
		n += copy(dst[n:], f)
		o.sent.Add(1)
		o.sentByte.Add(int64(len(f)))
		o.recycle(f)
	}
	o.mu.Unlock()
	return n
}

// PeekLen returns the size of the next frame, 0 if none.
func (o *Outbox) PeekLen() int {
	o.mu.Lock()
	defer o.mu.Unlock()
	if f, ok := o.ctrl.peek(); ok {
		return len(f)
	}
	if f, ok := o.bulk.peek(); ok {
		return len(f)
	}
	return 0
}

// Close wakes all waiters; queued frames stay readable by Next/TryNext.
func (o *Outbox) Close() {
	o.mu.Lock()
	defer o.mu.Unlock()
	if !o.closed {
		o.closed = true
		o.signalLocked()
	}
}

// Depth returns the number of queued control and bulk frames.
func (o *Outbox) Depth() (control, bulk int) {
	o.mu.Lock()
	defer o.mu.Unlock()
	return o.ctrl.len(), o.bulk.len()
}

// Sent returns how many frames and bytes have been taken out of the outbox.
func (o *Outbox) Sent() (frames, bytes int64) { return o.sent.Load(), o.sentByte.Load() }

// GetBuf returns an empty buffer for building a frame (pooled).
func (o *Outbox) GetBuf() []byte { return o.pool.get() }

// Recycle returns a frame buffer to the pool after it has been written.
func (o *Outbox) Recycle(f []byte) { o.recycle(f) }

func (o *Outbox) recycle(f []byte) { o.pool.put(f) }

// bufPool is a bounded free list of frame buffers. Unlike sync.Pool it
// stores slices without boxing them, so getting and returning a buffer
// never allocates once the pool is warm.
type bufPool struct {
	mu    sync.Mutex
	free  [][]byte
	bytes int
}

const (
	poolMinCap   = 1 << 10  // smaller buffers are not worth keeping
	poolMaxCap   = 8 << 20  // nor are huge ones
	poolMaxBytes = 64 << 20 // total capacity kept
	poolMaxBufs  = 1024
	newBufCap    = 64 << 10
)

func (p *bufPool) get() []byte {
	p.mu.Lock()
	if n := len(p.free); n > 0 {
		b := p.free[n-1]
		p.free[n-1] = nil
		p.free = p.free[:n-1]
		p.bytes -= cap(b)
		p.mu.Unlock()
		return b[:0]
	}
	p.mu.Unlock()
	return make([]byte, 0, newBufCap)
}

func (p *bufPool) put(b []byte) {
	if cap(b) < poolMinCap || cap(b) > poolMaxCap {
		return
	}
	p.mu.Lock()
	if len(p.free) < poolMaxBufs && p.bytes+cap(b) <= poolMaxBytes {
		p.free = append(p.free, b[:0])
		p.bytes += cap(b)
	}
	p.mu.Unlock()
}

// fifo is a slice-backed queue; isData marks frames holding a reservation,
// tag the chunk a bulk frame belongs to (for PushControlAfter).
type fifo struct {
	buf  [][]byte
	data []bool
	tag  []chunkTag
	head int
}

type chunkTag struct {
	c  world.ChunkCoord
	ok bool
}

func (q *fifo) push(f []byte, t chunkTag) {
	q.buf, q.data, q.tag = append(q.buf, f), append(q.data, true), append(q.tag, t)
}
func (q *fifo) pushDrop(f []byte, t chunkTag) {
	q.buf, q.data, q.tag = append(q.buf, f), append(q.data, false), append(q.tag, t)
}
func (q *fifo) len() int { return len(q.buf) - q.head }

// lastTagged returns the index of the last queued frame tagged with one of
// cs, -1 if none.
func (q *fifo) lastTagged(cs []world.ChunkCoord) int {
	for i := len(q.buf) - 1; i >= q.head; i-- {
		if q.tag[i].ok && slices.Contains(cs, q.tag[i].c) {
			return i
		}
	}
	return -1
}

// insertAfter queues f (no reservation) right after index i.
func (q *fifo) insertAfter(i int, f []byte, t chunkTag) {
	q.buf = slices.Insert(q.buf, i+1, f)
	q.data = slices.Insert(q.data, i+1, false)
	q.tag = slices.Insert(q.tag, i+1, t)
}

func (q *fifo) peek() ([]byte, bool) {
	if q.head == len(q.buf) {
		return nil, false
	}
	return q.buf[q.head], true
}

func (q *fifo) pop() ([]byte, bool, bool) {
	if q.head == len(q.buf) {
		return nil, false, false
	}
	f, d := q.buf[q.head], q.data[q.head]
	q.buf[q.head] = nil
	q.head++
	if q.head == len(q.buf) {
		q.buf, q.data, q.tag, q.head = q.buf[:0], q.data[:0], q.tag[:0], 0
	} else if q.head > 1024 && q.head*2 > len(q.buf) {
		n := copy(q.buf, q.buf[q.head:])
		copy(q.data, q.data[q.head:])
		copy(q.tag, q.tag[q.head:])
		clear(q.buf[n:])
		q.buf, q.data, q.tag, q.head = q.buf[:n], q.data[:n], q.tag[:n], 0
	}
	return f, d, true
}
