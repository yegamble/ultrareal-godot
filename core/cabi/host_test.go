package main

import (
	"encoding/binary"
	"runtime"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// pollFrames polls until cond accepts the frames received so far.
func pollFrames(t *testing.T, h *host, what string, cond func([]proto.Message) bool) []proto.Message {
	t.Helper()
	var got []proto.Message
	buf := make([]byte, 8<<20)
	// Creating the world (full erosion) takes 25-50 s under -race on a
	// loaded 8-core machine (also before wave 3): 60 s was too tight.
	deadline := time.Now().Add(180 * time.Second)
	for !cond(got) {
		if time.Now().After(deadline) {
			t.Fatalf("timeout waiting for %s (%d messages)", what, len(got))
		}
		n := h.poll(buf)
		if n == 0 {
			if p := h.pending(); p > len(buf) {
				buf = make([]byte, p)
			}
			time.Sleep(time.Millisecond)
			continue
		}
		for b := buf[:n]; len(b) > 0; {
			f, used, err := proto.ParseFrame(b)
			if err != nil {
				t.Fatal(err)
			}
			if f.Type >= proto.DiagFirst {
				got = append(got, &diagMsg{typ: f.Type, req: f.Req, n: len(f.Payload)})
			} else if m, err := proto.Decode(f); err == nil {
				got = append(got, m)
			}
			b = b[used:]
		}
	}
	return got
}

type diagMsg struct {
	typ proto.Type
	req uint32
	n   int
}

func (*diagMsg) MsgType() proto.Type           { return proto.DiagFirst }
func (*diagMsg) AppendPayload(d []byte) []byte { return d }
func (*diagMsg) DecodePayload(p []byte) error  { return nil }
func count[T proto.Message](ms []proto.Message) int {
	n := 0
	for _, m := range ms {
		if _, ok := m.(T); ok {
			n++
		}
	}
	return n
}

func frame(m proto.Message, req uint32) []byte { return proto.AppendMessage(nil, req, m) }

func diagFrame(typ proto.Type, req uint32, payload []byte) []byte {
	f := make([]byte, 12, 12+len(payload))
	binary.LittleEndian.PutUint32(f, uint32(8+len(payload)))
	binary.LittleEndian.PutUint16(f[4:], uint16(typ))
	binary.LittleEndian.PutUint32(f[8:], req)
	return append(f, payload...)
}

// TestNativeHostServesRealEngine: the C ABI host runs the real engine
// (HelloAck with the current gen version, a streamed world), the proof
// engine answers the diagnostics range, and shutdown is deterministic:
// it returns with a producer blocked on backpressure and leaves no core
// goroutine behind; init works again afterwards.
func TestNativeHostServesRealEngine(t *testing.T) {
	base := runtime.NumGoroutine()
	var h host
	if h.pending() != 0 || h.poll(make([]byte, 64)) != 0 {
		t.Fatal("output before init")
	}
	h.send(frame(&proto.Hello{ProtoVersion: proto.Version}, 1)) // dropped: not initialized
	if got := h.init(); got != initOK {
		t.Fatalf("init = %d", got)
	}
	if got := h.init(); got != initAlreadyRun {
		t.Fatalf("second init = %d", got)
	}
	h.send([]byte{1, 2, 3}) // malformed: dropped
	if h.badFrames.Load() != 2 {
		t.Fatalf("badFrames = %d, want 2", h.badFrames.Load())
	}
	h.send(frame(&proto.Hello{ProtoVersion: proto.Version}, 9))
	ms := pollFrames(t, &h, "HelloAck", func(ms []proto.Message) bool { return count[*proto.HelloAck](ms) == 1 })
	ack := ms[0].(*proto.HelloAck)
	if ack.GenVersion != world.GenVersion || ack.CoreVersion != coreVersion {
		t.Fatalf("HelloAck %+v", ack)
	}

	// A real world: open in memory and stream a few chunks.
	h.send(frame(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: `{"seed":"3","preset":"small"}`}, 2))
	ms = pollFrames(t, &h, "WorldInfo", func(ms []proto.Message) bool { return count[*proto.WorldInfo](ms) == 1 })
	if wi := ms[0].(*proto.WorldInfo); !wi.OK {
		t.Fatalf("open: %s", wi.Error)
	}
	h.send(frame(&proto.SetViewer{LoadRadiusM: 64, DetailRadius: 32}, 0))
	pollFrames(t, &h, "chunks", func(ms []proto.Message) bool { return count[*proto.ChunkData](ms) >= 4 })

	// Diagnostics: echo, and blobs produced on a goroutine.
	h.send(diagFrame(0xF0, 5, []byte("ping")))
	pollFrames(t, &h, "echo", func(ms []proto.Message) bool {
		for _, m := range ms {
			if d, ok := m.(*diagMsg); ok && d.typ == 0xF1 && d.req == 5 && d.n == 4 {
				return true
			}
		}
		return false
	})
	gen := make([]byte, 12)
	binary.LittleEndian.PutUint32(gen, 1000)      // count
	binary.LittleEndian.PutUint32(gen[4:], 1<<20) // 4 MiB per blob: backpressure quickly
	h.send(diagFrame(0xF2, 6, gen))
	time.Sleep(100 * time.Millisecond)

	done := make(chan struct{})
	go func() { h.shutdown(); close(done) }()
	select {
	case <-done:
	case <-time.After(10 * time.Second):
		t.Fatal("shutdown hangs with a producer blocked on backpressure")
	}
	h.shutdown() // idempotent
	if h.pending() != 0 {
		t.Fatal("frames visible after shutdown")
	}
	// Every goroutine the core started is gone when shutdown returns.
	// (A goroutine that signalled its WaitGroup may still be returning:
	// allow it a moment to vanish.)
	for i := 0; i < 200 && runtime.NumGoroutine() > base; i++ {
		time.Sleep(10 * time.Millisecond)
	}
	if n := runtime.NumGoroutine(); n > base {
		buf := make([]byte, 1<<16)
		t.Fatalf("%d goroutines after shutdown, %d before init:\n%s", n, base, buf[:runtime.Stack(buf, true)])
	}

	if h.init() != initOK {
		t.Fatal("re-init failed")
	}
	defer h.shutdown()
	h.send(frame(&proto.Hello{ProtoVersion: proto.Version}, 10))
	pollFrames(t, &h, "second HelloAck", func(ms []proto.Message) bool { return count[*proto.HelloAck](ms) == 1 })
}

