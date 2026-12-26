package settle

import (
	"bytes"
	"encoding/json"
	"math"
	"sync"
	"testing"

	"ultrareal/core/world"
)

// snapshot is the observable content of a plan, for determinism checks.
type snapshot struct {
	Roads     []*Road
	Lots      []*Lot
	Buildings []*Building
	Interiors [][]Component
	Props     []Prop
	Features  []PointFeature
	Summary   Summary
	Heights   []float64
	Surfaces  []SurfaceKind
	Meshes    [][]Mesh
}

func takeSnapshot(p *Plan, base HeightFunc) []byte {
	s := snapshot{Roads: p.Roads(), Lots: p.Lots(), Buildings: p.Buildings(), Props: p.Props(), Features: p.PointFeatures(), Summary: p.Summary()}
	for i, b := range p.Buildings() {
		if i%5 == 0 {
			in, _ := b.Interior()
			s.Interiors = append(s.Interiors, in)
		}
	}
	r := newRand(99)
	for range 2000 {
		x, z := r.Range(-500, 500), r.Range(-500, 500)
		s.Heights = append(s.Heights, p.Height(x, z, base(x, z)))
		s.Surfaces = append(s.Surfaces, p.Surface(x, z))
	}
	for cz := int32(-8); cz < 8; cz += 3 {
		for cx := int32(-8); cx < 8; cx += 3 {
			s.Meshes = append(s.Meshes, p.RoadMeshesIn(world.ChunkCoord{X: cx, Z: cz}))
		}
	}
	data, err := json.Marshal(s)
	if err != nil {
		panic(err)
	}
	return data
}

func TestDeterminismAcrossGoroutines(t *testing.T) {
	cfg := testConfig(7)
	base := hills(7)
	const n = 4
	out := make([][]byte, n)
	var wg sync.WaitGroup
	for i := range n {
		wg.Add(1)
		go func() {
			defer wg.Done()
			out[i] = takeSnapshot(NewPlan(cfg, base), base)
		}()
	}
	wg.Wait()
	for i := 1; i < n; i++ {
		if !bytes.Equal(out[0], out[i]) {
			t.Fatalf("plan %d differs from plan 0 (len %d vs %d)", i, len(out[i]), len(out[0]))
		}
	}
	// Concurrent queries on one shared plan agree with sequential ones.
	p := testPlan(t, 7)
	want := takeSnapshot(p, base)
	var wg2 sync.WaitGroup
	errs := make(chan string, n)
	for range n {
		wg2.Add(1)
		go func() {
			defer wg2.Done()
			if !bytes.Equal(takeSnapshot(p, base), want) {
				errs <- "concurrent queries diverged"
			}
		}()
	}
	wg2.Wait()
	close(errs)
	for e := range errs {
		t.Fatal(e)
	}
}

func TestSeedsAndConfigMatter(t *testing.T) {
	a := testPlan(t, 1)
	b := testPlan(t, 42)
	if a.Center() == b.Center() && len(a.Lots()) == len(b.Lots()) {
		t.Error("different seeds produced the same plan")
	}
	sparse := testConfig(1)
	sparse.BuildingDensity, sparse.UrbanDensity = 0.05, 0.05
	dense := testConfig(1)
	dense.BuildingDensity, dense.UrbanDensity = 0.95, 0.95
	ps, pd := NewPlan(sparse, hills(1)), NewPlan(dense, hills(1))
	if len(pd.Buildings()) <= len(ps.Buildings()) {
		t.Errorf("density did not increase buildings: sparse %d dense %d", len(ps.Buildings()), len(pd.Buildings()))
	}
}

func TestPlanBasics(t *testing.T) {
	for _, seed := range testSeeds {
		p := testPlan(t, seed)
		s := p.Summary()
		if s.Buildings < 25 || s.Lots < 30 || s.Roads < 3 {
			t.Errorf("seed %d: too small a settlement: %+v", seed, s)
		}
		if s.ParkLots < 1 {
			t.Errorf("seed %d: no park", seed)
		}
		if s.Features[FeatureStreetlight] == 0 || s.Features[FeatureMailbox] == 0 || s.Features[FeatureSign] == 0 || s.Features[FeatureHydrant] == 0 {
			t.Errorf("seed %d: missing street furniture %v", seed, s.Features)
		}
		if s.Props < s.Buildings {
			t.Errorf("seed %d: only %d props", seed, s.Props)
		}
		// Ids are unique, non-zero and never in the runtime range.
		seen := map[world.EntityID]bool{}
		check := func(id world.EntityID, what string) {
			if id == 0 || id&world.RuntimeIDBit != 0 || seen[id] {
				t.Errorf("seed %d: bad/duplicate %s id %x", seed, what, id)
			}
			seen[id] = true
		}
		for _, r := range p.Roads() {
			check(r.ID, "road")
		}
		for _, l := range p.Lots() {
			check(l.ID, "lot")
		}
		for _, b := range p.Buildings() {
			check(b.ID, "building")
			if p.Building(b.ID) != b {
				t.Errorf("Building(%x) lookup failed", b.ID)
			}
		}
		for _, pr := range p.Props() {
			check(pr.ID, "prop")
		}
	}
}

