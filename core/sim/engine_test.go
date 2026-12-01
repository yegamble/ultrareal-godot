package sim

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"math"
	"runtime"
	"sync"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// testTerrain shrinks the erosion work so tests stay fast under -race; the
// terrain package tests cover full-resolution erosion.
var testTerrain = terrain.Options{ErosionIterations: 1, RegionCellM: 64}

func newEngine(t *testing.T, opts Options) *Engine {
	t.Helper()
	opts.TerrainOptions = testTerrain
	if opts.Workers == 0 {
		opts.Workers = 3
	}
	e := New(opts)
	t.Cleanup(func() { e.Close() })
	return e
}

// tc is a minimal in-process client.
type tc struct {
	t      *testing.T
	e      *Engine
	req    uint32
	chunks map[world.ChunkCoord][]byte // latest ChunkData frame per chunk
	data   map[world.ChunkCoord]*proto.ChunkData
	drops  int
	others []proto.Message
}

func newTC(t *testing.T, e *Engine) *tc {
	return &tc{t: t, e: e, chunks: map[world.ChunkCoord][]byte{}, data: map[world.ChunkCoord]*proto.ChunkData{}}
}

func (c *tc) send(m proto.Message) uint32 {
	c.req++
	c.e.Handle(proto.AppendMessage(nil, c.req, m))
	return c.req
}

// pump processes frames until cond is true (checked after each frame) or
// the timeout expires.
func (c *tc) pump(what string, cond func() bool) {
	c.t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	for !cond() {
		f, err := c.e.Next(ctx)
		if err != nil {
			c.t.Fatalf("waiting for %s: %v", what, err)
		}
		c.apply(f)
		c.e.Recycle(f)
	}
}

func (c *tc) apply(f []byte) {
	c.t.Helper()
	fr, _, err := proto.ParseFrame(f)
	if err != nil {
		c.t.Fatal(err)
	}
	m, err := proto.Decode(fr)
	if err != nil {
		c.t.Fatal(err)
	}
	switch m := m.(type) {
	case *proto.ChunkData:
		k := world.ChunkCoord{X: m.CX, Z: m.CZ}
		old, ok := c.data[k]
		if ok && m.Version < old.Version {
			c.t.Fatalf("chunk %v version went backwards %d -> %d", k, old.Version, m.Version)
		}
		if fr.Flags&proto.FlagPartial != 0 { // an update: merge the changed sections
			if !ok || old.LOD != m.LOD || old.Detail != m.Detail {
				c.t.Fatalf("partial update for chunk %v not held at lod %d detail %d", k, m.LOD, m.Detail)
			}
			m = proto.MergeChunk(old, m)
			f = proto.AppendMessage(nil, fr.Req, m)
		} else if m.Terrain == nil {
			c.t.Fatalf("complete chunk %v without TERRAIN (flags %d, sections %v, version %d)", k, fr.Flags, m.SectionTags(), m.Version)
		}
		c.chunks[k] = bytes.Clone(f)
		c.data[k] = m
	case *proto.ChunkDrop:
		k := world.ChunkCoord{X: m.CX, Z: m.CZ}
		if _, ok := c.chunks[k]; !ok {
			c.t.Fatalf("drop for unknown chunk %v", k)
		}
		delete(c.chunks, k)
		delete(c.data, k)
		c.drops++
	default:
		c.others = append(c.others, m)
	}
}

// await returns the first message of type T received after the call.
func await[T proto.Message](c *tc) T {
	c.t.Helper()
	start := len(c.others)
	var got T
	c.pump("reply", func() bool {
		for _, m := range c.others[start:] {
			if v, ok := m.(T); ok {
				got = v
				return true
			}
		}
		return false
	})
	return got
}

func (c *tc) open(mode uint8, dir, cfg string) *proto.WorldInfo {
	c.t.Helper()
	c.send(&proto.OpenWorld{Mode: mode, SaveDir: dir, ConfigJSON: cfg})
	return await[*proto.WorldInfo](c)
}

