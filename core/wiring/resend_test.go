package wiring

import (
	"bytes"
	"encoding/json"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// eventsInvalid returns Stats events_invalid and events_noop.
func eventCounters(t *testing.T, c *simtest.Client) (invalid, noop int64) {
	t.Helper()
	c.Send(&proto.GetStats{})
	st := simtest.Await[*proto.Stats](c)
	var s struct {
		Invalid int64 `json:"events_invalid"`
		Noop    int64 `json:"events_noop"`
	}
	if err := json.Unmarshal([]byte(st.JSON), &s); err != nil {
		t.Fatal(err)
	}
	return s.Invalid, s.Noop
}

// report sends one batch and waits until the core has applied it and
// streamed everything it caused.
func report(c *simtest.Client, evs ...proto.Event) {
	c.T.Helper()
	c.Send(&proto.ReportEvents{Events: evs})
	c.Settle()
}

// structuralSince returns the merged component states of every
// StructuralUpdate for building id received after message index from.
func structuralSince(c *simtest.Client, from int, id uint64) map[uint32]uint8 {
	out := map[uint32]uint8{}
	for _, m := range c.Others[from:] {
		if su, ok := m.(*proto.StructuralUpdate); ok && su.Building == id {
			for _, ch := range su.Changes {
				out[ch.Component] = ch.NewState
			}
		}
	}
	return out
}

func componentsOfKind(b proto.Building, kind uint8) []uint32 {
	var out []uint32
	for i, cp := range b.Components {
		if cp.Kind == kind {
			out = append(out, uint32(i))
		}
	}
	return out
}

// Regression (shattered glass re-send loop): reports that change nothing -
// duplicates, out-of-order reports, a settle after a destroy - must not
// re-issue the chunk or bump its version, and are not invalid. A detached
// component can be destroyed (2 -> 3).
func TestRedundantReportsDoNotResend(t *testing.T) {
	c, _, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, "", world.PersistPersistent)
	defer closeE()
	k, b, ok := firstBuilding(c)
	if !ok {
		t.Fatal("no building in view")
	}
	glass := componentsOfKind(b, 6)
	if len(glass) < 2 {
		t.Fatalf("building %#x has %d window panes", b.ID, len(glass))
	}
	g0, g1 := glass[0], glass[1]
	ev := func(kind proto.EventKind, comp uint32, v float32) proto.Event {
		return proto.Event{Kind: kind, Building: b.ID, Component: comp, Value: v}
	}
	// noChange asserts that the batch caused no chunk frame, no version
	// bump, no structural update and no invalid event.
	noChange := func(what string, evs ...proto.Event) {
		t.Helper()
		inv0, noop0 := eventCounters(t, c)
		frames, ver, others := c.ChunkFrames, c.Data[k].Version, len(c.Others)
		report(c, evs...)
		inv1, noop1 := eventCounters(t, c)
		if c.ChunkFrames != frames {
			t.Errorf("%s: %d chunk frames re-sent", what, c.ChunkFrames-frames)
		}
		if c.Data[k].Version != ver {
			t.Errorf("%s: version %d -> %d", what, ver, c.Data[k].Version)
		}
		if su := structuralSince(c, others, b.ID); len(su) > 0 {
			t.Errorf("%s: structural update %v", what, su)
		}
		if inv1 != inv0 {
			t.Errorf("%s: counted as invalid", what)
		}
		if noop1-noop0 != int64(len(evs)) {
			t.Errorf("%s: events_noop +%d, want +%d", what, noop1-noop0, len(evs))
		}
	}
	changed := func(what string, evs ...proto.Event) map[uint32]uint8 {
		t.Helper()
		frames, ver, others := c.ChunkFrames, c.Data[k].Version, len(c.Others)
		report(c, evs...)
		if c.ChunkFrames == frames || c.Data[k].Version <= ver {
			t.Fatalf("%s: chunk not re-issued (frames %d -> %d, version %d -> %d)", what, frames, c.ChunkFrames, ver, c.Data[k].Version)
		}
		return structuralSince(c, others, b.ID)
	}

	if su := changed("destroy pane", ev(proto.EvComponentDestroyed, g0, 300)); su[g0] != 3 {
		t.Fatalf("destroy pane: %v", su)
	}
	noChange("duplicate destroy", ev(proto.EvComponentDestroyed, g0, 300))
	noChange("damage of a removed pane", ev(proto.EvComponentDamaged, g0, 0.5))

	if su := changed("break pane", ev(proto.EvComponentDamaged, g1, 1)); su[g1] != 2 {
		t.Fatalf("break pane: %v", su)
	}
	settle := proto.Event{Kind: proto.EvDebrisSettled, Building: b.ID, Component: g1,
		Pos: [3]float64{b.Origin[0] + 1, b.Origin[1] + 0.1, b.Origin[2] + 5}, Rot: [4]float32{0, 0, 0, 1}}
	changed("settle", settle)
	if d := c.Data[k].Debris; d == nil || len(d.Pieces) != 1 {
		t.Fatalf("debris after settle: %+v", d)
	}
	noChange("duplicate settle", settle)
	noChange("damage of detached pane", ev(proto.EvComponentDamaged, g1, 0.5))

	// The client shatters the detached pane: 2 -> 3, its debris is gone.
	if su := changed("destroy detached pane", ev(proto.EvComponentDestroyed, g1, 50)); su[g1] != 3 {
		t.Fatalf("destroy detached: %v", su)
	}
	var cur proto.Building
	for _, bb := range c.Data[k].Buildings.Buildings {
		if bb.ID == b.ID {
			cur = bb
		}
	}
	if cur.Components[g1].State != 3 {
		t.Fatalf("pane state %d after destroy, want 3", cur.Components[g1].State)
	}
	if d := c.Data[k].Debris; d != nil && len(d.Pieces) != 0 {
		t.Fatalf("debris of a destroyed pane still sent: %+v", d.Pieces)
	}
	noChange("settle after destroy (out of order)", settle)
	noChange("duplicate destroy of detached pane", ev(proto.EvComponentDestroyed, g1, 50))
}

