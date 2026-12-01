package wiring

import (
	"context"
	"fmt"
	"math"
	"sync"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/settlement"
	"ultrareal/core/sim"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/veg"
	"ultrareal/core/world"
)

// flightKeys returns the generation jobs (in order) the streamer issues for
// one lap of the suburb_flythrough path (700 m square around the centre,
// 40 m/s, 60 Hz SetViewer, Low preset: 384 m load radius, 64 m detail),
// with the client consuming every frame. Every key is one chunk generation.
func flightKeys(tb testing.TB) []stream.Key {
	tb.Helper()
	var mu sync.Mutex
	var keys []stream.Key
	gen := func(_ context.Context, k stream.Key, _ stream.Sections, buf []byte) ([]byte, error) {
		mu.Lock()
		keys = append(keys, k)
		mu.Unlock()
		return proto.AppendMessage(buf, 0, &proto.ChunkData{CX: k.Coord.X, CZ: k.Coord.Z, LOD: k.LOD}), nil
	}
	out := stream.NewOutbox(1 << 16)
	s := stream.New(stream.Config{Workers: 1, WorldSize: 1000}, gen, func(c world.ChunkCoord, buf []byte) []byte {
		return proto.AppendMessage(buf, 0, &proto.ChunkDrop{CX: c.X, CZ: c.Z})
	}, out)
	defer s.Close()
	const side, speed, hz = 700.0, 40.0, 60.0
	frames := int(4 * side / speed * hz)
	for i := 0; i <= frames; i++ {
		d := float64(i) * speed / hz
		h := side / 2
		var x, z float64
		switch {
		case d < side:
			x, z = -h+d, -h
		case d < 2*side:
			x, z = h, -h+d-side
		case d < 3*side:
			x, z = h-(d-2*side), h
		default:
			x, z = -h, h-math.Min(d-3*side, side)
		}
		s.SetViewer(x, z, 384, 64)
		for !s.Idle() {
			time.Sleep(20 * time.Microsecond)
		}
		for {
			f, ok := out.TryNext()
			if !ok {
				break
			}
			out.Recycle(f)
		}
	}
	return keys
}

// streamHeights returns a TERRAIN section per LOD (n = 65, 33, 17, 9): the
// vegetation layer interpolates plant heights from the frame's TERRAIN,
// which the engine always generates with VEGETATION.
func streamHeights() [4]*proto.Terrain {
	var hs [4]*proto.Terrain
	for lod, n := range [4]int{65, 33, 17, 9} {
		t := &proto.Terrain{N: uint16(n), Heights: make([]float32, n*n)}
		for i := range t.Heights {
			t.Heights[i] = 20 + float32(i%n)*0.01
		}
		hs[lod] = t
	}
	return hs
}

// BenchmarkVegetationStreaming replays the chunk generations of one lap of
// the suburb fly-through through the vegetation layer of the real suburb
// (settlement factor, erosion as in the other wiring tests) with and
// without the placement cache. cpu-us/chunk is the vegetation CPU per
// generated chunk, the quantity the bench profile attributed 42 % of chunk
// generation to.
func BenchmarkVegetationStreaming(b *testing.B) {
	keys := flightKeys(b)
	cfg := world.DefaultConfig("suburb", 7)
	tg, err := terrain.New(cfg, testTerrain)
	if err != nil {
		b.Fatal(err)
	}
	st, err := settlement.New(context.Background(), sim.WorldContext{Config: cfg, Terrain: tg})
	if err != nil {
		b.Fatal(err)
	}
	factor := st.(*settlement.Layer).VegetationFactor
	heights := streamHeights() // a TERRAIN section per LOD, as the engine passes one
	for _, cache := range []int{-1, 0} {
		b.Run(fmt.Sprintf("cache=%d", cache), func(b *testing.B) {
			var hits, misses int64
			var cpu time.Duration
			var dst []proto.Plant
			for b.Loop() {
				g, err := veg.NewGenerator(cfg, tg, tg.HasSea(), veg.Options{Factor: factor, PlacementCache: cache})
				if err != nil {
					b.Fatal(err)
				}
				c0 := processCPU()
				for _, k := range keys {
					if dst, err = g.AppendChunk(context.Background(), k.Coord, k.LOD, heights[k.LOD], nil, dst[:0]); err != nil {
						b.Fatal(err)
					}
				}
				cpu += processCPU() - c0
				h, m := g.CacheStats()
				hits, misses = hits+h, misses+m
			}
			n := float64(b.N * len(keys))
			b.ReportMetric(float64(cpu.Microseconds())/n, "cpu-us/chunk")
			b.ReportMetric(float64(len(keys)), "chunks/lap")
			b.ReportMetric(float64(hits)/n, "hit-ratio")
		})
	}
}
