package settle

import (
	"math"
	"reflect"
	"slices"
	"testing"

	"ultrareal/core/world"
)

func TestCrossingPaintPlacement(t *testing.T) {
	for _, seed := range []uint64{7, 42} {
		p := NewPlan(world.DefaultConfig("highland_crossing", seed), crossingSlope)
		var zebras []meshPiece
		var town, suburb, city int
		var rural float64
		for _, pc := range p.pieces {
			if pc.kind != pieceEdgeLines && pc.kind != pieceZebra && pc.kind != pieceMarking {
				continue
			}
			if pc.road != 0 {
				t.Fatalf("collector paint on road %d", pc.road)
			}
			q, _, _ := p.roads[0].At((pc.s0 + pc.s1) / 2)
			if pc.chunk != world.ChunkOf(q.X, q.Z) {
				t.Fatalf("wrong chunk for %+v", pc)
			}
			for _, r := range p.roads {
				if r.Start.Road == 0 && pc.s0 < r.Start.S+r.HalfCorridor() && pc.s1 > r.Start.S-r.HalfCorridor() {
					t.Fatalf("paint %+v over mouth of street %d", pc, r.Index)
				}
			}
			if pc.kind == pieceMarking {
				continue
			}
			for _, d := range p.drives {
				if d.road == 0 && pc.s0 < d.sb && pc.s1 > d.sa {
					t.Fatalf("paint %+v across driveway of lot %d", pc, d.lot)
				}
			}
			if pc.kind == pieceEdgeLines {
				rural += pc.s1 - pc.s0
				continue
			}
			zebras = append(zebras, pc)
			switch {
			case math.Abs(q.X+1550) < 150:
				town++
			case math.Abs(q.X+600) < 200:
				suburb++
			case math.Abs(q.X-250) < 200:
				city++
			default:
				t.Fatalf("zebra outside settlement at %v", q)
			}
		}
		if town == 0 || suburb == 0 || city < 5 || city > 10 || rural < 4400 || rural > 4800 {
			t.Fatalf("seed %d: town %d, suburb %d, city %d, rural %.1fm", seed, town, suburb, city, rural)
		}
		for i, z := range zebras {
			if slices.ContainsFunc(zebras[:i], func(pc meshPiece) bool { return reflect.DeepEqual(pc, z) }) {
				t.Fatalf("duplicate zebra %+v", z)
			}
			for _, pc := range p.pieces {
				if pc.road == 0 && pc.kind != pieceKerb && pc.kind != pieceDrive && !reflect.DeepEqual(pc, z) && pc.s0 < z.s1 && pc.s1 > z.s0 {
					t.Fatalf("paint %+v overlaps zebra %+v", pc, z)
				}
			}
		}
	}
}

func TestCrossingPaintGeometry(t *testing.T) {
	cfg := world.DefaultConfig("highland_crossing", 42)
	p, other := NewPlan(cfg, crossingSlope), NewPlan(cfg, crossingSlope)
	if !reflect.DeepEqual(p.pieces, other.pieces) {
		t.Fatal("inconsistent road furniture plan")
	}
	for _, pc := range p.pieces {
		if pc.kind != pieceEdgeLines && pc.kind != pieceZebra {
			continue
		}
		ox, oz := pc.chunk.Origin()
		mb := meshBuilder{m: Mesh{Flags: MeshHasColor}, ox: ox, oz: oz}
		p.markStrip(&mb, pc, [4]uint8{235, 235, 230, 255})
		m := mb.m
		bands := 2
		if pc.kind == pieceZebra {
			bands = 7
			if !reflect.DeepEqual(p.RoadMeshesIn(pc.chunk), other.RoadMeshesIn(pc.chunk)) {
				t.Fatalf("unstable crossing mesh in %v", pc.chunk)
			}
		}
		if len(m.Idx) != 6*bands*int(math.Ceil((pc.s1-pc.s0)/2)) || len(m.Col) != 4*len(m.Pos)/3 {
			t.Fatalf("missing paint geometry for %+v", pc)
		}
		for i := 0; i < len(m.Pos); i += 3 {
			x, z := ox+float64(m.Pos[i]), oz+float64(m.Pos[i+2])
			lift := float64(m.Pos[i+1]) - p.Height(x, z, crossingSlope(x, z))
			if math.Abs(lift-.01) > 1e-5 || p.Surface(x, z) != SurfaceAsphalt {
				t.Fatalf("paint at %.2f %.2f off asphalt or wrong lift %.5f m", x, z, lift)
			}
		}
		for i := 0; i < len(m.Idx); i += 3 {
			a, b, c := 3*m.Idx[i], 3*m.Idx[i+1], 3*m.Idx[i+2]
			area := (m.Pos[b]-m.Pos[a])*(m.Pos[c+2]-m.Pos[a+2]) - (m.Pos[b+2]-m.Pos[a+2])*(m.Pos[c]-m.Pos[a])
			if area <= 0 || m.Nrm[a+1] <= 0 {
				t.Fatalf("reversed paint on %+v", pc)
			}
		}
	}
}

