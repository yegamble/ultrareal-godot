// Package sim implements the Engine: it owns a world, consumes request
// frames from a client and produces reply and push frames.
//
// Threading: Handle may be called from any goroutine and never blocks; it
// queues the frame for the engine goroutine, which processes frames strictly
// in arrival order. Chunk generation runs on the stream worker pool.
// Outgoing frames are taken with Next / TryNext (one consumer).
package sim

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"sync"
	"sync/atomic"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// DefaultAutosave is the default real-time interval between autosaves.
const DefaultAutosave = 2 * time.Minute

// DefaultAutosaveGrace is how long (real time) an autosave waits for the
// client's answer to its SaveRequest before it commits without it.
const DefaultAutosaveGrace = 10 * time.Second

// Options configure an Engine. The zero value is valid: in-memory worlds
// only, bare terrain, no environment model.
type Options struct {
	CoreVersion string // reported in HelloAck (default "ultrareal-core dev")

	Workers        int // generation workers (default GOMAXPROCS-1, min 1)
	OutboxChunks   int // max queued ChunkData frames (default 64)
	RegionCache    int // erosion regions kept in memory (default 32)
	SpawnSearchM   float64
	StreamOverride stream.Config // advanced: LOD distances, hysteresis

	// ValidateOpen, when set, can refuse a request before closing the current
	// world or probing the filesystem. It must not retain the request.
	ValidateOpen func(*proto.OpenWorld) error
	// OpenStore opens persistent stores for a non-empty save_dir. Nil means
	// this build has no persistence: OpenWorld with a save_dir fails.
	OpenStore StoreOpener
	// StoreExists probes a save_dir without touching it (needed so that
	// creating a persistence-disabled world and failed loads write nothing).
	StoreExists StoreProbe
	// AutosaveInterval is the real time (sum of Tick dt) between autosaves
	// of a persistent world with unsaved changes. 0 = DefaultAutosave,
	// negative disables autosave.
	AutosaveInterval time.Duration
	// AutosaveGrace is how long an autosave with debris in flight waits
	// for the client's in-flight report and Save after its SaveRequest
	// (0 = DefaultAutosaveGrace).
	AutosaveGrace time.Duration

	// GenSteps is the registry of generation-version migration steps
	// (nil = DefaultGenSteps; tests inject their own).
	GenSteps []GenStep

	// Diagnostics handles the reserved diagnostics message range (nil:
	// such frames are ignored like unknown types).
	Diagnostics DiagnosticsFactory

	// Component factories (nil = component absent).
	Settlement  SettlementFactory
	Vegetation  VegetationFactory
	Environment EnvironmentFactory
	Population  PopulationFactory

	// TerrainOptions is passed to the terrain generator (tests use it to
	// shrink erosion work; never set it for real worlds).
	TerrainOptions terrain.Options

	Logger *slog.Logger
}

// Engine is the simulation core behind one client connection.
type Engine struct {
	opts Options
	log  *slog.Logger
	out  *stream.Outbox

	// Inbox: Handle appends whole frames to inBuf; the engine goroutine
	// swaps it with inSpare and processes the batch in place (two
	// alternating buffers: no allocation per frame once warm).
	inMu    sync.Mutex
	inBuf   []byte
	inSpare []byte
	inWake  chan struct{}
	msgs    msgCache

	ctx       context.Context
	cancel    context.CancelFunc
	actorDone chan struct{}
	done      chan struct{} // closed once Shutdown has been processed
	closeOnce sync.Once
	closeErr  error

	// Owned by the engine goroutine.
	w         *worldState
	rejected  bool // Hello with an incompatible version
	shutdown  bool
	simTime   float64
	timeScale float64
	paused    bool
	sinceSave float64 // real seconds since the last commit (autosave clock)
	saveAsked bool    // a SaveRequest is waiting for the client's Save (reset by any commit)
	evBuf     []byte
	changeBuf []stream.Change
	structBuf []pendingStructural
	diag      Diagnostics
	emit      func(proto.Message) // pushes a population message (req 0)

	stats counters
}

type counters struct {
	framesIn, bytesIn, framesInvalid atomic.Int64
	eventsApplied, eventsUnhandled   atomic.Int64
	eventsInvalid, chunksInvalidated atomic.Int64
	eventsNoop                       atomic.Int64
	obstaclesInvalid                 atomic.Int64
	saves, autosaves, saveErrors     atomic.Int64
	saveRequests, saveUnanswered     atomic.Int64
	lastSaveBytes                    atomic.Int64
	lastSaveMicros                   atomic.Int64
	corrupt                          atomic.Int64
	worldOpen                        atomic.Bool
	persistence                      atomic.Value // string
	simTimeBits                      atomic.Uint64
	streamer                         atomic.Pointer[stream.Streamer]
	gen                              atomic.Pointer[terrain.Generator]
	pop                              atomic.Pointer[popRef]
}

// popRef lets Stats reach the open world's population from any goroutine.
type popRef struct{ p Population }

// New starts an engine. Call Close to stop it.
func New(opts Options) *Engine {
	if opts.CoreVersion == "" {
		opts.CoreVersion = "ultrareal-core dev"
	}
	if opts.OutboxChunks <= 0 {
		opts.OutboxChunks = 64
	}
	if opts.SpawnSearchM <= 0 {
		opts.SpawnSearchM = 1500
	}
	if opts.AutosaveInterval == 0 {
		opts.AutosaveInterval = DefaultAutosave
	}
	if opts.AutosaveGrace <= 0 {
		opts.AutosaveGrace = DefaultAutosaveGrace
	}
	lg := opts.Logger
	if lg == nil {
		lg = slog.New(slog.DiscardHandler)
	}
	ctx, cancel := context.WithCancel(context.Background())
	e := &Engine{
		opts: opts, log: lg, out: stream.NewOutbox(opts.OutboxChunks),
		inWake: make(chan struct{}, 1), ctx: ctx, cancel: cancel,
		actorDone: make(chan struct{}), done: make(chan struct{}), timeScale: 1,
	}
	e.stats.persistence.Store("")
	e.emit = func(m proto.Message) { e.reply(0, m) }
	if opts.Diagnostics != nil {
		e.diag = opts.Diagnostics(DiagSink{e})
	}
	go e.run()
	return e
}

