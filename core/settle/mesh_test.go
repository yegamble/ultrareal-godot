package settle

import (
	"math"
	"testing"
)

// Road meshes sample the same graded triangles as the terrain. Set up
// the grading grid as NewPlan does, keeping the test road's own profile.
func testRoadPlan(r *Road) *Plan {
	flat := func(x, z float64) float64 { return 0 }
	pl := &planner{Plan: &Plan{p: params{half: 64}, roads: []*Road{r}, base: flat}}
	pl.tg = newTerrainGrid(flat, pl.p.half, pl.p.half, 8)
	pl.buildGradeIndex()
	return pl.Plan
}

// A collector can turn sharply where the entry road meets the spine. These
// three-metre segments reproduce the 70 degree turn at the suburb:7 spawn.
func TestKerbAtSharpBend(t *testing.T) {
	r := &Road{
		spec: specOf(Collector),
		Pts:  []Vec2{{0, -9}, {0, -6}, {0, -3}, {0.12, 0}, {-0.34, 2.76}, {-3.23, 3.32}, {-5.41, 5.34}, {-7.37, 7.61}, {-9.52, 9.7}},
	}
	r.S = cumulative(r.Pts)
	for _, s := range r.S {
		r.H = append(r.H, 0.045*s)
	}
	pl := testRoadPlan(r)
	car := OBB{C: Vec2{-2.26, -1.6}, U: yawLocalToWorld(0.0365, 0, 1), HU: 2.4, HV: 1.08}
	for _, side := range []float64{1, -1} {
		var mb meshBuilder
		for s := 0.0; s < r.Length(); s += pieceLen {
			pl.kerbStrip(&mb, meshPiece{side: side, edge: r.kerbEdge(side), s0: s, s1: math.Min(s+pieceLen, r.Length())})
		}
		if len(mb.m.Pos) < 12*3*8 {
			t.Fatal("kerb missing around bend")
		}
		for i := 0; i < len(mb.m.Pos); i += 12 * 3 {
			// Each extrusion emits inner wall, walking surface and outer wall.
			if mb.m.Nrm[i+12+1] < 0.94 {
				t.Fatalf("folded kerb at %v, normal %v", mb.m.Pos[i:i+3], mb.m.Nrm[i+12:i+15])
			}
			for j := i + 12; j < i+24; j += 3 {
				q := Vec2{float64(mb.m.Pos[j]), float64(mb.m.Pos[j+2])}
				if car.Contains(q, 0.03) {
					t.Fatalf("kerb crossed parked car at %v", q)
				}
				if y := float64(mb.m.Pos[j+1]) - pl.roadY(q, 0); y <= 0 || y > 0.16 {
					t.Fatalf("kerb top %.3fm above road at %v", y, q)
				}
			}
		}
	}
}

func TestRoadMeshTopFaces(t *testing.T) {
	for _, seed := range testSeeds {
		p := testPlan(t, seed)
		for _, pc := range p.pieces {
			var mb meshBuilder
			switch pc.kind {
			case pieceKerb:
				p.kerbStrip(&mb, pc)
			case pieceBulbKerb:
				p.bulbKerb(&mb, pc)
			case pieceStopLine, pieceMarking:
				p.markStrip(&mb, pc, [4]uint8{})
			default:
				continue
			}
			for i := 0; i < len(mb.m.Nrm); i += 3 {
				if y := mb.m.Nrm[i+1]; y < 0 {
					t.Fatalf("seed %d road %d s=%.3f: downward road surface %v, normal %v", seed, pc.road, pc.s0, mb.m.Pos[i:i+3], mb.m.Nrm[i:i+3])
				}
				if pc.kind == pieceMarking || pc.kind == pieceStopLine {
					q := Vec2{float64(mb.m.Pos[i]), float64(mb.m.Pos[i+2])}
					if lift := float64(mb.m.Pos[i+1]) - p.roadY(q, 0); math.Abs(lift-0.01) > 0.0001 {
						t.Fatalf("seed %d paint %.3fm above road at %v", seed, lift, q)
					}
				}
			}
		}
	}
}
