package sim

import (
	"cmp"
	"context"
	"fmt"
	"slices"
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
	storeMu sync.Mutex            // serializes store access between engine and layer views
	mode    world.PersistenceMode // effective mode (Disabled for in-memory worlds)
	disk    bool                  // the store writes to disk
	settle  Settlement
	veg     Vegetation
	env     Environment
	stream  *stream.Streamer
	spawn   [3]float64

	// Engine goroutine only.
	nextID       uint64 // next runtime entity id (without world.RuntimeIDBit)
	viewer       *viewerMeta
	viewerMoved  bool   // viewer changed since the last commit
	changes      uint64 // state changes since open
	savedChanges uint64 // changes covered by the last commit
	savedSimTime float64
	corrupt      []corruptRecord
	info         map[string]any // WorldInfo extras gathered at open (recovery, compaction)

	mu     sync.RWMutex
	deltas map[world.ChunkCoord]*chunkDelta
	dirty  map[world.ChunkCoord]struct{}

	tiles sync.Pool
}

// corruptRecord is a stored delta that could not be read; the chunk falls
// back to generated content for that layer.
type corruptRecord struct {
	CX    int32  `json:"cx"`
	CZ    int32  `json:"cz"`
	Layer string `json:"layer"`
	Error string `json:"error"`
}

// modifier returns the settlement terrain modifier or nil.
func (w *worldState) modifier() terrain.Modifier {
	if w.settle == nil {
		return nil
	}
	return w.settle
}

// snapshot returns the chunk's version, edit list and destroyed vegetation.
// The returned slices alias the delta's backing arrays; that is safe because
// they are only appended to or replaced, never modified in place.
func (w *worldState) snapshot(c world.ChunkCoord) (uint32, []terrain.Edit, []uint32) {
	w.mu.RLock()
	defer w.mu.RUnlock()
	if d, ok := w.deltas[c]; ok {
		return d.version, d.edits[:len(d.edits):len(d.edits)], d.veg[:len(d.veg):len(d.veg)]
	}
	return 0, nil, nil
}

// generate builds the complete ChunkData frame for key (stream.GenerateFunc).
func (w *worldState) generate(ctx context.Context, key stream.Key, buf []byte) ([]byte, error) {
	t, _ := w.tiles.Get().(*terrain.Tile)
	if t == nil {
		t = &terrain.Tile{}
	}
	defer w.tiles.Put(t)
	version, edits, vegGone := w.snapshot(key.Coord)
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
		if v := cd.Vegetation; v != nil {
			for _, i := range vegGone {
				if int(i) < len(v.Plants) {
					v.Plants[i].State = 1
				}
			}
		}
	}
	return proto.AppendMessage(buf, 0, &cd), nil
}

// deltaLocked returns c's delta, creating it. w.mu must be held.
func (w *worldState) deltaLocked(c world.ChunkCoord) *chunkDelta {
	d, ok := w.deltas[c]
	if !ok {
		d = &chunkDelta{}
		w.deltas[c] = d
	}
	return d
}

