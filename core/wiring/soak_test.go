package wiring

import (
	"math"
	"os"
	"runtime"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// TestSoakFlyAround is the resource-cleanup check: a viewer flies loops over
// a persistent suburb for ULTRAREAL_SOAK (e.g. "3m") of wall time while the
// client reports events (prop moves, building damage, terrain edits,
// vegetation), ticks the clock, saves and autosaves. Goroutines, heap (after
// GC) and outbox depth must stay bounded. Skipped unless ULTRAREAL_SOAK is
// set (and under -short).
func TestSoakFlyAround(t *testing.T) {
	d, err := time.ParseDuration(os.Getenv("ULTRAREAL_SOAK"))
	if err != nil || d <= 0 || testing.Short() {
		t.Skip("set ULTRAREAL_SOAK=3m to run the soak test")
	}
	dir := t.TempDir()
	opts := Options(sim.Options{TerrainOptions: testTerrain, Workers: 3, AutosaveInterval: 20 * time.Second}, store.Options{})
	e := sim.New(opts)
	defer e.Close()
	c := client(t, e)
	in := parseInfo(t, c.MustOpen(proto.OpenCreate, dir, suburbCfg(world.PersistPersistent)))
	cx, cz := in.Spawn[0], in.Spawn[2]

	type sample struct {
		t                   time.Duration
		goroutines          int
		heapMB              float64
		ctrl, bulk, maxBulk int
		chunks              int
		events, saves       int64
	}
	measure := func(el time.Duration, maxBulk int) sample {
		runtime.GC()
		st := e.Stats()
		return sample{el, runtime.NumGoroutine(), float64(st.HeapBytes) / (1 << 20), st.OutboxControl, st.OutboxBulk, maxBulk,
			len(c.Chunks), st.EventsApplied + st.EventsInvalid, st.Saves}
	}
	start := time.Now()
	var samples []sample
	nextSample := time.Duration(0)
	maxBulk := 0
	step := 0
	const frame = 16 * time.Millisecond // a 60 Hz client: one step per frame
	for time.Since(start) < d {
		step++
		if wait := time.Duration(step)*frame - time.Since(start); wait > 0 {
			time.Sleep(wait)
		}
		a := float64(step) * 0.0008            // ~15 m/s along the loop
		r := 150 + 250*math.Abs(math.Sin(a/7)) // loops of varying radius over the 1 km world
		x, z := cx+r*math.Cos(a), cz+r*math.Sin(a)
		x, z = math.Max(-480, math.Min(480, x)), math.Max(-480, math.Min(480, z))
		c.Send(&proto.SetViewer{Pos: [3]float64{x, 0, z}, LoadRadiusM: 192, DetailRadius: 96})
		c.Send(&proto.Tick{DT: frame.Seconds()})
		var evs []proto.Event
		if _, p, ok := firstProp(c); ok && step%3 == 0 {
			evs = append(evs, proto.Event{Kind: proto.EvObjectMoved, ID: p.ID, Pos: [3]float64{p.Pos[0] + 0.01, p.Pos[1], p.Pos[2]}, Rot: [4]float32{0, 0, 0, 1}})
		}
		if bc, b, ok := firstBuilding(c); ok && step%7 == 0 {
			_ = bc
			evs = append(evs, proto.Event{Kind: proto.EvComponentDamaged, Building: b.ID, Component: uint32(step % len(b.Components)), Value: 0.05})
		}
		if step%11 == 0 {
			evs = append(evs, proto.Event{Kind: proto.EvTerrainEdit, Pos: [3]float64{x, 0, z}, Radius: 2, Delta: 0.01})
		}
		if step%5 == 0 {
			for _, k := range sortedKeys(c.Data) {
				if d := c.Data[k]; d.LOD == 0 && d.Vegetation != nil && len(d.Vegetation.Plants) > 0 {
					evs = append(evs, proto.Event{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{k.X, k.Z}, Index: uint32(step % len(d.Vegetation.Plants))})
					break
				}
			}
		}
		if len(evs) > 0 {
			c.Send(&proto.ReportEvents{Events: evs})
		}
		if step%1000 == 0 {
			c.Send(&proto.Save{Kind: proto.SaveManual})
		}
		// Drain like a client with a frame budget: whatever is queued now.
		c.Barrier()
		if st := e.Stats(); st.OutboxBulk > maxBulk {
			maxBulk = st.OutboxBulk
		}
		c.Others = c.Others[:0]
		if el := time.Since(start); el >= nextSample {
			s := measure(el, maxBulk)
			samples = append(samples, s)
			t.Logf("t=%5.0fs goroutines=%d heap=%.1f MiB outbox ctrl=%d bulk=%d (max %d) chunks=%d events=%d saves=%d",
				s.t.Seconds(), s.goroutines, s.heapMB, s.ctrl, s.bulk, s.maxBulk, s.chunks, s.events, s.saves)
			nextSample += d / 12
		}
	}
	c.Settle()
	end := measure(time.Since(start), maxBulk)
	samples = append(samples, end)
	t.Logf("end: goroutines=%d heap=%.1f MiB maxBulk=%d chunks=%d events=%d saves=%d steps=%d",
		end.goroutines, end.heapMB, maxBulk, end.chunks, end.events, end.saves, step)
	first := samples[1] // after the first warm-up interval
	if end.goroutines > first.goroutines+3 {
		t.Errorf("goroutines grew %d -> %d", first.goroutines, end.goroutines)
	}
	if end.heapMB > 2*first.heapMB+32 {
		t.Errorf("heap grew %.1f -> %.1f MiB", first.heapMB, end.heapMB)
	}
	if maxBulk > 64 || end.ctrl > 0 {
		t.Errorf("outbox not bounded: max bulk %d, control at end %d", maxBulk, end.ctrl)
	}
	if end.saves < int64(step/1000) {
		t.Errorf("only %d saves", end.saves)
	}
}
