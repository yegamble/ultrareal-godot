package veg

import (
	"context"
	"encoding/json"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/stream"
	"ultrareal/core/world"
)

// memLayer is a LayerStore with Chunks (like the engine's layer view).
type memLayer struct {
	mu sync.Mutex
	m  map[world.ChunkCoord][]byte
}

func (s *memLayer) Get(c world.ChunkCoord) ([]byte, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	b, ok := s.m[c]
	return b, ok, nil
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

func TestDestroyedEncoding(t *testing.T) {
	var d Destroyed
	if d.Has(3) || (*Destroyed)(nil).Has(3) || d.Len() != 0 {
		t.Fatal("empty set")
	}
	for _, i := range []uint32{500, 3, 0, 4, 3, 65535} {
		d.Add(i)
	}
	if !reflect.DeepEqual(d.Indices(), []uint32{0, 3, 4, 500, 65535}) {
		t.Fatalf("%v", d.Indices())
	}
	b, _ := d.MarshalBinary()
	var e Destroyed
	if err := e.UnmarshalBinary(b); err != nil || !reflect.DeepEqual(d.Indices(), e.Indices()) {
		t.Fatalf("round trip: %v %v", err, e.Indices())
	}
	for _, bad := range [][]byte{nil, {2, 0}, {1}, {1, 2, 5}, {1, 2, 5, 0}, {1, 1, 0, 9}, {1, 1, 0xff, 0xff, 0x04}} {
		if err := (&Destroyed{}).UnmarshalBinary(bad); err == nil {
			t.Errorf("accepted %v", bad)
		}
	}
}

func FuzzDestroyedDecode(f *testing.F) {
	d := &Destroyed{}
	d.Add(1)
	d.Add(90)
	b, _ := d.MarshalBinary()
	f.Add(b)
	f.Add([]byte{1, 0})
	f.Fuzz(func(t *testing.T, b []byte) {
		var d Destroyed
		if d.UnmarshalBinary(b) != nil {
			return
		}
		if !slices.IsSorted(d.idx) || len(slices.Compact(slices.Clone(d.idx))) != len(d.idx) {
			t.Fatalf("decoded set not strictly increasing: %v", d.idx)
		}
		re, _ := d.MarshalBinary()
		var e Destroyed
		if err := e.UnmarshalBinary(re); err != nil || !slices.Equal(d.idx, e.idx) {
			t.Fatal("re-encode mismatch")
		}
	})
}

func TestComponentLifecycle(t *testing.T) {
	g, _ := newGen(t, forestCfg(1), Options{})
	st := &memLayer{m: map[world.ChunkCoord][]byte{}}
	comp := NewComponent(g, st)
	ctx := context.Background()
	c := world.ChunkCoord{X: 1, Z: 1}
	fill := func(lod uint8) []proto.Plant {
		var cd proto.ChunkData
		if err := comp.FillChunk(ctx, stream.Key{Coord: c, LOD: lod}, &cd); err != nil {
			t.Fatal(err)
		}
		if cd.Vegetation == nil {
			t.Fatal("no VEGETATION section")
		}
		return cd.Vegetation.Plants
	}
	before := fill(0)
	if len(before) < 10 {
		t.Fatalf("%d plants", len(before))
	}
	ev := proto.Event{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{c.X, c.Z}, Index: 5}
	eff, err := comp.ApplyEvent(&ev)
	if err != nil || !reflect.DeepEqual(eff.Chunks, []world.ChunkCoord{c}) {
		t.Fatalf("apply: %v %+v", err, eff)
	}
	after := fill(0)
	if after[5].State != 1 || after[4].State != 0 {
		t.Fatal("destroyed state not in re-issued chunk")
	}
	if eff, err := comp.ApplyEvent(&ev); err != nil || len(eff.Chunks) != 0 {
		t.Fatalf("repeat destroy must be a no-op: %v %+v", err, eff)
	}
	bad := ev
	bad.Index = uint32(len(before))
	if _, err := comp.ApplyEvent(&bad); err == nil {
		t.Fatal("index beyond the chunk accepted")
	}
	bad = proto.Event{Kind: proto.EvObjectMoved}
	if _, err := comp.ApplyEvent(&bad); err == nil {
		t.Fatal("wrong event kind accepted")
	}
	outside := proto.Event{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{1000, 0}}
	if _, err := comp.ApplyEvent(&outside); err == nil {
		t.Fatal("chunk outside the world accepted")
	}

	// Persistence: a new component over the same store sees the delta.
	comp2 := NewComponent(g, st)
	var cd proto.ChunkData
	if err := comp2.FillChunk(ctx, stream.Key{Coord: c}, &cd); err != nil || cd.Vegetation.Plants[5].State != 1 {
		t.Fatalf("reloaded delta missing: %v", err)
	}
	// Reset of the whole world through the store listing (comp2 has
	// nothing cached for another chunk destroyed by comp).
	c2 := world.ChunkCoord{X: 0, Z: 0}
	if _, err := comp.ApplyEvent(&proto.Event{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{0, 0}, Index: 1}); err != nil {
		t.Fatal(err)
	}
	changed, err := comp2.ResetChunks(nil)
	if err != nil {
		t.Fatal(err)
	}
	slices.SortFunc(changed, func(a, b world.ChunkCoord) int { return int(a.X - b.X) })
	if !reflect.DeepEqual(changed, []world.ChunkCoord{c2, c}) || len(st.m) != 0 {
		t.Fatalf("reset changed %v, store %v", changed, st.m)
	}
	if ch, _ := comp2.ResetChunks([]world.ChunkCoord{c}); len(ch) != 0 {
		t.Fatal("reset of an unmodified chunk reported a change")
	}
	cd = proto.ChunkData{}
	_ = comp2.FillChunk(ctx, stream.Key{Coord: c}, &cd)
	if cd.Vegetation.Plants[5].State != 0 {
		t.Fatal("reset did not restore the plant")
	}

	info := map[string]any{}
	comp.Info(info)
	js, _ := json.Marshal(info)
	if !strings.Contains(string(js), `"name":"oak"`) || !strings.Contains(string(js), `"layer":"tree"`) {
		t.Fatalf("species info: %.200s", js)
	}
}
