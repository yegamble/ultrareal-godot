package settlement

import (
	"context"
	"math"
	"reflect"
	"slices"
	"sync"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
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
		{buildings: []buildingRec{{id: 5, open: []uint32{4, 9}}, {id: 6, comps: []compState{{1, 1, 0.5}}}}},
		{buildings: []buildingRec{{id: 5, comps: []compState{{2, 2, 0}, {3, 2, 0.5}, {7, 2, 0}}, debris: []debrisRec{{3, pose{[3]float64{1, 2, 3}, [4]float32{0, 0, 0, 1}}}},
			moving: []movingRec{{2, moving{pose{[3]float64{4, 5, 6}, [4]float32{0, 1, 0, 0}}, [3]float32{1, -9.5, 0.25}, [3]float32{0, 2, 0}, 0}},
				{7, moving{pose{[3]float64{-4, 5, 6}, [4]float32{0, 0, 0, 1}}, [3]float32{}, [3]float32{}, proto.MovingQuiet}}}}}},
		// Records written before in-flight debris round-trip in their own format.
		{format: deltaFormat, buildings: []buildingRec{{id: 5, comps: []compState{{7, 2, 0}}}}},
		{format: deltaFormatDoors, buildings: []buildingRec{{id: 5, open: []uint32{4, 9}}}},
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
	if r.format == deltaFormatMoving {
		r.format = 0 // written by this core
	}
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
	doors := chunkRec{buildings: []buildingRec{{id: 1, open: []uint32{5, 3}}}}.encode(nil)
	cases["unordered doors"] = doors
	noDoors := chunkRec{buildings: []buildingRec{{id: 1, comps: []compState{{0, 1, 0.5}}}}}.encode(nil)
	noDoors = append(append([]byte{deltaFormatDoors}, noDoors[1:]...), 0, 0, 0, 0)
	cases["format 2 without doors (not canonical)"] = noDoors
	mv := func(m moving) []byte {
		return chunkRec{buildings: []buildingRec{{id: 1, comps: []compState{{0, 2, 0}}, moving: []movingRec{{0, m}}}}}.encode(nil)
	}
	q := [4]float32{0, 0, 0, 1}
	cases["moving nan velocity"] = mv(moving{pose{[3]float64{1, 2, 3}, q}, [3]float32{float32(math.NaN()), 0, 0}, [3]float32{}, 0})
	cases["moving too fast"] = mv(moving{pose{[3]float64{1, 2, 3}, q}, [3]float32{2000, 0, 0}, [3]float32{}, 0})
	cases["moving unknown flag"] = mv(moving{pose{[3]float64{1, 2, 3}, q}, [3]float32{}, [3]float32{}, 4})
	cases["moving zero quaternion"] = mv(moving{pose{[3]float64{1, 2, 3}, [4]float32{}}, [3]float32{}, [3]float32{}, 0})
	twice := chunkRec{buildings: []buildingRec{{id: 1, moving: []movingRec{{3, moving{pose: pose{Rot: q}}}, {3, moving{pose: pose{Rot: q}}}}}}}.encode(nil)
	cases["moving unordered"] = twice
	for name, b := range cases {
		if _, err := decodeRec(b); err == nil {
			t.Errorf("%s: decoded", name)
		}
	}
}

