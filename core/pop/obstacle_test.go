package pop

import (
	"math"
	"slices"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
)

// obstacleScene finds active outdoor walkers of the seed-1234 morning scene
// whose plan keeps them walking outdoors on the same walk for the next
// lead+8 s, and returns, per walker, a point on its plan lead seconds
// ahead (on the walkway centre line, well inside the outdoor part).
func obstacleScene(t *testing.T, lead float64) (t0 float64, v sim.ViewerState, picks map[int][3]float64) {
	t.Helper()
	m := newTestModel(1234, testSky)
	p := New(m, nil, 200)
	v = busyViewer(m, 400)
	t0 = simAt(m, 1, 7.6)
	p.Advance(t0, 0, 0.25, v, func(proto.Message) {})
	picks = map[int][3]float64{}
	p.Active(func(res int, _ [3]float64, _ float64, act Activity, far State) {
		if act != ActWalking || far.Building >= 0 || far.Seg < 0 {
			return
		}
		a, err1 := m.StateAt(res, t0+lead)
		b, err2 := m.StateAt(res, t0+lead+8)
		if err1 != nil || err2 != nil || a.Seg != far.Seg || b.Seg != far.Seg || a.Day != far.Day ||
			a.Building >= 0 || b.Building >= 0 || a.S < 6 || a.Len-a.S < 6 {
			return
		}
		picks[res] = a.Pos
	})
	if len(picks) == 0 {
		t.Skip("no suitable outdoor walker in the scene")
	}
	return t0, v, picks
}

// runObstacle steps a fresh population of the scene for dur seconds at
// 30 Hz with the given obstacle (none if r <= 0) and returns the closest
// horizontal distance of resident res to the obstacle point, how far past
// it (along its approach direction) the resident ended, the batches, and
// the most people waiting in one tick.
func runObstacle(t *testing.T, t0 float64, v sim.ViewerState, res int, at [3]float64, r, dy, dur float64) (closest, past float64, rec recorder, waited int) {
	t.Helper()
	m := newTestModel(1234, testSky)
	p := New(m, nil, 200)
	if r > 0 {
		v.Obstacles = []proto.Obstacle{{Kind: proto.ObstaclePlayer, Pos: [3]float64{at[0], at[1] + dy, at[2]}, RadiusM: float32(r), HeightM: 1.8}}
	}
	simT := t0
	p.Advance(simT, 0, 0.25, v, rec.emit)
	var start [3]float64
	p.Active(func(i int, pos [3]float64, _ float64, _ Activity, _ State) {
		if i == res {
			start = pos
		}
	})
	dir := [2]float64{at[0] - start[0], at[2] - start[2]}
	if l := math.Hypot(dir[0], dir[1]); l > 0 {
		dir = [2]float64{dir[0] / l, dir[1] / l}
	}
	closest = math.Inf(1)
	for range int(dur * 30) {
		simT += 1.0 / 30
		p.Advance(simT, 1.0/30, 1.0/30, v, rec.emit)
		waited = max(waited, p.Stats().Waiting)
		found := false
		p.Active(func(i int, pos [3]float64, _ float64, _ Activity, _ State) {
			if i != res {
				return
			}
			found = true
			closest = math.Min(closest, math.Hypot(pos[0]-at[0], pos[2]-at[2]))
			past = (pos[0]-at[0])*dir[0] + (pos[2]-at[2])*dir[1]
		})
		if !found {
			t.Fatalf("resident %d left the active set", res)
		}
	}
	return closest, past, rec, waited
}

