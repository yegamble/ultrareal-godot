package main

import (
	"bytes"
	"encoding/binary"
	"testing"
	"time"
)

func hello(req uint32) []byte {
	f := make([]byte, 16)
	binary.LittleEndian.PutUint32(f, 12)
	binary.LittleEndian.PutUint16(f[4:], 0x01)
	binary.LittleEndian.PutUint32(f[8:], req)
	binary.LittleEndian.PutUint32(f[12:], 1)
	return f
}

func pollAll(t *testing.T, h *host, want int) []byte {
	t.Helper()
	var got []byte
	deadline := time.Now().Add(5 * time.Second)
	for len(got) < want {
		if time.Now().After(deadline) {
			t.Fatalf("got %d of %d bytes", len(got), want)
		}
		p := h.pending()
		if p == 0 {
			time.Sleep(time.Millisecond)
			continue
		}
		buf := make([]byte, p+100)
		n := h.poll(buf)
		got = append(got, buf[:n]...)
	}
	return got
}

func TestHostLifecycle(t *testing.T) {
	var h host
	if h.pending() != 0 || h.poll(make([]byte, 64)) != 0 {
		t.Fatal("output before init")
	}
	h.send(hello(1)) // dropped: not initialized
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
	h.send(hello(9))
	ack := pollAll(t, &h, 42)
	if binary.LittleEndian.Uint16(ack[4:]) != 0x81 || binary.LittleEndian.Uint32(ack[8:]) != 9 {
		t.Fatalf("HelloAck = %x", ack)
	}
	// Background generation, then shutdown with frames still queued and a producer blocked.
	gen := make([]byte, 24)
	binary.LittleEndian.PutUint32(gen, 20)
	binary.LittleEndian.PutUint16(gen[4:], 0xF2)
	binary.LittleEndian.PutUint32(gen[12:], 1000)  // count
	binary.LittleEndian.PutUint32(gen[16:], 1<<20) // 4 MiB per blob: exceeds the outbox limit quickly
	h.send(gen)
	time.Sleep(50 * time.Millisecond)
	done := make(chan struct{})
	go func() { h.shutdown(); close(done) }()
	select {
	case <-done:
	case <-time.After(5 * time.Second):
		t.Fatal("shutdown hangs with a producer blocked on backpressure")
	}
	h.shutdown() // idempotent
	if h.pending() != 0 {
		t.Fatal("frames visible after shutdown")
	}
	// Re-init works and starts clean.
	if h.init() != initOK {
		t.Fatal("re-init failed")
	}
	defer h.shutdown()
	h.send(hello(10))
	ack2 := pollAll(t, &h, 42)
	if !bytes.Equal(ack2[12:], ack[12:]) || binary.LittleEndian.Uint32(ack2[8:]) != 10 {
		t.Fatalf("second session HelloAck = %x", ack2)
	}
}
