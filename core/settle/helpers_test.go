package settle

import (
	"math"
	"sync"
	"testing"

	"ultrareal/core/world"
)

// hills is a synthetic rolling-hills terrain: two long swells and a ripple,
// about ±14 m with slopes up to ~15 %.
func hills(seed uint64) HeightFunc {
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
	planCache   = map[uint64]*Plan{}
	planCacheMu sync.Mutex
)

// testPlan returns a (shared, read-only) plan for the seed.
func testPlan(t testing.TB, seed uint64) *Plan {
	t.Helper()
	planCacheMu.Lock()
	defer planCacheMu.Unlock()
	if p, ok := planCache[seed]; ok {
		return p
	}
	p := NewPlan(testConfig(seed), hills(seed))
	planCache[seed] = p
	return p
}

var testSeeds = []uint64{1, 7, 42, 1234}
