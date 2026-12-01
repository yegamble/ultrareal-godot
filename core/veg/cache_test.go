package veg

import (
	"context"
	"slices"
	"sync"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/world"
)

// flatTerrain returns a TERRAIN section with every height h (an edited
// chunk's heights, as the engine passes them).
func flatTerrain(h float32) *proto.Terrain {
	t := &proto.Terrain{N: 17, Heights: make([]float32, 17*17)}
	for i := range t.Heights {
		t.Heights[i] = h + float32(i%7)*0.25
	}
	return t
}

// TestPlacementCacheMatchesFreshPlacement: a generator with a tiny cache
// (constant eviction, every limit upgrade path) answers a random sequence
// of (chunk, LOD, heights, destroyed set) requests and Count calls exactly
// like a generator without cache, also with requests from several
// goroutines at once.
func TestPlacementCacheMatchesFreshPlacement(t *testing.T) {
	factor := func(x, z float64) float64 {
		if x > 10 && x < 30 {
			return 0
		}
		return 1
	}
	cfgs := []world.Config{forestCfg(5), world.DefaultConfig("village", 2)}
	for ci, cfg := range cfgs {
		fresh, _ := newGen(t, cfg, Options{Factor: factor, PlacementCache: -1})
		cached, _ := newGen(t, cfg, Options{Factor: factor, PlacementCache: 3})
		chunks := area(2)
		if raceEnabled {
			chunks = chunks[:6]
		}
		var d Destroyed
		d.Add(0)
		d.Add(7)
		type req struct {
			c       world.ChunkCoord
			lod     uint8
			heights *proto.Terrain
			dest    *Destroyed
			count   bool
		}
		r := seed.New(uint64(ci) + 99)
		reqs := make([]req, 120)
		if raceEnabled {
			reqs = reqs[:40]
		}
		for i := range reqs {
			q := req{c: chunks[r.IntN(len(chunks))], lod: uint8(r.IntN(4)), count: r.IntN(6) == 0}
			if r.IntN(2) == 0 {
				q.heights = flatTerrain(float32(r.IntN(20)))
			}
			if r.IntN(3) == 0 {
				q.dest = &d
			}
			reqs[i] = q
		}
		run := func(g *Generator, q req) ([]proto.Plant, int) {
			if q.count {
				n, err := g.Count(context.Background(), q.c)
				if err != nil {
					t.Fatal(err)
				}
				return nil, n
			}
			ps, err := g.AppendChunk(context.Background(), q.c, q.lod, q.heights, q.dest, nil)
			if err != nil {
				t.Fatal(err)
			}
			return ps, len(ps)
		}
		want := make([][]proto.Plant, len(reqs))
		wantN := make([]int, len(reqs))
		for i, q := range reqs {
			want[i], wantN[i] = run(fresh, q)
		}
		for i, q := range reqs { // sequential
			got, n := run(cached, q)
			if n != wantN[i] || !slices.Equal(got, want[i]) {
				t.Fatalf("cfg %d request %d %+v: cached differs (%d vs %d plants)", ci, i, q.c, n, wantN[i])
			}
		}
		var wg sync.WaitGroup // concurrent: four goroutines over the same sequence
		errs := make(chan string, 4)
		for w := range 4 {
			wg.Go(func() {
				for k := range reqs {
					i := (k + w*len(reqs)/4) % len(reqs)
					got, n := run(cached, reqs[i])
					if n != wantN[i] || !slices.Equal(got, want[i]) {
						errs <- "concurrent request differs"
						return
					}
				}
			})
		}
		wg.Wait()
		close(errs)
		for e := range errs {
			t.Fatal(e)
		}
		if h, m := cached.CacheStats(); h == 0 || m == 0 {
			t.Fatalf("cfg %d: cache hits %d misses %d: both paths must be exercised", ci, h, m)
		}
	}
}

// TestPlacementCacheBounded: the cache never holds more entries than its
// size and recycles evicted entries.
func TestPlacementCacheBounded(t *testing.T) {
	g, _ := newGen(t, forestCfg(3), Options{PlacementCache: 4})
	for _, c := range area(3) {
		if _, err := g.AppendChunk(context.Background(), c, 0, nil, nil, nil); err != nil {
			t.Fatal(err)
		}
		if n := len(g.cache.m); n > 4 {
			t.Fatalf("%d entries in a cache of 4", n)
		}
	}
	n := 0
	for e := g.cache.head; e != nil; e = e.next {
		n++
	}
	if n != len(g.cache.m) {
		t.Fatalf("LRU list has %d entries, map %d", n, len(g.cache.m))
	}
}

// TestAppendChunkAllocationFreeUncached: placing (not only serving from the
// cache) allocates nothing in steady state.
func TestAppendChunkAllocationFreeUncached(t *testing.T) {
	if raceEnabled {
		t.Skip("allocation counts are not meaningful under -race")
	}
	g, _ := newGen(t, forestCfg(2), Options{PlacementCache: 2})
	cs := area(2)
	var dst []proto.Plant
	for _, c := range cs {
		dst, _ = g.AppendChunk(context.Background(), c, 0, nil, nil, dst[:0])
	}
	i := 0
	allocs := testing.AllocsPerRun(32, func() { // 16 chunks round robin through a cache of 2: all misses
		var err error
		dst, err = g.AppendChunk(context.Background(), cs[i%len(cs)], 0, nil, nil, dst[:0])
		if err != nil {
			t.Fatal(err)
		}
		i++
	})
	if allocs != 0 {
		t.Fatalf("%v allocations per placed chunk in steady state", allocs)
	}
}
