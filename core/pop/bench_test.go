package pop

import (
	"fmt"
	"sync"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/sim"
)

// townModel is a dense 2 km town (~480 houses, ~1500 residents) for
// benchmarks that need many people near the viewer.
var (
	townOnce sync.Once
	townPlan *settle.Plan
)

func townModel(sky Sky) *Model {
	cfg := testConfig(5)
	cfg.SizeM, cfg.Preset = 2000, "town"
	cfg.UrbanDensity, cfg.BuildingDensity, cfg.PopulationDensity = 1, 1, 1
	base := hills(5)
	townOnce.Do(func() { townPlan = settle.NewPlan(cfg, base) })
	plan := townPlan
	return NewModel(cfg, plan, func(x, z float64) float64 { return plan.Height(x, z, base(x, z)) }, sky)
}

// BenchmarkTick measures one engine tick (60 Hz, time scale 1) with N
// people in the near tier during the weekday morning rush: plan lookup,
// avoidance, positions, amortised 2 Hz selection over every resident and
// 5 Hz pushes (messages built, not encoded).
func BenchmarkTick(b *testing.B) {
	for _, n := range []int{50, 200, 1000} {
		b.Run(fmt.Sprintf("active=%d", n), func(b *testing.B) {
			m := townModel(testSky)
			p := New(m, nil, n)
			v := busyViewer(m, 2000)
			simT := simAt(m, 1, 7.75)
			emit := func(proto.Message) {}
			for range 120 { // warm: plans cached, interiors built
				simT += 1.0 / 60
				p.Advance(simT, 1.0/60, 1.0/60, v, emit)
			}
			if got := p.Stats().Active; got != n {
				b.Fatalf("%d active, want %d", got, n)
			}
			b.ReportAllocs()
			b.ResetTimer()
			cpu0 := processCPU()
			for range b.N {
				simT += 1.0 / 60
				p.Advance(simT, 1.0/60, 1.0/60, v, emit)
			}
			b.ReportMetric(float64(processCPU()-cpu0)/float64(b.N), "cpu-ns/op")
			b.ReportMetric(float64(p.Stats().Active), "active")
		})
	}
}

// BenchmarkFarStateQuery measures closed-form state queries for the far
// tier (no stepping, no cache): build the person's day plan and evaluate
// it. One op = one query; 10^5 queries take 10^5 x ns/op.
func BenchmarkFarStateQuery(b *testing.B) {
	m := townModel(testSky)
	n := m.census.Residents()
	// Warm the shared caches (walkway paths, interiors) once.
	for i := range n {
		m.StateAt(i, simAt(m, 1, 12))
	}
	b.ReportAllocs()
	b.ResetTimer()
	for k := range b.N {
		i := k % n
		t := simAt(m, 1+k%7, 4+float64(k%2400)/100)
		if _, err := m.StateAt(i, t); err != nil {
			b.Fatal(err)
		}
	}
	b.ReportMetric(float64(b.N)/b.Elapsed().Seconds(), "queries/s")
}

// BenchmarkFarStateQueryCachedPlan evaluates states from a cached day plan
// (what selection does for every resident at 2 Hz).
func BenchmarkFarStateQueryCachedPlan(b *testing.B) {
	m := townModel(testSky)
	p := New(m, nil, 1)
	n := m.census.Residents()
	t0 := simAt(m, 1, 8)
	for i := range n {
		p.stateCached(i, t0)
	}
	b.ReportAllocs()
	b.ResetTimer()
	for k := range b.N {
		if _, err := p.stateCached(k%n, t0+float64(k%3600)); err != nil {
			b.Fatal(err)
		}
	}
	b.ReportMetric(float64(b.N)/b.Elapsed().Seconds(), "queries/s")
}

// BenchmarkGraphBuild measures the walkway graph of the 1 km suburb (seed
// 1234, 81 houses) and the dense 2 km town (481 houses).
func BenchmarkGraphBuild(b *testing.B) {
	suburb := testModel(b, 1234)
	cases := []struct {
		name string
		plan *settle.Plan
		base settle.HeightFunc
	}{{"suburb", suburb.plan, hills(1234)}}
	townModel(testSky)
	cases = append(cases, struct {
		name string
		plan *settle.Plan
		base settle.HeightFunc
	}{"town", townPlan, hills(5)})
	for _, c := range cases {
		b.Run(c.name, func(b *testing.B) {
			ground := func(x, z float64) float64 { return c.plan.Height(x, z, c.base(x, z)) }
			bix := newBuildingIndex(c.plan.Buildings())
			b.ReportAllocs()
			var g *Graph
			for range b.N {
				g = buildGraph(c.plan, ground, bix)
			}
			b.ReportMetric(float64(g.NodeCount()), "nodes")
		})
	}
}

// BenchmarkModelBuild measures the whole population model (graph, census,
// building index) of the suburb.
func BenchmarkModelBuild(b *testing.B) {
	testModel(b, 1234)
	b.ReportAllocs()
	for range b.N {
		newTestModel(1234, testSky)
	}
}

var _ = sim.ViewerState{}