func (c *tc) waitChunks(x, z, r float64, size float64) {
	c.t.Helper()
	want := 0
	c0, c1 := world.ChunkOf(x-r, z-r), world.ChunkOf(x+r, z+r)
	for cz := c0.Z; cz <= c1.Z; cz++ {
		for cx := c0.X; cx <= c1.X; cx++ {
			cc := world.ChunkCoord{X: cx, Z: cz}
			if cc.InBounds(size) && distToChunk(cc, x, z) <= r {
				want++
			}
		}
	}
	c.pump("chunks", func() bool {
		n := 0
		for cc := range c.chunks {
			if distToChunk(cc, x, z) <= r {
				n++
			}
		}
		st := c.e.Stats()
		return n >= want && st.WorldOpen && st.QueueDepth == 0 && st.Running == 0
	})
}

func distToChunk(c world.ChunkCoord, x, z float64) float64 {
	x0, z0 := c.Origin()
	dx := math.Max(0, math.Max(x0-x, x-(x0+64)))
	dz := math.Max(0, math.Max(z0-z, z-(z0+64)))
	return math.Hypot(dx, dz)
}

const suburb = `{"seed":"42","preset":"suburb"}`

func TestHelloAndVersionMismatch(t *testing.T) {
	e := newEngine(t, Options{CoreVersion: "test-core"})
	c := newTC(t, e)
	c.send(&proto.Hello{ProtoVersion: proto.Version})
	ack := await[*proto.HelloAck](c)
	if ack.ProtoVersion != proto.Version || ack.GenVersion != world.GenVersion || ack.CoreVersion != "test-core" {
		t.Fatalf("ack %+v", ack)
	}
	e2 := newEngine(t, Options{})
	c2 := newTC(t, e2)
	c2.send(&proto.Hello{ProtoVersion: 99})
	if ack := await[*proto.HelloAck](c2); ack.ProtoVersion != proto.Version {
		t.Fatal("must reply with own version")
	}
	c2.send(&proto.GetStats{})
	time.Sleep(50 * time.Millisecond)
	if _, ok := e2.TryNext(); ok {
		t.Fatal("engine answered after an incompatible Hello")
	}
}

func TestOpenWorldModes(t *testing.T) {
	store := newFakeStore()
	opener := func(dir string, create bool) (Store, error) {
		if dir != "w1" {
			return nil, errors.New("no such dir")
		}
		return store.session(), nil
	}
	e := newEngine(t, Options{OpenStore: opener})
	c := newTC(t, e)
	cases := []struct {
		name    string
		mode    uint8
		dir     string
		cfg     string
		wantOK  bool
		errPart string
	}{
		{"load needs dir", proto.OpenLoad, "", "", false, "save_dir"},
		{"bad json", proto.OpenCreate, "", "{", false, "config_json"},
		{"invalid knob", proto.OpenCreate, "", `{"preset":"town","climate":3}`, false, "climate"},
		{"bad mode", 7, "", suburb, false, "mode"},
		{"load missing", proto.OpenLoad, "w1", "", false, "no world"},
		{"unknown dir", proto.OpenCreate, "nope", suburb, false, "no such dir"},
		{"create", proto.OpenCreate, "w1", suburb, true, ""},
		{"create again", proto.OpenCreate, "w1", suburb, false, "already exists"},
		{"load", proto.OpenLoad, "w1", "", true, ""},
		{"create-or-load existing", proto.OpenCreateOrLoad, "w1", `{"preset":"forest"}`, true, ""},
		{"in-memory", proto.OpenCreateOrLoad, "", suburb, true, ""},
	}
	for _, tc := range cases {
		wi := c.open(tc.mode, tc.dir, tc.cfg)
		if wi.OK != tc.wantOK || (tc.errPart != "" && !bytes.Contains([]byte(wi.Error), []byte(tc.errPart))) {
			t.Fatalf("%s: ok=%v err=%q", tc.name, wi.OK, wi.Error)
		}
		if wi.OK {
			var cfg world.Config
			if err := json.Unmarshal([]byte(wi.ConfigJSON), &cfg); err != nil {
				t.Fatal(err)
			}
			if cfg.Preset != "suburb" || cfg.Seed != 42 || cfg.SizeM != 1000 {
				t.Fatalf("%s: config %+v (loading must ignore config_json)", tc.name, cfg)
			}
		}
	}
	e2 := newEngine(t, Options{})
	if wi := newTC(t, e2).open(proto.OpenCreate, "somewhere", suburb); wi.OK || !bytes.Contains([]byte(wi.Error), []byte("persistence")) {
		t.Fatalf("save_dir without store: %+v", wi)
	}
}

