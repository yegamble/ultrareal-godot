package settle

import (
	"container/heap"
	"math"
	"sort"

	"ultrareal/core/world"
)

// Road is one street: a centreline polyline with a graded height profile.
type Road struct {
	ID     world.EntityID `json:"id"`
	Index  int            `json:"index"`
	Class  RoadClass      `json:"class"`
	Level  int            `json:"level"`  // 0 entry collector, 1.. branches
	Parent int            `json:"parent"` // road it branches from, -1 for the entry
	Pts    []Vec2         `json:"pts"`    // centreline, ≈3 m spacing
	S      []float64      `json:"s"`      // cumulative arc length at Pts
	H      []float64      `json:"h"`      // graded centreline height at Pts
	Start  Junction       `json:"start"`
	End    Junction       `json:"end"`
	// CulDeSac roads end in a turning circle of radius BulbR (carriageway).
	CulDeSac bool    `json:"cul_de_sac"`
	BulbR    float64 `json:"bulb_r"`
	Name     string  `json:"name"`

	spec roadSpec
}

// CarriagewayWidth is the asphalt width of the road (m).
func (r *Road) CarriagewayWidth() float64 { return float64(r.spec.Lanes) * r.spec.LaneW }

// Junction connects a road end to another road at arc length S on it.
// Road is -1 for a free end.
type Junction struct {
	Road int     `json:"road"`
	S    float64 `json:"s"`
}

// Length returns the centreline length.
func (r *Road) Length() float64 { return r.S[len(r.S)-1] }

// HalfAsphalt returns the half width of the carriageway.
func (r *Road) HalfAsphalt() float64 { return r.spec.HalfAsphalt() }

// HalfCorridor returns the half width of the road reserve (to the property line).
func (r *Road) HalfCorridor() float64 { return r.spec.HalfCorridor() }

// Verge and Sidewalk widths.
func (r *Road) Verge() float64    { return r.spec.Verge }
func (r *Road) Sidewalk() float64 { return r.spec.Sidewalk }

// MaxGrade returns the design grade limit of the road.
func (r *Road) MaxGrade() float64 { return r.spec.MaxGrade }

// At returns the centreline point, unit tangent and graded height at arc length s.
func (r *Road) At(s float64) (p, t Vec2, h float64) {
	p, t, i, f := r.frame(s)
	return p, t, lerp(r.H[i-1], r.H[i], f)
}

// frame returns the centreline point and unit tangent at arc length s, plus
// the segment end index i and fraction f within segment i-1..i.
func (r *Road) frame(s float64) (p, t Vec2, i int, f float64) {
	n := len(r.S)
	s = clamp(s, 0, r.S[n-1])
	i = sort.SearchFloat64s(r.S, s)
	i = max(1, min(n-1, i))
	a, b := r.Pts[i-1], r.Pts[i]
	if ds := r.S[i] - r.S[i-1]; ds > 0 {
		f = (s - r.S[i-1]) / ds
	}
	return a.Lerp(b, f), b.Sub(a).Norm(), i, f
}

// project returns the arc length of the point on r closest to p and its distance.
func (r *Road) project(p Vec2) (s, d float64) {
	d = math.Inf(1)
	for i := 1; i < len(r.Pts); i++ {
		dd, t := segDist(p, r.Pts[i-1], r.Pts[i])
		if dd < d {
			d, s = dd, lerp(r.S[i-1], r.S[i], t)
		}
	}
	return s, d
}

func cumulative(pts []Vec2) []float64 {
	s := make([]float64, len(pts))
	for i := 1; i < len(pts); i++ {
		s[i] = s[i-1] + pts[i].Dist(pts[i-1])
	}
	return s
}

// segRef addresses segment Seg (Pts[Seg]..Pts[Seg+1]) of road Road.
type segRef struct{ Road, Seg int32 }

// segGrid is a uniform spatial hash of road segments. Lists keep insertion
// order, so queries are deterministic.
type segGrid struct {
	x0, z0, cell float64
	n            int
	cells        [][]segRef
}