func TestBuildingsOnLotsWithoutOverlap(t *testing.T) {
	for _, seed := range testSeeds {
		p := testPlan(t, seed)
		bs := p.Buildings()
		for i, b := range bs {
			l := p.Lots()[b.Lot]
			if l.Building != i || l.Zone != ZoneResidential {
				t.Fatalf("seed %d: building %d / lot %d mismatch", seed, i, b.Lot)
			}
			for _, c := range b.Footprint().Corners() {
				if !l.Box.Contains(c, 1e-6) {
					t.Errorf("seed %d: building %d corner %v outside its lot", seed, i, c)
				}
			}
			for j := i + 1; j < len(bs); j++ {
				if b.Footprint().Overlaps(bs[j].Footprint(), 0) {
					t.Errorf("seed %d: buildings %d and %d overlap", seed, i, j)
				}
			}
		}
		lots := p.Lots()
		for i := range lots {
			for j := i + 1; j < len(lots); j++ {
				if lots[i].Box.Overlaps(lots[j].Box, 0.06) {
					t.Errorf("seed %d: lots %d and %d overlap", seed, i, j)
				}
			}
		}
	}
}

// Every lot fronts its road and every road is reachable from the entry
// collector through junctions, so every lot is reachable by the road graph.
func TestRoadAccessAndConnectivity(t *testing.T) {
	for _, seed := range testSeeds {
		p := testPlan(t, seed)
		roads := p.Roads()
		adj := make([][]int, len(roads))
		for _, r := range roads {
			for _, j := range []Junction{r.Start, r.End} {
				if j.Road >= 0 {
					adj[r.Index] = append(adj[r.Index], j.Road)
					adj[j.Road] = append(adj[j.Road], r.Index)
					// the junction point lies on the other road
					o := roads[j.Road]
					pt, _, _, _ := o.frame(j.S)
					end := r.Pts[0]
					if j == r.End {
						end = r.Pts[len(r.Pts)-1]
					}
					if pt.Dist(end) > 0.5 {
						t.Errorf("seed %d: road %d junction %.2f m off road %d", seed, r.Index, pt.Dist(end), j.Road)
					}
				}
			}
		}
		seen := make([]bool, len(roads))
		q := []int{0}
		seen[0] = true
		for len(q) > 0 {
			r := q[0]
			q = q[1:]
			for _, o := range adj[r] {
				if !seen[o] {
					seen[o] = true
					q = append(q, o)
				}
			}
		}
		for i, s := range seen {
			if !s {
				t.Errorf("seed %d: road %d unreachable from the entry", seed, i)
			}
		}
		if roads[0].Class != Collector || roads[0].Start.Road != -1 {
			t.Errorf("seed %d: road 0 is not the entry collector", seed)
		}
		e := roads[0].Pts[0]
		if math.Max(math.Abs(e.X), math.Abs(e.Z)) < 495 {
			t.Errorf("seed %d: entry road starts at %v, not at the world edge", seed, e)
		}
		for _, l := range p.Lots() {
			r := roads[l.Road]
			s, d := r.project(l.Front)
			if math.Abs(d-r.HalfCorridor()) > 0.6 {
				t.Errorf("seed %d: lot %d front %.2f m from road %d centre (corridor %.2f)", seed, l.Index, d, l.Road, r.HalfCorridor())
			}
			_ = s
			if l.Building >= 0 {
				if l.Driveway < 0 {
					t.Errorf("seed %d: built lot %d without driveway", seed, l.Index)
					continue
				}
				dw := p.drives[l.Driveway]
				if _, dk := r.project(dw.a); math.Abs(dk-r.HalfAsphalt()) > 0.8 {
					t.Errorf("seed %d: driveway of lot %d meets the road %.2f m from the centre line", seed, l.Index, dk)
				}
			}
		}
	}
}

