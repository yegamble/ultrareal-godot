package pop

import (
	"cmp"
	"math"
	"slices"
	"sync"

	"ultrareal/core/settle"
)

// EdgeKind classifies walkway edges.
type EdgeKind uint8

const (
	EdgeSidewalk EdgeKind = iota // along a sidewalk
	EdgeCrossing                 // crosses a carriageway (only at junctions)
	EdgePath                     // front path, park path (lawn / paving)
)

// Walkway dimensions.
const (
	nodeSpacing   = 4.0  // sidewalk node spacing along a road
	doorOutside   = 0.7  // door node distance in front of an exterior door
	sampleStep    = 0.2  // segment validation step
	maxStrip      = 0.6  // longest run of natural ground a walkway may cross (the grass strip behind the sidewalk)
	maxMouthGap   = 30.0 // longest sidewalk gap bridged by a crossing
	danglingReach = 12.0 // reach when joining sidewalk ends to other sidewalks
	footprintPad  = 0.3  // clearance kept from building footprints
)

// Graph is the pedestrian walkway network of a settlement. Nodes are world
// positions on walkable ground; edges are straight segments that stay on
// sidewalks, lawns and paths (crossings may cross a carriageway). It is
// immutable after construction and safe for concurrent use.
type Graph struct {
	pos   []vec3
	start []int32 // CSR offsets (len n+1)
	to    []int32
	elen  []float64
	ekind []EdgeKind

	// Door is the outdoor node in front of each building's entrance (index =
	// plan building index), -1 if the building has none.
	door []int32
	// curb is the sidewalk node each door path joins (displaced residents
	// gather there), -1 if none.
	curb []int32
	// Portal is where the entry road leaves the settlement: people going
	// off the map walk there and vanish (and come back from there).
	portal int32
	parks  []parkSpot
	// turns are sidewalk nodes used as turnaround points of leisure walks.
	turns []int32

	sidewalkNodes int
	// main marks the nodes of the kept connected component (the one with
	// the portal, or the largest); routes only use these.
	main []bool

	pathMu sync.RWMutex
	paths  map[uint64]*path
	search sync.Pool
}

// parkSpot is a place to sit or stand in a park.
type parkSpot struct {
	node    int32   // outdoor node next to the spot
	pos     vec3    // where the person sits / stands
	heading float64 // facing
	sit     bool
}

// path is a node sequence with cumulative lengths.
type path struct {
	nodes []int32
	cum   []float64
}

// gbuilder accumulates nodes and undirected edges.
type gbuilder struct {
	plan   *settle.Plan
	ground func(x, z float64) float64
	bix    *buildingIndex
	pos    []vec3
	line   []int32 // polyline id per node (-1 for special nodes)
	edges  map[[2]int32]EdgeKind
	grid   map[[2]int32][]int32 // sidewalk nodes by 8 m cell (built by indexSidewalks)
	nside  int
}

const nodeCell = 8.0

func cellOf(x, z float64) [2]int32 {
	return [2]int32{int32(math.Floor(x / nodeCell)), int32(math.Floor(z / nodeCell))}
}

// indexSidewalks buckets the first n nodes (the sidewalk nodes).
func (b *gbuilder) indexSidewalks(n int) {
	b.nside = n
	b.grid = map[[2]int32][]int32{}
	for v := range int32(n) {
		k := cellOf(b.pos[v][0], b.pos[v][2])
		b.grid[k] = append(b.grid[k], v)
	}
}

// near calls fn for every sidewalk node within reach of p (any order).
func (b *gbuilder) near(p vec3, reach float64, fn func(v int32, d float64)) {
	lo, hi := cellOf(p[0]-reach, p[2]-reach), cellOf(p[0]+reach, p[2]+reach)
	for cx := lo[0]; cx <= hi[0]; cx++ {
		for cz := lo[1]; cz <= hi[1]; cz++ {
			for _, v := range b.grid[[2]int32{cx, cz}] {
				if d := p.distXZ(b.pos[v]); d <= reach {
					fn(v, d)
				}
			}
		}
	}
}