// TestResidentsWalkAroundThePlayer: a player standing on a resident's
// walkway (on the centre line of its plan, 4 s ahead) is never touched:
// the resident steps around it with clearance and continues; without the
// obstacle the same resident walks straight through that point; an
// obstacle 3 m above (flying player) is ignored.
func TestResidentsWalkAroundThePlayer(t *testing.T) {
	t0, v, picks := obstacleScene(t, 4)
	const r = 0.35
	n, detoured := 0, 0
	for _, res := range sortedRes(picks) {
		at := picks[res]
		free, _, _, _ := runObstacle(t, t0, v, res, at, 0, 0, 10)
		if free > 0.3 {
			continue // its rendered path does not cross the point (keeps right past it)
		}
		n++
		closest, past, _, _ := runObstacle(t, t0, v, res, at, r, 0, 10)
		if closest < r+bodyRadius {
			t.Fatalf("resident %d came within %.2f m of the player (touching below %.2f)", res, closest, r+bodyRadius)
		}
		if past < 1 {
			t.Fatalf("resident %d did not get past the player (%.2f m past after 10 s)", res, past)
		}
		detoured++
		flying, _, _, _ := runObstacle(t, t0, v, res, at, r, 3, 10)
		if flying > 0.3 {
			t.Fatalf("resident %d reacted to an obstacle 3 m above the walkway (closest %.2f m)", res, flying)
		}
		t.Logf("resident %d: free %.2f m, with player %.2f m (past %.1f m)", res, free, closest, past)
		if n >= 4 {
			break
		}
	}
	if n == 0 {
		t.Skip("no walker passes through its plan point")
	}
	if detoured != n {
		t.Fatalf("%d of %d residents stepped around", detoured, n)
	}
}

// TestResidentsWaitForABlockingBody: a body too wide to pass on the
// walkway (1.5 m radius) makes the resident stop short of it (reported
// idle, speed 0) instead of walking into it.
func TestResidentsWaitForABlockingBody(t *testing.T) {
	t0, v, picks := obstacleScene(t, 4)
	const r = 1.5
	tested := 0
	for _, res := range sortedRes(picks) {
		if tested == 3 {
			break
		}
		tested++
		at := picks[res]
		closest, _, rec, waited := runObstacle(t, t0, v, res, at, r, 0, 5)
		if closest < r+bodyRadius {
			t.Fatalf("resident %d came within %.2f m of a %.1f m body", res, closest, r)
		}
		if waited == 0 {
			t.Fatalf("resident %d never waited", res)
		}
		if lim := r + bodyRadius + obstacleGap + stopGap + 0.2; closest > lim {
			t.Fatalf("resident %d stopped %.2f m from the body centre, more than %.2f m (too early)", res, closest, lim)
		}
		id := uint64(testModel(t, 1234).census.people[res].ID)
		last, seen := rec.last(), false
		for _, np := range last.Npcs {
			seen = seen || np.ID == id
			if np.ID == id && (np.Speed != 0 || np.Activity != uint8(ActIdle)) {
				t.Fatalf("waiting resident reported speed %.2f activity %d", np.Speed, np.Activity)
			}
		}
		if !seen {
			t.Fatalf("resident %d missing from the last batch", res)
		}
		t.Logf("resident %d waited %.2f m from the body centre", res, closest)
	}
}

// sortedRes returns the keys of m in increasing order.
func sortedRes(m map[int][3]float64) []int {
	ks := make([]int, 0, len(m))
	for k := range m {
		ks = append(ks, k)
	}
	slices.Sort(ks)
	return ks
}

// TestObstacleAvoidanceDeterministic: the same obstacle sequence gives
// bit-identical batches.
func TestObstacleAvoidanceDeterministic(t *testing.T) {
	t0, v, picks := obstacleScene(t, 4)
	res := sortedRes(picks)[0]
	_, _, a, _ := runObstacle(t, t0, v, res, picks[res], 0.4, 0, 6)
	_, _, b, _ := runObstacle(t, t0, v, res, picks[res], 0.4, 0, 6)
	if len(a.bats) != len(b.bats) {
		t.Fatalf("%d vs %d batches", len(a.bats), len(b.bats))
	}
	for i := range a.bats {
		x, y := a.bats[i].Npcs, b.bats[i].Npcs
		if len(x) != len(y) {
			t.Fatalf("batch %d: %d vs %d people", i, len(x), len(y))
		}
		for j := range x {
			if x[j] != y[j] {
				t.Fatalf("batch %d person %d: %+v vs %+v", i, j, x[j], y[j])
			}
		}
	}
}
