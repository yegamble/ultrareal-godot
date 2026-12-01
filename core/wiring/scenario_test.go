package wiring

import (
	"bytes"
	"maps"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/world"
)

// view is the standard viewer of the persistence tests: around the spawn,
// with a detail radius covering several houses.
type view struct{ x, z, r, detail float64 }

func (v view) apply(c *simtest.Client) { c.View(v.x, v.z, v.r, v.detail, 1000) }

// scenario is a standard set of modifications of a suburb world touching
// every persistent delta kind.
type scenario struct {
	bld       proto.Building // as generated (detail 1)
	bldChunk  world.ChunkCoord
	damaged   uint32           // component damaged by 0.3
	destroyed []uint32         // foundations destroyed
	states    map[uint32]uint8 // final state of every component that changed
	debris    map[uint32]pose3 // settled debris poses
	moved     proto.Prop       // generated prop moved across a chunk border
	movedTo   [3]float64       // its new position
	from, to  world.ChunkCoord // its origin and new chunk
	removed   proto.Prop       // generated prop removed
	remChunk  world.ChunkCoord // its chunk
	spawned   world.ChunkCoord // chunk of the player-placed prop
	edit      proto.Event      // terrain edit
	vegChunk  world.ChunkCoord // chunk of the destroyed plant
	vegIndex  uint32           // its index
	modified  map[world.ChunkCoord]bool
}

type pose3 struct {
	pos [3]float64
	rot [4]float32
}

