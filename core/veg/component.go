package veg

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"sync"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/stream"
	"ultrareal/core/world"
)

// LayerStore persists per-chunk blobs of the vegetation layer (implemented
// by the engine's layer view; writes become durable at the next Save).
type LayerStore interface {
	Get(c world.ChunkCoord) ([]byte, bool, error)
	Put(c world.ChunkCoord, data []byte) error
}

// chunkLister is optionally implemented by a LayerStore to enumerate the
// chunks holding a blob (needed to reset the whole world after a reload).
type chunkLister interface {
	Chunks() ([]world.ChunkCoord, error)
}

// Component is the engine's vegetation layer (sim.Vegetation): it fills
// VEGETATION sections and owns the destroyed-plant deltas.
type Component struct {
	g     *Generator
	store LayerStore

	mu    sync.RWMutex
	cache map[world.ChunkCoord]*Destroyed // non-empty sets only; immutable values (copy on write)
}

// NewComponent returns the vegetation layer of a world.
func NewComponent(g *Generator, store LayerStore) *Component {
	return &Component{g: g, store: store, cache: map[world.ChunkCoord]*Destroyed{}}
}

// Factory returns a sim.VegetationFactory. The settlement vegetation factor
// comes from opts.Factor or, if nil, from the world context (the engine
// passes the settlement's factor when one is configured).
func Factory(opts Options) sim.VegetationFactory {
	return func(_ context.Context, w sim.WorldContext) (sim.Vegetation, error) {
		if w.Terrain == nil {
			return nil, errors.New("veg: world has no terrain")
		}
		if opts.Factor == nil {
			opts.Factor = w.VegetationFactor
		}
		g, err := NewGenerator(w.Config, w.Terrain, w.Terrain.HasSea(), opts)
		if err != nil {
			return nil, err
		}
		return NewComponent(g, w.Store), nil
	}
}

// Generator returns the component's generator.
func (c *Component) Generator() *Generator { return c.g }

// destroyed returns the chunk's destroyed set (nil if none).
func (c *Component) destroyed(cc world.ChunkCoord) (*Destroyed, error) {
	c.mu.RLock()
	d, ok := c.cache[cc]
	c.mu.RUnlock()
	if ok || c.store == nil {
		return d, nil
	}
	b, found, err := c.store.Get(cc)
	if err != nil {
		return nil, fmt.Errorf("veg: read chunk %v: %w", cc, err)
	}
	if !found || len(b) == 0 {
		return nil, nil
	}
	d = &Destroyed{}
	if err := d.UnmarshalBinary(b); err != nil {
		return nil, fmt.Errorf("veg: chunk %v: %w", cc, err)
	}
	c.mu.Lock()
	if cur, ok := c.cache[cc]; ok { // an event raced us: keep the newer set
		d = cur
	} else if d.Len() > 0 {
		c.cache[cc] = d
	}
	c.mu.Unlock()
	return d, nil
}

// FillChunk adds the VEGETATION section (sim.ChunkFiller).
func (c *Component) FillChunk(ctx context.Context, key stream.Key, cd *proto.ChunkData) error {
	d, err := c.destroyed(key.Coord)
	if err != nil {
		return err
	}
	plants, err := c.g.AppendChunk(ctx, key.Coord, key.LOD, cd.Terrain, d, nil)
	if err != nil {
		return err
	}
	cd.Vegetation = &proto.Vegetation{Plants: plants}
	return nil
}

// ApplyEvent applies VegetationDestroyed (sim.Vegetation). The index must
// exist in the chunk's LOD-0 list; destroying a destroyed plant is a no-op.
func (c *Component) ApplyEvent(ev *proto.Event) (sim.Effect, error) {
	if ev.Kind != proto.EvVegetationDestroyed {
		return sim.Effect{}, fmt.Errorf("veg: unexpected event %v", ev.Kind)
	}
	cc := world.ChunkCoord{X: ev.Chunk[0], Z: ev.Chunk[1]}
	if !cc.InBounds(c.g.cfg.SizeM) {
		return sim.Effect{}, fmt.Errorf("veg: chunk %v outside the world", cc)
	}
	n, err := c.g.Count(context.Background(), cc)
	if err != nil {
		return sim.Effect{}, err
	}
	if int64(ev.Index) >= int64(n) {
		return sim.Effect{}, fmt.Errorf("veg: chunk %v has %d plants, index %d", cc, n, ev.Index)
	}
	old, err := c.destroyed(cc)
	if err != nil {
		return sim.Effect{}, err
	}
	if old.Has(ev.Index) {
		return sim.Effect{}, nil
	}
	nd := &Destroyed{idx: slices.Clone(old.Indices())}
	nd.Add(ev.Index)
	b, _ := nd.MarshalBinary()
	if c.store != nil {
		if err := c.store.Put(cc, b); err != nil {
			return sim.Effect{}, fmt.Errorf("veg: write chunk %v: %w", cc, err)
		}
	}
	c.mu.Lock()
	c.cache[cc] = nd
	c.mu.Unlock()
	return sim.Effect{Chunks: []world.ChunkCoord{cc}}, nil
}

// ResetChunks discards the destroyed sets of cs (nil = whole world) and
// returns the chunks that changed (sim.Vegetation).
func (c *Component) ResetChunks(cs []world.ChunkCoord) ([]world.ChunkCoord, error) {
	if cs == nil {
		c.mu.RLock()
		for cc := range c.cache {
			cs = append(cs, cc)
		}
		c.mu.RUnlock()
		if l, ok := c.store.(chunkLister); ok {
			stored, err := l.Chunks()
			if err != nil {
				return nil, fmt.Errorf("veg: list chunks: %w", err)
			}
			cs = append(cs, stored...)
		}
		slices.SortFunc(cs, func(a, b world.ChunkCoord) int {
			if a.X != b.X {
				return int(a.X) - int(b.X)
			}
			return int(a.Z) - int(b.Z)
		})
		cs = slices.Compact(cs)
	}
	var changed []world.ChunkCoord
	var errs []error
	for _, cc := range cs {
		d, err := c.destroyed(cc)
		if err != nil {
			errs = append(errs, err)
		}
		if d.Len() == 0 && err == nil {
			continue
		}
		if c.store != nil {
			if err := c.store.Put(cc, nil); err != nil {
				errs = append(errs, fmt.Errorf("veg: reset chunk %v: %w", cc, err))
				continue
			}
		}
		c.mu.Lock()
		delete(c.cache, cc)
		c.mu.Unlock()
		changed = append(changed, cc)
	}
	return changed, errors.Join(errs...)
}

// Info adds the species table to WorldInfo.info_json (sim.Vegetation).
func (c *Component) Info(info map[string]any) { info["species"] = c.g.Species() }