// The continuous grade is flat across a lane, but the game's 1 m
// triangles can include part of the raised verge before the actual kerb.
// Check the painted edges against those triangles on the basin approach.
func TestCrossingEdgeLinesClearRenderedVerge(t *testing.T) {
	p := NewPlan(world.DefaultConfig("highland_crossing", 7), crossingSlope)
	height := func(x, z float64) float64 {
		return p.Height(x, z, crossingSlope(x, z))
	}
	sampled := 0
	worst := math.Inf(1)
	for _, pc := range p.pieces {
		if pc.kind != pieceEdgeLines {
			continue
		}
		ox, oz := pc.chunk.Origin()
		if ox < 2496 || ox > 2688 {
			continue
		}
		mb := meshBuilder{m: Mesh{Flags: MeshHasColor}, ox: ox, oz: oz}
		p.markStrip(&mb, pc, [4]uint8{235, 235, 230, 255})
		for i := 0; i < len(mb.m.Pos); i += 3 {
			x, z := ox+float64(mb.m.Pos[i]), oz+float64(mb.m.Pos[i+2])
			u, v := math.Floor(x), math.Floor(z)
			step := 1.0
			if x-u+z-v > 1 {
				u, v, step = u+1, v+1, -1
			}
			h := height(u, v)
			h += (height(u+step, v)-h)*(x-u)*step + (height(u, v+step)-h)*(z-v)*step
			worst = min(worst, float64(mb.m.Pos[i+1])-h)
			sampled++
		}
	}
	if sampled == 0 || worst < .001 {
		t.Fatalf("minimum LOD0 paint clearance %.4f m at %d vertices", worst, sampled)
	}
}

func TestSuburbPaintUnchanged(t *testing.T) {
	p := testPlan(t, 7)
	var got, want int
	for _, r := range p.roads {
		if r.Class == Collector {
			for s := 6.0; s+3 < r.Length()-6; s += 9 {
				want++
			}
		}
	}
	for _, pc := range p.pieces {
		switch pc.kind {
		case pieceMarking:
			got++
			if pc.s1-pc.s0 != 3 || math.Mod(pc.s0-6, 9) != 0 {
				t.Fatalf("suburb dash moved: %+v", pc)
			}
		case pieceZebra, pieceEdgeLines:
			t.Fatalf("Highland Crossing paint in suburb: %+v", pc)
		}
	}
	if got != want || got == 0 {
		t.Fatalf("got %d collector dashes, want %d", got, want)
	}
}

func BenchmarkCrossingPaint(b *testing.B) {
	p := NewPlan(world.DefaultConfig("highland_crossing", 42), crossingSlope)
	for _, x := range []float64{179.5, 2300} {
		s, _ := p.roads[0].project(Vec2{X: x})
		q, _, _ := p.roads[0].At(s)
		c := world.ChunkOf(q.X, q.Z)
		name := "city"
		if x > 500 {
			name = "rural"
		}
		b.Run(name, func(b *testing.B) {
			b.ReportAllocs()
			for b.Loop() {
				p.RoadMeshesIn(c)
			}
		})
	}
}
