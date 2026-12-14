package settle_test

import (
	"fmt"
	"math"
	"os"
	"testing"

	"ultrareal/core/region"
	"ultrareal/core/settle"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// This check uses only the published plan and the original generator. In
// particular, a Parent or Junction field is never evidence of connectivity.
func TestJourneyGeometry(t *testing.T) {
	if os.Getenv("ULTRAREAL_REGION_REVIEW") != "1" {
		t.Skip("set ULTRAREAL_REGION_REVIEW=1 to evaluate production erosion")
	}
	for _, seed := range []uint64{7, 42} {
		t.Run(fmt.Sprint(seed), func(t *testing.T) {
			cfg := world.DefaultConfig("region", seed)
			cfg.SizeM, cfg.TerrainElevation, cfg.WaterCoverage, cfg.Persistence = 4096, .25, .12, 0
			g, err := terrain.New(cfg, terrain.Options{})
			if err != nil {
				t.Fatal(err)
			}
			p, err := settle.NewRegionPlan(t.Context(), g)
			if err != nil {
				t.Fatal(err)
			}
			sel, err := region.Select(t.Context(), g)
			if err != nil {
				t.Fatal(err)
			}
			info := p.Region()
			selected := -1
			for i, alt := range sel.Alternatives[:sel.Count] {
				if info != nil && info.Sites == alt.Sites && info.ID == sel.RegionID {
					selected = i
				}
			}
			if selected < 0 {
				t.Fatal("sites absent from R1 selection")
			}
			t.Logf("R1 rank=%d links=%v homes=%d roads=%d", selected+1, info.Links, len(p.Buildings()), len(p.Roads()))
			checkNetwork(t, p)
			checkReserves(t, p, g)
		})
	}
}

type segment struct {
	a, b   settle.Vec2
	ya, yb float64
	road   int
}

// Find segment contacts independently, including a T-junction at an
// interior point of a longer segment. Positive collinear overlap is invalid.
func contact(a, b segment) (float64, float64, bool) {
	u, v, w := a.b.Sub(a.a), b.b.Sub(b.a), b.a.Sub(a.a)
	d := u.Cross(v)
	if math.Abs(d) > 1e-9 {
		x, y := w.Cross(v)/d, w.Cross(u)/d
		if x >= 0 && y >= 0 && x <= 1 && y <= 1 {
			return x, y, true
		}
	} else if math.Abs(w.Cross(u)) < 1e-8 {
		x, y := w.Dot(u)/u.Dot(u), b.b.Sub(a.a).Dot(u)/u.Dot(u)
		if min(1, max(x, y))-max(0, min(x, y)) > 1e-7 {
			return -1, -1, true
		}
	}
	// Also catch small gaps between endpoint and segment.
	for _, x := range []float64{0, 1} {
		q := a.a.Lerp(a.b, x)
		y := max(0, min(1, q.Sub(b.a).Dot(v)/v.Dot(v)))
		if q.Dist(b.a.Lerp(b.b, y)) <= .02 {
			return x, y, true
		}
		q = b.a.Lerp(b.b, x)
		y = max(0, min(1, q.Sub(a.a).Dot(u)/u.Dot(u)))
		if q.Dist(a.a.Lerp(a.b, y)) <= .02 {
			return y, x, true
		}
	}
	return 0, 0, false
}

func checkNetwork(t *testing.T, p *settle.Plan) {
	roads := p.Roads()
	if len(roads) < 6 || len(roads) > 96 {
		t.Fatalf("road count %d", len(roads))
	}
	var edges []segment
	adj := make([][]int, len(roads))
	seen := map[world.EntityID]bool{}
	for i, r := range roads {
		if len(r.Pts) < 2 || len(r.Pts) != len(r.H) || len(r.S) != len(r.Pts) || r.S[0] != 0 || r.ID == 0 || seen[r.ID] {
			t.Fatalf("bad road %d id=%d", i, r.ID)
		}
		seen[r.ID] = true
		if i == 0 {
			a, d := r.Pts[0], r.Pts[1].Sub(r.Pts[0])
			if r.Class != settle.Collector || !(math.Abs(a.X) == 2048 && d.Z == 0 || math.Abs(a.Z) == 2048 && d.X == 0) {
				t.Fatalf("bad portal %v heading %v", a, d)
			}
		}
		worst := 0.0
		for j := 1; j < len(r.Pts); j++ {
			e := segment{r.Pts[j-1], r.Pts[j], r.H[j-1], r.H[j], i}
			run := e.a.Dist(e.b)
			if !(run > 0 && math.Abs(run-(r.S[j]-r.S[j-1])) < 1e-7) {
				t.Fatalf("road %d S[%d]", i, j)
			}
			worst = max(worst, math.Abs(e.yb-e.ya)/run)
			for k, b := range edges {
				if b.road == i && k == len(edges)-1 {
					continue
				}
				x, y, hit := contact(e, b)
				if !hit {
					continue
				}
				if x < 0 || b.road == i {
					t.Fatalf("road %d overlaps %d near %v", i, b.road, e.a)
				}
				q := e.a.Lerp(e.b, x)
				end := func(s *settle.Road) bool { return min(q.Dist(s.Pts[0]), q.Dist(s.Pts[len(s.Pts)-1])) <= .02 }
				dh := math.Abs(e.ya + x*(e.yb-e.ya) - b.ya - y*(b.yb-b.ya))
				if !(dh <= .02) || !end(r) && !end(roads[b.road]) {
					t.Fatalf("unmodelled intersection %d x %d at %v dh=%g", i, b.road, q, dh)
				}
				adj[i] = append(adj[i], b.road)
				adj[b.road] = append(adj[b.road], i)
			}
			edges = append(edges, e)
		}
		limit := .10
		if r.Class == settle.Collector {
			limit = .08
			if r.CarriagewayWidth() != 7 || math.Abs(r.HalfCorridor()-7.1) > 1e-8 {
				t.Fatalf("collector width, road %d", i)
			}
		}
		if !(worst <= limit+1e-9) {
			t.Fatalf("road %d grade %.6f > %.2f", i, worst, limit)
		}
		t.Logf("#%d %d %v -> %v %.2f m, peak %.3f%%", i, r.ID, r.Pts[0], r.Pts[len(r.Pts)-1], r.Length(), 100*worst)
	}
	reached := map[int]bool{}
	queue := []int{0}
	for len(queue) > 0 {
		i := queue[0]
		queue = queue[1:]
		if !reached[i] {
			reached[i] = true
			queue = append(queue, adj[i]...)
		}
	}
	if len(reached) != len(roads) {
		t.Fatalf("roads reached from portal %v", reached)
	}
	for _, site := range p.Region().Sites {
		center := settle.Vec2{X: float64(site.XM), Z: float64(site.ZM)}
		found := false
		for i, b := range p.Buildings() {
			if b.Footprint().C.Dist(center) > float64(site.RadiusM) {
				continue
			}
			l := p.Lots()[b.Lot]
			if l.Building != i || roads[l.Road].Class != settle.Local || len(b.Rooms) == 0 || len(b.Doors) == 0 {
				t.Fatalf("home %d lacks local frontage or interior", b.ID)
			}
			for _, c := range b.Footprint().Corners() {
				u, _ := l.Box.Local(c)
				if math.Abs(u) > l.Box.HU-1.5+1e-6 {
					t.Fatalf("home %d side clearance %.3f", b.ID, l.Box.HU-math.Abs(u))
				}
			}
			found = true
		}
		if !found {
			t.Fatalf("no house at %v", center)
		}
	}
}

func checkReserves(t *testing.T, p *settle.Plan, g *terrain.Generator) {
	samples := 0
	cut := 0.0
	for i, r := range p.Roads() {
		w := r.HalfCorridor()
		test := func(q settle.Vec2, center bool, design float64) {
			if math.Max(math.Abs(q.X), math.Abs(q.Z)) > 2048+1e-7 {
				t.Fatalf("road %d leaves world at %v", i, q)
			}
			s, err := g.Sample(t.Context(), q.X, q.Z)
			if err != nil {
				t.Fatal(err)
			}
			graded := p.Height(q.X, q.Z, s.Height)
			if s.Channel > .5 || min(s.Height, graded) < float64(float32(s.Water))+.15 || math.IsNaN(graded) {
				t.Fatalf("road %d wet/invalid at %v raw=%g final=%g water=%g", i, q, s.Height, graded, s.Water)
			}
			if p.VegetationFactor(q.X, q.Z) != 0 {
				t.Fatalf("vegetation on road %d at %v", i, q)
			}
			if center {
				cut = max(cut, math.Abs(graded-s.Height), math.Abs(design-s.Height))
				if cut > 2+1e-6 || p.Surface(q.X, q.Z) != settle.SurfaceAsphalt {
					t.Fatalf("road %d invalid centre %v cut/fill %.3f", i, q, cut)
				}
				for _, lot := range p.Lots() {
					if lot.Box.Dist(q) < w-.02 {
						t.Fatalf("lot %d overlaps road %d at %v by %.3f m", lot.ID, i, q, w-lot.Box.Dist(q))
					}
				}
			}
			samples++
		}
		for j := 1; j < len(r.Pts); j++ {
			a, b := r.Pts[j-1], r.Pts[j]
			normal := b.Sub(a).Norm().Perp()
			n, m := int(math.Ceil(a.Dist(b)/0.75)), int(math.Ceil(w/0.75))
			for k := 0; k <= n; k++ {
				f := float64(k) / float64(n)
				c := a.Lerp(b, f)
				for u := -m; u <= m; u++ {
					test(c.Add(normal.Scale(w*float64(u)/float64(m))), u == 0, r.H[j-1]+f*(r.H[j]-r.H[j-1]))
				}
			}
		}
		// Check the circular caps at junctions, including the outside of turns.
		for _, q := range []settle.Vec2{r.Pts[0], r.Pts[len(r.Pts)-1]} {
			if i == 0 && q == r.Pts[0] {
				continue
			}
			outer := w
			if r.CulDeSac && q == r.Pts[len(r.Pts)-1] {
				outer = r.BulbR + r.Verge() + r.Sidewalk() + 0.3
			}
			for radius := outer; radius > 0; radius -= 0.75 {
				n := int(math.Ceil(2 * math.Pi * radius))
				for j := range n {
					test(q.Add(settle.Vec2{X: radius}.Rotate(2*math.Pi*float64(j)/float64(n))), false, 0)
				}
			}
		}
	}
	t.Logf("%d dry reserve samples, max centre cut/fill %.4f m", samples, cut)
}