func TestWorldInfoSpawn(t *testing.T) {
	e := newEngine(t, Options{})
	c := newTC(t, e)
	wi := c.open(proto.OpenCreate, "", suburb)
	if !wi.OK {
		t.Fatal(wi.Error)
	}
	var info struct {
		Spawn     [3]float64 `json:"spawn"`
		SimTime   *float64   `json:"sim_time_s"`
		Materials []any      `json:"materials"`
		HasSea    bool       `json:"has_sea"`
	}
	if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil {
		t.Fatal(err)
	}
	if info.SimTime == nil || info.Materials == nil {
		t.Fatalf("info incomplete: %s", wi.InfoJSON)
	}
	if math.Abs(info.Spawn[0]) > 500 || math.Abs(info.Spawn[2]) > 500 {
		t.Fatalf("spawn %v outside the 1 km world", info.Spawn)
	}
	h, err := e.w.gen.Height(context.Background(), info.Spawn[0], info.Spawn[2])
	if err != nil {
		t.Fatal(err)
	}
	if h != info.Spawn[1] || (info.HasSea && h < 1.5) {
		t.Fatalf("spawn y %v, ground %v", info.Spawn[1], h)
	}
}

func TestSameSeedByteIdenticalChunks(t *testing.T) {
	var got [2]map[world.ChunkCoord][]byte
	for i := range got {
		e := newEngine(t, Options{Workers: 1 + 3*i}) // different worker counts
		c := newTC(t, e)
		if wi := c.open(proto.OpenCreate, "", suburb); !wi.OK {
			t.Fatal(wi.Error)
		}
		c.send(&proto.SetViewer{Pos: [3]float64{100, 0, -50}, LoadRadiusM: 200, DetailRadius: 64})
		c.waitChunks(100, -50, 200, 1000)
		got[i] = c.chunks
	}
	if len(got[0]) == 0 || len(got[0]) != len(got[1]) {
		t.Fatalf("chunk counts %d vs %d", len(got[0]), len(got[1]))
	}
	for k, b := range got[0] {
		if !bytes.Equal(b, got[1][k]) {
			t.Fatalf("chunk %v differs between runs", k)
		}
	}
}

func TestUnloadReloadIdentical(t *testing.T) {
	e := newEngine(t, Options{})
	c := newTC(t, e)
	c.open(proto.OpenCreate, "", `{"seed":"7","preset":"region"}`)
	c.send(&proto.SetViewer{Pos: [3]float64{0, 0, 0}, LoadRadiusM: 150})
	c.waitChunks(0, 0, 150, 32000)
	before := map[world.ChunkCoord][]byte{}
	for k, b := range c.chunks {
		before[k] = b
	}
	c.send(&proto.SetViewer{Pos: [3]float64{5000, 0, 0}, LoadRadiusM: 150})
	c.waitChunks(5000, 0, 150, 32000)
	for k := range before {
		if _, ok := c.chunks[k]; ok {
			t.Fatalf("chunk %v not dropped", k)
		}
	}
	c.send(&proto.SetViewer{Pos: [3]float64{0, 0, 0}, LoadRadiusM: 150})
	c.waitChunks(0, 0, 150, 32000)
	for k, b := range before {
		if !bytes.Equal(c.chunks[k], b) {
			t.Fatalf("chunk %v differs after unload/reload", k)
		}
	}
}