// Handle queues one complete frame (with its u32 length prefix) for
// processing. It copies frame (the caller keeps ownership), never blocks
// and does not allocate in steady state. Bytes that do not start with a
// plausible frame header are counted as invalid and dropped.
func (e *Engine) Handle(frame []byte) {
	if len(frame) < 4 || int(uint32(frame[0])|uint32(frame[1])<<8|uint32(frame[2])<<16|uint32(frame[3])<<24) != len(frame)-4 {
		e.stats.framesInvalid.Add(1)
		return
	}
	e.inMu.Lock()
	e.inBuf = append(e.inBuf, frame...)
	e.inMu.Unlock()
	select {
	case e.inWake <- struct{}{}:
	default:
	}
}

// Next blocks until an outgoing frame is available or ctx ends. The caller
// owns the returned buffer and may give it back with Recycle.
func (e *Engine) Next(ctx context.Context) ([]byte, error) { return e.out.Next(ctx) }

// TryNext returns the next outgoing frame without blocking.
func (e *Engine) TryNext() ([]byte, bool) { return e.out.TryNext() }

// PendingLen returns the size of the next outgoing frame (0 = none).
func (e *Engine) PendingLen() int { return e.out.PeekLen() }

// PollInto copies as many whole pending frames as fit into dst and returns
// the bytes written (0 if none is pending or the next one does not fit; see
// PendingLen). It never blocks and does not allocate.
func (e *Engine) PollInto(dst []byte) int { return e.out.PollInto(dst) }

// Recycle returns a frame buffer obtained from Next/TryNext.
func (e *Engine) Recycle(b []byte) { e.out.Recycle(b) }

// Done is closed after a Shutdown request has been processed (Bye queued).
func (e *Engine) Done() <-chan struct{} { return e.done }

// Close stops the engine: pending requests are dropped, the open world is
// closed (pending deltas committed unless persistence is disabled) and the
// outbox is closed (already queued frames remain readable). When Close
// returns, no goroutine started by the engine is running. Idempotent.
func (e *Engine) Close() error {
	e.closeOnce.Do(func() {
		e.cancel()
		<-e.actorDone
		if e.diag != nil {
			e.out.Close() // releases diagnostic producers blocked on backpressure
			e.diag.Close()
		}
		e.closeErr = e.closeWorld(true)
		e.out.Close()
	})
	return e.closeErr
}

func (e *Engine) run() {
	defer close(e.actorDone)
	for {
		e.inMu.Lock()
		batch := e.inBuf
		e.inBuf = e.inSpare[:0]
		e.inMu.Unlock()
		for b := batch; len(b) > 0; {
			if e.ctx.Err() != nil {
				return
			}
			n := 4 + int(uint32(b[0])|uint32(b[1])<<8|uint32(b[2])<<16|uint32(b[3])<<24) // checked in Handle
			e.process(b[:n])
			b = b[n:]
		}
		e.inMu.Lock()
		if cap(batch) <= 1<<20 { // keep a modest buffer, drop huge ones
			e.inSpare = batch[:0]
		} else {
			e.inSpare = nil
		}
		e.inMu.Unlock()
		if len(batch) > 0 {
			continue
		}
		select {
		case <-e.inWake:
		case <-e.ctx.Done():
			return
		}
	}
}

func (e *Engine) reply(req uint32, m proto.Message) {
	e.out.PushControl(proto.AppendMessage(e.out.GetBuf(), req, m))
}

// replyBarrier queues a reply that the client receives only after every
// frame queued before it (SaveResult, Bye; see stream.Outbox.PushControlBarrier).
// Requests are processed in order, so the client then holds every
// StructuralUpdate caused by the requests it sent before this one.
func (e *Engine) replyBarrier(req uint32, m proto.Message) {
	e.out.PushControlBarrier(proto.AppendMessage(e.out.GetBuf(), req, m))
}

func (e *Engine) process(raw []byte) {
	f, n, err := proto.ParseFrame(raw)
	if err != nil || n != len(raw) {
		e.stats.framesInvalid.Add(1)
		e.log.Warn("invalid frame", "err", err, "len", len(raw))
		return
	}
	e.stats.framesIn.Add(1)
	e.stats.bytesIn.Add(int64(len(raw)))
	if e.rejected || e.shutdown {
		return
	}
	if f.Type >= proto.DiagFirst && e.diag != nil {
		e.diag.Handle(bytes.Clone(raw))
		return
	}
	m := e.msgs.get(f.Type)
	if m == nil || f.Type >= 0x80 {
		return // unknown or core->client type: ignored (forward compatibility)
	}
	if err := m.DecodePayload(f.Payload); err != nil && !errors.Is(err, proto.ErrUnknownEvent) {
		e.stats.framesInvalid.Add(1)
		e.log.Warn("undecodable frame", "type", f.Type, "err", err)
		return
	}
	switch m := m.(type) {
	case *proto.Hello:
		e.reply(f.Req, &proto.HelloAck{ProtoVersion: proto.Version, GenVersion: world.GenVersion, CoreVersion: e.opts.CoreVersion})
		if m.ProtoVersion != proto.Version {
			e.rejected = true
		}
	case *proto.OpenWorld:
		e.reply(f.Req, e.openWorld(m))
	case *proto.SetViewer:
		if e.w != nil {
			e.w.viewer = &viewerMeta{Pos: m.Pos, LoadRadiusM: m.LoadRadiusM, DetailRadiusM: m.DetailRadius}
			e.w.viewerMoved = true
			e.w.stream.SetViewer(m.Pos[0], m.Pos[2], float64(m.LoadRadiusM), float64(m.DetailRadius))
		}
	case *proto.ReportEvents:
		e.reportEvents(m.Events)
	case *proto.Save:
		e.replyBarrier(f.Req, e.save(m))
	case *proto.GetStats:
		e.reply(f.Req, &proto.Stats{JSON: e.statsJSON()})
	case *proto.EnvControl:
		e.envControl(m)
	case *proto.Reset:
		e.reply(f.Req, e.reset(m))
	case *proto.Shutdown:
		if w := e.w; w != nil && w.disk && e.unsaved(w) {
			if _, err := e.commit(w, proto.SaveAuto, "shutdown"); err != nil {
				e.log.Warn("save on shutdown failed", "err", err)
			}
		}
		e.replyBarrier(f.Req, &proto.Bye{})
		e.shutdown = true
		close(e.done)
	case *proto.Tick:
		e.tick(m.DT)
	case *proto.SnapshotOp:
		e.reply(f.Req, e.snapshot(m))
	case *proto.GetOverview:
		e.getOverview(f.Req, m)
	case *proto.Obstacles:
		e.setObstacles(m.Obstacles)
	case *proto.GetRoute:
		e.reply(f.Req, e.route(m))
	}
}

