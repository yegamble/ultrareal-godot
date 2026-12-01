package veg

import (
	"context"
	"math"
	"math/rand/v2"
	"reflect"
	"sync"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

func area(r int32) []world.ChunkCoord {
	var cs []world.ChunkCoord
	for z := -r; z < r; z++ {
		for x := -r; x < r; x++ {
			cs = append(cs, world.ChunkCoord{X: x, Z: z})
		}
	}
	return cs
}

func TestDeterministicAndSeedSensitive(t *testing.T) {
	a, _ := newGen(t, forestCfg(1), Options{})
	b, _ := newGen(t, forestCfg(1), Options{})
	c, _ := newGen(t, forestCfg(2), Options{})
	diff := 0
	for _, cc := range area(2) {
		pa, pb, pc := chunkPlants(t, a, cc, 0), chunkPlants(t, b, cc, 0), chunkPlants(t, c, cc, 0)
		if len(pa) == 0 {
			t.Fatalf("forest chunk %v is empty", cc)
		}
		if !reflect.DeepEqual(pa, pb) {
			t.Fatalf("chunk %v differs between identical generators", cc)
		}
		if !reflect.DeepEqual(pa, pc) {
			diff++
		}
	}
	if diff == 0 {
		t.Fatal("seed does not influence vegetation")
	}
}

func TestOrderAndGoroutineIndependence(t *testing.T) {
	cfg := forestCfg(9)
	ref, _ := newGen(t, cfg, Options{})
	cs := area(3)
	want := map[world.ChunkCoord][]proto.Plant{}
	for _, c := range cs {
		want[c] = chunkPlants(t, ref, c, 0)
	}
	// A fresh generator over a terrain with a tiny region cache (forcing
	// evictions/recomputation), chunks shuffled across 8 goroutines.
	tg, err := terrain.New(cfg, terrain.Options{ErosionIterations: 1, RegionCellM: 64, RegionCache: 4})
	if err != nil {
		t.Fatal(err)
	}
	g, err := NewGenerator(cfg, tg, tg.HasSea(), Options{})
	if err != nil {
		t.Fatal(err)
	}
	order := append([]world.ChunkCoord(nil), cs...)
	rand.New(rand.NewPCG(4, 4)).Shuffle(len(order), func(i, j int) { order[i], order[j] = order[j], order[i] })
	var (
		mu  sync.Mutex
		got = map[world.ChunkCoord][]proto.Plant{}
		wg  sync.WaitGroup
	)
	work := make(chan world.ChunkCoord)
	for w := 0; w < 8; w++ {
		wg.Go(func() {
			for c := range work {
				ps, err := g.AppendChunk(context.Background(), c, 0, nil, nil, nil)
				if err != nil {
					t.Error(err)
					return
				}
				mu.Lock()
				got[c] = ps
				mu.Unlock()
			}
		})
	}
	for _, c := range order {
		work <- c
	}
	close(work)
	wg.Wait()
	for _, c := range cs {
		if !reflect.DeepEqual(want[c], got[c]) {
			t.Fatalf("chunk %v depends on generation order/concurrency", c)
		}
	}
}

type worldPlant struct {
	x, z float64
	sp   uint16
	c    world.ChunkCoord
}

func collect(t *testing.T, g *Generator, cs []world.ChunkCoord, layer Layer) []worldPlant {
	var out []worldPlant
	for _, c := range cs {
		for _, p := range chunkPlants(t, g, c, 0) {
			if g.species[p.Species].Layer != layer {
				continue
			}
			x, z := worldPos(c, p)
			out = append(out, worldPlant{x, z, p.Species, c})
		}
	}
	return out
}

func TestSpacingHoldsAcrossChunkBorders(t *testing.T) {
	for _, cl := range []float64{0.3, 0.5, 0.95} {
		cfg := forestCfg(5)
		cfg.Climate, cfg.VegetationDensity = cl, 1
		g, _ := newGen(t, cfg, Options{})
		cs := area(2)
		for _, layer := range []Layer{LayerTree, LayerShrub} {
			ps := collect(t, g, cs, layer)
			if len(ps) < 50 {
				t.Fatalf("climate %v layer %v: only %d plants", cl, layer, len(ps))
			}
			cross, minRatio := 0, math.Inf(1)
			for i := range ps {
				for j := i + 1; j < len(ps); j++ {
					a, b := &ps[i], &ps[j]
					dx, dz := a.x-b.x, a.z-b.z
					d2 := dx*dx + dz*dz
					if d2 > maxTreeSpacing*maxTreeSpacing {
						continue
					}
					need := 0.5 * (g.species[a.sp].SpacingM + g.species[b.sp].SpacingM)
					d := math.Sqrt(d2)
					if a.c != b.c {
						cross++
					}
					minRatio = math.Min(minRatio, d/need)
					if d < need-1e-4 { // float32 chunk-local positions
						t.Fatalf("climate %v: %v plants %v (%v) and %v (%v) %.3f m apart, minimum %.2f",
							cl, layer, a.c, g.species[a.sp].Name, b.c, g.species[b.sp].Name, d, need)
					}
				}
			}
			if cross == 0 {
				t.Fatalf("climate %v layer %v: no close pair spans a chunk border; test is vacuous", cl, layer)
			}
			t.Logf("climate %v %v: %d plants, %d close cross-border pairs, min distance/required %.3f", cl, layer, len(ps), cross, minRatio)
		}
	}
}

func TestEachPlantInExactlyOneChunk(t *testing.T) {
	g, _ := newGen(t, forestCfg(3), Options{})
	seen := map[[2]float64]world.ChunkCoord{}
	for _, c := range area(2) {
		x0, z0 := c.Origin()
		for _, p := range chunkPlants(t, g, c, 0) {
			if p.Pos[0] < 0 || p.Pos[0] >= 64 || p.Pos[2] < 0 || p.Pos[2] >= 64 {
				t.Fatalf("plant outside its chunk: %v", p.Pos)
			}
			k := [2]float64{x0 + float64(p.Pos[0]), z0 + float64(p.Pos[2])}
			if o, dup := seen[k]; dup {
				t.Fatalf("plant at %v emitted by %v and %v", k, o, c)
			}
			seen[k] = c
		}
	}
}

func TestDensityMonotoneInKnob(t *testing.T) {
	cs := area(2)
	prev := [numLayers]int{}
	prevTotal := -1
	for i, k := range []float64{0, 0.25, 0.5, 0.75, 1} {
		cfg := forestCfg(8)
		cfg.Climate, cfg.VegetationDensity = 0.5, k
		g, _ := newGen(t, cfg, Options{})
		var n [numLayers]int
		total := 0
		for _, c := range cs {
			for _, p := range chunkPlants(t, g, c, 0) {
				n[g.species[p.Species].Layer]++
				total++
			}
		}
		t.Logf("vegetation_density %.2f: trees %d shrubs %d ground %d", k, n[LayerTree], n[LayerShrub], n[LayerGround])
		if k == 0 && total != 0 {
			t.Fatalf("density 0 must be barren, got %d plants", total)
		}
		if i > 0 && (n[LayerTree] <= prev[LayerTree] || total <= prevTotal) {
			t.Fatalf("density not monotone at %v: trees %d (prev %d), total %d (prev %d)", k, n[LayerTree], prev[LayerTree], total, prevTotal)
		}
		prev, prevTotal = n, total
	}
}

func TestLODSubsetsKeepIndices(t *testing.T) {
	g, _ := newGen(t, forestCfg(4), Options{})
	d := &Destroyed{}
	d.Add(0)
	d.Add(7)
	for _, c := range area(1) {
		full, err := g.AppendChunk(context.Background(), c, 0, nil, d, nil)
		if err != nil {
			t.Fatal(err)
		}
		nTrees := 0
		for nTrees < len(full) && g.species[full[nTrees].Species].Tree {
			nTrees++
		}
		for _, p := range full[nTrees:] {
			if g.species[p.Species].Tree {
				t.Fatal("trees must come first")
			}
		}
		prevLen := len(full)
		for lod := uint8(1); lod <= 3; lod++ {
			sub, err := g.AppendChunk(context.Background(), c, lod, nil, d, nil)
			if err != nil {
				t.Fatal(err)
			}
			if len(sub) > prevLen || len(sub) < nTrees {
				t.Fatalf("lod %d: %d plants (lod0 %d, trees %d)", lod, len(sub), len(full), nTrees)
			}
			for i := range sub {
				if !reflect.DeepEqual(sub[i], full[i]) {
					t.Fatalf("lod %d index %d differs from lod 0: %+v vs %+v", lod, i, sub[i], full[i])
				}
			}
			if lod == 3 && len(sub) != nTrees {
				t.Fatalf("lod 3 should carry only trees: %d vs %d", len(sub), nTrees)
			}
			prevLen = len(sub)
		}
		if len(full) > 7 && (full[0].State != 1 || full[7].State != 1 || full[1].State != 0) {
			t.Fatal("destroyed state not applied by index")
		}
	}
}

func TestHeightsFollowFinalTerrain(t *testing.T) {
	cfg := forestCfg(6)
	g, tg := newGen(t, cfg, Options{})
	c := world.ChunkCoord{X: 1, Z: -1}
	edits := []terrain.Edit{{X: 64 + 30, Y: 0, Z: -64 + 30, Radius: 20, Delta: -3}}
	for lod := uint8(0); lod <= 3; lod++ {
		var tile terrain.Tile
		if err := tg.GenerateTile(context.Background(), c, lod, nil, edits, &tile); err != nil {
			t.Fatal(err)
		}
		sec := tile.Section()
		ps, err := g.AppendChunk(context.Background(), c, lod, sec, nil, nil)
		if err != nil {
			t.Fatal(err)
		}
		for _, p := range ps {
			if want := heightAt(sec, float64(p.Pos[0]), float64(p.Pos[2])); math.Abs(float64(p.Pos[1]-want)) > 1e-3 {
				t.Fatalf("lod %d: y %v, want %v", lod, p.Pos[1], want)
			}
		}
		if lod == 0 {
			// Inside the crater the plants follow the edited ground.
			for _, p := range ps {
				dx, dz := float64(p.Pos[0])-30, float64(p.Pos[2])-30
				if dx*dx+dz*dz < 25 {
					h, _ := tg.Height(context.Background(), 64+float64(p.Pos[0]), -64+float64(p.Pos[2]))
					if float64(p.Pos[1]) > h-1 {
						t.Fatalf("plant in a 3 m crater at %v not lowered: y %v, generated ground %v", p.Pos, p.Pos[1], h)
					}
				}
			}
		}
	}
	// Bilinear interpolation reproduces sample heights exactly at nodes.
	sec := &proto.Terrain{N: 3, Heights: []float32{0, 1, 2, 3, 4, 5, 6, 7, 8}}
	if heightAt(sec, 32, 32) != 4 || heightAt(sec, 16, 0) != 0.5 || heightAt(sec, 64, 64) != 8 {
		t.Fatal("heightAt")
	}
}

func TestNothingUnderWaterAndRiparianStructure(t *testing.T) {
	// A wet temperate world: rivers, lakes and sea. Scan chunks until enough
	// water is found; nothing may stand in water, reeds and alders line it.
	cfg := world.DefaultConfig("custom", 77)
	cfg.Climate, cfg.WaterCoverage, cfg.VegetationDensity = 0.55, 0.3, 0.8
	g, tg := newGen(t, cfg, Options{})
	ctx := context.Background()
	var reeds, riparianTrees, trees, wetChunks int
	for cz := int32(-8); cz < 8 && wetChunks < 12; cz++ {
		for cx := int32(-8); cx < 8 && wetChunks < 12; cx++ {
			c := world.ChunkCoord{X: cx, Z: cz}
			x0, z0 := c.Origin()
			wet := false
			for _, o := range [][2]float64{{8, 8}, {32, 32}, {56, 56}, {8, 56}, {56, 8}} {
				s, _ := tg.Sample(ctx, x0+o[0], z0+o[1])
				if s.Channel > 0.3 || (!math.IsNaN(s.Lake) && s.Height < s.Lake+1) || (tg.HasSea() && s.Height < 1) {
					wet = true
				}
			}
			if !wet {
				continue
			}
			wetChunks++
			for _, p := range chunkPlants(t, g, c, 0) {
				x, z := worldPos(c, p)
				s, _ := tg.Sample(ctx, x, z)
				sp := g.species[p.Species]
				under := (!math.IsNaN(s.Lake) && s.Height < s.Lake) || (tg.HasSea() && s.Height < 0)
				if under || s.Channel > 0.7 {
					t.Fatalf("%s at (%.1f, %.1f) stands in water (h %.2f lake %.2f channel %.2f)", sp.Name, x, z, s.Height, s.Lake, s.Channel)
				}
				if sp.Tree && (s.Channel > 0.45 || (tg.HasSea() && s.Height < 0.3)) {
					t.Fatalf("tree %s in a stream bed / on the waterline at (%.1f, %.1f)", sp.Name, x, z)
				}
				switch {
				case p.Species == Reed:
					reeds++
				case sp.Tree:
					trees++
					if p.Species == Alder {
						riparianTrees++
					}
				}
			}
		}
	}
	if wetChunks < 4 {
		t.Fatalf("test world has too little water (%d chunks)", wetChunks)
	}
	t.Logf("%d wet chunks: %d reeds, %d trees of which %d alders", wetChunks, reeds, trees, riparianTrees)
	if reeds == 0 || riparianTrees == 0 {
		t.Fatal("no riparian vegetation along water")
	}
}

func TestSpeciesFollowClimateAndAltitude(t *testing.T) {
	share := func(cl float64, kinds ...string) float64 {
		cfg := forestCfg(12)
		cfg.Climate = cl
		g, _ := newGen(t, cfg, Options{})
		n, m := 0, 0
		for _, c := range area(2) {
			for _, p := range chunkPlants(t, g, c, 0) {
				sp := g.species[p.Species]
				if !sp.Tree {
					continue
				}
				n++
				for _, k := range kinds {
					if sp.Kind == k {
						m++
					}
				}
			}
		}
		if n == 0 {
			return -1
		}
		return float64(m) / float64(n)
	}
	if b := share(0.3, "conifer"); b < 0.5 {
		t.Fatalf("boreal climate: conifer share %v", b)
	}
	if tmp := share(0.5, "broadleaf"); tmp < 0.6 {
		t.Fatalf("temperate lowland: broadleaf share %v", tmp)
	}
	if tr := share(0.95, "palm", "broadleaf"); tr < 0.99 {
		t.Fatalf("tropics: tropical share %v", tr)
	}
	// Altitude: a mountainous temperate world; conifers dominate high up
	// and no trees grow above the tree line.
	cfg := world.DefaultConfig("region", 31)
	cfg.Climate, cfg.TerrainElevation, cfg.VegetationDensity = 0.5, 1, 0.9
	g, tg := newGen(t, cfg, Options{})
	type bucket struct{ conifer, broad int }
	var low, high bucket
	aboveTL, scanned := 0, 0
	ctx := context.Background()
	nLow, nHigh := 0, 0
	for cz := int32(-200); cz < 200; cz += 3 {
		for cx := int32(-200); cx < 200; cx += 3 {
			c := world.ChunkCoord{X: cx, Z: cz}
			x0, z0 := c.Origin()
			s, _ := tg.Sample(ctx, x0+32, z0+32)
			switch {
			case s.Height > 50 && s.Height < 300 && nLow < 30:
				nLow++
			case s.Height > 900 && nHigh < 30:
				nHigh++
			default:
				continue
			}
			scanned++
			for _, p := range chunkPlants(t, g, c, 0) {
				sp := g.species[p.Species]
				if !sp.Tree {
					continue
				}
				x, z := worldPos(c, p)
				h, _ := tg.Height(ctx, x, z)
				if h > g.treeLine+1 {
					aboveTL++
				}
				var b *bucket
				switch {
				case s.Height < 300:
					b = &low
				case s.Height > 900:
					b = &high
				default:
					continue
				}
				if sp.Kind == "conifer" {
					b.conifer++
				} else {
					b.broad++
				}
			}
		}
	}
	t.Logf("tree line %.0f m; low: %+v high: %+v", g.treeLine, low, high)
	if aboveTL > 0 {
		t.Fatalf("%d trees above the tree line", aboveTL)
	}
	if high.conifer+high.broad < 20 || low.conifer+low.broad < 20 {
		t.Fatalf("too few trees to compare altitudes: low %+v high %+v", low, high)
	}
	fl := float64(low.conifer) / float64(low.conifer+low.broad)
	fh := float64(high.conifer) / float64(high.conifer+high.broad)
	if fh <= fl+0.2 {
		t.Fatalf("conifer share should rise with altitude: low %.2f high %.2f", fl, fh)
	}
}

func TestSettlementExclusion(t *testing.T) {
	cfg := world.DefaultConfig("suburb", 7)
	tg, err := terrain.New(cfg, fastTerrain)
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	base := func(x, z float64) float64 { h, _ := tg.Height(ctx, x, z); return h }
	plan := settle.NewPlan(cfg, base)
	g, err := NewGenerator(cfg, tg, tg.HasSea(), Options{Factor: plan.VegetationFactor})
	if err != nil {
		t.Fatal(err)
	}
	bs := plan.Buildings()
	if len(bs) < 10 {
		t.Fatalf("plan has %d buildings", len(bs))
	}
	chunks := map[world.ChunkCoord]bool{}
	for _, b := range bs[:12] {
		chunks[world.ChunkOf(b.Origin[0], b.Origin[2])] = true
	}
	var yardTrees, yardArea, wildTrees, wildArea float64
	plants := 0
	for c := range chunks {
		x0, z0 := c.Origin()
		for _, p := range chunkPlants(t, g, c, 0) {
			plants++
			x, z := worldPos(c, p)
			if f := plan.VegetationFactor(x, z); f <= 0 {
				t.Fatalf("%s on cleared ground at (%.2f, %.2f)", g.species[p.Species].Name, x, z)
			}
			if s := plan.Surface(x, z); s == settle.SurfaceAsphalt || s == settle.SurfaceSidewalk {
				t.Fatalf("plant on road/sidewalk at (%.2f, %.2f)", x, z)
			}
			if g.species[p.Species].Tree {
				for _, o := range [][2]float64{{1, 0}, {-1, 0}, {0, 1}, {0, -1}} {
					if plan.Cleared(x+o[0], z+o[1]) {
						t.Fatalf("tree trunk within 1 m of cleared ground at (%.2f, %.2f)", x, z)
					}
				}
			}
		}
		// Yard vs natural ground tree density.
		ts := 0
		for _, p := range chunkPlants(t, g, c, 0) {
			if g.species[p.Species].Tree {
				x, z := worldPos(c, p)
				if f := plan.VegetationFactor(x, z); f > 0 && f < 0.5 {
					yardTrees++
				} else if f >= 1 {
					wildTrees++
				}
				ts++
			}
		}
		for z := z0 + 1; z < z0+64; z += 2 {
			for x := x0 + 1; x < x0+64; x += 2 {
				if f := plan.VegetationFactor(x, z); f > 0 && f < 0.5 {
					yardArea += 4
				} else if f >= 1 {
					wildArea += 4
				}
			}
		}
	}
	if plants == 0 || yardArea == 0 {
		t.Fatal("settlement chunks without plants or yards")
	}
	yd := yardTrees / yardArea * 1e4
	wd := wildTrees / math.Max(wildArea, 1) * 1e4
	t.Logf("trees/ha: yards %.0f (%.0f m²), natural %.0f (%.0f m²)", yd, yardArea, wd, wildArea)
	if yardTrees == 0 {
		t.Fatal("no yard trees at all")
	}
	if wildArea > 2000 && yd > 0.5*wd {
		t.Fatalf("yard trees not sparse: %.0f/ha vs %.0f/ha natural", yd, wd)
	}
}

func TestAppendChunkAllocationFree(t *testing.T) {
	if raceEnabled {
		t.Skip("allocation counts are not meaningful under -race")
	}
	g, _ := newGen(t, forestCfg(2), Options{})
	c := world.ChunkCoord{X: 0, Z: 1}
	dst := chunkPlants(t, g, c, 0)
	allocs := testing.AllocsPerRun(20, func() {
		var err error
		dst, err = g.AppendChunk(context.Background(), c, 0, nil, nil, dst[:0])
		if err != nil {
			t.Fatal(err)
		}
	})
	if allocs != 0 {
		t.Fatalf("%v allocations per chunk in steady state", allocs)
	}
}

func TestSpeciesTableConsistent(t *testing.T) {
	tab := SpeciesTable()
	if len(tab) != int(numSpecies) {
		t.Fatalf("%d species", len(tab))
	}
	kinds := map[string]int{}
	for i, s := range tab {
		if int(s.ID) != i {
			t.Fatalf("species %s has ID %d at %d", s.Name, s.ID, i)
		}
		if !(s.TempC[0] < s.TempC[1] && s.TempC[1] < s.TempC[2] && s.Moisture[0] < s.Moisture[1] && s.Moisture[1] < s.Moisture[2]) {
			t.Fatalf("%s: ranges not ordered", s.Name)
		}
		if s.Tree != (s.Layer == LayerTree) || (s.Layer == LayerTree && s.SpacingM > maxTreeSpacing) || (s.Layer == LayerShrub && s.SpacingM > maxShrubSpacing) {
			t.Fatalf("%s: layer/spacing inconsistent", s.Name)
		}
		if s.Scale[0] <= 0 || s.Scale[0] >= s.Scale[1] || s.HeightM <= 0 {
			t.Fatalf("%s: geometry", s.Name)
		}
		kinds[s.Kind]++
	}
	if kinds["broadleaf"] < 2 || kinds["conifer"] < 2 || kinds["shrub"] < 1 || kinds["grass"] < 1 || kinds["reed"] < 1 {
		t.Fatalf("species mix %v", kinds)
	}
}