// bumpLocked increments the content version of c and marks it modified
// relative to the generated world. w.mu must be held.
func (w *worldState) bumpLocked(c world.ChunkCoord) {
	d := w.deltaLocked(c)
	d.version++
	d.touched = true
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

// destroyVeg records vegetation instance idx of chunk c as destroyed and
// reports whether it was alive before.
func (w *worldState) destroyVeg(c world.ChunkCoord, idx uint32) bool {
	w.mu.Lock()
	defer w.mu.Unlock()
	d := w.deltaLocked(c)
	i, found := slices.BinarySearch(d.veg, idx)
	if found {
		return false
	}
	// Copy on write: generation workers may hold the old slice.
	nv := make([]uint32, 0, len(d.veg)+1)
	nv = append(append(append(nv, d.veg[:i]...), idx), d.veg[i:]...)
	d.veg = nv
	w.bumpLocked(c)
	return true
}

// bump increments versions of chunks changed by other layers.
func (w *worldState) bump(cs []world.ChunkCoord) {
	w.mu.Lock()
	defer w.mu.Unlock()
	for _, c := range cs {
		w.bumpLocked(c)
	}
}

// bumpReset increments versions of chunks a reset changed without marking
// them modified (a reset chunk holds no delta any more).
func (w *worldState) bumpReset(cs []world.ChunkCoord) {
	w.mu.Lock()
	defer w.mu.Unlock()
	for _, c := range cs {
		w.deltaLocked(c).version++
		w.dirty[c] = struct{}{}
	}
}

// resetLocal removes the engine's own deltas (terrain edits, destroyed
// vegetation) of the given chunks (nil = all) and returns the chunks whose
// content changed. Versions keep increasing in memory; the stored records
// are deleted at the next flush.
func (w *worldState) resetLocal(cs []world.ChunkCoord) []world.ChunkCoord {
	w.mu.Lock()
	defer w.mu.Unlock()
	var changed []world.ChunkCoord
	reset := func(c world.ChunkCoord, d *chunkDelta) {
		had := len(d.edits) > 0 || len(d.veg) > 0
		if !had && !d.touched {
			return
		}
		d.edits, d.veg, d.touched = nil, nil, false
		d.version++
		w.dirty[c] = struct{}{}
		if had {
			changed = append(changed, c)
		}
	}
	if cs == nil {
		for c, d := range w.deltas {
			reset(c, d)
		}
		slices.SortFunc(changed, cmpChunk)
		return changed
	}
	for _, c := range cs {
		if d, ok := w.deltas[c]; ok {
			reset(c, d)
		}
	}
	return changed
}

func cmpChunk(a, b world.ChunkCoord) int { return cmp.Or(cmp.Compare(a.X, b.X), cmp.Compare(a.Z, b.Z)) }

// loadDeltas reads every engine and vegetation chunk delta from the store.
// Unreadable records are reported and skipped.
func (w *worldState) loadDeltas() error {
	for _, l := range []Layer{LayerEngine, LayerVegetation} {
		cs, err := w.store.Chunks(l)
		if err != nil {
			return fmt.Errorf("list chunk deltas: %w", err)
		}
		for _, c := range cs {
			b, ok, err := w.store.Get(c, l)
			if err == nil && ok {
				err = w.decodeInto(c, l, b)
			}
			if err != nil {
				w.reportCorrupt(c, l, err)
			}
		}
	}
	return nil
}

func (w *worldState) decodeInto(c world.ChunkCoord, l Layer, b []byte) error {
	switch l {
	case LayerEngine:
		d, err := decodeDelta(b)
		if err != nil {
			return err
		}
		cd := w.deltaLocked(c)
		cd.version, cd.edits, cd.touched = d.version, d.edits, true
	case LayerVegetation:
		v, err := decodeVeg(b)
		if err != nil {
			return err
		}
		w.deltaLocked(c).veg = v
	}
	return nil
}

func (w *worldState) reportCorrupt(c world.ChunkCoord, l Layer, err error) {
	w.corrupt = append(w.corrupt, corruptRecord{CX: c.X, CZ: c.Z, Layer: l.String(), Error: err.Error()})
}

// String names the layer (diagnostics).
func (l Layer) String() string {
	switch l {
	case LayerEngine:
		return "engine"
	case LayerSettlement:
		return "settlement"
	case LayerVegetation:
		return "vegetation"
	}
	return fmt.Sprintf("layer%d", uint16(l))
}

// flush writes dirty chunk deltas to the store (not yet committed). A chunk
// keeps an engine record (version + edits) while it differs from the
// generated world and a vegetation record while it has destroyed instances;
// otherwise its records are deleted.
func (w *worldState) flush() error {
	type item struct {
		c        world.ChunkCoord
		eng, veg []byte
	}
	w.mu.Lock()
	items := make([]item, 0, len(w.dirty))
	for c := range w.dirty {
		d := w.deltas[c]
		it := item{c: c}
		if d.touched {
			it.eng = d.encode()
		}
		if len(d.veg) > 0 {
			it.veg = encodeVeg(d.veg)
		}
		items = append(items, it)
	}
	clear(w.dirty)
	w.mu.Unlock()
	slices.SortFunc(items, func(a, b item) int { return cmpChunk(a.c, b.c) })
	w.storeMu.Lock()
	defer w.storeMu.Unlock()
	for i, it := range items {
		err := w.store.Put(it.c, LayerEngine, it.eng)
		if err == nil {
			err = w.store.Put(it.c, LayerVegetation, it.veg)
		}
		if err != nil {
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
