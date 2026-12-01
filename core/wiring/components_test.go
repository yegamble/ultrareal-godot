package wiring

import (
	"context"
	"encoding/json"
	"strings"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/stream"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// engineClient drives a sim.Engine in-process.
type engineClient struct {
	t      *testing.T
	e      *sim.Engine
	chunks map[world.ChunkCoord]*proto.ChunkData
	env    []*proto.EnvState
}

func (c *engineClient) send(m proto.Message) { c.e.Handle(proto.AppendMessage(nil, 1, m)) }

// until processes outgoing frames until cond holds (or fails after 60 s).
func (c *engineClient) until(what string, cond func(m proto.Message) bool) {
	c.t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	for {
		b, err := c.e.Next(ctx)
		if err != nil {
			c.t.Fatalf("waiting for %s: %v", what, err)
		}
		f, _, err := proto.ParseFrame(b)
		if err != nil {
			c.t.Fatal(err)
		}
		m, err := proto.Decode(f)
		if err != nil {
			c.t.Fatal(err)
		}
		c.e.Recycle(b)
		switch v := m.(type) {
		case *proto.ChunkData:
			c.chunks[world.ChunkCoord{X: v.CX, Z: v.CZ}] = v
		case *proto.EnvState:
			c.env = append(c.env, v)
		}
		if cond(m) {
			return
		}
	}
}

func newEngineClient(t *testing.T, opts sim.Options) *engineClient {
	opts.TerrainOptions = terrain.Options{ErosionIterations: 1, RegionCellM: 64}
	opts.Workers = 2
	e := sim.New(Components(opts))
	t.Cleanup(func() { e.Close() })
	return &engineClient{t: t, e: e, chunks: map[world.ChunkCoord]*proto.ChunkData{}}
}

func TestComponentsWiredEndToEnd(t *testing.T) {
	stores := map[string]*sim.MemStore{}
	opener := func(dir string, create bool) (sim.Store, error) {
		if stores[dir] == nil {
			stores[dir] = sim.NewMemStore()
		}
		return stores[dir], nil
	}
	c := newEngineClient(t, sim.Options{OpenStore: opener})
	c.send(&proto.Hello{ProtoVersion: proto.Version})
	c.send(&proto.OpenWorld{Mode: proto.OpenCreate, SaveDir: "w", ConfigJSON: `{"preset":"forest","seed":"5"}`})
	var info *proto.WorldInfo
	c.until("WorldInfo", func(m proto.Message) bool { info, _ = m.(*proto.WorldInfo); return info != nil })
	if !info.OK {
		t.Fatal(info.Error)
	}
	var ij struct {
		Species []struct {
			ID   int    `json:"id"`
			Name string `json:"name"`
			Tree bool   `json:"tree"`
		} `json:"species"`
	}
	if err := json.Unmarshal([]byte(info.InfoJSON), &ij); err != nil || len(ij.Species) < 10 || ij.Species[0].Name != "oak" || !ij.Species[0].Tree {
		t.Fatalf("species in WorldInfo: %v %.300s", err, info.InfoJSON)
	}

	// Vegetation streams with the chunks.
	c.send(&proto.SetViewer{Pos: [3]float64{32, 0, 32}, LoadRadiusM: 40, DetailRadius: 40})
	home := world.ChunkCoord{}
	c.until("chunk (0,0)", func(proto.Message) bool { return c.chunks[home] != nil })
	cd := c.chunks[home]
	if cd.Vegetation == nil || len(cd.Vegetation.Plants) < 20 {
		t.Fatal("chunk without vegetation")
	}
	p := cd.Vegetation.Plants[3]
	if want := terrainHeightAt(cd.Terrain, p.Pos[0], p.Pos[2]); p.Pos[1] < want-0.01 || p.Pos[1] > want+0.01 {
		t.Fatalf("plant y %v not on the chunk surface %v", p.Pos[1], want)
	}

	// Destroy one plant: the chunk is re-issued with a higher version.
	c.send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{0, 0}, Index: 3}}})
	c.until("re-issued chunk", func(m proto.Message) bool {
		v, ok := m.(*proto.ChunkData)
		return ok && v.CX == 0 && v.CZ == 0 && v.Version > cd.Version
	})
	if c.chunks[home].Vegetation.Plants[3].State != 1 {
		t.Fatal("destroyed plant not marked")
	}

	// Environment: control pushes immediately; ticks push at ~4 Hz.
	c.send(&proto.EnvControl{JSON: `{"weather":"snow","set_time_of_day_h":12,"time_scale":600}`})
	c.until("EnvState after control", func(m proto.Message) bool { _, ok := m.(*proto.EnvState); return ok })
	for i := 0; i < 120; i++ { // 2 s real time at 60 fps = 1200 sim s
		c.send(&proto.Tick{DT: 1.0 / 60})
	}
	c.send(&proto.GetStats{})
	c.until("stats", func(m proto.Message) bool { _, ok := m.(*proto.Stats); return ok })
	last := c.env[len(c.env)-1]
	if n := len(c.env) - 1; n < 7 || n > 10 {
		t.Fatalf("%d EnvState pushes for 2 s of ticks, want ~8", n)
	}
	if last.Snow <= 0 || last.SnowDepthM <= 0 || last.TemperatureC > -2.9 || last.TimeOfDayH < 12.3 {
		t.Fatalf("snow override not effective: %+v", last)
	}

	// Save, reopen: vegetation delta and environment state survive.
	c.send(&proto.Save{Kind: proto.SaveManual})
	c.until("SaveResult", func(m proto.Message) bool { r, ok := m.(*proto.SaveResult); return ok && r.OK })
	c2 := newEngineClient(t, sim.Options{OpenStore: opener})
	c.e.Close()
	c2.send(&proto.Hello{ProtoVersion: proto.Version})
	c2.send(&proto.OpenWorld{Mode: proto.OpenLoad, SaveDir: "w"})
	c2.until("WorldInfo", func(m proto.Message) bool { info, _ = m.(*proto.WorldInfo); return info != nil })
	if !info.OK || !strings.Contains(info.InfoJSON, `"sim_time_s":1200`) {
		t.Fatalf("reload: %v %.120s", info.Error, info.InfoJSON)
	}
	c2.send(&proto.EnvControl{JSON: `{}`})
	c2.until("EnvState", func(m proto.Message) bool { _, ok := m.(*proto.EnvState); return ok })
	st := c2.env[len(c2.env)-1]
	if st.SnowDepthM != last.SnowDepthM || st.TemperatureC != last.TemperatureC || st.TimeOfDayH != last.TimeOfDayH {
		t.Fatalf("environment not resumed:\n%+v\n%+v", st, last)
	}
	c2.send(&proto.SetViewer{Pos: [3]float64{32, 0, 32}, LoadRadiusM: 40, DetailRadius: 40})
	c2.until("chunk (0,0)", func(proto.Message) bool { return c2.chunks[home] != nil })
	if c2.chunks[home].Vegetation.Plants[3].State != 1 {
		t.Fatal("vegetation delta lost on reload")
	}
}