func heightAt(cd *proto.ChunkData, x, z float64) float32 {
	ox, oz := world.ChunkCoord{X: cd.CX, Z: cd.CZ}.Origin()
	n := int(cd.Terrain.N)
	step := 64 / float64(n-1)
	i, j := int(math.Round((x-ox)/step)), int(math.Round((z-oz)/step))
	return cd.Terrain.Heights[j*n+i]
}

func TestTerrainEditReissueAndPersist(t *testing.T) {
	store := newFakeStore()
	opener := func(dir string, create bool) (Store, error) { return store.session(), nil }
	e := newEngine(t, Options{OpenStore: opener})
	c := newTC(t, e)
	if wi := c.open(proto.OpenCreate, "w", suburb); !wi.OK {
		t.Fatal(wi.Error)
	}
	c.send(&proto.SetViewer{Pos: [3]float64{64, 0, 64}, LoadRadiusM: 130})
	c.waitChunks(64, 0, 64, 1000)
	corner := world.ChunkCoord{X: 1, Z: 1}
	before := c.data[corner]
	h0 := heightAt(before, 64, 64)

	// Dig 3 m at the corner shared by 4 chunks.
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvTerrainEdit, Pos: [3]float64{64, 0, 64}, Radius: 8, Delta: -3}}})
	affected := []world.ChunkCoord{{X: 0, Z: 0}, {X: 1, Z: 0}, {X: 0, Z: 1}, {X: 1, Z: 1}}
	c.pump("re-issued chunks", func() bool {
		for _, k := range affected {
			if d, ok := c.data[k]; !ok || d.Version != 1 {
				return false
			}
		}
		return true
	})
	for _, k := range affected {
		if got := heightAt(c.data[k], 64, 64); math.Abs(float64(got-(h0-3))) > 1e-3 {
			t.Fatalf("chunk %v corner height %v, want %v", k, got, h0-3)
		}
	}
	if c.data[world.ChunkCoord{X: 2, Z: 2}] != nil && c.data[world.ChunkCoord{X: 2, Z: 2}].Version != 0 {
		t.Fatal("unaffected chunk re-versioned")
	}
	// Unload and reload: the edit is still there.
	c.send(&proto.SetViewer{Pos: [3]float64{-400, 0, -400}, LoadRadiusM: 60})
	c.pump("drop", func() bool { _, ok := c.data[corner]; return !ok })
	c.send(&proto.SetViewer{Pos: [3]float64{64, 0, 64}, LoadRadiusM: 130})
	c.waitChunks(64, 0, 64, 1000)
	if d := c.data[corner]; d.Version != 1 || math.Abs(float64(heightAt(d, 64, 64)-(h0-3))) > 1e-3 {
		t.Fatalf("edit lost after reload: v%d h=%v", d.Version, heightAt(d, 64, 64))
	}
	edited := c.chunks[corner]

	// Save, close, reopen from the store: identical bytes.
	c.send(&proto.Save{Kind: proto.SaveManual, Name: "t"})
	if r := await[*proto.SaveResult](c); !r.OK || r.BytesWritten == 0 {
		t.Fatalf("save %+v", r)
	}
	e.Close()
	e2 := newEngine(t, Options{OpenStore: opener})
	c2 := newTC(t, e2)
	if wi := c2.open(proto.OpenLoad, "w", ""); !wi.OK {
		t.Fatal(wi.Error)
	}
	c2.send(&proto.SetViewer{Pos: [3]float64{64, 0, 64}, LoadRadiusM: 130})
	c2.waitChunks(64, 0, 64, 1000)
	if !bytes.Equal(c2.chunks[corner], edited) {
		t.Fatal("edited chunk differs after save/load")
	}
}

