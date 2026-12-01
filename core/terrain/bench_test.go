package terrain

import (
	"context"
	"testing"

	"ultrareal/core/world"
)

func benchGen(b *testing.B) *Generator {
	g, err := New(world.DefaultConfig("region", 7), Options{})
	if err != nil {
		b.Fatal(err)
	}
	return g
}

// BenchmarkRegionErosion measures one full erosion region (2048 m node,
// 4096 m + padding window at 16 m, full iteration count).
func BenchmarkRegionErosion(b *testing.B) {
	g := benchGen(b)
	b.ReportAllocs()
	c0 := processCPU()
	for i := 0; i < b.N; i++ {
		g.computeRegion(int64(i), 3)
	}
	b.ReportMetric(float64(processCPU()-c0)/float64(b.N), "cpu-ns/op")
}

// BenchmarkRegionBaseSampling isolates the analytic base sampling part.
func BenchmarkRegionBaseSampling(b *testing.B) {
	g := benchGen(b)
	b.ReportAllocs()
	gr := g.p.grid
	x0, z0 := gr.origin(0, 0)
	var acc float64
	c0 := processCPU()
	for i := 0; i < b.N; i++ {
		for j := 0; j < gr.n; j++ {
			for k := 0; k < gr.n; k++ {
				acc += g.p.base(x0+float64(k)*gr.cell, z0+float64(j)*gr.cell)
			}
		}
	}
	b.ReportMetric(float64(processCPU()-c0)/float64(b.N), "cpu-ns/op")
	_ = acc
}

// BenchmarkSampleCost compares, in one run, the per-sample cost of the
// tile path (blended region interpolation + detail) with the analytic base
// it replaced (evaluating every large-scale octave per sample).
func BenchmarkSampleCost(b *testing.B) {
	g := benchGen(b)
	var rs regionSet
	if err := g.acquire(context.Background(), 100, 100, 164, 164, &rs); err != nil {
		b.Fatal(err)
	}
	b.Run("tile-sample", func(b *testing.B) {
		var acc float64
		for i := 0; i < b.N; i++ {
			acc += g.sampleWith(&rs, 100+float64(i%64), 100+float64(i/64%64)).Height
		}
		_ = acc
	})
	b.Run("analytic-base-only", func(b *testing.B) {
		var acc float64
		for i := 0; i < b.N; i++ {
			acc += g.p.base(100+float64(i%64), 100+float64(i/64%64))
		}
		_ = acc
	})
}

// BenchmarkTile measures tile generation per LOD with a warm region cache.
func BenchmarkTile(b *testing.B) {
	g := benchGen(b)
	ctx := context.Background()
	var t Tile
	// warm the regions around the benchmark chunks
	if err := g.GenerateTile(ctx, world.ChunkCoord{X: 3, Z: 5}, 0, nil, nil, &t); err != nil {
		b.Fatal(err)
	}
	for lod := uint8(0); lod <= MaxLOD; lod++ {
		b.Run("lod"+string('0'+rune(lod)), func(b *testing.B) {
			b.ReportAllocs()
			c0 := processCPU()
			for i := 0; i < b.N; i++ {
				c := world.ChunkCoord{X: 3 + int32(i%4), Z: 5}
				if err := g.GenerateTile(ctx, c, lod, nil, nil, &t); err != nil {
					b.Fatal(err)
				}
			}
			b.ReportMetric(float64(processCPU()-c0)/float64(b.N), "cpu-ns/op")
		})
	}
}
