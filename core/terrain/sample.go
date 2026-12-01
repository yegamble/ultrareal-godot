package terrain

import (
	"context"
	"fmt"
	"math"
)

// Batched sampling of the generated (unmodified) terrain.
//
// Generator.Sample looks up the erosion regions under the point on every
// call (a locked cache lookup per region). The batched samplers acquire the
// regions once per block of samples and then evaluate the same per-point
// function, so every Sample is bit-identical to Generator.Sample at the same
// position (TestSampleRectMatchesSample, TestSamplePointsMatchesSample);
// they never allocate (the caller supplies dst) and are safe for concurrent
// use. They return generated content only: no settlement grading, no
// terrain edits (those live in the engine / TERRAIN tiles).

// Rect is a regular sample grid with independent extents: sample (i, j)
// lies at world (X0 + i*Step, Z0 + j*Step), 0 <= i < NX, 0 <= j < NZ,
// row-major with j outer (dst[j*NX+i]). Any step works, from sub-meter
// lattices to coarse overview grids (32-128 m) spanning a whole world.
type Rect struct {
	X0, Z0, Step float64
	NX, NZ       int
}

// Len is the number of samples (NX*NZ).
func (r Rect) Len() int { return r.NX * r.NZ }

// blockM bounds the extent of one acquired block: an interval of at most
// RegionSize spans at most 3 region nodes (regionSpan), so any block fits a
// regionSet.
const blockM = RegionSize

// SampleRect evaluates r into dst[:r.Len()] (dst must be at least that
// long) and returns it. Samples equal Sample(ctx, x, z) bit for bit. Large
// grids are processed in blocks of at most RegionSize per side, each with
// one region acquisition; ctx is checked once per block row and bounds the
// wait for regions that still need computing.
func (g *Generator) SampleRect(ctx context.Context, r Rect, dst []Sample) ([]Sample, error) {
	if r.NX < 0 || r.NZ < 0 || (r.Len() > 0 && !(r.Step > 0)) || math.IsNaN(r.X0) || math.IsNaN(r.Z0) ||
		math.IsInf(r.X0, 0) || math.IsInf(r.Z0, 0) || math.IsInf(r.Step, 0) {
		return dst, fmt.Errorf("terrain: invalid sample rect %+v", r)
	}
	if len(dst) < r.Len() {
		return dst, fmt.Errorf("terrain: sample buffer %d < %d", len(dst), r.Len())
	}
	dst = dst[:r.Len()]
	// Samples per block side: the span (per-1)*Step stays <= blockM.
	per := max(r.NX, r.NZ, 1)
	if f := blockM / r.Step; f < float64(per) {
		per = max(1, int(f))
	}
	var rs regionSet
	for bj := 0; bj < r.NZ; bj += per {
		if err := ctx.Err(); err != nil {
			return dst, err
		}
		nj := min(per, r.NZ-bj)
		for bi := 0; bi < r.NX; bi += per {
			ni := min(per, r.NX-bi)
			x0 := r.X0 + float64(bi)*r.Step
			z0 := r.Z0 + float64(bj)*r.Step
			x1 := r.X0 + float64(bi+ni-1)*r.Step
			z1 := r.Z0 + float64(bj+nj-1)*r.Step
			if err := g.acquire(ctx, x0, z0, x1, z1, &rs); err != nil {
				return dst, err
			}
			for j := bj; j < bj+nj; j++ {
				z := r.Z0 + float64(j)*r.Step
				row := dst[j*r.NX : (j+1)*r.NX]
				for i := bi; i < bi+ni; i++ {
					row[i] = g.sampleWith(&rs, r.X0+float64(i)*r.Step, z)
				}
			}
		}
	}
	return dst, nil
}

// SamplePoints evaluates the points (xs[k], zs[k]) into dst[:len(xs)]
// (dst must be at least that long; len(zs) must equal len(xs)). Samples
// equal Sample at the same positions bit for bit. Consecutive points that
// fit one region set (an extent of at most RegionSize) share one region
// acquisition, so pass spatially coherent lists (e.g. one chunk's points).
func (g *Generator) SamplePoints(ctx context.Context, xs, zs []float64, dst []Sample) ([]Sample, error) {
	if len(xs) != len(zs) {
		return dst, fmt.Errorf("terrain: %d x but %d z coordinates", len(xs), len(zs))
	}
	if len(dst) < len(xs) {
		return dst, fmt.Errorf("terrain: sample buffer %d < %d", len(dst), len(xs))
	}
	dst = dst[:len(xs)]
	var rs regionSet
	for k := 0; k < len(xs); {
		if err := ctx.Err(); err != nil {
			return dst, err
		}
		// Grow the block while its bounding box stays within blockM.
		minX, maxX, minZ, maxZ := xs[k], xs[k], zs[k], zs[k]
		e := k + 1
		for ; e < len(xs); e++ {
			ax, bx := math.Min(minX, xs[e]), math.Max(maxX, xs[e])
			az, bz := math.Min(minZ, zs[e]), math.Max(maxZ, zs[e])
			if bx-ax > blockM || bz-az > blockM {
				break
			}
			minX, maxX, minZ, maxZ = ax, bx, az, bz
		}
		if math.IsNaN(minX+maxX+minZ+maxZ) || math.IsInf(minX+maxX+minZ+maxZ, 0) {
			return dst, fmt.Errorf("terrain: non-finite sample position")
		}
		if err := g.acquire(ctx, minX, minZ, maxX, maxZ, &rs); err != nil {
			return dst, err
		}
		for ; k < e; k++ {
			dst[k] = g.sampleWith(&rs, xs[k], zs[k])
		}
	}
	return dst, nil
}

// Wet reports whether a generated sample is wet ground: the same test as
// IsWater and the TERRAIN wet bit (stream bed, sea shore below 0.15 m,
// within 0.15 m of a lake surface).
func (g *Generator) Wet(s Sample) bool {
	return s.Channel > 0.5 || (g.p.hasSea && s.Height < 0.15) || (!math.IsNaN(s.Lake) && s.Height < s.Lake+0.15)
}

// WaterLevel returns the standing water surface over a generated sample:
// the sea (0) where the ground is below sea level, else the lake surface
// where the ground is below it, else NaN. Rivers have no standing surface
// here (they are carved channels; see Sample.Channel).
func (g *Generator) WaterLevel(s Sample) float64 {
	if g.p.hasSea && s.Height < 0 {
		return 0
	}
	if !math.IsNaN(s.Lake) && s.Height < s.Lake {
		return s.Lake
	}
	return math.NaN()
}
