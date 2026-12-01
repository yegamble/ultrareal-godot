package veg

import (
	"math"

	"ultrareal/core/seed"
)

// hash2 is the per-cell hash of a candidate grid (world cell coordinates),
// so every chunk computes the same candidate for a cell.
func hash2(s uint64, ix, iz int64) uint64 {
	return seed.Mix64(s ^ uint64(ix)*0x9e3779b97f4a7c15 ^ uint64(iz)*0xc2b2ae3d27d4eb4f)
}

// gnoise is 2D gradient noise with a quintic fade, about [-1, 1].
func gnoise(s uint64, x, z float64) float64 {
	x0, z0 := math.Floor(x), math.Floor(z)
	ix, iz := int64(x0), int64(z0)
	fx, fz := x-x0, z-z0
	u := fx * fx * fx * (fx*(fx*6-15) + 10)
	v := fz * fz * fz * (fz*(fz*6-15) + 10)
	a := gdot(s, ix, iz, fx, fz)
	b := gdot(s, ix+1, iz, fx-1, fz)
	c := gdot(s, ix, iz+1, fx, fz-1)
	d := gdot(s, ix+1, iz+1, fx-1, fz-1)
	ab := a + u*(b-a)
	cd := c + u*(d-c)
	return (ab + v*(cd-ab)) * 1.4142135623730951
}

// gdot: dot product with one of 8 unit gradients chosen by the lattice hash.
func gdot(s uint64, ix, iz int64, fx, fz float64) float64 {
	const r = 0.7071067811865476
	switch hash2(s, ix, iz) & 7 {
	case 0:
		return fx
	case 1:
		return -fx
	case 2:
		return fz
	case 3:
		return -fz
	case 4:
		return r * (fx + fz)
	case 5:
		return r * (fx - fz)
	case 6:
		return r * (-fx + fz)
	default:
		return -r * (fx + fz)
	}
}

// fbm sums octaves of gnoise (lacunarity 2, rotated), about [-1, 1].
func fbm(s uint64, x, z float64, octaves int, gain float64) float64 {
	sum, amp, norm := 0.0, 1.0, 0.0
	for o := 0; o < octaves; o++ {
		sum += amp * gnoise(s+uint64(o)*0x632be59bd9b4e019, x, z)
		norm += amp
		amp *= gain
		x, z = 1.6*x-1.2*z, 1.2*x+1.6*z
	}
	return sum / norm
}

func clamp01(v float64) float64 { return max(0, min(1, v)) }

func smoothstep(e0, e1, x float64) float64 {
	t := clamp01((x - e0) / (e1 - e0))
	return t * t * (3 - 2*t)
}
