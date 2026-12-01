package wiring

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"ultrareal/core/proto"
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

// TestGenVersionMismatchRejected: loading a world created by another
// generation version fails with a clear error and leaves the save alone.
func TestGenVersionMismatchRejected(t *testing.T) {
	dir := t.TempDir()
	e := newEngine(t, store.Options{})
	client(t, e).MustOpen(proto.OpenCreate, dir, suburbCfg(world.PersistPersistent))
	if err := e.Close(); err != nil {
		t.Fatal(err)
	}
	st, err := store.Open(dir, store.Options{})
	if err != nil {
		t.Fatal(err)
	}
	meta, _, _ := st.GetMeta(metaKey)
	meta = bytes.ReplaceAll(meta, []byte(fmt.Sprintf(`"gen_version":%d`, world.GenVersion)), []byte(`"gen_version":1`))
	if err := st.PutMeta(metaKey, meta); err != nil {
		t.Fatal(err)
	}
	if _, err := st.Commit(); err != nil {
		t.Fatal(err)
	}
	st.Close()
	e2 := newEngine(t, store.Options{})
	wi := client(t, e2).Open(proto.OpenLoad, dir, "")
	if wi.OK || !strings.Contains(wi.Error, "gen_version 1") || !strings.Contains(wi.Error, fmt.Sprintf("version %d", world.GenVersion)) {
		t.Fatalf("load of a gen_version 1 world: %+v", wi)
	}
}
