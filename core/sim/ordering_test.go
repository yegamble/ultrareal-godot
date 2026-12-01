package sim

import (
	"context"
	"sync"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// statefulSettlement has one building (id 5, 8 components) in chunk (0, 0)
// whose component states change with ComponentDestroyed events: the
// destroyed component detaches and the next one becomes damaged (like a
// structural solve marking a highly utilised neighbour). FillChunk and
// ApplyEvent run concurrently (workers / engine goroutine).
type statefulSettlement struct {
	mu     sync.Mutex
	state  [8]uint8
	events int
}

func (f *statefulSettlement) ModifyTerrain(terrain.Grid, []float64, []uint8) {}

func (f *statefulSettlement) FillChunk(_ context.Context, k stream.Key, cd *proto.ChunkData) error {
	if k.Coord != (world.ChunkCoord{}) {
		return nil
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	comps := make([]proto.Component, len(f.state))
	for i, s := range f.state {
		comps[i] = proto.Component{Kind: 1, State: s, Size: [3]float32{1, 1, 1}, Health: 1, MassKg: 1}
	}
	cd.Buildings = &proto.Buildings{Buildings: []proto.Building{{ID: 5, Floors: 1, Components: comps}}}
	return nil
}

func (f *statefulSettlement) ApplyEvent(ev *proto.Event) (Effect, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.events++
	c := ev.Component
	if ev.Kind != proto.EvComponentDestroyed || c+1 >= uint32(len(f.state)) {
		return Effect{}, nil
	}
	f.state[c], f.state[c+1] = 2, 1
	return Effect{Chunks: []world.ChunkCoord{{}}, Sections: stream.SectionsOf(proto.SecBuildings),
		Structural: []proto.StructuralUpdate{{Building: 5, Changes: []proto.ComponentChange{{Component: c, NewState: 2}, {Component: c + 1, NewState: 1}}}}}, nil
}

func (f *statefulSettlement) ResetChunks([]world.ChunkCoord) ([]world.ChunkCoord, error) {
	return nil, nil
}
func (f *statefulSettlement) Flush() error        { return nil }
func (f *statefulSettlement) Info(map[string]any) {}
func (f *statefulSettlement) count() int          { f.mu.Lock(); defer f.mu.Unlock(); return f.events }
func (f *statefulSettlement) snapshot() (s [8]uint8) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.state
}

// TestStructuralUpdateNeverOvertakesOlderChunkData: a StructuralUpdate must
// not reach the client before a ChunkData of the building's chunk that was
// queued before it (generated with the older state). Otherwise the client
// applies the update, then the older frame, and shows the old state until
// the re-issued chunk arrives (a client that saves or compares in that
// window sees a component go back, e.g. 1 -> 0, and the reloaded world
// differ). Deterministic: the re-issue of the first event is queued (not
// read) when the second event is applied; then the client reads
// everything in order and the per-component state must never go back.
func TestStructuralUpdateNeverOvertakesOlderChunkData(t *testing.T) {
	fs := &statefulSettlement{}
	e := newEngine(t, Options{Settlement: func(context.Context, WorldContext) (Settlement, error) { return fs, nil }})
	c := newTC(t, e)
	c.open(proto.OpenCreate, "", suburb)
	c.send(&proto.SetViewer{Pos: [3]float64{16, 0, 16}, LoadRadiusM: 30})
	c.pump("chunk 0,0", func() bool { return c.data[world.ChunkCoord{}] != nil })
	c.send(&proto.GetStats{})
	await[*proto.Stats](c)
	idle := func(events int) {
		deadline := time.Now().Add(20 * time.Second)
		for fs.count() < events || !e.stats.streamer.Load().Idle() {
			if time.Now().After(deadline) {
				t.Fatal("engine not idle")
			}
			time.Sleep(time.Millisecond)
		}
	}
	idle(0)
	for c.e.PendingLen() > 0 { // drain the initial streaming
		f, _ := c.e.TryNext()
		c.apply(f)
		c.e.Recycle(f)
	}
	// Event 1: its re-issue is generated and queued, and stays unread.
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDestroyed, Building: 5, Component: 1}}})
	idle(1)
	if _, bulk := e.out.Depth(); bulk == 0 {
		t.Fatal("the re-issue of event 1 is not queued")
	}
	// Event 2 changes component 3 (-> 2) and 4 (-> 1).
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDestroyed, Building: 5, Component: 3}}})
	idle(2)
	want := fs.snapshot()
	// The client reads everything in order; a component's state may only
	// move forward (0 -> 1 -> 2 here), never back to an older value.
	var seen [8]uint8
	step := func(k uint32, s uint8, what string) {
		if s < seen[k] {
			t.Fatalf("component %d went back %d -> %d with %s", k, seen[k], s, what)
		}
		seen[k] = s
	}
	for c.e.PendingLen() > 0 {
		f, _ := c.e.TryNext()
		fr, _, _ := proto.ParseFrame(f)
		m, err := proto.Decode(fr)
		if err != nil {
			t.Fatal(err)
		}
		switch m := m.(type) {
		case *proto.StructuralUpdate:
			for _, ch := range m.Changes {
				step(ch.Component, ch.NewState, "a StructuralUpdate")
			}
		case *proto.ChunkData:
			if m.CX == 0 && m.CZ == 0 && m.Buildings != nil {
				for k, comp := range m.Buildings.Buildings[0].Components {
					step(uint32(k), comp.State, "a ChunkData")
				}
			}
		}
		c.apply(f)
		c.e.Recycle(f)
	}
	if seen != want {
		t.Fatalf("client ended with %v, core has %v", seen, want)
	}
}
