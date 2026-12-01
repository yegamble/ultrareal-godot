package settlement

import (
	"context"
	"math"
	"reflect"
	"slices"
	"sync"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/stream"
	"ultrareal/core/structure"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// memLayer is an in-memory sim.LayerStore.
type memLayer struct {
	mu sync.Mutex
	m  map[world.ChunkCoord][]byte
}

func newMemLayer() *memLayer { return &memLayer{m: map[world.ChunkCoord][]byte{}} }

func (s *memLayer) Get(c world.ChunkCoord) ([]byte, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	b, ok := s.m[c]
	return slices.Clone(b), ok, nil
}

func (s *memLayer) Put(c world.ChunkCoord, b []byte) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if b == nil {
		delete(s.m, c)
	} else {
		s.m[c] = slices.Clone(b)
	}
	return nil
}

func (s *memLayer) Chunks() ([]world.ChunkCoord, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	var cs []world.ChunkCoord
	for c := range s.m {
		cs = append(cs, c)
	}
	return cs, nil
}

var (
	genOnce sync.Once
	gen     *terrain.Generator
)

func testWorld(t testing.TB) (world.Config, *terrain.Generator) {
	t.Helper()
	cfg := world.DefaultConfig("suburb", 42)
	genOnce.Do(func() {
		var err error
		gen, err = terrain.New(cfg, terrain.Options{ErosionIterations: 1, RegionCellM: 64})
		if err != nil {
			panic(err)
		}
	})
	return cfg, gen
}

func newTestLayer(t testing.TB, st sim.LayerStore, corrupt func(world.ChunkCoord, error)) *Layer {
	t.Helper()
	cfg, g := testWorld(t)
	l, err := newLayer(context.Background(), sim.WorldContext{Config: cfg, Terrain: g, Store: st, Corrupt: corrupt})
	if err != nil {
		t.Fatal(err)
	}
	if l.plan == nil || len(l.plan.Buildings()) == 0 || len(l.plan.Props()) < 2 {
		t.Fatal("test world has no settlement")
	}
	return l
}

func fill(t testing.TB, l *Layer, c world.ChunkCoord) *proto.ChunkData {
	t.Helper()
	cd := &proto.ChunkData{CX: c.X, CZ: c.Z, Detail: 1}
	if err := l.FillChunk(context.Background(), stream.Key{Coord: c, Detail: true}, cd); err != nil {
		t.Fatal(err)
	}
	return cd
}

func TestDeltaRoundTrip(t *testing.T) {
	recs := []chunkRec{
		{},
		{gone: []world.EntityID{3, 9}},
		{buildings: []buildingRec{{id: 5, comps: []compState{{0, 3, 1}, {7, 1, 0.25}}, debris: []debrisRec{{7, pose{[3]float64{1, 2, 3}, [4]float32{0, 0, 0, 1}}}}}},
			props: []propEntry{{ID: 2, Kind: 1, Flags: 1, pose: pose{[3]float64{-5, 0.5, 9}, [4]float32{0, 1, 0, 0}}}, {ID: world.RuntimeIDBit | 4, Kind: 0, Flags: 2, pose: pose{[3]float64{1, 1, 1}, [4]float32{0.5, 0.5, 0.5, 0.5}}}}},
	}
	for i, r := range recs {
		b := r.encode(nil)
		got, err := decodeRec(b)
		if err != nil {
			t.Fatalf("rec %d: %v", i, err)
		}
		if !reflect.DeepEqual(normalize(got), normalize(r)) {
			t.Fatalf("rec %d: round trip %+v != %+v", i, got, r)
		}
	}
}

func normalize(r chunkRec) chunkRec {
	if len(r.buildings) == 0 {
		r.buildings = nil
	}
	if len(r.gone) == 0 {
		r.gone = nil
	}
	if len(r.props) == 0 {
		r.props = nil
	}
	return r
}

func TestDecodeRejects(t *testing.T) {
	good := chunkRec{gone: []world.EntityID{1, 2}, props: []propEntry{{ID: 7, pose: pose{[3]float64{1, 2, 3}, [4]float32{0, 0, 0, 1}}}}}.encode(nil)
	cases := map[string][]byte{
		"empty":      nil,
		"format":     append([]byte{9}, good[1:]...),
		"truncated":  good[:len(good)-3],
		"trailing":   append(slices.Clone(good), 0),
		"huge count": {1, 0xff, 0xff, 0xff, 0xff},
	}
	unordered := chunkRec{gone: []world.EntityID{2, 1}}.encode(nil)
	cases["unordered ids"] = unordered
	nan := chunkRec{props: []propEntry{{ID: 1, pose: pose{[3]float64{math.NaN(), 0, 0}, [4]float32{0, 0, 0, 1}}}}}.encode(nil)
	cases["nan pose"] = nan
	bad := chunkRec{buildings: []buildingRec{{id: 1, comps: []compState{{0, 7, 0}}}}}.encode(nil)
	cases["status"] = bad
	for name, b := range cases {
		if _, err := decodeRec(b); err == nil {
			t.Errorf("%s: decoded", name)
		}
	}
}

