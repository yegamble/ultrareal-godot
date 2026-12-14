package settle

import (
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
