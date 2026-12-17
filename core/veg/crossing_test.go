package veg

import (
	"context"
	"slices"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

func crossingGen(t testing.TB, seed uint64) *Generator {
	t.Helper()
	cfg := world.DefaultConfig("highland_crossing", seed)
	opt := terrain.Options{}
	if raceEnabled {
		opt = fastTerrain
	}
	tg, err := terrain.New(cfg, opt)
	if err != nil {
		t.Fatal(err)
	}
	g, err := NewGenerator(cfg, tg, tg.HasSea(), Options{PlacementCache: -1})
	if err != nil {
		t.Fatal(err)
	}
	return g
}

func TestCrossingHabitats(t *testing.T) {
	for _, seed := range []uint64{7, 42} {
		g := crossingGen(t, seed)
		// Sample parallel strips on natural ground, without settlement
		// clearing. The town itself should not account for the difference.
		var alpineShrubs int
		strip := func(x int32) [numLayers]int {
			var count [numLayers]int
			for z := int32(-10); z < 10; z++ {
				for _, p := range chunkPlants(t, g, world.ChunkCoord{X: x, Z: z}, 0) {
					layer := g.species[p.Species].Layer
					count[layer]++
					if p.Pos[1] > 350 && layer == LayerShrub {
						alpineShrubs++
					}
					limit := [numLayers]float32{350, 415, 475}
					if p.Pos[1] > limit[layer] {
						t.Fatalf("seed %d: %s at %.1f m above %s limit", seed, g.species[p.Species].Name, p.Pos[1], layer)
					}
				}
			}
			return count
		}
		forest, valley, hills, ridge, desert := strip(-48), strip(-10), strip(21), strip(29), strip(55)
		t.Logf("seed %d, 20 chunks per strip [trees shrubs ground]: forest %v, valley %v, hills %v, ridge %v, desert %v", seed, forest, valley, hills, ridge, desert)
		if alpineShrubs == 0 || hills[LayerGround] >= valley[LayerGround] {
			t.Errorf("seed %d: expected alpine shrubs above the tree line and thinner cover on exposed slopes", seed)
		}
		if forest[LayerTree] < 20*40 || forest[LayerTree] < 2*valley[LayerTree] || forest[LayerTree] < 3*hills[LayerTree] {
			t.Error("insufficient contrast between western forest, valley and hills")
		}
		if valley[LayerTree] == 0 || valley[LayerGround] == 0 || hills[LayerShrub] == 0 {
			t.Error("missing scattered trees, valley grasses or hillside scrub")
		}
		if desert[LayerTree] > 0 || desert[LayerShrub]+desert[LayerGround] > 20 {
			t.Error("dense vegetation on the dunes")
		}
	}
}

func TestCrossingPlacementOrderAndLOD(t *testing.T) {
	cfg := world.DefaultConfig("highland_crossing", 7)
	g, _ := newGen(t, cfg, Options{})
	other, _ := newGen(t, cfg, Options{PlacementCache: -1})
	for _, x := range []int32{-48, -39, -10, 21, 29, 35, 55} {
		c := world.ChunkCoord{X: x, Z: 3}
		all := chunkPlants(t, g, c, 0)
		for _, lod := range []uint8{3, 1, 2, 0} {
			got := chunkPlants(t, other, c, lod)
			if len(got) > len(all) || !slices.Equal(all[:len(got)], got) || !slices.Equal(chunkPlants(t, g, c, lod), got) {
				t.Fatalf("%v lod %d differs with cache, regeneration or detail level", c, lod)
			}
		}
	}
}

func BenchmarkCrossingPlacement(b *testing.B) {
	g := crossingGen(b, 7)
	for _, tc := range []struct {
		name string
		x    int32
	}{{"forest", -48}, {"valley", -10}, {"hills", 21}, {"desert", 55}} {
		b.Run(tc.name, func(b *testing.B) {
			var dst []proto.Plant
			var n, i int
			appendAt := func(z int) {
				c := world.ChunkCoord{X: tc.x, Z: int32(z%20 - 10)}
				var err error
				dst, err = g.AppendChunk(context.Background(), c, 0, nil, nil, dst[:0])
				if err != nil {
					b.Fatal(err)
				}
			}
			for z := range 20 {
				appendAt(z)
			}
			b.ReportAllocs()
			for b.Loop() {
				appendAt(i)
				n += len(dst)
				i++
			}
			b.ReportMetric(float64(n)/float64(i), "plants/chunk")
		})
	}
}