func FuzzDecodeDelta(f *testing.F) {
	f.Add(chunkRec{gone: []world.EntityID{1}}.encode(nil))
	f.Add(chunkRec{buildings: []buildingRec{{id: 5, comps: []compState{{1, 2, 0.5}}}}}.encode(nil))
	f.Add(chunkRec{buildings: []buildingRec{{id: 5, open: []uint32{2}}}}.encode(nil))
	f.Add(chunkRec{buildings: []buildingRec{{id: 5, comps: []compState{{1, 2, 0}}, moving: []movingRec{{1, moving{pose{[3]float64{1, 2, 3}, [4]float32{0, 0, 0, 1}}, [3]float32{1, 2, 3}, [3]float32{}, 1}}}}}}.encode(nil))
	f.Add(chunkRec{format: deltaFormatDoors, buildings: []buildingRec{{id: 5, open: []uint32{2}}}}.encode(nil))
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
// leave no trace; redundant ones (duplicates, late reports) are accepted
// and change nothing.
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
	if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: 3}); err != nil {
		t.Fatal(err)
	}
	ver := l.StructureVersion()
	noops := []struct {
		name string
		ev   proto.Event
	}{
		{"remove twice", proto.Event{Kind: proto.EvObjectRemoved, ID: uint64(p1.ID)}},
		{"destroy twice", proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: 3}},
		{"damage a destroyed component", proto.Event{Kind: proto.EvComponentDamaged, Building: uint64(b.ID), Component: 3, Value: 0.5}},
		{"debris of a destroyed component (fragments are not persistent)", proto.Event{Kind: proto.EvDebrisSettled, Building: uint64(b.ID), Component: 3, Pos: in, Rot: q}},
	}
	for _, tc := range noops {
		eff, err := l.ApplyEvent(&tc.ev)
		if err != nil || len(eff.Chunks) > 0 || len(eff.Structural) > 0 {
			t.Errorf("%s: effect %+v, err %v; want an accepted no-op", tc.name, eff, err)
		}
	}
	if l.StructureVersion() != ver {
		t.Error("no-op events changed the structure version")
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

// TestDoorState: DoorState opens and closes doors (component flag
// CompOpen), repeats are no-ops, non-doors and bad values are rejected, the
// state is persisted and restored, and a door that falls is no longer open.
func TestDoorState(t *testing.T) {
	st := newMemLayer()
	l := newTestLayer(t, st, nil)
	var b *settle.Building
	var door uint32
	for bi, bb := range l.plan.Buildings() {
		for k, c := range l.wire(bi).all {
			if c.Kind == uint8(settle.KindDoor) {
				b, door = bb, uint32(k)
				break
			}
		}
		if b != nil {
			break
		}
	}
	if b == nil {
		t.Fatal("no door in the plan")
	}
	c := world.ChunkOf(b.Origin[0], b.Origin[2])
	flags := func(l *Layer) uint8 {
		t.Helper()
		for _, bb := range fill(t, l, c).Buildings.Buildings {
			if bb.ID == uint64(b.ID) {
				return bb.Components[door].Flags
			}
		}
		t.Fatal("building not in its chunk")
		return 0
	}
	ev := proto.Event{Kind: proto.EvDoorState, Building: uint64(b.ID), Component: door, Open: 1}
	gen := flags(l)
	eff, err := l.ApplyEvent(&ev)
	if err != nil || !slices.Equal(eff.Chunks, []world.ChunkCoord{c}) || eff.Sections != buildingSections || len(eff.Structural) > 0 {
		t.Fatalf("open: %+v %v", eff, err)
	}
	if f := flags(l); f != gen|proto.CompOpen {
		t.Fatalf("open door flags %d, generated %d", f, gen)
	}
	if eff, err := l.ApplyEvent(&ev); err != nil || len(eff.Chunks) > 0 {
		t.Fatalf("repeated open: %+v %v", eff, err)
	}
	for name, bad := range map[string]proto.Event{
		"not a door":   {Kind: proto.EvDoorState, Building: uint64(b.ID), Component: 0, Open: 1},
		"bad state":    {Kind: proto.EvDoorState, Building: uint64(b.ID), Component: door, Open: 2},
		"unknown":      {Kind: proto.EvDoorState, Building: 4242, Component: door, Open: 1},
		"out of range": {Kind: proto.EvDoorState, Building: uint64(b.ID), Component: 1 << 20, Open: 1},
	} {
		if _, err := l.ApplyEvent(&bad); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
	// Persisted: a new layer on the same store sees the open door.
	if err := l.Flush(); err != nil {
		t.Fatal(err)
	}
	l2 := newTestLayer(t, st, func(c world.ChunkCoord, err error) { t.Fatalf("corrupt %v: %v", c, err) })
	if f := flags(l2); f != gen|proto.CompOpen {
		t.Fatalf("reloaded door flags %d", f)
	}
	// Closing restores the generated chunk exactly (no delta left).
	ev.Open = 0
	if eff, err := l2.ApplyEvent(&ev); err != nil || len(eff.Chunks) != 1 {
		t.Fatalf("close: %+v %v", eff, err)
	}
	if err := l2.Flush(); err != nil {
		t.Fatal(err)
	}
	if _, ok, _ := st.Get(c); ok {
		t.Fatal("a closed door left a stored delta")
	}
	// A destroyed door is no longer open; opening it is a no-op.
	ev.Open = 1
	l2.ApplyEvent(&ev)
	if _, err := l2.ApplyEvent(&proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: door}); err != nil {
		t.Fatal(err)
	}
	if f := flags(l2); f&proto.CompOpen != 0 {
		t.Fatal("destroyed door still open")
	}
	if eff, err := l2.ApplyEvent(&ev); err != nil || len(eff.Chunks) > 0 {
		t.Fatalf("opening a destroyed door: %+v %v", eff, err)
	}
}

// Impact damage reported on a foundation (debris landing on it) wrecks it in
// place: state 1 with health 0, never detached, and nothing it carries falls.
// Before, two hard hits detached the reinforced-concrete slab (StructuralUpdate
// state 2): the client dropped a ~50 t body half inside the terrain onto the
// debris pile, which then never fell asleep (docs/reports/reload-flake.md).
func TestDamagedFoundationStaysGrounded(t *testing.T) {
	l := newTestLayer(t, newMemLayer(), nil)
	b := l.plan.Buildings()[0]
	wc := l.wire(0)
	found := -1
	for i, c := range wc.all {
		if c.Kind == uint8(settle.KindFoundation) {
			found = i
			break
		}
	}
	if found < 0 {
		t.Fatal("no foundation")
	}
	var changes []proto.ComponentChange
	for range 3 {
		eff, err := l.ApplyEvent(&proto.Event{Kind: proto.EvComponentDamaged, Building: uint64(b.ID), Component: uint32(found), Value: 0.5})
		if err != nil {
			t.Fatal(err)
		}
		for _, su := range eff.Structural {
			changes = append(changes, su.Changes...)
		}
	}
	st := l.blds[b.ID].st
	if st.Status[found] != structure.Damaged || st.Damage[found] != 1 {
		t.Fatalf("foundation %d: status %d damage %v, want damaged (1) with damage 1", found, st.Status[found], st.Damage[found])
	}
	for _, c := range changes {
		if int(c.Component) != found || c.NewState != uint8(structure.Damaged) {
			t.Errorf("StructuralUpdate %d -> %d", c.Component, c.NewState)
		}
	}
	for i, s := range st.Status {
		if i != found && s != structure.Intact {
			t.Errorf("component %d (kind %d) status %d", i, wc.all[i].Kind, s)
		}
	}
}
