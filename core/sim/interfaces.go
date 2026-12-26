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

// Snapshotter is optionally implemented by stores supporting SnapshotOp
// and named snapshots (Save kind 2, historical persistence).
type Snapshotter interface {
	// Snapshot runs op (proto.SnapshotList/Restore/Clone) on the committed
	// state and returns a JSON result. After Restore the store holds the
	// snapshot's state (pending changes discarded).
	Snapshot(op uint8, nameOrDir string) (json string, err error)
	// TakeSnapshot names the last committed state.
	TakeSnapshot(name string) error
}

// EventLogger is optionally implemented by stores that keep a timestamped
// event log (historical persistence). Events become durable at Commit.
type EventLogger interface {
	AppendEvent(simTime float64, payload []byte) error
}

// Maintainer is optionally implemented by stores that need maintenance off
// the hot path. The engine calls Compact when a world is opened.
type Maintainer interface {
	// Compact reclaims space if worthwhile; the result describes what it did.
	Compact() (map[string]any, error)
	// Recovery describes what opening the store repaired (nil if nothing).
	Recovery() map[string]any
}

// DebrisTracker is optionally implemented by the Settlement layer.
// DebrisUnsettled reports whether any detached component lacks a settled
// pose: debris that may still be moving on the client, whose current state
// only the client can report (the engine asks for it before an autosave).
type DebrisTracker interface {
	DebrisUnsettled() bool
}

// StoreOpener opens (create = true: creates if missing) the store at dir.
type StoreOpener func(dir string, create bool) (Store, error)

// StoreProbe reports whether dir holds a saved world, without creating or
// modifying anything.
type StoreProbe func(dir string) (bool, error)

// LayerStore is a store view restricted to one layer; it is handed to
// settlement components so they can persist their deltas. Writes become
// durable at the next Save. Safe for concurrent use.
type LayerStore interface {
	Get(c world.ChunkCoord) ([]byte, bool, error)
	Put(c world.ChunkCoord, data []byte) error // nil deletes
	// Chunks lists the chunks holding a blob in this layer, in any order.
	Chunks() ([]world.ChunkCoord, error)
}

// WorldContext is what a per-world component receives when a world opens.
type WorldContext struct {
	Config  world.Config
	Terrain *terrain.Generator // unmodified generated terrain (no edits, no settlement)
	Store   LayerStore         // the component's own layer
	// Corrupt reports a stored chunk delta that could not be read or
	// decoded. The component skips it (the chunk falls back to generated
	// content for that layer); the engine lists it in WorldInfo and Stats.
	Corrupt func(c world.ChunkCoord, err error)
	// VegetationFactor is the settlement's vegetation factor at a world
	// position (0 cleared .. 1 natural), set for the vegetation layer when
	// the settlement implements VegetationFactorer; nil otherwise.
	VegetationFactor func(x, z float64) float64
	// Settlement, Environment and SimTime are set for the population
	// layer only (Settlement / Environment nil when the world has none).
	Settlement  Settlement
	Environment Environment
	SimTime     float64
	// PopulationState lets a factory identify a legacy census before creating households.
	PopulationState []byte
	// TerrainEditOffset (population layer only) returns the current height
	// change of the ground at a world position caused by TerrainEdit events
	// (0 where nothing was edited): the edited surface is the generated,
	// graded surface plus this offset, exactly as in TERRAIN sections. Call
	// it from the engine goroutine (Population.Advance).
	TerrainEditOffset func(x, z float64) float64
	// SettlementIndexGen (settlement layer only), when non-zero, is the
	// generation version whose component indices the stored deltas use: the
	// layer must remap them to this core's layout while loading and mark
	// the remapped chunks dirty (see GenStep 3 -> 4).
	SettlementIndexGen uint32
}

// VegetationFactorer is optionally implemented by a Settlement to tell the
// vegetation layer where it may grow (settle.Plan.VegetationFactor).
type VegetationFactorer interface {
	VegetationFactor(x, z float64) float64
}

