package proofengine

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"runtime"
	"sync"
	"sync/atomic"
	"time"

	"ultrareal/core/world"
)

// Sink receives the engine's outgoing frames; transport.Outbox implements it.
type Sink interface {
	// Push queues a background frame, blocking for backpressure.
	Push(ctx context.Context, frame []byte) error
	// PushReply queues a reply without blocking.
	PushReply(frame []byte)
}

// maxGenerators bounds concurrently running Generate jobs.
const maxGenerators = 4

// maxBlobFloats bounds one Blob (64 MiB frame limit, with margin).
const maxBlobFloats = 15 << 20

// Engine is the proof engine. Create it with New; it satisfies transport.Engine.
type Engine struct {
	out    Sink
	ctx    context.Context
	cancel context.CancelFunc
	wg     sync.WaitGroup
	slots  chan struct{} // generator concurrency limit

	// Touched only from Handle (serialized by the transport).
	rejected   bool // peer spoke another major protocol version
	handled    uint64
	stressStop context.CancelFunc

	stressAlloc atomic.Uint64 // bytes allocated by stress goroutines
}

// New returns a running engine publishing to out.
func New(out Sink) *Engine {
	ctx, cancel := context.WithCancel(context.Background())
	return &Engine{
		out:    out,
		ctx:    ctx,
		cancel: cancel,
		slots:  make(chan struct{}, maxGenerators),
	}
}

// Handle processes one client frame. It never blocks on the sink.
func (e *Engine) Handle(frame []byte) {
	typ, req, p := header(frame)
	e.handled++
	if e.rejected && typ != TypeHello {
		return
	}
	switch typ {
	case TypeHello:
		if len(p) < 4 {
			return
		}
		e.rejected = binary.LittleEndian.Uint32(p) != ProtoVersion
		e.out.PushReply(encodeHelloAck(req, world.GenVersion))
	case TypeEcho:
		r := newFrame(TypeEchoReply, req, len(p))
		copy(r[headerSize:], p)
		e.out.PushReply(r)
	case TypeGenerate:
		if len(p) < 12 {
			return
		}
		count := binary.LittleEndian.Uint32(p[0:])
		nfloats := min(binary.LittleEndian.Uint32(p[4:]), maxBlobFloats)
		seed := binary.LittleEndian.Uint32(p[8:])
		e.startGenerator(req, count, nfloats, seed)
	case TypeStress:
		if len(p) < 9 {
			return
		}
		e.setStress(p[0] != 0, binary.LittleEndian.Uint32(p[1:]), binary.LittleEndian.Uint32(p[5:]))
		e.out.PushReply(newFrame(TypeStressAck, req, 0))
	case TypeGetStats:
		e.out.PushReply(encodeStr(TypeStats, req, e.statsJSON()))
	case TypeShutdown:
		e.setStress(false, 0, 0)
		e.out.PushReply(newFrame(TypeBye, req, 0))
	}
	// Unknown types are ignored (forward compatibility).
}

// Close stops all generator and stress goroutines and waits for them.
func (e *Engine) Close() {
	e.cancel()
	e.wg.Wait()
}

// startGenerator produces count Blob frames on a background goroutine that
// is owned by the engine and stopped by Close.
func (e *Engine) startGenerator(genID, count, nfloats, seed uint32) {
	e.wg.Add(1)
	go func() {
		defer e.wg.Done()
		select {
		case e.slots <- struct{}{}:
		case <-e.ctx.Done():
			return
		}
		defer func() { <-e.slots }()
		for seq := range count {
			if e.out.Push(e.ctx, encodeBlob(genID, seq, seed, nfloats)) != nil {
				return
			}
		}
	}()
}

// setStress starts (replacing any running one) or stops the allocator.
func (e *Engine) setStress(on bool, liveMiB, rateMiBs uint32) {
	if e.stressStop != nil {
		e.stressStop()
		e.stressStop = nil
	}
	if !on || rateMiBs == 0 {
		return
	}
	ctx, stop := context.WithCancel(e.ctx)
	e.stressStop = stop
	e.wg.Add(1)
	go func() {
		defer e.wg.Done()
		e.stress(ctx, int(liveMiB), int(rateMiBs))
	}()
}

// node is a pointer-rich allocation so the GC has real marking work.
type node struct {
	next *node
	_    [6]uint64 // padding: the GC marks 56-byte nodes
}

const nodeSize = 56 // bytes per node on 64-bit platforms

// stress allocates rateMiBs MiB/s of linked nodes, keeping about liveMiB MiB
// reachable in a ring of lists so old ones become garbage.
func (e *Engine) stress(ctx context.Context, liveMiB, rateMiBs int) {
	const tick = 10 * time.Millisecond
	perTick := rateMiBs << 20 / int(time.Second/tick) / nodeSize
	ringLen := max(1, liveMiB<<20/max(1, perTick*nodeSize))
	ring := make([]*node, ringLen)
	t := time.NewTicker(tick)
	defer t.Stop()
	for i := 0; ; i++ {
		var head *node
		for range perTick {
			head = &node{next: head}
		}
		ring[i%ringLen] = head
		e.stressAlloc.Add(uint64(perTick * nodeSize))
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

func (e *Engine) statsJSON() string {
	var ms runtime.MemStats
	runtime.ReadMemStats(&ms)
	var maxPause uint64
	for _, p := range ms.PauseNs {
		maxPause = max(maxPause, p)
	}
	allocated := e.stressAlloc.Load()
	b, _ := json.Marshal(struct {
		NumGC          uint32 `json:"num_gc"`
		PauseTotalNs   uint64 `json:"pause_total_ns"`
		PauseMaxNs     uint64 `json:"pause_max_recent_ns"` // max of the last 256 STW pauses
		HeapAlloc      uint64 `json:"heap_alloc"`
		Sys            uint64 `json:"sys"`
		Goroutines     int    `json:"goroutines"`
		GOMAXPROCS     int    `json:"gomaxprocs"`
		Handled        uint64 `json:"handled"`
		StressAllocBts uint64 `json:"stress_alloc_bytes"`
		GoVersion      string `json:"go_version"`
	}{ms.NumGC, ms.PauseTotalNs, maxPause, ms.HeapAlloc, ms.Sys, runtime.NumGoroutine(),
		runtime.GOMAXPROCS(0), e.handled, allocated, runtime.Version()})
	return string(b)
}