// setObstacles keeps the valid entries (finite position, radius in
// (0, 10] m, height in (0, 20] m, at most proto.MaxObstacles) of the
// client's obstacle set; invalid entries are counted and dropped.
func (e *Engine) setObstacles(obs []proto.Obstacle) {
	w := e.w
	if w == nil {
		return
	}
	w.obstacles = w.obstacles[:0]
	for _, o := range obs {
		ok := o.RadiusM > 0 && o.RadiusM <= 10 && o.HeightM > 0 && o.HeightM <= 20
		for _, v := range o.Pos {
			ok = ok && !math.IsNaN(v) && !math.IsInf(v, 0)
		}
		if !ok || len(w.obstacles) == proto.MaxObstacles {
			e.stats.obstaclesInvalid.Add(1)
			continue
		}
		w.obstacles = append(w.obstacles, o)
	}
}

// route answers GetRoute from the population's walkway network.
func (e *Engine) route(m *proto.GetRoute) *proto.Route {
	w := e.w
	switch {
	case w == nil:
		return &proto.Route{Error: "no world open"}
	case m.Mode != proto.RouteWalk:
		return &proto.Route{Error: fmt.Sprintf("unknown route mode %d", m.Mode)}
	}
	for _, v := range [4]float64{m.From[0], m.From[1], m.To[0], m.To[1]} {
		if math.IsNaN(v) || math.IsInf(v, 0) {
			return &proto.Route{Error: "route endpoints must be finite"}
		}
	}
	r, ok := w.pop.(Router)
	if !ok {
		return &proto.Route{Error: "this world has no walkway network (no settlement)"}
	}
	rt := r.Route(m.From, m.To, m.Mode)
	return &rt
}

// ---------------------------------------------------------------- open/close

func parseConfig(js string) (world.Config, error) {
	var hdr struct {
		Version uint32 `json:"gen_version"`
		Preset  string `json:"preset"`
		Seed    uint64 `json:"seed,string"`
	}
	if js == "" {
		js = "{}"
	}
	if err := json.Unmarshal([]byte(js), &hdr); err != nil {
		return world.Config{}, fmt.Errorf("config_json: %w", err)
	}
	if hdr.Preset == "" {
		hdr.Preset = "custom"
	}
	cfg := world.DefaultConfig(hdr.Preset, hdr.Seed)
	// An old complete configuration still recreates its original floor plan.
	if hdr.Version != 0 {
		cfg.ConnectedRooms = false
	}
	if err := json.Unmarshal([]byte(js), &cfg); err != nil {
		return world.Config{}, fmt.Errorf("config_json: %w", err)
	}
	// A new world is always generated by this core's version; a client's
	// gen_version (e.g. a stale constant) does not select an algorithm.
	cfg.GenVersion = world.GenVersion
	if err := cfg.Validate(); err != nil {
		return world.Config{}, fmt.Errorf("config_json: %w", err)
	}
	return cfg, nil
}

func (e *Engine) openWorld(m *proto.OpenWorld) *proto.WorldInfo {
	fail := func(err error) *proto.WorldInfo {
		e.log.Warn("open world failed", "err", err)
		wi := &proto.WorldInfo{OK: false, Error: err.Error()}
		if le, ok := errLegacy(err); ok { // machine-readable pinned state
			if b, err := json.Marshal(map[string]any{"legacy_generation": le}); err == nil {
				wi.InfoJSON = string(b)
			}
		}
		return wi
	}
	if m.Mode > proto.OpenCreateOrLoad {
		return fail(fmt.Errorf("unknown open mode %d", m.Mode))
	}
	if e.opts.ValidateOpen != nil {
		if err := e.opts.ValidateOpen(m); err != nil {
			return fail(err)
		}
	}
	if err := e.closeWorld(true); err != nil {
		e.log.Warn("closing previous world", "err", err)
	}
	st, disk, err := e.openStore(m)
	if err != nil {
		return fail(err)
	}
	w, info, err := e.buildWorld(m, st, disk)
	if err != nil {
		st.Close()
		return fail(err)
	}
	e.install(w)
	return info
}

func (e *Engine) install(w *worldState) {
	e.w = w
	e.sinceSave = 0
	e.stats.worldOpen.Store(true)
	e.stats.streamer.Store(w.stream)
	e.stats.gen.Store(w.gen)
	e.stats.persistence.Store(persistenceName(w.mode))
	e.stats.corrupt.Store(int64(len(w.corrupt)))
	if w.pop != nil {
		e.stats.pop.Store(&popRef{w.pop})
	} else {
		e.stats.pop.Store(nil)
	}
}

