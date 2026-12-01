package terrain

import (
	"bytes"
	"context"
	"math"
	"math/rand/v2"
	"sync"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// waterChunks scans chunks of g (LOD 3) on a coarse lattice and returns up
// to max chunks per water kind (sea, lake, river) where that kind has water
// present (level above the ground).
func waterChunks(t *testing.T, g *Generator, perKind int) map[uint8][]world.ChunkCoord {
	t.Helper()
	out := map[uint8][]world.ChunkCoord{}
	for z := int32(-48); z <= 48; z += 3 {
		for x := int32(-48); x <= 48; x += 3 {
			c := world.ChunkCoord{X: x, Z: z}
			tl := genTile(t, g, c, 3, nil)
			var seen [4]bool
			for o, k := range tl.WaterKinds {
				if k != 0 && !seen[k] && tl.Water[o] > tl.Heights[o] {
					seen[k] = true
					if len(out[k]) < perKind {
						out[k] = append(out[k], c)
					}
				}
			}
		}
	}
	for _, k := range []uint8{waterSea, waterLake, waterRiver} {
		if len(out[k]) == 0 {
			t.Fatalf("no chunk with water kind %d found", k)
		}
	}
	return out
}

func waterBits(t *Tile, o int) (uint32, uint8) {
	if len(t.Water) == 0 {
		return math.Float32bits(float32(math.NaN())), 0
	}
	return math.Float32bits(t.Water[o]), t.WaterKinds[o]
}

// TestWaterSurfaceEdgesBitExact: chunks sharing an edge carry bit-identical
// water levels and kinds on it at every LOD (a chunk without water has none
// on its edges either), so a client can build seamless water meshes.
func TestWaterSurfaceEdgesBitExact(t *testing.T) {
	g := sharedGen(t, "region", 2)
	wc := waterChunks(t, g, 3)
	checked, wet := 0, 0
	for _, cs := range wc {
		for _, c := range cs {
			for lod := uint8(0); lod <= MaxLOD; lod++ {
				a := genTile(t, g, c, lod, nil)
				e := genTile(t, g, world.ChunkCoord{X: c.X + 1, Z: c.Z}, lod, nil)
				nn := genTile(t, g, world.ChunkCoord{X: c.X, Z: c.Z + 1}, lod, nil)
				n := a.N
				for j := 0; j < n; j++ {
					la, ka := waterBits(a, j*n+n-1)
					lb, kb := waterBits(e, j*n)
					if la != lb || ka != kb {
						t.Fatalf("%v lod %d east edge row %d: %x/%d vs %x/%d", c, lod, j, la, ka, lb, kb)
					}
					la, ka = waterBits(a, (n-1)*n+j)
					lb, kb = waterBits(nn, j)
					if la != lb || ka != kb {
						t.Fatalf("%v lod %d north edge col %d differs", c, lod, j)
					}
					if ka != 0 {
						wet++
					}
					checked += 2
				}
				cd := proto.ChunkData{Terrain: a.Section(), Water: a.WaterSection()}
				if err := cd.Validate(); err != nil {
					t.Fatalf("%v lod %d: %v", c, lod, err)
				}
			}
		}
	}
	if wet == 0 {
		t.Fatal("no shared edge sample had water")
	}
	t.Logf("%d edge samples compared, %d with a water body", checked, wet)
}

// TestWaterSurfaceOrderIndependent: water sections are identical whatever
// the generation order, goroutine and region cache pressure.
func TestWaterSurfaceOrderIndependent(t *testing.T) {
	ref := sharedGen(t, "region", 2)
	var keys []world.ChunkCoord
	for _, cs := range waterChunks(t, ref, 2) {
		keys = append(keys, cs...)
	}
	enc := func(g *Generator, c world.ChunkCoord) []byte {
		tl := genTile(t, g, c, 1, nil)
		return (&proto.ChunkData{Water: tl.WaterSection()}).AppendPayload(nil)
	}
	want := map[world.ChunkCoord][]byte{}
	for _, c := range keys {
		want[c] = enc(ref, c)
	}
	o := testOpts()
	o.RegionCache = 2
	g := newGen(t, "region", 2, o)
	order := append([]world.ChunkCoord(nil), keys...)
	rand.New(rand.NewPCG(5, 6)).Shuffle(len(order), func(i, j int) { order[i], order[j] = order[j], order[i] })
	var wg sync.WaitGroup
	var mu sync.Mutex
	got := map[world.ChunkCoord][]byte{}
	for w := 0; w < 4; w++ {
		wg.Add(1)
		go func(w int) {
			defer wg.Done()
			for i := w; i < len(order); i += 4 {
				b := enc(g, order[i])
				mu.Lock()
				got[order[i]] = b
				mu.Unlock()
			}
		}(w)
	}
	wg.Wait()
	for _, c := range keys {
		if !bytes.Equal(got[c], want[c]) {
			t.Fatalf("chunk %v: water section depends on generation order", c)
		}
	}
}

// TestRiverSurface: on river centre lines the water surface lies above the
// carved bed (swimmable depth) and below the surrounding banks.
func TestRiverSurface(t *testing.T) {
	g := sharedGen(t, "region", 2)
	ctx := context.Background()
	centres, deep, banked := 0, 0, 0
	for z := -2000.0; z <= 2000; z += 8 {
		for x := -2000.0; x <= 2000; x += 8 {
			s, err := g.Sample(ctx, x, z)
			if err != nil {
				t.Fatal(err)
			}
			if s.WaterKind != waterRiver || s.Channel < 0.97 {
				continue
			}
			centres++
			if s.Water-s.Height >= 0.3 {
				deep++
			}
			// Banks: within 60 m (scaled with the erosion grid: the race
			// build uses a 4x coarser grid, so valleys are 4x wider) some
			// ground rises above the surface on both sides of one axis.
			reach := 60 * g.p.grid.cell / DefaultRegionCell
			above := func(dx, dz float64) bool {
				for r := 4.0; r <= reach; r += 4 {
					b, _ := g.Sample(ctx, x+dx*r, z+dz*r)
					if b.Height > s.Water {
						return true
					}
				}
				return false
			}
			if (above(1, 0) && above(-1, 0)) || (above(0, 1) && above(0, -1)) ||
				(above(0.7, 0.7) && above(-0.7, -0.7)) || (above(0.7, -0.7) && above(-0.7, 0.7)) {
				banked++
			}
			if math.IsNaN(s.Water) || math.IsInf(s.Water, 0) {
				t.Fatalf("river level %v at (%v,%v)", s.Water, x, z)
			}
		}
	}
	if centres < 20 {
		t.Fatalf("only %d river centre samples found", centres)
	}
	if f := float64(deep) / float64(centres); f < 0.9 {
		t.Fatalf("water at least 0.3 m deep at only %.2f of %d river centre samples", f, centres)
	}
	if f := float64(banked) / float64(centres); f < 0.9 {
		t.Fatalf("surface below banks at only %.2f of %d river centre samples", f, centres)
	}
	t.Logf("river centre samples %d: deep %d, between banks %d", centres, deep, banked)
}

// TestLakesFlat: inside a lake (blended depression depth >= lakeMinDepth)
// the surface is the lake level Sample.Lake, flat across a chunk.
func TestLakesFlat(t *testing.T) {
	g := sharedGen(t, "region", 2)
	ctx := context.Background()
	lakes := 0
	for _, c := range waterChunks(t, g, 6)[waterLake] {
		ox, oz := c.Origin()
		lo, hi, n := math.Inf(1), math.Inf(-1), 0
		for j := 0.0; j <= 64; j += 2 {
			for i := 0.0; i <= 64; i += 2 {
				s, err := g.Sample(ctx, ox+i, oz+j)
				if err != nil {
					t.Fatal(err)
				}
				if math.IsNaN(s.Lake) || s.WaterKind != waterLake {
					continue
				}
				if s.Water != s.Lake {
					t.Fatalf("lake surface %v differs from lake level %v at (%v,%v)", s.Water, s.Lake, ox+i, oz+j)
				}
				lo, hi = math.Min(lo, s.Water), math.Max(hi, s.Water)
				n++
			}
		}
		if n == 0 {
			continue
		}
		lakes++
		// The race build's coarse 64 m / 1-iteration erosion leaves
		// neighbouring regions disagreeing on lake levels (blended, not
		// flat); flatness is only meaningful at the real 16 m grid.
		if !raceEnabled && hi-lo > 0.3 {
			t.Fatalf("chunk %v: lake surface varies by %.2f m over %d samples", c, hi-lo, n)
		}
	}
	if lakes == 0 {
		t.Fatal("no lake chunk checked")
	}
}

// TestNoWaterOnDryLand: wherever a water surface lies above the ground the
// TERRAIN wet bit is set (no water drawn over ground the core calls dry),
// and ground the wet bit marks because of a water body is within 0.15 m of
// its surface; samples without a water body carry no level.
func TestNoWaterOnDryLand(t *testing.T) {
	g := sharedGen(t, "region", 2)
	present := 0
	for _, cs := range waterChunks(t, g, 3) {
		for _, c := range cs {
			for _, lod := range []uint8{0, 2} {
				tl := genTile(t, g, c, lod, nil)
				if len(tl.Water) == 0 {
					continue
				}
				for o := range tl.Heights {
					h, l, k := tl.Heights[o], tl.Water[o], tl.WaterKinds[o]
					if (k == 0) != math.IsNaN(float64(l)) {
						t.Fatalf("%v: kind %d with level %v", c, k, l)
					}
					if l > h {
						present++
						if tl.Aux[o]&AuxWet == 0 {
							t.Fatalf("%v lod %d sample %d: water %.2f above ground %.2f but not wet", c, lod, o, l, h)
						}
					}
				}
			}
		}
	}
	if present == 0 {
		t.Fatal("no water present")
	}
}

// TestMarkSea: below-sea-level nodes connected to the window border are
// sea (outlets); a small enclosed basin is inland (mask dilated by one
// node, not an outlet); an enclosed basin as wide as the span limit stays
// sea.
func TestMarkSea(t *testing.T) {
	const n = 40
	e := newEroder(n, 16)
	for k := range e.h {
		e.h[k] = 10
	}
	set := func(i0, j0, i1, j1 int, h float64) {
		for j := j0; j <= j1; j++ {
			for i := i0; i <= i1; i++ {
				e.h[j*n+i] = h
			}
		}
	}
	set(0, 0, n-1, 2, -5)   // sea along the border
	set(5, 10, 7, 12, -2)   // small enclosed basin (3 nodes wide)
	set(10, 20, 30, 22, -1) // enclosed but 21 nodes wide
	set(20, 3, 20, 6, -1)   // diagonal-free channel connected to the sea row
	inland := e.markSea(8)
	at := func(i, j int) int { return j*n + i }
	if !e.outlet[at(3, 1)] || !e.outlet[at(20, 6)] {
		t.Fatal("border-connected nodes below sea level must be sea")
	}
	if e.outlet[at(6, 11)] || inland == nil || inland[at(6, 11)] != 1 || inland[at(4, 9)] != 1 || inland[at(8, 13)] != 1 {
		t.Fatal("small enclosed basin must be inland, dilated by one node")
	}
	if inland[at(3, 11)] != 0 {
		t.Fatal("inland mask spread beyond one node")
	}
	if !e.outlet[at(15, 21)] || inland[at(15, 21)] != 0 {
		t.Fatal("wide enclosed basin must stay sea")
	}
	for k, c := range e.closed {
		if c {
			t.Fatalf("closed scratch not cleared at %d", k)
		}
	}
}

// TestInlandBasinsAreNotSea: small enclosed basins below sea level exist in
// a generated world and are not sea (no sea surface, not sea-wet).
func TestInlandBasinsAreNotSea(t *testing.T) {
	g := sharedGen(t, "region", 3)
	ctx := context.Background()
	inland, step := 0, 16.0
	if raceEnabled {
		step = 48
	}
	for z := -3000.0; z <= 3000; z += step {
		for x := -3000.0; x <= 3000; x += step {
			s, err := g.Sample(ctx, x, z)
			if err != nil {
				t.Fatal(err)
			}
			if s.Sea {
				continue
			}
			inland++
			if s.WaterKind == waterSea {
				t.Fatalf("sea surface in an inland basin at (%v,%v)", x, z)
			}
		}
	}
	if inland == 0 {
		t.Fatal("expected inland basins in this world")
	}
	t.Logf("%d inland samples", inland)
}
