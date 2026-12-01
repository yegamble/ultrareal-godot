package sim

import (
	"context"
	"fmt"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// BenchmarkEngineChunks measures end-to-end streaming throughput through the
// engine (SetViewer -> worker pool -> terrain tiles -> encode -> outbox ->
// consumer) with the production terrain pipeline (full erosion, 16 m grid).
// Erosion regions are warmed first, so this is the steady-state rate of
// tile generation + encoding + scheduling; the cold cost of a new region is
// BenchmarkRegionErosion in package terrain.
//
// Each iteration moves the viewer between two positions 1.5 km apart with a
// 384 m load radius, so every chunk of the new area is generated (mixed
// LOD 0-2 by distance ring).
func BenchmarkEngineChunks(b *testing.B) {
	for _, workers := range []int{1, 2, 4, 7} {
		b.Run(fmt.Sprintf("workers=%d", workers), func(b *testing.B) {
			e := New(Options{Workers: workers, OutboxChunks: 64})
			defer e.Close()
			req := uint32(0)
			send := func(m proto.Message) {
				req++
				e.Handle(proto.AppendMessage(nil, req, m))
			}
			ctx := context.Background()
			drain := func(stop func(m proto.Message) bool) (chunks int, bytes int64) {
				for {
					f, err := e.Next(ctx)
					if err != nil {
						b.Fatal(err)
					}
					bytes += int64(len(f))
					fr, _, _ := proto.ParseFrame(f)
					if fr.Type == proto.TypeChunkData {
						chunks++
					}
					var m proto.Message
					if fr.Type != proto.TypeChunkData && fr.Type != proto.TypeChunkDrop {
						m, _ = proto.Decode(fr)
					}
					e.Recycle(f)
					if stop(m) {
						return
					}
				}
			}
			send(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: `{"seed":"5","preset":"region"}`})
			drain(func(m proto.Message) bool { _, ok := m.(*proto.WorldInfo); return ok })

			const r = 384.0
			pos := [2]float64{-750, 750}
			want := func(x float64) int {
				n := 0
				c0, c1 := world.ChunkOf(x-r, -r), world.ChunkOf(x+r, r)
				for cz := c0.Z; cz <= c1.Z; cz++ {
					for cx := c0.X; cx <= c1.X; cx++ {
						if distToChunk(world.ChunkCoord{X: cx, Z: cz}, x, 0) <= r {
							n++
						}
					}
				}
				return n
			}
			load := func(i int) (int, int64) {
				x := pos[i%2]
				send(&proto.SetViewer{Pos: [3]float64{x, 0, 0}, LoadRadiusM: r})
				target := want(x)
				got, total := 0, int64(0)
				// Drops of the previous area and data of the new one arrive
				// interleaved; count data frames until the area is complete.
				for got < target {
					c, n := drain(func(proto.Message) bool { return true })
					got += c
					total += n
				}
				return got, total
			}
			load(0) // warm regions at both positions
			load(1)
			warm := e.Stats().Regions.Computed
			b.ReportAllocs()
			b.ResetTimer()
			start, c0 := time.Now(), processCPU()
			chunks, bytes := 0, int64(0)
			for i := 0; i < b.N; i++ {
				c, n := load(i)
				chunks += c
				bytes += n
			}
			el := time.Since(start).Seconds()
			cpu := (processCPU() - c0).Seconds()
			b.ReportMetric(float64(chunks)/el, "chunks/s")
			if cpu > 0 {
				// Contention-independent: CPU cost per chunk over all threads.
				b.ReportMetric(cpu/float64(chunks)*1e6, "cpu-us/chunk")
			}
			b.ReportMetric(float64(bytes)/el/1e6, "MB/s")
			b.ReportMetric(0, "ns/op")
			b.ReportMetric(float64(e.Stats().Regions.Computed-warm), "regions_in_loop")
		})
	}
}