func (b *gbuilder) node(x, z float64, line int32) int32 {
	b.pos = append(b.pos, vec3{x, b.ground(x, z), z})
	b.line = append(b.line, line)
	return int32(len(b.pos) - 1)
}

func (b *gbuilder) edge(u, v int32, k EdgeKind) {
	if u == v {
		return
	}
	if u > v {
		u, v = v, u
	}
	if old, ok := b.edges[[2]int32{u, v}]; ok && old <= k {
		return
	}
	b.edges[[2]int32{u, v}] = k
}

// walkable reports whether a person may stand at (x, z): sidewalk,
// driveway or lawn of a lot / verge / park, and clear of buildings.
func (b *gbuilder) walkable(x, z float64) bool {
	s := b.plan.Surface(x, z)
	return (s == settle.SurfaceSidewalk || s == settle.SurfaceYard) && !b.bix.inside(x, z, footprintPad)
}

// clear reports whether the straight segment a-b stays walkable. With
// crossing, carriageway samples are allowed too; the second result tells
// whether any sample lay on a carriageway.
func (b *gbuilder) clear(a, c vec3, crossing bool) (ok, asphalt bool) {
	// Check the pieces the edge will be split into (see subdivide), each
	// exactly as it will be walked and tested.
	pts := pieces(a, c)
	for i := 1; i < len(pts); i++ {
		ok, asph := segmentWalkable(b.plan, b.bix, pts[i-1], pts[i], crossing)
		asphalt = asphalt || asph
		if !ok {
			return false, asphalt
		}
	}
	return true, asphalt
}

// pieces returns the end points of the pieces an edge from a to c is
// split into (at most maxEdge long).
func pieces(a, c vec3) []vec3 {
	n := max(1, int(math.Ceil(a.distXZ(c)/maxEdge)))
	pts := make([]vec3, n+1)
	for i := range pts {
		pts[i] = a.lerp(c, float64(i)/float64(n))
	}
	pts[0], pts[n] = a, c
	return pts
}

// segmentWalkable checks a straight walk from a to c every sampleStep:
// never inside a building footprint (+footprintPad), on sidewalk / lawn /
// paving, natural ground only in runs of at most maxStrip (the strip
// between sidewalk and property line), carriageway only when crossing.
func segmentWalkable(plan *settle.Plan, bix *buildingIndex, a, c vec3, crossing bool) (ok, asphalt bool) {
	d := a.distXZ(c)
	n := max(1, int(math.Ceil(d/sampleStep)))
	step := d / float64(n)
	run := 0.0
	for i := 0; i <= n; i++ {
		t := float64(i) / float64(n)
		x, z := a[0]+(c[0]-a[0])*t, a[2]+(c[2]-a[2])*t
		if bix.inside(x, z, footprintPad) {
			return false, asphalt
		}
		switch plan.Surface(x, z) {
		case settle.SurfaceSidewalk, settle.SurfaceYard:
			run = 0
		case settle.SurfaceAsphalt:
			run = 0
			if !crossing {
				return false, true
			}
			asphalt = true
		default:
			run += step
			if run > maxStrip {
				return false, asphalt
			}
		}
	}
	return true, asphalt
}

// sidewalkOffset is the distance of the sidewalk centre line from the road
// centre line.
func sidewalkOffset(r *settle.Road) float64 { return r.HalfAsphalt() + r.Verge() + r.Sidewalk()/2 }