func newSegGrid(half, cell float64) *segGrid {
	n := int(math.Ceil(2*half/cell)) + 1
	return &segGrid{x0: -half, z0: -half, cell: cell, n: n, cells: make([][]segRef, n*n)}
}

func (g *segGrid) rangeOf(minP, maxP Vec2) (i0, j0, i1, j1 int) {
	f := func(v, o float64) int { return max(0, min(g.n-1, int(math.Floor((v-o)/g.cell)))) }
	return f(minP.X, g.x0), f(minP.Z, g.z0), f(maxP.X, g.x0), f(maxP.Z, g.z0)
}

func (g *segGrid) insert(ref segRef, a, b Vec2, pad float64) {
	i0, j0, i1, j1 := g.rangeOf(Vec2{math.Min(a.X, b.X) - pad, math.Min(a.Z, b.Z) - pad}, Vec2{math.Max(a.X, b.X) + pad, math.Max(a.Z, b.Z) + pad})
	for j := j0; j <= j1; j++ {
		for i := i0; i <= i1; i++ {
			g.cells[j*g.n+i] = append(g.cells[j*g.n+i], ref)
		}
	}
}

// query calls fn for every segment registered in cells overlapping the
// box; a segment may be reported more than once.
func (g *segGrid) query(minP, maxP Vec2, fn func(segRef)) {
	i0, j0, i1, j1 := g.rangeOf(minP, maxP)
	for j := j0; j <= j1; j++ {
		for i := i0; i <= i1; i++ {
			for _, r := range g.cells[j*g.n+i] {
				fn(r)
			}
		}
	}
}

// ---------------------------------------------------------------------------
// Entry collector: least-cost path from the world edge to the site.

type astarItem struct {
	node int
	f    float64
}
type astarHeap []astarItem

func (h astarHeap) Len() int { return len(h) }
func (h astarHeap) Less(i, j int) bool {
	if h[i].f != h[j].f {
		return h[i].f < h[j].f
	}
	return h[i].node < h[j].node
}
func (h astarHeap) Swap(i, j int) { h[i], h[j] = h[j], h[i] }
func (h *astarHeap) Push(x any)   { *h = append(*h, x.(astarItem)) }
func (h *astarHeap) Pop() any     { o := *h; x := o[len(o)-1]; *h = o[:len(o)-1]; return x }

