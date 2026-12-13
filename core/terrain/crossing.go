package terrain

import (
	"math"

	"ultrareal/core/landscape"
)

// profile extends the settled valley west under the forest and east through
// a saddle. The gentle floor carries the collector road. Spreading the
// shoulders over a varying distance avoids a straight trench in the hills.
func (p *params) profile(x, z float64) (landscape.Crossing, float64) {
	c := p.field.At(x, z)
	low := c.Valley
	if low < 1 && math.Abs(z) < 360 {
		width := 270 + 85*gnoise(p.sMask, x/290, 0.87)
		pass := (1 - smoothstep(50, width, math.Abs(z))) *
			smoothstep(-3240, -2900, x) * (1 - smoothstep(3200, 3490, x))
		low += (1 - low) * pass
	}
	return c, low
}

// valleyFloor is the long, gently rising alluvial floor through the pass.
func (p *params) valleyFloor(x, z float64) float64 {
	return 0.14*p.hillAmp*fbm(p.sContinent, x/810, z/810, 2, 0.45) +
		25*smoothstep(820, 1860, x)*(1-smoothstep(1860, 3060, x))
}

// crossingBase is sampled on the regional grid before hydraulic and thermal
// erosion. Folded spurs erode into the lowlands and the desert apron.
func (p *params) crossingBase(x, z float64) float64 {
	c, low := p.profile(x, z)
	valley := p.valleyFloor(x, z)
	if low == 1 {
		return valley
	}
	hills := p.hillAmp * (0.85 + 2.1*fbm(p.sHills, x/850, z/850, 4, 0.45))
	hills *= 1 - 0.68*c.Dune
	if c.Ridge > 0 {
		u := x + 170*fbm(p.sWarpX, x/630, z/630, 2, 0.5)
		v := z + 170*fbm(p.sWarpZ, x/630, z/630, 2, 0.5)
		spurs := ridged(p.sMountain, u/980, v/980, 4, 0.55)
		hills += p.mountainAmp * c.Ridge * (0.52 + 0.96*spurs)
	}
	if c.Aridity > 0 {
		// Patches of resistant rock remain exposed above the sand.
		stone := gnoise(p.sWarpZ, x/415, z/415)
		hills += c.Aridity * p.hillAmp * 1.8 * smoothstep(0.32, 0.59, stone)
	}
	return valley + (1-low)*(hills-valley)
}

// dunes adds wind-deposited sand after erosion. The second harmonic steepens
// the lee face, and two scales of drift vary crest direction and spacing.
func (p *params) dunes(x, z float64) float64 {
	drift := 44 * fbm(p.sWarpX, x/440, z/265, 2, 0.45)
	phase := (x + 0.24*z + drift) * (2 * math.Pi / 96)
	amplitude := p.hillAmp * (0.105 + 0.043*gnoise(p.sHills, x/270, z/205))
	return amplitude * (math.Sin(phase) - 0.22*math.Sin(2*phase))
}
