// Package sim implements the Engine: it owns a world, consumes request
// frames from a client and produces reply and push frames.
//
// Threading: Handle may be called from any goroutine and never blocks; it
// queues the frame for the engine goroutine, which processes frames strictly
// in arrival order. Chunk generation runs on the stream worker pool.
// Outgoing frames are taken with Next / TryNext (one consumer).
package sim

import (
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

// Options configure an Engine. The zero value is valid: in-memory worlds
// only, bare terrain, no environment model.
type Options struct {
	CoreVersion string // reported in HelloAck (default "ultrareal-core dev")

	Workers        int // generation workers (default GOMAXPROCS-1, min 1)
	OutboxChunks   int // max queued ChunkData frames (default 64)
	RegionCache    int // erosion regions kept in memory (default 32)
	SpawnSearchM   float64
	StreamOverride stream.Config // advanced: LOD distances, hysteresis

	// OpenStore opens persistent stores for a non-empty save_dir. Nil means
	// this build has no persistence: OpenWorld with a save_dir fails.
	OpenStore StoreOpener
	// Component factories (nil = component absent).
	Settlement  SettlementFactory
	Vegetation  VegetationFactory
	Environment EnvironmentFactory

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

	inMu   sync.Mutex
	inbox  [][]byte
	inWake chan struct{}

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

	stats counters
}

type counters struct {
	framesIn, bytesIn, framesInvalid atomic.Int64
	eventsApplied, eventsUnhandled   atomic.Int64
	eventsInvalid, chunksInvalidated atomic.Int64
	worldOpen                        atomic.Bool
	simTimeBits                      atomic.Uint64
	streamer                         atomic.Pointer[stream.Streamer]
	gen                              atomic.Pointer[terrain.Generator]
}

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
	go e.run()
	return e
}

// Handle queues one complete frame (with its u32 length prefix) for
// processing. It copies frame and never blocks.
func (e *Engine) Handle(frame []byte) {
	b := append(e.out.GetBuf(), frame...)
	e.inMu.Lock()
	e.inbox = append(e.inbox, b)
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

// Recycle returns a frame buffer obtained from Next/TryNext.
func (e *Engine) Recycle(b []byte) { e.out.Recycle(b) }

// Done is closed after a Shutdown request has been processed (Bye queued).
func (e *Engine) Done() <-chan struct{} { return e.done }

// Close stops the engine: pending requests are dropped, the open world is
// closed (pending deltas committed unless persistence is disabled) and the
// outbox is closed (already queued frames remain readable). Idempotent.
func (e *Engine) Close() error {
	e.closeOnce.Do(func() {
		e.cancel()
		<-e.actorDone
		e.closeErr = e.closeWorld(true)
		e.out.Close()
	})
	return e.closeErr
}

func (e *Engine) run() {
	defer close(e.actorDone)
	for {
		e.inMu.Lock()
		batch := e.inbox
		e.inbox = nil
		e.inMu.Unlock()
		for i, f := range batch {
			if e.ctx.Err() != nil {
				return
			}
			e.process(f)
			e.out.Recycle(f)
			batch[i] = nil
		}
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
	m := proto.NewMessage(f.Type)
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
			e.w.stream.SetViewer(m.Pos[0], m.Pos[2], float64(m.LoadRadiusM), float64(m.DetailRadius))
		}
	case *proto.ReportEvents:
		e.reportEvents(m.Events)
	case *proto.Save:
		e.reply(f.Req, e.save(m))
	case *proto.GetStats:
		e.reply(f.Req, &proto.Stats{JSON: e.statsJSON()})
	case *proto.EnvControl:
		e.envControl(m)
	case *proto.Reset:
		e.reply(f.Req, e.reset(m))
	case *proto.Shutdown:
		e.reply(f.Req, &proto.Bye{})
		e.shutdown = true
		close(e.done)
	case *proto.Tick:
		e.tick(m.DT)
	case *proto.SnapshotOp:
		e.reply(f.Req, e.snapshot(m))
	}
}

// ---------------------------------------------------------------- open/close

// worldMeta is the engine's meta blob in the store.
type worldMeta struct {
	Config     world.Config `json:"config"`
	GenVersion uint32       `json:"gen_version"`
	SimTimeS   float64      `json:"sim_time_s"`
	// Env is the environment's own state (EnvironmentPersister).
	Env json.RawMessage `json:"env,omitempty"`
}

