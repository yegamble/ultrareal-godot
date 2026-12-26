package settle

import (
	"fmt"
	"math"
	"slices"
	"sync"
	"testing"

	"ultrareal/core/material"
	"ultrareal/core/structure"
)

// allBuildings returns every building of the test plans: the default
// architecture style for every test seed plus one plan per other style.
func allBuildings(t testing.TB) []*Building {
	var out []*Building
	for _, s := range testSeeds {
		out = append(out, testPlan(t, s).Buildings()...)
	}
	for _, p := range styleTestPlans() {
		out = append(out, p.Buildings()...)
	}
	return out
}

var (
	stylePlansOnce sync.Once
	stylePlans     []*Plan
)

// styleTestPlans covers the new floor plans and each non-default architecture
// profile, so every house check also covers their forms and materials.
func styleTestPlans() []*Plan {
	stylePlansOnce.Do(func() {
		for _, s := range []uint64{7, 42, 1234} {
			cfg := testConfig(s)
			cfg.ConnectedRooms = true
			stylePlans = append(stylePlans, NewPlan(cfg, hills(s)))
		}
		for _, prof := range archProfiles[1:] {
			stylePlans = append(stylePlans, stylePlan(7, prof.name, "modern"))
		}
	})
	return stylePlans
}

func isFurniture(k ComponentKind) bool {
	switch k {
	case KindFurnitureGeneric, KindBed, KindTable, KindChair, KindSofa, KindCabinet, KindFixture, KindStair:
		return true
	}
	return false
}

func TestEveryRoomReachable(t *testing.T) {
	for _, b := range allBuildings(t) {
		n := len(b.Rooms)
		adj := make([][]int, n+1) // node n = outside
		node := func(r int) int {
			if r < 0 {
				return n
			}
			return r
		}
		for _, d := range b.Doors {
			a, c := node(d.RoomA), node(d.RoomB)
			adj[a] = append(adj[a], c)
			adj[c] = append(adj[c], a)
		}
		// stairs connect the halls of consecutive storeys
		if b.stair != nil {
			for k := 0; k+1 < int(b.Floors); k++ {
				lo, hi := b.roomAt(k, (b.stair.x0+b.stair.x1)/2, b.stair.z0+0.1), b.roomAt(k+1, (b.stair.x0+b.stair.x1)/2, b.stair.z0-0.3)
				if lo < 0 || hi < 0 {
					t.Fatalf("building %x: stair does not connect storeys %d/%d", b.ID, k, k+1)
				}
				adj[lo] = append(adj[lo], hi)
				adj[hi] = append(adj[hi], lo)
			}
		} else if b.Floors > 1 {
			t.Fatalf("building %x: %d floors without stair", b.ID, b.Floors)
		}
		seen := make([]bool, n+1)
		q := []int{n}
		seen[n] = true
		for len(q) > 0 {
			x := q[0]
			q = q[1:]
			for _, y := range adj[x] {
				if !seen[y] {
					seen[y] = true
					q = append(q, y)
				}
			}
		}
		for i, r := range b.Rooms {
			if !seen[i] {
				t.Errorf("building %x (%s): %s on storey %d unreachable", b.ID, b.Archetype, r.Type, r.Storey)
			}
		}
	}
}

func TestRoomSizesPlausible(t *testing.T) {
	minArea := map[RoomType]float64{RoomLiving: 11, RoomKitchen: 6.5, RoomBedroom: 6.5, RoomMaster: 9, RoomBathroom: 3.5,
		RoomWC: 1.4, RoomGarage: 18, RoomHall: 4, RoomDining: 6.5, RoomUtility: 2.5, RoomFamily: 9, RoomStudy: 6}
	for _, b := range allBuildings(t) {
		hasKitchen, hasBath, hasBed := false, false, false
		for _, r := range b.Rooms {
			w, d := r.X1-r.X0, r.Z1-r.Z0
			if math.Min(w, d) < 1.1 || r.Area() < minArea[r.Type] {
				t.Errorf("building %x: %s %.1f×%.1f m too small", b.ID, r.Type, w, d)
			}
			hasKitchen = hasKitchen || r.Type == RoomKitchen
			hasBath = hasBath || r.Type == RoomBathroom
			hasBed = hasBed || r.Type == RoomBedroom || r.Type == RoomMaster
		}
		if !hasKitchen || !hasBath || !hasBed {
			t.Errorf("building %x lacks kitchen/bath/bedroom", b.ID)
		}
	}
}

