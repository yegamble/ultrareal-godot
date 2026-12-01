package wiring

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// openAt creates (or loads) the suburb world in dir and moves the viewer
// to the standard view around its spawn.
func openAt(t *testing.T, so store.Options, mode uint8, dir string, persist world.PersistenceMode) (*simtest.Client, view, worldInfo, func()) {
	t.Helper()
	e := newEngine(t, so)
	c := client(t, e)
	wi := c.MustOpen(mode, dir, suburbCfg(persist))
	in := parseInfo(t, wi)
	v := view{x: in.Spawn[0], z: in.Spawn[2], r: 192, detail: 160}
	v.apply(c)
	return c, v, in, func() {
		if err := e.Close(); err != nil {
			t.Fatalf("close: %v", err)
		}
	}
}

func save(t *testing.T, c *simtest.Client, kind uint8, name string) *proto.SaveResult {
	t.Helper()
	c.Send(&proto.Save{Kind: kind, Name: name})
	r := simtest.Await[*proto.SaveResult](c)
	if !r.OK {
		t.Fatalf("save: %s", r.Error)
	}
	return r
}

// TestSaveReloadIdenticalChunks covers the persistence acceptance items in
// one world: persistent damage, destroyed structure + debris poses,
// terrain modification and moved/spawned/removed objects are restored, and
// a new engine on the same save directory streams byte-identical ChunkData
// for every chunk (modified or not).
func TestSaveReloadIdenticalChunks(t *testing.T) {
	dir := t.TempDir()
	c, v, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	s := runScenario(t, c, v)
	checkScenario(t, c, s)
	before := frames(c)
	r := save(t, c, proto.SaveManual, "")
	t.Logf("save: %d bytes in %.1f ms; %d modified chunks", r.BytesWritten, r.Ms, len(s.modified))
	closeE()

	c2, _, in2, closeE2 := openAt(t, store.Options{}, proto.OpenLoad, dir, 0)
	defer closeE2()
	if in2.Viewer == nil || !near(in2.Viewer.Pos, [3]float64{v.x, 0, v.z}, 1e-9) {
		t.Errorf("viewer not restored: %+v", in2.Viewer)
	}
	t.Run("PersistentDamageRestoration", func(t *testing.T) { checkScenario(t, c2, s) })
	sameFrames(t, "modified chunks after reload", before, frames(c2), s.modified)
	sameFrames(t, "all chunks after reload", before, frames(c2), nil)
}

// TestChunkUnloadReloadIdentical: a chunk streamed out and back in is
// byte-identical, with and without deltas.
func TestChunkUnloadReloadIdentical(t *testing.T) {
	c, v, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, "", world.PersistPersistent)
	defer closeE()
	clean := frames(c)
	s := runScenario(t, c, v)
	modified := frames(c)
	c.View(v.x+700, v.z, 64, 0, 1000) // everything around the spawn is dropped
	if len(c.Chunks) > 9 {
		t.Fatalf("%d chunks still loaded", len(c.Chunks))
	}
	v.apply(c)
	c.Settle()
	unmodified := map[world.ChunkCoord]bool{}
	for k := range clean {
		if !s.modified[k] {
			unmodified[k] = true
		}
	}
	sameFrames(t, "without deltas", clean, frames(c), unmodified)
	sameFrames(t, "with deltas", modified, frames(c), s.modified)
}

// TestBuildingReconstructionByChunkReset: resetting the chunks of the
// scenario restores their generated content (bytes equal except the
// version, which keeps increasing in a session); after a save and reload
// even the version is back to the generated 0.
func TestBuildingReconstructionByChunkReset(t *testing.T) {
	dir := t.TempDir()
	c, v, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	clean := frames(c)
	s := runScenario(t, c, v)
	var cs [][2]int32
	for _, k := range sortedKeys(s.modified) {
		cs = append(cs, [2]int32{k.X, k.Z})
	}
	c.Send(&proto.Reset{Scope: proto.ResetChunks, Chunks: cs})
	if r := simtest.Await[*proto.ResetResult](c); !r.OK {
		t.Fatal(r.Error)
	}
	c.Settle()
	for k := range s.modified {
		if !bytes.Equal(frameNoVersion(clean[k]), frameNoVersion(c.Chunks[k])) {
			t.Errorf("chunk %v not restored by reset", k)
		}
	}
	b := buildingIn(c.Data[s.bldChunk], s.bld.ID)
	for i, cp := range b.Components {
		if cp.State != 0 || cp.Health != 1 {
			t.Fatalf("component %d not reconstructed: %+v", i, cp)
		}
	}
	save(t, c, proto.SaveManual, "")
	closeE()
	// The reset chunks hold no records any more (sparse: only the meta and
	// version-only records of chunks touched outside the reset set remain).
	st, err := store.Open(dir, store.Options{})
	if err != nil {
		t.Fatal(err)
	}
	for k := range s.modified {
		if ks := st.Kinds(k); len(ks) != 0 {
			t.Errorf("reset chunk %v still stores kinds %v", k, ks)
		}
	}
	st.Close()
	c2, _, _, closeE2 := openAt(t, store.Options{}, proto.OpenLoad, dir, 0)
	defer closeE2()
	sameFrames(t, "reset chunks after reload", clean, frames(c2), s.modified)
}