// openStore picks and opens the store for an OpenWorld request. A
// persistence-disabled world and every failed request leave the save_dir
// untouched (when Options.StoreExists is set).
func (e *Engine) openStore(m *proto.OpenWorld) (st Store, disk bool, err error) {
	if m.SaveDir == "" {
		if m.Mode == proto.OpenLoad {
			return nil, false, errors.New("load requires a save_dir")
		}
		return NewMemStore(), false, nil
	}
	if e.opts.OpenStore == nil {
		return nil, false, errors.New("persistence is not available in this build (no store configured); use an empty save_dir")
	}
	exists, known := true, false
	if e.opts.StoreExists != nil {
		if exists, err = e.opts.StoreExists(m.SaveDir); err != nil {
			return nil, false, fmt.Errorf("probe %q: %w", m.SaveDir, err)
		}
		known = true
	}
	load := m.Mode == proto.OpenLoad || (m.Mode == proto.OpenCreateOrLoad && exists && known)
	switch {
	case known && load && !exists:
		return nil, false, fmt.Errorf("no world in %q", m.SaveDir)
	case known && m.Mode == proto.OpenCreate && exists:
		return nil, false, fmt.Errorf("a world already exists in %q", m.SaveDir)
	}
	if !load {
		cfg, err := parseConfig(m.ConfigJSON)
		if err != nil {
			return nil, false, err
		}
		if cfg.Persistence == world.PersistDisabled {
			return NewMemStore(), false, nil // nothing ever touches save_dir
		}
	}
	st, err = e.opts.OpenStore(m.SaveDir, !load)
	if err != nil {
		return nil, false, fmt.Errorf("open store %q: %w", m.SaveDir, err)
	}
	return st, true, nil
}