// overlap returns the penetration of two components' bounds along each axis.
func penetration(a, b *Component) (float64, float64, float64) {
	amn, amx, bmn, bmx := a.Min(), a.Max(), b.Min(), b.Max()
	return math.Min(amx[0], bmx[0]) - math.Max(amn[0], bmn[0]),
		math.Min(amx[1], bmx[1]) - math.Max(amn[1], bmn[1]),
		math.Min(amx[2], bmx[2]) - math.Max(amn[2], bmn[2])
}

func TestNoComponentOverlaps(t *testing.T) {
	const tol = 0.005
	bad := 0
	for _, b := range allBuildings(t) {
		comps, _ := b.AllComponents(true)
		// sweep and prune along X
		type bound struct {
			i        int
			min, max [3]float64
		}
		var bs []bound
		for i := range comps {
			if !comps[i].isRoofShell() { // roofs are shells around the attic; gables and chimneys sit inside their bounds
				bs = append(bs, bound{i, comps[i].Min(), comps[i].Max()})
			}
		}
		slices.SortFunc(bs, func(p, q bound) int { return cmpF(p.min[0], q.min[0]) })
		for x := range bs {
			for y := x + 1; y < len(bs) && bs[y].min[0] < bs[x].max[0]-tol; y++ {
				i, j := bs[x].i, bs[y].i
				a, c := &comps[i], &comps[j]
				if (a.Flags&FlagOpeningParent != 0 && c.Kind == KindWindowFrame) || (c.Flags&FlagOpeningParent != 0 && a.Kind == KindWindowFrame) {
					continue // glass inside its frame
				}
				dx, dy, dz := penetration(a, c)
				if dx > tol && dy > tol && dz > tol {
					bad++
					if bad < 10 {
						t.Errorf("building %x (%s): component %d (kind %d) overlaps %d (kind %d) by %.3f/%.3f/%.3f",
							b.ID, b.Archetype, i, a.Kind, j, c.Kind, dx, dy, dz)
					}
				}
			}
		}
	}
	if bad > 0 {
		t.Fatalf("%d overlapping pairs", bad)
	}
}

func TestDoorsNotBlocked(t *testing.T) {
	for _, b := range allBuildings(t) {
		comps, _ := b.AllComponents(true)
		for di, d := range b.Doors {
			y0 := floorY(d.Storey)
			for _, sgn := range []float64{-1, 1} {
				// 0.7 m deep clear zone on each side of the leaf, beyond the wall
				off := b.style.tExt/2 + 0.02
				var zone [4]float64 // x0,z0,x1,z1
				if d.Axis == 0 {
					z := d.Line + sgn*off
					zone = [4]float64{d.A, math.Min(z, z+sgn*0.7), d.B, math.Max(z, z+sgn*0.7)}
				} else {
					x := d.Line + sgn*off
					zone = [4]float64{math.Min(x, x+sgn*0.7), d.A, math.Max(x, x+sgn*0.7), d.B}
				}
				for ci := range comps {
					c := &comps[ci]
					if !isFurniture(c.Kind) {
						continue
					}
					mn, mx := c.Min(), c.Max()
					if mx[1] <= y0+0.01 || mn[1] >= y0+d.Head {
						continue
					}
					if mn[0] < zone[2]-1e-6 && mx[0] > zone[0]+1e-6 && mn[2] < zone[3]-1e-6 && mx[2] > zone[1]+1e-6 {
						t.Errorf("building %x: door %d (kind %d) blocked by component %d (kind %d)", b.ID, di, d.Kind, ci, c.Kind)
					}
				}
			}
		}
	}
}

