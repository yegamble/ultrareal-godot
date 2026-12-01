package settle

import (
	"math"

	"ultrareal/core/settle/internal/detrand"
)

// connectLoops turns some dead ends into through streets: a dead end whose
// heading points at another street within 75 m (approach angle under 50°,
// meeting that street at a reasonable angle, away from its junctions, on a
// feasible grade, without passing near any third street) is extended along
// a tangent-continuous quadratic curve into a T-junction. The share of
// closed loops grows with Config.UrbanDensity.
func (pl *planner) connectLoops() {
	rng := detrand.New(detrand.Derive(pl.seed, domRoad, 1<<20))
	share := 0.55 + 0.4*clamp01(pl.cfg.UrbanDensity)
	for _, r := range pl.roads {
		if r.End.Road >= 0 || len(r.Pts) < 3 {
			continue
		}
		if !rng.Chance(share) {
			continue
		}
		e := r.Pts[len(r.Pts)-1]
		t := e.Sub(r.Pts[len(r.Pts)-2]).Norm()
		bestD := math.Inf(1)
		best := Junction{Road: -1}
		var bestQ Vec2
		pl.segs.query(Vec2{e.X - 75, e.Z - 75}, Vec2{e.X + 75, e.Z + 75}, func(sr segRef) {
			o := pl.roads[sr.Road]
			if o.Index == r.Index {
				return
			}
			a, b := o.Pts[sr.Seg], o.Pts[sr.Seg+1]
			d, f := segDist(e, a, b)
			if d < 12 || d > 75 || d >= bestD {
				return
			}
			q := a.Lerp(b, f)
			dir := q.Sub(e).Norm()
			if dir.Dot(t) < math.Cos(50*math.Pi/180) || math.Abs(dir.Dot(b.Sub(a).Norm())) > 0.75 {
				return
			}
			s := lerp(o.S[sr.Seg], o.S[sr.Seg+1], f)
			if s < 25 || s > o.Length()-25 || pl.nearJunction(o.Index, s, 28) {
				return
			}
			if math.Abs(pl.tg.at(q)-pl.tg.at(e)) > r.spec.MaxGrade*0.8*d {
				return
			}
			bestD, best, bestQ = d, Junction{Road: o.Index, S: s}, q
		})
		if best.Road < 0 {
			continue
		}
		// quadratic Bézier e → q leaving along t
		ctrl := e.Add(t.Scale(bestD * 0.5))
		n := max(2, int(math.Ceil(bestD/growStep)))
		var ext []Vec2
		ok := true
		for k := 1; k <= n; k++ {
			u := float64(k) / float64(n)
			p := e.Scale((1 - u) * (1 - u)).Add(ctrl.Scale(2 * u * (1 - u))).Add(bestQ.Scale(u * u))
			if k < n && pl.roadWithinExcept(p, 11, r.Index, best.Road) {
				ok = false
				break
			}
			ext = append(ext, p)
		}
		if !ok {
			continue
		}
		r.Pts = append(r.Pts, ext...)
		r.S = cumulative(r.Pts)
		r.End, r.CulDeSac = best, false
		for i := len(r.Pts) - len(ext); i < len(r.Pts); i++ {
			pl.segs.insert(segRef{int32(r.Index), int32(i - 1)}, r.Pts[i-1], r.Pts[i], 1)
		}
	}
}

// roadWithinExcept reports whether a road other than a or b passes within d of p.
func (pl *planner) roadWithinExcept(p Vec2, d float64, a, b int) bool {
	found := false
	pl.segs.query(Vec2{p.X - d, p.Z - d}, Vec2{p.X + d, p.Z + d}, func(sr segRef) {
		if found || int(sr.Road) == a || int(sr.Road) == b {
			return
		}
		rd := pl.roads[sr.Road]
		if dd, _ := segDist(p, rd.Pts[sr.Seg], rd.Pts[sr.Seg+1]); dd < d {
			found = true
		}
	})
	return found
}
