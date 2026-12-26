package settle

import (
	"math"
	"slices"
	"testing"

	"ultrareal/core/world"
)

// Ternwick on seed 42 has a straight 256 m outside approach. Its final
// lamp is centred on the crosswalk at station 248, obstructing node 8.
func TestRegionTernwickCrossing(t *testing.T) {
	cfg := world.DefaultConfig("region", 42)
	cfg.SizeM = 4096
	pl := &planner{Plan: &Plan{cfg: cfg, p: deriveParams(cfg), region: &RegionInfo{}, base: func(x, z float64) float64 { return 2.5 }, center: Vec2{64, 1792}, radius: 600}}
	for i, leg := range [][2]Vec2{{{64, 2048}, {64, 1792}}, {{64, 1792}, {64, 1664}}, {{64, 1792}, {136, 1792}}} {
		r := &Road{Index: i, Class: Collector, spec: specOf(Collector), Start: Junction{Road: 0, S: 256}, Pts: resample(leg[:], 3)}
		if i == 0 {
			r.Start = Junction{Road: -1}
		}
		if i == 2 {
			r.Class, r.spec = Local, specOf(Local)
		}
		r.S = cumulative(r.Pts)
		r.H = make([]float64, len(r.Pts))
		for j := range r.H {
			r.H[j] = 2.5
		}
		pl.roads = append(pl.roads, r)
	}
	if pl.tg == nil {
		pl.tg = newTerrainGrid(pl.base, pl.p.half, pl.p.half, 8)
	}
	pl.buildGradeIndex()
	pl.placeFeatures()
	before := slices.Clone(pl.features)
	conflict := slices.IndexFunc(before, func(f PointFeature) bool {
		return f.Kind == FeatureStreetlight && f.Pos[0] == 68.25 && f.Pos[2] == 1800
	})
	if conflict < 0 {
		t.Fatal("fixture did not reproduce seed 42 crossing obstruction")
	}
	if err := pl.clearCrossings(); err != nil {
		t.Fatal(err)
	}
	if len(pl.features) != len(before) {
		t.Fatal("furniture count changed")
	}
	for i, f := range pl.features {
		if i != conflict && f != before[i] {
			t.Errorf("unrelated post %d changed", i)
		}
		if i == conflict && (f.Road != 0 || f.Kind != FeatureStreetlight || f.Pos[0] != 68.25 || f.Pos[2] != 1803.5 || f.Yaw != before[i].Yaw) {
			t.Errorf("unexpected relocation %+v", f)
		}
	}
	checkTernwickCrossing(t, pl.Plan)
}

func checkTernwickCrossing(t *testing.T, p *Plan) {
	t.Helper()
	for _, f := range p.PointFeatures() {
		q := Vec2{f.Pos[0], f.Pos[2]}
		if d, _ := segDist(q, Vec2{58.1, 1800}, Vec2{69.9, 1800}); d < 0.60 {
			t.Errorf("feature %d at %v intrudes on seed 42 collector crossing by %.3f m", f.Kind, q, 0.60-d)
		}
	}
}

// Reproduce the final northbound collector and local junction at Highfold.
// The capsule encountered the west kerb on the way east at z=455.976.
func TestRegionHighfoldDroppedKerbs(t *testing.T) {
	build := func(info *RegionInfo) *Plan {
		pl := &planner{Plan: &Plan{p: params{half: 2048}, region: info, base: func(x, z float64) float64 { return 44.5 }}}
		for i, leg := range [][2]Vec2{{{1536, 1468.9648691}, {1536, 448}}, {{1536, 448}, {1495.27301238, 388.62565807}}} {
			r := &Road{Index: i, Class: Collector, spec: specOf(Collector), Start: Junction{Road: -1}, End: Junction{Road: -1}, Pts: resample(leg[:], 3)}
			if i == 1 {
				r.Class, r.spec = Local, specOf(Local)
				r.Start = Junction{Road: 0, S: pl.roads[0].Length()}
			}
			r.S = cumulative(r.Pts)
			r.H = make([]float64, len(r.Pts))
			for j := range r.H {
				r.H[j] = 44.5
			}
			pl.roads = append(pl.roads, r)
		}
		if pl.tg == nil {
			pl.tg = newTerrainGrid(pl.base, pl.p.half, pl.p.half, 8)
		}
		pl.buildGradeIndex()
		pl.buildRoadMeshes()
		pl.index()
		return pl.Plan
	}
	legacy := build(nil)
	if got := highfoldKerbDistances(legacy); got != [2]float64{} {
		t.Fatalf("legacy kerbs changed: %v", got)
	}
	checkHighfoldKerbs(t, build(&RegionInfo{}))
}

func checkHighfoldKerbs(t *testing.T, p *Plan) {
	t.Helper()
	// The two cut ends must clear the crosswalk, with intact kerbs
	// immediately beyond it. Account for float32 chunk coordinates.
	for i, d := range highfoldKerbDistances(p) {
		if math.Abs(d-1) > .002 {
			t.Errorf("Highfold side %d: nearest collidable kerb %.5f m from crossing, want 1 m", i, d)
		}
	}
}

// Inspect the emitted triangles spanning each kerb's midline. Pieces are
// owned by the chunk at the centreline, which lies on a chunk boundary.
func highfoldKerbDistances(p *Plan) [2]float64 {
	const z = 455.976
	out := [2]float64{math.Inf(1), math.Inf(1)}
	for _, c := range []world.ChunkCoord{world.ChunkOf(1532, z), world.ChunkOf(1540, z)} {
		x0, z0 := c.Origin()
		for _, m := range p.RoadMeshesIn(c) {
			if m.Flags&MeshCollidable == 0 {
				continue
			}
			for i := 0; i < len(m.Idx); i += 3 {
				var x, y [3]float64
				for k := range 3 {
					j := 3 * m.Idx[i+k]
					x[k], y[k] = x0+float64(m.Pos[j]), z0+float64(m.Pos[j+2])
				}
				for side, at := range []float64{1532.41, 1539.59} {
					if slices.Min(x[:]) <= at && at <= slices.Max(x[:]) {
						out[side] = min(out[side], max(slices.Min(y[:])-z, z-slices.Max(y[:]), 0))
					}
				}
			}
		}
	}
	return out
}