func TestWindowsOnlyInExteriorWalls(t *testing.T) {
	for _, b := range allBuildings(t) {
		for wi, w := range b.Windows {
			mid := (w.A + w.B) / 2
			outside := false
			for _, sgn := range []float64{-1, 1} {
				x, z := mid, w.Line+sgn*(b.style.tExt/2+0.1)
				if w.Axis == 1 {
					x, z = w.Line+sgn*(b.style.tExt/2+0.1), mid
				}
				clear := true
				for k := 0; k <= w.Storey; k++ {
					if b.storeyOwner(k, x, z) >= 0 {
						clear = false
					}
				}
				outside = outside || clear
			}
			if !outside {
				t.Errorf("building %x: window %d is not in an outside wall", b.ID, wi)
			}
		}
		// every glass pane belongs to a registered window
		frames := 0
		for _, c := range b.Components {
			if c.Kind == KindWindowFrame {
				frames++
			}
		}
		if frames != len(b.Windows) {
			t.Errorf("building %x: %d frames for %d windows", b.ID, frames, len(b.Windows))
		}
	}
}

func TestComponentListContract(t *testing.T) {
	for _, b := range allBuildings(t) {
		head := len(b.Components)
		comps, links := b.AllComponents(true)
		for i, c := range comps {
			if (i < head) == (c.Flags&FlagInterior != 0) {
				t.Fatalf("building %x: component %d (kind %d) interior flag %v at head=%v", b.ID, i, c.Kind, c.Flags&FlagInterior != 0, i < head)
			}
			if !(c.Mass > 0) || c.Size[0] <= 0 || c.Size[1] <= 0 || c.Size[2] <= 0 {
				t.Fatalf("building %x: component %d has mass %v size %v", b.ID, i, c.Mass, c.Size)
			}
			if _, ok := material.Get(c.Material); !ok {
				t.Fatalf("bad material")
			}
			if c.Kind > KindRoofHip {
				t.Fatalf("bad kind")
			}
		}
		for _, l := range b.Links {
			if int(l.A) >= head || int(l.B) >= head {
				t.Fatalf("building %x: head link references tail", b.ID)
			}
		}
		for _, l := range links {
			if int(l.A) >= len(comps) || int(l.B) >= len(comps) || l.A == l.B {
				t.Fatalf("building %x: bad link %+v", b.ID, l)
			}
		}
		// Interior is a pure function: regenerating gives the same result.
		t1, _ := b.Interior()
		t2, _ := b.Interior()
		if fmt.Sprint(t1) != fmt.Sprint(t2) {
			t.Fatalf("building %x: Interior not deterministic", b.ID)
		}
	}
}

func TestFurnitureInsideRoomsOnFloor(t *testing.T) {
	var beds, sinks, toilets int
	for _, b := range allBuildings(t) {
		tail, _ := b.Interior()
		for _, c := range tail {
			if c.Room < 0 || !isFurniture(c.Kind) || c.Kind == KindStair {
				continue
			}
			r := b.Rooms[c.Room]
			mn, mx := c.Min(), c.Max()
			if mn[0] < r.X0-1e-6 || mx[0] > r.X1+1e-6 || mn[2] < r.Z0-1e-6 || mx[2] > r.Z1+1e-6 {
				t.Errorf("building %x: furniture kind %d outside its %s", b.ID, c.Kind, r.Type)
			}
			if math.Abs(mn[1]-r.Floor) > 1e-9 {
				t.Errorf("building %x: furniture kind %d not on the floor", b.ID, c.Kind)
			}
			switch {
			case c.Kind == KindBed:
				beds++
			case c.Kind == KindFixture && c.Material == material.MetalSheet && c.Size[1] < 1:
				sinks++
			case c.Kind == KindFixture && c.Material == material.Ceramic && c.Size[0] < 0.75 && c.Size[2] < 0.75 && c.Size[1] < 0.82:
				toilets++
			}
		}
	}
	if beds == 0 || sinks == 0 || toilets == 0 {
		t.Fatalf("missing furniture: beds %d kitchen units %d toilets %d", beds, sinks, toilets)
	}
}