// TestPersistenceDisabledWritesNothing: a world with persistence 0 and a
// save_dir never touches the directory, whatever the client does.
func TestPersistenceDisabledWritesNothing(t *testing.T) {
	parent := t.TempDir()
	dir := filepath.Join(parent, "w")
	c, v, in, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistDisabled)
	if in.Persistence != "disabled" {
		t.Fatalf("persistence %q", in.Persistence)
	}
	runScenario(t, c, v)
	c.Send(&proto.Save{Kind: proto.SaveManual})
	if r := simtest.Await[*proto.SaveResult](c); r.OK || !strings.Contains(r.Error, "disabled") {
		t.Fatalf("save of a disabled world: %+v", r)
	}
	c.Send(&proto.Tick{DT: 1000})
	c.Send(&proto.Shutdown{})
	simtest.Await[*proto.Bye](c)
	closeE()
	ents, _ := os.ReadDir(parent)
	if len(ents) != 0 {
		t.Fatalf("save_dir parent has %d entries; nothing may be written", len(ents))
	}
	// Loading it fails cleanly and still writes nothing.
	e := newEngine(t, store.Options{})
	if wi := client(t, e).Open(proto.OpenLoad, dir, ""); wi.OK || !strings.Contains(wi.Error, "no world") {
		t.Fatalf("load: %+v", wi)
	}
	if ents, _ := os.ReadDir(parent); len(ents) != 0 {
		t.Fatal("failed load created files")
	}
}

// TestSeedOnlyPersistence: only config and meta survive; deltas do not.
func TestSeedOnlyPersistence(t *testing.T) {
	dir := t.TempDir()
	c, v, in, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistSeedOnly)
	if in.Persistence != "seed_only" {
		t.Fatalf("persistence %q", in.Persistence)
	}
	clean := frames(c)
	runScenario(t, c, v)
	c.Send(&proto.Tick{DT: 12.5})
	save(t, c, proto.SaveManual, "")
	closeE()
	c2, _, in2, closeE2 := openAt(t, store.Options{}, proto.OpenLoad, dir, 0)
	defer closeE2()
	if in2.SimTimeS != 12.5 {
		t.Errorf("sim time %v, want 12.5", in2.SimTimeS)
	}
	sameFrames(t, "seed-only reload is the generated world", clean, frames(c2), nil)
}

// TestWorldResetKeepsSeedAndConfig: Reset(world) restores generated content
// everywhere, keeps the seed, config and sim time, and persists as such.
func TestWorldResetKeepsSeedAndConfig(t *testing.T) {
	dir := t.TempDir()
	c, v, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	clean := frames(c)
	runScenario(t, c, v)
	save(t, c, proto.SaveManual, "")
	c.Send(&proto.Reset{Scope: proto.ResetWorld})
	if r := simtest.Await[*proto.ResetResult](c); !r.OK {
		t.Fatal(r.Error)
	}
	c.Settle()
	for k, f := range clean {
		if !bytes.Equal(frameNoVersion(f), frameNoVersion(c.Chunks[k])) {
			t.Errorf("chunk %v not reset", k)
		}
	}
	save(t, c, proto.SaveManual, "")
	closeE()
	e := newEngine(t, store.Options{})
	c2 := client(t, e)
	wi := c2.MustOpen(proto.OpenLoad, dir, `{"seed":"7","preset":"forest"}`)
	var cfg world.Config
	if err := json.Unmarshal([]byte(wi.ConfigJSON), &cfg); err != nil {
		t.Fatal(err)
	}
	if cfg.Seed != 42 || cfg.Preset != "suburb" {
		t.Fatalf("config after reset: %+v", cfg)
	}
	v.apply(c2)
	sameFrames(t, "reset world after reload", clean, frames(c2), nil)
}

