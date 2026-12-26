package settle

import "slices"

// Metres from the contact point. The clear radius allows for a mature
// canopy along the approach, then the stand returns over another 12 m.
const (
	junctionClear = 24
	junctionFade  = 36
	shoulderClear = 4 // beyond the outer reserve or turning bulb
	homeClear     = 6 // beyond the footprint
)

// The regional tree splits every junction. Shared child starts identify
// the same contact, not separate clearings. Reuse the grading cell grid
// without adding any features to terrain height or surface calculations.
func (pl *planner) indexSightlines(g *gradeIndex, each func(Vec2, Vec2, func(*gradeCell))) {
	g.sightlines = make(map[*gradeCell][]Vec2)
	d := Vec2{junctionFade, junctionFade}
	for _, r := range pl.roads {
		if r.Start.Road < 0 {
			continue
		}
		q := r.Pts[0]
		each(q.Sub(d), q.Add(d), func(c *gradeCell) {
			if !slices.Contains(g.sightlines[c], q) {
				g.sightlines[c] = append(g.sightlines[c], q)
			}
		})
	}
}

// regionVegetationFactor needs only distances, so it visits the cell once
// and skips all profile interpolation. The outer fades end inside the
// existing grade index reach for pads, road segments and turning bulbs.
func (p *Plan) regionVegetationFactor(x, z float64) float64 {
	c := p.grade.cellAt(x, z)
	if c == nil {
		return 1
	}
	q := Vec2{x, z}
	factor := 1.0
	for _, at := range p.grade.sightlines[c] {
		d := q.Dist(at)
		if d <= junctionClear {
			return 0
		}
		factor = min(factor, smoothstep(junctionClear, junctionFade, d))
	}
	for _, i := range c.pads {
		d := p.grade.footprints[i].Dist(q)
		if d <= homeClear {
			return 0
		}
		factor = min(factor, smoothstep(homeClear, padMargin+padBlend, d))
	}
	for _, i := range c.drives {
		if p.drives[i].box.Contains(q, 0.5) {
			return 0
		}
	}
	if len(c.segs)+len(c.bulbs) > 0 {
		edge := roadBlend
		for _, sr := range c.segs {
			r := p.roads[sr.Road]
			d, _ := segDist(q, r.Pts[sr.Seg], r.Pts[sr.Seg+1])
			edge = min(edge, d-r.HalfCorridor())
			if edge <= shoulderClear {
				return 0
			}
		}
		for _, i := range c.bulbs {
			r := p.roads[i]
			edge = min(edge, q.Dist(r.Pts[len(r.Pts)-1])-r.bulbOuter())
		}
		factor = min(factor, smoothstep(shoulderClear, roadBlend, edge))
	}
	for _, i := range c.lots {
		l := p.lots[i]
		if l.Box.Contains(q, 0) {
			switch {
			case l.Zone == ZonePark:
				return factor * 0.3
			case l.Building >= 0:
				return factor * 0.12
			default:
				return factor * 0.8
			}
		}
	}
	return factor
}
