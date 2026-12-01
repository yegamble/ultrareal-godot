package wiring

import (
	"context"
	"encoding/json"
	"math"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settlement"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// TestNoTreesOnRoadsBuildingsDriveways: with the production wiring the
// settlement's vegetation factor reaches core/veg: no plant stands on a
// road reserve, driveway or building footprint (settle.Plan.Cleared), and
// none on asphalt or sidewalk samples of the terrain it was sent with.
func TestNoTreesOnRoadsBuildingsDriveways(t *testing.T) {
	e := newEngine(t, store.Options{})
	c := client(t, e)
	wi := c.MustOpen(proto.OpenCreate, "", suburbCfg(world.PersistPersistent))
	in := parseInfo(t, wi)
	c.View(in.Spawn[0], in.Spawn[2], 256, 160, 1000)

	// The same plan, built independently, answers "is this cleared?".
	cfg := world.DefaultConfig("suburb", 42)
	g, err := terrain.New(cfg, testTerrain)
	if err != nil {
		t.Fatal(err)
	}
	s, err := settlement.New(context.Background(), sim.WorldContext{Config: cfg, Terrain: g})
	if err != nil {
		t.Fatal(err)
	}
	plan := s.(*settlement.Layer).Plan()
	plants, cleared := 0, 0
	for k, d := range c.Data {
		if d.Vegetation == nil {
			continue
		}
		ox, oz := k.Origin()
		n := int(d.Terrain.N)
		cell := 64 / float64(n-1)
		for _, p := range d.Vegetation.Plants {
			plants++
			x, z := ox+float64(p.Pos[0]), oz+float64(p.Pos[2])
			if plan.Cleared(x, z) {
				cleared++
				t.Errorf("plant (species %d) at %.1f,%.1f on cleared ground (road/driveway/building)", p.Species, x, z)
			}
			i, j := int(math.Round(float64(p.Pos[0])/cell)), int(math.Round(float64(p.Pos[2])/cell))
			if s := d.Terrain.Aux[j*n+i] & 3; d.LOD == 0 && (s == 1 || s == 2) {
				t.Errorf("plant at %.1f,%.1f on surface %d", x, z, s)
			}
		}
	}
	t.Logf("%d plants checked in %d chunks", plants, len(c.Data))
	if plants < 100 {
		t.Fatalf("only %d plants: check too weak", plants)
	}
}

// TestEnvironmentAndVegetationResumeAfterRestart: on-disk save, new engine:
// sim time and the weather override resume (env state in meta) and a
// destroyed plant stays destroyed (core/veg deltas in layer 3).
func TestEnvironmentAndVegetationResumeAfterRestart(t *testing.T) {
	dir := t.TempDir()
	c, _, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	var vc world.ChunkCoord
	var vi uint32
	found := false
	for _, k := range sortedKeys(c.Data) {
		if d := c.Data[k]; d.LOD == 0 && d.Vegetation != nil && len(d.Vegetation.Plants) > 2 {
			vc, vi, found = k, 2, true
			break
		}
	}
	if !found {
		t.Fatal("no vegetation in view")
	}
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{vc.X, vc.Z}, Index: vi}}})
	c.Send(&proto.EnvControl{JSON: `{"weather":"snow","time_scale":120,"set_time_of_day_h":7.5}`})
	for range 10 {
		c.Send(&proto.Tick{DT: 1})
	}
	c.Settle()
	var last *proto.EnvState
	for _, m := range c.Others {
		if es, ok := m.(*proto.EnvState); ok {
			last = es
		}
	}
	if last == nil {
		t.Fatal("no EnvState")
	}
	if c.Data[vc].Vegetation.Plants[vi].State != 1 {
		t.Fatal("plant not destroyed")
	}
	save(t, c, proto.SaveManual, "")
	closeE()

	e2 := newEngine(t, store.Options{})
	c2 := client(t, e2)
	in2 := parseInfo(t, c2.MustOpen(proto.OpenLoad, dir, ""))
	if math.Abs(in2.SimTimeS-last.SimTimeS) > 1e-6 {
		t.Fatalf("sim time %v after reload, saved %v", in2.SimTimeS, last.SimTimeS)
	}
	c2.View(in2.Viewer.Pos[0], in2.Viewer.Pos[2], 192, 160, 1000)
	if v := c2.Data[vc].Vegetation; v == nil || v.Plants[vi].State != 1 {
		t.Fatal("destroyed plant came back after restart")
	}
	// Ticking the reloaded world continues from the saved state: the snow
	// override still holds (snowfall, below-freezing air).
	for range 120 {
		c2.Send(&proto.Tick{DT: 1})
	}
	c2.Send(&proto.EnvControl{JSON: `{}`}) // forces an EnvState push
	es := simtest.Await[*proto.EnvState](c2)
	if es.SimTimeS < last.SimTimeS || es.Snow <= 0 || es.TemperatureC > 0 {
		js, _ := json.Marshal(es)
		t.Fatalf("environment did not resume the snow override: %s (saved %+v)", js, *last)
	}
}