// buildWorld reads (or creates) the world meta in st and builds the world
// state, its components and the streamer.
func (e *Engine) buildWorld(m *proto.OpenWorld, st Store, disk bool) (*worldState, *proto.WorldInfo, error) {
	metaB, exists, err := st.LoadMeta()
	if err != nil {
		return nil, nil, fmt.Errorf("read world meta: %w", err)
	}
	var meta worldMeta
	var migrated *migrationResult
	switch {
	case exists && m.Mode == proto.OpenCreate:
		return nil, nil, fmt.Errorf("a world already exists in %q", m.SaveDir)
	case !exists && m.Mode == proto.OpenLoad:
		return nil, nil, fmt.Errorf("no world in %q", m.SaveDir)
	case exists:
		if err := json.Unmarshal(metaB, &meta); err != nil {
			return nil, nil, fmt.Errorf("world meta: %w", err)
		}
		if meta.GenVersion != world.GenVersion || meta.Config.GenVersion != world.GenVersion {
			steps := e.opts.GenSteps
			if steps == nil {
				steps = DefaultGenSteps()
			}
			if migrated, err = migrateGen(m.SaveDir, st, &meta, steps); err != nil {
				return nil, nil, err
			}
		}
		if err := meta.Config.Validate(); err != nil {
			return nil, nil, fmt.Errorf("stored config: %w", err)
		}
	default:
		cfg, err := parseConfig(m.ConfigJSON)
		if err != nil {
			return nil, nil, err
		}
		meta = worldMeta{Config: cfg, GenVersion: world.GenVersion}
	}
	cfg := meta.Config
	mode := cfg.Persistence
	if !disk {
		mode = world.PersistDisabled
	} else if mode == world.PersistDisabled {
		return nil, nil, fmt.Errorf("world in %q has persistence disabled and cannot be loaded", m.SaveDir)
	}
	extra := map[string]any{}
	if disk && exists {
		if mt, ok := st.(Maintainer); ok && mode != world.PersistSeedOnly {
			if r := mt.Recovery(); r != nil {
				extra["recovery"] = r
			}
			// Loading screen: the right moment to reclaim space.
			if c, err := mt.Compact(); err != nil {
				e.log.Warn("compaction failed", "err", err)
				extra["compaction_error"] = err.Error()
			} else if c != nil {
				extra["compaction"] = c
			}
		}
	}
	if mode == world.PersistSeedOnly {
		st = newSeedOnlyStore(st)
	}

	topts := e.opts.TerrainOptions
	if topts.RegionCache == 0 {
		topts.RegionCache = e.opts.RegionCache
	}
	gen, err := terrain.New(cfg, topts)
	if err != nil {
		return nil, nil, err
	}
	w := &worldState{cfg: gen.Config(), gen: gen, store: st, mode: mode, disk: disk, info: extra,
		nextID: max(meta.NextRuntimeID, 1), viewer: meta.Viewer,
		deltas: map[world.ChunkCoord]*chunkDelta{}, dirty: map[world.ChunkCoord]struct{}{}}
	w.bgCtx, w.bgCancel = context.WithCancel(e.ctx)
	if err := w.loadDeltas(); err != nil {
		w.bgCancel()
		return nil, nil, err
	}
	if !exists || migrated != nil {
		mb, _ := json.Marshal(meta)
		if err := st.SaveMeta(mb); err != nil {
			return nil, nil, fmt.Errorf("write world meta: %w", err)
		}
		if disk { // the created (or migrated) world is durable right away
			name := "create"
			if migrated != nil {
				name = "migrate"
			}
			if _, err := st.Commit(proto.SaveAuto, name); err != nil {
				return nil, nil, fmt.Errorf("commit %s: %w", name, err)
			}
		}
	}
	if migrated != nil {
		extra["migrated"] = migrated
	}
	ctx := e.ctx
	corrupt := func(l Layer) func(world.ChunkCoord, error) {
		return func(c world.ChunkCoord, err error) { w.reportCorrupt(c, l, err) }
	}
	if e.opts.Settlement != nil {
		if w.settle, err = e.opts.Settlement(ctx, WorldContext{Config: w.cfg, Terrain: gen,
			Store: layerView{&w.storeMu, st, LayerSettlement}, Corrupt: corrupt(LayerSettlement),
			SettlementIndexGen: meta.SettlementIndexGen}); err != nil {
			return nil, nil, fmt.Errorf("settlement: %w", err)
		}
	}
	// Stored settlement deltas in an older component layout are remapped by
	// the layer while loading; until a commit writes them back, the marker
	// stays in the meta (a crash before that commit remaps again).
	remapped := meta.SettlementIndexGen != 0 && w.settle != nil
	if !remapped {
		w.settleIdxGen = meta.SettlementIndexGen
	}
	if e.opts.Vegetation != nil {
		vc := WorldContext{Config: w.cfg, Terrain: gen, Store: layerView{&w.storeMu, st, LayerVegetation}, Corrupt: corrupt(LayerVegetation)}
		if vf, ok := w.settle.(VegetationFactorer); ok {
			vc.VegetationFactor = vf.VegetationFactor
		}
		if w.veg, err = e.opts.Vegetation(ctx, vc); err != nil {
			return nil, nil, fmt.Errorf("vegetation: %w", err)
		}
	}
	if e.opts.Environment != nil {
		if w.env, err = e.opts.Environment(ctx, w.cfg, meta.SimTimeS); err != nil {
			return nil, nil, fmt.Errorf("environment: %w", err)
		}
		if p, ok := w.env.(EnvironmentPersister); ok && len(meta.Env) > 0 {
			if err := p.RestoreState(meta.Env); err != nil {
				return nil, nil, fmt.Errorf("environment state: %w", err)
			}
		}
	}
	if e.opts.Population != nil {
		if w.pop, err = e.opts.Population(ctx, WorldContext{Config: w.cfg, Terrain: gen,
			Settlement: w.settle, Environment: w.env, SimTime: meta.SimTimeS, PopulationState: meta.Pop, TerrainEditOffset: w.editOffset}); err != nil {
			return nil, nil, fmt.Errorf("population: %w", err)
		}
		if p, ok := w.pop.(PopulationPersister); ok && len(meta.Pop) > 0 {
			if err := p.RestoreState(meta.Pop); err != nil {
				return nil, nil, fmt.Errorf("population state: %w", err)
			}
		}
	}
	search := e.opts.SpawnSearchM
	if cfg.SizeM > 0 {
		search = min(search, cfg.SizeM/2)
	}
	if w.spawn, err = gen.Spawn(ctx, 0, 0, search); err != nil {
		return nil, nil, fmt.Errorf("spawn: %w", err)
	}
	e.simTime, e.timeScale, e.paused = meta.SimTimeS, 1, false
	w.savedSimTime = e.simTime
	e.stats.simTimeBits.Store(math.Float64bits(e.simTime))

	scfg := e.opts.StreamOverride
	scfg.Workers = e.opts.Workers
	scfg.WorldSize = cfg.SizeM
	w.stream = stream.New(scfg, w.generate, func(c world.ChunkCoord, buf []byte) []byte {
		return proto.AppendMessage(buf, 0, &proto.ChunkDrop{CX: c.X, CZ: c.Z})
	}, e.out)

	info := map[string]any{
		"sim_time_s":   e.simTime,
		"spawn":        w.spawn,
		"materials":    []any{},
		"prop_kinds":   []any{},
		"species":      []any{},
		"settlement":   nil,
		"sea_level_m":  0.0,
		"has_sea":      gen.HasSea(),
		"size_m":       cfg.SizeM,
		"chunk_size_m": world.ChunkSizeM,
		"gen_version":  world.GenVersion,
		"persistent":   mode >= world.PersistPersistent,
		"persistence":  persistenceName(mode),
		"fidelity":     cfg.Fidelity(),    // client-side physics / destruction sizing per fidelity level
		"unsupported":  cfg.Unsupported(), // accepted config values without an effect yet
	}
	if w.viewer != nil {
		info["viewer"] = w.viewer
	}
	if len(w.corrupt) > 0 {
		info["corrupt"] = w.corrupt
	}
	for k, v := range extra {
		info[k] = v
	}
	if w.settle != nil {
		w.settle.Info(info)
	}
	if w.veg != nil {
		w.veg.Info(info)
	}
	if w.pop != nil {
		w.pop.Info(info)
	}
	cj, _ := json.Marshal(w.cfg)
	ij, err := json.Marshal(info)
	if err != nil {
		return nil, nil, fmt.Errorf("info_json: %w", err)
	}
	if !proto.FitsStr(string(ij)) {
		return nil, nil, errors.New("info_json exceeds 65535 bytes")
	}
	if remapped && disk {
		if _, err := e.commit(w, proto.SaveAuto, "migrate-indices"); err != nil {
			w.stream.Close()
			w.stopBackground()
			return nil, nil, fmt.Errorf("commit remapped settlement deltas: %w", err)
		}
	}
	return w, &proto.WorldInfo{OK: true, ConfigJSON: string(cj), InfoJSON: string(ij)}, nil
}

// unsaved reports whether w has state the last commit does not cover.
func (e *Engine) unsaved(w *worldState) bool {
	return w.changes != w.savedChanges || e.simTime != w.savedSimTime || w.viewerMoved
}

// closeWorld stops streaming, optionally commits pending deltas (if the
// world is persistent and has unsaved state) and releases the store.
func (e *Engine) closeWorld(commit bool) error {
	w := e.w
	if w == nil {
		return nil
	}
	e.w = nil
	e.stats.worldOpen.Store(false)
	e.stats.streamer.Store(nil)
	e.stats.gen.Store(nil)
	e.stats.pop.Store(nil)
	w.stopBackground()
	w.stream.Close()
	e.out.PurgeBulk()
	var err error
	if commit && w.disk && e.unsaved(w) {
		_, err = e.commit(w, proto.SaveAuto, "exit")
	}
	if cerr := w.store.Close(); err == nil {
		err = cerr
	}
	return err
}

