package terrain

import "math"

// Noise primitives. Lattice randomness is a pure hash of (layer seed, ix, iz);
// layer seeds come from seed.Derive, so there is no table and no state.

func latticeHash(s uint64, ix, iz int64) uint64 {
	h := s ^ uint64(ix)*0x9e3779b97f4a7c15 ^ uint64(iz)*0xc2b2ae3d27d4eb4f
	h ^= h >> 32
	h *= 0xd6e8feb86659fd93
	h ^= h >> 32
	h *= 0xd6e8feb86659fd93
	h ^= h >> 32
	return h
}

// gdot returns dot(gradient(ix,iz), (fx,fz)). The gradient is one of 16
// unit directions picked by the lattice hash; it is computed from the hash
// bits (no table load), which keeps the hot loop free of memory accesses.
func gdot(s uint64, ix, iz int64, fx, fz float64) float64 {
	h := latticeHash(s, ix, iz)
	// 4 axis/diagonal-ish directions per quadrant: (1,0), (c1,s1), (d,d), (s1,c1).
	var a, b float64
	switch h & 3 {
	case 0:
		a, b = 1, 0
	case 1:
		a, b = 0.9238795325112867, 0.3826834323650898
	case 2:
		a, b = 0.7071067811865476, 0.7071067811865476
	default:
		a, b = 0.3826834323650898, 0.9238795325112867
	}
	// Rotate by a multiple of 90 degrees.
	switch (h >> 2) & 3 {
	case 0:
		return a*fx + b*fz
	case 1:
		return -b*fx + a*fz
	case 2:
		return -a*fx - b*fz
	default:
		return b*fx - a*fz
	}
}

// gnoise is 2D gradient (Perlin-style) noise with quintic fade, in about
// [-1, 1] (scaled by 1/0.7071).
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

// Octave rotation (3-4-5 triangle, exact in binary) times lacunarity 2:
// avoids axis-aligned artifacts from stacking octaves on the same lattice.
const (
	rotA = 1.6
	rotB = 1.2
)

// fbm sums octaves of gnoise; result roughly in [-1, 1].
func fbm(s uint64, x, z float64, octaves int, gain float64) float64 {
	sum, amp, norm := 0.0, 1.0, 0.0
	for o := 0; o < octaves; o++ {
		sum += amp * gnoise(s+uint64(o)*0x632be59bd9b4e019, x, z)
		norm += amp
		amp *= gain
		x, z = rotA*x-rotB*z, rotB*x+rotA*z
	}
	return sum / norm
}

// ridged is a ridged multifractal in [0, 1]: sharp crests where the base
// noise crosses zero, with detail weighted by the previous octave so valleys
// stay smooth and crests stay rough.
func ridged(s uint64, x, z float64, octaves int, gain float64) float64 {
	sum, amp, norm, weight := 0.0, 1.0, 0.0, 1.0
	for o := 0; o < octaves; o++ {
		n := 1 - math.Abs(gnoise(s+uint64(o)*0x632be59bd9b4e019, x, z))
		n *= n
		n *= weight
		weight = clamp01(n * 1.6)
		sum += amp * n
		norm += amp
		amp *= gain
		x, z = rotA*x-rotB*z, rotB*x+rotA*z
	}
	return sum / norm
}

func clamp01(v float64) float64 {
	if v < 0 {
		return 0
	}
	if v > 1 {
		return 1
	}
	return v
}

func clamp(v, lo, hi float64) float64 {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

func smoothstep(e0, e1, x float64) float64 {
	t := clamp01((x - e0) / (e1 - e0))
	return t * t * (3 - 2*t)
}
