//go:build regiontrial

package pop

import (
	"container/heap"
	"context"
	"encoding/json"
	"fmt"
	"math"
	"path/filepath"
	"slices"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/settlement"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
)

// Independently rebuild adjacency and weights from the public graph. Do
// not share A*'s heap, CSR costs, path cache or nearest-node selection.
type walkCost struct {
	node int32
	cost float64
}

type walkQueue []walkCost

func (q walkQueue) Len() int           { return len(q) }
func (q walkQueue) Less(i, j int) bool { return q[i].cost < q[j].cost }
func (q walkQueue) Swap(i, j int)      { q[i], q[j] = q[j], q[i] }
func (q *walkQueue) Push(x any)        { *q = append(*q, x.(walkCost)) }
func (q *walkQueue) Pop() any {
	n := len(*q) - 1
	v := (*q)[n]
	*q = (*q)[:n]
	return v
}

func walkDistance(a, b [3]float64) float64 {
	return math.Hypot(math.Hypot(a[0]-b[0], a[2]-b[2]), a[1]-b[1])
}

func walkDijkstra(adj [][]walkCost, src int32) []float64 {
	d := make([]float64, len(adj))
	for i := range d {
		d[i] = math.Inf(1)
	}
	d[src] = 0
	q := &walkQueue{{src, 0}}
	for q.Len() != 0 {
		u := heap.Pop(q).(walkCost)
		if u.cost != d[u.node] {
			continue
		}
		for _, v := range adj[u.node] {
			if x := u.cost + v.cost; x < d[v.node] {
				d[v.node] = x
				heap.Push(q, walkCost{v.node, x})
			}
		}
	}
	return d
}

func TestRegionTrialWalks(t *testing.T) {
	for _, seed := range []int{7, 42} {
		t.Run(fmt.Sprint(seed), func(t *testing.T) {
			var p *trialPopulation
			e := sim.New(sim.Options{Settlement: settlement.NewRegionTrial, Population: func(ctx context.Context, w sim.WorldContext) (sim.Population, error) {
				pop, err := RegionTrialFactory(ctx, w)
				if err == nil {
					p = pop.(*trialPopulation)
				}
				return pop, err
			}})
			defer e.Close()
			c := simtest.NewEngine(t, e)
			cfg := fmt.Sprintf(`{"preset":"region","seed":"%d","size_m":4096,"terrain_elevation":0.25,"water_coverage":0.12,"persistence":0}`, seed)
			wi := c.MustOpen(proto.OpenCreate, "", cfg)
			var info struct {
				Region     trialRegion
				Spawn      [3]float64
				Settlement settle.Summary
			}
			if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil {
				t.Fatal(err)
			}
			if info.Region != p.region || info.Region.Version != 1 || info.Region.ID == 0 || info.Spawn != info.Settlement.Spawn || info.Spawn != p.spawn || info.Settlement.Population != p.m.census.Residents() {
				t.Fatalf("inconsistent regional info: %+v", info)
			}
			checkTrialWalks(t, c, p.m, info.Region.Sites)
			c.Send(&proto.Save{})
			if r := simtest.Await[*proto.SaveResult](c); r.OK {
				t.Fatal("trial accepted Save")
			}
			c.Send(&proto.SnapshotOp{Op: proto.SnapshotClone, NameOrDir: filepath.Join(t.TempDir(), "clone")})
			if r := simtest.Await[*proto.SnapshotResult](c); r.OK {
				t.Fatal("trial accepted clone")
			}
			checkCutSidewalk(t, p.m, info.Region.Sites)
		})
	}
}