func TestResetRestoresGenerated(t *testing.T) {
	e := newEngine(t, Options{})
	c := newTC(t, e)
	c.open(proto.OpenCreate, "", suburb)
	c.send(&proto.SetViewer{Pos: [3]float64{32, 0, 32}, LoadRadiusM: 40})
	c.waitChunks(32, 0, 32, 1000)
	k := world.ChunkCoord{}
	orig := c.data[k]
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvTerrainEdit, Pos: [3]float64{32, 0, 32}, Radius: 5, Delta: 2}}})
	c.pump("edit", func() bool { return c.data[k].Version == 1 })
	c.send(&proto.Reset{Scope: proto.ResetChunks, Chunks: [][2]int32{{0, 0}}})
	if r := await[*proto.ResetResult](c); !r.OK {
		t.Fatal(r.Error)
	}
	c.pump("reset chunk", func() bool { return c.data[k].Version == 2 })
	a, b := orig.Terrain.Heights, c.data[k].Terrain.Heights
	for i := range a {
		if a[i] != b[i] {
			t.Fatal("reset did not restore generated heights")
		}
	}
	// World reset too.
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvTerrainEdit, Pos: [3]float64{10, 0, 10}, Radius: 5, Delta: 2}}})
	c.pump("edit", func() bool { return c.data[k].Version == 3 })
	c.send(&proto.Reset{Scope: proto.ResetWorld})
	if r := await[*proto.ResetResult](c); !r.OK {
		t.Fatal(r.Error)
	}
	c.pump("reset world", func() bool { return c.data[k].Version == 4 })
}

func TestInvalidEditsRejected(t *testing.T) {
	e := newEngine(t, Options{})
	c := newTC(t, e)
	c.open(proto.OpenCreate, "", suburb)
	c.send(&proto.ReportEvents{Events: []proto.Event{
		{Kind: proto.EvTerrainEdit, Pos: [3]float64{math.NaN(), 0, 0}, Radius: 2, Delta: 1},
		{Kind: proto.EvTerrainEdit, Pos: [3]float64{0, 0, 0}, Radius: 9999, Delta: 1},
	}})
	c.send(&proto.GetStats{})
	await[*proto.Stats](c)
	if st := e.Stats(); st.EventsInvalid != 2 || st.EventsApplied != 0 {
		t.Fatalf("stats %+v", st)
	}
}

// ---- component routing with test doubles

type fakeSettlement struct {
	mu     sync.Mutex
	events []proto.EventKind
	resets int
}

func (f *fakeSettlement) ModifyTerrain(g terrain.Grid, h []float64, surf []uint8) {
	// A flat 10 m pad with asphalt over x,z in [0, 32).
	for j := 0; j < g.N; j++ {
		for i := 0; i < g.N; i++ {
			x, z := g.X0+float64(i)*g.Step, g.Z0+float64(j)*g.Step
			if x >= 0 && x < 32 && z >= 0 && z < 32 {
				h[j*g.N+i] = 10
				surf[j*g.N+i] = terrain.SurfaceAsphalt
			}
		}
	}
}

func (f *fakeSettlement) FillChunk(ctx context.Context, k stream.Key, cd *proto.ChunkData) error {
	if k.Coord == (world.ChunkCoord{}) {
		cd.Buildings = &proto.Buildings{Buildings: []proto.Building{{ID: 5, Floors: 1}}}
	}
	return nil
}

func (f *fakeSettlement) ApplyEvent(ev *proto.Event) (Effect, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.events = append(f.events, ev.Kind)
	if ev.Kind == proto.EvComponentDestroyed {
		return Effect{Chunks: []world.ChunkCoord{{}}, Structural: []proto.StructuralUpdate{{Building: ev.Building, Changes: []proto.ComponentChange{{Component: ev.Component, NewState: 2}}}}}, nil
	}
	return Effect{}, nil
}

func (f *fakeSettlement) ResetChunks(cs []world.ChunkCoord) ([]world.ChunkCoord, error) {
	f.resets++
	return nil, nil
}

func (f *fakeSettlement) Flush() error { return nil }

func (f *fakeSettlement) Info(info map[string]any) {
	info["settlement"] = map[string]any{"name": "testville"}
}

type fakeVeg struct{ events int }