func FuzzDecodeDelta(f *testing.F) {
	f.Add(chunkRec{gone: []world.EntityID{1}}.encode(nil))
	f.Add(chunkRec{buildings: []buildingRec{{id: 5, comps: []compState{{1, 2, 0.5}}}}}.encode(nil))
	f.Fuzz(func(t *testing.T, b []byte) {
		r, err := decodeRec(b)
		if err != nil {
			return
		}
		if got := r.encode(nil); string(got) != string(b) {
			t.Fatalf("decode/encode not canonical")
		}
	})
}

// TestEventValidation: malformed or impossible events are rejected and
// leave no trace.
func TestEventValidation(t *testing.T) {
	l := newTestLayer(t, newMemLayer(), nil)
	p0, p1 := l.plan.Props()[0], l.plan.Props()[1]
	b := l.plan.Buildings()[0]
	q := [4]float32{0, 0, 0, 1}
	in := [3]float64{p0.Pos[0], p0.Pos[1], p0.Pos[2]}
	if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvObjectRemoved, ID: uint64(p1.ID)}); err != nil {
		t.Fatal(err)
	}
	cases := []struct {
		name string
		ev   proto.Event
	}{
		{"move unknown", proto.Event{Kind: proto.EvObjectMoved, ID: 12345, Pos: in, Rot: q}},
		{"move removed", proto.Event{Kind: proto.EvObjectMoved, ID: uint64(p1.ID), Pos: in, Rot: q}},
		{"remove twice", proto.Event{Kind: proto.EvObjectRemoved, ID: uint64(p1.ID)}},
		{"remove unknown", proto.Event{Kind: proto.EvObjectRemoved, ID: 777}},
		{"move outside world", proto.Event{Kind: proto.EvObjectMoved, ID: uint64(p0.ID), Pos: [3]float64{5000, 0, 0}, Rot: q}},
		{"move nan", proto.Event{Kind: proto.EvObjectMoved, ID: uint64(p0.ID), Pos: [3]float64{math.NaN(), 0, 0}, Rot: q}},
		{"move zero quaternion", proto.Event{Kind: proto.EvObjectMoved, ID: uint64(p0.ID), Pos: in}},
		{"spawn generated-range id", proto.Event{Kind: proto.EvObjectSpawned, ID: 99, ObjKind: 1, Pos: in, Rot: q}},
		{"spawn bad kind", proto.Event{Kind: proto.EvObjectSpawned, ID: uint64(world.RuntimeIDBit) | 1, ObjKind: 999, Pos: in, Rot: q}},
		{"damage unknown building", proto.Event{Kind: proto.EvComponentDamaged, Building: 4242, Value: 0.5}},
		{"component out of range", proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: 1 << 20}},
		{"negative damage", proto.Event{Kind: proto.EvComponentDamaged, Building: uint64(b.ID), Value: -1}},
		{"debris nan", proto.Event{Kind: proto.EvDebrisSettled, Building: uint64(b.ID), Pos: [3]float64{math.Inf(1), 0, 0}, Rot: q}},
		{"terrain edit", proto.Event{Kind: proto.EvTerrainEdit}},
	}
	for _, tc := range cases {
		if _, err := l.ApplyEvent(&tc.ev); err == nil {
			t.Errorf("%s: accepted", tc.name)
		}
	}
	id := uint64(world.RuntimeIDBit) | 1
	if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvObjectSpawned, ID: id, ObjKind: 1, Pos: in, Rot: q}); err != nil {
		t.Fatal(err)
	}
	if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvObjectSpawned, ID: id, ObjKind: 1, Pos: in, Rot: q}); err == nil {
		t.Error("duplicate spawned id accepted")
	}
	// Debris of a removed component.
	if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: 3}); err != nil {
		t.Fatal(err)
	}
	if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvDebrisSettled, Building: uint64(b.ID), Component: 3, Pos: in, Rot: q}); err == nil {
		t.Error("debris of a destroyed component accepted")
	}
}

