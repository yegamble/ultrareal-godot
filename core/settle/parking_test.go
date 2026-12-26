package settle

import (
	"math"
	"testing"

	"ultrareal/core/world"
)

func TestParkingClearances(t *testing.T) {
	for _, seed := range testSeeds {
		p := testPlan(t, seed)
		sides := make([]int, len(p.roads))
		var counts [3]int
		for i, f := range p.features {
			if f.Kind < FeatureSedan {
				continue
			}
			counts[f.Kind-FeatureSedan]++
			q := Vec2{f.Pos[0], f.Pos[2]}
			r := p.roads[f.Road]
			s, d := r.project(q)
			pt, tangent, _ := r.At(s)
			side := 1
			if tangent.Perp().Dot(q.Sub(pt)) < 0 {
				side = -1
			}
			if sides[f.Road] != 0 && sides[f.Road] != side {
				t.Fatalf("seed %d road %d has parking on both sides", seed, f.Road)
			}
			sides[f.Road] = side
			car := OBB{C: q, U: yawLocalToWorld(f.Yaw, 0, 1), HU: 2.4, HV: 1.08}
			if car.U.Dot(tangent.Scale(float64(side))) < 0.995 || r.HalfAsphalt()-d < 1.15 || r.HalfAsphalt()-d > 1.4 {
				t.Fatalf("seed %d vehicle %d at %v misaligned with road %d", seed, i, q, f.Road)
			}
			x, z := world.ChunkOf(q.X, q.Z).Origin()
			if q.X-x <= 2.75 || q.Z-z <= 2.75 || x+64-q.X <= 2.75 || z+64-q.Z <= 2.75 {
				t.Fatalf("seed %d vehicle %d straddles chunk boundary", seed, i)
			}
			for _, corner := range car.Corners() {
				if p.Surface(corner.X, corner.Z) != SurfaceAsphalt {
					t.Fatalf("seed %d vehicle %d off asphalt at %v", seed, i, corner)
				}
			}
			for _, road := range p.roads {
				for _, j := range []Junction{road.Start, road.End} {
					if j.Road == r.Index && math.Abs(j.S-s) < 13.9 {
						t.Fatalf("seed %d vehicle %d at junction", seed, i)
					}
				}
				if road.CulDeSac && car.Dist(road.Pts[len(road.Pts)-1]) < road.BulbR {
					t.Fatalf("seed %d vehicle %d in turning circle", seed, i)
				}
			}
			for _, drive := range p.drives {
				if car.Grow(0.59).Overlaps(drive.box, 0) {
					t.Fatalf("seed %d vehicle %d blocks driveway", seed, i)
				}
			}
			for _, pr := range p.props {
				if car.Dist(Vec2{pr.Pos[0], pr.Pos[2]}) < propRadius(pr.Kind) {
					t.Fatalf("seed %d vehicle %d overlaps prop %d", seed, i, pr.ID)
				}
			}
			for k, other := range p.features {
				if i == k {
					continue
				}
				op := Vec2{other.Pos[0], other.Pos[2]}
				if (other.Kind == FeatureHydrant && car.Dist(op) < 4.6) ||
					(other.Kind >= FeatureSedan && q.Dist(op) < 5.9) || car.Dist(op) < 0.35 {
					t.Fatalf("seed %d vehicle %d too close to feature %d (kind %d)", seed, i, k, other.Kind)
				}
			}
		}
		total := counts[0] + counts[1] + counts[2]
		if total < 3 || total >= len(p.buildings) {
			t.Fatalf("seed %d: implausible parked fleet %d with %d houses", seed, total, len(p.buildings))
		}
		summary := p.Summary()
		for k, n := range counts {
			if summary.Features[int(FeatureSedan)+k] != n {
				t.Fatalf("seed %d: incorrect fleet counts", seed)
			}
		}
		t.Logf("seed %d: %v vehicles by kind for %d houses", seed, counts, len(p.buildings))
	}
}

func TestParkingEra(t *testing.T) {
	for _, era := range []string{"medieval", "modern", "contemporary"} {
		p := stylePlan(7, "contemporary", era)
		count := 0
		for _, f := range p.features {
			if f.Kind >= FeatureSedan {
				count++
			}
		}
		if (era == "medieval") != (count == 0) {
			t.Fatalf("unexpected parking for %s, %d cars", era, count)
		}
	}
}
