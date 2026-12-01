package sim

import (
	"context"

	"ultrareal/core/proto"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// The interfaces in this file are what the engine needs from the parts of
// the core that are integrated next (settlements/structure, vegetation,
// environment, persistence). They are deliberately small and defined here,
// by the consumer; implementations live in their own packages and are wired
// in through Options factories.

// Layer namespaces per-chunk delta blobs in the store. Values are part of
// the save format.
type Layer uint16

// Store layers.
const (
	// LayerEngine holds the engine's own chunk delta (version + terrain edits).
	LayerEngine Layer = 1
	// LayerSettlement is reserved for the settlement/structure layer.
	LayerSettlement Layer = 2
	// LayerVegetation is reserved for the vegetation layer.
	LayerVegetation Layer = 3
)

// Store persists a world: one meta blob plus sparse per-chunk, per-layer
// delta blobs (differences from the generated world). The engine calls it
// from its own goroutine only; implementations need not be concurrent-safe
// unless they hand LayerStore views to other components.
type Store interface {
	// LoadMeta returns the stored meta blob; ok is false for an empty store.
	LoadMeta() (meta []byte, ok bool, err error)
	// SaveMeta replaces the meta blob (durable after Commit).
	SaveMeta(meta []byte) error
	// Get returns a chunk's blob for a layer; ok is false if none.
	Get(c world.ChunkCoord, l Layer) (data []byte, ok bool, err error)
	// Put stores a chunk's blob; nil data deletes it (durable after Commit).
	Put(c world.ChunkCoord, l Layer, data []byte) error
	// Chunks lists every chunk holding a blob in layer l, in any order.
	Chunks(l Layer) ([]world.ChunkCoord, error)
	// Commit makes all changes durable atomically and returns the bytes written.
	Commit(kind uint8, name string) (bytesWritten int64, err error)
	// Close releases resources without committing.
	Close() error
}

// Snapshotter is optionally implemented by stores supporting SnapshotOp.
type Snapshotter interface {
	// Snapshot runs op (proto.SnapshotList/Restore/Clone) and returns a JSON result.
	Snapshot(op uint8, nameOrDir string) (json string, err error)
}

// StoreOpener opens (create = true: creates if missing) the store at dir.
type StoreOpener func(dir string, create bool) (Store, error)

// LayerStore is a store view restricted to one layer; it is handed to
// settlement and vegetation components so they can persist their deltas.
// Writes become durable at the next Save. Safe for concurrent use.
type LayerStore interface {
	Get(c world.ChunkCoord) ([]byte, bool, error)
	Put(c world.ChunkCoord, data []byte) error
}

// WorldContext is what a per-world component receives when a world opens.
type WorldContext struct {
	Config  world.Config
	Terrain *terrain.Generator // unmodified generated terrain (no edits, no settlement)
	Store   LayerStore         // the component's own layer
	// VegetationFactor is the settlement's vegetation factor at a world
	// position (0 cleared .. 1 natural), set for the vegetation layer when
	// the settlement implements VegetationFactorer; nil otherwise.
	VegetationFactor func(x, z float64) float64
}

// VegetationFactorer is optionally implemented by a Settlement to tell the
// vegetation layer where it may grow (settle.Plan.VegetationFactor).
type VegetationFactorer interface {
	VegetationFactor(x, z float64) float64
}

// Effect reports what an applied event changed.
type Effect struct {
	// Chunks whose content changed; the engine bumps their version and
	// re-issues them to the client.
	Chunks []world.ChunkCoord
	// Structural updates to push (components that detached or were damaged).
	Structural []proto.StructuralUpdate
}

// ChunkFiller adds sections to a chunk frame. It is called concurrently
// from generation workers and must be a pure function of (world, key, its
// own persisted deltas).
type ChunkFiller interface {
	FillChunk(ctx context.Context, key stream.Key, cd *proto.ChunkData) error
}

// Settlement is the settlement/structure layer: it flattens lots and lays
// roads (terrain.Modifier, applied before terrain edits), supplies
// buildings, props, meshes and point features per chunk, and owns building,
// component and free-object state.
type Settlement interface {
	terrain.Modifier
	ChunkFiller
	// ApplyEvent applies ObjectMoved, ObjectSpawned, ObjectRemoved,
	// ComponentDestroyed, ComponentDamaged and DebrisSettled events.
	ApplyEvent(ev *proto.Event) (Effect, error)
	// ResetChunks discards deltas for the given chunks (nil = whole world)
	// and returns the chunks whose content changed.
	ResetChunks(cs []world.ChunkCoord) ([]world.ChunkCoord, error)
	// Info adds entries (materials, prop_kinds, settlement summary...) to
	// WorldInfo.info_json.
	Info(info map[string]any)
}

// Vegetation is the vegetation layer.
type Vegetation interface {
	ChunkFiller
	// ApplyEvent applies VegetationDestroyed.
	ApplyEvent(ev *proto.Event) (Effect, error)
	// ResetChunks discards deltas (nil = whole world); returns changed chunks.
	ResetChunks(cs []world.ChunkCoord) ([]world.ChunkCoord, error)
	// Info adds entries (species...) to WorldInfo.info_json.
	Info(info map[string]any)
}

// Environment is the time/season/weather model. The engine owns the clock
// (sim time, time_scale, paused); the environment derives state from it.
type Environment interface {
	// Control applies an EnvControl JSON document (set_time_of_day_h,
	// set_day_of_year, weather override; time_scale/paused are also passed).
	Control(jsonDoc []byte) error
	// Advance moves the model to simTime (dt sim seconds later). It returns
	// the state and whether it should be pushed to the client now.
	Advance(simTime, dt float64) (proto.EnvState, bool)
}

// EnvironmentPersister is optionally implemented by an Environment whose
// state (calendar, weather override, surface wetness/snow) is saved in the
// world meta and restored right after the factory creates it on load.
type EnvironmentPersister interface {
	MarshalState() ([]byte, error)
	RestoreState([]byte) error
}

// Factories create per-world components. A nil factory means the world has
// none of that component: no settlement (bare terrain), no vegetation, no
// environment model (no EnvState pushes).
type (
	SettlementFactory  func(ctx context.Context, w WorldContext) (Settlement, error)
	VegetationFactory  func(ctx context.Context, w WorldContext) (Vegetation, error)
	EnvironmentFactory func(ctx context.Context, cfg world.Config, simTime float64) (Environment, error)
)