// commit writes all pending deltas and the meta, then commits the store.
func (e *Engine) commit(w *worldState, kind uint8, name string) (int64, error) {
	start := time.Now()
	n, err := e.commitInner(w, kind, name)
	if err != nil {
		e.stats.saveErrors.Add(1)
		return n, err
	}
	e.stats.saves.Add(1)
	e.stats.lastSaveBytes.Store(n)
	e.stats.lastSaveMicros.Store(time.Since(start).Microseconds())
	e.sinceSave = 0
	e.saveAsked = false
	return n, nil
}

func (e *Engine) commitInner(w *worldState, kind uint8, name string) (int64, error) {
	changes := w.changes
	if w.settle != nil {
		if err := w.settle.Flush(); err != nil {
			return 0, fmt.Errorf("settlement deltas: %w", err)
		}
	}
	if err := w.flush(); err != nil {
		return 0, err
	}
	wm := worldMeta{Config: w.cfg, GenVersion: world.GenVersion, SimTimeS: e.simTime,
		NextRuntimeID: w.nextID, Viewer: w.viewer, SettlementIndexGen: w.settleIdxGen}
	if p, ok := w.env.(EnvironmentPersister); ok {
		b, err := p.MarshalState()
		if err != nil {
			return 0, fmt.Errorf("environment state: %w", err)
		}
		wm.Env = b
	}
	if p, ok := w.pop.(PopulationPersister); ok {
		b, err := p.MarshalState()
		if err != nil {
			return 0, fmt.Errorf("population state: %w", err)
		}
		wm.Pop = b
	}
	meta, _ := json.Marshal(wm)
	w.storeMu.Lock()
	defer w.storeMu.Unlock()
	if err := w.store.SaveMeta(meta); err != nil {
		return 0, fmt.Errorf("write meta: %w", err)
	}
	n, err := w.store.Commit(kind, name)
	if err != nil {
		return n, fmt.Errorf("commit: %w", err)
	}
	w.savedChanges, w.savedSimTime, w.viewerMoved = changes, e.simTime, false
	return n, nil
}

// ---------------------------------------------------------------- requests

func (e *Engine) save(m *proto.Save) *proto.SaveResult {
	w := e.w
	if w == nil {
		return &proto.SaveResult{Error: "no world open"}
	}
	if !w.disk {
		return &proto.SaveResult{Error: "persistence is disabled for this world: nothing is written to disk"}
	}
	var sn Snapshotter
	if m.Kind == proto.SaveSnapshot {
		var ok bool
		sn, ok = w.store.(Snapshotter)
		switch {
		case w.mode != world.PersistHistorical || !ok:
			return &proto.SaveResult{Error: "named snapshots need historical persistence (config persistence = 3)"}
		case m.Name == "":
			return &proto.SaveResult{Error: "a snapshot needs a name"}
		}
	}
	start := time.Now()
	n, err := e.commit(w, m.Kind, m.Name)
	if m.Kind == proto.SaveAuto {
		e.stats.autosaves.Add(1) // the client's answer to a SaveRequest
	}
	if err == nil && sn != nil {
		w.storeMu.Lock()
		err = sn.TakeSnapshot(m.Name)
		w.storeMu.Unlock()
	}
	r := &proto.SaveResult{OK: err == nil, BytesWritten: uint64(max(n, 0)), Ms: float32(time.Since(start).Seconds() * 1000)}
	if err != nil {
		r.Error = err.Error()
	}
	return r
}

func (e *Engine) reportEvents(evs []proto.Event) {
	w := e.w
	if w == nil {
		e.stats.eventsUnhandled.Add(int64(len(evs)))
		return
	}
	changed := e.changeBuf[:0]
	logger, _ := w.store.(EventLogger)
	if w.mode != world.PersistHistorical {
		logger = nil
	}
	for i := range evs {
		ev := &evs[i]
		var (
			eff Effect
			err error
			ok  = true
		)
		switch ev.Kind {
		case proto.EvTerrainEdit:
			ed := terrain.Edit{X: ev.Pos[0], Y: ev.Pos[1], Z: ev.Pos[2], Radius: ev.Radius, Delta: ev.Delta}
			if err = ed.Validate(); err == nil {
				eff.Chunks = w.applyEdit(ed)
				// Plants sit on the edited surface; nothing else follows edits.
				eff.Sections = stream.SectionsOf(proto.SecTerrain, proto.SecVegetation)
			}
		case proto.EvVegetationDestroyed:
			if w.veg == nil {
				ok = false
				break
			}
			eff, err = w.veg.ApplyEvent(ev)
			if eff.Sections == 0 {
				eff.Sections = stream.SectionsOf(proto.SecVegetation) // the layer owns only this section
			}
			w.bump(eff.Chunks)
		default: // building, component, object and debris events
			if w.settle == nil {
				ok = false
				break
			}
			if ev.Kind == proto.EvObjectSpawned {
				err = e.assignID(w, ev)
			}
			if err == nil {
				eff, err = w.settle.ApplyEvent(ev)
				w.bump(eff.Chunks)
			}
		}
		switch {
		case err != nil:
			e.stats.eventsInvalid.Add(1)
			e.log.Warn("event rejected", "kind", ev.Kind, "err", err)
			continue
		case !ok:
			e.stats.eventsUnhandled.Add(1)
			continue
		case len(eff.Chunks) == 0 && len(eff.Structural) == 0:
			e.stats.eventsNoop.Add(1) // duplicate or late report: nothing changed
			continue
		}
		e.stats.eventsApplied.Add(1)
		w.changes++
		secs := eff.Sections
		if secs == 0 {
			secs = stream.Full
		}
		for _, c := range eff.Chunks {
			changed = append(changed, stream.Change{Coord: c, Sections: secs})
		}
		for j := range eff.Structural {
			e.structBuf = append(e.structBuf, pendingStructural{
				frame: proto.AppendMessage(e.out.GetBuf(), 0, &eff.Structural[j]), chunks: eff.Chunks})
		}
		if logger != nil {
			e.evBuf = ev.AppendTo(e.evBuf[:0])
			w.storeMu.Lock()
			if err := logger.AppendEvent(e.simTime, e.evBuf); err != nil {
				e.log.Warn("event log", "err", err)
			}
			w.storeMu.Unlock()
		}
	}
	if len(changed) > 0 {
		e.stats.chunksInvalidated.Add(int64(len(changed)))
		w.stream.InvalidateChanges(changed)
	}
	e.changeBuf = changed[:0]
	// StructuralUpdates go out after the invalidation: from then on no frame
	// generated with the state before these events can be queued (running
	// jobs were restarted), and each update is fenced behind the frames of
	// its building's chunk already queued, so the client never applies an
	// update and then an older chunk frame that undoes it.
	for i, p := range e.structBuf {
		e.out.PushControlAfter(p.frame, p.chunks)
		e.structBuf[i] = pendingStructural{}
	}
	e.structBuf = e.structBuf[:0]
}

