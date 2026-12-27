//go:build regiontrial

package wiring

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

func TestRegionTrialGate(t *testing.T) {
	const fixture = `{"preset":"region","seed":"7","size_m":4096,"terrain_elevation":0.25,"water_coverage":0.12,"persistence":0}`
	cfg := world.DefaultConfig("region", 42)
	cfg.SizeM, cfg.TerrainElevation, cfg.WaterCoverage, cfg.Persistence = 4096, 0.25, 0.12, 0
	js, err := json.Marshal(cfg)
	if err != nil {
		t.Fatal(err)
	}
	for _, valid := range []string{fixture, string(js)} {
		if err := validateTrial(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: valid}); err != nil {
			t.Fatalf("fixture %s: %v", valid, err)
		}
	}
	opts := Options(sim.Options{CoreVersion: "test", OpenStore: OpenStore(store.Options{}), StoreExists: StoreExists}, store.Options{})
	if opts.StoreExists != nil || opts.OpenStore != nil {
		t.Fatal("trial permits a filesystem probe or disk store")
	}
	e := sim.New(opts)
	defer e.Close()
	c := simtest.NewEngine(t, e)
	c.Send(&proto.Hello{ProtoVersion: proto.Version})
	hello := simtest.Await[*proto.HelloAck](c)
	if hello.CoreVersion != "test regiontrial" || hello.ProtoVersion != proto.Version || hello.GenVersion != world.GenVersion {
		t.Fatalf("trial handshake: %+v", hello)
	}
	dir := filepath.Join(t.TempDir(), "forbidden")
	for _, tc := range []struct {
		mode        uint8
		dir, config string
	}{
		{proto.OpenCreate, dir, fixture},
		{proto.OpenLoad, dir, fixture},
		{proto.OpenCreateOrLoad, dir, fixture},
		{proto.OpenLoad, "", fixture},
		{proto.OpenCreateOrLoad, "", fixture},
		{proto.OpenCreate, "", `{"preset":"region","seed":"7","persistence":0}`},
		{proto.OpenCreate, "", strings.Replace(fixture, `"seed":"7",`, "", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, `,"persistence":0`, "", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "4096", "32000", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "0.12", "0.13", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "region", "custom", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "}", `,"region_plan":1}`, 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "}", `,"gen_version":3}`, 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "}", `,"climate":0.1}`, 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "0}", "1,\"persistence\":0}", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "0}", "1,\"Persistence\":0}", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "seed", "SEED", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, `"7"`, `"null"`, 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "}", `,"seed":"42"}`, 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "}", `,"climate":null}`, 1)},
		{proto.OpenCreate, "", fixture + "{}"},
		{proto.OpenCreate, "", strings.Replace(fixture, "0}", "1}", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "0}", "2}", 1)},
		{proto.OpenCreate, "", strings.Replace(fixture, "0}", "3}", 1)},
	} {
		if wi := c.Open(tc.mode, tc.dir, tc.config); wi.OK || !strings.Contains(wi.Error, "regiontrial") {
			t.Fatalf("expected trial refusal for %+v, got %+v", tc, wi)
		}
	}
	if _, err := os.Stat(dir); !os.IsNotExist(err) {
		t.Fatalf("trial touched a save path: %v", err)
	}
}