func (f *fakeVeg) FillChunk(context.Context, stream.Key, *proto.ChunkData) error { return nil }
func (f *fakeVeg) ApplyEvent(*proto.Event) (Effect, error)                       { f.events++; return Effect{}, nil }
func (f *fakeVeg) ResetChunks([]world.ChunkCoord) ([]world.ChunkCoord, error)    { return nil, nil }
func (f *fakeVeg) Info(info map[string]any)                                      { info["species"] = []string{"oak"} }

type fakeEnv struct {
	controls []string
	last     float64
}

func (f *fakeEnv) Control(js []byte) error { f.controls = append(f.controls, string(js)); return nil }
func (f *fakeEnv) Advance(simTime, dt float64) (proto.EnvState, bool) {
	push := simTime-f.last >= 0.25 || dt == 0
	if push {
		f.last = simTime
	}
	return proto.EnvState{SimTimeS: simTime, TimeOfDayH: float32(math.Mod(simTime/3600, 24))}, push
}

func TestComponentRouting(t *testing.T) {
	fs, fv, fe := &fakeSettlement{}, &fakeVeg{}, &fakeEnv{}
	e := newEngine(t, Options{
		Settlement:  func(context.Context, WorldContext) (Settlement, error) { return fs, nil },
		Vegetation:  func(context.Context, WorldContext) (Vegetation, error) { return fv, nil },
		Environment: func(context.Context, world.Config, float64) (Environment, error) { return fe, nil },
	})
	c := newTC(t, e)
	wi := c.open(proto.OpenCreate, "", suburb)
	if !bytes.Contains([]byte(wi.InfoJSON), []byte("testville")) || !bytes.Contains([]byte(wi.InfoJSON), []byte("oak")) {
		t.Fatalf("components did not contribute to info: %s", wi.InfoJSON)
	}
	c.send(&proto.SetViewer{Pos: [3]float64{16, 0, 16}, LoadRadiusM: 30})
	c.waitChunks(16, 0, 16, 1000)
	// waitChunks counts any chunk within the radius, so it can return before
	// chunk (0,0) itself arrived (seen once in CI as a nil dereference).
	c.pump("chunk 0,0", func() bool { return c.data[world.ChunkCoord{}] != nil })
	cd := c.data[world.ChunkCoord{}]
	if cd.Buildings == nil || len(cd.Buildings.Buildings) != 1 {
		t.Fatal("settlement content missing")
	}
	if h := heightAt(cd, 10, 10); h != 10 {
		t.Fatalf("settlement terrain modifier not applied: %v", h)
	}
	n := int(cd.Terrain.N)
	if cd.Terrain.Aux[10*n+10]&3 != uint8(terrain.SurfaceAsphalt) {
		t.Fatal("surface kind not applied")
	}

	c.send(&proto.ReportEvents{Events: []proto.Event{
		{Kind: proto.EvObjectMoved, ID: 1}, {Kind: proto.EvComponentDamaged, Building: 5},
		{Kind: proto.EvComponentDestroyed, Building: 5, Component: 3}, {Kind: proto.EvObjectSpawned},
		{Kind: proto.EvObjectRemoved, ID: 1}, {Kind: proto.EvDebrisSettled, Building: 5},
		{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{0, 0}, Index: 2},
	}})
	su := await[*proto.StructuralUpdate](c)
	if su.Building != 5 || su.Changes[0].NewState != 2 {
		t.Fatalf("structural update %+v", su)
	}
	c.pump("re-issued chunk", func() bool { return c.data[world.ChunkCoord{}].Version == 1 })
	fs.mu.Lock()
	if len(fs.events) != 6 {
		t.Fatalf("settlement got %v", fs.events)
	}
	fs.mu.Unlock()
	if fv.events != 1 {
		t.Fatalf("vegetation got %d", fv.events)
	}

	// Environment: time scale, pause, pushes.
	c.send(&proto.EnvControl{JSON: `{"time_scale":60,"weather":"rain"}`})
	await[*proto.EnvState](c)
	c.send(&proto.Tick{DT: 1})
	st := await[*proto.EnvState](c)
	if st.SimTimeS != 60 {
		t.Fatalf("sim time %v, want 60 (dt 1 s x scale 60)", st.SimTimeS)
	}
	c.send(&proto.EnvControl{JSON: `{"paused":true}`})
	await[*proto.EnvState](c)
	c.send(&proto.Tick{DT: 1})
	c.send(&proto.GetStats{})
	stats := await[*proto.Stats](c)
	var sr StatsReport
	if err := json.Unmarshal([]byte(stats.JSON), &sr); err != nil {
		t.Fatal(err)
	}
	if sr.SimTimeS != 60 {
		t.Fatalf("paused clock advanced: %v", sr.SimTimeS)
	}
	if len(fe.controls) != 2 {
		t.Fatalf("env controls %v", fe.controls)
	}
	c.send(&proto.Reset{Scope: proto.ResetWorld})
	await[*proto.ResetResult](c)
	if fs.resets != 1 {
		t.Fatal("settlement reset not routed")
	}
}