// entryPath finds a grade-aware least-cost path on the terrain grid from
// start to goal: cost = length·(1 + 25·grade²), grades above 14 % and water
// forbidden, slight noise so the road is not a geometric straight line.
func (pl *planner) entryPath(start, goal Vec2) []Vec2 {
	g := pl.tg
	n := g.n
	idx := func(p Vec2) int {
		i := int(math.Round((p.X - g.x0) / g.cell))
		j := int(math.Round((p.Z - g.z0) / g.cell))
		return max(0, min(n-1, j))*n + max(0, min(n-1, i))
	}
	pos := func(k int) Vec2 { return Vec2{g.x0 + float64(k%n)*g.cell, g.z0 + float64(k/n)*g.cell} }
	s, t := idx(start), idx(goal)
	gScore := make([]float64, n*n)
	from := make([]int32, n*n)
	for i := range gScore {
		gScore[i] = math.Inf(1)
		from[i] = -1
	}
	gScore[s] = 0
	h := &astarHeap{{s, 0}}
	moves := [][2]int{{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {1, -1}, {-1, 1}, {-1, -1},
		{2, 1}, {2, -1}, {-2, 1}, {-2, -1}, {1, 2}, {1, -2}, {-1, 2}, {-1, -2}}
	goalP := pos(t)
	for h.Len() > 0 {
		it := heap.Pop(h).(astarItem)
		k := it.node
		if k == t {
			break
		}
		if it.f > gScore[k]+goalP.Dist(pos(k))+1e-9 {
			continue
		}
		ki, kj := k%n, k/n
		pk := pos(k)
		for _, m := range moves {
			i2, j2 := ki+m[0], kj+m[1]
			if i2 < 0 || j2 < 0 || i2 >= n || j2 >= n {
				continue
			}
			k2 := j2*n + i2
			p2 := pos(k2)
			if pl.isWater(p2) {
				continue
			}
			d := pk.Dist(p2)
			grade := math.Abs(g.h[k2]-g.h[k]) / d
			if grade > 0.14 {
				continue
			}
			noise := 0.9*valueNoise(pl.seed^0xa5a5, p2.X/140, p2.Z/140) + 0.3*valueNoise(pl.seed^0x5a5a, p2.X/45, p2.Z/45)
			c := gScore[k] + d*(1+25*grade*grade+noise)
			if c < gScore[k2] {
				gScore[k2] = c
				from[k2] = int32(k)
				heap.Push(h, astarItem{k2, c + goalP.Dist(p2)})
			}
		}
	}
	if from[t] < 0 && s != t {
		return []Vec2{start, goal} // unreachable on the grid: straight line, graded by the profile
	}
	var path []Vec2
	for k := t; k >= 0; k = int(from[k]) {
		path = append(path, pos(k))
		if k == s {
			break
		}
	}
	for i, j := 0, len(path)-1; i < j; i, j = i+1, j-1 {
		path[i], path[j] = path[j], path[i]
	}
	path[0] = start
	return smoothPolyline(path, 4, 30)
}

// smoothPolyline resamples at step metres and relaxes interior points
// (Laplacian, endpoints fixed) to remove grid artefacts.
func smoothPolyline(pts []Vec2, step float64, iters int) []Vec2 {
	pts = resample(pts, step)
	for range iters {
		next := make([]Vec2, len(pts))
		copy(next, pts)
		for i := 1; i < len(pts)-1; i++ {
			m := pts[i-1].Add(pts[i+1]).Scale(0.5)
			next[i] = pts[i].Lerp(m, 0.5)
		}
		pts = next
	}
	return resample(pts, step)
}

// resample returns points at (approximately) uniform spacing along pts,
// keeping both endpoints.
func resample(pts []Vec2, step float64) []Vec2 {
	if len(pts) < 2 {
		return pts
	}
	s := cumulative(pts)
	L := s[len(s)-1]
	k := max(1, int(math.Round(L/step)))
	out := make([]Vec2, 0, k+1)
	j := 1
	for i := 0; i <= k; i++ {
		t := L * float64(i) / float64(k)
		for j < len(s)-1 && s[j] < t {
			j++
		}
		ds := s[j] - s[j-1]
		f := 0.0
		if ds > 0 {
			f = (t - s[j-1]) / ds
		}
		out = append(out, pts[j-1].Lerp(pts[j], clamp(f, 0, 1)))
	}
	out[0], out[len(out)-1] = pts[0], pts[len(pts)-1]
	return out
}

// catmullRom resamples pts with a centripetal-ish Catmull-Rom spline through
// the original points (endpoints kept) at the given spacing.
func catmullRom(pts []Vec2, step float64) []Vec2 {
	if len(pts) < 3 {
		return resample(pts, step)
	}
	var dense []Vec2
	for i := 0; i < len(pts)-1; i++ {
		p0 := pts[max(0, i-1)]
		p1, p2 := pts[i], pts[i+1]
		p3 := pts[min(len(pts)-1, i+2)]
		const sub = 4
		for k := range sub {
			t := float64(k) / sub
			t2, t3 := t*t, t*t*t
			x := 0.5 * (2*p1.X + (-p0.X+p2.X)*t + (2*p0.X-5*p1.X+4*p2.X-p3.X)*t2 + (-p0.X+3*p1.X-3*p2.X+p3.X)*t3)
			z := 0.5 * (2*p1.Z + (-p0.Z+p2.Z)*t + (2*p0.Z-5*p1.Z+4*p2.Z-p3.Z)*t2 + (-p0.Z+3*p1.Z-3*p2.Z+p3.Z)*t3)
			dense = append(dense, Vec2{x, z})
		}
	}
	dense = append(dense, pts[len(pts)-1])
	return resample(dense, step)
}

// ---------------------------------------------------------------------------
// Street growth.

type stopReason uint8

const (
	stopLength stopReason = iota
	stopBoundary
	stopSteep
	stopBlocked
	stopConnected
)

const (
	growStep     = 6.0
	minTurnRad   = 35.0 // m: minimum centreline radius while growing
	snapDist     = 16.0
	minStreetLen = 45.0
)

// grow extends a street from start along dir, steering by the terrain
// tensor field (contour lines or fall lines, whichever is closer to the
// current heading, stronger on steeper ground), a low-frequency meander
// field, a turning-radius limit and the grade limit. It stops at the site
// boundary, on unbuildable ground, when it would run parallel to another
// street too closely, or by connecting to another street (T-junction).
func (pl *planner) grow(start, dir Vec2, own, parent int, spec roadSpec, maxLen float64, inSite bool) ([]Vec2, Junction, stopReason) {
	p, d := start, dir.Norm()
	pts := []Vec2{start}
	end := Junction{Road: -1}
	maxTurn := growStep / minTurnRad
	length := 0.0
	parallelClear := pl.p.lotDepthMin*1.6 + 2*spec.HalfCorridor()
	for length < maxLen {
		g := pl.tg.grad(p)
		slope := g.Len()
		fd := d
		if slope > 1e-4 {
			c, gn := g.Perp().Norm(), g.Norm()
			best := c
			for _, cand := range [3]Vec2{c.Scale(-1), gn, gn.Scale(-1)} {
				if cand.Dot(d) > best.Dot(d) {
					best = cand
				}
			}
			a := 0.55 * smoothstep(0.02, 0.09, slope)
			fd = d.Scale(1 - a).Add(best.Scale(a)).Norm()
		}
		meander := (valueNoise(pl.seed^uint64(own+1)*0x9e37, p.X/90, p.Z/90) - 0.5) * 0.5
		fd = fd.Rotate(meander)
		ang := math.Atan2(d.Cross(fd), d.Dot(fd))
		nd := d.Rotate(clamp(ang, -maxTurn, maxTurn))
		// Respect the grade limit by turning toward the contour.
		if math.Abs(g.Dot(nd)) > spec.MaxGrade*0.85 {
			ok := false
			for k := 1; k <= 8 && !ok; k++ {
				for _, sgn := range [2]float64{1, -1} {
					cand := nd.Rotate(sgn * float64(k) * 0.06)
					if math.Abs(g.Dot(cand)) <= spec.MaxGrade*0.85 && cand.Dot(d) > math.Cos(2.2*maxTurn) {
						nd, ok = cand, true
						break
					}
				}
			}
			if !ok {
				return pts, end, stopSteep
			}
		}
		np := p.Add(nd.Scale(growStep))
		if !pl.buildable(np, 25) || (inSite && !pl.inSite(np, 1)) {
			return pts, end, stopBoundary
		}
		// Crossing another street: end on it.
		hit := Junction{Road: -1}
		hitT := math.Inf(1)
		var hitP Vec2
		lo, hi := Vec2{math.Min(p.X, np.X) - snapDist, math.Min(p.Z, np.Z) - snapDist}, Vec2{math.Max(p.X, np.X) + snapDist, math.Max(p.Z, np.Z) + snapDist}
		nearD, nearRoad := math.Inf(1), -1
		var nearP, nearT Vec2
		pl.segs.query(lo, hi, func(sr segRef) {
			r := int(sr.Road)
			if r == own || (r == parent && length < 30) {
				return
			}
			rd := pl.roads[r]
			a, b := rd.Pts[sr.Seg], rd.Pts[sr.Seg+1]
			if s, t, ok := segIntersect(p, np, a, b); ok && s < hitT {
				hitT, hit, hitP = s, Junction{Road: r, S: lerp(rd.S[sr.Seg], rd.S[sr.Seg+1], t)}, a.Lerp(b, t)
			}
			if dd, t := segDist(np, a, b); dd < nearD || (dd == nearD && r < nearRoad) {
				nearD, nearRoad, nearP, nearT = dd, r, a.Lerp(b, t), b.Sub(a).Norm()
			}
		})
		if hit.Road >= 0 {
			if length+growStep*hitT < 25 {
				return pts, end, stopBlocked
			}
			pts = append(pts, hitP)
			return pts, hit, stopConnected
		}
		if nearRoad >= 0 && nearD < snapDist && length > 25 {
			if math.Abs(nd.Dot(nearT)) < 0.7 {
				pts = append(pts, nearP)
				rd := pl.roads[nearRoad]
				s, _ := rd.project(nearP)
				return pts, Junction{Road: nearRoad, S: s}, stopConnected
			}
			return pts, end, stopBlocked
		}
		if length > 20 && pl.tooCloseParallel(np, nd, own, parent, parallelClear) {
			return pts, end, stopBlocked
		}
		p, d = np, nd
		pts = append(pts, p)
		length += growStep
	}
	return pts, end, stopLength
}

// tooCloseParallel reports whether p (heading d) runs alongside another
// street closer than clear, which would leave no room for lots between them.
func (pl *planner) tooCloseParallel(p, d Vec2, own, parent int, clear float64) bool {
	found := false
	pl.segs.query(Vec2{p.X - clear, p.Z - clear}, Vec2{p.X + clear, p.Z + clear}, func(sr segRef) {
		r := int(sr.Road)
		if found || r == own {
			return
		}
		rd := pl.roads[r]
		a, b := rd.Pts[sr.Seg], rd.Pts[sr.Seg+1]
		if dd, _ := segDist(p, a, b); dd < clear && math.Abs(d.Dot(b.Sub(a).Norm())) > 0.8 {
			found = r != parent || dd < clear*0.6
		}
	})
	return found
}

// addRoad registers a road (geometry during growth; finalized later).
func (pl *planner) addRoad(r *Road) {
	r.Index = len(pl.roads)
	pl.roads = append(pl.roads, r)
	r.S = cumulative(r.Pts)
	for i := 1; i < len(r.Pts); i++ {
		pl.segs.insert(segRef{int32(r.Index), int32(i - 1)}, r.Pts[i-1], r.Pts[i], 1)
	}
}

// layoutRoads builds the road hierarchy: an entry collector from the world
// edge through the site (with a spine continuing across it), then local
// streets branching alternately left and right at block spacing, each level
// branching again (roughly parallel to its grandparent) so that streets meet
// and form loops; unconnected ends become cul-de-sacs.
func (pl *planner) layoutRoads() {
	rng := newRand(derive(pl.seed, domRoad, 0))
	c := pl.center
	// Entry from the nearest world edge.
	type edge struct {
		p Vec2
		d float64
	}
	h := pl.p.half - 1
	off := rng.Range(-0.3, 0.3) * pl.radius
	edges := []edge{
		{Vec2{-h, clamp(c.Z+off, -h, h)}, c.X + h},
		{Vec2{h, clamp(c.Z+off, -h, h)}, h - c.X},
		{Vec2{clamp(c.X+off, -h, h), -h}, c.Z + h},
		{Vec2{clamp(c.X+off, -h, h), h}, h - c.Z},
	}
	best := 0
	for i, e := range edges {
		if e.d < edges[best].d-1e-9 {
			best = i
		}
	}
	entry := pl.entryPath(edges[best].p, c)
	spec := specOf(Collector)
	dir := entry[len(entry)-1].Sub(entry[max(0, len(entry)-4)]).Norm()
	collector := &Road{Class: Collector, Level: 0, Parent: -1, Start: Junction{Road: -1}, spec: spec}
	collector.Pts = entry
	pl.addRoad(collector)
	// Spine: grow on across the site (registered as part of the collector).
	// If the ground straight ahead blocks it (steep or wet right past the
	// centre), the spine turns: the longest of a few deterministic headings
	// wins, so a single bad slope does not leave the site with one street.
	var (
		spine []Vec2
		end   Junction
		why   stopReason
	)
	for _, turn := range [...]float64{0, 0.5, -0.5, 1, -1, 1.5, -1.5} {
		s, e, w := pl.grow(c, dir.Rotate(turn), 0, -1, spec, pl.radius*2.2, true)
		if len(s) > len(spine) {
			spine, end, why = s, e, w
		}
		if float64(len(spine)-1)*growStep >= pl.radius {
			break
		}
	}
	pl.roads = pl.roads[:0]
	pl.segs = newSegGrid(pl.p.half, 32)
	collector.Pts = append(entry, spine[1:]...)
	collector.End = end
	collector.CulDeSac = why != stopConnected && len(spine) > 2
	pl.addRoad(collector)

	// Branches, breadth first.
	blockSpacing := 2*(pl.p.lotDepthMin+pl.p.lotDepthMax)/2 + 2*specOf(Local).HalfCorridor() + 6
	for qi := 0; qi < len(pl.roads) && len(pl.roads) < 64; qi++ {
		par := pl.roads[qi]
		if par.Level >= 3 {
			continue
		}
		L := par.Length()
		brng := newRand(derive(pl.seed, domRoad, int64(qi)+1))
		for _, side := range [2]float64{1, -1} {
			s := 25 + brng.Range(0, 0.3)*blockSpacing
			if side < 0 {
				s += blockSpacing / 2
			}
			for ; s < L-30; s += blockSpacing * brng.Range(0.9, 1.15) {
				p, t, _, _ := par.frame(s)
				if !pl.inSite(p, 0.95) || pl.nearJunction(qi, s, 30) {
					continue
				}
				d := t.Perp().Scale(side).Rotate(brng.Range(-0.2, 0.2))
				probe := p.Add(d.Scale(45))
				if !pl.buildable(probe, 30) || !pl.inSite(probe, 1) || pl.roadWithin(probe, 38, qi) {
					continue
				}
				child := &Road{Class: Local, Level: par.Level + 1, Parent: qi, Start: Junction{Road: qi, S: s}, spec: specOf(Local)}
				own := len(pl.roads)
				pts, end, why := pl.grow(p, d, own, qi, child.spec, 420, true)
				l := float64(len(pts)-1) * growStep
				if why != stopConnected && l < minStreetLen {
					continue
				}
				child.Pts, child.End = pts, end
				child.CulDeSac = why != stopConnected
				pl.addRoad(child)
			}
		}
	}
}

// nearJunction reports whether arc length s on road r is within dist of a
// junction of another road on it (or of its own ends).
func (pl *planner) nearJunction(r int, s, dist float64) bool {
	for _, o := range pl.roads {
		if o.Start.Road == r && math.Abs(o.Start.S-s) < dist {
			return true
		}
		if o.End.Road == r && math.Abs(o.End.S-s) < dist {
			return true
		}
	}
	return false
}

// roadWithin reports whether any road other than except passes within d of p.
func (pl *planner) roadWithin(p Vec2, d float64, except int) bool {
	found := false
	pl.segs.query(Vec2{p.X - d, p.Z - d}, Vec2{p.X + d, p.Z + d}, func(sr segRef) {
		if found || int(sr.Road) == except {
			return
		}
		rd := pl.roads[sr.Road]
		if dd, _ := segDist(p, rd.Pts[sr.Seg], rd.Pts[sr.Seg+1]); dd < d {
			found = true
		}
	})
	return found
}

// finalizeRoads smooths every centreline, re-attaches junctions, trims
// cul-de-sacs that would collide, computes grade-limited height profiles and
// rebuilds the segment index.
func (pl *planner) finalizeRoads() {
	for _, r := range pl.roads {
		r.Pts = catmullRom(r.Pts, 3)
		r.S = cumulative(r.Pts)
	}
	for _, r := range pl.roads {
		if r.Start.Road >= 0 {
			par := pl.roads[r.Start.Road]
			s, _ := par.project(r.Pts[0])
			r.Start.S = s
			p, _, _, _ := par.frame(s)
			r.Pts[0] = p
		}
		if r.End.Road >= 0 {
			o := pl.roads[r.End.Road]
			s, _ := o.project(r.Pts[len(r.Pts)-1])
			r.End.S = s
			p, _, _, _ := o.frame(s)
			r.Pts[len(r.Pts)-1] = p
		}
		r.S = cumulative(r.Pts)
	}
	pl.segs = newSegGrid(pl.p.half, 32)
	for _, r := range pl.roads {
		for i := 1; i < len(r.Pts); i++ {
			pl.segs.insert(segRef{int32(r.Index), int32(i - 1)}, r.Pts[i-1], r.Pts[i], 1)
		}
	}
	for _, r := range pl.roads {
		if r.CulDeSac {
			r.BulbR = 9
			pl.trimBulb(r)
		}
	}
	// Profiles in dependency order: a road is graded after the roads its
	// ends are pinned to. A loop junction that would close a dependency
	// cycle is dropped (the street becomes a cul-de-sac).
	done := make([]bool, len(pl.roads))
	for remaining := len(pl.roads); remaining > 0; {
		progress := false
		for _, r := range pl.roads {
			if done[r.Index] || (r.Start.Road >= 0 && !done[r.Start.Road]) || (r.End.Road >= 0 && !done[r.End.Road]) {
				continue
			}
			pl.profile(r)
			done[r.Index], progress = true, true
			remaining--
		}
		if !progress {
			for _, r := range pl.roads {
				if !done[r.Index] && r.End.Road >= 0 && !done[r.End.Road] {
					r.End = Junction{Road: -1}
					r.CulDeSac, r.BulbR = true, 9
					pl.trimBulb(r)
					break
				}
			}
		}
	}
	pl.segs = newSegGrid(pl.p.half, 32)
	for _, r := range pl.roads {
		for i := 1; i < len(r.Pts); i++ {
			pl.segs.insert(segRef{int32(r.Index), int32(i - 1)}, r.Pts[i-1], r.Pts[i], 1)
		}
		r.ID = world.EntityID(derive(pl.seed, domRoadID, int64(r.Index))) &^ world.RuntimeIDBit
		r.Name = streetName(pl.seed, r.Index, r.Class)
	}
}

// trimBulb shortens a cul-de-sac until its turning circle keeps clear of
// every other street.
func (pl *planner) trimBulb(r *Road) {
	need := r.BulbR + r.spec.Verge + r.spec.Sidewalk + 0.3
	// Never trim away the part of r that other streets join: their junction
	// would end up off the road.
	keep := 0.0
	for _, o := range pl.roads {
		if o.Start.Road == r.Index {
			keep = math.Max(keep, o.Start.S+o.HalfCorridor()+need)
		}
		if o.End.Road == r.Index {
			keep = math.Max(keep, o.End.S+o.HalfCorridor()+need)
		}
	}
	for len(r.Pts) > 6 && r.S[len(r.S)-2] >= keep {
		e := r.Pts[len(r.Pts)-1]
		clear := true
		pl.segs.query(Vec2{e.X - 40, e.Z - 40}, Vec2{e.X + 40, e.Z + 40}, func(sr segRef) {
			if int(sr.Road) == r.Index {
				return
			}
			o := pl.roads[sr.Road]
			if int(sr.Seg)+1 >= len(o.Pts) {
				return // segment trimmed off an earlier cul-de-sac (grid not rebuilt yet)
			}
			if dd, _ := segDist(e, o.Pts[sr.Seg], o.Pts[sr.Seg+1]); dd < need+o.HalfCorridor()+2 {
				clear = false
			}
		})
		if clear {
			return
		}
		r.Pts = r.Pts[:len(r.Pts)-1]
		r.S = r.S[:len(r.S)-1]
	}
}

// profile computes the graded centreline height: base terrain smoothed over
// ±15 m, held level where the road meets another (so the junction sits on
// the other road's surface), then clamped so |dh/ds| never exceeds the
// grade limit (forward and backward passes). If both ends are pinned and the
// limit cannot be met, the far junction is dropped and the street becomes a
// cul-de-sac.
func (pl *planner) profile(r *Road) {
	for attempt := 0; ; attempt++ {
		n := len(r.Pts)
		raw := make([]float64, n)
		for i, p := range r.Pts {
			raw[i] = pl.tg.at(p)
		}
		h := make([]float64, n)
		for i := range n {
			var sum, w float64
			for j := max(0, i-5); j <= min(n-1, i+5); j++ {
				sum += raw[j]
				w++
			}
			h[i] = sum / w
		}
		fixed := make([]bool, n)
		L := r.S[n-1]
		if r.Start.Road >= 0 {
			par := pl.roads[r.Start.Road]
			_, _, hs := par.At(r.Start.S)
			hold := par.HalfCorridor() + 2
			for i := range n {
				if r.S[i] <= hold {
					h[i], fixed[i] = hs, true
				}
			}
		}
		if r.End.Road >= 0 {
			o := pl.roads[r.End.Road]
			_, _, he := o.At(r.End.S)
			hold := o.HalfCorridor() + 2
			for i := range n {
				if L-r.S[i] <= hold && !fixed[i] {
					h[i], fixed[i] = he, true
				}
			}
		}
		g := r.spec.MaxGrade
		for i := 1; i < n; i++ {
			if !fixed[i] {
				ds := r.S[i] - r.S[i-1]
				h[i] = clamp(h[i], h[i-1]-g*ds, h[i-1]+g*ds)
			}
		}
		for i := n - 2; i >= 0; i-- {
			if !fixed[i] {
				ds := r.S[i+1] - r.S[i]
				h[i] = clamp(h[i], h[i+1]-g*ds, h[i+1]+g*ds)
			}
		}
		ok := true
		for i := 1; i < n; i++ {
			if math.Abs(h[i]-h[i-1]) > g*(r.S[i]-r.S[i-1])+1e-9 {
				ok = false
				break
			}
		}
		r.H = h
		if ok || attempt > 0 || r.End.Road < 0 {
			return
		}
		// Infeasible between two pinned ends: become a cul-de-sac.
		cut := max(6, n*2/3)
		r.Pts, r.S = r.Pts[:cut], r.S[:cut]
		r.End = Junction{Road: -1}
		r.CulDeSac, r.BulbR = true, 9
		pl.trimBulb(r)
	}
}

var streetStems = []string{"Oak", "Maple", "Cedar", "Birch", "Willow", "Aspen", "Elm", "Hawthorn",
	"Juniper", "Linden", "Alder", "Rowan", "Hazel", "Laurel", "Spruce", "Chestnut", "Poplar", "Holly",
	"Meadow", "Ridge", "Brook", "Hill", "Fern", "Heather", "Orchard", "Sparrow", "Finch", "Heron"}
var streetKinds = []string{"Street", "Lane", "Drive", "Way", "Avenue", "Road", "Close", "Court", "Crescent"}

func streetName(seed uint64, i int, c RoadClass) string {
	r := newRand(derive(seed, domRoadID, int64(i), 1))
	stem := streetStems[r.Intn(len(streetStems))]
	if c == Collector {
		return stem + " Road"
	}
	return stem + " " + streetKinds[r.Intn(len(streetKinds))]
}
