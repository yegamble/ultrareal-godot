package region

import (
	"context"
	"fmt"
	"math"

	"ultrareal/core/proto"
	"ultrareal/core/terrain"
)

const (
	width  = 4096
	step   = 16
	side   = width/step + 1
	margin = 256 / step
	stride = 64 / step
)

type cell struct {
	mm, moisture, slope int64
	wet, sea            bool
	component           int // 0 blocked, -1 unvisited, positive label
}

type grid []cell

func survey(ctx context.Context, g *terrain.Generator, samples []terrain.Sample) ([3][]Site, error) {
	var lists [3][]Site
	if len(samples) != side*side {
		return lists, fmt.Errorf("%w: %d samples", ErrInvalidGrid, len(samples))
	}
	cells := make(grid, len(samples))
	for i, s := range samples {
		if i%side == 0 {
			if err := ctx.Err(); err != nil {
				return lists, err
			}
		}
		// Even at ±16 km the largest squared central difference is
		// 2*(32,000,000 mm)² < 2^51. It fits in int64 and is exact
		// in float64, including at grade rounding thresholds.
		if !(math.Abs(s.Height) <= 16000 && s.Moisture >= 0 && s.Moisture <= 1) {
			return lists, fmt.Errorf("%w at sample %d: height %g moisture %g", ErrInvalidGrid, i, s.Height, s.Moisture)
		}
		cells[i] = cell{mm: int64(math.Round(s.Height * 1000)), moisture: int64(math.Round(s.Moisture * 1000)),
			wet: g.Wet(s), sea: s.WaterKind == proto.WaterSea && s.Water > s.Height}
	}
	land, err := cells.labelLand(ctx)
	if err != nil {
		return lists, err
	}
	if land == 0 {
		return lists, nil
	}
	for z := margin; z < side-margin; z += stride {
		if err := ctx.Err(); err != nil {
			return lists, err
		}
		for x := margin; x < side-margin; x += stride {
			if cells[z*side+x].component != land {
				continue
			}
			sea2, ok := cells.clearance(x, z)
			if !ok {
				continue
			}
			for i, radius := range [...]int{192, 144, 176} {
				site, shallow := cells.disc(x, z, radius)
				site.Role, site.SeaDistanceSquaredM = Role(i+1), sea2
				if score(&site, shallow) {
					lists[i] = append(lists[i], site)
				}
			}
		}
	}
	return lists, nil
}

// labelLand shrinks the dry mask by one sample but leaves wet and slope
// available for the full, unfiltered site discs. Border cells stay blocked
// so four-neighbour flood fill never wraps across the grid.
func (c grid) labelLand(ctx context.Context) (int, error) {
	for z := 1; z < side-1; z++ {
		if err := ctx.Err(); err != nil {
			return 0, err
		}
	next:
		for x := 1; x < side-1; x++ {
			i := z*side + x
			dx, dz := c[i+1].mm-c[i-1].mm, c[i+side].mm-c[i-side].mm
			c[i].slope = int64(math.Round(math.Sqrt(float64(dx*dx+dz*dz)) / (2 * step)))
			for _, k := range [...]int{-side - 1, -side, -side + 1, -1, 0, 1, side - 1, side, side + 1} {
				if c[i+k].wet {
					continue next
				}
			}
			c[i].component = -1
		}
	}
	queue := make([]int, 0, len(c))
	best, size := 0, 0
	for start := range c {
		if c[start].component != -1 {
			continue
		}
		c[start].component = start
		queue = append(queue[:0], start)
		reachesEdge := false
		for head := 0; head < len(queue); head++ {
			if head%side == 0 {
				if err := ctx.Err(); err != nil {
					return 0, err
				}
			}
			i := queue[head]
			x, z := i%side, i/side
			if x == 1 || z == 1 || x == side-2 || z == side-2 {
				reachesEdge = true
			}
			for _, n := range [...]int{i - 1, i + 1, i - side, i + side} {
				if c[n].component == -1 {
					c[n].component = start
					queue = append(queue, n)
				}
			}
		}
		// Starts are in row-major order, so keep the first on ties.
		if reachesEdge && len(queue) > size {
			best, size = start, len(queue)
		}
	}
	return best, nil
}

// Distances to wet ground and submerged sea use different masks. The
// search radius exceeds the edge margin, so clip both axes explicitly.
func (c grid) clearance(x, z int) (int64, bool) {
	const reach = 400 / step
	sea2 := int64(400 * 400)
	for j := max(0, z-reach); j <= min(side-1, z+reach); j++ {
		for i := max(0, x-reach); i <= min(side-1, x+reach); i++ {
			p := &c[j*side+i]
			if !p.wet && !p.sea {
				continue
			}
			dx, dz := int64(i-x)*step, int64(j-z)*step
			d2 := dx*dx + dz*dz
			if p.wet && d2 < 96*96 {
				return 0, false
			}
			if p.sea {
				sea2 = min(sea2, d2)
			}
		}
	}
	return sea2, true
}

// disc is called only for inland or coastal centres inside the margin,
// which leaves a full central-difference stencil around every sample.
func (c grid) disc(x, z, radius int) (Site, int64) {
	s := Site{XM: int64(x*step - width/2), ZM: int64(z*step - width/2), RadiusM: int64(radius), HeightMM: c[z*side+x].mm}
	r := int64(radius / step)
	var shallow int64
	for j := -r; j <= r; j++ {
		for i := -r; i <= r; i++ {
			if i*i+j*j > r*r {
				continue
			}
			s.Total++
			p := &c[(z+int(j))*side+x+int(i)]
			if p.wet {
				continue
			}
			s.Dry++
			if p.slope < 100 {
				shallow++
			}
			s.SlopePermille += p.slope
			s.MoisturePermille += p.moisture
		}
	}
	if s.Dry > 0 {
		s.SlopePermille = (s.SlopePermille + s.Dry/2) / s.Dry
		s.MoisturePermille = (s.MoisturePermille + s.Dry/2) / s.Dry
	}
	return s, shallow
}

func abs(v int64) int64 { return max(v, -v) }

func score(s *Site, shallow int64) bool {
	if s.Dry*100 < 85*s.Total || shallow*100 < 70*s.Dry {
		return false
	}
	wet := ((s.Total-s.Dry)*1000 + s.Total/2) / s.Total
	h, g, m := s.HeightMM, s.SlopePermille, s.MoisturePermille
	switch s.Role {
	case Coast:
		if h < 2000 || h > 12000 || s.SeaDistanceSquaredM > 192*192 {
			return false
		}
		s.Penalty = wet + 2*g + abs(metres(s.SeaDistanceSquaredM)-144)
	case Fields:
		if h > 28000 || s.SeaDistanceSquaredM < 400*400 || g > 45 || m < 470 {
			return false
		}
		s.Penalty = wet + 3*g + abs(m-550)
	case Hills:
		if h < 36000 || g < 45 || g > 90 {
			return false
		}
		s.Penalty = wet + 2*abs(g-60) + abs(m-450)
	default:
		return false
	}
	return true
}