// runScenario applies the scenario through the protocol and waits until
// every re-issued chunk has arrived.
func runScenario(t *testing.T, c *simtest.Client, v view) *scenario {
	t.Helper()
	s := &scenario{states: map[uint32]uint8{}, debris: map[uint32]pose3{}, modified: map[world.ChunkCoord]bool{}}
	var ok bool
	if s.bldChunk, s.bld, ok = firstBuilding(c); !ok {
		t.Fatal("no building at detail 1 in view")
	}
	bid := s.bld.ID
	structural := func() *proto.StructuralUpdate {
		su := simtest.Await[*proto.StructuralUpdate](c)
		if su.Building != bid {
			t.Fatalf("structural update for building %#x, want %#x", su.Building, bid)
		}
		for _, ch := range su.Changes {
			s.states[ch.Component] = ch.NewState
		}
		return su
	}

	// 1. Damage a window pane (or any component) without destroying it.
	s.damaged = 1
	for i, cp := range s.bld.Components {
		if cp.Kind == 6 { // window glass
			s.damaged = uint32(i)
			break
		}
	}
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDamaged, Building: bid, Component: s.damaged, Value: 0.3}}})
	if su := structural(); len(su.Changes) == 0 || s.states[s.damaged] != 1 {
		t.Fatalf("damage: %+v", su)
	}

	// 2. Destroy foundations one by one until something above collapses.
	collapsed := false
	for i, cp := range s.bld.Components {
		if cp.Kind != 0 || collapsed {
			continue
		}
		s.destroyed = append(s.destroyed, uint32(i))
		c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDestroyed, Building: bid, Component: uint32(i), Value: 500}}})
		su := structural()
		for _, ch := range su.Changes {
			if ch.NewState == 2 {
				collapsed = true
			}
		}
	}
	if !collapsed {
		t.Fatal("destroying every foundation detached nothing")
	}
	// 3. Godot reports where three detached components came to rest.
	n := 0
	for _, k := range sortedComps(s.states) {
		if s.states[k] != 2 || n == 3 {
			continue
		}
		p := pose3{pos: [3]float64{s.bld.Origin[0] + float64(n) + 0.5, s.bld.Origin[1] + 0.2, s.bld.Origin[2] + 6.25}, rot: [4]float32{0.5, 0.5, 0.5, 0.5}}
		s.debris[k] = p
		c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvDebrisSettled, Building: bid, Component: k, Pos: p.pos, Rot: p.rot}}})
		n++
	}

	// 4. Props: move one across a chunk border, remove another.
	var pok bool
	s.from, s.moved, pok = firstProp(c)
	if !pok {
		t.Fatal("no generated prop in view")
	}
	for _, k := range sortedKeys(c.Data) {
		if d := c.Data[k]; d.Detail == 1 && k != s.from && abs32(k.X-s.from.X)+abs32(k.Z-s.from.Z) == 1 {
			s.to = k
			break
		}
	}
	ox, oz := s.to.Origin()
	s.movedTo = [3]float64{ox + 20.25, s.moved.Pos[1] + 0.5, oz + 30.5}
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvObjectMoved, ID: s.moved.ID, Pos: s.movedTo, Rot: [4]float32{0, 0.6, 0, 0.8}, Sleeping: 1}}})

	for _, k := range sortedKeys(c.Data) {
		if d := c.Data[k]; d.Props != nil && k != s.from && k != s.to {
			for _, p := range d.Props.Props {
				if p.ID != s.moved.ID {
					s.removed, s.remChunk = p, k
					break
				}
			}
		}
		if s.removed.ID != 0 {
			break
		}
	}
	if s.removed.ID == 0 {
		t.Fatal("no second prop")
	}
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvObjectRemoved, ID: s.removed.ID}}})

	// 5. A player-placed prop (core allocates the id) and a terrain edit.
	sp := [3]float64{v.x + 1.25, 30, v.z - 2.5}
	s.spawned = world.ChunkOf(sp[0], sp[2])
	s.edit = proto.Event{Kind: proto.EvTerrainEdit, Pos: [3]float64{v.x + 24, 0, v.z + 24}, Radius: 5, Delta: -1.5}
	// A plant (core/veg) the player cut down: the last plant of the first
	// LOD-0 chunk with vegetation.
	for _, k := range sortedKeys(c.Data) {
		if d := c.Data[k]; d.LOD == 0 && d.Vegetation != nil && len(d.Vegetation.Plants) > 0 {
			s.vegChunk, s.vegIndex = k, uint32(len(d.Vegetation.Plants)-1)
			break
		}
	}
	c.Send(&proto.ReportEvents{Events: []proto.Event{
		{Kind: proto.EvObjectSpawned, ObjKind: 1, Pos: sp, Rot: [4]float32{0, 0, 0, 1}},
		s.edit,
		{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{s.vegChunk.X, s.vegChunk.Z}, Index: s.vegIndex},
	}})
	c.Settle()
	for k, d := range c.Data {
		if d.Version > 0 {
			s.modified[k] = true
		}
	}
	for _, k := range []world.ChunkCoord{s.bldChunk, s.from, s.to, s.remChunk, s.spawned, world.ChunkOf(s.edit.Pos[0], s.edit.Pos[2]), s.vegChunk} {
		if !s.modified[k] {
			t.Fatalf("chunk %v should have been re-issued (modified %v)", k, s.modified)
		}
	}
	return s
}

func abs32(v int32) int32 {
	if v < 0 {
		return -v
	}
	return v
}

func sortedComps(m map[uint32]uint8) []uint32 {
	ks := make([]uint32, 0, len(m))
	for k := range m {
		ks = append(ks, k)
	}
	for i := range ks {
		for j := i + 1; j < len(ks); j++ {
			if ks[j] < ks[i] {
				ks[i], ks[j] = ks[j], ks[i]
			}
		}
	}
	return ks
}

// frames copies the client's current chunk frames.
func frames(c *simtest.Client) map[world.ChunkCoord][]byte { return maps.Clone(c.Chunks) }

