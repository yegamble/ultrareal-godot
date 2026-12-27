package settle

import (
	"context"
	"errors"
	"fmt"
	"math"
	"os"
	"reflect"
	"testing"

	"ultrareal/core/region"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

func regionFixture(t testing.TB, value uint64, opt terrain.Options) *terrain.Generator {
	t.Helper()
	c := world.DefaultConfig("region", value)
	c.SizeM, c.TerrainElevation, c.WaterCoverage = 4096, 0.25, 0.12
	g, err := terrain.New(c, opt)
	if err != nil {
		t.Fatal(err)
	}
	return g
}

func TestRegionProduction(t *testing.T) {
	if os.Getenv("ULTRAREAL_REGION_PRODUCTION") != "1" {
		t.Skip("set ULTRAREAL_REGION_PRODUCTION=1 for production erosion")
	}
	for _, value := range []uint64{7, 42} {
		t.Run(fmt.Sprint(value), func(t *testing.T) {
			g := regionFixture(t, value, terrain.Options{})
			stats := regionStats{trace: t.Logf}
			p, err := buildRegion(t.Context(), g, &stats)
			t.Logf("alternative %d attempts %d expansions %d tree %d entry %d links %v mm", stats.Alternative, stats.Attempts, stats.Expansions, stats.TreeCostMM, stats.EntryCostMM, stats.LinkCostMM)
			if err != nil {
				t.Fatal(err)
			}
			if value == 42 {
				checkTernwickCrossing(t, p)
				checkHighfoldKerbs(t, p)
			}
			if stats.Attempts > 64 || stats.Expansions > 8_000_000 || len(p.Buildings()) != 3 || len(p.Roads()) > 96 {
				t.Fatal("invalid plan bounds")
			}
			for _, r := range p.Roads() {
				var grade float64
				for i := 1; i < len(r.Pts); i++ {
					grade = max(grade, math.Abs(r.H[i]-r.H[i-1])/(r.S[i]-r.S[i-1]))
				}
				if grade > r.MaxGrade()+1e-9 {
					t.Fatalf("road %d grade %f", r.Index, grade)
				}
				t.Logf("road %d %v to %v length %.1f grade %.4f", r.Index, r.Pts[0], r.Pts[len(r.Pts)-1], r.Length(), grade)
			}
			t.Logf("sites %+v summary %+v", p.Region(), p.Summary())
		})
	}
}

func TestRegionUnsupportedAndCancellation(t *testing.T) {
	if p, err := NewRegionPlan(t.Context(), nil); p != nil || !errors.Is(err, region.ErrUnsupported) {
		t.Fatalf("unsupported: %v", err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	g := regionFixture(t, 7, terrain.Options{})
	if p, err := NewRegionPlan(ctx, g); p != nil || !errors.Is(err, context.Canceled) {
		t.Fatalf("cancelled: %v", err)
	}
	if g.RegionStats().Computed != 0 {
		t.Error("cancelled build started erosion")
	}
}

// BenchmarkRegionPlanWarm measures the full production planner, retaining
// only the generator's existing terrain cache across repeated constructions.
func BenchmarkRegionPlanWarm(b *testing.B) {
	g := regionFixture(b, 7, terrain.Options{})
	if _, err := NewRegionPlan(b.Context(), g); err != nil {
		b.Fatal(err)
	}
	before := g.RegionStats()
	b.ReportAllocs()
	for b.Loop() {
		if _, err := NewRegionPlan(b.Context(), g); err != nil {
			b.Fatal(err)
		}
	}
	after := g.RegionStats()
	b.ReportMetric(float64(after.Computed-before.Computed)/float64(b.N), "regions/op")
	b.ReportMetric(float64(after.Evicted-before.Evicted)/float64(b.N), "evictions/op")
}

func TestRegionClearance(t *testing.T) {
	pl := &planner{Plan: &Plan{}, segs: newSegGrid(256, 32)}
	main := &Road{Pts: resample([]Vec2{{-64, 0}, {64, 0}}, 3), Parent: -1, spec: specOf(Collector)}
	pl.addRoad(main)
	for _, tc := range []struct {
		name   string
		a, b   Vec2
		parent int
		ok     bool
	}{
		{"cross", Vec2{0, -64}, Vec2{0, 64}, -1, false},
		{"parallel", Vec2{-64, 10}, Vec2{64, 10}, -1, false},
		{"clear", Vec2{-64, 15}, Vec2{64, 15}, -1, true},
		{"mouth", Vec2{64, 0}, Vec2{64, 64}, 0, true},
	} {
		pts := resample([]Vec2{tc.a, tc.b}, 3)
		r := &Road{Pts: pts, S: cumulative(pts), Index: 1, Parent: tc.parent, spec: specOf(Collector)}
		if err := pl.clearRoad(r); (err == nil) != tc.ok {
			t.Errorf("%s, expected clear=%v: %v", tc.name, tc.ok, err)
		}
	}
}

// A compact synthetic tree joins the test-only reduced erosion grid. The
// two links overlap for 32 m, so there must be only one shared trunk.
func TestRegionSplitAndIdentity(t *testing.T) {
	g := regionFixture(t, 7, terrain.Options{RegionCellM: 64, ErosionIterations: 1})
	line := func(x0, x1 int) []region.Point {
		var pts []region.Point
		for x := x0; x <= x1; x += 8 {
			pts = append(pts, region.Point{X: x})
		}
		return pts
	}
	net := region.Network{Entry: line(-2048, -1984)}
	net.Links[0], net.Links[1] = line(-1984, -1920), line(-1984, -1952)
	for z := 8; z <= 32; z += 8 {
		net.Links[1] = append(net.Links[1], region.Point{X: -1952, Z: z})
	}
	gates := [3]region.Point{{X: -1984}, {X: -1920}, {X: -1952, Z: 32}}
	makePlanner := func() *planner {
		return &planner{Plan: &Plan{p: deriveParams(g.Config()), region: &RegionInfo{ID: 45}}, seed: 7, segs: newSegGrid(2048, 32)}
	}
	pl, again := makePlanner(), makePlanner()
	for _, builder := range []*planner{pl, again} {
		if err := builder.collectors(t.Context(), g, gates, net); err != nil {
			t.Fatal(err)
		}
		if len(builder.roads) != 4 || builder.roads[2].Parent != 1 || builder.roads[3].Parent != 1 {
			t.Fatal("expected a split trunk")
		}
		for i, r := range builder.roads {
			if r.ID == 0 || r.ID&world.RuntimeIDBit != 0 {
				t.Fatal("invalid road identity")
			}
			if i > 0 {
				p, _, h := builder.roads[r.Start.Road].At(r.Start.S)
				if p != r.Pts[0] || h != r.H[0] {
					t.Fatalf("unmatched road %d", i)
				}
			}
		}
	}
	if !reflect.DeepEqual(pl.roads, again.roads) {
		t.Error("rebuilding changed the road geometry or identity")
	}
	info := pl.Region()
	info.ID = 0
	if pl.Region().ID != 45 || (&Plan{}).Region() != nil {
		t.Error("metadata ownership or legacy isolation failed")
	}
	net.Entry[1].X++
	if err := makePlanner().collectors(t.Context(), g, gates, net); err == nil {
		t.Fatal("accepted an off-grid corridor")
	}
}
