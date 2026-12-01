package wiring

import (
	"bufio"
	"encoding/binary"
	"fmt"
	"math/rand/v2"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// The save-loop helper process: it opens the world in ULTRAREAL_SAVELOOP_DIR
// and repeats { terrain edit; move prop P to x = px + i/100; a small
// terrain edit in ~250 other chunks; print "SAVING i"; Save; print
// "SAVED i" } forever. The parent kills it while save i is in progress.
const saveLoopEnv = "ULTRAREAL_SAVELOOP_DIR"

func TestHelperSaveLoop(t *testing.T) {
	dir := os.Getenv(saveLoopEnv)
	if dir == "" {
		t.Skip("helper process for TestInterruptedSaveRecovery")
	}
	e := newEngine(t, store.Options{})
	c := client(t, e)
	in := parseInfo(t, c.MustOpen(proto.OpenCreateOrLoad, dir, suburbCfg(world.PersistPersistent)))
	v := view{x: in.Spawn[0], z: in.Spawn[2], r: 128, detail: 128}
	v.apply(c)
	pc, p, ok := firstProp(c)
	if !ok {
		t.Fatal("no prop")
	}
	ox, oz := pc.Origin()
	fmt.Printf("PROP %d %d %d\n", p.ID, pc.X, pc.Z)
	for i := 1; ; i++ {
		evs := []proto.Event{
			{Kind: proto.EvTerrainEdit, Pos: [3]float64{ox + 20, 0, oz + 20}, Radius: 2, Delta: 0.01},
			{Kind: proto.EvObjectMoved, ID: p.ID, Pos: [3]float64{ox + 10 + float64(i)/100, p.Pos[1], oz + 10}, Rot: [4]float32{0, 0, 0, 1}},
		}
		// Make every save large (a growing record in ~250 chunks), so
		// the kill can land inside the commit.
		ec := world.ChunkOf(ox+20, oz+20)
		for k := range 256 { // a small edit at the centre of every other chunk of the 1 km world
			c := world.ChunkCoord{X: int32(-8 + k%16), Z: int32(-8 + k/16)}
			if abs32(c.X-ec.X) <= 1 && abs32(c.Z-ec.Z) <= 1 {
				continue
			}
			cx, cz := c.Origin()
			evs = append(evs, proto.Event{Kind: proto.EvTerrainEdit, Pos: [3]float64{cx + 32, 0, cz + 32}, Radius: 1, Delta: 0.001})
		}
		c.Send(&proto.ReportEvents{Events: evs})
		c.Barrier() // events applied; next: flush + commit
		fmt.Printf("SAVING %d\n", i)
		c.Send(&proto.Save{Kind: proto.SaveManual})
		if r := simtest.Await[*proto.SaveResult](c); !r.OK {
			t.Fatalf("save %d: %s", i, r.Error)
		}
		fmt.Printf("SAVED %d\n", i)
	}
}

// TestInterruptedSaveRecovery kills a process that saves in a loop with
// SIGKILL at random moments (often mid-commit) and reopens its save with a
// new engine: the world must load, and must be exactly one committed save
// (terrain edits and prop pose from the same iteration, never a mix), no
// older than the last save reported as done. The store's own crash tests
// interrupt every file-system operation of a commit; this test exercises
// the same guarantee end to end through the engine and a real OS kill.
func TestInterruptedSaveRecovery(t *testing.T) {
	if testing.Short() {
		t.Skip("spawns helper processes")
	}
	dir := t.TempDir()
	rng := rand.New(rand.NewPCG(5, 6))
	lastOK := 0
	outcome := map[string]int{}
	// At least 12 rounds, and until kills landed on both sides of the
	// commit point (the kill delay range widens if every kill so far came
	// before it, e.g. on a loaded machine where saves are slow).
	maxDelay := 1500 * time.Microsecond
	before, after := 0, 0
	for round := 0; round < 12 || before == 0 || after == 0; round++ {
		if round == 40 {
			t.Fatalf("40 rounds without kills on both sides of the commit point (before %d, after %d)", before, after)
		}
		if round >= 6 && after == 0 {
			maxDelay = min(2*maxDelay, 200*time.Millisecond)
		}
		if round >= 6 && before == 0 {
			maxDelay = max(maxDelay/2, 50*time.Microsecond)
		}
		cmd := exec.Command(os.Args[0], "-test.run=^TestHelperSaveLoop$", "-test.v=false")
		cmd.Env = append(os.Environ(), saveLoopEnv+"="+dir)
		out, err := cmd.StdoutPipe()
		if err != nil {
			t.Fatal(err)
		}
		cmd.Stderr = os.Stderr
		if err := cmd.Start(); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { cmd.Process.Kill() }) // never leave a helper behind
		sc := bufio.NewScanner(out)
		var propID uint64
		var pc world.ChunkCoord
		target := 3 + rng.IntN(4)
		saved, saving := 0, 0
		for sc.Scan() {
			f := strings.Fields(sc.Text())
			switch {
			case len(f) == 4 && f[0] == "PROP":
				propID, _ = strconv.ParseUint(f[1], 10, 64)
				x, _ := strconv.Atoi(f[2])
				z, _ := strconv.Atoi(f[3])
				pc = world.ChunkCoord{X: int32(x), Z: int32(z)}
			case len(f) == 2 && f[0] == "SAVED":
				saved, _ = strconv.Atoi(f[1])
			case len(f) == 2 && f[0] == "SAVING":
				saving, _ = strconv.Atoi(f[1])
			}
			if saving >= target {
				break
			}
		}
		// Kill while save `target` (~100 dirty chunks: flush, records,
		// trailer, fsync) is in progress.
		time.Sleep(time.Duration(rng.Int64N(int64(maxDelay))))
		cmd.Process.Kill()
		cmd.Wait()
		if saving < target {
			t.Fatalf("round %d: helper stopped before save %d", round, target)
		}

		// Inspect the save: terrain edits stored for the edit chunk.
		ox, oz := pc.Origin()
		editChunk := world.ChunkOf(ox+20, oz+20)
		st, err := store.Open(dir, store.Options{})
		if err != nil {
			t.Fatalf("round %d: reopen store: %v", round, err)
		}
		rec, ok, err := st.Get(editChunk, store.KindTerrain)
		st.Close()
		if err != nil || !ok || len(rec) < 9 {
			t.Fatalf("round %d: engine record: %v %v", round, ok, err)
		}
		edits := int(binary.LittleEndian.Uint32(rec[5:]))

		// Load through the engine: the prop pose must match the edit count.
		e := newEngine(t, store.Options{})
		c := client(t, e)
		in := parseInfo(t, c.MustOpen(proto.OpenLoad, dir, ""))
		c.View(in.Spawn[0], in.Spawn[2], 128, 128, 1000)
		var px float64
		for _, p := range c.Data[pc].Props.Props {
			if p.ID == propID {
				px = p.Pos[0]
			}
		}
		e.Close()
		iter := int((px-(ox+10))*100 + 0.5)
		// Each round's helper counts iterations from 1 again; edits accumulate.
		// Consistent (edits and prop pose from one iteration) and no older
		// than the last save the helper reported as done; a slow kill may
		// let later saves finish.
		if edits != lastOK+iter || iter < target-1 || iter < saved {
			t.Fatalf("round %d: inconsistent save: %d edits, prop from iteration %d, killed during save %d (previous rounds %d edits)", round, edits, iter, target, lastOK)
		}
		if iter < target {
			before++
		} else {
			after++
		}
		switch iter {
		case target - 1:
			outcome["previous save (killed before the commit point)"]++
		case target:
			outcome["interrupted save completed"]++
		default:
			outcome["next save"]++
		}
		t.Logf("round %d: killed during save %d (last reported done: %d): save holds iteration %d", round, target, saved, iter)
		lastOK = edits
	}
	t.Logf("outcomes: %v", outcome)
}