// buildGraph builds the walkway graph of plan. ground returns the final
// (graded) ground height at a position.
func buildGraph(plan *settle.Plan, ground func(x, z float64) float64, bix *buildingIndex) *Graph {
	b := &gbuilder{plan: plan, ground: ground, bix: bix, edges: map[[2]int32]EdgeKind{}}
	roads := plan.Roads()
	regional := plan.Region() != nil
	// side[r][0|1] = node per sample (-1 invalid), samples at arc lengths sOf[r].
	type sideLine struct {
		s     []float64
		nodes [2][]int32
	}
	lines := make([]sideLine, len(roads))
	lineID := int32(0)
	for ri, r := range roads {
		L := r.Length()
		n := max(1, int(math.Ceil(L/nodeSpacing)))
		off := sidewalkOffset(r)
		sl := sideLine{s: make([]float64, n+1)}
		for si, side := range [2]float64{1, -1} {
			sl.nodes[si] = make([]int32, n+1)
			for i := 0; i <= n; i++ {
				s := L * float64(i) / float64(n)
				sl.s[i] = s
				p, t, _ := r.At(s)
				q := p.Add(t.Perp().Scale(side * off))
				// Regional sidewalk nodes double as exact JSON route anchors.
				// Quantize before checking the surface or computing edge lengths.
				if regional {
					q.X = math.Round(q.X*1000) / 1000
					q.Z = math.Round(q.Z*1000) / 1000
				}
				sl.nodes[si][i] = -1
				if b.plan.Surface(q.X, q.Z) == settle.SurfaceSidewalk && b.walkable(q.X, q.Z) {
					sl.nodes[si][i] = b.node(q.X, q.Z, lineID)
				}
			}
			lineID++
		}
		lines[ri] = sl
	}
	// Edges along each side; gaps (junction mouths) bridged by crossings.
	for _, sl := range lines {
		for si := range sl.nodes {
			nodes := sl.nodes[si]
			last := -1
			for i, u := range nodes {
				if u < 0 {
					continue
				}
				if last >= 0 {
					v := nodes[last]
					gap := sl.s[i] - sl.s[last]
					if ok, _ := b.clear(b.pos[v], b.pos[u], false); ok {
						b.edge(v, u, EdgeSidewalk)
					} else if gap <= maxMouthGap {
						if ok, asph := b.clear(b.pos[v], b.pos[u], true); ok && asph {
							b.edge(v, u, EdgeCrossing)
						}
					}
				}
				last = i
			}
		}
	}
	// Turning-circle rings.
	for _, r := range roads {
		if !r.CulDeSac {
			continue
		}
		c := r.Pts[len(r.Pts)-1]
		rr := r.BulbR + r.Verge() + r.Sidewalk()/2
		n := max(8, int(math.Ceil(2*math.Pi*rr/nodeSpacing)))
		ring := make([]int32, n)
		for i := range ring {
			a := 2 * math.Pi * float64(i) / float64(n)
			x, z := c.X+rr*math.Cos(a), c.Z+rr*math.Sin(a)
			ring[i] = -1
			if b.plan.Surface(x, z) == settle.SurfaceSidewalk && b.walkable(x, z) {
				ring[i] = b.node(x, z, lineID)
			}
		}
		for i := range ring {
			u, v := ring[i], ring[(i+1)%n]
			if u >= 0 && v >= 0 {
				if ok, _ := b.clear(b.pos[u], b.pos[v], false); ok {
					b.edge(u, v, EdgeSidewalk)
				}
			}
		}
		lineID++
	}
	// Crossings of the parent road beside every junction.
	for _, r := range roads {
		for _, j := range [2]settle.Junction{r.Start, r.End} {
			if j.Road < 0 {
				continue
			}
			pl := lines[j.Road]
			mouth := r.HalfCorridor() + 2.5
			for _, s := range [2]float64{j.S - mouth, j.S + mouth} {
				i := nearestSample(pl.s, s)
				u, v := pl.nodes[0][i], pl.nodes[1][i]
				if u < 0 || v < 0 {
					continue
				}
				if ok, asph := b.clear(b.pos[u], b.pos[v], true); ok && asph {
					b.edge(u, v, EdgeCrossing)
				}
			}
		}
	}
	nSidewalk := len(b.pos)
	b.indexSidewalks(nSidewalk)
	b.joinDangling(nSidewalk)

	g := &Graph{portal: -1}
	g.sidewalkNodes = nSidewalk
	// Portal on the entry road where it reaches the settlement.
	g.portal = b.portalNode(lines[0].s, lines[0].nodes, roads)
	// Doors and front paths.
	blds := plan.Buildings()
	g.door = make([]int32, len(blds))
	g.curb = make([]int32, len(blds))
	for bi, bl := range blds {
		g.door[bi], g.curb[bi] = -1, -1
		e, ok := entranceOf(bl)
		if !ok {
			continue
		}
		p := localToWorld(bl.Origin, bl.Yaw, e.outside[0], 0, e.outside[2])
		d := b.node(p[0], p[2], -1)
		if c := b.connect(d, nSidewalk, 45); c >= 0 {
			g.door[bi], g.curb[bi] = d, c
		} else if c := b.aroundHouse(d, bl, nSidewalk); c >= 0 {
			g.door[bi], g.curb[bi] = d, c
		}
	}
	// Parks: benches (or the lot centre) joined to the sidewalk.
	for _, l := range plan.Lots() {
		if l.Zone != settle.ZonePark {
			continue
		}
		spots := 0
		for _, pr := range plan.Props() {
			if pr.Kind != settle.PropBench || !l.Box.Contains(settle.Vec2{X: pr.Pos[0], Z: pr.Pos[2]}, 0) {
				continue
			}
			yaw := 2 * math.Atan2(float64(pr.Rot[1]), float64(pr.Rot[3])) // rotation about Y
			fx, fz := math.Sin(yaw), math.Cos(yaw)
			// Stand in front of whichever side of the bench is walkable.
			for _, sgn := range [2]float64{1, -1} {
				x, z := pr.Pos[0]+sgn*0.9*fx, pr.Pos[2]+sgn*0.9*fz
				if !b.walkable(x, z) {
					continue
				}
				n := b.node(x, z, -1)
				if b.connect(n, nSidewalk, 60) < 0 {
					continue
				}
				h := math.Atan2(sgn*fx, sgn*fz) // sit facing the side the person came from
				g.parks = append(g.parks, parkSpot{node: n, pos: vec3{pr.Pos[0], b.ground(pr.Pos[0], pr.Pos[2]) + 0.45, pr.Pos[2]},
					heading: h, sit: true})
				spots++
				break
			}
		}
		if spots == 0 && b.walkable(l.Box.C.X, l.Box.C.Z) {
			n := b.node(l.Box.C.X, l.Box.C.Z, -1)
			if b.connect(n, nSidewalk, 60) >= 0 {
				g.parks = append(g.parks, parkSpot{node: n, pos: b.pos[n], heading: 0})
			}
		}
	}
	b.subdivide()
	// Keep only the component holding the portal (or the largest one):
	// everything a resident can reach is connected.
	g.finish(b)
	return g
}

