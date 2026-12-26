package wiring

import (
	"encoding/json"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// npcState is what the client knows about one person.
type npcState struct {
	identity proto.NpcPerson
	place    proto.NpcPlaceEntry
	npc      proto.Npc
}

// tickUntil sends Ticks of dt until n NpcBatch frames arrived since the
// call; it returns the people of the last batch with their identity and
// place as known to a client that applied every message in order.
func tickUntil(t *testing.T, c *simtest.Client, dt float64, n int, known map[uint64]*npcState) []npcState {
	t.Helper()
	start := len(c.Others)
	var last *proto.NpcBatch
	for got := 0; got < n; {
		c.Send(&proto.Tick{DT: dt})
		c.Barrier()
		for _, m := range c.Others[start:] {
			switch m := m.(type) {
			case *proto.NpcIdentity:
				for _, p := range m.People {
					known[p.ID] = &npcState{identity: p}
				}
			case *proto.NpcPlace:
				for _, pl := range m.Places {
					s := known[pl.ID]
					if s == nil {
						t.Fatalf("NpcPlace for %d before its identity", pl.ID)
					}
					s.place = pl
				}
			case *proto.NpcBatch:
				got++
				last = m
				ids := map[uint64]bool{}
				for _, n := range m.Npcs {
					s := known[n.ID]
					if s == nil || s.place.ID != n.ID {
						t.Fatalf("NpcBatch carries %d without identity / place", n.ID)
					}
					s.npc = n
					ids[n.ID] = true
				}
				for id := range known {
					if !ids[id] {
						delete(known, id) // left the active set
					}
				}
			}
		}
		start = len(c.Others)
	}
	var out []npcState
	for _, n := range last.Npcs {
		out = append(out, *known[n.ID])
	}
	return out
}

type popStats struct {
	Residents int `json:"npc_residents"`
	Active    int `json:"npc_active"`
	Cap       int `json:"npc_active_cap"`
	InRadius  int `json:"npc_in_radius"`
	Displaced int `json:"npc_displaced"`
}

func getPopStats(t *testing.T, c *simtest.Client) popStats {
	t.Helper()
	c.Send(&proto.GetStats{})
	st := simtest.Await[*proto.Stats](c)
	var ps popStats
	if err := json.Unmarshal([]byte(st.JSON), &ps); err != nil {
		t.Fatal(err)
	}
	return ps
}

// copyDir copies a save directory (taken while its engine is idle after a
// Save, so it holds exactly the committed state).
func copyDir(t *testing.T, src, dst string) {
	t.Helper()
	err := filepath.WalkDir(src, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(src, p)
		if d.IsDir() {
			return os.MkdirAll(filepath.Join(dst, rel), 0o755)
		}
		if d.Name() == "LOCK" || d.Name() == ".lock" {
			return nil
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		return os.WriteFile(filepath.Join(dst, rel), b, 0o644)
	})
	if err != nil {
		t.Fatal(err)
	}
}

// TestPopulationThroughEngine drives the production engine over the
// protocol: residents appear near the viewer (identity and place before
// the first batch), a house whose foundations are destroyed displaces its
// household (nobody is inside it any more), the displacement is saved, and
// a new engine on the saved directory resumes with the same people doing
// the same things in the same places.
func TestPopulationThroughEngine(t *testing.T) {
	dir := t.TempDir()
	e := newEngine(t, store.Options{})
	c := client(t, e)
	wi := c.MustOpen(proto.OpenCreate, dir, suburbCfg(world.PersistPersistent))
	var info struct {
		Spawn      [3]float64 `json:"spawn"`
		Population *struct {
			Residents  int      `json:"residents"`
			Households int      `json:"households"`
			MaxActive  int      `json:"max_active"`
			Activities []string `json:"activities"`
		} `json:"population"`
	}
	if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil {
		t.Fatal(err)
	}
	if info.Population == nil || info.Population.Residents == 0 || info.Population.MaxActive != 128 || len(info.Population.Activities) != 8 || info.Population.Activities[7] != "driving" {
		t.Fatalf("WorldInfo population: %+v", info.Population)
	}
	t.Logf("population: %d residents in %d households", info.Population.Residents, info.Population.Households)
	c.View(info.Spawn[0], info.Spawn[2], 192, 160, 1000)
	known := map[uint64]*npcState{}
	people := tickUntil(t, c, 0.25, 3, known)
	if len(people) == 0 {
		t.Fatal("no NPCs near the spawn")
	}
	ps := getPopStats(t, c)
	if ps.Residents != info.Population.Residents || ps.Active != len(people) || ps.Cap != 128 {
		t.Fatalf("stats %+v, batch %d", ps, len(people))
	}
	// Destroy the foundations of the first active person's home.
	home := people[0].identity.Home
	var target *proto.Building
	for _, d := range c.Data {
		if d.Buildings == nil {
			continue
		}
		for i := range d.Buildings.Buildings {
			if d.Buildings.Buildings[i].ID == home {
				target = &d.Buildings.Buildings[i]
			}
		}
	}
	if target == nil {
		t.Fatalf("home %d not streamed", home)
	}
	var evs []proto.Event
	for k, comp := range target.Components {
		if comp.Kind == 0 { // foundation
			evs = append(evs, proto.Event{Kind: proto.EvComponentDestroyed, Building: home, Component: uint32(k), Value: 1000})
		}
	}
	c.Send(&proto.ReportEvents{Events: evs})
	tickUntil(t, c, 0.25, 2, known)
	if ps := getPopStats(t, c); ps.Displaced != 1 {
		t.Fatalf("displaced households %d after destroying a home", ps.Displaced)
	}
	// One simulated minute later nobody is inside the ruin.
	c.Send(&proto.EnvControl{JSON: `{"time_scale":30}`})
	people = tickUntil(t, c, 0.25, 10, known)
	c.Send(&proto.EnvControl{JSON: `{"time_scale":1}`})
	for _, p := range people {
		if p.place.Building == home {
			t.Fatalf("person %d still inside the destroyed home: %+v", p.identity.ID, p)
		}
	}
	save(t, c, proto.SaveManual, "")
	if err := e.Close(); err != nil {
		t.Fatal(err)
	}
	// A new engine on the save keeps the household displaced.
	e2 := newEngine(t, store.Options{})
	c2 := client(t, e2)
	c2.MustOpen(proto.OpenLoad, dir, "")
	c2.View(info.Spawn[0], info.Spawn[2], 192, 160, 1000)
	people = tickUntil(t, c2, 0.25, 3, map[uint64]*npcState{})
	if ps := getPopStats(t, c2); ps.Displaced != 1 {
		t.Fatalf("displaced households after reload: %d", ps.Displaced)
	}
	for _, p := range people {
		if p.place.Building == home {
			t.Fatalf("person %d inside the destroyed home after reload", p.identity.ID)
		}
	}
}

// TestPopulationSaveReloadResume: after a save, a new engine on a copy of
// the save directory, ticked like the original, shows the same people,
// activities and places, at positions within the near tier's avoidance
// offsets (it re-enters everyone at their scheduled position).
func TestPopulationSaveReloadResume(t *testing.T) {
	dir := t.TempDir()
	e := newEngine(t, store.Options{})
	c := client(t, e)
	wi := c.MustOpen(proto.OpenCreate, dir, suburbCfg(world.PersistPersistent))
	in := parseInfo(t, wi)
	c.Send(&proto.EnvControl{JSON: `{"set_time_of_day_h":7.6}`}) // people on their way to work and school
	c.View(in.Spawn[0], in.Spawn[2], 192, 160, 1000)
	known := map[uint64]*npcState{}
	tickUntil(t, c, 0.25, 5, known)
	save(t, c, proto.SaveManual, "")
	copyDirPath := filepath.Join(t.TempDir(), "copy")
	copyDir(t, dir, copyDirPath)
	copy2 := filepath.Join(t.TempDir(), "copy2")
	copyDir(t, dir, copy2)

	orig := tickUntil(t, c, 0.25, 50, known)

	resume := func(dir string) []npcState {
		e2 := newEngine(t, store.Options{})
		c2 := client(t, e2)
		c2.MustOpen(proto.OpenLoad, dir, "")
		c2.View(in.Spawn[0], in.Spawn[2], 192, 160, 1000)
		return tickUntil(t, c2, 0.25, 50, map[uint64]*npcState{})
	}
	re, re2 := resume(copyDirPath), resume(copy2)
	if len(orig) == 0 || len(orig) != len(re) || len(re) != len(re2) {
		t.Fatalf("%d people in the original, %d and %d after reload", len(orig), len(re), len(re2))
	}
	// Two resumes of the same save are bit-identical (same people, same
	// order, same positions): resuming is deterministic.
	for k := range re {
		if re[k] != re2[k] {
			t.Fatalf("person %d differs between two resumes of one save:\n%+v\n%+v", k, re[k], re2[k])
		}
	}
	// Against the session that saved: same people, places and activities;
	// positions within 1 mm. (Near-tier avoidance offsets are not saved;
	// they relax within seconds, and 12.5 s after the save none is left
	// in this scene.)
	worst := 0.0
	walking := 0
	for k := range orig {
		a, b := orig[k], re[k]
		if a.identity != b.identity || a.place != b.place || a.npc.ID != b.npc.ID || a.npc.Activity != b.npc.Activity || a.npc.Flags&1 != b.npc.Flags&1 {
			t.Fatalf("person %d differs after reload:\n%+v\n%+v", k, a, b)
		}
		d := math.Sqrt(sq(a.npc.Pos[0]-b.npc.Pos[0]) + sq(a.npc.Pos[1]-b.npc.Pos[1]) + sq(a.npc.Pos[2]-b.npc.Pos[2]))
		worst = math.Max(worst, d)
		if a.npc.Activity == 1 {
			walking++
		}
	}
	if walking == 0 {
		t.Fatal("nobody walking: positions are not a meaningful check")
	}
	if worst > 1e-3 {
		t.Fatalf("positions differ by up to %.4f m after reload (want <= 1 mm)", worst)
	}
	t.Logf("%d people (%d walking) identical after reload; positions within %.6f m", len(orig), walking, worst)
}

func sq(x float64) float64 { return x * x }
