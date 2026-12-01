// Package seed derives every random quantity of the world from the world seed.
//
// Derive is a pure function: the sub-seed for (domain, keys...) never depends
// on what else was derived before, in which order, or on which goroutine.
// There is no global RNG; code that needs a stream of random numbers derives a
// seed for its own (domain, keys...) and creates a local Rand from it.
package seed

import (
	"math"
	"math/bits"

	"ultrareal/core/world"
)

// Domain separates independent uses of randomness so that, for example, the
// vegetation of chunk (3,4) and the terrain of chunk (3,4) are uncorrelated.
// Values are part of the save format: never renumber, only append.
type Domain uint64

// Domains. The numeric values are frozen (they feed generated content).
const (
	Continents Domain = iota + 1
	Regions
	TerrainChunks
	Biomes
	Rivers
	Settlements
	Roads
	Buildings
	Components
	Interiors
	Vegetation
	Characters
	Vehicles
	EnvEvents
	Terrain // noise layers of the analytic height field
	Props
)

var domainNames = [...]string{
	Continents: "continents", Regions: "regions", TerrainChunks: "terrain_chunks",
	Biomes: "biomes", Rivers: "rivers", Settlements: "settlements", Roads: "roads",
	Buildings: "buildings", Components: "components", Interiors: "interiors",
	Vegetation: "vegetation", Characters: "characters", Vehicles: "vehicles",
	EnvEvents: "env_events", Terrain: "terrain", Props: "props",
}

// String returns the domain's name.
func (d Domain) String() string {
	if d < Domain(len(domainNames)) && domainNames[d] != "" {
		return domainNames[d]
	}
	return "domain?"
}

const (
	k0 = 0x9e3779b97f4a7c15 // golden ratio
	k1 = 0xbf58476d1ce4e5b9
	k2 = 0x94d049bb133111eb
	k3 = 0xd6e8feb86659fd93
)

// Mix64 is a bijective 64-bit finalizer (splitmix64 / Stafford variant 13).
// Every input bit affects every output bit with probability ~1/2.
func Mix64(x uint64) uint64 {
	x ^= x >> 30
	x *= k1
	x ^= x >> 27
	x *= k2
	x ^= x >> 31
	return x
}

// absorb folds v into state h. The multiply-xorshift absorption makes the
// result depend on key position, so (a,b) and (b,a) differ.
func absorb(h, v uint64) uint64 {
	hi, lo := bits.Mul64(h^v, k3)
	return Mix64(hi ^ lo ^ (h + k0))
}

// Derive returns the sub-seed for (worldSeed, domain, keys...). It is a pure
// function of its arguments; the number of keys is part of the hash, so
// Derive(s, d, 1) != Derive(s, d, 1, 0).
func Derive(worldSeed uint64, domain Domain, keys ...int64) uint64 {
	h := absorb(Mix64(worldSeed+k0), uint64(domain))
	for _, k := range keys {
		h = absorb(h, uint64(k))
	}
	return Mix64(h ^ uint64(len(keys))*k1)
}

// Derive2 is Derive with exactly two keys, without the variadic slice. It
// returns the same value as Derive(worldSeed, domain, a, b).
func Derive2(worldSeed uint64, domain Domain, a, b int64) uint64 {
	h := absorb(Mix64(worldSeed+k0), uint64(domain))
	h = absorb(h, uint64(a))
	h = absorb(h, uint64(b))
	n := uint64(2)
	return Mix64(h ^ n*k1)
}

// ID derives a persistent entity id for a generated entity. The top bit is
// always clear (it marks runtime-allocated ids) and the id is never 0 (0
// means "allocate one" on the wire).
func ID(worldSeed uint64, domain Domain, keys ...int64) world.EntityID {
	id := world.EntityID(Derive(worldSeed, domain, keys...)) &^ world.RuntimeIDBit
	if id == 0 {
		id = 1
	}
	return id
}

// Rand is a small, fast, non-cryptographic PRNG (splitmix64 stream). It is a
// value type; create one per task from a derived seed. Not safe for
// concurrent use; it never needs to be.
type Rand struct{ s uint64 }

// New returns a Rand seeded with s (typically from Derive).
func New(s uint64) Rand { return Rand{s: s} }

// Uint64 returns the next 64 random bits.
func (r *Rand) Uint64() uint64 {
	r.s += k0
	return Mix64(r.s)
}

// Float64 returns a uniform value in [0, 1).
func (r *Rand) Float64() float64 { return float64(r.Uint64()>>11) * (1.0 / (1 << 53)) }

// Float32 returns a uniform value in [0, 1).
func (r *Rand) Float32() float32 { return float32(r.Uint64()>>40) * (1.0 / (1 << 24)) }

// Range returns a uniform value in [lo, hi).
func (r *Rand) Range(lo, hi float64) float64 { return lo + (hi-lo)*r.Float64() }

// IntN returns a uniform integer in [0, n). It panics if n <= 0.
func (r *Rand) IntN(n int) int {
	if n <= 0 {
		panic("seed: IntN with n <= 0")
	}
	// Lemire's multiply-shift with rejection: unbiased.
	un := uint64(n)
	hi, lo := bits.Mul64(r.Uint64(), un)
	if lo < un {
		thresh := -un % un
		for lo < thresh {
			hi, lo = bits.Mul64(r.Uint64(), un)
		}
	}
	return int(hi)
}

// Bool returns true with probability p.
func (r *Rand) Bool(p float64) bool { return r.Float64() < p }

// Norm returns a standard normal sample (Box-Muller; deterministic, uses
// only Log/Sqrt/Cos which are exact-rounded enough for gameplay variation).
func (r *Rand) Norm() float64 {
	u := 1 - r.Float64() // (0,1]
	v := r.Float64()
	return math.Sqrt(-2*math.Log(u)) * math.Cos(2*math.Pi*v)
}

// Unit01 maps a 64-bit hash to [0,1) without a Rand (for one-off decisions).
func Unit01(h uint64) float64 { return float64(h>>11) * (1.0 / (1 << 53)) }
