package veg

import (
	"context"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

func benchChunk(b *testing.B, cfg world.Config, lod uint8) { benchChunkWith(b, cfg, lod, false, -1) }

// benchChunkWith generates the 16 chunks of area(2) in turn. cache is the
// PlacementCache option: -1 (no cache) measures placing a chunk, the cost
// of every first generation; 0 (default cache) measures a chunk served from
// the cache (LOD/detail changes, partial updates).
func benchChunkWith(b *testing.B, cfg world.Config, lod uint8, pointSampling bool, cache int) {
	g, _ := newGen(b, cfg, Options{PlacementCache: cache})
	g.pointSampling = pointSampling
	cs := area(2)
	var dst []proto.Plant
	for _, c := range cs { // warm the terrain region cache and the scratch pool
		dst, _ = g.AppendChunk(context.Background(), c, 0, nil, nil, dst[:0])
	}
	b.ReportAllocs()
	n, i := 0, 0
	c0 := processCPU()
	for b.Loop() {
		var err error
		dst, err = g.AppendChunk(context.Background(), cs[i%len(cs)], lod, nil, nil, dst[:0])
		if err != nil {
			b.Fatal(err)
		}
		n += len(dst)
		i++
	}
	b.ReportMetric(float64(processCPU()-c0)/float64(i), "cpu-ns/op")
	b.ReportMetric(float64(n)/float64(i), "plants/chunk")
}

// BenchmarkChunkForest: a dense temperate forest chunk at LOD 0 (habitat
// lattice of 529 terrain samples, ~4000 candidates over three layers).
func BenchmarkChunkForest(b *testing.B) { benchChunk(b, forestCfg(1), 0) }

// BenchmarkChunkForestLOD3 emits trees only (placement work is the same).
func BenchmarkChunkForestLOD3(b *testing.B) { benchChunk(b, forestCfg(1), 3) }

// BenchmarkChunkSuburb: default "custom" world vegetation density.
func BenchmarkChunkCustom(b *testing.B) { benchChunk(b, world.DefaultConfig("custom", 1), 0) }

// Served from the placement cache (the chunk was placed before at LOD 0).
func BenchmarkChunkForestCached(b *testing.B) { benchChunkWith(b, forestCfg(1), 0, false, 0) }
func BenchmarkChunkForestLOD1Cached(b *testing.B) {
	benchChunkWith(b, forestCfg(1), 1, false, 0)
}

// The original per-point terrain sampling of the habitat lattice, for an
// A/B comparison in the same run (the machine is shared).
func BenchmarkChunkForestPointSampling(b *testing.B) { benchChunkWith(b, forestCfg(1), 0, true, -1) }
func BenchmarkChunkForestLOD3PointSampling(b *testing.B) {
	benchChunkWith(b, forestCfg(1), 3, true, -1)
}
func BenchmarkChunkCustomPointSampling(b *testing.B) {
	benchChunkWith(b, world.DefaultConfig("custom", 1), 0, true, -1)
}
