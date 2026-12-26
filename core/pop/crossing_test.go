package pop

import (
	"math"
	"testing"

	"ultrareal/core/settle"
	"ultrareal/core/world"
)

func TestCrossingWalkAndStoreys(t *testing.T) {
	cfg := world.DefaultConfig("highland_crossing", 7)
	base := func(x, z float64) float64 { return 70 }
	plan := settle.NewPlan(cfg, base)
	m := NewModel(cfg, plan, base, nil)
	r := m.Route([2]float64{-2750, 0}, [2]float64{3100, 0})
	if !r.OK || r.LengthM < 5850 || r.LengthM > 6300 {
		t.Fatalf("incomplete footway, length %g: %s", r.LengthM, r.Error)
	}
	checked := 0
	for j, b := range plan.Buildings() {
		if b.Floors < 3 {
			continue
		}
		door := m.graph.Door(j)
		if door < 0 {
			t.Fatalf("mid-rise %d has no entry", j)
		}
		in := buildIndoor(b, m.graph.pos[door], 2, false, false)
		if in == nil {
			t.Fatal("no interior")
		}
		top := 0
		for i, s := range in.spots {
			route := in.routes[i]
			pts := route.pl.pts
			for k := 1; k < len(pts)-1; k++ {
				r := route.room[k]
				if r != route.room[k-1] || b.Rooms[r].Type != settle.RoomHall {
					continue
				}
				x, z := worldToLocal(b.Origin, b.Yaw, pts[k][0], pts[k][2])
				px, pz := worldToLocal(b.Origin, b.Yaw, pts[k-1][0], pts[k-1][2])
				if math.Abs(pz-z) > 1e-6 && math.Max(math.Abs(px), math.Abs(x)) > 1e-6 {
					t.Fatalf("building %d: route outside centre aisle (%g,%g) -> (%g,%g)", j, px, pz, x, z)
				}
			}
			if s.kind != spotStand || s.roomTyp != settle.RoomHall {
				continue
			}
			steps := 0
			for k := 1; k < len(pts)-1; k++ {
				dy := pts[k-1][1] - pts[k][1]
				if math.Abs(dy) < .01 {
					continue
				}
				if math.Abs(dy-2.85) > 1e-6 {
					t.Fatalf("route skipped a floor at building %d: %g", j, dy)
				}
				steps++
			}
			if steps != int(s.storey) {
				t.Fatalf("got %d stair flights from level %d", steps, s.storey)
			}
			top = max(top, steps)
		}
		if top != int(b.Floors)-1 {
			t.Fatalf("top floor unreachable in building %d", j)
		}
		checked++
	}
	if checked == 0 {
		t.Fatal("no mid-rise buildings tested")
	}
}