func wrapAngle(a float64) float64 {
	a = math.Mod(a+math.Pi, 2*math.Pi)
	if a < 0 {
		a += 2 * math.Pi
	}
	return a - math.Pi
}

func nearestSample(s []float64, x float64) int {
	i, _ := slices.BinarySearch(s, x)
	if i >= len(s) {
		return len(s) - 1
	}
	if i > 0 && x-s[i-1] < s[i]-x {
		return i - 1
	}
	return i
}

// maxEdge is the longest edge after subdivision: heights are interpolated
// linearly between nodes, so long edges over graded ground (pads, kerbs,
// cut and fill) are split to follow it.
const maxEdge = 1.5

// subdivide splits every edge longer than maxEdge into equal pieces with
// intermediate nodes on the ground.
func (b *gbuilder) subdivide() {
	keys := make([][2]int32, 0, len(b.edges))
	for e := range b.edges {
		keys = append(keys, e)
	}
	slices.SortFunc(keys, func(a, c [2]int32) int { return cmp.Or(cmp.Compare(a[0], c[0]), cmp.Compare(a[1], c[1])) })
	for _, e := range keys {
		u, v := e[0], e[1]
		k := b.edges[e]
		// Edges were validated piece by piece (clear); re-check as a
		// safety net: a sidewalk piece clipping a carriageway becomes a
		// crossing, an invalid edge is dropped.
		pts := pieces(b.pos[u], b.pos[v])
		n := len(pts) - 1
		for i := 1; i <= n && k != EdgeCrossing; i++ {
			if ok, _ := b.clear(pts[i-1], pts[i], false); !ok {
				k = EdgeCrossing
			}
		}
		if k == EdgeCrossing {
			for i := 1; i <= n; i++ {
				if ok, _ := b.clear(pts[i-1], pts[i], true); !ok {
					k = 255
					break
				}
			}
		}
		delete(b.edges, e)
		if k == 255 {
			continue
		}
		prev := u
		for i := 1; i < n; i++ {
			w := b.node(pts[i][0], pts[i][2], -1)
			b.edges[[2]int32{min(prev, w), max(prev, w)}] = k
			prev = w
		}
		b.edges[[2]int32{min(prev, v), max(prev, v)}] = k
	}
}

