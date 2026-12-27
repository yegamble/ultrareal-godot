package settle

import (
	"fmt"
	"math"
)

type regionalCrossing struct {
	road    int
	station float64
	a, b    Vec2
}

// regionalCrossings reserves the same parent-road stations for dropped
// kerbs and furniture clearance. Match pop.buildGraph's 4 m sampling
// and nearest mouth stations. Legacy plans use their original kerbs.
func (pl *planner) regionalCrossings() []regionalCrossing {
	if pl.region == nil {
		return nil
	}
	var crossings []regionalCrossing
	for _, child := range pl.roads {
		j := child.Start
		if j.Road < 0 {
			continue
		}
		r := pl.roads[j.Road]
		n := math.Ceil(r.Length() / 4)
		off := r.HalfAsphalt() + r.Verge() + r.Sidewalk()/2
		mouth := child.HalfCorridor() + 2.5
		for _, s := range [2]float64{j.S - mouth, j.S + mouth} {
			i := math.Round(clamp(s/r.Length(), 0, 1) * n)
			station := r.Length() * i / n
			q, t, _ := r.At(station)
			w := t.Perp().Scale(off)
			a, b := q.Sub(w), q.Add(w)
			if pl.Surface(a.X, a.Z) == SurfaceSidewalk && pl.Surface(b.X, b.Z) == SurfaceSidewalk {
				crossings = append(crossings, regionalCrossing{r.Index, station, a, b})
			}
		}
	}
	return crossings
}

// clearCrossings runs after normal verge placement on regional plans.
func (pl *planner) clearCrossings() error {
	crossings := pl.regionalCrossings()
	blocks := func(q Vec2) bool {
		for _, line := range crossings {
			// Player radius 0.30 m + largest post radius 0.15 m,
			// with 0.15 m for steering and collision margins.
			if d, _ := segDist(q, line.a, line.b); d < 0.60 {
				return true
			}
		}
		return false
	}
	for i := range pl.features {
		f := &pl.features[i]
		q := Vec2{f.Pos[0], f.Pos[2]}
		if !blocks(q) {
			continue
		}
		r := pl.roads[f.Road]
		s, _ := r.project(q)
		at, t, _ := r.At(s)
		sideOffset := q.Sub(at).Dot(t.Perp())
		// Keep the same side, verge offset and feature slot. Try moving
		// away from the junction first, in the normal placement increments.
		moved := false
		for _, ds := range [...]float64{-3.5, 3.5, -7, 7, -10.5, 10.5} {
			if s+ds < 3 || s+ds > r.Length()-3 {
				continue
			}
			p, t, _ := r.At(s + ds)
			candidate := p.Add(t.Perp().Scale(sideOffset))
			if blocks(candidate) || !pl.clearOfAccess(candidate, r.Index) || !pl.freePost(candidate) {
				continue
			}
			f.Pos = [3]float64{candidate.X, pl.groundY(candidate), candidate.Z}
			f.Yaw = yawFacing(p.Sub(candidate))
			moved = true
			break
		}
		if !moved {
			return fmt.Errorf("road %d: no clear verge for crossing post at %v", r.Index, q)
		}
	}
	return nil
}

func (pl *planner) freePost(at Vec2) bool {
	for _, f := range pl.features {
		if at.Dist(Vec2{f.Pos[0], f.Pos[2]}) < 1 {
			return false
		}
	}
	return true
}