func TestEventsWithoutComponentsAreCounted(t *testing.T) {
	e := newEngine(t, Options{})
	c := newTC(t, e)
	c.open(proto.OpenCreate, "", suburb)
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvObjectMoved, ID: 1}, {Kind: proto.EvVegetationDestroyed}}})
	c.send(&proto.Tick{DT: 1}) // no environment: no EnvState
	c.send(&proto.GetStats{})
	await[*proto.Stats](c)
	if st := e.Stats(); st.EventsUnhandled != 2 {
		t.Fatalf("unhandled %d", st.EventsUnhandled)
	}
	for _, m := range c.others {
		if _, ok := m.(*proto.EnvState); ok {
			t.Fatal("EnvState pushed without an environment model")
		}
	}
	c.send(&proto.SnapshotOp{Op: proto.SnapshotList})
	if r := await[*proto.SnapshotResult](c); r.OK {
		t.Fatal("in-memory store cannot snapshot")
	}
}

func TestStatsJSON(t *testing.T) {
	e := newEngine(t, Options{})
	c := newTC(t, e)
	c.open(proto.OpenCreate, "", suburb)
	c.send(&proto.SetViewer{Pos: [3]float64{0, 0, 0}, LoadRadiusM: 100})
	c.waitChunks(0, 0, 100, 1000)
	c.send(&proto.GetStats{})
	s := await[*proto.Stats](c)
	var m map[string]any
	if err := json.Unmarshal([]byte(s.JSON), &m); err != nil {
		t.Fatal(err)
	}
	for _, k := range []string{"chunks_generated", "gen_latency_p50_ms", "gen_latency_p95_ms", "gen_latency_max_ms",
		"queue_depth", "outbox_bulk", "bytes_sent", "goroutines", "heap_bytes", "gc_pause_total_s", "gc_pauses", "erosion_regions"} {
		if _, ok := m[k]; !ok {
			t.Errorf("stats missing %q: %s", k, s.JSON)
		}
	}
	if m["chunks_generated"].(float64) < 9 || m["bytes_sent"].(float64) <= 0 {
		t.Fatalf("stats values implausible: %s", s.JSON)
	}
}

func TestShutdownAndNoLeaks(t *testing.T) {
	before := runtime.NumGoroutine()
	for i := 0; i < 2; i++ {
		e := New(Options{TerrainOptions: testTerrain, Workers: 3})
		c := newTC(t, e)
		c.open(proto.OpenCreate, "", suburb)
		c.send(&proto.SetViewer{Pos: [3]float64{0, 0, 0}, LoadRadiusM: 400})
		c.send(&proto.Shutdown{})
		await[*proto.Bye](c)
		select {
		case <-e.Done():
		case <-time.After(10 * time.Second):
			t.Fatal("Done not closed")
		}
		if err := e.Close(); err != nil {
			t.Fatal(err)
		}
	}
	deadline := time.Now().Add(10 * time.Second)
	for runtime.NumGoroutine() > before {
		if time.Now().After(deadline) {
			buf := make([]byte, 1<<16)
			t.Fatalf("goroutine leak: %d > %d\n%s", runtime.NumGoroutine(), before, buf[:runtime.Stack(buf, true)])
		}
		time.Sleep(5 * time.Millisecond)
	}
}

