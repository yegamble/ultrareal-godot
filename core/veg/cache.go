package veg

import (
	"sync"
	"sync/atomic"

	"ultrareal/core/world"
)

// DefaultPlacementCache is the default number of chunk placements kept.
// A forest chunk's placement is ~20 KB (LOD 0), so the default bounds the
// cache to ~5 MB; a 384 m load radius holds ~150 chunks.
const DefaultPlacementCache = 256

// placeCache keeps the placements of recently generated chunks (LRU), so
// that LOD and detail changes, partial VEGETATION updates and
// VegetationDestroyed validation (Count) do not place a chunk again.
// Placement is a pure function of (world, chunk) and never depends on
// edits or destroyed plants, so a cached placement is exactly what a fresh
// one would be (TestPlacementCacheMatchesFreshPlacement). Evicted entries
// are recycled: the steady state does not allocate.
type placeCache struct {
	mu         sync.Mutex
	max        int
	m          map[world.ChunkCoord]*cacheEntry
	head, tail *cacheEntry // most / least recently used
	free       *cacheEntry
	hits, miss atomic.Int64
}

type cacheEntry struct {
	c          world.ChunkCoord
	pl         placement
	prev, next *cacheEntry
}

func newPlaceCache(n int) *placeCache {
	return &placeCache{max: n, m: make(map[world.ChunkCoord]*cacheEntry, n)}
}

// use calls fn with the cached placement of c if it serves limit lim, and
// reports whether it did. fn runs under the cache lock (it only copies).
func (pc *placeCache) use(c world.ChunkCoord, lim float32, withY bool, fn func(*placement)) bool {
	pc.mu.Lock()
	defer pc.mu.Unlock()
	e := pc.m[c]
	if e == nil || e.pl.lim < lim || (withY && !e.pl.hasY) {
		pc.miss.Add(1)
		return false
	}
	pc.hits.Add(1)
	pc.touch(e)
	fn(&e.pl)
	return true
}

// put stores a copy of pl as the placement of c (replacing an entry with a
// lower limit; an entry with a higher one, placed meanwhile, is kept).
func (pc *placeCache) put(c world.ChunkCoord, pl *placement) {
	pc.mu.Lock()
	defer pc.mu.Unlock()
	e := pc.m[c]
	switch {
	case e != nil && (e.pl.lim > pl.lim || e.pl.lim == pl.lim && (e.pl.hasY || !pl.hasY)):
		return // the stored one serves at least as much
	case e == nil:
		if len(pc.m) >= pc.max {
			pc.evictLocked()
		}
		e = pc.free
		if e != nil {
			pc.free = e.next
		} else {
			e = &cacheEntry{}
		}
		e.c, e.prev, e.next = c, nil, nil
		pc.m[c] = e
		pc.pushFront(e)
	default:
		pc.touch(e)
	}
	e.pl.lim, e.pl.hasY, e.pl.trees = pl.lim, pl.hasY, pl.trees
	e.pl.recs = append(e.pl.recs[:0], pl.recs...)
}

func (pc *placeCache) evictLocked() {
	e := pc.tail
	if e == nil {
		return
	}
	pc.unlink(e)
	delete(pc.m, e.c)
	e.next = pc.free
	pc.free = e
}

func (pc *placeCache) touch(e *cacheEntry) {
	if pc.head != e {
		pc.unlink(e)
		pc.pushFront(e)
	}
}

func (pc *placeCache) pushFront(e *cacheEntry) {
	e.prev, e.next = nil, pc.head
	if pc.head != nil {
		pc.head.prev = e
	}
	pc.head = e
	if pc.tail == nil {
		pc.tail = e
	}
}

func (pc *placeCache) unlink(e *cacheEntry) {
	if e.prev != nil {
		e.prev.next = e.next
	} else {
		pc.head = e.next
	}
	if e.next != nil {
		e.next.prev = e.prev
	} else {
		pc.tail = e.prev
	}
	e.prev, e.next = nil, nil
}

// CacheStats reports placement cache hits and misses (0, 0 when disabled).
func (g *Generator) CacheStats() (hits, misses int64) {
	if g.cache == nil {
		return 0, 0
	}
	return g.cache.hits.Load(), g.cache.miss.Load()
}
