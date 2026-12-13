package region

import (
	"testing"

	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

func fixture(tb testing.TB, seedValue uint64, opts terrain.Options) *terrain.Generator {
	tb.Helper()
	cfg := world.DefaultConfig("region", seedValue)
	cfg.SizeM, cfg.TerrainElevation, cfg.WaterCoverage = 4096, 0.25, 0.12
	g, err := terrain.New(cfg, opts)
	if err != nil {
		tb.Fatal(err)
	}
	return g
}

func BenchmarkSelectCold(b *testing.B) {
	b.ReportAllocs()
	ctx := b.Context()
	var computed, evicted int64
	for b.Loop() {
		g := fixture(b, 7, terrain.Options{})
		if _, err := Select(ctx, g); err != nil {
			b.Fatal(err)
		}
		stats := g.RegionStats()
		computed += stats.Computed
		evicted += stats.Evicted
	}
	b.ReportMetric(float64(computed)/float64(b.N), "regions/op")
	b.ReportMetric(float64(evicted)/float64(b.N), "evictions/op")
}

func BenchmarkSelectWarm(b *testing.B) {
	b.ReportAllocs()
	ctx := b.Context()
	g := fixture(b, 7, terrain.Options{})
	if _, err := Select(ctx, g); err != nil {
		b.Fatal(err)
	}
	before := g.RegionStats()
	for b.Loop() {
		if _, err := Select(ctx, g); err != nil {
			b.Fatal(err)
		}
	}
	stats := g.RegionStats()
	b.ReportMetric(float64(stats.Computed-before.Computed)/float64(b.N), "regions/op")
	b.ReportMetric(float64(stats.Evicted-before.Evicted)/float64(b.N), "evictions/op")
}
