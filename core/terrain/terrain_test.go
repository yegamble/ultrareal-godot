package terrain

import (
	"bytes"
	"context"
	"fmt"
	"math"
	"math/rand/v2"
	"runtime"
	"sync"
	"sync/atomic"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// testOpts keeps tests quick (especially under -race) while exercising the full pipeline
// (routing, MFD accumulation, stream power, thermal, diffusion, infill).
func testOpts() Options {
	if raceEnabled {
		return Options{ErosionIterations: 1, RegionCellM: 64}
	}
	return Options{ErosionIterations: 2}
}

var (
	sharedMu   sync.Mutex
	sharedGens = map[string]*Generator{}
)

// sharedGen returns a generator with testOpts shared between tests (its
// region cache is reused; generators have no other mutable state).
func sharedGen(t testing.TB, preset string, s uint64) *Generator {
	t.Helper()
	sharedMu.Lock()
	defer sharedMu.Unlock()
	k := fmt.Sprint(preset, s)
	if g, ok := sharedGens[k]; ok {
		return g
	}
	o := testOpts()
	o.RegionCache = 64
	g := newGen(t, preset, s, o)
	sharedGens[k] = g
	return g
}

func newGen(t testing.TB, preset string, s uint64, opt Options) *Generator {
	t.Helper()
	g, err := New(world.DefaultConfig(preset, s), opt)
	if err != nil {
		t.Fatal(err)
	}
	return g
}

func tileBytes(t testing.TB, g *Generator, c world.ChunkCoord, lod uint8, edits []Edit) []byte {
	t.Helper()
	var tl Tile
	if err := g.GenerateTile(context.Background(), c, lod, nil, edits, &tl); err != nil {
		t.Fatal(err)
	}
	cd := proto.ChunkData{CX: c.X, CZ: c.Z, LOD: lod, Terrain: tl.Section(), Water: tl.WaterSection()}
	return proto.AppendMessage(nil, 0, &cd)
}

// chunks around the region blend line x = 1024 (chunk 16) and the origin.
func testChunks() []world.ChunkCoord {
	var cs []world.ChunkCoord
	for z := int32(-1); z <= 1; z++ {
		for x := int32(14); x <= 17; x++ {
			cs = append(cs, world.ChunkCoord{X: x, Z: z})
		}
		cs = append(cs, world.ChunkCoord{X: -1, Z: z}, world.ChunkCoord{X: 0, Z: z})
	}
	return cs
}

func TestSameConfigByteIdentical(t *testing.T) {
	a := newGen(t, "region", 11, testOpts())
	b := newGen(t, "region", 11, testOpts())
	other := newGen(t, "region", 12, testOpts())
	for _, c := range testChunks()[:6] {
		for lod := uint8(0); lod <= MaxLOD; lod++ {
			ba, bb := tileBytes(t, a, c, lod, nil), tileBytes(t, b, c, lod, nil)
			if !bytes.Equal(ba, bb) {
				t.Fatalf("chunk %v lod %d differs between generators", c, lod)
			}
			if lod == 0 && bytes.Equal(ba, tileBytes(t, other, c, lod, nil)) {
				t.Fatalf("chunk %v identical for different seeds", c)
			}
		}
	}
}

// Full erosion iteration count: deterministic too (no hidden state between
// iterations or regions). Two generators build the same four regions
// concurrently, so under -race (CI) the detector also watches the region
// cache and the erosion workers. Under -race the erosion grid is coarser
// (64 m cells, ~1/16 of the work) but the iteration count is still the
// production one derived from the config.
func TestFullErosionDeterministic(t *testing.T) {
	if testing.Short() {
		t.Skip("full erosion")
	}
	o := Options{}
	if raceEnabled {
		o.RegionCellM = 64
	}
	a := newGen(t, "forest", 5, o)
	b := newGen(t, "forest", 5, o)
	c := world.ChunkCoord{X: 15, Z: 15} // touches 4 regions
	var tiles [2][]byte
	var wg sync.WaitGroup
	for i, g := range []*Generator{a, b} {
		wg.Add(1)
		go func() {
			defer wg.Done()
			tl := &Tile{}
			if err := g.GenerateTile(context.Background(), c, 1, nil, nil, tl); err != nil {
				t.Error(err)
				return
			}
			tiles[i] = proto.AppendMessage(nil, 0, &proto.ChunkData{CX: c.X, CZ: c.Z, LOD: 1, Terrain: tl.Section(), Water: tl.WaterSection()})
		}()
	}
	wg.Wait()
	if len(tiles[0]) == 0 || !bytes.Equal(tiles[0], tiles[1]) {
		t.Fatal("full-erosion tiles differ")
	}
	// A third tile from a warm cache equals the cold ones.
	if !bytes.Equal(tileBytes(t, a, c, 1, nil), tiles[0]) {
		t.Fatal("full-erosion tile differs on a warm cache")
	}
}

func TestGenerationOrderIndependence(t *testing.T) {
	cs := testChunks()
	type key struct {
		c   world.ChunkCoord
		lod uint8
	}
	var keys []key
	for _, c := range cs {
		for _, lod := range []uint8{0, 2} {
			keys = append(keys, key{c, lod})
		}
	}
	ref := newGen(t, "suburb", 3, testOpts())
	want := make(map[key][]byte, len(keys))
	for _, k := range keys {
		want[k] = tileBytes(t, ref, k.c, k.lod, nil)
	}
	for trial := 0; trial < 2; trial++ {
		o := testOpts()
		o.RegionCache = 2 // small cache: forces evict/recompute
		g := newGen(t, "suburb", 3, o)
		order := append([]key(nil), keys...)
		rng := rand.New(rand.NewPCG(uint64(trial), 99))
		rng.Shuffle(len(order), func(i, j int) { order[i], order[j] = order[j], order[i] })
		var wg sync.WaitGroup
		var mu sync.Mutex
		got := make(map[key][]byte)
		next := atomic.Int64{}
		for w := 0; w < 8; w++ {
			wg.Add(1)
			go func() {
				defer wg.Done()
				for {
					i := next.Add(1) - 1
					if int(i) >= len(order) {
						return
					}
					b := tileBytes(t, g, order[i].c, order[i].lod, nil)
					mu.Lock()
					got[order[i]] = b
					mu.Unlock()
				}
			}()
		}
		wg.Wait()
		for _, k := range keys {
			if !bytes.Equal(got[k], want[k]) {
				t.Fatalf("trial %d: chunk %v lod %d differs with shuffled concurrent order", trial, k.c, k.lod)
			}
		}
	}
}

func genTile(t testing.TB, g *Generator, c world.ChunkCoord, lod uint8, edits []Edit) *Tile {
	t.Helper()
	tl := &Tile{}
	if err := g.GenerateTile(context.Background(), c, lod, nil, edits, tl); err != nil {
		t.Fatal(err)
	}
	return tl
}

// checkNeighbour asserts that every sample a shares with neighbour b (b's
// chunk is a's chunk + (dx, dz), dx, dz in {-1, 0, 1}: an edge or a corner)
// is bit-identical in every per-sample array: height, normal, splat, aux.
func checkNeighbour(t *testing.T, a, b *Tile, dx, dz int) {
	t.Helper()
	n := a.N
	if b.N != n {
		t.Fatalf("%v / %v: n %d vs %d", a.Coord, b.Coord, n, b.N)
	}
	shared := 0
	for j := 0; j < n; j++ {
		for i := 0; i < n; i++ {
			bi, bj := i-dx*(n-1), j-dz*(n-1)
			if bi < 0 || bi >= n || bj < 0 || bj >= n {
				continue
			}
			shared++
			ia, ib := j*n+i, bj*n+bi
			switch {
			case math.Float32bits(a.Heights[ia]) != math.Float32bits(b.Heights[ib]):
				t.Fatalf("%v lod %d vs %v: height at (%d,%d): %v vs %v", a.Coord, a.LOD, b.Coord, i, j, a.Heights[ia], b.Heights[ib])
			case !bytes.Equal(int8Bytes(a.Normals[3*ia:3*ia+3]), int8Bytes(b.Normals[3*ib:3*ib+3])):
				t.Fatalf("%v lod %d vs %v: normal at (%d,%d) differs", a.Coord, a.LOD, b.Coord, i, j)
			case !bytes.Equal(a.Splat[4*ia:4*ia+4], b.Splat[4*ib:4*ib+4]):
				t.Fatalf("%v lod %d vs %v: splat at (%d,%d) differs", a.Coord, a.LOD, b.Coord, i, j)
			case a.Aux[ia] != b.Aux[ib]:
				t.Fatalf("%v lod %d vs %v: aux at (%d,%d) %d vs %d", a.Coord, a.LOD, b.Coord, i, j, a.Aux[ia], b.Aux[ib])
			}
		}
	}
	want := n // an edge
	if dx != 0 && dz != 0 {
		want = 1 // a corner
	}
	if shared != want {
		t.Fatalf("%v vs %v: %d shared samples, want %d", a.Coord, b.Coord, shared, want)
	}
}

func int8Bytes(v []int8) []byte {
	b := make([]byte, len(v))
	for i, x := range v {
		b[i] = byte(x)
	}
	return b
}

// checkSharedEdges asserts that the shared edges between a and its +X / +Z
// neighbours are bit-identical in every per-sample array.
func checkSharedEdges(t *testing.T, a, east, north *Tile) {
	t.Helper()
	checkNeighbour(t, a, east, 1, 0)
	checkNeighbour(t, a, north, 0, 1)
}

// TestChunkEdgesBitExact: a chunk and each of its eight neighbours (four
// edges, four corners) agree bit for bit on every shared sample at every
// LOD, with terrain edits that straddle borders, at region seams and far
// from the origin.
func TestChunkEdgesBitExact(t *testing.T) {
	g := sharedGen(t, "region", 21)
	edits := []Edit{{X: 1024, Z: 0, Radius: 6, Delta: -2}, {X: 1080.5, Z: 63.9, Radius: 20, Delta: 3}, {X: 1023.5, Z: -0.25, Radius: 3, Delta: 1.5}}
	for _, c := range []world.ChunkCoord{{X: 15, Z: -1}, {X: 16, Z: 0}, {X: -1, Z: -1}, {X: -40, Z: 37}} {
		for lod := uint8(0); lod <= MaxLOD; lod++ {
			a := genTile(t, g, c, lod, edits)
			for dz := -1; dz <= 1; dz++ {
				for dx := -1; dx <= 1; dx++ {
					if dx == 0 && dz == 0 {
						continue
					}
					b := genTile(t, g, world.ChunkCoord{X: c.X + int32(dx), Z: c.Z + int32(dz)}, lod, edits)
					checkNeighbour(t, a, b, dx, dz)
				}
			}
		}
	}
}

func TestNormalsContinuousAcrossEdge(t *testing.T) {
	// Beyond bit-equality on the shared edge, the normal field must not jump
	// between the last interior column of one chunk and the first of the next.
	g := sharedGen(t, "region", 21)
	a := genTile(t, g, world.ChunkCoord{X: 15, Z: 0}, 0, nil)
	b := genTile(t, g, world.ChunkCoord{X: 16, Z: 0}, 0, nil)
	n := a.N
	maxJump, maxInterior := 0, 0
	for j := 0; j < n; j++ {
		for c := 0; c < 3; c++ {
			d := absI(int(a.Normals[3*(j*n+n-2)+c]) - int(b.Normals[3*(j*n+1)+c])) // across the edge (2 cells)
			maxJump = max(maxJump, d)
			d2 := absI(int(a.Normals[3*(j*n+n-4)+c]) - int(a.Normals[3*(j*n+n-2)+c])) // inside (2 cells)
			maxInterior = max(maxInterior, d2)
		}
	}
	if maxJump > maxInterior+20 {
		t.Fatalf("normal jump across edge %d much larger than interior variation %d", maxJump, maxInterior)
	}
}

func absI(v int) int {
	if v < 0 {
		return -v
	}
	return v
}

func TestLODSamplesCoincide(t *testing.T) {
	g := sharedGen(t, "suburb", 8)
	c := world.ChunkCoord{X: 2, Z: -3}
	l0 := genTile(t, g, c, 0, nil)
	for lod := uint8(1); lod <= MaxLOD; lod++ {
		l := genTile(t, g, c, lod, nil)
		s := 1 << lod
		for j := 0; j < l.N; j++ {
			for i := 0; i < l.N; i++ {
				if l.Heights[j*l.N+i] != l0.Heights[(j*s)*l0.N+i*s] {
					t.Fatalf("lod %d sample (%d,%d) differs from lod 0", lod, i, j)
				}
			}
		}
	}
}

// TestRegionBorderContinuity checks that the blended erosion result has no
// jumps where the pair of contributing regions changes (blend node lines at
// (k+0.5)*RegionSize) or at the edge of a region's weighted area, and that
// the value does not depend on which region set evaluated it.
func TestRegionBorderContinuity(t *testing.T) {
	o := testOpts()
	if !raceEnabled {
		o.ErosionIterations = 6
	}
	g := newGen(t, "region", 4, o)
	ctx := context.Background()
	const eps = 1e-4
	for _, line := range []float64{1024, -1024, 3072} {
		for k := 0; k < 40; k++ {
			z := -900 + float64(k)*45.3
			for _, swap := range []bool{false, true} {
				x0, z0, x1, z1 := line-eps, z, line+eps, z
				if swap {
					x0, z0, x1, z1 = z, line-eps, z, line+eps
				}
				h0, err := g.Height(ctx, x0, z0)
				if err != nil {
					t.Fatal(err)
				}
				h1, _ := g.Height(ctx, x1, z1)
				if d := math.Abs(h1 - h0); d > 1e-3 {
					t.Fatalf("jump %.5f m across region line %v at %v (swap=%v)", d, line, z, swap)
				}
			}
		}
	}
	// Point evaluation (one region set) equals tile evaluation (3x3 set).
	c := world.ChunkCoord{X: 15, Z: 15}
	tl := genTile(t, g, c, 2, nil)
	ox, oz := c.Origin()
	for _, ij := range [][2]int{{0, 0}, {8, 3}, {16, 16}, {5, 12}} {
		h, err := g.Height(ctx, ox+float64(ij[0])*4, oz+float64(ij[1])*4)
		if err != nil {
			t.Fatal(err)
		}
		if float32(h) != tl.Heights[ij[1]*tl.N+ij[0]] {
			t.Fatalf("point vs tile evaluation differ at %v", ij)
		}
	}
}

// The erosion fields of two overlapping regions agree reasonably in their
// shared area (the blend hides small differences; large ones would mean the
// padding is too small).
func TestRegionOverlapAgreement(t *testing.T) {
	o := testOpts()
	if !raceEnabled {
		o.ErosionIterations = 6
	}
	g := newGen(t, "region", 4, o)
	a := g.computeRegion(0, 0)
	b := g.computeRegion(1, 0)
	var sum, n float64
	for z := -512.0; z <= 512; z += 64 {
		for x := 1024.0 + 256; x <= 2048+512; x += 64 { // well inside both weighted areas
			da, _, _, _ := a.interp(x, z)
			db, _, _, _ := b.interp(x, z)
			sum += math.Abs(da - db)
			n++
		}
	}
	if mean := sum / n; mean > 3 {
		t.Fatalf("mean disagreement %.2f m between overlapping regions", mean)
	}
}

func TestEditsAcrossChunkBorders(t *testing.T) {
	g := sharedGen(t, "suburb", 9)
	rng := rand.New(rand.NewPCG(1, 2))
	var all []Edit
	for i := 0; i < 25; i++ {
		all = append(all, Edit{
			X: rng.Float64()*256 - 128, Z: rng.Float64()*256 - 128,
			Radius: float32(1 + rng.Float64()*30), Delta: float32(rng.Float64()*6 - 3),
		})
	}
	// Per-chunk lists exactly as the engine stores them.
	per := map[world.ChunkCoord][]Edit{}
	for _, e := range all {
		for _, c := range e.AppendChunks(nil) {
			per[c] = append(per[c], e)
		}
	}
	for cz := int32(-2); cz <= 1; cz++ {
		for cx := int32(-2); cx <= 1; cx++ {
			c := world.ChunkCoord{X: cx, Z: cz}
			for _, lod := range []uint8{0, 3} {
				withAll := tileBytes(t, g, c, lod, all)
				withOwn := tileBytes(t, g, c, lod, per[c])
				if !bytes.Equal(withAll, withOwn) {
					t.Fatalf("chunk %v lod %d: per-chunk edit list misses an edit", c, lod)
				}
			}
			a := genTile(t, g, c, 0, per[c])
			e := genTile(t, g, world.ChunkCoord{X: cx + 1, Z: cz}, 0, per[world.ChunkCoord{X: cx + 1, Z: cz}])
			nn := genTile(t, g, world.ChunkCoord{X: cx, Z: cz + 1}, 0, per[world.ChunkCoord{X: cx, Z: cz + 1}])
			checkSharedEdges(t, a, e, nn)
		}
	}
}

func TestEditBrush(t *testing.T) {
	g := sharedGen(t, "suburb", 9)
	c := world.ChunkCoord{X: 0, Z: 0}
	e := Edit{X: 64, Z: 64, Radius: 10, Delta: -2.5} // on the chunk corner
	chunks := e.AppendChunks(nil)
	if len(chunks) != 4 {
		t.Fatalf("corner edit should touch 4 chunks, got %v", chunks)
	}
	plain := genTile(t, g, c, 0, nil)
	dug := genTile(t, g, c, 0, []Edit{e})
	n := plain.N
	corner := (n-1)*n + n - 1
	if d := dug.Heights[corner] - plain.Heights[corner]; math.Abs(float64(d)+2.5) > 1e-3 {
		t.Fatalf("centre delta %v, want -2.5", d)
	}
	if dug.Heights[0] != plain.Heights[0] {
		t.Fatal("edit leaked outside its radius")
	}
	if err := (Edit{Radius: 0}).Validate(); err == nil {
		t.Fatal("zero radius accepted")
	}
	if err := (Edit{X: math.NaN(), Radius: 1}).Validate(); err == nil {
		t.Fatal("NaN accepted")
	}
}

func TestTileOutputsWellFormed(t *testing.T) {
	g := sharedGen(t, "region", 2)
	for _, c := range []world.ChunkCoord{{X: 0, Z: 0}, {X: 30, Z: -12}, {X: -77, Z: 4}} {
		for lod := uint8(0); lod <= MaxLOD; lod++ {
			tl := genTile(t, g, c, lod, nil)
			if tl.N != proto.TerrainSamples(lod) {
				t.Fatalf("N=%d for lod %d", tl.N, lod)
			}
			cd := proto.ChunkData{Terrain: tl.Section()}
			if err := cd.Validate(); err != nil {
				t.Fatal(err)
			}
			for o := 0; o < tl.N*tl.N; o++ {
				s := tl.Splat[4*o : 4*o+4]
				if int(s[0])+int(s[1])+int(s[2])+int(s[3]) != 255 {
					t.Fatalf("splat sum %v", s)
				}
				nx, ny, nz := float64(tl.Normals[3*o]), float64(tl.Normals[3*o+1]), float64(tl.Normals[3*o+2])
				if l := math.Sqrt(nx*nx + ny*ny + nz*nz); l < 124 || l > 130 || ny <= 0 {
					t.Fatalf("normal %v,%v,%v length %v", nx, ny, nz, l)
				}
				if h := tl.Heights[o]; math.IsNaN(float64(h)) || math.Abs(float64(h)) > 5000 {
					t.Fatalf("height %v", h)
				}
				if tl.Aux[o]&^(3|AuxWet) != 0 {
					t.Fatalf("aux %08b", tl.Aux[o])
				}
			}
		}
	}
}

func TestWaterLevel(t *testing.T) {
	g := sharedGen(t, "region", 2)
	if !g.HasSea() {
		t.Fatal("region preset should have a sea")
	}
	foundSea, foundDry := false, false
	for i := int32(-60); i <= 60 && !(foundSea && foundDry); i += 4 {
		tl := genTile(t, g, world.ChunkCoord{X: i, Z: i / 2}, 3, nil)
		below := false
		for _, h := range tl.Heights {
			if h < 0 {
				below = true
			}
		}
		switch {
		case below:
			foundSea = true
			if tl.WaterLevel != 0 {
				t.Fatalf("chunk with ground below sea level has water %v", tl.WaterLevel)
			}
		case math.IsNaN(float64(tl.WaterLevel)):
			foundDry = true
		}
	}
	if !foundSea || !foundDry {
		t.Fatalf("expected both sea and dry chunks along the transect (sea=%v dry=%v)", foundSea, foundDry)
	}
	noSea := world.DefaultConfig("small", 1)
	if g2, _ := New(noSea, testOpts()); g2.HasSea() {
		t.Fatal("water_coverage 0 must not create a sea")
	}
}

// TestIsWaterMatchesWetBit: the point water mask handed to the settlement
// planner agrees with the tile wet bit at every sample.
func TestIsWaterMatchesWetBit(t *testing.T) {
	g := sharedGen(t, "region", 2)
	ctx := context.Background()
	wet, dry := 0, 0
	for i := int32(-60); i <= 60; i += 12 {
		c := world.ChunkCoord{X: i, Z: i / 2}
		tl := genTile(t, g, c, 2, nil)
		ox, oz := c.Origin()
		step := 4.0
		for j := 0; j < tl.N; j++ {
			for k := 0; k < tl.N; k++ {
				w, err := g.IsWater(ctx, ox+float64(k)*step, oz+float64(j)*step)
				if err != nil {
					t.Fatal(err)
				}
				if bit := tl.Aux[j*tl.N+k]&AuxWet != 0; bit != w {
					t.Fatalf("chunk %v sample (%d,%d): wet bit %v, IsWater %v", c, k, j, bit, w)
				}
				if w {
					wet++
				} else {
					dry++
				}
			}
		}
	}
	if wet == 0 || dry == 0 {
		t.Fatalf("transect should cross water and land (wet %d dry %d)", wet, dry)
	}
}

func TestConfigInfluence(t *testing.T) {
	relief := func(mut func(*world.Config)) (std, belowSea, slope float64) {
		cfg := world.DefaultConfig("custom", 77)
		cfg.SizeM = 8000
		mut(&cfg)
		p := newParams(cfg)
		var hs []float64
		var sl float64
		for j := 0; j < 40; j++ {
			for i := 0; i < 40; i++ {
				x, z := float64(i)*200-4000, float64(j)*200-4000
				h := p.base(x, z)
				hs = append(hs, h)
				sl += math.Abs(p.base(x+16, z)-h) / 16
				if h < 0 {
					belowSea++
				}
			}
		}
		var mean float64
		for _, h := range hs {
			mean += h
		}
		mean /= float64(len(hs))
		for _, h := range hs {
			std += (h - mean) * (h - mean)
		}
		return math.Sqrt(std / float64(len(hs))), belowSea / float64(len(hs)), sl / float64(len(hs))
	}
	flat, _, _ := relief(func(c *world.Config) { c.TerrainElevation = 0.05 })
	steep, _, _ := relief(func(c *world.Config) { c.TerrainElevation = 0.95 })
	if steep < 2*flat {
		t.Errorf("terrain_elevation: relief std %.1f (0.95) vs %.1f (0.05)", steep, flat)
	}
	_, dry, _ := relief(func(c *world.Config) { c.WaterCoverage = 0.1 })
	_, wet, _ := relief(func(c *world.Config) { c.WaterCoverage = 0.6 })
	if !(wet > dry+0.3) {
		t.Errorf("water_coverage: below-sea fraction %.2f (0.6) vs %.2f (0.1)", wet, dry)
	}
	_, _, young := relief(func(c *world.Config) { c.GeologicalAge = 0; c.TerrainElevation = 0.8 })
	_, _, old := relief(func(c *world.Config) { c.GeologicalAge = 1; c.TerrainElevation = 0.8 })
	if !(old < young) {
		t.Errorf("geological_age: mean slope old %.3f should be < young %.3f", old, young)
	}
	pc, pt := newParams(world.Config{Climate: 0, GenVersion: world.GenVersion}), newParams(world.Config{Climate: 1, GenVersion: world.GenVersion})
	if !(pt.rain > pc.rain && pt.alpineStart > pc.alpineStart && pt.channelStart < pc.channelStart) {
		t.Error("climate does not drive rain/alpine/channels")
	}
}

func TestSpawnOnDryLand(t *testing.T) {
	ctx := context.Background()
	for _, preset := range []string{"suburb", "region", "small"} {
		g := sharedGen(t, preset, 42)
		sp, err := g.Spawn(ctx, 0, 0, 1500)
		if err != nil {
			t.Fatal(err)
		}
		s, _ := g.Sample(ctx, sp[0], sp[2])
		if float64(float32(s.Height)) != float64(float32(sp[1])) {
			t.Fatalf("%s: spawn y %v != ground %v", preset, sp[1], s.Height)
		}
		if g.HasSea() && sp[1] < 1.5 {
			t.Fatalf("%s: spawn below safe altitude %v", preset, sp[1])
		}
		if !math.IsNaN(s.Lake) && sp[1] < s.Lake {
			t.Fatalf("%s: spawn in a lake", preset)
		}
		if half := g.Config().SizeM / 2; half > 0 && (math.Abs(sp[0]) >= half || math.Abs(sp[2]) >= half) {
			t.Fatalf("%s: spawn %v outside world", preset, sp)
		}
	}
}

func TestRegionCacheSingleFlightAndBound(t *testing.T) {
	var calls atomic.Int64
	gate := make(chan struct{})
	c := newRegionCache(2, func(rx, rz int64) *region {
		calls.Add(1)
		<-gate
		return &region{rx: rx, rz: rz}
	})
	var wg sync.WaitGroup
	for i := 0; i < 16; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			r, err := c.get(context.Background(), 1, 2)
			if err != nil || r.rx != 1 {
				t.Errorf("get: %v %v", r, err)
			}
		}()
	}
	// A waiter with a cancelled context stops waiting.
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	for func() bool { c.mu.Lock(); defer c.mu.Unlock(); return len(c.m) == 0 }() {
		runtime.Gosched() // wait until the computation has registered
	}
	if _, err := c.get(ctx, 1, 2); err == nil {
		t.Error("cancelled waiter should return an error while computation is pending")
	}
	close(gate)
	wg.Wait()
	if calls.Load() != 1 {
		t.Fatalf("computed %d times, want 1", calls.Load())
	}
	for k := int64(0); k < 5; k++ {
		if _, err := c.get(context.Background(), k, 0); err != nil {
			t.Fatal(err)
		}
	}
	st := c.stats()
	if st.Resident != 2 || st.Evicted < 3 {
		t.Fatalf("LRU not bounded: %+v", st)
	}
}

func TestGenerateTileCancelled(t *testing.T) {
	g := sharedGen(t, "suburb", 1)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	var tl Tile
	if err := g.GenerateTile(ctx, world.ChunkCoord{X: 500, Z: 500}, 0, nil, nil, &tl); err == nil {
		t.Fatal("expected cancellation error")
	}
	if err := g.GenerateTile(context.Background(), world.ChunkCoord{}, 4, nil, nil, &tl); err == nil {
		t.Fatal("lod 4 accepted")
	}
}
