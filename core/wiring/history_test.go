package wiring

import (
	"bytes"
	"encoding/json"
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// TestCorruptedSaveDetected: a damaged record is detected and reported in
// WorldInfo (and Stats); its chunk falls back to generated content for
// that layer and the rest of the world loads unchanged.
func TestCorruptedSaveDetected(t *testing.T) {
	dir := t.TempDir()
	raw := store.Options{Compression: store.CompressNone} // so the test can find the record bytes
	c, v, _, closeE := openAt(t, raw, proto.OpenCreate, dir, world.PersistPersistent)
	clean := frames(c)
	s := runScenario(t, c, v)
	before := frames(c)
	save(t, c, proto.SaveManual, "")
	closeE()

	// Flip one payload byte in every stored copy of the building's
	// settlement record (the building id is its first 8 payload bytes).
	var id [8]byte
	for i := range id {
		id[i] = byte(s.bld.ID >> (8 * i))
	}
	hits := 0
	files, _ := filepath.Glob(filepath.Join(dir, "save", "data", "*.dat"))
	for _, f := range files {
		b, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		for off := 0; ; {
			i := bytes.Index(b[off:], id[:])
			if i < 0 {
				break
			}
			b[off+i+8+5] ^= 0x40 // inside the first component record
			off += i + 8
			hits++
		}
		if err := os.WriteFile(f, b, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if hits == 0 {
		t.Fatal("building record not found in the save")
	}

	e := newEngine(t, raw)
	c2 := client(t, e)
	in := parseInfo(t, c2.MustOpen(proto.OpenLoad, dir, ""))
	found := false
	for _, cr := range in.Corrupt {
		if cr.CX == s.bldChunk.X && cr.CZ == s.bldChunk.Z && cr.Layer == "settlement" {
			found = true
		}
	}
	if !found {
		t.Fatalf("corruption not reported: %+v", in.Corrupt)
	}
	if st := e.Stats(); st.CorruptRecords == 0 {
		t.Fatal("stats corrupt_records = 0")
	}
	v.apply(c2)
	got := frames(c2)
	// The building chunk shows the generated building again; every other
	// chunk is exactly as saved.
	b := buildingIn(c2.Data[s.bldChunk], s.bld.ID)
	for i, cp := range b.Components {
		if cp.State != 0 || cp.Health != 1 {
			t.Fatalf("corrupt chunk: component %d not back to generated: %+v", i, cp)
		}
	}
	if c2.Data[s.bldChunk].Debris != nil {
		t.Fatal("corrupt chunk still has debris")
	}
	_ = clean
	rest := map[world.ChunkCoord]bool{}
	for k := range before {
		if k != s.bldChunk {
			rest[k] = true
		}
	}
	sameFrames(t, "rest of the world", before, got, rest)
}

// TestSnapshotRestoreAndCloneThroughProtocol: historical worlds take named
// snapshots (Save kind 2), list, restore (the open world reloads in place
// and re-streams) and clone them through SnapshotOp.
func TestSnapshotRestoreAndCloneThroughProtocol(t *testing.T) {
	dir := t.TempDir()
	c, v, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistHistorical)
	defer closeE()
	pc, p, _ := firstProp(c)
	ox, oz := pc.Origin()
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvObjectMoved, ID: p.ID, Pos: [3]float64{ox + 5, p.Pos[1], oz + 5}, Rot: [4]float32{0, 0, 0, 1}}}})
	c.Settle()
	stateA := frames(c)
	save(t, c, proto.SaveSnapshot, "before-demolition")

	runScenario(t, c, v) // state B
	stateB := frames(c)
	save(t, c, proto.SaveManual, "")

	c.Send(&proto.SnapshotOp{Op: proto.SnapshotList})
	r := simtest.Await[*proto.SnapshotResult](c)
	if !r.OK || !strings.Contains(r.JSON, `"before-demolition"`) {
		t.Fatalf("list: %+v", r)
	}
	c.Send(&proto.SnapshotOp{Op: proto.SnapshotRestore, NameOrDir: "before-demolition"})
	if r := simtest.Await[*proto.SnapshotResult](c); !r.OK {
		t.Fatalf("restore: %+v", r)
	}
	c.Settle()
	sameFrames(t, "restored snapshot", stateA, frames(c), nil)

	clone := filepath.Join(t.TempDir(), "clone")
	c.Send(&proto.SnapshotOp{Op: proto.SnapshotClone, NameOrDir: clone})
	if r := simtest.Await[*proto.SnapshotResult](c); !r.OK {
		t.Fatalf("clone: %+v", r)
	}
	e2 := newEngine(t, store.Options{})
	c2 := client(t, e2)
	c2.MustOpen(proto.OpenLoad, clone, "")
	v.apply(c2)
	sameFrames(t, "clone", stateA, frames(c2), nil)

	// The timeline goes on from the snapshot; B is gone from the save, but
	// replaying it is possible from the event log (checked below).
	if bytes.Equal(stateA[world.ChunkOf(v.x, v.z)], stateB[world.ChunkOf(v.x, v.z)]) {
		t.Fatal("states A and B should differ around the spawn")
	}
}

