package region

import (
	"context"
	"errors"
	"math"
	"slices"
	"testing"

	"ultrareal/core/terrain"
)

// Artificial strip tests bypass erosion and fine road validation. All
// vertices start submerged except for the explicitly opened rectangle.
func routeStrip(a, b Point) *Router {
	r := &Router{nodes: make([]routeNode, routeSide*routeSide)}
	for i := range r.nodes {
		p := vertex(i)
		r.nodes[i] = routeNode{index: i, wet: p.X < a.X || p.X > b.X || p.Z < a.Z || p.Z > b.Z}
	}
	return r
}

func TestRouterCost(t *testing.T) {
	for _, tc := range []struct {
		rise       float64
		diag, bank bool
		want       int64
	}{
		{0, false, false, 8000}, {0, true, false, 11314},
		{0.8, false, false, 11200}, {-0.8, false, true, 27200},
		{0.96, false, false, 12608}, {0.961, false, false, 0},
		{1.358, true, false, 0},
	} {
		a, b := routeNode{height: tc.rise}, routeNode{bank: tc.bank}
		got, ok := charge(&a, &b, tc.diag)
		if got != tc.want || ok != (tc.want != 0) {
			t.Errorf("%+v: got %d, %v", tc, got, ok)
		}
	}
	r := routeStrip(Point{-32, -32}, Point{32, 32})
	r.markBank(Point{}.index())
	for _, p := range []Point{{-24, 0}, {0, 24}, {16, -16}, {24, 8}, {0, -32}} {
		if r.nodes[p.index()].bank != (p.X*p.X+p.Z*p.Z <= 24*24) {
			t.Errorf("incorrect bank risk at %v", p)
		}
	}
}

func TestRouterTrees(t *testing.T) {
	// Directed forecasts give 3+3 coastal trips and 2 inland.
	// With each pair cost 10 the coast-centred tree scores 20 for
	// construction, 60 for direct trips, and 40 via the coast.
	for _, tc := range []struct {
		cost [3]int64
		i, j int
		want int64
	}{
		{[3]int64{10, 10, 10}, 0, 1, 120},
		{[3]int64{10, 10, 7}, 0, 2, 112}, // tie against edges 1,2
		{[3]int64{21, 10, 7}, 1, 2, 112},
		{[3]int64{10, 10, 9}, 0, 1, 120}, // not the minimum construction cost
	} {
		i, j, got := bestTree(tc.cost)
		if i != tc.i || j != tc.j || got != tc.want {
			t.Errorf("%+v: got edges %d, %d for %d", tc, i, j, got)
		}
	}
}

func TestRouterObstacleAndTie(t *testing.T) {
	// A one-cell wet obstacle blocks both adjacent diagonals. Equal
	// paths around it resolve by row-major vertex index (north first).
	r := routeStrip(Point{-8, -8}, Point{8, 8})
	r.nodes[Point{}.index()].wet = true
	from, to := Point{-8, 0}, Point{8, 0}
	got, cost, err := r.shortest(t.Context(), from.index(), []int{to.index()})
	want := []Point{from, {-8, -8}, {0, -8}, {8, -8}, to}
	if err != nil || !slices.Equal(got, want) || cost != 32000 {
		t.Fatalf("wet detour %v at %d: %v", got, cost, err)
	}
	for _, z := range []int{-8, 8} {
		r.nodes[Point{0, z}.index()].height = 2
	}
	if _, _, err := r.shortest(t.Context(), from.index(), []int{to.index()}); !errors.Is(err, ErrNoRoute) {
		t.Fatalf("crossed slope barrier: %v", err)
	}
}

func TestRouterOutside(t *testing.T) {
	r := routeStrip(Point{-16, 2016}, Point{16, 2048})
	r.nodes[Point{0, 2048}.index()].wet = true
	goals := []int{Point{0, 2016}.index(), Point{0, 2032}.index()}
	got, cost, err := r.shortest(t.Context(), -1, goals)
	want := []Point{{-8, 2048}, {-8, 2040}, {0, 2032}}
	if err != nil || !slices.Equal(got, want) || cost != 19314 {
		t.Fatalf("outside search %v at %d: %v", got, cost, err)
	}
	for i := -16; i <= 16; i += 8 {
		r.nodes[Point{i, 2048}.index()].wet = true
	}
	if _, _, err := r.shortest(t.Context(), -1, goals); !errors.Is(err, ErrNoRoute) {
		t.Fatalf("entered through wet edge: %v", err)
	}
}

func TestRouterRejectAndCancel(t *testing.T) {
	if _, err := NewRouter(t.Context(), nil); !errors.Is(err, ErrUnsupported) {
		t.Fatalf("nil terrain: %v", err)
	}
	g := fixture(t, 7, terrain.Options{})
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if _, err := NewRouter(ctx, g); !errors.Is(err, context.Canceled) || g.RegionStats().Computed != 0 {
		t.Fatalf("cancel before sampling: %v", err)
	}
	r := routeStrip(Point{-128, -128}, Point{128, 128})
	sites := [3]Point{{-8, 0}, {0, 0}, {8, 0}}
	if _, err := r.Connect(ctx, sites); !errors.Is(err, context.Canceled) {
		t.Fatalf("cancel before search: %v", err)
	}
	for _, p := range []Point{{3, 0}, {0, 0}, {0, 2048}, {0, 2056}, {math.MaxInt, 0}, {0, 256}} {
		sites[0] = p
		if _, err := r.Connect(t.Context(), sites); !errors.Is(err, ErrNoRoute) {
			t.Errorf("invalid gate %+v: %v", p, err)
		}
	}
	sites[0] = Point{-8, 0}
	ctx, cancel = context.WithCancel(t.Context())
	defer cancel()
	if _, err := r.Connect(&cancelAfter{ctx, cancel, 3}, sites); !errors.Is(err, context.Canceled) {
		t.Fatalf("cancel during search: %v", err)
	}
	r.used = routeCap - 1
	for range 2 {
		got, err := r.Connect(t.Context(), sites)
		if !errors.Is(err, ErrBudget) || r.Expansions() != routeCap || got.Entry != nil || got.Links[0] != nil {
			t.Fatalf("budget reset or partial result: %d, %v", r.Expansions(), err)
		}
	}
}
