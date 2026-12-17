package settle

import (
	"math"
	"slices"
	"testing"

	"ultrareal/core/world"
)

// Use a gentle sloping surface to test the planner independently of the
// landscape generator and to catch an incorrectly clamped terrain window.
func crossingSlope(x, z float64) float64 { return 70 + .011*x + .014*z }

func TestCrossingRoadAndDistricts(t *testing.T) {
	for _, seed := range []uint64{7, 42, math.MaxUint64} {
		p := NewPlan(world.DefaultConfig("highland_crossing", seed), crossingSlope)
		s := p.Summary()
		if math.Abs(s.Spawn[0]+600) > 25 || p.Surface(s.Spawn[0], s.Spawn[2]) != SurfaceSidewalk {
			t.Fatalf("seed %d spawn outside suburban pavement: %v", seed, s.Spawn)
		}
		main := p.roads[0]
		if main.Class != Collector || main.Pts[0].X > -2750 || main.Pts[len(main.Pts)-1].X < 3100 {
			t.Fatalf("seed %d: no continuous forest-to-basin collector", seed)
		}
		for _, r := range p.roads {
			// A link to an earlier road gives a path back to the collector.
			if r.Index > 0 && (r.Start.Road < 0 || r.Start.Road >= r.Index) {
				t.Fatalf("seed %d: orphaned road %d", seed, r.Index)
			}
			for i, q := range r.Pts {
				if p.Surface(q.X, q.Z) != SurfaceAsphalt {
					t.Fatalf("seed %d: break in road %d at %v", seed, r.Index, q)
				}
				if i > 0 && math.Abs(r.H[i]-r.H[i-1]) > r.MaxGrade()*(r.S[i]-r.S[i-1])+1e-9 {
					t.Fatalf("seed %d: excessive grade on road %d at %v", seed, r.Index, q)
				}
			}
			if r.Index > 0 {
				a, _, h := p.roads[r.Start.Road].At(r.Start.S)
				if r.Pts[0].Dist(a) > 1e-6 || math.Abs(r.H[0]-h) > 1e-6 {
					t.Fatalf("seed %d: disconnected junction at road %d", seed, r.Index)
				}
			}
		}
		for _, x := range []float64{-2670, -1150, 1850, 3000} {
			at, _ := main.project(Vec2{X: x})
			q, dir, h := main.At(at)
			side := q.Add(dir.Perp().Scale(main.HalfAsphalt() + main.Verge() + main.Sidewalk()/2))
			if math.Abs(h-crossingSlope(q.X, q.Z)) > .1 || p.Surface(side.X, side.Z) != SurfaceSidewalk {
				t.Fatalf("seed %d: ungraded main road or missing pavement near %v", seed, q)
			}
		}

		var count, parks, garages [3]int
		var width [3]float64
		var high, midRise int
		for _, l := range p.lots {
			area := -1
			for i, x := range []float64{-1550, -600, 250} {
				if math.Abs(l.Box.C.X-x) < 250 {
					area = i
				}
			}
			if area < 0 {
				t.Fatalf("seed %d: rural gap filled at %v", seed, l.Box.C)
			}
			if l.Zone == ZonePark {
				parks[area]++
			}
			if l.Building < 0 {
				continue
			}
			b := p.buildings[l.Building]
			count[area]++
			width[area] += l.Box.HU * 2
			if b.Flags&BuildingHasGarage != 0 {
				garages[area]++
			}
			if b.Floors > 2 {
				if area != 2 {
					t.Fatalf("seed %d: mid-rise outside city at %v", seed, b.Origin)
				}
				midRise++
				high = max(high, int(b.Floors))
			}
			for _, c := range b.Footprint().Corners() {
				if !l.Box.Contains(c, 1e-6) {
					t.Fatalf("seed %d: building %d extends past lot", seed, l.Building)
				}
			}
			if l.Road == 0 {
				drive := p.drives[l.Driveway]
				s, d := main.project(drive.a)
				if math.Abs(d-main.HalfAsphalt()) > .1 || s < drive.sa || s > drive.sb {
					t.Fatalf("seed %d: misaligned driveway on collector at %v", seed, drive.a)
				}
			}
		}
		if count[0] < 30 || count[1] < 40 || count[2] < 90 || midRise < 45 || high < 5 || slices.Min(parks[:]) == 0 {
			t.Fatalf("seed %d: missing districts, parks or skyline: %v, %v, %d mid-rise, %d floors", seed, count, parks, midRise, high)
		}
		if width[0]/float64(count[0])+3 >= width[1]/float64(count[1]) || garages[0] >= garages[1] || garages[2] > 0 {
			t.Fatalf("seed %d: town and suburb lots or garages lost their character", seed)
		}
	}
}

func TestCrossingDeterministic(t *testing.T) {
	cfg := world.DefaultConfig("highland_crossing", 7)
	a, b := NewPlan(cfg, crossingSlope), NewPlan(cfg, crossingSlope)
	if a.Summary() != b.Summary() || !slices.Equal(a.roads[0].Pts, b.roads[0].Pts) {
		t.Fatal("inconsistent crossing layout")
	}
	for i, x := range a.buildings {
		y := b.buildings[i]
		if x.ID != y.ID || x.Floors != y.Floors || x.Origin != y.Origin || x.Style != y.Style {
			t.Fatalf("unstable building %d", i)
		}
	}
	cfg.Seed++
	if slices.Equal(a.roads[0].Pts, NewPlan(cfg, crossingSlope).roads[0].Pts) {
		t.Fatal("seed did not affect the pass road")
	}
}

func BenchmarkCrossingPlan(b *testing.B) {
	cfg := world.DefaultConfig("highland_crossing", 7)
	b.ReportAllocs()
	for b.Loop() {
		NewPlan(cfg, crossingSlope)
	}
}