func TestHandleNeverBlocks(t *testing.T) {
	e := newEngine(t, Options{OutboxChunks: 1})
	c := newTC(t, e)
	c.open(proto.OpenCreate, "", suburb)
	// Nobody consumes; generation stalls on the outbox. Handle must still
	// return immediately for thousands of frames.
	start := time.Now()
	f := proto.AppendMessage(nil, 0, &proto.SetViewer{LoadRadiusM: 500})
	for i := 0; i < 5000; i++ {
		e.Handle(f)
	}
	if el := time.Since(start); el > 2*time.Second {
		t.Fatalf("Handle took %v for 5000 frames", el)
	}
	e.Handle([]byte{1, 2, 3}) // garbage is counted, not fatal
	c.send(&proto.GetStats{})
	await[*proto.Stats](c)
	if e.Stats().FramesInvalid == 0 {
		t.Fatal("invalid frame not counted")
	}
}

func TestDeltaRoundTrip(t *testing.T) {
	d := chunkDelta{version: 7, edits: []terrain.Edit{{X: 1.5, Y: 2, Z: -3, Radius: 4, Delta: -1}}}
	got, err := decodeDelta(d.encode())
	if err != nil || got.version != 7 || len(got.edits) != 1 || got.edits[0] != d.edits[0] {
		t.Fatalf("%+v %v", got, err)
	}
	for _, bad := range [][]byte{nil, {9, 0, 0, 0, 0, 0, 0, 0, 0}, append(d.encode(), 1)} {
		if _, err := decodeDelta(bad); err == nil {
			t.Fatalf("accepted corrupt delta %x", bad)
		}
	}
}

// fakeStore is a durable test store: committed state survives sessions
// (engine instances); uncommitted writes are lost on Close.
type fakeStore struct {
	mu        sync.Mutex
	committed *MemStore
}

func newFakeStore() *fakeStore { return &fakeStore{committed: NewMemStore()} }

type fakeSession struct {
	parent *fakeStore
	work   *MemStore
}

func (f *fakeStore) session() *fakeSession {
	f.mu.Lock()
	defer f.mu.Unlock()
	w := NewMemStore()
	if m, ok, _ := f.committed.LoadMeta(); ok {
		w.SaveMeta(m)
	}
	for l := LayerEngine; l <= LayerVegetation; l++ {
		cs, _ := f.committed.Chunks(l)
		for _, c := range cs {
			b, _, _ := f.committed.Get(c, l)
			w.Put(c, l, b)
		}
	}
	return &fakeSession{parent: f, work: w}
}

func (s *fakeSession) LoadMeta() ([]byte, bool, error) { return s.work.LoadMeta() }
func (s *fakeSession) SaveMeta(m []byte) error         { return s.work.SaveMeta(m) }
func (s *fakeSession) Get(c world.ChunkCoord, l Layer) ([]byte, bool, error) {
	return s.work.Get(c, l)
}
func (s *fakeSession) Put(c world.ChunkCoord, l Layer, b []byte) error { return s.work.Put(c, l, b) }
func (s *fakeSession) Chunks(l Layer) ([]world.ChunkCoord, error)      { return s.work.Chunks(l) }
func (s *fakeSession) Close() error                                    { return nil }
func (s *fakeSession) Commit(uint8, string) (int64, error) {
	s.parent.mu.Lock()
	defer s.parent.mu.Unlock()
	n := int64(0)
	m, _, _ := s.work.LoadMeta()
	s.parent.committed.SaveMeta(m)
	n += int64(len(m))
	for l := LayerEngine; l <= LayerVegetation; l++ {
		cs, _ := s.work.Chunks(l)
		for _, c := range cs {
			b, _, _ := s.work.Get(c, l)
			s.parent.committed.Put(c, l, b)
			n += int64(len(b))
		}
	}
	return n, nil
}
