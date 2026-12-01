package sim

import (
	"maps"
	"slices"
	"sync"

	"ultrareal/core/world"
)

// MemStore is an in-memory Store: the store used when persistence is
// disabled (save_dir ""). Nothing survives the process; Commit writes 0
// bytes. It is safe for concurrent use.
type MemStore struct {
	mu    sync.Mutex
	meta  []byte
	blobs map[memKey][]byte
}

type memKey struct {
	c world.ChunkCoord
	l Layer
}

// NewMemStore returns an empty in-memory store.
func NewMemStore() *MemStore { return &MemStore{blobs: map[memKey][]byte{}} }

// LoadMeta implements Store.
func (m *MemStore) LoadMeta() ([]byte, bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return slices.Clone(m.meta), m.meta != nil, nil
}

// SaveMeta implements Store.
func (m *MemStore) SaveMeta(meta []byte) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.meta = slices.Clone(meta)
	return nil
}

// Get implements Store.
func (m *MemStore) Get(c world.ChunkCoord, l Layer) ([]byte, bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	b, ok := m.blobs[memKey{c, l}]
	return slices.Clone(b), ok, nil
}

// Put implements Store.
func (m *MemStore) Put(c world.ChunkCoord, l Layer, data []byte) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if data == nil {
		delete(m.blobs, memKey{c, l})
	} else {
		m.blobs[memKey{c, l}] = slices.Clone(data)
	}
	return nil
}

// Chunks implements Store.
func (m *MemStore) Chunks(l Layer) ([]world.ChunkCoord, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	var cs []world.ChunkCoord
	for _, k := range slices.Collect(maps.Keys(m.blobs)) {
		if k.l == l {
			cs = append(cs, k.c)
		}
	}
	return cs, nil
}

// Commit implements Store; in memory there is nothing to write.
func (m *MemStore) Commit(uint8, string) (int64, error) { return 0, nil }

// Close implements Store.
func (m *MemStore) Close() error { return nil }

// layerView adapts a Store to LayerStore with a mutex (the engine goroutine
// and component goroutines may use the store concurrently).
type layerView struct {
	mu *sync.Mutex
	s  Store
	l  Layer
}

func (v layerView) Get(c world.ChunkCoord) ([]byte, bool, error) {
	v.mu.Lock()
	defer v.mu.Unlock()
	return v.s.Get(c, v.l)
}

func (v layerView) Put(c world.ChunkCoord, data []byte) error {
	v.mu.Lock()
	defer v.mu.Unlock()
	return v.s.Put(c, v.l, data)
}

// Chunks lists the chunks holding a blob in this layer.
func (v layerView) Chunks() ([]world.ChunkCoord, error) {
	v.mu.Lock()
	defer v.mu.Unlock()
	return v.s.Chunks(v.l)
}
