package pop

import (
	"testing"
	"time"

	"ultrareal/core/settle"
)

func TestExploreBig(t *testing.T) {
	cfg := testConfig(5)
	cfg.SizeM, cfg.Preset = 2000, "town"
	cfg.UrbanDensity, cfg.BuildingDensity, cfg.PopulationDensity = 1, 1, 1
	base := hills(5)
	t0 := time.Now()
	plan := settle.NewPlan(cfg, base)
	t1 := time.Now()
	m := NewModel(cfg, plan, func(x, z float64) float64 { return plan.Height(x, z, base(x, z)) }, testSky)
	t.Logf("plan %v model %v buildings %d residents %d nodes %d unreached %d", t1.Sub(t0), time.Since(t1), len(plan.Buildings()), m.census.Residents(), m.graph.NodeCount(), m.census.unreached)
}