// sameFrames fails unless both sets hold byte-identical frames for the
// same chunks (only within keys when keys != nil).
func sameFrames(t *testing.T, what string, want, got map[world.ChunkCoord][]byte, keys map[world.ChunkCoord]bool) {
	t.Helper()
	n := 0
	for k, w := range want {
		if keys != nil && !keys[k] {
			continue
		}
		g, ok := got[k]
		if !ok {
			t.Errorf("%s: chunk %v missing", what, k)
			continue
		}
		if !bytes.Equal(w, g) {
			t.Errorf("%s: chunk %v differs (%d vs %d bytes)", what, k, len(w), len(g))
		}
		n++
	}
	if n == 0 {
		t.Fatalf("%s: nothing compared", what)
	}
}

// building returns building id from chunk data.
func buildingIn(d *proto.ChunkData, id uint64) *proto.Building {
	if d == nil || d.Buildings == nil {
		return nil
	}
	for i := range d.Buildings.Buildings {
		if d.Buildings.Buildings[i].ID == id {
			return &d.Buildings.Buildings[i]
		}
	}
	return nil
}

func propIn(d *proto.ChunkData, id uint64) *proto.Prop {
	if d == nil || d.Props == nil {
		return nil
	}
	for i := range d.Props.Props {
		if d.Props.Props[i].ID == id {
			return &d.Props.Props[i]
		}
	}
	return nil
}

// checkScenario verifies that the client's chunks show the scenario's
// state (after the scenario, or after reloading it).
func checkScenario(t *testing.T, c *simtest.Client, s *scenario) {
	t.Helper()
	b := buildingIn(c.Data[s.bldChunk], s.bld.ID)
	if b == nil {
		t.Fatal("building missing")
	}
	for k, st := range s.states {
		if got := b.Components[k].State; got != st {
			t.Errorf("component %d state %d, want %d", k, got, st)
		}
	}
	if h := b.Components[s.damaged].Health; s.states[s.damaged] == 1 && (h < 0.69 || h > 0.71) {
		t.Errorf("damaged component health %v, want 0.7", h)
	}
	for _, k := range s.destroyed {
		if b.Components[k].State != 3 {
			t.Errorf("destroyed foundation %d state %d", k, b.Components[k].State)
		}
	}
	db := c.Data[s.bldChunk].Debris
	if db == nil || len(db.Pieces) != len(s.debris) {
		t.Fatalf("debris section %+v, want %d pieces", db, len(s.debris))
	}
	for _, pc := range db.Pieces {
		want, ok := s.debris[pc.Component]
		if !ok || pc.Pos != want.pos || pc.Rot != want.rot || pc.Building != s.bld.ID {
			t.Errorf("debris %+v, want %+v", pc, want)
		}
		if b.Components[pc.Component].State != 2 {
			t.Errorf("debris component %d state %d", pc.Component, b.Components[pc.Component].State)
		}
	}
	if propIn(c.Data[s.from], s.moved.ID) != nil {
		t.Error("moved prop still generated at its origin")
	}
	if p := propIn(c.Data[s.to], s.moved.ID); p == nil || p.Pos != s.movedTo || p.Flags&1 == 0 || p.Kind != s.moved.Kind {
		t.Errorf("moved prop in its new chunk: %+v", p)
	}
	if propIn(c.Data[s.remChunk], s.removed.ID) != nil {
		t.Error("removed prop still present")
	}
	var spawned *proto.Prop
	if d := c.Data[s.spawned]; d != nil && d.Props != nil {
		for i := range d.Props.Props {
			if d.Props.Props[i].Flags&2 != 0 {
				spawned = &d.Props.Props[i]
			}
		}
	}
	if spawned == nil || spawned.ID&uint64(world.RuntimeIDBit) == 0 {
		t.Errorf("player-placed prop: %+v", spawned)
	}
	if v := c.Data[s.vegChunk].Vegetation; v == nil || int(s.vegIndex) >= len(v.Plants) || v.Plants[s.vegIndex].State != 1 {
		t.Errorf("destroyed plant %v/%d not destroyed", s.vegChunk, s.vegIndex)
	}
}
