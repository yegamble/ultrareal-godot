package pop

import (
	"math"
	"slices"
	"testing"

	"ultrareal/core/proto"
)

// TestRoutesFollowWalkways: routes between house fronts (2 m off the door
// node) and from the settlement centre start and end at the requested
// positions, use only network edges, keep every network leg walkable
// (sidewalk / lawn / paving, carriageway only on crossing legs, never
// through a building), report their length, are at least the straight
// distance, are deterministic and equally long in both directions.
func TestRoutesFollowWalkways(t *testing.T) {
	for _, seed := range []uint64{7, 1234} {
		m := testModel(t, seed)
		g := m.graph
		var doors []int32
		for bi := range m.plan.Buildings() {
			if d := g.Door(bi); d >= 0 {
				doors = append(doors, d)
			}
		}
		if len(doors) < 4 {
			t.Fatalf("seed %d: %d reachable doors", seed, len(doors))
		}
		c := m.plan.Center()
		pairs := [][2][2]float64{}
		step := max(1, len(doors)/6)
		for i := 0; i+step < len(doors); i += step {
			a, b := g.pos[doors[i]], g.pos[doors[i+step]]
			pairs = append(pairs, [2][2]float64{{a[0] + 2, a[2]}, {b[0], b[2] - 2}})
			pairs = append(pairs, [2][2]float64{{c.X, c.Z}, {b[0], b[2]}})
		}
		crossings := 0
		for _, pr := range pairs {
			r := m.Route(pr[0], pr[1])
			if !r.OK {
				t.Fatalf("seed %d %v: %s", seed, pr, r.Error)
			}
			pts := r.Points
			if pts[0].Kind != proto.RouteStart || pts[0].Pos[0] != pr[0][0] || pts[0].Pos[2] != pr[0][1] {
				t.Fatalf("route does not start at the request: %+v", pts[0])
			}
			last := pts[len(pts)-1]
			if last.Pos[0] != pr[1][0] || last.Pos[2] != pr[1][1] {
				t.Fatalf("route does not end at the request: %+v", last)
			}
			length := 0.0
			for i := 1; i < len(pts); i++ {
				a, b := vec3(pts[i-1].Pos), vec3(pts[i].Pos)
				length += a.dist(b)
				if pts[i].Kind == proto.RouteOffNet {
					continue // connector legs to and from the network
				}
				u, v := nodeAt(g, a), nodeAt(g, b)
				if u < 0 || v < 0 || !adjacent(g, u, v) {
					t.Fatalf("seed %d: leg %v -> %v is not a network edge", seed, a, b)
				}
				crossing := pts[i].Kind == proto.RouteCrossing
				if crossing {
					crossings++
				}
				if ok, _ := segmentWalkable(m.plan, m.bix, a, b, crossing); !ok {
					t.Fatalf("seed %d: leg %v -> %v (kind %d) is not walkable", seed, a, b, pts[i].Kind)
				}
			}
			if math.Abs(length-float64(r.LengthM)) > 0.01*length+0.01 {
				t.Fatalf("length %.2f reported, %.2f summed", r.LengthM, length)
			}
			if straight := math.Hypot(pr[1][0]-pr[0][0], pr[1][1]-pr[0][1]); length < straight-1e-6 {
				t.Fatalf("route %.1f m shorter than the straight line %.1f m", length, straight)
			}
			again := m.Route(pr[0], pr[1])
			if !slices.Equal(again.Points, r.Points) {
				t.Fatal("route not deterministic")
			}
			back := m.Route(pr[1], pr[0])
			if !back.OK || math.Abs(float64(back.LengthM-r.LengthM)) > 0.01 {
				t.Fatalf("reverse route %.2f m, forward %.2f m", back.LengthM, r.LengthM)
			}
		}
		t.Logf("seed %d: %d routes, %d crossing legs", seed, len(pairs), crossings)
	}
}

func TestRouteErrors(t *testing.T) {
	m := testModel(t, 7)
	c := m.plan.Center()
	if r := m.Route([2]float64{c.X + 5000, c.Z}, [2]float64{c.X, c.Z}); r.OK || r.Error == "" {
		t.Fatalf("start 5 km away: %+v", r)
	}
	if r := m.Route([2]float64{c.X, c.Z}, [2]float64{c.X, c.Z - 5000}); r.OK || r.Error == "" {
		t.Fatalf("destination 5 km away: %+v", r)
	}
	p := New(nil, nil, 10)
	if r := p.Route([2]float64{0, 0}, [2]float64{1, 1}, proto.RouteWalk); r.OK || r.Error == "" {
		t.Fatalf("world without houses: %+v", r)
	}
	if r := New(m, nil, 10).Route([2]float64{c.X, c.Z}, [2]float64{c.X, c.Z}, 9); r.OK {
		t.Fatal("unknown mode accepted")
	}
}

// BenchmarkRoute: a route across the settlement (centre to the farthest
// door), as GetRoute answers it on the engine goroutine. The walkway path
// cache is cleared every iteration so A* runs each time.
func BenchmarkRoute(b *testing.B) {
	m := testModel(b, 7)
	g := m.graph
	c := m.plan.Center()
	far, best := [2]float64{}, 0.0
	for bi := range m.plan.Buildings() {
		if d := g.Door(bi); d >= 0 {
			if dd := math.Hypot(g.pos[d][0]-c.X, g.pos[d][2]-c.Z); dd > best {
				best, far = dd, [2]float64{g.pos[d][0], g.pos[d][2]}
			}
		}
	}
	b.ReportAllocs()
	n := 0
	for b.Loop() {
		g.pathMu.Lock()
		clear(g.paths)
		g.pathMu.Unlock()
		r := m.Route([2]float64{c.X, c.Z}, far)
		if !r.OK {
			b.Fatal(r.Error)
		}
		n = len(r.Points)
	}
	b.ReportMetric(float64(n), "points")
	b.ReportMetric(best, "straight-m")
}

func nodeAt(g *Graph, p vec3) int32 {
	for v := range int32(len(g.pos)) {
		if g.pos[v] == p {
			return v
		}
	}
	return -1
}

func adjacent(g *Graph, u, v int32) bool {
	for k := g.start[u]; k < g.start[u+1]; k++ {
		if g.to[k] == v {
			return true
		}
	}
	return false
}