func TestRoadGradesWithinLimit(t *testing.T) {
	for _, seed := range testSeeds {
		for _, r := range testPlan(t, seed).Roads() {
			for i := 1; i < len(r.H); i++ {
				ds := r.S[i] - r.S[i-1]
				if g := math.Abs(r.H[i]-r.H[i-1]) / ds; ds > 0 && g > r.MaxGrade()+1e-9 {
					t.Errorf("seed %d road %d: grade %.3f at s=%.0f exceeds %.2f", seed, r.Index, g, r.S[i], r.MaxGrade())
					break
				}
			}
		}
	}
}

func TestGradedHeightContinuous(t *testing.T) {
	p := testPlan(t, 7)
	base := hills(7)
	r := newRand(5)
	// Probe at 1 mm: a continuous surface changes by at most slope×1 mm.
	// The steepest legitimate features are the bank between two adjacent
	// pads of different level (≤ ~3 m over the 1 m lock fade, slope ≤ 4.5)
	// and the kerb ramp; a true discontinuity would show as a jump of
	// centimetres or more regardless of the step.
	const step = 0.001
	worst := 0.0
	for range 160 {
		// lines through built-up areas
		c := p.Center().Add(Vec2{r.Range(-250, 250), r.Range(-250, 250)})
		d := Vec2{1, 0}.Rotate(r.Range(0, 2*math.Pi))
		prev := math.NaN()
		for k := range 8000 {
			q := c.Add(d.Scale(float64(k) * step))
			h := p.Height(q.X, q.Z, base(q.X, q.Z))
			if !math.IsNaN(prev) {
				worst = math.Max(worst, math.Abs(h-prev))
			}
			prev = h
		}
	}
	if worst > 0.005 {
		t.Fatalf("graded height jumps %.4f m over %.2f m", worst, step)
	}
}

func TestPadLevelUnderBuildings(t *testing.T) {
	for _, seed := range testSeeds {
		p := testPlan(t, seed)
		base := hills(seed)
		for i, b := range p.Buildings() {
			fp := b.Footprint()
			for _, u := range []float64{-1, -0.5, 0, 0.5, 1} {
				for _, v := range []float64{-1, 0, 1} {
					q := fp.C.Add(fp.U.Scale(u * fp.HU)).Add(fp.V().Scale(v * fp.HV))
					if h := p.Height(q.X, q.Z, base(q.X, q.Z)); math.Abs(h-b.Origin[1]) > 1e-6 {
						t.Fatalf("seed %d building %d: height %.3f under footprint, pad %.3f", seed, i, h, b.Origin[1])
					}
				}
			}
		}
	}
}

func TestSurfacesAndClearing(t *testing.T) {
	p := testPlan(t, 7)
	var asphalt, total, sidewalk int
	for _, r := range p.Roads() {
		for s := 10.0; s < r.Length()-10; s += 5 {
			pt, tan, _, _ := r.frame(s)
			total++
			if p.Surface(pt.X, pt.Z) == SurfaceAsphalt {
				asphalt++
			}
			if !p.Cleared(pt.X, pt.Z) || p.VegetationFactor(pt.X, pt.Z) != 0 {
				t.Fatalf("road %d centre at s=%.0f not cleared", r.Index, s)
			}
			q := pt.Add(tan.Perp().Scale(r.HalfAsphalt() + r.Verge() + r.Sidewalk()/2))
			if p.Surface(q.X, q.Z) == SurfaceSidewalk {
				sidewalk++
			}
		}
	}
	if asphalt != total {
		t.Errorf("%d of %d centre-line samples are asphalt", asphalt, total)
	}
	if float64(sidewalk) < 0.8*float64(total) {
		t.Errorf("only %d of %d sidewalk samples are sidewalk", sidewalk, total)
	}
	for _, b := range p.Buildings() {
		c := b.Footprint().C
		if !p.Cleared(c.X, c.Z) {
			t.Fatal("building footprint not cleared")
		}
	}
	// Far from the settlement everything is natural forest ground.
	far := p.Center().Add(Vec2{0, 0})
	for _, q := range []Vec2{{-480, -480}, {480, 480}, {-480, 480}, {480, -480}} {
		if q.Dist(far) < 400 {
			continue
		}
		if p.Surface(q.X, q.Z) != SurfaceNatural || p.Cleared(q.X, q.Z) || p.VegetationFactor(q.X, q.Z) != 1 {
			t.Errorf("corner %v not natural", q)
		}
	}
}

