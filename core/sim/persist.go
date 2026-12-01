package sim

import (
	"encoding/json"

	"ultrareal/core/world"
)

// worldMeta is the engine's meta blob in the store. It is rewritten on every
// commit and must stay small.
type worldMeta struct {
	Config     world.Config `json:"config"`
	GenVersion uint32       `json:"gen_version"`
	SimTimeS   float64      `json:"sim_time_s"`
	// NextRuntimeID is the counter for core-allocated runtime entity ids
	// (ObjectSpawned with id 0); ids are world.RuntimeIDBit | counter.
	NextRuntimeID uint64 `json:"next_runtime_id,omitempty"`
	// Viewer is the last SetViewer (the player's position) at commit time.
	Viewer *viewerMeta `json:"viewer,omitempty"`
	// Env is the environment's own state (EnvironmentPersister).
	Env json.RawMessage `json:"env,omitempty"`
	// Pop is the population's own state (PopulationPersister): its
	// deviations from the generated routines.
	Pop json.RawMessage `json:"pop,omitempty"`
	// SettlementIndexGen, when non-zero, is the generation version whose
	// building component indices the stored settlement deltas still use
	// (set by a migration step; the settlement layer remaps them on load
	// and the engine commits at once, which clears it).
	SettlementIndexGen uint32 `json:"settlement_index_gen,omitempty"`
}

// viewerMeta is the persisted viewer / player state.
type viewerMeta struct {
	Pos           [3]float64 `json:"pos"`
	LoadRadiusM   float32    `json:"load_radius_m"`
	DetailRadiusM float32    `json:"detail_radius_m"`
}

// persistenceName names a mode for WorldInfo and Stats.
func persistenceName(m world.PersistenceMode) string {
	switch m {
	case world.PersistDisabled:
		return "disabled"
	case world.PersistSeedOnly:
		return "seed_only"
	case world.PersistPersistent:
		return "persistent"
	case world.PersistHistorical:
		return "historical"
	}
	return "unknown"
}

// seedOnlyStore implements PersistSeedOnly: chunk deltas live in memory for
// the session only, while meta (config, seed, sim time, viewer) is written
// and committed to the disk store. Optional store capabilities (snapshots,
// event log, maintenance) are not offered.
type seedOnlyStore struct {
	disk Store
	mem  *MemStore
}

func newSeedOnlyStore(disk Store) *seedOnlyStore {
	return &seedOnlyStore{disk: disk, mem: NewMemStore()}
}

func (s *seedOnlyStore) LoadMeta() ([]byte, bool, error) { return s.disk.LoadMeta() }
func (s *seedOnlyStore) SaveMeta(m []byte) error         { return s.disk.SaveMeta(m) }
func (s *seedOnlyStore) Get(c world.ChunkCoord, l Layer) ([]byte, bool, error) {
	return s.mem.Get(c, l)
}
func (s *seedOnlyStore) Put(c world.ChunkCoord, l Layer, d []byte) error { return s.mem.Put(c, l, d) }
func (s *seedOnlyStore) Chunks(l Layer) ([]world.ChunkCoord, error)      { return s.mem.Chunks(l) }
func (s *seedOnlyStore) Commit(kind uint8, name string) (int64, error) {
	return s.disk.Commit(kind, name)
}
func (s *seedOnlyStore) Close() error { return s.disk.Close() }