// pendingStructural is a StructuralUpdate frame waiting for the end of its
// event batch, with the chunks the event changed.
type pendingStructural struct {
	frame  []byte
	chunks []world.ChunkCoord
}

// assignID gives an ObjectSpawned event without id (0) a runtime id and
// keeps the counter ahead of client-chosen runtime ids.
func (e *Engine) assignID(w *worldState, ev *proto.Event) error {
	const bit = uint64(world.RuntimeIDBit)
	if ev.ID == 0 {
		ev.ID = bit | w.nextID
		w.nextID++
		return nil
	}
	if ev.ID&bit == 0 {
		return fmt.Errorf("spawned object id %#x lacks the runtime id bit (send 0 to let the core allocate one)", ev.ID)
	}
	w.nextID = max(w.nextID, ev.ID&^bit+1)
	return nil
}

func (e *Engine) reset(m *proto.Reset) *proto.ResetResult {
	w := e.w
	if w == nil {
		return &proto.ResetResult{Error: "no world open"}
	}
	var cs []world.ChunkCoord // nil = whole world
	switch m.Scope {
	case proto.ResetChunks:
		cs = make([]world.ChunkCoord, 0, len(m.Chunks))
		for _, c := range m.Chunks {
			cs = append(cs, world.ChunkCoord{X: c[0], Z: c[1]})
		}
	case proto.ResetWorld:
	default:
		return &proto.ResetResult{Error: fmt.Sprintf("unknown reset scope %d", m.Scope)}
	}
	changed := w.resetLocal(cs)
	var errs []error
	if w.settle != nil {
		ch, err := w.settle.ResetChunks(cs)
		if err != nil {
			errs = append(errs, err)
		}
		w.bumpReset(ch)
		changed = append(changed, ch...)
	}
	if w.veg != nil {
		ch, err := w.veg.ResetChunks(cs)
		if err != nil {
			errs = append(errs, err)
		}
		w.bumpReset(ch)
		changed = append(changed, ch...)
	}
	// Delete every stored record of the reset chunks, including records
	// that could not be read at load.
	if err := w.forgetStored(cs); err != nil {
		errs = append(errs, err)
	}
	w.changes++
	w.stream.Invalidate(changed)
	if err := errors.Join(errs...); err != nil {
		return &proto.ResetResult{Error: err.Error()}
	}
	return &proto.ResetResult{OK: true}
}

// forgetStored marks the engine records of cs (nil = every stored chunk)
// for deletion at the next flush.
func (w *worldState) forgetStored(cs []world.ChunkCoord) error {
	if cs == nil {
		w.storeMu.Lock()
		stored, err := w.store.Chunks(LayerEngine)
		w.storeMu.Unlock()
		if err != nil {
			return fmt.Errorf("list chunk deltas: %w", err)
		}
		cs = append(cs, stored...)
	}
	w.mu.Lock()
	defer w.mu.Unlock()
	for _, c := range cs {
		d := w.deltaLocked(c)
		if !d.touched && len(d.edits) == 0 {
			w.dirty[c] = struct{}{}
		}
	}
	return nil
}

func (e *Engine) envControl(m *proto.EnvControl) {
	var ctl struct {
		TimeScale *float64 `json:"time_scale"`
		Paused    *bool    `json:"paused"`
	}
	if err := json.Unmarshal([]byte(m.JSON), &ctl); err != nil {
		e.stats.framesInvalid.Add(1)
		e.log.Warn("EnvControl json", "err", err)
		return
	}
	if ctl.TimeScale != nil && !math.IsNaN(*ctl.TimeScale) && *ctl.TimeScale >= 0 && *ctl.TimeScale <= 1e6 {
		e.timeScale = *ctl.TimeScale
	}
	if ctl.Paused != nil {
		e.paused = *ctl.Paused
	}
	if e.w != nil && e.w.env != nil {
		if err := e.w.env.Control([]byte(m.JSON)); err != nil {
			e.log.Warn("environment control", "err", err)
		}
		st, _ := e.w.env.Advance(e.simTime, 0)
		e.reply(0, &st) // state may have changed by control: push it
	}
	if e.w != nil && e.w.pop != nil {
		e.w.pop.EnvChanged()
	}
}

