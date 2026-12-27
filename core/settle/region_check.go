package settle

import (
	"context"
	"fmt"
	"math"

	"ultrareal/core/terrain"
)

// clearRoad checks a new road against earlier roads and its own bends.
// Reserves may meet only within the mouth of a declared junction.
func (pl *planner) clearRoad(r *Road) error {
	for i := 1; i < len(r.Pts); i++ {
		a, b := r.Pts[i-1], r.Pts[i]
		var err error
		pl.segs.query(Vec2{a.X - 20, a.Z - 20}, Vec2{a.X + 20, a.Z + 20}, func(sr segRef) {
			if err != nil || int(sr.Road) > r.Index {
				return
			}
			o := pl.roads[sr.Road]
			k := int(sr.Seg)
			if o == r && k >= i-2 {
				return
			}
			c, d := o.Pts[k], o.Pts[k+1]
			shared := o != r && i == 1 && (o.Index == r.Parent && k+2 == len(o.Pts) && a == d || r.Parent >= 0 && o.Parent == r.Parent && k == 0 && a == c)
			if _, _, hit := segIntersect(a, b, c, d); hit && !shared {
				err = fmt.Errorf("undeclared crossing %d/%d near %v", r.Index, o.Index, a)
				return
			}
			if o == r && r.S[i-1]-r.S[k+1] < 20 {
				return
			}
			if o != r && r.Parent >= 0 && r.S[i-1] < 24 && (o.Index == r.Parent && o.Length()-o.S[k+1] < 24 || o.Parent == r.Parent && o.S[k] < 24) {
				return
			}
			need := r.HalfCorridor() + o.HalfCorridor()
			if x, _ := segDist(a, c, d); x < need {
				err = fmt.Errorf("reserve overlap %d/%d at %v, separation %.2f m", r.Index, o.Index, a, x)
			}
			if x, _ := segDist(c, a, b); x < need {
				err = fmt.Errorf("reserve overlap %d/%d at %v, separation %.2f m", r.Index, o.Index, c, x)
			}
		})
		if err != nil {
			return err
		}
	}
	return nil
}

func (pl *planner) checkRegion(ctx context.Context, g *terrain.Generator) error {
	if len(pl.roads) > 96 || len(pl.buildings) != 3 {
		return fmt.Errorf("regional capacity: %d roads, %d buildings", len(pl.roads), len(pl.buildings))
	}
	for _, r := range pl.roads {
		if err := pl.clearRoad(r); err != nil {
			return err
		}
		if r.Index > 0 {
			j := r.Start
			if j.Road < 0 || j.Road >= r.Index {
				return fmt.Errorf("invalid parent road %d", r.Index)
			}
			p, _, h := pl.roads[j.Road].At(j.S)
			if p.Dist(r.Pts[0]) > 1e-6 || math.Abs(h-r.H[0]) > 1e-6 {
				return fmt.Errorf("unpinned junction road %d", r.Index)
			}
		}
		for i := 1; i < len(r.Pts); i++ {
			ds := r.S[i] - r.S[i-1]
			if ds <= 0 || !(math.Abs(r.H[i]-r.H[i-1]) <= r.MaxGrade()*ds+1e-7) {
				return fmt.Errorf("grade road %d at %.2f", r.Index, r.S[i])
			}
			a, b := r.Pts[i-1], r.Pts[i]
			normal := b.Sub(a).Norm().Perp()
			n, k := int(math.Ceil(b.Dist(a))), int(math.Ceil(r.HalfCorridor()))
			for j := 0; j <= n; j++ {
				f := float64(j) / float64(n)
				p := a.Lerp(b, f)
				for t := -k; t <= k; t++ {
					q := p.Add(normal.Scale(float64(t) * r.HalfCorridor() / float64(k)))
					raw, graded, err := pl.checkDry(ctx, g, q)
					if err != nil {
						return fmt.Errorf("road %d: %w", r.Index, err)
					}
					if t == 0 && max(math.Abs(raw-graded), math.Abs(raw-lerp(r.H[i-1], r.H[i], f))) > 2 {
						return fmt.Errorf("centreline cut/fill over 2 m at %v", q)
					}
				}
			}
		}
		// Round reserve caps at open junctions and the entire turning bulb.
		p := r.Pts[len(r.Pts)-1]
		rad := r.HalfCorridor()
		if r.CulDeSac {
			rad = r.bulbOuter()
		}
		for radius := rad; radius > 0; radius-- {
			count := int(math.Ceil(2 * math.Pi * radius))
			for j := range count {
				q := p.Add(Vec2{radius, 0}.Rotate(2 * math.Pi * float64(j) / float64(count)))
				if _, _, err := pl.checkDry(ctx, g, q); err != nil {
					return fmt.Errorf("road %d cap: %w", r.Index, err)
				}
			}
		}
	}
	return nil
}

func (pl *planner) checkDry(ctx context.Context, g *terrain.Generator, q Vec2) (float64, float64, error) {
	if !(math.Abs(q.X) <= pl.p.half && math.Abs(q.Z) <= pl.p.half) {
		return 0, 0, fmt.Errorf("reserve outside world at %v", q)
	}
	s, err := g.Sample(ctx, q.X, q.Z)
	if err != nil {
		return 0, 0, err
	}
	raw := s.Height
	if g.Wet(s) {
		return 0, 0, fmt.Errorf("wet reserve at %v", q)
	}
	s.Height = pl.Height(q.X, q.Z, raw)
	if g.Wet(s) || math.IsNaN(s.Height) || math.IsInf(s.Height, 0) {
		return 0, 0, fmt.Errorf("wet or invalid graded bank at %v", q)
	}
	return raw, s.Height, nil
}