// joinDangling connects sidewalk polyline ends (degree <= 1) to the nearest
// node of another polyline (branch sidewalks meet the parent's, turning
// circle rings meet their road's sidewalks).
func (b *gbuilder) joinDangling(n int) {
	deg := make([]int, n)
	for e := range b.edges {
		if int(e[0]) < n && int(e[1]) < n {
			deg[e[0]]++
			deg[e[1]]++
		}
	}
	type cand struct {
		v int32
		d float64
	}
	var cs []cand
	for u := range int32(n) {
		if deg[u] > 1 {
			continue
		}
		cs = cs[:0]
		b.near(b.pos[u], danglingReach, func(v int32, d float64) {
			if b.line[v] != b.line[u] {
				cs = append(cs, cand{v, d})
			}
		})
		slices.SortFunc(cs, func(a, c cand) int { return cmp.Or(cmp.Compare(a.d, c.d), cmp.Compare(a.v, c.v)) })
		for _, c := range cs {
			if ok, _ := b.clear(b.pos[u], b.pos[c.v], false); ok {
				b.edge(u, c.v, EdgeSidewalk)
				break
			}
		}
	}
}

// connect joins special node d to the nearest sidewalk node (index < n)
// within reach reachable by a straight walkable segment; it returns that
// node or -1.
func (b *gbuilder) connect(d int32, n int, reach float64) int32 {
	type cand struct {
		v int32
		d float64
	}
	var cs []cand
	b.near(b.pos[d], reach, func(v int32, dd float64) {
		if int(v) < n {
			cs = append(cs, cand{v, dd})
		}
	})
	slices.SortFunc(cs, func(a, c cand) int { return cmp.Or(cmp.Compare(a.d, c.d), cmp.Compare(a.v, c.v)) })
	for i, c := range cs {
		if i >= 24 {
			break
		}
		if ok, _ := b.clear(b.pos[d], b.pos[c.v], false); ok {
			b.edge(d, c.v, EdgePath)
			return c.v
		}
	}
	return -1
}

