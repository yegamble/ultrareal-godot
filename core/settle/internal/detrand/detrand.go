// Package detrand provides order-independent sub-seed derivation and a small
// local PRNG for the settlement planner.
//
// INTEGRATION NOTE: this is a stand-in for core/seed, which is being written
// concurrently. At integration, replace Derive with seed.Derive and Rand with
// the seed package's PRNG (and bump world.GenVersion if the streams differ).
// Nothing outside core/settle may import this package.
package detrand

import "math"

// mix64 is the SplitMix64 / Stafford "Mix13" finalizer: a bijective avalanche
// function on 64-bit words.
func mix64(z uint64) uint64 {
	z ^= z >> 30
	z *= 0xbf58476d1ce4e5b9
	z ^= z >> 27
	z *= 0x94d049bb133111eb
	z ^= z >> 31
	return z
}

const golden = 0x9e3779b97f4a7c15

// Derive returns a 64-bit sub-seed that depends only on its arguments: the
// world seed, a domain constant and an ordered list of integer keys. It never
// depends on call order, so any part of the world can be regenerated alone.
func Derive(worldSeed uint64, domain uint32, keys ...int64) uint64 {
	h := mix64(worldSeed ^ golden)
	h = mix64(h ^ (uint64(domain)+1)*golden)
	for i, k := range keys {
		h = mix64(h ^ (uint64(k) + uint64(i+1)*golden))
	}
	return h
}

// Rand is a SplitMix64 generator. The zero value is a valid generator.
// It is not safe for concurrent use; create one per task from Derive.
type Rand struct{ state uint64 }

// New returns a generator seeded with s.
func New(s uint64) *Rand { return &Rand{state: s} }

// Uint64 returns the next pseudo-random 64-bit value.
func (r *Rand) Uint64() uint64 {
	r.state += golden
	return mix64(r.state)
}

// Float64 returns a uniform value in [0, 1).
func (r *Rand) Float64() float64 { return float64(r.Uint64()>>11) / (1 << 53) }

// Range returns a uniform value in [lo, hi).
func (r *Rand) Range(lo, hi float64) float64 { return lo + (hi-lo)*r.Float64() }

// Intn returns a uniform integer in [0, n). It returns 0 when n <= 0.
func (r *Rand) Intn(n int) int {
	if n <= 0 {
		return 0
	}
	return int(r.Uint64() % uint64(n)) // bias < 2^-50 for the small n used here
}

// Chance reports true with probability p.
func (r *Rand) Chance(p float64) bool { return r.Float64() < p }

// Norm returns a standard normal deviate (Box-Muller, one value per call).
func (r *Rand) Norm() float64 {
	u1 := r.Float64()
	if u1 < 1e-300 {
		u1 = 1e-300
	}
	u2 := r.Float64()
	return math.Sqrt(-2*math.Log(u1)) * math.Cos(2*math.Pi*u2)
}

// Hash01 maps a derived value to [0, 1) without creating a generator.
func Hash01(h uint64) float64 { return float64(mix64(h)>>11) / (1 << 53) }