// TestDestructionBurstSendsOnlyChangedSections measures the ChunkData
// traffic of a typical destruction burst (panes broken, damage, a collapse,
// debris settling, a prop knocked over) and checks that the re-issues are
// partial updates without the unchanged sections (no TERRAIN, VEGETATION,
// MESH or POINTS for building and prop events).
func TestDestructionBurstSendsOnlyChangedSections(t *testing.T) {
	c, _, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, "", world.PersistPersistent)
	defer closeE()
	k, b, ok := firstBuilding(c)
	if !ok {
		t.Fatal("no building in view")
	}
	pk, prop, ok := firstProp(c)
	if !ok {
		t.Fatal("no prop in view")
	}
	frames0, bytes0, partial0 := c.ChunkFrames, c.ChunkBytes, c.PartialFrames
	clear(c.PartialSections)
	events := 0
	send := func(evs ...proto.Event) {
		events += len(evs)
		report(c, evs...)
	}
	// Panes shattered one by one (the client reports each hit).
	for _, g := range componentsOfKind(b, 6)[:4] {
		send(proto.Event{Kind: proto.EvComponentDestroyed, Building: b.ID, Component: g, Value: 200})
		send(proto.Event{Kind: proto.EvComponentDestroyed, Building: b.ID, Component: g, Value: 200}) // echo
	}
	// A wall takes two hits.
	walls := componentsOfKind(b, 1)
	send(proto.Event{Kind: proto.EvComponentDamaged, Building: b.ID, Component: walls[0], Value: 0.2})
	send(proto.Event{Kind: proto.EvComponentDamaged, Building: b.ID, Component: walls[0], Value: 0.2})
	// Foundations destroyed until something collapses.
	detached := map[uint32]bool{}
	for _, f := range componentsOfKind(b, 0) {
		if len(detached) > 0 {
			break
		}
		from := len(c.Others)
		send(proto.Event{Kind: proto.EvComponentDestroyed, Building: b.ID, Component: f, Value: 500})
		for comp, st := range structuralSince(c, from, b.ID) {
			if st == 2 {
				detached[comp] = true
			}
		}
	}
	// Debris comes to rest, each reported twice (sleep + cap policy echo).
	n := 0
	for comp := range detached {
		if n == 6 {
			break
		}
		ev := proto.Event{Kind: proto.EvDebrisSettled, Building: b.ID, Component: comp,
			Pos: [3]float64{b.Origin[0] + float64(n), b.Origin[1] + 0.2, b.Origin[2] + 7}, Rot: [4]float32{0.5, 0.5, 0.5, 0.5}}
		send(ev)
		send(ev)
		n++
	}
	// A prop is knocked over and comes to rest.
	p := prop.Pos
	send(proto.Event{Kind: proto.EvObjectMoved, ID: prop.ID, Pos: [3]float64{p[0] + 0.3, p[1], p[2]}, Rot: [4]float32{0, 0, 0.7071068, 0.7071068}})
	send(proto.Event{Kind: proto.EvObjectMoved, ID: prop.ID, Pos: [3]float64{p[0] + 0.3, p[1], p[2]}, Rot: [4]float32{0, 0, 0.7071068, 0.7071068}, Sleeping: 1})

	frames, bytes, partial := c.ChunkFrames-frames0, c.ChunkBytes-bytes0, c.PartialFrames-partial0
	t.Logf("destruction burst: %d events -> %d ChunkData frames, %d bytes (%d partial, sections %v); building chunk %v, prop chunk %v",
		events, frames, bytes, partial, c.PartialSections, k, pk)
	if partial != frames {
		t.Errorf("%d of %d re-issued frames are complete chunks, want only partial updates", frames-partial, frames)
	}
	for _, tag := range []uint16{proto.SecTerrain, proto.SecMesh, proto.SecVegetation, proto.SecPoints} {
		if n := c.PartialSections[tag]; n > 0 {
			t.Errorf("section %d re-sent %d times by building/prop events", tag, n)
		}
	}
	if c.PartialSections[proto.SecBuildings] == 0 || c.PartialSections[proto.SecProps] == 0 {
		t.Errorf("BUILDINGS / PROPS updates missing: %v", c.PartialSections)
	}
}

