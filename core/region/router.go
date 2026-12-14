package region

import (
	"context"
	"fmt"
	"math"
	"slices"

	"ultrareal/core/terrain"
)

const (
	routeStep = 8
	routeSide = width/routeStep + 1
	routeCap  = 8_000_000
)

// ErrNoRoute permits retrying another set of entrances. ErrBudget ends the
// whole planning attempt, including all remaining entrance combinations.
const (
	ErrNoRoute SelectionError = "no viable regional corridor"
	ErrBudget  SelectionError = "regional search budget exhausted"
)

// Point is a vertex on the 8 m corridor lattice in world metres.
type Point struct{ X, Z int }

// Network contains raw paths, before merging, junctions and final grading.
// Entry runs from the world edge to an entrance. Links use ascending
// entrance indices and are sorted by the pair of indices. TreeCostMM adds
// construction and forecast travel costs, excluding the outside approach.
type Network struct {
	Entry       []Point
	Links       [2][]Point
	EntryCostMM int64
	LinkCostMM  [2]int64
	TreeCostMM  int64
}

// Router holds one terrain survey and search budget for one plan. Use it
// sequentially across all alternatives. Results own their point arrays.
type Router struct {
	g            *terrain.Generator
	nodes        []routeNode
	open         frontier
	used         int
	search       uint32
	reserve      reserveSamples
	pairs        map[[2]int]corridorResult
	cachedPoints int
}

// Expansions returns the cumulative number of vertices popped by A*.
func (r *Router) Expansions() int { return r.used }

// NewRouter refines the bounded region's natural terrain on an 8 m lattice.
func NewRouter(ctx context.Context, g *terrain.Generator) (*Router, error) {
	if g == nil || g.Config().SizeM != width || g.Config().PlanetRadiusM != 0 {
		return nil, fmt.Errorf("region: corridors: %w", ErrUnsupported)
	}
	if err := ctx.Err(); err != nil {
		return nil, fmt.Errorf("region: before corridors: %w", err)
	}
	// Process strips so a second full sized array of terrain samples
	// does not live alongside the search labels.
	const rows = 32
	buf := make([]terrain.Sample, rows*routeSide)
	r := &Router{g: g, nodes: make([]routeNode, routeSide*routeSide)}
	for row := 0; row < routeSide; row += rows {
		rect := terrain.Rect{X0: -width / 2, Z0: float64(row*routeStep - width/2), Step: routeStep, NX: routeSide, NZ: min(rows, routeSide-row)}
		samples, err := g.SampleRect(ctx, rect, buf)
		if err != nil {
			return nil, fmt.Errorf("region: corridor row %d: %w", row, err)
		}
		for j, s := range samples {
			i := row*routeSide + j
			if !(math.Abs(s.Height) <= 16000) {
				return nil, fmt.Errorf("region: %w: height at %+v", ErrInvalidGrid, vertex(i))
			}
			n := &r.nodes[i]
			n.index, n.height, n.wet = i, s.Height, g.Wet(s)
			if n.wet {
				r.markBank(i)
			}
		}
	}
	if err := ctx.Err(); err != nil {
		return nil, fmt.Errorf("region: after corridors: %w", err)
	}
	return r, nil
}

// A wet grid point within 24 m of an eight-neighbour segment is within
// 24 m of at least one endpoint. For a diagonal the only additional
// projection is its midpoint, at a multiple of 8/sqrt(2) from the sample.
func (r *Router) markBank(i int) {
	const reach = 24 / routeStep
	x, z := i%routeSide, i/routeSide
	for j := max(0, z-reach); j <= min(routeSide-1, z+reach); j++ {
		for k := max(0, x-reach); k <= min(routeSide-1, x+reach); k++ {
			if (k-x)*(k-x)+(j-z)*(j-z) <= reach*reach {
				r.nodes[j*routeSide+k].bank = true
			}
		}
	}
}

func vertex(i int) Point {
	return Point{X: i%routeSide*routeStep - width/2, Z: i/routeSide*routeStep - width/2}
}