// aroundHouse connects door node d of building bl, whose straight path to
// the street is blocked by the house itself, through waypoints just off
// the corners of the house's bounding box; it returns the sidewalk node
// reached or -1.
func (b *gbuilder) aroundHouse(d int32, bl *settle.Building, n int) int32 {
	const off = 1.2
	var corners []int32
	for _, c := range [4][2]float64{{-1, -1}, {1, -1}, {1, 1}, {-1, 1}} {
		p := localToWorld(bl.Origin, bl.Yaw, c[0]*(bl.HalfW+off), 0, c[1]*(bl.HalfD+off))
		if b.walkable(p[0], p[2]) {
			corners = append(corners, b.node(p[0], p[2], -1))
		}
	}
	// Corner-to-corner and door-to-corner edges.
	reach := map[int32]bool{d: true}
	for range 3 {
		for _, u := range append([]int32{d}, corners...) {
			if !reach[u] {
				continue
			}
			for _, v := range corners {
				if reach[v] {
					continue
				}
				if ok, _ := b.clear(b.pos[u], b.pos[v], false); ok {
					b.edge(u, v, EdgePath)
					reach[v] = true
				}
			}
		}
	}
	best, bestD := int32(-1), math.Inf(1)
	for _, v := range corners {
		if !reach[v] {
			continue
		}
		if c := b.connect(v, n, 45); c >= 0 {
			if dd := b.pos[v].distXZ(b.pos[c]); dd < bestD {
				best, bestD = c, dd
			}
		}
	}
	return best
}

// portalNode picks the sidewalk node of the entry road (road 0) where it
// reaches the built-up area: 40 m before its first junction or lot, on the
// side that is connected, and adds a crossing there.
func (b *gbuilder) portalNode(s []float64, nodes [2][]int32, roads []*settle.Road) int32 {
	if len(roads) == 0 {
		return -1
	}
	first := roads[0].Length()
	for _, r := range roads[1:] {
		for _, j := range [2]settle.Junction{r.Start, r.End} {
			if j.Road == 0 {
				first = math.Min(first, j.S)
			}
		}
	}
	for _, l := range b.plan.Lots() {
		if l.Road == 0 {
			first = math.Min(first, l.S0)
		}
	}
	// The free end of the entry road is its start when it starts at the
	// world edge (Start.Road < 0); otherwise measure from the other end.
	target := math.Max(2, first-40)
	i := nearestSample(s, target)
	// Walk toward the settlement until both sides have a node.
	for ; i < len(s); i++ {
		u, v := nodes[0][i], nodes[1][i]
		if u >= 0 && v >= 0 {
			if ok, asph := b.clear(b.pos[u], b.pos[v], true); ok && asph {
				b.edge(u, v, EdgeCrossing)
			}
			return u
		}
		if u >= 0 {
			return u
		}
		if v >= 0 {
			return v
		}
	}
	return -1
}

// finish keeps the connected component containing the portal (or the
// largest one), drops door / park / turn references outside it and builds
// the CSR arrays.
func (g *Graph) finish(b *gbuilder) {
	n := len(b.pos)
	adj := make([][]int32, n)
	keys := make([][2]int32, 0, len(b.edges))
	for e := range b.edges {
		keys = append(keys, e)
	}
	slices.SortFunc(keys, func(a, c [2]int32) int { return cmp.Or(cmp.Compare(a[0], c[0]), cmp.Compare(a[1], c[1])) })
	for _, e := range keys {
		adj[e[0]] = append(adj[e[0]], e[1])
		adj[e[1]] = append(adj[e[1]], e[0])
	}
	comp := make([]int32, n)
	for i := range comp {
		comp[i] = -1
	}
	var sizes []int
	stack := []int32{}
	for s := range int32(n) {
		if comp[s] >= 0 {
			continue
		}
		id := int32(len(sizes))
		size := 0
		comp[s] = id
		stack = append(stack[:0], s)
		for len(stack) > 0 {
			u := stack[len(stack)-1]
			stack = stack[:len(stack)-1]
			size++
			for _, v := range adj[u] {
				if comp[v] < 0 {
					comp[v] = id
					stack = append(stack, v)
				}
			}
		}
		sizes = append(sizes, size)
	}
	keep := int32(-1)
	if g.portal >= 0 && sizes[comp[g.portal]] > 1 {
		keep = comp[g.portal]
	} else {
		best := 0
		for id, sz := range sizes {
			if sz > best {
				best, keep = sz, int32(id)
			}
		}
		g.portal = -1
	}
	in := func(v int32) bool { return v >= 0 && keep >= 0 && comp[v] == keep }
	g.main = make([]bool, n)
	for v := range int32(n) {
		g.main[v] = in(v)
	}
	for i := range g.door {
		if !in(g.door[i]) {
			g.door[i], g.curb[i] = -1, -1
		}
	}
	parks := g.parks[:0]
	for _, p := range g.parks {
		if in(p.node) {
			parks = append(parks, p)
		}
	}
	g.parks = parks
	for v := int32(0); v < int32(g.sidewalkNodes); v++ {
		if in(v) && len(adj[v]) == 2 && v%5 == 0 {
			g.turns = append(g.turns, v)
		}
	}
	// CSR.
	g.pos = b.pos
	g.start = make([]int32, n+1)
	for u := range n {
		g.start[u+1] = g.start[u] + int32(len(adj[u]))
	}
	g.to = make([]int32, g.start[n])
	g.elen = make([]float64, g.start[n])
	g.ekind = make([]EdgeKind, g.start[n])
	for u := range n {
		k := g.start[u]
		for _, v := range adj[u] {
			g.to[k] = v
			g.elen[k] = b.pos[u].dist(b.pos[v])
			a, c := int32(u), v
			if a > c {
				a, c = c, a
			}
			g.ekind[k] = b.edges[[2]int32{a, c}]
			k++
		}
	}
	g.paths = map[uint64]*path{}
}

