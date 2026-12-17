// Package landscape defines regional gradients shared by terrain and habitats.
package landscape

import (
	"math"

	"ultrareal/core/seed"
)

// Field stores the seed-dependent phases of a Highland Crossing world.
type Field struct {
	crest, spur, woodland, lee float64
}

// New fixes the large-scale bends of a range while keeping its pass accessible.
func New(s uint64) Field {
	r := seed.New(seed.Derive(s, seed.Biomes, 0))
	phase := func() float64 { return r.Range(0, 2*math.Pi) }
	return Field{phase(), phase(), phase(), phase()}
}

// Crossing gives overlapping weights in [0,1] at a world position.
type Crossing struct {
	Aridity, Forest, Ridge, Valley, Dune float64
}

func ramp(lo, hi, v float64) float64 {
	t := min(1, max(0, (v-lo)/(hi-lo)))
	return t * t * (3 - 2*t)
}

// At evaluates the same smooth regional profile at any resolution. The
// settlement corridor sits on the windward side of a north-south range.
// Low at the pass, the crest rises to either side. The leeward sand
// fields start beyond the rock apron, well after the forest thins.
func (f Field) At(x, z float64) Crossing {
	bend := 128*math.Sin(z/640+f.crest) + 52*math.Sin(z/185+f.spur)
	d := x - (1900 + bend)
	pass := ramp(70, 530, math.Abs(z))
	ridge := (1 - ramp(40, 940, math.Abs(d))) * (0.28 + 0.72*pass)
	lee := d + 90*math.Sin(z/275+f.lee)
	woods := 175*math.Sin(z/380+f.woodland) + 0.4*bend
	return Crossing{
		Valley:  (1 - ramp(1500, 1950, math.Abs(x+650))) * (1 - ramp(500, 950, math.Abs(z))),
		Ridge:   ridge,
		Forest:  1 - ramp(-2770, -1750, x+woods),
		Aridity: ramp(-430, 680, lee),
		Dune:    ramp(520, 1180, lee),
	}
}
