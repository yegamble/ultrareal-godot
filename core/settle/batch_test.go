package settle

import (
	"fmt"
	"math"
	"math/rand/v2"
	"testing"

	"ultrareal/core/world"
)

// padded returns the padded tile grid terrain.GenerateTile uses for chunk c
// at lod (one extra ring of samples).
func padded(c world.ChunkCoord, lod int) (x0, z0, step float64, n int) {
	step = float64(int(1) << lod)
	ox, oz := c.Origin()
	return ox - step, oz - step, step, int(world.ChunkSizeM/step) + 3
}

func pointGrid(p *Plan, base HeightFunc, x0, z0, step float64, n int) ([]float64, []uint8) {
	h, s := make([]float64, n*n), make([]uint8, n*n)
	for j := range n {
		for i := range n {
			x, z := x0+float64(i)*step, z0+float64(j)*step
			h[j*n+i] = p.Height(x, z, base(x, z))
			s[j*n+i] = uint8(p.Surface(x, z))
		}
	}
	return h, s
}

func batchGrid(p *Plan, base HeightFunc, x0, z0, step float64, n int) ([]float64, []uint8) {
	h, s := make([]float64, n*n), make([]uint8, n*n)
	for j := range n {
		for i := range n {
			h[j*n+i] = base(x0+float64(i)*step, z0+float64(j)*step)
		}
	}
	p.ModifyGrid(x0, z0, step, n, h, s)
	return h, s
}

// TestModifyGridMatchesPointQueries: the batched path must be bit-identical
// to Height/Surface per point (shared tile edges depend on it), at every
// LOD, on built-up and natural chunks and on arbitrary, unaligned grids.
func TestModifyGridMatchesPointQueries(t *testing.T) {
	for _, seed := range []uint64{7, 1234} {
		p := testPlan(t, seed)
		base := hills(seed)
		cc := world.ChunkOf(p.Center().X, p.Center().Z)
		type grid struct {
			x0, z0, step float64
			n            int
		}
		var grids []grid
		for dz := int32(-3); dz <= 3; dz++ {
			for dx := int32(-3); dx <= 3; dx++ {
				for lod := 0; lod <= 3; lod++ {
					x0, z0, step, n := padded(world.ChunkCoord{X: cc.X + dx, Z: cc.Z + dz}, lod)
					grids = append(grids, grid{x0, z0, step, n})
				}
			}
		}
		rng := rand.New(rand.NewPCG(seed, 3))
		for range 20 {
			step := []float64{0.37, 1, 1.5, 3}[rng.IntN(4)]
			grids = append(grids, grid{p.Center().X + rng.Float64()*200 - 100, p.Center().Z + rng.Float64()*200 - 100, step, 5 + rng.IntN(40)})
		}
		mism := 0
		for _, g := range grids {
			hp, sp := pointGrid(p, base, g.x0, g.z0, g.step, g.n)
			hb, sb := batchGrid(p, base, g.x0, g.z0, g.step, g.n)
			for k := range hp {
				if math.Float64bits(hp[k]) != math.Float64bits(hb[k]) || sp[k] != sb[k] {
					if mism < 5 {
						t.Errorf("seed %d grid %+v sample %d: point (%v, %d) batch (%v, %d)", seed, g, k, hp[k], sp[k], hb[k], sb[k])
					}
					mism++
				}
			}
		}
		if mism > 0 {
			t.Errorf("seed %d: %d mismatching samples", seed, mism)
		}
	}
}

// BenchmarkGradeChunk compares grading one padded LOD-0 tile (67x67) of a
// built-up chunk per point (Height + Surface, the pre-integration path)
// with ModifyGrid.
func BenchmarkGradeChunk(b *testing.B) {
	p := testPlan(b, 7)
	base := hills(7)
	cc := world.ChunkOf(p.Center().X, p.Center().Z)
	for _, lod := range []int{0, 1} {
		x0, z0, step, n := padded(cc, lod)
		nat := make([]float64, n*n)
		for j := range n {
			for i := range n {
				nat[j*n+i] = base(x0+float64(i)*step, z0+float64(j)*step)
			}
		}
		h, s := make([]float64, n*n), make([]uint8, n*n)
		b.Run(fmt.Sprintf("lod%d/point", lod), func(b *testing.B) {
			b.ReportAllocs()
			for b.Loop() {
				for j := range n {
					for i := range n {
						x, z := x0+float64(i)*step, z0+float64(j)*step
						k := j*n + i
						h[k] = p.Height(x, z, nat[k])
						s[k] = uint8(p.Surface(x, z))
					}
				}
			}
		})
		b.Run(fmt.Sprintf("lod%d/batch", lod), func(b *testing.B) {
			b.ReportAllocs()
			for b.Loop() {
				copy(h, nat)
				p.ModifyGrid(x0, z0, step, n, h, s)
			}
		})
	}
}