// TestDoorStatePersists: DoorState through the protocol re-issues only the
// building sections with the door flagged open, survives save and reload,
// and closing it again is a change too.
func TestDoorStatePersists(t *testing.T) {
	dir := t.TempDir()
	c, _, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	var bc world.ChunkCoord
	var bid uint64
	door := -1
	for _, k := range sortedKeys(c.Data) {
		d := c.Data[k]
		if d.Detail != 1 || d.Buildings == nil {
			continue
		}
		for _, b := range d.Buildings.Buildings {
			for i, cp := range b.Components {
				if cp.Kind == 7 && door < 0 {
					bc, bid, door = k, b.ID, i
				}
			}
		}
	}
	if door < 0 {
		t.Fatal("no door in view")
	}
	flags := func(c *simtest.Client) uint8 {
		for _, b := range c.Data[bc].Buildings.Buildings {
			if b.ID == bid {
				return b.Components[door].Flags
			}
		}
		t.Fatal("building gone")
		return 0
	}
	if flags(c)&proto.CompOpen != 0 {
		t.Fatal("generated door is open")
	}
	partial0 := c.PartialFrames
	clear(c.PartialSections)
	report(c, proto.Event{Kind: proto.EvDoorState, Building: bid, Component: uint32(door), Open: 1})
	if flags(c)&proto.CompOpen == 0 || c.PartialFrames != partial0+1 || c.PartialSections[proto.SecTerrain] > 0 {
		t.Fatalf("open: flags %d, partial frames %d, sections %v", flags(c), c.PartialFrames-partial0, c.PartialSections)
	}
	save(t, c, proto.SaveManual, "")
	closeE()

	c2, _, _, closeE2 := openAt(t, store.Options{}, proto.OpenLoad, dir, 0)
	defer closeE2()
	if flags(c2)&proto.CompOpen == 0 {
		t.Fatal("door closed after reload")
	}
	report(c2, proto.Event{Kind: proto.EvDoorState, Building: bid, Component: uint32(door), Open: 0})
	if flags(c2)&proto.CompOpen != 0 {
		t.Fatal("door still open after closing")
	}
}

// TestUpdatesConvergeAfterCollapse: the game's destruction flow (every
// ground-floor exterior wall destroyed in separate batches without waiting,
// each detached piece settling, echoes and late reports interleaved) ends
// with the client's merged chunk equal to the core's state: the chunk
// re-streamed from scratch (after save and reload) is byte-identical.
func TestUpdatesConvergeAfterCollapse(t *testing.T) {
	dir := t.TempDir()
	c, _, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	k, b, ok := firstBuilding(c)
	if !ok {
		t.Fatal("no building")
	}
	from := len(c.Others)
	for i, cp := range b.Components {
		if cp.Kind == 1 && cp.Pos[1] < 2.8 && cp.Flags&proto.CompInterior == 0 {
			c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDestroyed, Building: b.ID, Component: uint32(i), Value: 200}}})
		}
	}
	c.Settle()
	n := 0
	for comp, st := range structuralSince(c, from, b.ID) {
		if st != 2 {
			continue
		}
		ev := proto.Event{Kind: proto.EvDebrisSettled, Building: b.ID, Component: comp,
			Pos: [3]float64{b.Origin[0] + float64(n%7), b.Origin[1] + 0.3, b.Origin[2] + float64(n/7)}, Rot: [4]float32{0, 0, 0, 1}}
		c.Send(&proto.ReportEvents{Events: []proto.Event{ev, {Kind: proto.EvComponentDamaged, Building: b.ID, Component: comp, Value: 0.1}}})
		c.Send(&proto.ReportEvents{Events: []proto.Event{ev}})
		n++
	}
	c.Settle()
	if n == 0 {
		t.Fatal("nothing detached")
	}
	before := c.Chunks[k]
	save(t, c, proto.SaveManual, "")
	closeE()
	c2, _, _, closeE2 := openAt(t, store.Options{}, proto.OpenLoad, dir, 0)
	defer closeE2()
	if !bytes.Equal(frameNoVersion(before), frameNoVersion(c2.Chunks[k])) {
		t.Fatalf("client chunk after %d settles differs from the reloaded chunk", n)
	}
}
