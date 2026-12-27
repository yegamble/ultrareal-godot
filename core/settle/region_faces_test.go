package settle

import "testing"

// The legacy straight strip winds in the opposite direction to the drive
// and turning circle. Godot culls its top face and Jolt sees a wall with
// normals pointing into the kerb. Probe an eastbound straight and a stop bar.
func TestRegionRoadFaces(t *testing.T) {
	r := &Road{Class: Collector, spec: specOf(Collector), Pts: []Vec2{{0, 0}, {18, 0}}, S: []float64{0, 18}, H: []float64{2, 2}}
	p := testRoadPlan(r)
	p.region = &RegionInfo{}
	for _, kind := range []pieceKind{pieceMarking, pieceStopLine, pieceKerb} {
		for _, side := range []float64{-1, 1} {
			pc := meshPiece{kind: kind, side: side, s0: 8, s1: 8.4}
			if kind == pieceKerb {
				pc.edge = r.kerbEdge(side)
			}
			var mb meshBuilder
			if kind == pieceKerb {
				p.kerbStrip(&mb, pc)
			} else {
				p.markStrip(&mb, pc, [4]uint8{})
			}
			m := mb.m
			if len(m.Idx) != map[pieceKind]int{pieceKerb: 18, pieceStopLine: 6, pieceMarking: 6}[kind] {
				t.Fatalf("missing strip %d on side %g", kind, side)
			}
			for i := 0; i < len(m.Idx); i += 3 {
				axis, sign := 1, float32(1)
				if kind == pieceKerb && i/6 != 1 {
					// At +Z the inner face points toward -Z asphalt.
					axis, sign = 2, float32(side)*float32(i/6-1)
				}
				a, b, c := 3*m.Idx[i], 3*m.Idx[i+1], 3*m.Idx[i+2]
				x, y := uint32((axis+1)%3), uint32((axis+2)%3)
				det := (m.Pos[b+x]-m.Pos[a+x])*(m.Pos[c+y]-m.Pos[a+y]) - (m.Pos[b+y]-m.Pos[a+y])*(m.Pos[c+x]-m.Pos[a+x])
				if sign*m.Nrm[int(a)+axis] < 0.99 || sign*det >= 0 {
					t.Errorf("piece %d side %g triangle %d: normal %v, expected clockwise on axis %d, sign %g", kind, side, i/3, m.Nrm[a:a+3], axis, sign)
					break
				}
			}
		}
	}
}