func (e *Engine) tick(dt float64) {
	if math.IsNaN(dt) || dt < 0 || dt > 3600 {
		e.stats.framesInvalid.Add(1)
		return
	}
	w := e.w
	if w == nil {
		return
	}
	e.autosave(w, dt)
	sdt := 0.0
	if !e.paused {
		sdt = dt * e.timeScale
		e.simTime += sdt
		e.stats.simTimeBits.Store(math.Float64bits(e.simTime))
		if w.env != nil {
			if st, push := w.env.Advance(e.simTime, sdt); push {
				e.reply(0, &st)
			}
		}
	}
	if w.pop != nil {
		var v ViewerState
		if w.viewer != nil {
			v = ViewerState{Valid: true, Pos: w.viewer.Pos, DetailRadiusM: float64(w.viewer.DetailRadiusM)}
		}
		v.Obstacles = w.obstacles
		if w.pop.Advance(e.simTime, sdt, dt, v, e.emit) {
			w.changes++
		}
	}
}

// autosave commits a persistent world with unsaved changes once the real
// time since the last commit reaches the autosave interval, and pushes the
// result as an unsolicited SaveResult (req 0).
//
// Debris in flight (detached pieces without a settled pose) is simulated by
// the client, so only the client knows where it is now. Then the core
// pushes a SaveRequest instead and the client answers with its in-flight
// report (DebrisMoving) followed by Save (kind auto, req 0), which commits
// and replies like this autosave would. A client that does not answer
// within AutosaveGrace gets the autosave without the report (Stats
// autosave_unanswered): the pieces keep their last reported state.
func (e *Engine) autosave(w *worldState, dt float64) {
	e.sinceSave += dt
	if !w.disk || e.opts.AutosaveInterval < 0 || e.sinceSave < e.opts.AutosaveInterval.Seconds() || w.changes == w.savedChanges {
		return
	}
	// Seed-only worlds do not store world changes: nothing to ask for.
	if t, ok := w.settle.(DebrisTracker); ok && w.mode >= world.PersistPersistent && t.DebrisUnsettled() {
		if e.sinceSave < (e.opts.AutosaveInterval + e.opts.AutosaveGrace).Seconds() {
			if !e.saveAsked {
				e.saveAsked = true
				e.stats.saveRequests.Add(1)
				// A barrier too: it follows the result of an earlier autosave.
				e.replyBarrier(0, &proto.SaveRequest{Kind: proto.SaveAuto})
			}
			return
		}
	}
	if e.saveAsked {
		e.stats.saveUnanswered.Add(1)
	}
	start := time.Now()
	n, err := e.commit(w, proto.SaveAuto, "autosave")
	r := &proto.SaveResult{OK: err == nil, BytesWritten: uint64(max(n, 0)), Ms: float32(time.Since(start).Seconds() * 1000)}
	if err != nil {
		r.Error = "autosave: " + err.Error()
		e.sinceSave = 0 // retry after another interval
		e.saveAsked = false
	}
	e.stats.autosaves.Add(1)
	e.replyBarrier(0, r)
}

func (e *Engine) snapshot(m *proto.SnapshotOp) *proto.SnapshotResult {
	w := e.w
	if w == nil {
		return &proto.SnapshotResult{Error: "no world open"}
	}
	sn, ok := w.store.(Snapshotter)
	if !ok || !w.disk {
		return &proto.SnapshotResult{Error: fmt.Sprintf("snapshots are not supported by this world (persistence %s)", persistenceName(w.mode))}
	}
	if m.Op == proto.SnapshotClone && e.unsaved(w) {
		// A clone copies the committed state: commit first so it holds the
		// world as the player sees it.
		if _, err := e.commit(w, proto.SaveAuto, "clone"); err != nil {
			return &proto.SnapshotResult{Error: err.Error()}
		}
	}
	w.storeMu.Lock()
	js, err := sn.Snapshot(m.Op, m.NameOrDir)
	w.storeMu.Unlock()
	if err != nil {
		return &proto.SnapshotResult{Error: err.Error()}
	}
	if m.Op == proto.SnapshotRestore {
		if err := e.reloadWorld(); err != nil {
			return &proto.SnapshotResult{Error: "restored, but reloading the world failed: " + err.Error()}
		}
	}
	return &proto.SnapshotResult{OK: true, JSON: js}
}

// reloadWorld rebuilds the open world from its store (after a snapshot
// restore): in-memory state is discarded, components are recreated and
// every chunk around the viewer is re-sent.
func (e *Engine) reloadWorld() error {
	old := e.w
	old.stopBackground()
	old.stream.Close()
	e.out.PurgeBulk()
	e.w = nil
	st := old.store
	if so, ok := st.(*seedOnlyStore); ok {
		st = so.disk
	}
	w, _, err := e.buildWorld(&proto.OpenWorld{Mode: proto.OpenLoad}, st, old.disk)
	if err != nil {
		e.stats.worldOpen.Store(false)
		e.stats.streamer.Store(nil)
		e.stats.gen.Store(nil)
		st.Close()
		return err
	}
	e.install(w)
	if v := old.viewer; v != nil {
		w.viewer = v
		w.stream.SetViewer(v.Pos[0], v.Pos[2], float64(v.LoadRadiusM), float64(v.DetailRadiusM))
	}
	return nil
}

// msgCache reuses the message structs of the high-frequency requests (the
// engine goroutine decodes one frame at a time and never retains them), so
// steady-state Tick / SetViewer / ReportEvents processing does not
// allocate. Their decoders overwrite every field.
type msgCache struct {
	tick      proto.Tick
	viewer    proto.SetViewer
	events    proto.ReportEvents
	obstacles proto.Obstacles
}

func (c *msgCache) get(t proto.Type) proto.Message {
	switch t {
	case proto.TypeObstacles:
		return &c.obstacles
	case proto.TypeTick:
		return &c.tick
	case proto.TypeSetViewer:
		return &c.viewer
	case proto.TypeReportEvents:
		return &c.events
	}
	return proto.NewMessage(t)
}
