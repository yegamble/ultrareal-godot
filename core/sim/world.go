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
	pop     Population
	stream  *stream.Streamer
	spawn   [3]float64

	// Engine goroutine only.
	nextID       uint64 // next runtime entity id (without world.RuntimeIDBit)
	viewer       *viewerMeta
	viewerMoved  bool             // viewer changed since the last commit
	obstacles    []proto.Obstacle // last validated Obstacles (not persisted)
	settleIdxGen uint32           // meta SettlementIndexGen still pending (no settlement layer remapped it)
	changes      uint64           // state changes since open
	savedChanges uint64           // changes covered by the last commit
	savedSimTime float64
	corrupt      []corruptRecord
	info         map[string]any // WorldInfo extras gathered at open (recovery, compaction)

	mu     sync.RWMutex
	deltas map[world.ChunkCoord]*chunkDelta
	dirty  map[world.ChunkCoord]struct{}

	tiles sync.Pool

	// Background jobs (overviews): started by the engine goroutine,
	// cancelled and awaited by stopBackground before the world closes.
	bgCtx    context.Context
	bgCancel context.CancelFunc
	bg       sync.WaitGroup
	ovw      overviews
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

// snapshot returns the chunk's version and edit list. The returned slice
// aliases the delta's backing array; that is safe because edit lists are
// only appended to or replaced, never modified in place.
func (w *worldState) snapshot(c world.ChunkCoord) (uint32, []terrain.Edit) {
	w.mu.RLock()
	defer w.mu.RUnlock()
	if d, ok := w.deltas[c]; ok {
		return d.version, d.edits[:len(d.edits):len(d.edits)]
	}
	return 0, nil
}

// generate builds the ChunkData frame for key (stream.GenerateFunc): the
// complete chunk, or for an update (secs != stream.Full) only the changed
// sections, flagged proto.FlagPartial (nothing at all when none of them
// exists at this LOD / detail).
func (w *worldState) generate(ctx context.Context, key stream.Key, secs stream.Sections, buf []byte) ([]byte, error) {
	version, edits := w.snapshot(key.Coord)
	cd := proto.ChunkData{CX: key.Coord.X, CZ: key.Coord.Z, LOD: key.LOD, Version: version}
	if key.Detail {
		cd.Detail = 1
	}
	// Vegetation heights are read from the TERRAIN section of this frame.
	if secs.Has(proto.SecTerrain) || secs.Has(proto.SecWater) || (w.veg != nil && secs.Has(proto.SecVegetation)) {
		t, _ := w.tiles.Get().(*terrain.Tile)
		if t == nil {
			t = &terrain.Tile{}
		}
		defer w.tiles.Put(t)
		if err := w.gen.GenerateTile(ctx, key.Coord, key.LOD, w.modifier(), edits, t); err != nil {
			return buf, err
		}
		cd.Terrain = t.Section()
		cd.Water = t.WaterSection()
	}
	if w.settle != nil && secs&settlementSections != 0 {
		if err := w.settle.FillChunk(ctx, key, &cd); err != nil {
			return buf, fmt.Errorf("settlement chunk %v: %w", key.Coord, err)
		}
	}
	if w.veg != nil && secs.Has(proto.SecVegetation) {
		if err := w.veg.FillChunk(ctx, key, &cd); err != nil {
			return buf, fmt.Errorf("vegetation chunk %v: %w", key.Coord, err)
		}
	}
	if secs == stream.Full {
		return proto.AppendMessage(buf, 0, &cd), nil
	}
	keepSections(&cd, secs)
	if len(cd.SectionTags()) == 0 {
		return buf, nil
	}
	return proto.AppendMessageFlags(buf, 0, proto.FlagPartial, &cd), nil
}

// settlementSections are the sections the settlement layer fills.
var settlementSections = stream.SectionsOf(proto.SecMesh, proto.SecBuildings, proto.SecProps, proto.SecPoints, proto.SecDebris, proto.SecMoving)

// keepSections removes the sections of cd that are not in secs.
func keepSections(cd *proto.ChunkData, secs stream.Sections) {
	if !secs.Has(proto.SecTerrain) {
		cd.Terrain = nil
	}
	if !secs.Has(proto.SecMesh) {
		cd.Meshes = nil
	}
	if !secs.Has(proto.SecBuildings) {
		cd.Buildings = nil
	}
	if !secs.Has(proto.SecVegetation) {
		cd.Vegetation = nil
	}
	if !secs.Has(proto.SecProps) {
		cd.Props = nil
	}
	if !secs.Has(proto.SecPoints) {
		cd.Points = nil
	}
	if !secs.Has(proto.SecDebris) {
		cd.Debris = nil
	}
	if !secs.Has(proto.SecMoving) {
		cd.Moving = nil
	}
	if !secs.Has(proto.SecWater) {
		cd.Water = nil
	}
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

// resetLocal removes the engine's own deltas (terrain edits) of the given
// chunks (nil = all) and returns the chunks whose
// content changed. Versions keep increasing in memory; the stored records
// are deleted at the next flush.
func (w *worldState) resetLocal(cs []world.ChunkCoord) []world.ChunkCoord {
	w.mu.Lock()
	defer w.mu.Unlock()
	var changed []world.ChunkCoord
	reset := func(c world.ChunkCoord, d *chunkDelta) {
		had := len(d.edits) > 0
		if !had && !d.touched {
			return
		}
		d.edits, d.touched = nil, false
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

// loadDeltas reads every engine chunk delta from the store (called at open,
// before any other goroutine sees w). Unreadable records are reported and
// skipped.
func (w *worldState) loadDeltas() error {
	cs, err := w.store.Chunks(LayerEngine)
	if err != nil {
		return fmt.Errorf("list chunk deltas: %w", err)
	}
	for _, c := range cs {
		b, ok, err := w.store.Get(c, LayerEngine)
		if err == nil && ok {
			var d chunkDelta
			if d, err = decodeDelta(b); err == nil {
				cd := w.deltaLocked(c)
				cd.version, cd.edits, cd.touched = d.version, d.edits, true
			}
		}
		if err != nil {
			w.reportCorrupt(c, LayerEngine, err)
		}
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
// generated world (in any layer); otherwise the record is deleted.
func (w *worldState) flush() error {
	type item struct {
		c   world.ChunkCoord
		eng []byte
	}
	w.mu.Lock()
	items := make([]item, 0, len(w.dirty))
	for c := range w.dirty {
		d := w.deltas[c]
		it := item{c: c}
		if d.touched {
			it.eng = d.encode()
		}
		items = append(items, it)
	}
	clear(w.dirty)
	w.mu.Unlock()
	slices.SortFunc(items, func(a, b item) int { return cmpChunk(a.c, b.c) })
	w.storeMu.Lock()
	defer w.storeMu.Unlock()
	for i, it := range items {
		if err := w.store.Put(it.c, LayerEngine, it.eng); err != nil {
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
