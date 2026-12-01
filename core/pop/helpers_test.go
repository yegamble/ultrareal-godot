package pop

import (
	"math"
	"sync"
	"testing"

	"ultrareal/core/settle"
	"ultrareal/core/world"
)

// hills is the synthetic rolling-hills terrain the settle tests use.
func hills(seed uint64) settle.HeightFunc {
	ph := float64(seed%997) * 0.37
	return func(x, z float64) float64 {
		return 9*math.Sin(x/170+ph)*math.Cos(z/190-ph) + 4*math.Sin((x+0.6*z)/95+2*ph) + 1.5*math.Sin((x-z)/41+ph)
	}
}

func testConfig(seed uint64) world.Config {
	return world.Config{Seed: seed, GenVersion: world.GenVersion, Preset: "suburb", SizeM: 1000, Gravity: 9.81,
		BuildingDensity: 0.5, UrbanDensity: 0.5, PopulationDensity: 0.5, InfrastructureDensity: 0.5, VegetationDensity: 0.6}
}

var (
	modelCache   = map[uint64]*Model{}
	modelCacheMu sync.Mutex
	planCache    = map[uint64]*settle.Plan{}
)

// testSky: calendar day 120 starts at sim time 0, no rain.
var testSky = FixedSky{Offset: 120 * daySeconds}

// testModel returns a shared model for seed (plan on synthetic hills).
// Tests that change displacements must use newTestModel.
func testModel(t testing.TB, seed uint64) *Model {
	t.Helper()
	modelCacheMu.Lock()
	defer modelCacheMu.Unlock()
	if m, ok := modelCache[seed]; ok {
		return m
	}
	m := newTestModelLocked(seed, testSky)
	modelCache[seed] = m
	return m
}

// newTestModel returns a fresh model (own caches and displacements) on the
// shared plan of seed.
func newTestModel(seed uint64, sky Sky) *Model {
	modelCacheMu.Lock()
	defer modelCacheMu.Unlock()
	return newTestModelLocked(seed, sky)
}

func newTestModelLocked(seed uint64, sky Sky) *Model {
	cfg := testConfig(seed)
	base := hills(seed)
	plan, ok := planCache[seed]
	if !ok {
		plan = settle.NewPlan(cfg, base)
		planCache[seed] = plan
	}
	return NewModel(cfg, plan, func(x, z float64) float64 { return plan.Height(x, z, base(x, z)) }, sky)
}

var testSeeds = []uint64{1, 7, 42, 1234}
