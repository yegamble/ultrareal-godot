package wiring

import (
	"bufio"
	"encoding/json"
	"fmt"
	"math"
	"math/rand/v2"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// The persistence soak (TestPersistenceSoak) runs many cycles of: a helper
// process opens the persistent suburb in a directory, streams around the
// spawn, applies a deterministic random stream of modifications (terrain
// edits, building damage / destruction / debris / doors, vegetation,
// spawned and moved props, large multi-chunk edit bursts), saves manually
// and autosaves, and reports every save the core acknowledged; the parent
// kills it with SIGKILL at a random moment (mid-save or between saves).
// After each kill the save is reopened by a fresh engine and must load
// without corruption, hold exactly the state of one save that is no older
// than the last acknowledged one, and stream chunks byte-identical (apart
// from the version field) to a reference engine that applied the same
// modifications live. The next cycle continues on that save.

const (
	psoakDirEnv   = "ULTRAREAL_PSOAK_DIR"
	psoakCycleEnv = "ULTRAREAL_PSOAK_CYCLE"
	// ULTRAREAL_PERSIST_SOAK: number of cycles ("40") or a duration ("15m");
	// unset runs the short CI version.
	psoakEnv = "ULTRAREAL_PERSIST_SOAK"
)

// soakTargets are the generated things the modifications pick from, read
// once from the world (identical in the helper and the reference).
type soakTargets struct {
	Spawn     [3]float64         `json:"spawn"`
	Counter   uint64             `json:"counter"` // prop moved every step: its position encodes (cycle, step)
	CounterC  world.ChunkCoord   `json:"counter_chunk"`
	CounterY  float64            `json:"counter_y"`
	Buildings []soakBuilding     `json:"buildings"`
	Veg       []world.ChunkCoord `json:"veg"`
	VegN      map[string]int     `json:"veg_n"`
	Props     []uint64           `json:"props"`
	Chunks    []world.ChunkCoord `json:"chunks"` // in view
}

type soakBuilding struct {
	ID    uint64   `json:"id"`
	N     uint32   `json:"n"`     // components at detail 1
	Doors []uint32 `json:"doors"` // door components
	At    [3]float64
}

var psoakView = view{r: 128, detail: 64}

func readTargets(t testing.TB, c *simtest.Client, spawn [3]float64) soakTargets {
	tg := soakTargets{Spawn: spawn, VegN: map[string]int{}}
	keys := sortedKeys(c.Data)
	tg.Chunks = keys
	for _, k := range keys {
		d := c.Data[k]
		if d.Buildings != nil && d.Detail == 1 {
			for _, b := range d.Buildings.Buildings {
				sb := soakBuilding{ID: b.ID, N: uint32(len(b.Components)), At: b.Origin}
				for i, cp := range b.Components {
					if cp.Kind == 7 {
						sb.Doors = append(sb.Doors, uint32(i))
					}
				}
				tg.Buildings = append(tg.Buildings, sb)
			}
		}
		if d.Vegetation != nil && d.LOD == 0 && len(d.Vegetation.Plants) > 0 {
			tg.Veg = append(tg.Veg, k)
			tg.VegN[fmt.Sprint(k.X, k.Z)] = len(d.Vegetation.Plants)
		}
		if d.Props != nil {
			for _, p := range d.Props.Props {
				if p.ID&uint64(world.RuntimeIDBit) == 0 && p.Flags == 0 {
					tg.Props = append(tg.Props, p.ID)
				}
			}
		}
	}
	slices.Sort(tg.Props)
	pc, p, ok := firstProp(c)
	if !ok || len(tg.Buildings) < 3 || len(tg.Veg) == 0 || len(tg.Props) < 4 {
		t.Fatalf("world too empty for the soak: %d buildings, %d vegetation chunks, %d props", len(tg.Buildings), len(tg.Veg), len(tg.Props))
	}
	tg.Counter, tg.CounterC, tg.CounterY = p.ID, pc, p.Pos[1]
	tg.Props = slices.DeleteFunc(tg.Props, func(id uint64) bool { return id == p.ID })
	return tg
}

// counterPos encodes (cycle, step) in the counter prop's position.
func (tg *soakTargets) counterPos(cycle, step int) [3]float64 {
	ox, oz := tg.CounterC.Origin()
	return [3]float64{ox + 8 + float64(step)/100, tg.CounterY, oz + 8 + float64(cycle%40)/10}
}

// decodeCounter returns the (cycle mod 40, step) a counter position encodes.
func (tg *soakTargets) decodeCounter(p [3]float64) (cyc, step int) {
	ox, oz := tg.CounterC.Origin()
	return int((p[2]-(oz+8))*10 + 0.5), int((p[0]-(ox+8))*100 + 0.5)
}

// soakOps returns the events of one step: a pure function of (targets,
// cycle, step).
func soakOps(tg *soakTargets, cycle, step int) []proto.Event {
	r := rand.New(rand.NewPCG(uint64(cycle), uint64(step)))
	evs := []proto.Event{{Kind: proto.EvObjectMoved, ID: tg.Counter, Pos: tg.counterPos(cycle, step), Rot: [4]float32{0, 0, 0, 1}}}
	for range 3 {
		evs = append(evs, proto.Event{Kind: proto.EvTerrainEdit, Radius: float32(1 + 2*r.Float64()), Delta: float32(0.3*r.Float64() - 0.15),
			Pos: [3]float64{tg.Spawn[0] + 240*r.Float64() - 120, 0, tg.Spawn[2] + 240*r.Float64() - 120}})
	}
	b := tg.Buildings[r.IntN(len(tg.Buildings))]
	comp := uint32(r.IntN(int(b.N)))
	switch x := r.IntN(10); {
	case x < 5:
		evs = append(evs, proto.Event{Kind: proto.EvComponentDamaged, Building: b.ID, Component: comp, Value: float32(0.1 + 0.4*r.Float64())})
	case x < 7:
		evs = append(evs, proto.Event{Kind: proto.EvComponentDestroyed, Building: b.ID, Component: comp, Value: 500})
	case x < 8:
		evs = append(evs, proto.Event{Kind: proto.EvDebrisSettled, Building: b.ID, Component: comp,
			Pos: [3]float64{b.At[0] + 4*r.Float64(), b.At[1] + 0.2, b.At[2] + 4*r.Float64()}, Rot: [4]float32{0, 0.6, 0, 0.8}})
	default:
		if len(b.Doors) > 0 {
			evs = append(evs, proto.Event{Kind: proto.EvDoorState, Building: b.ID, Component: b.Doors[r.IntN(len(b.Doors))], Open: uint8(r.IntN(2))})
		}
	}
	vc := tg.Veg[r.IntN(len(tg.Veg))]
	evs = append(evs, proto.Event{Kind: proto.EvVegetationDestroyed, Chunk: [2]int32{vc.X, vc.Z}, Index: uint32(r.IntN(tg.VegN[fmt.Sprint(vc.X, vc.Z)]))})
	if r.IntN(3) == 0 { // pick up (remove) a generated prop
		id := tg.Props[r.IntN(len(tg.Props))]
		evs = append(evs, proto.Event{Kind: proto.EvObjectRemoved, ID: id})
	}
	if r.IntN(4) == 0 { // a player-placed object (the core allocates its id)
		evs = append(evs, proto.Event{Kind: proto.EvObjectSpawned, ObjKind: 1, Rot: [4]float32{0, 0, 0, 1},
			Pos: [3]float64{tg.Spawn[0] + 60*r.Float64() - 30, tg.Spawn[1] + 1, tg.Spawn[2] + 60*r.Float64() - 30}})
	}
	if step%3 == 0 { // a burst over ~100 chunks makes the manual save of this step long (a kill can land in it)
		for k := range 100 {
			c := world.ChunkCoord{X: int32(-7 + k%15), Z: int32(-7 + k/15)}
			cx, cz := c.Origin()
			evs = append(evs, proto.Event{Kind: proto.EvTerrainEdit, Pos: [3]float64{cx + 32, 0, cz + 32}, Radius: 1, Delta: 0.002})
		}
	}
	return evs
}

// TestHelperPersistSoak is the helper process of TestPersistenceSoak.
// Output lines: READY, STEP k (step k's events applied), SAVING k (manual
// save requested after step k), ACK k (a save covering steps 1..k was
// acknowledged: a SaveResult OK, manual or autosave).
func TestHelperPersistSoak(t *testing.T) {
	dir := os.Getenv(psoakDirEnv)
	if dir == "" {
		t.Skip("helper process for TestPersistenceSoak")
	}
	cycle, _ := strconv.Atoi(os.Getenv(psoakCycleEnv))
	var tg soakTargets
	b, err := os.ReadFile(filepath.Join(dir, "..", "targets.json"))
	if err != nil || json.Unmarshal(b, &tg) != nil {
		t.Fatalf("targets: %v", err)
	}
	opts := Options(sim.Options{TerrainOptions: testTerrain, Workers: 3, AutosaveInterval: 500 * time.Millisecond}, store.Options{})
	e := sim.New(opts)
	defer e.Close()
	c := client(t, e)
	c.MustOpen(proto.OpenCreateOrLoad, dir, suburbCfg(world.PersistPersistent))
	v := psoakView
	v.x, v.z = tg.Spawn[0], tg.Spawn[2]
	v.apply(c)
	fmt.Println("READY")
	seen := 0
	acks := func(step int, kind string) {
		for _, m := range c.Others[seen:] {
			if r, ok := m.(*proto.SaveResult); ok {
				if !r.OK {
					t.Fatalf("save failed: %s", r.Error)
				}
				fmt.Printf("ACK %d\n", step)
				fmt.Printf("%s %d\n", kind, step) // MANUAL / AUTOSAVE (statistics)
			}
		}
		seen = len(c.Others)
	}
	for step := 1; ; step++ {
		c.Send(&proto.ReportEvents{Events: soakOps(&tg, cycle, step)})
		// Stream: the viewer drifts around the spawn (chunks enter and leave).
		a := float64(step) * 0.7
		c.Send(&proto.SetViewer{Pos: [3]float64{v.x + 40*math.Cos(a), 0, v.z + 40*math.Sin(a)}, LoadRadiusM: float32(v.r), DetailRadius: float32(v.detail)})
		c.Barrier()
		// An autosave's SaveResult is delivered after every frame queued
		// before it (protocol 2), so it can arrive after the Tick's barrier:
		// here, during the next step. It covers steps 1..step-1 (the Tick was
		// handled before this step's events). After a manual save (awaited)
		// nothing may arrive.
		if (step-1)%3 == 0 {
			acks(step-1, "UNEXPECTED")
		} else {
			acks(step-1, "AUTOSAVE")
		}
		fmt.Printf("STEP %d\n", step)
		if step%3 == 0 {
			fmt.Printf("SAVING %d\n", step)
			c.Send(&proto.Save{Kind: proto.SaveManual})
			simtest.Await[*proto.SaveResult](c)
		} else {
			c.Send(&proto.Tick{DT: 0.3}) // autosave (0.5 s of tick dt) on the second tick after a save
			c.Barrier()
		}
		if step%3 == 0 {
			acks(step, "MANUAL")
		} else {
			acks(step, "AUTOSAVE")
		}
	}
}

func psoakPlan(t *testing.T) (cycles int, until time.Duration) {
	s := os.Getenv(psoakEnv)
	switch {
	case s == "":
		if raceEnabled {
			return 3, 0
		}
		return 6, 0
	default:
		if n, err := strconv.Atoi(s); err == nil && n > 0 {
			return n, 0
		}
		if d, err := time.ParseDuration(s); err == nil && d > 0 {
			return 1 << 30, d
		}
	}
	t.Fatalf("%s=%q: want a cycle count or a duration", psoakEnv, s)
	return 0, 0
}

// TestPersistenceSoak: see the comment at the top of this file.
func TestPersistenceSoak(t *testing.T) {
	if testing.Short() {
		t.Skip("spawns helper processes")
	}
	cycles, until := psoakPlan(t)
	root := t.TempDir()
	dir := filepath.Join(root, "world")

	// Reference engine (in memory): the same modifications applied live.
	ref := newEngine(t, store.Options{})
	rc := client(t, ref)
	in := parseInfo(t, rc.MustOpen(proto.OpenCreate, "", suburbCfg(world.PersistDisabled)))
	v := psoakView
	v.x, v.z = in.Spawn[0], in.Spawn[2]
	v.apply(rc)
	tg := readTargets(t, rc, in.Spawn)
	tb, _ := json.Marshal(tg)
	if err := os.WriteFile(filepath.Join(root, "targets.json"), tb, 0o644); err != nil {
		t.Fatal(err)
	}

	rng := rand.New(rand.NewPCG(11, 12))
	start := time.Now()
	stats := map[string]int{}
	maxDelay := 3 * time.Millisecond
	for cycle := 1; cycle <= cycles && (until == 0 || time.Since(start) < until); cycle++ {
		cmd := exec.Command(os.Args[0], "-test.run=^TestHelperPersistSoak$", "-test.v=false")
		cmd.Env = append(os.Environ(), psoakDirEnv+"="+dir, psoakCycleEnv+"="+strconv.Itoa(cycle))
		out, err := cmd.StdoutPipe()
		if err != nil {
			t.Fatal(err)
		}
		cmd.Stderr = os.Stderr
		if err := cmd.Start(); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { cmd.Process.Kill() })
		target := 2 + rng.IntN(8)
		midSave := rng.IntN(10) < 7 // otherwise between saves
		if midSave && target%3 != 0 {
			target += 3 - target%3 // a manual save step
		}
		// Every line the helper printed before it died counts (read to EOF):
		// an ACK it printed is a save its client saw acknowledged.
		trigger := make(chan struct{})
		var lastAck, lastStep int
		kinds := map[string]int{}
		done := make(chan struct{})
		go func() {
			defer close(done)
			fired := false
			sc := bufio.NewScanner(out)
			for sc.Scan() {
				f := strings.Fields(sc.Text())
				if len(f) != 2 {
					continue
				}
				n, _ := strconv.Atoi(f[1])
				switch f[0] {
				case "ACK":
					lastAck = max(lastAck, n)
				case "STEP":
					lastStep = n
				case "MANUAL", "AUTOSAVE", "UNEXPECTED":
					kinds[f[0]]++
				}
				if !fired && (midSave && f[0] == "SAVING" || !midSave && f[0] == "STEP") && n >= target {
					fired = true
					close(trigger)
				}
			}
			if !fired {
				close(trigger)
			}
		}()
		<-trigger
		time.Sleep(time.Duration(rng.Int64N(int64(maxDelay))))
		cmd.Process.Kill()
		cmd.Wait()
		<-done
		if kinds["UNEXPECTED"] > 0 {
			t.Fatalf("cycle %d: a save result arrived outside Save / Tick", cycle)
		}
		stats["manual saves acknowledged"] += kinds["MANUAL"]
		stats["autosaves acknowledged"] += kinds["AUTOSAVE"]
		if lastStep < target {
			t.Fatalf("cycle %d: helper stopped at step %d before %d", cycle, lastStep, target)
		}

		// Reopen: no corruption, one consistent save no older than the last ack.
		e := newEngine(t, store.Options{})
		c := client(t, e)
		wi := c.MustOpen(proto.OpenLoad, dir, "")
		var info struct {
			Corrupt  []json.RawMessage `json:"corrupt"`
			Recovery json.RawMessage   `json:"recovery"`
		}
		if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil || len(info.Corrupt) > 0 {
			t.Fatalf("cycle %d: load reports corruption: %s", cycle, wi.InfoJSON)
		}
		v.apply(c)
		got := -1
		for _, p := range c.Data[tg.CounterC].Props.Props {
			if p.ID == tg.Counter {
				cyc, step := tg.decodeCounter(p.Pos)
				switch {
				case cyc == cycle%40:
					got = step
				case cycle > 1 && cyc == (cycle-1)%40:
					got = 0 // nothing of this cycle reached the save
				}
			}
		}
		if got < 0 {
			t.Fatalf("cycle %d: counter prop not found or from another cycle", cycle)
		}
		if got < lastAck || got > lastStep {
			t.Fatalf("cycle %d: save holds step %d; last acknowledged %d, last applied %d (killed %s at step %d)",
				cycle, got, lastAck, lastStep, map[bool]string{true: "mid-save", false: "between saves"}[midSave], target)
		}
		switch {
		case got == lastAck:
			stats["save = last acknowledged"]++
		default:
			stats["save newer than the last acknowledgement (completed while being killed)"]++
		}
		if midSave {
			stats["killed mid-save"]++
		} else {
			stats["killed between saves"]++
		}
		if len(info.Recovery) > 0 && string(info.Recovery) != "null" {
			stats["store recovery on open"]++
		}

		// The reference applies the same steps; every chunk in view must match.
		for step := 1; step <= got; step++ {
			rc.Send(&proto.ReportEvents{Events: soakOps(&tg, cycle, step)})
		}
		rc.Settle()
		v.apply(rc)
		want, have := map[world.ChunkCoord][]byte{}, map[world.ChunkCoord][]byte{}
		for k, f := range rc.Chunks {
			want[k] = frameNoVersion(f)
		}
		for k, f := range c.Chunks {
			have[k] = frameNoVersion(f)
		}
		sameFrames(t, fmt.Sprintf("cycle %d (step %d)", cycle, got), want, have, nil)
		if t.Failed() {
			t.FailNow()
		}
		if err := e.Close(); err != nil {
			t.Fatalf("cycle %d: close: %v", cycle, err)
		}
		t.Logf("cycle %d: killed %s at step %d (last ack %d): save holds step %d", cycle,
			map[bool]string{true: "mid-save", false: "between saves"}[midSave], target, lastAck, got)
	}
	t.Logf("%v", stats)
}
