package pop

import (
	"fmt"
	"math"

	"ultrareal/core/proto"
)

// RouteSnapM is the farthest a route endpoint may lie from the walkway
// network.
const RouteSnapM = 50.0

// nearestMain returns the node of the main component nearest to (x, z)
// (ties: lowest index) and its horizontal distance; -1 if there is none.
func (g *Graph) nearestMain(x, z float64) (int32, float64) {
	best, bd := int32(-1), math.Inf(1)
	for v := range int32(len(g.pos)) {
		if !g.main[v] {
			continue
		}
		if d := math.Hypot(g.pos[v][0]-x, g.pos[v][2]-z); d < bd {
			best, bd = v, d
		}
	}
	return best, bd
}

// edgeKind returns the kind of edge u-v (u and v adjacent).
func (g *Graph) edgeKind(u, v int32) EdgeKind {
	for k := g.start[u]; k < g.start[u+1]; k++ {
		if g.to[k] == v {
			return g.ekind[k]
		}
	}
	return EdgeSidewalk
}

func routeKind(k EdgeKind) uint8 {
	switch k {
	case EdgeCrossing:
		return proto.RouteCrossing
	case EdgePath:
		return proto.RoutePath
	}
	return proto.RouteSidewalk
}

// Route returns the shortest walkable route from (x, z) from to to on the
// walkway network: a straight leg from each endpoint to its nearest
// network node (within RouteSnapM), then sidewalks, junction crossings and
// paths (A*, unique for a given network). Endpoint heights are those of
// their network nodes. The result is deterministic and safe for concurrent
// use (the network is immutable).
func (m *Model) Route(from, to [2]float64) proto.Route {
	g := m.graph
	a, da := g.nearestMain(from[0], from[1])
	b, db := g.nearestMain(to[0], to[1])
	switch {
	case a < 0 || b < 0:
		return proto.Route{Error: "this settlement has no walkway network"}
	case da > RouteSnapM:
		return proto.Route{Error: fmt.Sprintf("no walkway within %g m of the start (nearest %.0f m)", RouteSnapM, da)}
	case db > RouteSnapM:
		return proto.Route{Error: fmt.Sprintf("no walkway within %g m of the destination (nearest %.0f m)", RouteSnapM, db)}
	}
	p, rev := g.path(a, b)
	if p == nil {
		return proto.Route{Error: "destination not reachable on the walkway network"}
	}
	nodes := p.nodes
	at := func(i int) int32 {
		if rev {
			return nodes[len(nodes)-1-i]
		}
		return nodes[i]
	}
	pts := make([]proto.RoutePoint, 0, len(nodes)+2)
	add := func(pos [3]float64, kind uint8) {
		if n := len(pts); n > 0 && pts[n-1].Pos == pos {
			return // zero-length leg (endpoint on a node)
		}
		pts = append(pts, proto.RoutePoint{Pos: pos, Kind: kind})
	}
	y0 := g.pos[a][1]
	add([3]float64{from[0], y0, from[1]}, proto.RouteStart)
	add(g.pos[a], proto.RouteOffNet)
	for i := 1; i < len(nodes); i++ {
		u, v := at(i-1), at(i)
		add(g.pos[v], routeKind(g.edgeKind(u, v)))
	}
	add([3]float64{to[0], g.pos[b][1], to[1]}, proto.RouteOffNet)
	length := 0.0
	for i := 1; i < len(pts); i++ {
		length += vec3(pts[i].Pos).dist(vec3(pts[i-1].Pos))
	}
	return proto.Route{OK: true, LengthM: float32(length), Points: pts}
}

// Route implements sim.Router on the population's walkway network.
func (p *Population) Route(from, to [2]float64, mode uint8) proto.Route {
	if p.m == nil {
		return proto.Route{Error: "this world has no walkway network (no houses)"}
	}
	if mode != proto.RouteWalk {
		return proto.Route{Error: fmt.Sprintf("unknown route mode %d", mode)}
	}
	return p.m.Route(from, to)
}