// TestHistoricalEventLog: historical worlds append every applied event
// (same bytes as in ReportEvents) with its sim time to the store's log;
// persistent worlds do not, and refuse named snapshots.
func TestHistoricalEventLog(t *testing.T) {
	for _, mode := range []world.PersistenceMode{world.PersistPersistent, world.PersistHistorical} {
		dir := t.TempDir()
		c, _, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, mode)
		_, p, _ := firstProp(c)
		c.Send(&proto.Tick{DT: 2.5})
		ev := proto.Event{Kind: proto.EvObjectMoved, ID: p.ID, Pos: [3]float64{p.Pos[0] + 1, p.Pos[1], p.Pos[2]}, Rot: [4]float32{0, 0, 0, 1}}
		c.Send(&proto.ReportEvents{Events: []proto.Event{ev, {Kind: proto.EvObjectRemoved, ID: 12345}}}) // second is invalid
		c.Send(&proto.Save{Kind: proto.SaveSnapshot, Name: "s1"})
		sr := simtest.Await[*proto.SaveResult](c)
		if mode == world.PersistPersistent {
			if sr.OK || !strings.Contains(sr.Error, "historical") {
				t.Fatalf("snapshot in persistent mode: %+v", sr)
			}
			save(t, c, proto.SaveManual, "")
		} else if !sr.OK {
			t.Fatalf("snapshot: %+v", sr)
		}
		closeE()
		st, err := store.Open(dir, store.Options{})
		if err != nil {
			t.Fatal(err)
		}
		var evs []store.Event
		for e, err := range st.Events(math.Inf(-1), math.Inf(1)) {
			if err != nil {
				t.Fatal(err)
			}
			evs = append(evs, e)
		}
		st.Close()
		if mode == world.PersistPersistent {
			if len(evs) != 0 {
				t.Fatalf("persistent world logged %d events", len(evs))
			}
			continue
		}
		if len(evs) != 1 || evs[0].SimTime != 2.5 || !bytes.Equal(evs[0].Payload, ev.AppendTo(nil)) {
			t.Fatalf("event log %+v", evs)
		}
	}
}

// TestAutosave: Tick drives autosaves of persistent worlds with unsaved
// changes; the result is pushed as SaveResult with req 0.
func TestAutosave(t *testing.T) {
	dir := t.TempDir()
	opts := Options(sim.Options{TerrainOptions: testTerrain, Workers: 2, AutosaveInterval: time.Second}, store.Options{})
	e := sim.New(opts)
	defer e.Close()
	c := client(t, e)
	in := parseInfo(t, c.MustOpen(proto.OpenCreate, dir, suburbCfg(world.PersistPersistent)))
	c.Send(&proto.Tick{DT: 2}) // nothing changed yet: no autosave
	c.Barrier()
	if e.Stats().Autosaves != 0 {
		t.Fatal("autosave without changes")
	}
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvTerrainEdit, Pos: [3]float64{in.Spawn[0], 0, in.Spawn[2]}, Radius: 3, Delta: 1}}})
	c.Send(&proto.Tick{DT: 0.6})
	c.Send(&proto.Tick{DT: 0.6})
	var got *proto.SaveResult
	c.Pump("autosave", func() bool {
		for _, m := range c.Others {
			if r, ok := m.(*proto.SaveResult); ok {
				got = r
			}
		}
		return got != nil
	})
	if !got.OK || got.BytesWritten == 0 || e.Stats().Autosaves != 1 {
		t.Fatalf("autosave %+v stats %+v", got, e.Stats().Autosaves)
	}
	var sr struct {
		Saves int64 `json:"saves"`
	}
	c.Send(&proto.GetStats{})
	js := simtest.Await[*proto.Stats](c)
	if err := json.Unmarshal([]byte(js.JSON), &sr); err != nil || sr.Saves < 1 {
		t.Fatalf("stats saves %d (%v)", sr.Saves, err)
	}
}