// clearingSettlement is a minimal settlement whose vegetation factor clears
// the half-plane x < 64.
type clearingSettlement struct{}

func (clearingSettlement) ModifyTerrain(terrain.Grid, []float64, []uint8) {}
func (clearingSettlement) FillChunk(context.Context, stream.Key, *proto.ChunkData) error {
	return nil
}
func (clearingSettlement) ApplyEvent(*proto.Event) (sim.Effect, error) { return sim.Effect{}, nil }
func (clearingSettlement) ResetChunks([]world.ChunkCoord) ([]world.ChunkCoord, error) {
	return nil, nil
}
func (clearingSettlement) Info(map[string]any) {}
func (clearingSettlement) Flush() error        { return nil }
func (clearingSettlement) VegetationFactor(x, _ float64) float64 {
	if x < 64 {
		return 0
	}
	return 1
}

func TestSettlementVegetationFactorReachesVegetation(t *testing.T) {
	c := newEngineClient(t, sim.Options{Settlement: func(context.Context, sim.WorldContext) (sim.Settlement, error) {
		return clearingSettlement{}, nil
	}})
	c.send(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: `{"preset":"forest","seed":"5"}`})
	c.until("WorldInfo", func(m proto.Message) bool { _, ok := m.(*proto.WorldInfo); return ok })
	c.send(&proto.SetViewer{Pos: [3]float64{64, 0, 32}, LoadRadiusM: 40})
	a, b := world.ChunkCoord{X: 0}, world.ChunkCoord{X: 1}
	c.until("chunks", func(proto.Message) bool { return c.chunks[a] != nil && c.chunks[b] != nil })
	if n := len(c.chunks[a].Vegetation.Plants); n != 0 {
		t.Fatalf("%d plants on cleared ground", n)
	}
	if len(c.chunks[b].Vegetation.Plants) == 0 {
		t.Fatal("no plants on natural ground")
	}
}

// terrainHeightAt mirrors veg's bilinear lookup for the test.
func terrainHeightAt(t *proto.Terrain, lx, lz float32) float32 {
	n := int(t.N)
	cell := float32(64) / float32(n-1)
	fx, fz := lx/cell, lz/cell
	i, j := min(int(fx), n-2), min(int(fz), n-2)
	tx, tz := fx-float32(i), fz-float32(j)
	h := t.Heights
	a := h[j*n+i] + (h[j*n+i+1]-h[j*n+i])*tx
	b := h[(j+1)*n+i] + (h[(j+1)*n+i+1]-h[(j+1)*n+i])*tx
	return a + (b-a)*tz
}