// Effect reports what an applied event changed. An event that changed
// nothing (a duplicate or late report) returns the zero Effect: no version
// bump, no re-issue.
type Effect struct {
	// Chunks whose content changed; the engine bumps their version,
	// persists them at the next commit and re-issues them to the client
	// (also when the client reported the change itself: the re-issued
	// chunk is authoritative and supersedes any frame generated before the
	// change that may still be in flight).
	Chunks []world.ChunkCoord
	// Sections names the ChunkData sections of Chunks that changed (bit
	// 1<<tag, stream.SectionsOf); chunks the client already holds are
	// re-issued as partial updates carrying only these. 0 = all sections.
	Sections stream.Sections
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
	// ApplyEvent applies ObjectMoved, ObjectSpawned (the engine has already
	// allocated an id when the client sent 0), ObjectRemoved,
	// ComponentDestroyed, ComponentDamaged and DebrisSettled events.
	ApplyEvent(ev *proto.Event) (Effect, error)
	// ResetChunks discards deltas for the given chunks (nil = whole world)
	// and returns the chunks whose content changed.
	ResetChunks(cs []world.ChunkCoord) ([]world.ChunkCoord, error)
	// Flush writes changed chunk deltas to the layer store (called before
	// every commit).
	Flush() error
	// Info adds entries (materials, prop_kinds, settlement summary...) to
	// WorldInfo.info_json.
	Info(info map[string]any)
}

// Vegetation is the vegetation layer. It owns the VegetationDestroyed
// deltas (layer LayerVegetation, written through its LayerStore).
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

// ViewerState is the viewer as the population sees it (the last SetViewer)
// plus the client-reported obstacles (the last Obstacles message).
type ViewerState struct {
	Valid         bool // false until the client sent SetViewer
	Pos           [3]float64
	DetailRadiusM float64
	// Obstacles are the validated client-reported bodies (player first if
	// reported) the near tier walks around; only valid during the call.
	Obstacles []proto.Obstacle
}

// PopulationStats are the population counters reported in Stats.
type PopulationStats struct {
	Residents  int     `json:"npc_residents"`
	Households int     `json:"npc_households"`
	Active     int     `json:"npc_active"`     // individually simulated (near tier)
	ActiveCap  int     `json:"npc_active_cap"` // bound on Active
	InRadius   int     `json:"npc_in_radius"`  // visible people inside the detail radius (before the cap)
	Away       int     `json:"npc_away"`       // off the map at the last selection
	Displaced  int     `json:"npc_displaced"`  // households whose home is uninhabitable
	TickMicros float64 `json:"npc_tick_us"`    // cost of the last Advance
	Obstacles  int     `json:"npc_obstacles"`  // client obstacles used by the last Advance
	Avoiding   int     `json:"npc_avoiding"`   // active people stepping around an obstacle
	Waiting    int     `json:"npc_waiting"`    // active people waiting for an obstacle to clear
}

// Router is optionally implemented by a Population that can plan walkable
// routes on its walkway network (GetRoute). Route must be safe to call on
// the engine goroutine between Advance calls.
type Router interface {
	Route(from, to [2]float64, mode uint8) proto.Route
}

// Population is the population layer: residents, their routines and the
// individually simulated people near the viewer.
type Population interface {
	// Advance moves the population to simTime (simDT sim seconds and
	// realDT real seconds after the previous call; simDT is 0 while the
	// clock is paused). It pushes NpcIdentity / NpcPlace / NpcBatch
	// messages through emit (synchronously; a message is only valid during
	// the call). It reports whether persistent population state changed.
	Advance(simTime, simDT, realDT float64, v ViewerState, emit func(proto.Message)) (changed bool)
	// EnvChanged tells the population that the environment controls
	// changed (clock jump or weather override), so cached plans are stale.
	EnvChanged()
	// Info adds the population summary to WorldInfo.info_json.
	Info(info map[string]any)
	// Stats returns the counters of the last Advance; safe for concurrent use.
	Stats() PopulationStats
}

// PopulationPersister is optionally implemented by a Population whose
// deviations from the generated routines are saved in the world meta
// (field "pop") and restored right after the factory creates it on load.
type PopulationPersister interface {
	MarshalState() ([]byte, error)
	RestoreState([]byte) error
}

// Factories create per-world components. A nil factory means the world has
// none of that component: no settlement (bare terrain), no vegetation, no
// environment model (no EnvState pushes), no population.
type (
	SettlementFactory  func(ctx context.Context, w WorldContext) (Settlement, error)
	VegetationFactory  func(ctx context.Context, w WorldContext) (Vegetation, error)
	EnvironmentFactory func(ctx context.Context, cfg world.Config, simTime float64) (Environment, error)
	// PopulationFactory receives the world's settlement and environment in
	// WorldContext (either may be nil) and the sim time in SimTime.
	PopulationFactory func(ctx context.Context, w WorldContext) (Population, error)
)
