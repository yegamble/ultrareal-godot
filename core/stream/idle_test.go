package stream

import (
	"context"
	"testing"
	"time"
)

// BenchmarkIdleViewerUpdates measures the CPU cost (all threads, from
// getrusage) of the per-frame SetViewer stream of a fly-through (40 m/s at
// 60 Hz: 0.67 m per update, 384 m load radius) on a 7-worker pool that is
// mostly idle: most updates need no new chunk. One op is one SetViewer
// followed by a pause (2 ms; a frame is 9-17 ms) so that idle workers and
// their OS threads really park, as they do between frames in the game. cpu-us/op includes the cost of every worker the update
// wakes and the occasional new edge chunk.
func BenchmarkIdleViewerUpdates(b *testing.B) {
	b.Run("floor", func(b *testing.B) { // the pause alone, no streamer: the measurement floor
		cpu0 := processCPU()
		for range b.N {
			time.Sleep(2 * time.Millisecond)
		}
		b.ReportMetric(float64((processCPU()-cpu0).Microseconds())/float64(b.N), "cpu-us/op")
	})
	b.Run("pool=7", benchIdleViewerUpdates)
}

func benchIdleViewerUpdates(b *testing.B) {
	fg := &fakeGen{}
	out := NewOutbox(64)
	s := New(Config{Workers: 7}, fg.gen, dropFrame, out)
	defer s.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go func() {
		for {
			f, err := out.Next(ctx)
			if err != nil {
				return
			}
			out.Recycle(f)
		}
	}()
	s.SetViewer(0, 0, 384, 96)
	for !s.Idle() {
		time.Sleep(time.Millisecond)
	}
	wake0 := s.Stats().IdleWakeups
	b.ReportAllocs()
	b.ResetTimer()
	cpu0 := processCPU()
	for i := 0; i < b.N; i++ {
		s.SetViewer(float64(i)*40.0/60.0, 0, 384, 96)
		time.Sleep(2 * time.Millisecond)
	}
	cpu := processCPU() - cpu0
	b.StopTimer()
	b.ReportMetric(float64(cpu.Microseconds())/float64(b.N), "cpu-us/op")
	b.ReportMetric(float64(s.Stats().IdleWakeups-wake0)/float64(b.N), "idle-wakes/op")
}

// TestIdleWorkersStayAsleep: viewer updates that need no generation wake no
// worker, and an update that needs k chunks wakes at most k workers.
func TestIdleWorkersStayAsleep(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 7}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(0, 0, 300, 64)
	waitFor(t, "initial set", func() bool { return s.Idle() && s.Stats().Generated > 0 })
	base := s.Stats().IdleWakeups
	for i := 0; i < 200; i++ { // stays inside the same chunk: nothing to do
		s.SetViewer(float64(i%20)*0.5, 0, 300, 64)
		time.Sleep(50 * time.Microsecond)
	}
	waitFor(t, "idle", s.Idle)
	if got := s.Stats().IdleWakeups - base; got != 0 {
		t.Fatalf("%d idle wakeups for 200 viewer updates without work, want 0", got)
	}
	gen0 := s.Stats().Generated
	s.SetViewer(70, 0, 300, 64)
	waitFor(t, "move", func() bool { return s.Idle() && s.Stats().Generated > gen0 })
	st := s.Stats()
	if w, g := st.IdleWakeups-base, st.Generated-gen0; w > g {
		t.Fatalf("%d idle wakeups for %d generated chunks", w, g)
	}
}