// NodeCount returns the number of nodes.
func (g *Graph) NodeCount() int { return len(g.pos) }

// EdgeCount returns the number of undirected edges.
func (g *Graph) EdgeCount() int { return len(g.to) / 2 }

// Node returns the world position of node i.
func (g *Graph) Node(i int32) [3]float64 { return g.pos[i] }

// Edges calls fn for every undirected edge once.
func (g *Graph) Edges(fn func(a, b int32, k EdgeKind)) {
	for u := int32(0); u < int32(len(g.pos)); u++ {
		for k := g.start[u]; k < g.start[u+1]; k++ {
			if v := g.to[k]; u < v {
				fn(u, v, g.ekind[k])
			}
		}
	}
}

// Portal returns the off-map portal node (-1 if the settlement has none).
func (g *Graph) Portal() int32 { return g.portal }

// Door returns the door node of plan building bi (-1 if not reachable).
func (g *Graph) Door(bi int) int32 { return g.door[bi] }

// ---------------------------------------------------------------- search

type searchState struct {
	g     []float64
	from  []int32
	stamp []uint32
	done  []uint32
	cur   uint32
	heap  []hitem
}

type hitem struct {
	f float64
	v int32
}

func (g *Graph) state() *searchState {
	if s, ok := g.search.Get().(*searchState); ok {
		return s
	}
	n := len(g.pos)
	return &searchState{g: make([]float64, n), from: make([]int32, n), stamp: make([]uint32, n), done: make([]uint32, n)}
}

// Path returns the shortest walkway path from node a to node b (nil if
// unreachable). Paths are cached; the result is shared and read-only. The
// result does not depend on the cache or on concurrent callers.
func (g *Graph) path(a, b int32) (*path, bool) {
	if a < 0 || b < 0 {
		return nil, false
	}
	lo, hi, rev := a, b, false
	if lo > hi {
		lo, hi, rev = b, a, true
	}
	key := uint64(lo)<<32 | uint64(hi)
	g.pathMu.RLock()
	p, ok := g.paths[key]
	g.pathMu.RUnlock()
	if !ok {
		p = g.astar(lo, hi)
		g.pathMu.Lock()
		if len(g.paths) > 1<<16 { // bound memory; results are recomputable
			clear(g.paths)
		}
		g.paths[key] = p
		g.pathMu.Unlock()
	}
	return p, rev
}

