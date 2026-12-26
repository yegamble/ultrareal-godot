package settlement

import (
	"math"
	"testing"

	"ultrareal/core/settle"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

func TestCrossingDesertVerge(t *testing.T) {
	cfg := world.DefaultConfig("highland_crossing", 7)
	gen, err := terrain.New(cfg, terrain.Options{RegionCellM: 32, ErosionIterations: 2})
	if err != nil {
		t.Fatal(err)
	}
	// A low, level carriageway isolates the surface blend from erosion.
	const level = 70.0
	p := settle.NewPlan(cfg, func(x, z float64) float64 { return level })
	layer := &Layer{cfg: cfg, plan: p}
	road := p.Roads()[0]
	for _, tc := range []struct {
		x     float64
		verge settle.SurfaceKind
	}{
		{-2600, settle.SurfaceYard},   // wet forest approach
		{2560, settle.SurfaceNatural}, // exposed sand at the desert road
	} {
		// Locate the collector at an exact integer column of the LOD0 tile.
		i := 1
		for i < len(road.Pts)-1 && road.Pts[i].X < tc.x {
			i++
		}
		a, b := road.Pts[i-1], road.Pts[i]
		z := a.Z + (tc.x-a.X)*(b.Z-a.Z)/(b.X-a.X)
		for _, side := range []float64{-1, 1} {
			for _, sample := range []struct {
				offset float64
				want   settle.SurfaceKind
			}{{2, settle.SurfaceAsphalt}, {4.25, tc.verge}, {5.9, settle.SurfaceSidewalk}} {
				v := math.Round(z + side*sample.offset)
				if got := p.Surface(tc.x, v); got != sample.want || !p.Cleared(tc.x, v) || layer.VegetationFactor(tc.x, v) != 0 {
					t.Fatalf("road reserve at (%.0f,%.0f): surface %d, want %d and cleared", tc.x, v, got, sample.want)
				}
				// Overview and fine tile grids must return the same surface
				// and height, including the raised kerb and verge.
				for _, step := range []float64{1, 8} {
					var h [9]float64
					var sf [9]uint8
					layer.ModifyTerrain(terrain.Grid{X0: tc.x - step, Z0: v - step, Step: step, N: 3}, h[:], sf[:])
					if sf[4] != uint8(sample.want) || h[4] != p.Height(tc.x, v, 0) || (sample.offset > 4 && h[4] < level+.1) {
						t.Fatalf("step %.0f at (%.0f,%.0f): surface %d, height %.3f", step, tc.x, v, sf[4], h[4])
					}
				}
			}
		}
		v := math.Round(z + 4.25)
		c := world.ChunkOf(tc.x, v)
		var tile terrain.Tile
		if err := gen.GenerateTile(t.Context(), c, 0, layer, nil, &tile); err != nil {
			t.Fatal(err)
		}
		ox, oz := c.Origin()
		k := int(v-oz)*tile.N + int(tc.x-ox)
		splat := tile.Splat[4*k : 4*k+4]
		if tile.Aux[k]&3 != uint8(tc.verge) || (tc.verge == settle.SurfaceNatural && splat[3] < 160) ||
			(tc.verge == settle.SurfaceYard && splat[0] < 220) {
			t.Fatalf("verge at %.0f: aux %d, splat %v", tc.x, tile.Aux[k], splat)
		}
	}
}
