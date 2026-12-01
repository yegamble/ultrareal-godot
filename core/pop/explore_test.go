package pop

import (
	"testing"

	"ultrareal/core/settle"
)

func TestExplore(t *testing.T) {
	for _, s := range testSeeds {
		m := testModel(t, s)
		g := m.Graph()
		c := m.Census()
		doors := 0
		for bi := range m.plan.Buildings() {
			if g.door[bi] >= 0 {
				doors++
			}
		}
		t.Logf("seed %d: buildings %d doors %d nodes %d (sidewalk %d) edges %d portal %d parks %d turns %d residents %d households %d unreached %d",
			s, len(m.plan.Buildings()), doors, g.NodeCount(), g.sidewalkNodes, g.EdgeCount(), g.portal, len(g.parks), len(g.turns), c.Residents(), c.Households(), c.unreached)
		r0 := m.plan.Roads()[0]
		first := r0.Length()
		for _, r := range m.plan.Roads()[1:] {
			for _, j := range [2]settle.Junction{r.Start, r.End} {
				if j.Road == 0 {
					first = min(first, j.S)
				}
			}
		}
		lotFirst := r0.Length()
		for _, l := range m.plan.Lots() {
			if l.Road == 0 {
				lotFirst = min(lotFirst, l.S0)
			}
		}
		t.Logf("  road0 len %.0f start %+v end %+v firstJunction %.0f firstLot %.0f portal at %v centre %v", r0.Length(), r0.Start, r0.End, first, lotFirst, g.pos[max(g.portal, 0)], m.plan.Center())
		for _, l := range m.plan.Lots() {
			if l.Zone != settle.ZonePark {
				continue
			}
			benches := 0
			for _, pr := range m.plan.Props() {
				if pr.Kind == settle.PropBench && l.Box.Contains(settle.Vec2{X: pr.Pos[0], Z: pr.Pos[2]}, 0) {
					benches++
				}
			}
			t.Logf("  park lot %d: benches %d centre surface %d", l.Index, benches, m.plan.Surface(l.Box.C.X, l.Box.C.Z))
			b := &gbuilder{plan: m.plan, ground: func(x, z float64) float64 { return 0 }, bix: m.bix, edges: map[[2]int32]EdgeKind{}}
			for _, pr := range m.plan.Props() {
				if pr.Kind == settle.PropBench && l.Box.Contains(settle.Vec2{X: pr.Pos[0], Z: pr.Pos[2]}, 0) {
					for v := range int32(g.sidewalkNodes) {
						b.pos = append(b.pos, g.pos[v])
					}
					q := vec3{pr.Pos[0], 0, pr.Pos[2]}
					best, bd := int32(-1), 1e9
					for v := range int32(g.sidewalkNodes) {
						if d := q.distXZ(g.pos[v]); d < bd {
							best, bd = v, d
						}
					}
					ok, asph := b.clear(q, g.pos[best], false)
					t.Logf("    bench walkable %v nearest sidewalk %.1f m clear %v asphalt %v", b.walkable(q[0], q[2]), bd, ok, asph)
					d := q.distXZ(g.pos[best])
					for k := 0; k <= int(d/0.1); k++ {
						p := q.lerp(g.pos[best], float64(k)*0.1/d)
						if s := m.plan.Surface(p[0], p[2]); s != settle.SurfaceYard && s != settle.SurfaceSidewalk {
							t.Logf("      at %.1f m surface %d inside %v", float64(k)*0.1, s, m.bix.inside(p[0], p[2], footprintPad))
							break
						}
					}
					break
				}
			}
		}
		for bi, b := range m.plan.Buildings() {
			if g.door[bi] >= 0 {
				continue
			}
			e, ok := entranceOf(b)
			if !ok {
				t.Logf("  building %d: no entrance", bi)
				continue
			}
			t.Logf("  building %d: door kind %d unreached", bi, b.Doors[e.door].Kind)
		}
	}
}