// astar runs A* (Euclidean heuristic, ties broken by node index, so the
// result is unique for a given graph).
func (g *Graph) astar(a, b int32) *path {
	if a == b {
		return &path{nodes: []int32{a}, cum: []float64{0}}
	}
	s := g.state()
	defer g.search.Put(s)
	s.cur++
	if s.cur == 0 {
		clear(s.stamp)
		clear(s.done)
		s.cur = 1
	}
	goal := g.pos[b]
	h := func(v int32) float64 { return g.pos[v].dist(goal) }
	s.heap = s.heap[:0]
	s.g[a], s.from[a], s.stamp[a] = 0, -1, s.cur
	s.push(hitem{h(a), a})
	for len(s.heap) > 0 {
		it := s.pop()
		u := it.v
		if s.done[u] == s.cur {
			continue
		}
		s.done[u] = s.cur
		if u == b {
			break
		}
		for k := g.start[u]; k < g.start[u+1]; k++ {
			v := g.to[k]
			if s.done[v] == s.cur {
				continue
			}
			ng := s.g[u] + g.elen[k]
			if s.stamp[v] != s.cur || ng < s.g[v] || (ng == s.g[v] && u < s.from[v]) {
				s.stamp[v], s.g[v], s.from[v] = s.cur, ng, u
				s.push(hitem{ng + h(v), v})
			}
		}
	}
	if s.done[b] != s.cur {
		return nil
	}
	var nodes []int32
	for v := b; v >= 0; v = s.from[v] {
		nodes = append(nodes, v)
	}
	slices.Reverse(nodes)
	cum := make([]float64, len(nodes))
	for i := 1; i < len(nodes); i++ {
		cum[i] = cum[i-1] + g.pos[nodes[i-1]].dist(g.pos[nodes[i]])
	}
	return &path{nodes: nodes, cum: cum}
}

func (s *searchState) less(i, j int) bool {
	a, b := s.heap[i], s.heap[j]
	return a.f < b.f || (a.f == b.f && a.v < b.v)
}

func (s *searchState) push(it hitem) {
	s.heap = append(s.heap, it)
	i := len(s.heap) - 1
	for i > 0 {
		p := (i - 1) / 2
		if !s.less(i, p) {
			break
		}
		s.heap[i], s.heap[p] = s.heap[p], s.heap[i]
		i = p
	}
}

func (s *searchState) pop() hitem {
	top := s.heap[0]
	n := len(s.heap) - 1
	s.heap[0] = s.heap[n]
	s.heap = s.heap[:n]
	i := 0
	for {
		l, r, m := 2*i+1, 2*i+2, i
		if l < n && s.less(l, m) {
			m = l
		}
		if r < n && s.less(r, m) {
			m = r
		}
		if m == i {
			break
		}
		s.heap[i], s.heap[m] = s.heap[m], s.heap[i]
		i = m
	}
	return top
}

// length returns the path length.
func (p *path) length() float64 { return p.cum[len(p.cum)-1] }

// at returns the position at arc length s along p (or along p reversed),
// the heading of travel and whether the heading is defined.
func (g *Graph) pathAt(p *path, rev bool, s float64) (vec3, float64, bool) {
	L := p.length()
	n := len(p.nodes)
	if n == 1 {
		return g.pos[p.nodes[0]], 0, false
	}
	if rev {
		s = L - s
	}
	s = math.Max(0, math.Min(L, s))
	i, _ := slices.BinarySearch(p.cum, s)
	i = max(1, min(n-1, i))
	a, c := g.pos[p.nodes[i-1]], g.pos[p.nodes[i]]
	t := 0.0
	if seg := p.cum[i] - p.cum[i-1]; seg > 0 {
		t = (s - p.cum[i-1]) / seg
	}
	pos := a.lerp(c, t)
	if rev {
		a, c = c, a
	}
	h, ok := heading(a, c)
	return pos, h, ok
}
