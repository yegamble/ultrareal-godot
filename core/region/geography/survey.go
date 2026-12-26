package geography

import (
	"context"
	"fmt"
	"math"

	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// OverviewN is the one whole-world sample grid used for planning. Smaller
// overview requests and local map crops must never create new borders.
const OverviewN = 1024

// Supported limits the preview to bounded urban and regional presets.
func Supported(cfg world.Config) bool {
	switch cfg.Preset {
	case "small_city", "metropolis", "region":
		return cfg.SizeM >= 2048 && cfg.SizeM <= 32768
	}
	return false
}

// survey reuses the natural samples from the map job, before grading. Five
// probes per cell sample the centre and four quadrant centres. A cell with
// a wet centre or fewer than three dry quadrants cannot carry a settlement.
// The steepest centre-to-quadrant grade penalises ridges and steep banks.
func survey(ctx context.Context, g *terrain.Generator, samples []terrain.Sample) (int, []Cell, error) {
	cfg := g.Config()
	if !Supported(cfg) || len(samples) != OverviewN*OverviewN {
		return 0, nil, fmt.Errorf("geography: expected a supported whole-world overview, got %q, %g m, %d samples", cfg.Preset, cfg.SizeM, len(samples))
	}
	n := int(math.Ceil(cfg.SizeM / 256))
	// Convert quarter-cell coordinates to the nearest overview sample.
	at := func(q int) int { return (q*(OverviewN-1) + 2*n) / (4 * n) }
	cells := make([]Cell, n*n)
	m := cfg.SizeM / (OverviewN - 1)
	for z := range n {
		if err := ctx.Err(); err != nil {
			return 0, nil, err
		}
		for x := range n {
			cx, cz := at(x*4+2), at(z*4+2)
			s := samples[cz*OverviewN+cx]
			dry := 0
			slope := 0.0
			river := s.Channel > 0.5
			for _, dx := range [2]int{1, 3} {
				for _, dz := range [2]int{1, 3} {
					u, v := at(4*x+dx), at(4*z+dz)
					p := samples[v*OverviewN+u]
					river = river || p.Channel > 0.5
					if g.Wet(p) {
						continue
					}
					dry++
					distance := m * math.Hypot(float64(cx-u), float64(cz-v))
					slope = max(slope, math.Abs(s.Height-p.Height)/distance)
				}
			}
			cells[z*n+x] = Cell{
				HeightDM:      int(math.Round(s.Height * 10)),
				SlopePermille: int(math.Round(slope * 1000)),
				Wet:           g.Wet(s) || dry < 3,
				Fertility:     int(math.Round(s.Moisture * 1000)),
				River:         river,
			}
		}
	}
	return n, cells, nil
}