func (p Point) index() int {
	if p.X < -width/2 || p.X > width/2 || p.Z < -width/2 || p.Z > width/2 ||
		p.X%routeStep != 0 || p.Z%routeStep != 0 {
		return -1
	}
	return (p.Z+width/2)/routeStep*routeSide + (p.X+width/2)/routeStep
}

// Raw returns ungraded height and wetness. ok is false outside the
// bounded survey or for positions between lattice points.
func (r *Router) Raw(p Point) (height float64, wet, ok bool) {
	i := p.index()
	if i < 0 || i >= len(r.nodes) {
		return 0, false, false
	}
	return r.nodes[i].height, r.nodes[i].wet, true
}

// Connect chooses the cheapest two-link tree for coast, fields and hills,
// then finds the cheapest perpendicular outside approach to any entrance.
func (r *Router) Connect(ctx context.Context, entrances [3]Point) (Network, error) {
	if err := ctx.Err(); err != nil {
		return Network{}, fmt.Errorf("region: connect: %w", err)
	}
	if r == nil || len(r.nodes) != routeSide*routeSide {
		return Network{}, fmt.Errorf("region: connect: %w", ErrUnsupported)
	}
	if r.used >= routeCap {
		return Network{}, fmt.Errorf("region: connect: %w", ErrBudget)
	}
	var site [3]int
	for i, p := range entrances {
		id := p.index()
		if id < 0 || boundary(id) || r.nodes[id].wet || slices.Contains(site[:i], id) {
			return Network{}, fmt.Errorf("region: %w: entrance %d at %+v", ErrNoRoute, i, p)
		}
		site[i] = id
	}
	var paths [3][]Point
	var costs [3]int64
	for k, pair := range [3][2]int{{0, 1}, {0, 2}, {1, 2}} {
		a, b := pair[0], pair[1]
		path, cost, err := r.link(ctx, site[a], site[b])
		if err != nil {
			return Network{}, fmt.Errorf("region: link %d-%d: %w", a, b, err)
		}
		paths[k], costs[k] = path, cost
	}
	entry, entryCost, err := r.corridor(ctx, -1, site[:])
	if err != nil {
		return Network{}, fmt.Errorf("region: outside approach: %w", err)
	}
	i, j, weight := bestTree(costs)
	return Network{
		Entry: entry, EntryCostMM: entryCost, TreeCostMM: weight,
		Links: [2][]Point{slices.Clone(paths[i]), slices.Clone(paths[j])}, LinkCostMM: [2]int64{costs[i], costs[j]},
	}, nil
}

type corridorResult struct {
	path []Point
	cost int64
}

// Different triples and entrance combinations frequently share two
// endpoints. Cache by ordered pair to preserve directional tie breaking.
// Limit the cache to the 64 attempts' three pairs and 1 MiB of vertices.
func (r *Router) link(ctx context.Context, start, goal int) ([]Point, int64, error) {
	key := [2]int{start, goal}
	if hit, ok := r.pairs[key]; ok {
		return hit.path, hit.cost, nil
	}
	path, cost, err := r.corridor(ctx, start, []int{goal})
	if err == nil && len(r.pairs) < 64*3 && r.cachedPoints+cap(path) <= 65536 {
		if r.pairs == nil {
			r.pairs = make(map[[2]int]corridorResult)
		}
		r.pairs[key] = corridorResult{path, cost}
		r.cachedPoints += cap(path)
	}
	return path, cost, err
}

// Edge keys are coast-fields, coast-hills and fields-hills in that order.
// Count each link once for construction. Both directions use it, plus an
// extra load toward the coast. The omitted pair travels over both links.
func bestTree(costs [3]int64) (int, int, int64) {
	load := [3]int64{3, 3, 2}
	a, b, best := 0, 0, int64(math.MaxInt64)
	for i := 0; i < 2; i++ {
		for j := i + 1; j < 3; j++ {
			via := load[3-i-j]
			total := costs[i]*(1+load[i]+via) + costs[j]*(1+load[j]+via)
			if total < best {
				a, b, best = i, j, total
			}
		}
	}
	return a, b, best
}
