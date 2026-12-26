package settle

import (
	"math"
	"slices"
)

// HeightFunc is the natural (ungraded) terrain height in metres at world (x, z).
// It must be a pure function.
type HeightFunc func(x, z float64) float64

// terrainGrid caches the base terrain on a regular grid for the planner's
// many slope / grade queries.
type terrainGrid struct {
	x0, z0, cell float64
	n, nz        int
	h            []float64
}

func newTerrainGrid(base HeightFunc, halfX, halfZ, cell float64) *terrainGrid {
	n := int(math.Ceil(2*halfX/cell)) + 1
	nz := int(math.Ceil(2*halfZ/cell)) + 1
	g := &terrainGrid{x0: -halfX, z0: -halfZ, cell: cell, n: n, nz: nz, h: make([]float64, n*nz)}
	for j := range nz {
		for i := range n {
			g.h[j*n+i] = base(g.x0+float64(i)*cell, g.z0+float64(j)*cell)
		}
	}
	return g
}

// at returns the bilinearly interpolated height.
func (g *terrainGrid) at(p Vec2) float64 {
	fx := clamp((p.X-g.x0)/g.cell, 0, float64(g.n-1)-1e-9)
	fz := clamp((p.Z-g.z0)/g.cell, 0, float64(g.nz-1)-1e-9)
	i, j := int(fx), int(fz)
	tx, tz := fx-float64(i), fz-float64(j)
	h00, h10 := g.h[j*g.n+i], g.h[j*g.n+i+1]
	h01, h11 := g.h[(j+1)*g.n+i], g.h[(j+1)*g.n+i+1]
	return lerp(lerp(h00, h10, tx), lerp(h01, h11, tx), tz)
}

// grad returns the terrain gradient (dh/dx, dh/dz) by central differences.
func (g *terrainGrid) grad(p Vec2) Vec2 {
	d := g.cell
	return Vec2{
		(g.at(Vec2{p.X + d, p.Z}) - g.at(Vec2{p.X - d, p.Z})) / (2 * d),
		(g.at(Vec2{p.X, p.Z + d}) - g.at(Vec2{p.X, p.Z - d})) / (2 * d),
	}
}

// quantile returns the q-quantile of the grid heights.
func (g *terrainGrid) quantile(q float64) float64 {
	s := slices.Clone(g.h)
	slices.Sort(s)
	return s[int(clamp(q, 0, 1)*float64(len(s)-1))]
}

// valueNoise is smooth 2D value noise in [0, 1) with unit lattice spacing.
func valueNoise(seed uint64, x, z float64) float64 {
	ix, iz := math.Floor(x), math.Floor(z)
	tx, tz := x-ix, z-iz
	tx, tz = tx*tx*(3-2*tx), tz*tz*(3-2*tz)
	at := func(dx, dz float64) float64 {
		return hash01(derive(seed, domNoise, int64(ix+dx), int64(iz+dz)))
	}
	return lerp(lerp(at(0, 0), at(1, 0), tx), lerp(at(0, 1), at(1, 1), tx), tz)
}