func parseConfig(js string) (world.Config, error) {
	var hdr struct {
		Preset string `json:"preset"`
		Seed   uint64 `json:"seed,string"`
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
	if err := json.Unmarshal([]byte(js), &cfg); err != nil {
		return world.Config{}, fmt.Errorf("config_json: %w", err)
	}
	if err := cfg.Validate(); err != nil {
		return world.Config{}, fmt.Errorf("config_json: %w", err)
	}
	return cfg, nil
}

func (e *Engine) openWorld(m *proto.OpenWorld) *proto.WorldInfo {
	fail := func(err error) *proto.WorldInfo {
		e.log.Warn("open world failed", "err", err)
		return &proto.WorldInfo{OK: false, Error: err.Error()}
	}
	if m.Mode > proto.OpenCreateOrLoad {
		return fail(fmt.Errorf("unknown open mode %d", m.Mode))
	}
	if err := e.closeWorld(true); err != nil {
		e.log.Warn("closing previous world", "err", err)
	}
	var (
		st      Store
		persist bool
		err     error
	)
	if m.SaveDir == "" {
		if m.Mode == proto.OpenLoad {
			return fail(errors.New("load requires a save_dir"))
		}
		st = NewMemStore()
	} else {
		if e.opts.OpenStore == nil {
			return fail(errors.New("persistence is not available in this build (no store configured); use an empty save_dir"))
		}
		st, err = e.opts.OpenStore(m.SaveDir, m.Mode != proto.OpenLoad)
		if err != nil {
			return fail(fmt.Errorf("open store %q: %w", m.SaveDir, err))
		}
		persist = true
	}
	w, info, err := e.buildWorld(m, st, persist)
	if err != nil {
		st.Close()
		return fail(err)
	}
	e.w = w
	e.stats.worldOpen.Store(true)
	e.stats.streamer.Store(w.stream)
	e.stats.gen.Store(w.gen)
	return info
}

func (e *Engine) buildWorld(m *proto.OpenWorld, st Store, persist bool) (*worldState, *proto.WorldInfo, error) {
	metaB, exists, err := st.LoadMeta()
	if err != nil {
		return nil, nil, fmt.Errorf("read world meta: %w", err)
	}
	var meta worldMeta
	switch {
	case exists && m.Mode == proto.OpenCreate:
		return nil, nil, fmt.Errorf("a world already exists in %q", m.SaveDir)
	case !exists && m.Mode == proto.OpenLoad:
		return nil, nil, fmt.Errorf("no world in %q", m.SaveDir)
	case exists:
		if err := json.Unmarshal(metaB, &meta); err != nil {
			return nil, nil, fmt.Errorf("world meta: %w", err)
		}
		if meta.GenVersion != world.GenVersion {
			return nil, nil, fmt.Errorf("world was generated by gen_version %d, this core generates %d", meta.GenVersion, world.GenVersion)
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
	if cfg.Persistence == world.PersistDisabled {
		persist = false
	}

	topts := e.opts.TerrainOptions
	if topts.RegionCache == 0 {
		topts.RegionCache = e.opts.RegionCache
	}
	gen, err := terrain.New(cfg, topts)
	if err != nil {
		return nil, nil, err
	}
	w := &worldState{cfg: gen.Config(), gen: gen, store: st, persist: persist,
		deltas: map[world.ChunkCoord]*chunkDelta{}, dirty: map[world.ChunkCoord]struct{}{}}
	if err := w.loadDeltas(); err != nil {
		return nil, nil, err
	}
	if !exists {
		mb, _ := json.Marshal(meta)
		if err := st.SaveMeta(mb); err != nil {
			return nil, nil, fmt.Errorf("write world meta: %w", err)
		}
	}
	ctx := e.ctx
	if e.opts.Settlement != nil {
		if w.settle, err = e.opts.Settlement(ctx, WorldContext{Config: w.cfg, Terrain: gen, Store: layerView{&w.storeMu, st, LayerSettlement}}); err != nil {
			return nil, nil, fmt.Errorf("settlement: %w", err)
		}
	}
	if e.opts.Vegetation != nil {
		wc := WorldContext{Config: w.cfg, Terrain: gen, Store: layerView{&w.storeMu, st, LayerVegetation}}
		if vf, ok := w.settle.(VegetationFactorer); ok {
			wc.VegetationFactor = vf.VegetationFactor
		}
		if w.veg, err = e.opts.Vegetation(ctx, wc); err != nil {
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
	search := e.opts.SpawnSearchM
	if cfg.SizeM > 0 {
		search = min(search, cfg.SizeM/2)
	}
	if w.spawn, err = gen.Spawn(ctx, 0, 0, search); err != nil {
		return nil, nil, fmt.Errorf("spawn: %w", err)
	}
	e.simTime, e.timeScale, e.paused = meta.SimTimeS, 1, false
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
		"persistent":   w.persist,
	}
	if w.settle != nil {
		w.settle.Info(info)
	}
	if w.veg != nil {
		w.veg.Info(info)
	}
	cj, _ := json.Marshal(w.cfg)
	ij, err := json.Marshal(info)
	if err != nil {
		return nil, nil, fmt.Errorf("info_json: %w", err)
	}
	if !proto.FitsStr(string(ij)) {
		return nil, nil, errors.New("info_json exceeds 65535 bytes")
	}
	return w, &proto.WorldInfo{OK: true, ConfigJSON: string(cj), InfoJSON: string(ij)}, nil
}

// closeWorld stops streaming, optionally commits pending deltas (if the
// world is persistent) and releases the store.
func (e *Engine) closeWorld(commit bool) error {
	w := e.w
	if w == nil {
		return nil
	}
	e.w = nil
	e.stats.worldOpen.Store(false)
	e.stats.streamer.Store(nil)
	e.stats.gen.Store(nil)
	w.stream.Close()
	e.out.PurgeBulk()
	var err error
	if commit && w.persist {
		_, err = e.commit(w, proto.SaveAuto, "exit")
	}
	if cerr := w.store.Close(); err == nil {
		err = cerr
	}
	return err
}

func (e *Engine) commit(w *worldState, kind uint8, name string) (int64, error) {
	if err := w.flush(); err != nil {
		return 0, err
	}
	wm := worldMeta{Config: w.cfg, GenVersion: world.GenVersion, SimTimeS: e.simTime}
	if p, ok := w.env.(EnvironmentPersister); ok {
		b, err := p.MarshalState()
		if err != nil {
			return 0, fmt.Errorf("environment state: %w", err)
		}
		wm.Env = b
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
	return n, nil
}

// ---------------------------------------------------------------- requests

func (e *Engine) save(m *proto.Save) *proto.SaveResult {
	if e.w == nil {
		return &proto.SaveResult{Error: "no world open"}
	}
	start := time.Now()
	n, err := e.commit(e.w, m.Kind, m.Name)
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
	var changed []world.ChunkCoord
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
				changed = append(changed, w.applyEdit(ed)...)
			}
		case proto.EvVegetationDestroyed:
			if w.veg == nil {
				ok = false
			} else {
				eff, err = w.veg.ApplyEvent(ev)
			}
		default: // building, component, object and debris events
			if w.settle == nil {
				ok = false
			} else {
				eff, err = w.settle.ApplyEvent(ev)
			}
		}
		switch {
		case err != nil:
			e.stats.eventsInvalid.Add(1)
			e.log.Warn("event rejected", "kind", ev.Kind, "err", err)
		case !ok:
			e.stats.eventsUnhandled.Add(1)
		default:
			e.stats.eventsApplied.Add(1)
		}
		if len(eff.Chunks) > 0 {
			w.bump(eff.Chunks)
			changed = append(changed, eff.Chunks...)
		}
		for j := range eff.Structural {
			e.reply(0, &eff.Structural[j])
		}
	}
	if len(changed) > 0 {
		e.stats.chunksInvalidated.Add(int64(len(changed)))
		w.stream.Invalidate(changed)
	}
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
	changed := w.resetEdits(cs)
	var errs []error
	for _, r := range []interface {
		ResetChunks([]world.ChunkCoord) ([]world.ChunkCoord, error)
	}{settleResetter(w.settle), vegResetter(w.veg)} {
		if r == nil {
			continue
		}
		ch, err := r.ResetChunks(cs)
		if err != nil {
			errs = append(errs, err)
		}
		w.bump(ch)
		changed = append(changed, ch...)
	}
	w.stream.Invalidate(changed)
	if err := errors.Join(errs...); err != nil {
		return &proto.ResetResult{Error: err.Error()}
	}
	return &proto.ResetResult{OK: true}
}

// settleResetter/vegResetter avoid typed-nil interfaces in the reset loop.
func settleResetter(s Settlement) interface {
	ResetChunks([]world.ChunkCoord) ([]world.ChunkCoord, error)
} {
	if s == nil {
		return nil
	}
	return s
}

func vegResetter(v Vegetation) interface {
	ResetChunks([]world.ChunkCoord) ([]world.ChunkCoord, error)
} {
	if v == nil {
		return nil
	}
	return v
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
}

func (e *Engine) tick(dt float64) {
	if math.IsNaN(dt) || dt < 0 || dt > 3600 {
		e.stats.framesInvalid.Add(1)
		return
	}
	if e.paused || e.w == nil {
		return
	}
	sdt := dt * e.timeScale
	e.simTime += sdt
	e.stats.simTimeBits.Store(math.Float64bits(e.simTime))
	if e.w.env != nil {
		if st, push := e.w.env.Advance(e.simTime, sdt); push {
			e.reply(0, &st)
		}
	}
}

func (e *Engine) snapshot(m *proto.SnapshotOp) *proto.SnapshotResult {
	if e.w == nil {
		return &proto.SnapshotResult{Error: "no world open"}
	}
	sn, ok := e.w.store.(Snapshotter)
	if !ok {
		return &proto.SnapshotResult{Error: "snapshots are not supported by this world's store"}
	}
	e.w.storeMu.Lock()
	js, err := sn.Snapshot(m.Op, m.NameOrDir)
	e.w.storeMu.Unlock()
	if err != nil {
		return &proto.SnapshotResult{Error: err.Error()}
	}
	return &proto.SnapshotResult{OK: true, JSON: js}
}
