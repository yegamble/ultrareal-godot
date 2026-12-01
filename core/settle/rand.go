package settle

import "ultrareal/core/seed"

// derive returns the sub-seed for one of the planner's derivation domains
// (domSite ...). All of them live under seed.Settlements; the planner's
// domain is the first key, so the result depends only on (world seed,
// domain, keys) and never on call order.
func derive(worldSeed uint64, dom uint32, keys ...int64) uint64 {
	var buf [6]int64
	ks := append(buf[:0], int64(dom))
	ks = append(ks, keys...)
	return seed.Derive(worldSeed, seed.Settlements, ks...)
}

// hash01 maps a derived value to [0, 1) without creating a generator.
func hash01(h uint64) float64 { return seed.Unit01(h) }

// rng is the planner's local generator: core/seed's splitmix64 stream plus
// the two helpers the planner uses.
type rng struct{ seed.Rand }

func newRand(s uint64) *rng { return &rng{seed.New(s)} }

// Chance reports true with probability p.
func (r *rng) Chance(p float64) bool { return r.Bool(p) }

// Intn returns a uniform integer in [0, n), or 0 when n <= 0.
func (r *rng) Intn(n int) int {
	if n <= 0 {
		return 0
	}
	return r.IntN(n)
}
