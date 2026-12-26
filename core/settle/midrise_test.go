package settle

import (
	"math"
	"testing"

	"ultrareal/core/world"
)

func TestMidRiseStructureAndLandings(t *testing.T) {
	p := deriveParams(world.DefaultConfig("highland_crossing", 7))
	for i := range 30 {
		p.midRise = 3 + i%6
		b := newHouse(uint64(i), i, p, houseFit{15, 15})
		if b == nil || int(b.Floors) != p.midRise {
			t.Fatal("missing mid-rise")
		}
		for _, detail := range []bool{false, true} {
			comps, _, failed := solveRemoving(t, b, detail, nil)
			if len(failed) > 0 {
				f := failed[0]
				t.Fatalf("lot %d, %d storeys detail=%t: failed under own weight: %+v component %+v", i, b.Floors, detail, f, comps[f.Index])
			}
		}
		rooms := make([]bool, len(b.Rooms))
		for _, d := range b.Doors {
			if d.RoomA >= 0 {
				rooms[d.RoomA] = true
			}
			if d.RoomB >= 0 {
				rooms[d.RoomB] = true
			}
		}
		for j, ok := range rooms {
			if !ok {
				t.Fatalf("lot %d room without doorway: %+v", i, b.Rooms[j])
			}
		}
		tail, _ := b.Interior()
		flights := 0
		for _, st := range tail {
			if st.Kind != KindStair {
				continue
			}
			if st.Storey != flights || st.Room < 0 || b.Rooms[st.Room].Type != RoomHall || (st.Yaw < 0) != (flights%2 != 0) {
				t.Fatalf("misaligned stair %+v", st)
			}
			for _, slab := range b.Components {
				if slab.Kind == KindFloorSlab && math.Abs(slab.Max()[1]-st.Max()[1]) < 1e-6 && overlapXZ(&slab, &st) > 1e-6 {
					t.Fatalf("lot %d stair at %d blocked by slab", i, flights)
				}
			}
			flights++
		}
		if flights != p.midRise-1 {
			t.Fatalf("got %d flights on %d levels", flights, p.midRise)
		}
	}
}

func BenchmarkMidRise(b *testing.B) {
	p := deriveParams(world.DefaultConfig("highland_crossing", 7))
	p.midRise = 5
	b.ReportAllocs()
	for b.Loop() {
		newHouse(7, 12, p, houseFit{15, 15})
	}
}
