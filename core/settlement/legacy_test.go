package settlement

import (
	"context"
	"testing"

	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/structure"
	"ultrareal/core/world"
)

// TestGen3DeltasRemapped: a chunk delta written by a gen_version 3 core
// (component indices of whole ceilings and roofs) loads into the sectioned
// layout: the destroyed roof's state goes to every section and its debris
// pose is dropped, a damaged component after it keeps its state at its
// shifted index, an open door stays open, an unsplit detached component
// keeps its pose; the chunk is marked for rewriting, and the rewritten
// record loads as a plain current-layout delta with the same result.
func TestGen3DeltasRemapped(t *testing.T) {
	cfg, g := testWorld(t)
	probe := newTestLayer(t, nil, nil)
	var b *settle.Building
	var starts []int32
	split := -1
	for _, cand := range probe.plan.Buildings() {
		s := cand.LegacyStarts()
		for o := 0; o+1 < len(s); o++ {
			comps, _ := cand.AllComponents(true)
			if s[o+1]-s[o] > 1 && comps[s[o]].Kind == settle.KindRoofPitched {
				b, starts, split = cand, s, o
				break
			}
		}
		if b != nil {
			break
		}
	}
	if b == nil {
		t.Fatal("no sectioned roof")
	}
	comps, _ := b.AllComponents(true)
	old := len(starts) - 1
	after, door, wall := -1, -1, -1
	for o := 0; o < old; o++ {
		c := comps[starts[o]]
		switch {
		case o > split && after < 0 && starts[o] != int32(o) && c.Kind != settle.KindDoor:
			after = o
		case o > split && door < 0 && c.Kind == settle.KindDoor && starts[o] != int32(o):
			door = o
		case o < split && wall < 0 && c.Kind == settle.KindWall:
			wall = o
		}
	}
	if after < 0 || door < 0 || wall < 0 {
		t.Fatalf("building %x: after %d door %d wall %d", uint64(b.ID), after, door, wall)
	}
	cc := world.ChunkOf(b.Origin[0], b.Origin[2])
	p := pose{Pos: [3]float64{b.Origin[0] + 3, b.Origin[1], b.Origin[2] + 4}, Rot: [4]float32{0, 0, 0, 1}}
	rec := chunkRec{buildings: []buildingRec{{id: b.ID,
		comps: []compState{{uint32(wall), uint8(structure.Detached), 1}, {uint32(split), uint8(structure.Detached), 1},
			{uint32(after), uint8(structure.Damaged), 0.4}},
		debris: []debrisRec{{uint32(wall), p}, {uint32(split), p}},
		open:   []uint32{uint32(door)},
	}}}
	st := newMemLayer()
	if err := st.Put(cc, rec.encode(nil)); err != nil {
		t.Fatal(err)
	}
	var bad []error
	l, err := newLayer(context.Background(), sim.WorldContext{Config: cfg, Terrain: g, Store: st,
		Corrupt: func(_ world.ChunkCoord, err error) { bad = append(bad, err) }, SettlementIndexGen: 3})
	if err != nil || len(bad) > 0 {
		t.Fatalf("load: %v %v", err, bad)
	}
	check := func(l *Layer, what string) {
		t.Helper()
		bs := l.blds[b.ID]
		if bs == nil {
			t.Fatalf("%s: building state not loaded", what)
		}
		for k := starts[split]; k < starts[split+1]; k++ {
			if bs.st.Status[k] != structure.Detached {
				t.Fatalf("%s: roof section %d status %d, want detached", what, k, bs.st.Status[k])
			}
			if _, ok := bs.debris[uint32(k)]; ok {
				t.Fatalf("%s: roof section %d kept the whole roof's debris pose", what, k)
			}
		}
		if s := starts[after]; bs.st.Status[s] != structure.Damaged || bs.st.Damage[s] != 0.4 {
			t.Fatalf("%s: component %d (gen 3 index %d) status %d damage %v", what, s, after, bs.st.Status[s], bs.st.Damage[s])
		}
		if bs.st.Status[starts[wall]] != structure.Detached || bs.debris[uint32(starts[wall])] != p {
			t.Fatalf("%s: unsplit wall lost its state or pose", what)
		}
		if !bs.open[uint32(starts[door])] {
			t.Fatalf("%s: door (gen 3 index %d, now %d) not open", what, door, starts[door])
		}
		if starts[after] == int32(after) || starts[door] == int32(door) {
			t.Fatalf("%s: the test needs shifted indices", what)
		}
	}
	check(l, "remapped")
	if _, ok := l.dirty[cc]; !ok {
		t.Fatal("remapped chunk not marked for rewriting")
	}
	if err := l.Flush(); err != nil {
		t.Fatal(err)
	}
	l2, err := newLayer(context.Background(), sim.WorldContext{Config: cfg, Terrain: g, Store: st,
		Corrupt: func(_ world.ChunkCoord, err error) { bad = append(bad, err) }})
	if err != nil || len(bad) > 0 {
		t.Fatalf("reload: %v %v", err, bad)
	}
	check(l2, "rewritten")
	// Out of range for gen 3: reported corrupt, not applied.
	rec.buildings[0].comps = []compState{{uint32(old), 2, 1}}
	rec.buildings[0].debris, rec.buildings[0].open = nil, nil
	st2 := newMemLayer()
	_ = st2.Put(cc, rec.encode(nil))
	bad = nil
	if _, err := newLayer(context.Background(), sim.WorldContext{Config: cfg, Terrain: g, Store: st2,
		Corrupt: func(_ world.ChunkCoord, err error) { bad = append(bad, err) }, SettlementIndexGen: 3}); err != nil || len(bad) != 1 {
		t.Fatalf("out-of-range gen 3 index: err %v, corrupt %v", err, bad)
	}
}