func TestHouseVariety(t *testing.T) {
	arch := map[string]bool{}
	mats := map[material.ID]bool{}
	var one, two, garage, hip, gable, chimney int
	for _, b := range allBuildings(t) {
		arch[b.Archetype] = true
		mats[b.style.ext] = true
		if b.Floors == 1 {
			one++
		} else {
			two++
		}
		if b.Flags&BuildingHasGarage != 0 {
			garage++
		}
		if b.Flags&BuildingHipRoof != 0 {
			hip++
		} else {
			gable++
		}
		if b.Flags&BuildingHasChimney != 0 {
			chimney++
		}
	}
	if len(arch) < 5 || len(mats) < 2 || one == 0 || two == 0 || garage == 0 || hip == 0 || gable == 0 || chimney == 0 {
		t.Fatalf("too little variety: archetypes %v materials %v 1/2-storey %d/%d garages %d hip/gable %d/%d chimneys %d",
			arch, mats, one, two, garage, hip, gable, chimney)
	}
}

func TestMassesPlausible(t *testing.T) {
	for _, b := range allBuildings(t) {
		comps, _ := b.AllComponents(true)
		var total, area float64
		for _, c := range comps {
			if c.Class != structure.Ground {
				total += c.Mass
			}
		}
		for _, r := range b.Rooms {
			area += r.Area()
		}
		// Dead load above the foundation per m² of floor: ~150-400 kg for
		// timber frame, ~800-1500 for brick, up to ~2500 for solid 450 mm
		// stone walls.
		if perM2 := total / area; perM2 < 120 || perM2 > 2600 {
			t.Errorf("building %x (%v): %.0f kg/m² of floor", b.ID, b.style.ext, perM2)
		}
	}
}

func BenchmarkHouse(b *testing.B) {
	p := params{style: styleMix{timber: 0.5, brick: 0.5}, twoStorey: 0.5, garage: 0.5}
	b.ReportAllocs()
	i := 0
	for b.Loop() {
		newHouse(7, i%64, p, houseFit{maxW: 17, maxD: 18})
		i++
	}
}

func BenchmarkInterior(b *testing.B) {
	bs := testPlan(b, 7).Buildings()
	b.ReportAllocs()
	i := 0
	for b.Loop() {
		bs[i%len(bs)].Interior()
		i++
	}
}

func TestConnectedPlans(t *testing.T) {
	var compact, entries, halls, kitchens int
	for _, pl := range styleTestPlans() {
		if !pl.cfg.ConnectedRooms {
			continue
		}
		for _, b := range pl.Buildings() {
			var direct, living, lobby bool
			for _, door := range b.Doors {
				a := b.Rooms[door.RoomA].Type
				if door.Kind == DoorFront {
					if a == RoomLiving {
						entries++
						living = true
					}
					if a == RoomHall {
						halls++
					}
				}
				if door.RoomB >= 0 {
					btype := b.Rooms[door.RoomB].Type
					if a == RoomKitchen && btype == RoomLiving || a == RoomLiving && btype == RoomKitchen {
						if door.B-door.A < 0.89 {
							t.Fatal("narrow kitchen opening")
						}
						direct = true
					}
				}
			}
			if direct {
				kitchens++
			}
			for _, r := range b.Rooms {
				if r.Type == RoomHall && r.Storey == 0 && r.Z1-r.Z0 < 3 {
					lobby = true
				}
			}
			if lobby {
				compact++
				if !living || !direct {
					t.Fatalf("lot %d missing bungalow entrance or kitchen connection", b.Lot)
				}
			}
		}
	}
	if compact == 0 || entries == 0 || halls == 0 || kitchens == 0 {
		t.Fatalf("compact %d, living entry %d, hall entry %d, direct %d", compact, entries, halls, kitchens)
	}
}