// TestNativeSendPollDoNotAllocate: ur_send and ur_poll stay allocation-free
// in steady state (pooled frame buffers), as the bridge report recommends.
func TestNativeSendPollDoNotAllocate(t *testing.T) {
	var h host
	h.init()
	defer h.shutdown()
	tick := frame(&proto.Tick{DT: 0.016}, 0)
	stats := frame(&proto.GetStats{}, 1)
	buf := make([]byte, 1<<20)
	h.send(stats)
	pollFrames(t, &h, "stats", func(ms []proto.Message) bool { return count[*proto.Stats](ms) == 1 })
	for range 100 { // warm the pools
		h.send(tick)
		h.poll(buf)
	}
	time.Sleep(50 * time.Millisecond)
	if a := testing.AllocsPerRun(1000, func() { h.send(tick) }); a > 0.05 {
		t.Errorf("send allocates %.2f per call", a)
	}
	if a := testing.AllocsPerRun(1000, func() { h.poll(buf) }); a > 0 {
		t.Errorf("poll allocates %.2f per call", a)
	}
}

func TestParseBytes(t *testing.T) {
	for in, want := range map[string]int64{"123": 123, "64MiB": 64 << 20, "2GiB": 2 << 30, "512KiB": 512 << 10, "10B": 10} {
		if got, ok := parseBytes(in); !ok || got != want {
			t.Errorf("%q = %d %v", in, got, ok)
		}
	}
	for _, in := range []string{"", "x", "-5", "1.5GiB", "GiB"} {
		if _, ok := parseBytes(in); ok {
			t.Errorf("%q parsed", in)
		}
	}
}
