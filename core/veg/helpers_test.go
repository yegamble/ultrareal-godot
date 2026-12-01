package veg

import (
	"context"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// fastTerrain uses the reduced erosion settings of the engine tests (the
// habitat logic does not depend on erosion resolution).
var fastTerrain = terrain.Options{ErosionIterations: 1, RegionCellM: 64}

func newGen(t testing.TB, cfg world.Config, opts Options) (*Generator, *terrain.Generator) {
	t.Helper()
	tg, err := terrain.New(cfg, fastTerrain)
	if err != nil {
		t.Fatal(err)
	}
	g, err := NewGenerator(cfg, tg, tg.HasSea(), opts)
	if err != nil {
		t.Fatal(err)
	}
	return g, tg
}

func chunkPlants(t testing.TB, g *Generator, c world.ChunkCoord, lod uint8) []proto.Plant {
	t.Helper()
	ps, err := g.AppendChunk(context.Background(), c, lod, nil, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	return ps
}

// worldPos returns the world (x, z) of a plant of chunk c.
func worldPos(c world.ChunkCoord, p proto.Plant) (float64, float64) {
	x0, z0 := c.Origin()
	return x0 + float64(p.Pos[0]), z0 + float64(p.Pos[2])
}

func forestCfg(seed uint64) world.Config {
	cfg := world.DefaultConfig("forest", seed)
	return cfg
}
