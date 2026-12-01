package main

import (
	"os"
	"runtime"
	"runtime/debug"
	"strconv"
	"sync"
	"sync/atomic"

	"ultrareal/core/cabi/proofengine"
	"ultrareal/core/cabi/transport"
	"ultrareal/core/sim"
	"ultrareal/core/store"
	"ultrareal/core/wiring"
)

// Return codes of ur_init.
const (
	initOK         int32 = 0
	initAlreadyRun int32 = 1
)

// coreVersion is reported in HelloAck by the native core.
const coreVersion = "ultrareal-core native"

// Runtime settings for a Go core hosted inside the Godot process (see
// docs/reports/native-bridge.md, section 3.5): the core must leave CPU to
// Godot's main, render and physics threads.
const (
	// maxProcs caps GOMAXPROCS (generation workers = GOMAXPROCS-1) unless
	// the GOMAXPROCS environment variable is set.
	maxProcs = 4
	// envMemLimit sets a soft heap limit (bytes, or a GOMEMLIMIT-style
	// value such as "1536MiB") without touching the process environment
	// Godot uses; GOMEMLIMIT itself is honoured by the Go runtime as well.
	envMemLimit = "ULTRAREAL_GOMEMLIMIT"
)

// tuneRuntime applies the bounded-runtime defaults once per process and
// returns the number of generation workers to use.
var tuneRuntime = sync.OnceValue(func() int {
	if os.Getenv("GOMAXPROCS") == "" {
		runtime.GOMAXPROCS(max(2, min(maxProcs, runtime.NumCPU()/2)))
	}
	if v := os.Getenv(envMemLimit); v != "" {
		if n, ok := parseBytes(v); ok {
			debug.SetMemoryLimit(n)
		}
	}
	return max(1, runtime.GOMAXPROCS(0)-1)
})

// parseBytes parses "123", "64MiB", "2GiB", "512KiB".
func parseBytes(s string) (int64, bool) {
	mult := int64(1)
	for _, u := range []struct {
		suf string
		m   int64
	}{{"KiB", 1 << 10}, {"MiB", 1 << 20}, {"GiB", 1 << 30}, {"TiB", 1 << 40}, {"B", 1}} {
		if len(s) > len(u.suf) && s[len(s)-len(u.suf):] == u.suf {
			s, mult = s[:len(s)-len(u.suf)], u.m
			break
		}
	}
	n, err := strconv.ParseInt(s, 10, 64)
	if err != nil || n <= 0 {
		return 0, false
	}
	return n * mult, true
}

// newEngine builds the engine served by the native transport: the real
// simulation engine (the same wiring as cmd/ultrareal-sim), with the proof
// engine answering the reserved diagnostics range for transport benchmarks.
func newEngine() *sim.Engine {
	workers := tuneRuntime()
	return sim.New(wiring.Options(sim.Options{
		CoreVersion: coreVersion,
		Workers:     workers,
		Diagnostics: func(s sim.DiagSink) sim.Diagnostics { return proofengine.New(s) },
	}, store.Options{}))
}

// host holds the native transport state. A C ABI is process-global by
// nature, so exactly one host exists (see exports.go); everything else in
// this package is stateless.
type host struct {
	mu        sync.Mutex                 // serializes init/send/shutdown
	eng       atomic.Pointer[sim.Engine] // read lock-free by poll/pending
	badFrames atomic.Uint64
}

func (h *host) init() int32 {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.eng.Load() != nil {
		return initAlreadyRun
	}
	h.eng.Store(newEngine())
	return initOK
}

// send hands one frame to the engine, which copies it into a pooled buffer
// (frame may alias caller memory: nothing is retained). Malformed frames
// and frames sent while not initialized are dropped and counted.
func (h *host) send(frame []byte) {
	if transport.CheckFrame(frame) != nil {
		h.badFrames.Add(1)
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	e := h.eng.Load()
	if e == nil {
		h.badFrames.Add(1)
		return
	}
	e.Handle(frame)
}

// poll copies whole pending frames into dst; dst is never retained. It does
// not allocate.
func (h *host) poll(dst []byte) int {
	e := h.eng.Load()
	if e == nil {
		return 0
	}
	return e.PollInto(dst)
}

func (h *host) pending() int {
	e := h.eng.Load()
	if e == nil {
		return 0
	}
	return e.PendingLen()
}

// shutdown stops the engine deterministically: when it returns, every
// goroutine the core started (engine, generation workers, diagnostics) has
// exited and pending world changes are committed (unless persistence is
// disabled). Undelivered frames are dropped. Idempotent; init may be
// called again afterwards (the Go runtime itself stays loaded: the bridge
// pins the library so it is never unmapped while runtime threads exist).
func (h *host) shutdown() {
	h.mu.Lock()
	defer h.mu.Unlock()
	e := h.eng.Swap(nil)
	if e == nil {
		return
	}
	e.Close()
}

// main is required by -buildmode=c-archive/c-shared and never runs.
func main() {}