func TestPointFeaturesAndPropsOnGround(t *testing.T) {
	p := testPlan(t, 7)
	base := hills(7)
	for _, f := range p.PointFeatures() {
		if h := p.Height(f.Pos[0], f.Pos[2], base(f.Pos[0], f.Pos[2])); math.Abs(h-f.Pos[1]) > 1e-9 {
			t.Fatalf("feature %+v not on the ground (%.3f)", f, h)
		}
		asphalt := p.Surface(f.Pos[0], f.Pos[2]) == SurfaceAsphalt
		if f.Kind != FeatureMailbox && asphalt != (f.Kind >= FeatureSedan) {
			t.Errorf("feature kind %d on wrong surface (asphalt=%v)", f.Kind, asphalt)
		}
		c := world.ChunkOf(f.Pos[0], f.Pos[2])
		found := false
		for _, g := range p.PointFeaturesIn(c) {
			found = found || g == f
		}
		if !found {
			t.Fatal("feature missing from its chunk")
		}
	}
	kinds := PropKinds()
	for _, pr := range p.Props() {
		k := kinds[pr.Kind]
		ground := p.Height(pr.Pos[0], pr.Pos[2], base(pr.Pos[0], pr.Pos[2]))
		if math.Abs(pr.Pos[1]-k.Size[1]/2-ground) > 1e-9 {
			t.Fatalf("prop %s floats or sinks", k.Name)
		}
		q := pr.Rot
		if n := q[0]*q[0] + q[1]*q[1] + q[2]*q[2] + q[3]*q[3]; math.Abs(n-1) > 1e-9 {
			t.Fatal("prop rotation not normalised")
		}
		for _, b := range p.Buildings() {
			if b.Footprint().Contains(Vec2{pr.Pos[0], pr.Pos[2]}, 0) {
				t.Fatalf("prop %s inside a building footprint", k.Name)
			}
		}
	}
}

func TestPropKindTable(t *testing.T) {
	kinds := PropKinds()
	for i, k := range kinds {
		if int(k.ID) != i || k.Name == "" || k.Mass <= 0 || k.Size[0] <= 0 || k.Size[1] <= 0 || k.Size[2] <= 0 {
			t.Errorf("bad prop kind %+v", k)
		}
		density := k.Mass / (k.Size[0] * k.Size[1] * k.Size[2])
		if density > 3000 || density < 5 {
			t.Errorf("%s: implausible bulk density %.0f kg/m³", k.Name, density)
		}
	}
	if _, err := json.Marshal(kinds); err != nil {
		t.Fatal(err)
	}
}

func TestRoadMeshes(t *testing.T) {
	p := testPlan(t, 7)
	var meshes, tris int
	for cz := int32(-8); cz < 8; cz++ {
		for cx := int32(-8); cx < 8; cx++ {
			for _, m := range p.RoadMeshesIn(world.ChunkCoord{X: cx, Z: cz}) {
				meshes++
				nv := len(m.Pos) / 3
				if len(m.Pos)%3 != 0 || len(m.Nrm) != len(m.Pos) || len(m.Idx)%3 != 0 {
					t.Fatal("malformed mesh arrays")
				}
				if m.Flags&MeshHasColor != 0 && len(m.Col) != 4*nv {
					t.Fatal("colour array length")
				}
				for _, i := range m.Idx {
					if int(i) >= nv {
						t.Fatal("index out of range")
					}
				}
				for k := 0; k < len(m.Pos); k += 3 {
					// chunk-local: within the chunk (plus a piece overhang)
					if m.Pos[k] < -12 || m.Pos[k] > 76 || m.Pos[k+2] < -12 || m.Pos[k+2] > 76 {
						t.Fatalf("vertex %v not chunk-local", m.Pos[k:k+3])
					}
				}
				for k := 0; k < len(m.Nrm); k += 3 {
					n := math.Sqrt(float64(m.Nrm[k]*m.Nrm[k] + m.Nrm[k+1]*m.Nrm[k+1] + m.Nrm[k+2]*m.Nrm[k+2]))
					if math.Abs(n-1) > 1e-3 {
						t.Fatal("normal not unit length")
					}
				}
				tris += len(m.Idx) / 3
			}
		}
	}
	if meshes == 0 || tris < 1000 {
		t.Fatalf("too little road furniture: %d meshes, %d triangles", meshes, tris)
	}
}