func checkTrialWalks(t *testing.T, c *simtest.Client, m *Model, sites [3]trialSite) {
	t.Helper()
	g := m.Graph()
	adj := make([][]walkCost, g.NodeCount())
	legs := map[[2][3]float64]uint8{}
	g.Edges(func(u, v int32, k EdgeKind) {
		a, b := g.Node(u), g.Node(v)
		d := walkDistance(a, b)
		adj[u] = append(adj[u], walkCost{v, d})
		adj[v] = append(adj[v], walkCost{u, d})
		legs[[2][3]float64{a, b}], legs[[2][3]float64{b, a}] = routeKind(k), routeKind(k)
	})
	var nodes [3]int32
	for i, site := range sites {
		nodes[i] = -1
		for v := range int32(g.NodeCount()) {
			at := g.Node(v)
			if [2]float64{at[0], at[2]} == site.Walk && g.main[v] {
				nodes[i] = v
				break
			}
		}
		if nodes[i] < 0 || site.Homes < 1 || site.ID == 0 || m.plan.Surface(site.Walk[0], site.Walk[1]) != settle.SurfaceSidewalk {
			t.Fatalf("invalid sidewalk or homes at %+v", site)
		}
	}
	for i, a := range sites {
		d := walkDijkstra(adj, nodes[i])
		if g.Portal() < 0 || math.IsInf(d[g.Portal()], 1) {
			t.Fatalf("%s cannot reach portal", a.Name)
		}
		for j, b := range sites {
			if i == j {
				continue
			}
			c.Send(&proto.GetRoute{From: a.Walk, To: b.Walk, Mode: proto.RouteWalk})
			r := simtest.Await[*proto.Route](c)
			pts := r.Points
			if !r.OK || len(pts) < 2 || pts[0].Kind != proto.RouteStart || pts[0].Pos != g.Node(nodes[i]) || pts[len(pts)-1].Pos != g.Node(nodes[j]) {
				t.Fatalf("%s -> %s: bad route endpoints (%d points): %s", a.Name, b.Name, len(pts), r.Error)
			}
			var length float64
			for k := 1; k < len(pts); k++ {
				x, y := pts[k-1].Pos, pts[k].Pos
				kind, ok := legs[[2][3]float64{x, y}]
				if !ok || pts[k].Kind == proto.RouteOffNet || kind != pts[k].Kind {
					t.Fatalf("unexpected edge at %s -> %s leg %d: %v", a.Name, b.Name, k, pts[k])
				}
				length += walkDistance(x, y)
			}
			if !(math.Abs(length-float64(r.LengthM)) <= 0.1 && math.Abs(length-d[nodes[j]]) <= 1e-6) {
				t.Fatalf("%s -> %s: route %g, summed %g, Dijkstra %g", a.Name, b.Name, r.LengthM, length, d[nodes[j]])
			}
			t.Logf("%s -> %s: %d edges, %.3f m", a.Name, b.Name, len(pts)-1, length)
		}
	}
	for _, q := range []proto.GetRoute{
		{From: sites[0].Walk, To: sites[1].Walk, Mode: 1},
		{From: sites[0].Walk, To: [2]float64{math.NaN(), 0}},
		{From: [2]float64{5000, 5000}, To: sites[2].Walk},
	} {
		c.Send(&q)
		if r := simtest.Await[*proto.Route](c); r.OK || r.Error == "" {
			t.Fatalf("accepted invalid route: %+v", q)
		}
	}
}

// Keep all road geometry intact, but sever the pedestrian edges crossing a
// 100 m circle around the site farthest from the portal. Recompute the main
// component and census as on a fresh open. No anchor may bridge the gap.
func checkCutSidewalk(t *testing.T, m *Model, sites [3]trialSite) {
	t.Helper()
	g := m.graph
	portal := g.Node(g.Portal())
	dist := func(s trialSite, p [3]float64) float64 { return math.Hypot(p[0]-s.Walk[0], p[2]-s.Walk[1]) }
	cut := 0
	for i := range sites {
		if dist(sites[i], portal) > dist(sites[cut], portal) {
			cut = i
		}
	}
	inside := func(n int32) bool { return dist(sites[cut], g.Node(n)) < 100 }
	b := &gbuilder{pos: g.pos, edges: make(map[[2]int32]EdgeKind)}
	g.Edges(func(u, v int32, k EdgeKind) {
		if inside(u) == inside(v) {
			b.edge(u, v, k)
		}
	})
	disconnected := &Graph{portal: g.portal, door: slices.Clone(g.door), curb: slices.Clone(g.curb), sidewalkNodes: g.sidewalkNodes}
	disconnected.finish(b)
	broken := &Model{cfg: m.cfg, graph: disconnected, plan: m.plan, census: newCensus(m.cfg, m.plan, disconnected, m.census.mixed)}
	p := &trialPopulation{Population: New(broken, nil, 1)}
	if err := p.prepare(); err == nil {
		t.Fatal("accepted a disconnected residential sidewalk")
	}
	if r := broken.Route(sites[cut].Walk, sites[(cut+1)%3].Walk); r.OK || r.Error == "" {
		t.Fatal("routed from a disconnected site")
	}
	disconnected.portal = -1
	if err := p.prepare(); err == nil {
		t.Fatal("accepted missing outside portal")
	}
}