// TestPropOwnershipAcrossChunks: a prop moved across a chunk border is owned
// by its new chunk and no longer generated at its origin; resetting the new
// chunk sends it home, resetting the origin brings it back from anywhere;
// the stored deltas follow.
func TestPropOwnershipAcrossChunks(t *testing.T) {
	st := newMemLayer()
	l := newTestLayer(t, st, nil)
	p := l.plan.Props()[0]
	from := world.ChunkOf(p.Pos[0], p.Pos[2])
	to := world.ChunkCoord{X: from.X + 1, Z: from.Z}
	ox, oz := to.Origin()
	dst := [3]float64{ox + 3, p.Pos[1], oz + 4}
	eff, err := l.ApplyEvent(&proto.Event{Kind: proto.EvObjectMoved, ID: uint64(p.ID), Pos: dst, Rot: [4]float32{0, 0, 0, 1}})
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Contains(eff.Chunks, from) || !slices.Contains(eff.Chunks, to) {
		t.Fatalf("effect chunks %v", eff.Chunks)
	}
	has := func(c world.ChunkCoord) *proto.Prop {
		for _, q := range fill(t, l, c).Props.Props {
			if q.ID == uint64(p.ID) {
				return &q
			}
		}
		return nil
	}
	if has(from) != nil {
		t.Fatal("prop still generated at its origin")
	}
	if q := has(to); q == nil || q.Pos != dst || q.Flags != flagMoved {
		t.Fatalf("prop in new chunk: %+v", q)
	}
	if err := l.Flush(); err != nil {
		t.Fatal(err)
	}
	if _, ok := st.m[from]; !ok {
		t.Fatal("origin chunk delta (tombstone) not stored")
	}
	// A new layer on the same store sees the same.
	l2 := newTestLayer(t, st, func(c world.ChunkCoord, err error) { t.Fatalf("corrupt %v: %v", c, err) })
	if q := func() *proto.Prop {
		for _, q := range fill(t, l2, to).Props.Props {
			if q.ID == uint64(p.ID) {
				return &q
			}
		}
		return nil
	}(); q == nil || q.Pos != dst {
		t.Fatal("reloaded layer lost the moved prop")
	}
	// Reset the new chunk: the prop goes home.
	ch, err := l.ResetChunks([]world.ChunkCoord{to})
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Contains(ch, from) || !slices.Contains(ch, to) {
		t.Fatalf("reset changed %v", ch)
	}
	if q := has(from); q == nil || q.Pos != p.Pos || q.Flags != 0 {
		t.Fatalf("prop not back at its origin: %+v", q)
	}
	if err := l.Flush(); err != nil {
		t.Fatal(err)
	}
	if len(st.m) != 0 {
		t.Fatalf("deltas left after reset: %v", st.m)
	}
}

// TestStructuralUpdateIsFixedPoint: the StructuralUpdate of an event lists
// exactly the components whose state the structural solve changed, i.e.
// the same fixed point a direct core/structure solve reaches.
func TestStructuralUpdateIsFixedPoint(t *testing.T) {
	l := newTestLayer(t, newMemLayer(), nil)
	for _, b := range l.plan.Buildings()[:6] {
		m, err := b.StructureModel(true, l.cfg.Gravity)
		if err != nil {
			t.Fatal(err)
		}
		ref := m.NewState()
		var sv structure.Solver
		var last []structure.Status
		for i, c := range b.Components {
			if c.Kind != 0 { // foundations
				continue
			}
			last = slices.Clone(ref.Status)
			ref.Remove(i)
			sv.Solve(m, ref)
			eff, err := l.ApplyEvent(&proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: uint32(i)})
			if err != nil {
				t.Fatal(err)
			}
			want := map[uint32]uint8{}
			for k, s := range ref.Status {
				if s != last[k] {
					want[uint32(k)] = uint8(s)
				}
			}
			got := map[uint32]uint8{}
			for _, su := range eff.Structural {
				for _, ch := range su.Changes {
					got[ch.Component] = ch.NewState
				}
			}
			if !reflect.DeepEqual(got, want) {
				t.Fatalf("building %#x foundation %d: update %v, solver fixed point %v", uint64(b.ID), i, got, want)
			}
		}
		if bs := l.blds[b.ID]; !reflect.DeepEqual(bs.st.Status, ref.Status) {
			t.Fatalf("building %#x: layer state differs from the reference solve", uint64(b.ID))
		}
	}
}
