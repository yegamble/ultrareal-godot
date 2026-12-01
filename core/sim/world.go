package sim

import (
	"context"
	"fmt"
	"sync"

	"ultrareal/core/proto"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// worldState is one open world. Fields set at open are immutable; deltas are
// guarded by mu (read by generation workers, written by the engine).
type worldState struct {
	cfg     world.Config
	gen     *terrain.Generator
	store   Store
	storeMu sync.Mutex // serializes store access between engine and layer views
	persist bool       // store is durable (not the in-memory store)
	settle  Settlement
	veg     Vegetation
	env     Environment
	stream  *stream.Streamer
	spawn   [3]float64

	mu     sync.RWMutex
	deltas map[world.ChunkCoord]*chunkDelta
	dirty  map[world.ChunkCoord]struct{}

	tiles sync.Pool
}

// modifier returns the settlement terrain modifier or nil.
func (w *worldState) modifier() terrain.Modifier {
	if w.settle == nil {
		return nil
	}
	return w.settle
}

// snapshot returns the chunk's version and edit list. The returned slice
// aliases the delta's backing array; it is safe because edit lists are only
// appended to or replaced, never modified in place.
func (w *worldState) snapshot(c world.ChunkCoord) (uint32, []terrain.Edit) {
	w.mu.RLock()
	defer w.mu.RUnlock()
	if d, ok := w.deltas[c]; ok {
		return d.version, d.edits[:len(d.edits):len(d.edits)]
	}
	return 0, nil
}

// generate builds the complete ChunkData frame for key (stream.GenerateFunc).
func (w *worldState) generate(ctx context.Context, key stream.Key, buf []byte) ([]byte, error) {
	t, _ := w.tiles.Get().(*terrain.Tile)
	if t == nil {
		t = &terrain.Tile{}
	}
	defer w.tiles.Put(t)
	version, edits := w.snapshot(key.Coord)
	if err := w.gen.GenerateTile(ctx, key.Coord, key.LOD, w.modifier(), edits, t); err != nil {
		return buf, err
	}
	cd := proto.ChunkData{CX: key.Coord.X, CZ: key.Coord.Z, LOD: key.LOD, Version: version, Terrain: t.Section()}
	if key.Detail {
		cd.Detail = 1
	}
	if w.settle != nil {
		if err := w.settle.FillChunk(ctx, key, &cd); err != nil {
			return buf, fmt.Errorf("settlement chunk %v: %w", key.Coord, err)
		}
	}
	if w.veg != nil {
		if err := w.veg.FillChunk(ctx, key, &cd); err != nil {
			return buf, fmt.Errorf("vegetation chunk %v: %w", key.Coord, err)
		}
	}
	return proto.AppendMessage(buf, 0, &cd), nil
}

// bumpLocked increments the content version of c. w.mu must be held.
func (w *worldState) bumpLocked(c world.ChunkCoord) {
	d, ok := w.deltas[c]
	if !ok {
		d = &chunkDelta{}
		w.deltas[c] = d
	}
	d.version++
	w.dirty[c] = struct{}{}
}

// applyEdit records a terrain edit in every chunk it touches and returns
// those chunks.
func (w *worldState) applyEdit(e terrain.Edit) []world.ChunkCoord {
	cs := e.AppendChunks(nil)
	w.mu.Lock()
	defer w.mu.Unlock()
	for _, c := range cs {
		w.bumpLocked(c)
		d := w.deltas[c]
		d.edits = append(d.edits, e)
	}
	return cs
}

// bump increments versions of chunks changed by other layers.
func (w *worldState) bump(cs []world.ChunkCoord) {
	w.mu.Lock()
	defer w.mu.Unlock()
	for _, c := range cs {
		w.bumpLocked(c)
	}
}

// resetEdits removes terrain edits of the given chunks (nil = all) and
// returns the chunks that changed. Versions keep increasing.
func (w *worldState) resetEdits(cs []world.ChunkCoord) []world.ChunkCoord {
	w.mu.Lock()
	defer w.mu.Unlock()
	var changed []world.ChunkCoord
	reset := func(c world.ChunkCoord, d *chunkDelta) {
		if len(d.edits) == 0 {
			return
		}
		d.edits = nil
		d.version++
		w.dirty[c] = struct{}{}
		changed = append(changed, c)
	}
	if cs == nil {
		for c, d := range w.deltas {
			reset(c, d)
		}
		return changed
	}
	for _, c := range cs {
		if d, ok := w.deltas[c]; ok {
			reset(c, d)
		}
	}
	return changed
}

// loadDeltas reads every engine-layer chunk delta from the store.
func (w *worldState) loadDeltas() error {
	cs, err := w.store.Chunks(LayerEngine)
	if err != nil {
		return fmt.Errorf("list chunk deltas: %w", err)
	}
	for _, c := range cs {
		b, ok, err := w.store.Get(c, LayerEngine)
		if err != nil {
			return fmt.Errorf("read chunk delta %v: %w", c, err)
		}
		if !ok {
			continue
		}
		d, err := decodeDelta(b)
		if err != nil {
			return fmt.Errorf("chunk %v: %w", c, err)
		}
		w.deltas[c] = &d
	}
	return nil
}

// flush writes dirty chunk deltas to the store (not yet committed).
func (w *worldState) flush() error {
	w.mu.Lock()
	type item struct {
		c world.ChunkCoord
		b []byte
	}
	items := make([]item, 0, len(w.dirty))
	for c := range w.dirty {
		items = append(items, item{c, w.deltas[c].encode()})
	}
	clear(w.dirty)
	w.mu.Unlock()
	w.storeMu.Lock()
	defer w.storeMu.Unlock()
	for i, it := range items {
		if err := w.store.Put(it.c, LayerEngine, it.b); err != nil {
			w.mu.Lock() // keep unwritten chunks dirty for the next attempt
			for _, rest := range items[i:] {
				w.dirty[rest.c] = struct{}{}
			}
			w.mu.Unlock()
			return fmt.Errorf("write chunk delta %v: %w", it.c, err)
		}
	}
	return nil
}
