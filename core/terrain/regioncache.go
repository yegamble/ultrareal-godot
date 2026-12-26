package terrain

import (
	"container/list"
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"time"
)

var errRegionFailed = errors.New("terrain: region computation failed")

type regionKey struct{ x, z int64 }

type regionEntry struct {
	key   regionKey
	ready chan struct{} // closed when r is set
	r     *region
	elem  *list.Element
}

// regionCache is a bounded LRU of computed regions. Concurrent requests for
// the same region share one computation (single flight). A computation is
// never abandoned once started (its result is useful to everyone); waiters
// stop waiting when their context ends.
type regionCache struct {
	cap     int
	compute func(rx, rz int64) *region

	mu  sync.Mutex
	m   map[regionKey]*regionEntry
	lru *list.List // front = most recently used; only completed entries

	computed atomic.Int64
	hits     atomic.Int64
	evicted  atomic.Int64
	nanos    atomic.Int64
}

func newRegionCache(capacity int, compute func(rx, rz int64) *region) *regionCache {
	return &regionCache{cap: capacity, compute: compute, m: make(map[regionKey]*regionEntry), lru: list.New()}
}

func (c *regionCache) get(ctx context.Context, rx, rz int64) (*region, error) {
	k := regionKey{rx, rz}
	c.mu.Lock()
	e, ok := c.m[k]
	if ok {
		if e.elem != nil {
			c.lru.MoveToFront(e.elem)
		}
		c.mu.Unlock()
		select {
		case <-e.ready:
			c.hits.Add(1)
		default:
			select {
			case <-e.ready:
			case <-ctx.Done():
				return nil, ctx.Err()
			}
		}
		if e.r == nil {
			return nil, errRegionFailed
		}
		return e.r, nil
	}
	// Don't start another erosion run for an overview or tile that has
	// been cancelled. Any shared computation already in flight still
	// completes, and a ready cache hit stays cheap.
	if err := ctx.Err(); err != nil {
		c.mu.Unlock()
		return nil, err
	}
	e = &regionEntry{key: k, ready: make(chan struct{})}
	c.m[k] = e
	c.mu.Unlock()

	start := time.Now()
	var r *region
	defer func() {
		if r == nil { // compute panicked: unblock waiters, forget the entry
			c.mu.Lock()
			delete(c.m, k)
			close(e.ready)
			c.mu.Unlock()
		}
	}()
	r = c.compute(rx, rz)
	c.nanos.Add(int64(time.Since(start)))
	c.computed.Add(1)

	c.mu.Lock()
	e.r = r
	close(e.ready)
	e.elem = c.lru.PushFront(e)
	for c.lru.Len() > c.cap {
		old := c.lru.Back()
		oe := old.Value.(*regionEntry)
		c.lru.Remove(old)
		delete(c.m, oe.key)
		c.evicted.Add(1)
	}
	c.mu.Unlock()
	return r, nil
}

// CacheStats describes the erosion region cache.
type CacheStats struct {
	Resident  int     `json:"resident"`
	Capacity  int     `json:"capacity"`
	Computed  int64   `json:"computed"`
	Hits      int64   `json:"hits"`
	Evicted   int64   `json:"evicted"`
	ComputeMs float64 `json:"compute_ms_total"`
}

func (c *regionCache) stats() CacheStats {
	c.mu.Lock()
	n := c.lru.Len()
	c.mu.Unlock()
	return CacheStats{Resident: n, Capacity: c.cap, Computed: c.computed.Load(), Hits: c.hits.Load(),
		Evicted: c.evicted.Load(), ComputeMs: float64(c.nanos.Load()) / 1e6}
}

// RegionStats returns erosion region cache statistics.
func (g *Generator) RegionStats() CacheStats { return g.regions.stats() }
