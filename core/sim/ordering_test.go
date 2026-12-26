package sim

import (
	"context"
	"fmt"
	"slices"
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
		// ApplyEvent publishes the count before the engine invalidates
		// the chunk. Idle can still describe the previous generation.
		// This fixture queues one update and one re-issued chunk per
		// event. Both stay unread, regardless of their outbox lanes.
		for {
			control, bulk := e.out.Depth()
			if control+bulk >= 2*events && fs.count() >= events && e.stats.streamer.Load().Idle() {
				return
			}
			if time.Now().After(deadline) {
				t.Fatalf("waiting for %d events, queued %d control and %d bulk frames", events, control, bulk)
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

// TestSaveResultAndByeFollowEverythingQueued: SaveResult and Bye are
// barriers. Requests are processed in order, so when the client reads the
// SaveResult it already holds every StructuralUpdate caused by the events
// it sent before the Save, even one fenced behind an older chunk frame in
// the bulk lane (before protocol version 2 the reply took the control lane
// and overtook it: a client comparing its state at the SaveResult with the
// save could miss the last changes). The same holds for Bye. Deterministic:
// a frame of the building's chunk is queued (unread) before the events, so
// the StructuralUpdate must wait behind it, and nothing is read before the
// engine has processed every request.
func TestSaveResultAndByeFollowEverythingQueued(t *testing.T) {
	fs := &statefulSettlement{}
	e := newEngine(t, Options{Settlement: func(context.Context, WorldContext) (Settlement, error) { return fs, nil }})
	c := newTC(t, e)
	c.open(proto.OpenCreate, "", suburb)
	older := proto.AppendMessage(nil, 0, &proto.ChunkDrop{CX: 99, CZ: 99})
	e.out.PushDropFor(older, world.ChunkCoord{}) // stands for an older frame of chunk (0, 0)
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDestroyed, Building: 5, Component: 1}}})
	c.send(&proto.Save{Kind: proto.SaveManual})
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDestroyed, Building: 5, Component: 4}}})
	c.send(&proto.Shutdown{})
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	select { // every request processed: all replies and updates are queued
	case <-e.Done():
	case <-ctx.Done():
		t.Fatal("Shutdown not processed")
	}
	var order []string
	for len(order) == 0 || order[len(order)-1] != "Bye" {
		f, err := e.Next(ctx)
		if err != nil {
			t.Fatalf("after %v: %v", order, err)
		}
		fr, _, err := proto.ParseFrame(f)
		if err != nil {
			t.Fatal(err)
		}
		name := fr.Type.String()
		if m, err := proto.Decode(fr); err == nil {
			switch m := m.(type) {
			case *proto.ChunkDrop:
				if m.CX == 99 {
					name = "older"
				}
			case *proto.StructuralUpdate:
				name = fmt.Sprintf("SU%d", m.Changes[0].Component)
			}
		}
		order = append(order, name)
		e.Recycle(f)
	}
	at := func(s string) int {
		i := slices.Index(order, s)
		if i < 0 {
			t.Fatalf("%s not received: %v", s, order)
		}
		return i
	}
	if !(at("older") < at("SU1") && at("SU1") < at("SaveResult") && at("SaveResult") < at("Bye") && at("SU4") < at("Bye")) {
		t.Fatalf("delivery order %v: want older < SU1 < SaveResult < Bye and SU4 < Bye", order)
	}
}