func TestRoadSurfaceWinding(t *testing.T) {
	// An 8% grade exposes stop lines laid level instead of following the road.
	r := &Road{Pts: []Vec2{{0, 0}, {10, 0}}, S: []float64{0, 10}, H: []float64{0, 0.8}, spec: specOf(Collector), BulbR: 8}
	p := testRoadPlan(r)
	for _, tc := range []struct {
		name string
		pc   meshPiece
	}{
		{"centre", meshPiece{kind: pieceMarking, s0: 6, s1: 9}},
		{"stop", meshPiece{kind: pieceStopLine, side: -1, s0: 4, s1: 4.4}},
		{"left", meshPiece{kind: pieceKerb, side: -1, edge: r.kerbEdge(-1), s0: 0, s1: 8}},
		{"right", meshPiece{kind: pieceKerb, side: 1, edge: r.kerbEdge(1), s0: 0, s1: 8}},
		{"turning circle", meshPiece{kind: pieceBulbKerb, s0: 0, s1: math.Pi}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var mb meshBuilder
			switch tc.pc.kind {
			case pieceKerb:
				p.kerbStrip(&mb, tc.pc)
			case pieceBulbKerb:
				p.bulbKerb(&mb, tc.pc)
			default:
				p.markStrip(&mb, tc.pc, [4]uint8{})
				for i := 0; i < len(mb.m.Pos); i += 3 {
					// At the stop line's outer end (|z| = 3.2), the 1 m
					// terrain triangles interpolate between asphalt at 3 m
					// and the 120 mm verge at 4 m. Keep the analytic 8%
					// slope and test the 10 mm lift above that surface.
					verge := kerbHeight * max(0, math.Abs(float64(mb.m.Pos[i+2]))-3)
					if lift := float64(mb.m.Pos[i+1]-0.08*mb.m.Pos[i]) - verge; math.Abs(lift-0.01) > 1e-5 {
						t.Errorf("paint offset %.4f m, want 1 cm", lift)
					}
				}
			}
			m := mb.m
			var tops int
			for i := 0; i < len(m.Idx); i += 3 {
				a, b, c := 3*m.Idx[i], 3*m.Idx[i+1], 3*m.Idx[i+2]
				if m.Nrm[a+1] == 0 { // vertical kerb wall
					continue
				}
				// Godot front faces wind clockwise as seen from above.
				area := (m.Pos[b]-m.Pos[a])*(m.Pos[c+2]-m.Pos[a+2]) - (m.Pos[b+2]-m.Pos[a+2])*(m.Pos[c]-m.Pos[a])
				if area <= 0 || m.Nrm[a+1] < 0.99 {
					t.Fatalf("triangle %d faces down, projected area %f normal Y %f", i/3, area, m.Nrm[a+1])
				}
				tops++
			}
			if tops == 0 {
				t.Fatal("no top surface")
			}
		})
	}
}

func TestDegenerateConfigs(t *testing.T) {
	cases := []struct {
		name string
		cfg  world.Config
		base HeightFunc
	}{
		{"flat", testConfig(3), func(x, z float64) float64 { return 0 }},
		{"unbounded", func() world.Config { c := testConfig(3); c.SizeM = 0; return c }(), hills(3)},
		{"tiny", func() world.Config { c := testConfig(3); c.SizeM = 300; return c }(), hills(3)},
		{"zero knobs", world.Config{Seed: 9, SizeM: 1000}, hills(9)},
		{"steep", testConfig(4), func(x, z float64) float64 { return 60 * math.Sin(x/40) * math.Cos(z/37) }},
		{"wet", func() world.Config { c := testConfig(5); c.WaterCoverage = 0.4; return c }(), hills(5)},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			p := NewPlan(tc.cfg, tc.base)
			_ = p.Summary()
			for _, b := range p.Buildings() {
				if _, err := b.StructureModel(true, 9.81); err != nil {
					t.Fatal(err)
				}
			}
			h := p.Height(1, 2, tc.base(1, 2))
			if math.IsNaN(h) || math.IsInf(h, 0) {
				t.Fatal("bad height")
			}
		})
	}
}

func BenchmarkNewPlan1km2(b *testing.B) {
	cfg := testConfig(7)
	base := hills(7)
	b.ReportAllocs()
	var p *Plan
	for b.Loop() {
		p = NewPlan(cfg, base)
	}
	b.ReportMetric(float64(len(p.Buildings())), "buildings")
}

func BenchmarkHeight(b *testing.B) {
	p := testPlan(b, 7)
	base := hills(7)
	c := p.Center()
	b.ReportAllocs()
	i := 0
	for b.Loop() {
		x, z := c.X+float64(i%200)-100, c.Z+float64(i/200%200)-100
		p.Height(x, z, base(x, z))
		i++
	}
}
