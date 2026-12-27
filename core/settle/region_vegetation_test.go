package settle

import (
	"math"
	"testing"
)

func TestRegionSightlines(t *testing.T) {
	// Both children begin at the same T. The rear of the T is open
	// countryside, so only the radial rule affects the negative Z axis.
	makePlan := func(info *RegionInfo) *Plan {
		pl := &planner{Plan: &Plan{region: info, p: params{half: 256}}}
		for i, leg := range [][2]Vec2{{{-128, 0}, {0, 0}}, {{0, 0}, {128, 0}}, {{0, 0}, {0, 72}}} {
			r := &Road{Index: i, Class: Collector, Pts: resample(leg[:], 3), Start: Junction{Road: 0}, spec: specOf(Collector)}
			if i == 0 {
				r.Start.Road = -1
			}
			if i == 2 {
				r.Class, r.spec, r.CulDeSac, r.BulbR = Local, specOf(Local), true, 9
			}
			r.S = cumulative(r.Pts)
			r.H = make([]float64, len(r.Pts))
			pl.roads = append(pl.roads, r)
		}
		pl.buildings = []*Building{{Origin: [3]float64{96, 1, 96}, HalfW: 5, HalfD: 4}}
		if pl.base == nil {
			pl.base = func(x, z float64) float64 { return 0 }
		}
		if pl.tg == nil {
			pl.tg = newTerrainGrid(pl.base, pl.p.half, pl.p.half, 8)
		}
		pl.buildGradeIndex()
		return pl.Plan
	}
	p, legacy := makePlan(&RegionInfo{}), makePlan(nil)
	if legacy.grade.sightlines != nil || len(p.grade.sightlines[p.grade.cellAt(0, 0)]) != 1 {
		t.Fatal("incorrect regional junction index")
	}
	for _, tc := range []struct {
		name            string
		x, z, want, old float64
	}{
		{"contact", 0, 0, 0, 0},
		{"junction limit", 0, -24, 0, 1},
		{"diagonal radial limit", 14.4, -19.2, 0, 1},
		{"junction taper", 0, -30, .5, 1},
		{"junction fade end", 0, -36, 1, 1},
		{"local shoulder", 9, 48, 0, 1},
		{"collector shoulder", -96, 11.1, 0, 1},
		{"collector taper", -96, 12.6, .5, 1},
		{"rural stand", -96, 14.1, 1, 1},
		{"bulb", 0, 87, 0, 1},
		{"bulb taper", 0, 89.3, .5, 1},
		{"home pad", 101, 96, 0, 0},
		{"home buffer", 107, 96, 0, 1},
		{"home taper", 108.5, 96, .5, 1},
		{"home fade end", 110, 96, 1, 1},
		{"untouched", 200, -200, 1, 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			x, z := tc.x, tc.z
			if got := p.VegetationFactor(x, z); math.Abs(got-tc.want) > 1e-10 || p.Cleared(x, z) != (tc.want == 0) {
				t.Errorf("trial factor %g, want %g", got, tc.want)
			}
			if got := legacy.VegetationFactor(x, z); got != tc.old || legacy.Cleared(x, z) != (tc.old == 0) {
				t.Errorf("legacy factor %g, want %g", got, tc.old)
			}
			if p.Height(x, z, 4) != legacy.Height(x, z, 4) || p.Surface(x, z) != legacy.Surface(x, z) {
				t.Fatal("vegetation changed grading or surface")
			}
		})
	}
	if a := testing.AllocsPerRun(100, func() { p.VegetationFactor(200, -200) }); a != 0 {
		t.Errorf("natural query allocates %v", a)
	}
}
