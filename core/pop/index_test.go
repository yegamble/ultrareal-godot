package pop

import (
	"math"
	"math/rand/v2"
	"slices"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
)

// TestIndexedSelectionMatchesBruteForce: the indexed active-set selection
// finds exactly the candidates (same people, distances, order), in-radius
// and away counts as evaluating every resident, over two simulated days of
// selections with a viewer that walks, jumps across the town and changes
// its radius, with clock jumps (index rebuilds) in between.
func TestIndexedSelectionMatchesBruteForce(t *testing.T) {
	m := newTestModel(7, testSky)
	p := New(m, nil, 64)
	r := rand.New(rand.NewPCG(7, 1))
	c := m.plan.Center()
	v := sim.ViewerState{Valid: true, Pos: [3]float64{c.X, 0, c.Z}, DetailRadiusM: 120}
	simT := simAt(m, 1, 5.5)
	steps := 1500
	if raceEnabled {
		steps = 600
	}
	emit := func(proto.Message) {}
	checked, nonEmpty := 0, 0
	for k := range steps {
		// Mostly 2 Hz selections, sometimes minutes or hours apart.
		switch {
		case k%97 == 0:
			simT += 3600 * (1 + 3*r.Float64())
		case k%13 == 0:
			simT += 60 + 600*r.Float64()
		default:
			simT += 0.5
		}
		switch {
		case k%41 == 0: // jump anywhere in (and a bit beyond) the town
			v.Pos[0] = c.X + (r.Float64()-0.5)*1100
			v.Pos[2] = c.Z + (r.Float64()-0.5)*1100
		default:
			v.Pos[0] += (r.Float64() - 0.5) * 3
			v.Pos[2] += (r.Float64() - 0.5) * 3
		}
		switch {
		case k%173 == 0: // larger than the town: linear entry scan
			v.DetailRadiusM = 3000
		case k%29 == 0:
			v.DetailRadiusM = 20 + 300*r.Float64()
		}
		if k%151 == 0 {
			p.EnvChanged() // full rebuild
		}
		ref, inR, away := p.bruteCandidates(simT, v)
		p.selectActive(simT, v)
		if !slices.Equal(ref, p.cand) || inR != p.inRadius || away != p.away {
			t.Fatalf("step %d t=%.1f viewer %.1f,%.1f r=%.0f: indexed %d cands (in %d, away %d), brute %d (in %d, away %d)",
				k, simT, v.Pos[0], v.Pos[2], v.DetailRadiusM, len(p.cand), p.inRadius, p.away, len(ref), inR, away)
		}
		checked++
		if len(ref) > 0 {
			nonEmpty++
		}
		// Run the near tier a little so active people and transitions exist.
		p.Advance(simT, 0, 0, v, emit)
	}
	// Guard that the comparison is not vacuous (many selections fall at
	// night, when people are asleep indoors and not candidates).
	if nonEmpty < checked/5 {
		t.Fatalf("only %d of %d selections had candidates", nonEmpty, checked)
	}
	t.Logf("%d selections compared, %d with candidates", checked, nonEmpty)
}

// TestPlanCacheBounded: only people around the viewer keep a cached plan.
func TestPlanCacheBounded(t *testing.T) {
	m := townModel(testSky)
	p := New(m, nil, 64)
	v := busyViewer(m, 100)
	simT := simAt(m, 1, 12)
	for range 10 {
		simT += 0.5
		p.Advance(simT, 0.5, 0.5, v, func(proto.Message) {})
	}
	n := m.census.Residents()
	if len(p.pc) == 0 || len(p.pc) > n/4 {
		t.Fatalf("%d cached plans for %d residents", len(p.pc), n)
	}
	for k, r := range p.pcRes {
		if p.pidx[r] != int32(k) {
			t.Fatalf("cache index broken at %d", k)
		}
	}
	t.Logf("%d of %d residents hold a cached plan", len(p.pc), n)
}

// TestClockJumpDoesNotTeleport: after an EnvControl clock jump (and a
// weather change), visible people walk over to their new plans: between
// consecutive 60 Hz ticks nobody who stays active moves further than a
// fast walk allows.
func TestClockJumpDoesNotTeleport(t *testing.T) {
	sky := &mutableSky{FixedSky: testSky}
	m := newTestModel(42, sky)
	p := New(m, nil, 200)
	v := busyViewer(m, 250)
	simT := simAt(m, 1, 7.6) // morning rush: many walking
	const dt = 1.0 / 60
	emit := func(proto.Message) {}
	for range 120 {
		simT += dt
		p.Advance(simT, dt, dt, v, emit)
	}
	snapshot := func() map[int32][3]float64 {
		out := map[int32][3]float64{}
		for i := range p.active {
			n := &p.active[i]
			if !n.entered {
				out[n.res] = n.pos
			}
		}
		return out
	}
	prev := snapshot()
	maxStep, worst := 0.0, int32(-1)
	ticks := 60 * 150
	if raceEnabled {
		ticks = 60 * 40
	}
	jumps := 0
	for k := range ticks {
		switch k {
		case 30: // jump the clock 3.5 h ahead (into the working day)
			sky.FixedSky.Offset += 3.5 * 3600
			p.EnvChanged()
			jumps++
		case 60 * 60: // and back 5 h (to the early morning)
			sky.FixedSky.Offset -= 5 * 3600
			p.EnvChanged()
			jumps++
		}
		simT += dt
		p.Advance(simT, dt, dt, v, emit)
		cur := snapshot()
		for res, pos := range cur {
			if q, ok := prev[res]; ok {
				d := math.Hypot(pos[0]-q[0], pos[2]-q[2])
				if d > maxStep {
					maxStep, worst = d, res
				}
			}
		}
		prev = cur
	}
	// 1.75 m/s fastest walker x 1.25 catch-up, plus lateral offset
	// relaxation, per 1/60 s tick.
	const limit = 0.1
	if maxStep > limit {
		t.Fatalf("resident %d moved %.2f m in one tick (limit %.2f)", worst, maxStep, limit)
	}
	t.Logf("%d clock jumps, largest per-tick move %.3f m", jumps, maxStep)
}

// mutableSky is a FixedSky whose calendar offset a test can jump.
type mutableSky struct{ FixedSky }

// At a crossing the direction changes by 90 degrees. Keep-right must
// follow the turn continuously in either direction at a walking pace.
func TestTurnDoesNotJumpAcrossSidewalk(t *testing.T) {
	m := &Model{
		graph:  &Graph{pos: []vec3{{0, 0, 0}, {0, 0, 5}, {5, 0, 5}}},
		census: &Census{people: []Person{{Carer: -1}}},
	}
	p := New(m, nil, 1)
	lg := leg{p: &path{nodes: []int32{0, 1, 2}, cum: []float64{0, 5, 10}}, l2: 10, total: 10}
	for _, rev := range []bool{false, true} {
		lg.rev = rev
		n := near{lat: passOffset}
		p.placeOnLeg(&n, &lg, 4, 1.5)
		for i := 1; i <= 80; i++ {
			before := n.pos
			p.placeOnLeg(&n, &lg, 4+float64(i)*1.5/60, 1.5)
			if d := n.pos.dist(before); d > 0.05 {
				t.Fatalf("sidewalk jump %.3f m in one tick (reverse %t)", d, rev)
			}
		}
	}
}