// setGenVersion rewrites the stored world meta of dir to gen_version v (a
// save made by an older core).
func setGenVersion(t *testing.T, dir string, v int) {
	t.Helper()
	st, err := store.Open(dir, store.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	meta, _, _ := st.GetMeta(metaKey)
	cur := []byte(fmt.Sprintf(`"gen_version":%d`, world.GenVersion))
	if bytes.Count(meta, cur) != 2 {
		t.Fatalf("meta has no gen_version %d twice: %s", world.GenVersion, meta)
	}
	meta = bytes.ReplaceAll(meta, cur, []byte(fmt.Sprintf(`"gen_version":%d`, v)))
	if err := st.PutMeta(metaKey, meta); err != nil {
		t.Fatal(err)
	}
	if _, err := st.Commit(); err != nil {
		t.Fatal(err)
	}
}

// dirDigest returns every file of dir with its contents (to show a load
// left a save untouched).
func dirDigest(t *testing.T, dir string) map[string]string {
	t.Helper()
	out := map[string]string{}
	err := filepath.Walk(dir, func(p string, fi os.FileInfo, err error) error {
		if err != nil || fi.IsDir() {
			return err
		}
		b, err := os.ReadFile(p)
		out[p] = string(b)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return out
}

// TestGenVersion1SaveWithDeltasIsPinned: a gen_version 1 save holding
// building deltas cannot be migrated (1 -> 2 changed the settlement plan):
// the load fails with the pinned-legacy error, info_json describes the
// state, and the save is left untouched.
func TestGenVersion1SaveWithDeltasIsPinned(t *testing.T) {
	dir := t.TempDir()
	c, _, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	_, b, ok := firstBuilding(c)
	if !ok {
		t.Fatal("no building")
	}
	report(c, proto.Event{Kind: proto.EvComponentDamaged, Building: b.ID, Component: 1, Value: 0.25})
	save(t, c, proto.SaveManual, "")
	closeE()
	setGenVersion(t, dir, 1)
	before := dirDigest(t, dir)

	e2 := newEngine(t, store.Options{})
	wi := client(t, e2).Open(proto.OpenLoad, dir, "")
	if wi.OK || !strings.Contains(wi.Error, "pinned to gen_version 1") || !strings.Contains(wi.Error, "legacy generation unavailable") {
		t.Fatalf("load of a modified gen_version 1 world: %+v", wi)
	}
	var info struct {
		Legacy struct {
			GenVersion uint32 `json:"gen_version"`
			Core       uint32 `json:"core_gen_version"`
			Status     string `json:"status"`
			Reason     string `json:"reason"`
		} `json:"legacy_generation"`
	}
	if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil || info.Legacy.Status != "pinned_legacy_generation_unavailable" ||
		info.Legacy.GenVersion != 1 || info.Legacy.Core != world.GenVersion || info.Legacy.Reason == "" {
		t.Fatalf("info_json %q (%v)", wi.InfoJSON, err)
	}
	e2.Close()
	after := dirDigest(t, dir)
	for p, b := range before {
		if after[p] != b {
			t.Errorf("%s changed by the refused load", p)
		}
	}
	if len(after) != len(before) {
		t.Errorf("files %d -> %d", len(before), len(after))
	}
}

// TestGenVersion1SaveWithoutDeltasRegenerates: a gen_version 1 save that
// holds no building / prop / plant deltas loses nothing: it loads with this
// core's generator, its terrain edit kept, WorldInfo reports the migration
// through every step, and the save is at the current version afterwards.
func TestGenVersion1SaveWithoutDeltasRegenerates(t *testing.T) {
	dir := t.TempDir()
	c, v, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	report(c, proto.Event{Kind: proto.EvTerrainEdit, Pos: [3]float64{v.x, 0, v.z}, Radius: 3, Delta: -1})
	ec := world.ChunkOf(v.x, v.z)
	edited := c.Data[ec].Terrain
	save(t, c, proto.SaveManual, "")
	closeE()
	setGenVersion(t, dir, 1)
	e2 := newEngine(t, store.Options{})
	wi := client(t, e2).MustOpen(proto.OpenLoad, dir, "")
	var info struct {
		Migrated *struct {
			From        uint32   `json:"from"`
			To          uint32   `json:"to"`
			Regenerated bool     `json:"regenerated"`
			Changes     []string `json:"changes"`
		} `json:"migrated"`
		Viewer *json.RawMessage `json:"viewer"`
	}
	if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil || info.Migrated == nil ||
		info.Migrated.From != 1 || info.Migrated.To != world.GenVersion || !info.Migrated.Regenerated || len(info.Migrated.Changes) != int(world.GenVersion)-1 {
		t.Fatalf("migrated: %s (%v)", wi.InfoJSON, err)
	}
	if info.Viewer != nil {
		t.Error("viewer of the old plan kept")
	}
	c2 := client(t, e2)
	c2.View(v.x, v.z, 64, 0, 1000)
	if got := c2.Data[ec].Terrain; got == nil || !slices.Equal(got.Heights, edited.Heights) {
		t.Error("terrain edit lost by the migration")
	}
	e2.Close()
	// Committed: the next load is a plain load.
	e3 := newEngine(t, store.Options{})
	wi = client(t, e3).MustOpen(proto.OpenLoad, dir, "")
	if strings.Contains(wi.InfoJSON, `"migrated"`) {
		t.Fatalf("migrated twice: %s", wi.InfoJSON)
	}
}

// TestCompatibleGenStepMigrates: the migration mechanism with a compatible
// step (injected registry): the step rewrites the save, the deltas stay,
// the result is committed.
func TestCompatibleGenStepMigrates(t *testing.T) {
	dir := t.TempDir()
	c, v, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	report(c, proto.Event{Kind: proto.EvTerrainEdit, Pos: [3]float64{v.x, 0, v.z}, Radius: 3, Delta: -1})
	save(t, c, proto.SaveManual, "")
	before := frames(c)
	closeE()
	setGenVersion(t, dir, int(world.GenVersion)-1)
	ran := 0
	opts := Options(sim.Options{TerrainOptions: testTerrain, Workers: 3, GenSteps: []sim.GenStep{{From: world.GenVersion - 1, Changed: "test: nothing referenced changed",
		Migrate: func(mc *sim.MigrationContext) error {
			ran++
			mc.Meta.SimTimeS += 100
			return nil
		}}}}, store.Options{})
	e2 := sim.New(opts)
	defer e2.Close()
	c2 := client(t, e2)
	wi := c2.MustOpen(proto.OpenLoad, dir, "")
	in := parseInfo(t, wi)
	if ran != 1 || !strings.Contains(wi.InfoJSON, `"regenerated":false`) {
		t.Fatalf("step ran %d times; info %s", ran, wi.InfoJSON)
	}
	v.apply(c2)
	sameFrames(t, "chunks after a compatible migration", before, frames(c2), nil)
	e2.Close()
	e3 := newEngine(t, store.Options{})
	wi = client(t, e3).MustOpen(proto.OpenLoad, dir, "")
	if in3 := parseInfo(t, wi); in3.SimTimeS != in.SimTimeS || strings.Contains(wi.InfoJSON, `"migrated"`) {
		t.Fatalf("migration not committed: sim time %v vs %v, %s", in3.SimTimeS, in.SimTimeS, wi.InfoJSON)
	}
}

// TestGenVersion3SaveMigrates: a modified gen_version 3 save loads with
// the real registry (3 -> 4 is compatible: the settlement layer remaps
// component indices), keeps its building state (here on a component
// whose index both layouts share), reports the migration, and commits it
// at once: the next load is plain and the meta carries no pending remap.
// (The remapping itself: settlement.TestGen3DeltasRemapped; the layouts:
// settle.TestSectionsMergeToGen3.)
func TestGenVersion3SaveMigrates(t *testing.T) {
	dir := t.TempDir()
	c, v, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	cc, b, ok := firstBuilding(c)
	if !ok {
		t.Fatal("no building")
	}
	report(c, proto.Event{Kind: proto.EvComponentDamaged, Building: b.ID, Component: 1, Value: 0.25})
	c.WaitVersion(cc, 1)
	want := c.Data[cc].Buildings
	save(t, c, proto.SaveManual, "")
	closeE()
	setGenVersion(t, dir, 3)

	e2 := newEngine(t, store.Options{})
	c2 := client(t, e2)
	wi := c2.MustOpen(proto.OpenLoad, dir, "")
	var info struct {
		Migrated *struct {
			From, To    uint32
			Regenerated bool
			Changes     []string
		} `json:"migrated"`
	}
	if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil || info.Migrated == nil || info.Migrated.From != 3 ||
		info.Migrated.To != world.GenVersion || info.Migrated.Regenerated || len(info.Migrated.Changes) != 1 {
		t.Fatalf("migrated: %s (%v)", wi.InfoJSON, err)
	}
	v.apply(c2)
	got := c2.Data[cc].Buildings
	if got == nil || len(got.Buildings) != len(want.Buildings) {
		t.Fatal("buildings of the chunk missing after the migration")
	}
	for i := range want.Buildings {
		if !slices.Equal(got.Buildings[i].Components, want.Buildings[i].Components) {
			t.Fatalf("building %d components differ after the migration", i)
		}
	}
	e2.Close()
	st, err := store.Open(dir, store.Options{})
	if err != nil {
		t.Fatal(err)
	}
	meta, _, _ := st.GetMeta(metaKey)
	st.Close()
	if bytes.Contains(meta, []byte("settlement_index_gen")) || !bytes.Contains(meta, []byte(fmt.Sprintf(`"gen_version":%d`, world.GenVersion))) {
		t.Fatalf("meta after the migration: %s", meta)
	}
	e3 := newEngine(t, store.Options{})
	if wi := client(t, e3).MustOpen(proto.OpenLoad, dir, ""); strings.Contains(wi.InfoJSON, `"migrated"`) {
		t.Fatalf("migrated twice: %s", wi.InfoJSON)
	}
}
