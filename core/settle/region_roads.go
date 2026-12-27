package settle

import (
	"context"
	"fmt"
	"math"
	"slices"

	"ultrareal/core/region"
	"ultrareal/core/seed"
	"ultrareal/core/terrain"
)

func pointXZ(p region.Point) Vec2 { return Vec2{float64(p.X), float64(p.Z)} }

// collectors unions the three routes before smoothing. Degree-two vertices
// remain inside their road unless they are a site gate. All shared segments
// are emitted once, always in order away from the portal.
func (pl *planner) collectors(ctx context.Context, g *terrain.Generator, gates [3]region.Point, net region.Network) error {
	adj := make(map[region.Point][]region.Point)
	edges := 0
	for i, path := range [3][]region.Point{net.Entry, net.Links[0], net.Links[1]} {
		if len(path) < 2 {
			return fmt.Errorf("empty corridor %d", i)
		}
		a, b := slices.Index(gates[:], path[0]), slices.Index(gates[:], path[len(path)-1])
		if b < 0 || a == b || i != 0 && a < 0 {
			return fmt.Errorf("unknown corridor endpoints %d", i)
		}
		if i > 0 {
			pl.region.Links[i-1] = [2]region.Role{pl.region.Sites[a].Role, pl.region.Sites[b].Role}
		}
		for j, p := range path[1:] {
			q := path[j]
			if p == q || p.X%8 != 0 || p.Z%8 != 0 || q.X%8 != 0 || q.Z%8 != 0 || math.Abs(float64(p.X-q.X)) > 8 || math.Abs(float64(p.Z-q.Z)) > 8 {
				return fmt.Errorf("invalid 8 m corridor %d step %v to %v", i, q, p)
			}
			if !slices.Contains(adj[p], q) {
				adj[p] = append(adj[p], q)
				adj[q] = append(adj[q], p)
				edges++
			}
		}
	}
	root := net.Entry[0]
	start, step := pointXZ(root), pointXZ(net.Entry[1]).Sub(pointXZ(root))
	if len(adj[root]) != 1 || max(math.Abs(start.X), math.Abs(start.Z)) != pl.p.half || start.Dot(step) != -8*pl.p.half || step.Len() != 8 || step.X*step.Z != 0 {
		return fmt.Errorf("invalid entry at %v", root)
	}
	type branch struct {
		from, to region.Point
		parent   int
	}
	queue := []branch{{root, net.Entry[1], -1}}
	seen := map[region.Point]bool{root: true}
	for head := 0; head < len(queue); head++ {
		if err := ctx.Err(); err != nil {
			return err
		}
		if len(pl.roads) >= 96-3 {
			return fmt.Errorf("regional road limit")
		}
		b := queue[head]
		pts := []Vec2{pointXZ(b.from)}
		prev, at := b.from, b.to
		for {
			if seen[at] {
				return fmt.Errorf("cycle at %v", at)
			}
			seen[at] = true
			pts = append(pts, pointXZ(at))
			if len(adj[at]) != 2 || slices.Contains(gates[:], at) {
				break
			}
			next := adj[at][0]
			if next == prev {
				next = adj[at][1]
			}
			prev, at = at, next
		}
		if len(adj[at]) == 1 && !slices.Contains(gates[:], at) {
			return fmt.Errorf("disconnected end %v", at)
		}
		if b.parent < 0 {
			// Keep the portal perpendicular through its first 8 m.
			pts = append(resample(pts[:2], 3), smoothPolyline(pts[1:], 3, 20)[1:]...)
		} else {
			pts = smoothPolyline(pts, 3, 20)
		}
		r := &Road{Class: Collector, spec: specOf(Collector), Parent: b.parent, Start: Junction{Road: b.parent}, End: Junction{Road: -1}, Pts: pts, S: cumulative(pts)}
		if b.parent >= 0 {
			par := pl.roads[b.parent]
			r.Start.S = par.Length()
			r.Level = par.Level + 1
		}
		r.ID = seed.ID(pl.seed, seed.Roads, int64(pl.region.ID), int64(Collector), int64(b.from.X), int64(b.from.Z), int64(at.X), int64(at.Z))
		r.Name = streetName(uint64(r.ID), 0, r.Class)
		if err := pl.regionProfile(ctx, g, r); err != nil {
			return fmt.Errorf("collector %v to %v: %w", b.from, at, err)
		}
		pl.addRoad(r)
		for _, next := range adj[at] {
			if next != prev {
				queue = append(queue, branch{at, next, r.Index})
			}
		}
	}
	if len(seen) != len(adj) || edges != len(seen)-1 {
		return fmt.Errorf("disconnected regional tree")
	}
	for _, q := range gates {
		if !seen[q] {
			return fmt.Errorf("unreached site %v", q)
		}
	}
	return nil
}

// regionProfile projects a smoothed profile into the feasible intervals.
// The backward pass reserves enough climbing distance to reach each later
// sample and the exact pinned end. The forward pass never drops a pin.
func (pl *planner) regionProfile(ctx context.Context, g *terrain.Generator, r *Road) error {
	n := len(r.Pts)
	xs, zs := make([]float64, n), make([]float64, n)
	for i, q := range r.Pts {
		xs[i], zs[i] = q.X, q.Z
	}
	v, err := g.SamplePoints(ctx, xs, zs, make([]terrain.Sample, n))
	if err != nil {
		return err
	}
	lo, hi := make([]float64, n), make([]float64, n)
	// Keep a 15 cm margin at vertices for between-sample cut and fill.
	const allowance = 1.85
	for i, p := range v {
		lo[i], hi[i] = p.Height-allowance, p.Height+allowance
	}
	for i := range n {
		if r.Start.Road >= 0 && r.S[i] <= 8 {
			par := pl.roads[r.Start.Road]
			h := par.H[len(par.H)-1]
			lo[i], hi[i] = max(lo[i], h), min(hi[i], h)
		}
		if r.Length()-r.S[i] <= 8 {
			h := v[n-1].Height
			lo[i], hi[i] = max(lo[i], h), min(hi[i], h)
		}
	}
	const eps = 1e-8
	for i := n - 2; i >= 0; i-- {
		dh := (r.MaxGrade() - eps) * (r.S[i+1] - r.S[i])
		lo[i], hi[i] = max(lo[i], lo[i+1]-dh), min(hi[i], hi[i+1]+dh)
	}
	r.H = make([]float64, n)
	for i := range n {
		if i > 0 {
			dh := (r.MaxGrade() - eps) * (r.S[i] - r.S[i-1])
			lo[i], hi[i] = max(lo[i], r.H[i-1]-dh), min(hi[i], r.H[i-1]+dh)
		}
		if lo[i] > hi[i]+eps {
			return fmt.Errorf("infeasible %.0f%% profile at %v: minimum height %.3f m exceeds maximum %.3f m", r.MaxGrade()*100, r.Pts[i], lo[i], hi[i])
		}
		window := v[max(0, i-5):min(n, i+6)]
		var h float64
		for _, s := range window {
			h += s.Height
		}
		r.H[i] = clamp(h/float64(len(window)), lo[i], hi[i])
	}
	return nil
}
