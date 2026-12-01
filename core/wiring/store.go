package wiring

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// metaKey is the store meta key holding the engine's world meta.
const metaKey = "engine"

// kindOf maps an engine layer to the store record kind holding it. The
// settlement layer (buildings, props and debris of a chunk) is one record.
func kindOf(l sim.Layer) store.Kind {
	switch l {
	case sim.LayerEngine:
		return store.KindTerrain // version + terrain edits
	case sim.LayerSettlement:
		return store.KindBuildings
	case sim.LayerVegetation:
		return store.KindVegetation
	}
	return store.KindMisc
}

// OpenStore returns a sim.StoreOpener for core/store saves.
func OpenStore(opts store.Options) sim.StoreOpener {
	return func(dir string, create bool) (sim.Store, error) {
		if !create {
			ok, err := StoreExists(dir)
			if err != nil {
				return nil, err
			}
			if !ok {
				return nil, fmt.Errorf("no saved world in %q", dir)
			}
		}
		s, err := store.Open(dir, opts)
		if err != nil {
			return nil, err
		}
		return &Store{S: s}, nil
	}
}

// StoreExists reports whether dir holds a core/store save (committed data
// files, or a migration in progress) without creating or modifying
// anything (sim.StoreProbe).
func StoreExists(dir string) (bool, error) {
	if _, err := os.Stat(filepath.Join(dir, "save.migrating")); err == nil {
		return true, nil
	}
	ents, err := os.ReadDir(filepath.Join(dir, "save", "data"))
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	for _, e := range ents {
		if strings.HasSuffix(e.Name(), ".dat") {
			return true, nil
		}
	}
	return false, nil
}

// Store adapts *store.Store to sim.Store and its optional capabilities
// (sim.Snapshotter, sim.EventLogger, sim.Maintainer).
type Store struct{ S *store.Store }

// LoadMeta implements sim.Store.
func (a *Store) LoadMeta() ([]byte, bool, error) { return a.S.GetMeta(metaKey) }

// SaveMeta implements sim.Store.
func (a *Store) SaveMeta(m []byte) error { return a.S.PutMeta(metaKey, m) }

// Get implements sim.Store.
func (a *Store) Get(c world.ChunkCoord, l sim.Layer) ([]byte, bool, error) {
	return a.S.Get(c, kindOf(l))
}

// Put implements sim.Store; nil data deletes the record.
func (a *Store) Put(c world.ChunkCoord, l sim.Layer, data []byte) error {
	if data == nil {
		if !slices.Contains(a.S.Kinds(c), kindOf(l)) {
			return nil // nothing stored: no tombstone needed
		}
		return a.S.Delete(c, kindOf(l))
	}
	return a.S.Put(c, kindOf(l), data)
}

// Chunks implements sim.Store.
func (a *Store) Chunks(l sim.Layer) ([]world.ChunkCoord, error) {
	k := kindOf(l)
	var cs []world.ChunkCoord
	for c := range a.S.Chunks() {
		if slices.Contains(a.S.Kinds(c), k) {
			cs = append(cs, c)
		}
	}
	return cs, nil
}

// Commit implements sim.Store.
func (a *Store) Commit(uint8, string) (int64, error) {
	st, err := a.S.Commit()
	return st.BytesWritten, err
}

// Close implements sim.Store.
func (a *Store) Close() error { return a.S.Close() }

// AppendEvent implements sim.EventLogger.
func (a *Store) AppendEvent(simTime float64, payload []byte) error {
	return a.S.AppendEvent(simTime, payload)
}

// TakeSnapshot implements sim.Snapshotter.
func (a *Store) TakeSnapshot(name string) error { return a.S.Snapshot(name) }

// Snapshot implements sim.Snapshotter: list (JSON {"snapshots":[{name,seq}]}),
// restore ({"restored":name}) and clone ({"cloned_to":dir}).
func (a *Store) Snapshot(op uint8, nameOrDir string) (string, error) {
	var res any
	switch op {
	case proto.SnapshotList:
		type snap struct {
			Name string `json:"name"`
			Seq  uint64 `json:"seq"`
		}
		list := []snap{}
		for _, s := range a.S.Snapshots() {
			list = append(list, snap{s.Name, s.Seq})
		}
		res = map[string]any{"snapshots": list}
	case proto.SnapshotRestore:
		if err := a.S.Restore(nameOrDir); err != nil {
			return "", err
		}
		res = map[string]any{"restored": nameOrDir}
	case proto.SnapshotClone:
		if nameOrDir == "" {
			return "", errors.New("clone needs a target directory")
		}
		if ok, err := StoreExists(nameOrDir); err != nil || ok {
			return "", fmt.Errorf("clone target %q already holds a world", nameOrDir)
		}
		if err := a.S.Clone(nameOrDir); err != nil {
			return "", err
		}
		res = map[string]any{"cloned_to": nameOrDir}
	default:
		return "", fmt.Errorf("unknown snapshot op %d", op)
	}
	b, err := json.Marshal(res)
	return string(b), err
}

// Compact implements sim.Maintainer.
func (a *Store) Compact() (map[string]any, error) {
	st, err := a.S.Compact()
	if err != nil {
		return nil, err
	}
	if st.FilesIn == 0 && len(st.DroppedCorrupt) == 0 {
		return nil, nil // nothing to do
	}
	m := map[string]any{"files_in": st.FilesIn, "files_out": st.FilesOut, "bytes_in": st.BytesIn,
		"bytes_out": st.BytesOut, "ms": float64(st.Duration.Microseconds()) / 1000}
	if n := len(st.DroppedCorrupt); n > 0 {
		m["dropped_corrupt"] = n
	}
	return m, nil
}

// Recovery implements sim.Maintainer.
func (a *Store) Recovery() map[string]any {
	r := a.S.Recovery()
	if r.TornTailBytes == 0 && r.FallbackScans == 0 && len(r.CorruptRecords) == 0 && r.CorruptRegions == 0 && len(r.Notes) == 0 {
		return nil
	}
	return map[string]any{"torn_tail_bytes": r.TornTailBytes, "fallback_scans": r.FallbackScans,
		"corrupt_records": len(r.CorruptRecords), "corrupt_regions": r.CorruptRegions, "notes": r.Notes}
}
