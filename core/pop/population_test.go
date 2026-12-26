package pop

import (
	"math"
	"runtime"
	"slices"
	"sync"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/world"
)

// fakeStructures is a StructureSource with settable integrities.
type fakeStructures struct {
	mu  sync.Mutex
	ver uint64
	val map[world.EntityID]float64
}

func (f *fakeStructures) StructureVersion() uint64 {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.ver
}

func (f *fakeStructures) BuildingIntegrity(id world.EntityID) float64 {
	f.mu.Lock()
	defer f.mu.Unlock()
	if v, ok := f.val[id]; ok {
		return v
	}
	return 1
}

func (f *fakeStructures) set(id world.EntityID, v float64) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.val == nil {
		f.val = map[world.EntityID]float64{}
	}
	f.val[id] = v
	f.ver++
}

// recorder collects pushed messages (copies).
type recorder struct {
	ids    []proto.NpcIdentity
	places []proto.NpcPlace
	bats   []proto.NpcBatch
	order  []proto.Type
}

func (r *recorder) emit(m proto.Message) {
	r.order = append(r.order, m.MsgType())
	switch m := m.(type) {
	case *proto.NpcIdentity:
		r.ids = append(r.ids, proto.NpcIdentity{People: slices.Clone(m.People)})
	case *proto.NpcPlace:
		r.places = append(r.places, proto.NpcPlace{Places: slices.Clone(m.Places)})
	case *proto.NpcBatch:
		r.bats = append(r.bats, proto.NpcBatch{Npcs: slices.Clone(m.Npcs)})
	}
}

func (r *recorder) last() proto.NpcBatch {
	if len(r.bats) == 0 {
		return proto.NpcBatch{}
	}
	return r.bats[len(r.bats)-1]
}

// simAt returns the sim time of local hour h on plan day d of the test sky.
func simAt(m *Model, d int, h float64) float64 {
	off := m.sky.CalendarOffset()
	day := dayOf(off) + int64(d)
	return float64(day)*daySeconds + h*3600 - off
}

// busyViewer returns a viewer near the settlement centre.
func busyViewer(m *Model, r float64) sim.ViewerState {
	c := m.plan.Center()
	return sim.ViewerState{Valid: true, Pos: [3]float64{c.X, 0, c.Z}, DetailRadiusM: r}
}

// TestFarTierNeedsNoStepping: a population stepped tick by tick for hours
// (across the 04:00 plan boundary) reports, for every resident, exactly the
// state a fresh model evaluates directly at the end time.
func TestFarTierNeedsNoStepping(t *testing.T) {
	m := newTestModel(1234, testSky)
	p := New(m, nil, 40)
	v := busyViewer(m, 120)
	start, end := simAt(m, 1, 3.5), simAt(m, 1, 6.25)
	if raceEnabled {
		end = simAt(m, 1, 4.25)
	}
	var rec recorder
	simT := start
	for simT < end {
		simT += 2 // time scale 10 at 5 ticks per real second
		p.Advance(simT, 2, 0.2, v, rec.emit)
	}
	direct := newTestModel(1234, testSky)
	for i := range m.census.people {
		a, err := p.stateCached(i, simT)
		if err != nil {
			t.Fatal(err)
		}
		b, err := direct.StateAt(i, simT)
		if err != nil {
			t.Fatal(err)
		}
		if a != b {
			t.Fatalf("resident %d: stepped %+v, direct %+v", i, a, b)
		}
	}
	if p.PlanErrors() != 0 {
		t.Fatalf("%d plan errors", p.PlanErrors())
	}
}

// TestNearEntryMatchesSchedule: people entering the near tier are placed
// exactly where the closed-form schedule puts them, and afterwards stay
// within the avoidance bounds of it.
func TestNearEntryMatchesSchedule(t *testing.T) {
	m := newTestModel(1234, testSky)
	p := New(m, nil, 64)
	v := busyViewer(m, 150)
	direct := newTestModel(1234, testSky)
	simT := simAt(m, 1, 7.6) // weekday morning: people leaving for work and school
	var rec recorder
	p.Advance(simT, 0, 0.25, v, rec.emit)
	b := rec.last()
	if len(b.Npcs) == 0 {
		t.Fatal("nobody active")
	}
	walking := 0
	for _, n := range b.Npcs {
		if n.Flags&2 == 0 {
			t.Fatalf("first batch entry without the entered flag: %+v", n)
		}
		i, _ := m.census.Index(world.EntityID(n.ID))
		st, err := direct.StateAt(i, simT)
		if err != nil {
			t.Fatal(err)
		}
		if n.Pos != st.Pos || n.Activity != uint8(st.Activity) {
			t.Fatalf("entered at %v (%d), schedule says %v (%d)", n.Pos, n.Activity, st.Pos, st.Activity)
		}
		if st.Activity == ActWalking {
			walking++
		}
	}
	t.Logf("%d active, %d walking", len(b.Npcs), walking)
	// Follow them for ten simulated minutes at 30 Hz.
	ground := groundOf(m, 1234)
	steps := 18000
	if raceEnabled {
		steps = 1500
	}
	for k := range steps {
		simT += 1.0 / 30
		p.Advance(simT, 1.0/30, 1.0/30, v, rec.emit)
		if k%10 != 0 {
			continue
		}
		p.Active(func(res int, pos [3]float64, h float64, act Activity, far State) {
			if d := vec3(pos).dist(vec3(far.Pos)); d > maxLateral+maxLag+0.01 {
				t.Fatalf("near tier %.2f m from the schedule", d)
			}
			if far.Building < 0 && m.bix.at(pos[0], pos[2], 0) >= 0 {
				t.Fatalf("near-tier person inside a building at %v", pos)
			}
			if err := checkPosition(m, ground, far); err != nil {
				t.Fatal(err)
			}
		})
	}
	if p.PlanErrors() != 0 {
		t.Fatalf("%d plan errors", p.PlanErrors())
	}
}

// TestTickSizeIndependence: the same scene stepped at 60 Hz and at 5 Hz
// ends with the same active set and positions within a few centimetres
// (closed-form plans; only avoidance integrates in time).
func TestTickSizeIndependence(t *testing.T) {
	m1 := newTestModel(1234, testSky)
	m2 := newTestModel(1234, testSky)
	p1, p2 := New(m1, nil, 200), New(m2, nil, 200)
	v := busyViewer(m1, 600)
	t0 := simAt(m1, 1, 7.6)
	dur := 300.0
	if raceEnabled {
		dur = 60
	}
	var r1, r2 recorder
	for k := 1; float64(k) <= dur*60; k++ {
		p1.Advance(t0+float64(k)/60, 1.0/60, 1.0/60, v, r1.emit)
	}
	for k := 1; float64(k) <= dur*5; k++ {
		p2.Advance(t0+float64(k)/5, 0.2, 0.2, v, r2.emit)
	}
	end := t0 + dur
	p1.selectActive(end, v)
	p2.selectActive(end, v)
	p1.Advance(end, 0, 0, v, r1.emit)
	p2.Advance(end, 0, 0, v, r2.emit)
	pos := map[int]vec3{}
	p1.Active(func(res int, p [3]float64, _ float64, _ Activity, _ State) { pos[res] = p })
	n, worst, walking := 0, 0.0, 0
	p2.Active(func(res int, p [3]float64, _ float64, act Activity, _ State) {
		q, ok := pos[res]
		if !ok {
			t.Fatalf("resident %d active only at 5 Hz", res)
		}
		worst = math.Max(worst, q.dist(vec3(p)))
		n++
		if act == ActWalking {
			walking++
		}
	})
	if n != len(pos) {
		t.Fatalf("active sets differ: %d vs %d", n, len(pos))
	}
	if worst > 0.35 {
		t.Fatalf("positions differ by up to %.2f m between 60 Hz and 5 Hz", worst)
	}
	t.Logf("%d active (%d walking), max difference %.3f m", n, walking, worst)
}

// TestLocalAvoidance: in the dense town at rush hour, people whose plans
// would make them brush past each other on a sidewalk (oncoming, closer
// than 0.5 m) are kept apart by the near tier (each keeps right).
func TestLocalAvoidance(t *testing.T) {
	m := townModel(testSky)
	p := New(m, nil, 1000)
	v := busyViewer(m, 2000)
	simT := simAt(m, 1, 7.7)
	emit := func(proto.Message) {}
	steps := 3600
	if raceEnabled {
		steps = 600
	}
	type walker struct {
		pos, far vec3
		h        float64
	}
	var ws []walker
	encounters, kept := 0, 0
	worst := math.Inf(1)
	for k := range steps {
		simT += 1.0 / 30
		p.Advance(simT, 1.0/30, 1.0/30, v, emit)
		if k < 60 {
			continue // let lateral offsets settle
		}
		ws = ws[:0]
		p.Active(func(_ int, pos [3]float64, h float64, act Activity, far State) {
			if act == ActWalking && far.Building < 0 {
				ws = append(ws, walker{vec3(pos), vec3(far.Pos), h})
			}
		})
		for i := range ws {
			for j := i + 1; j < len(ws); j++ {
				a, b := ws[i], ws[j]
				if a.far.distXZ(b.far) > 0.5 || math.Cos(a.h-b.h) > -0.5 {
					continue
				}
				encounters++
				d := a.pos.distXZ(b.pos)
				worst = math.Min(worst, d)
				if d >= 0.6 {
					kept++
				}
			}
		}
	}
	t.Logf("%d oncoming encounters closer than 0.5 m in the plans; %d kept >= 0.6 m apart by avoidance (closest %.2f m)", encounters, kept, worst)
	if encounters == 0 {
		t.Skip("no encounters in this scene")
	}
	if float64(kept) < 0.9*float64(encounters) {
		t.Fatalf("only %d of %d oncoming encounters avoided", kept, encounters)
	}
}

// TestCapNearestFirst: with a small cap the batch holds exactly the
// nearest visible people (ties by id); Stats report the counts.
func TestCapNearestFirst(t *testing.T) {
	m := newTestModel(42, testSky)
	const cap = 7
	p := New(m, nil, cap)
	v := busyViewer(m, 400)
	simT := simAt(m, 2, 10)
	var rec recorder
	p.Advance(simT, 0, 0.25, v, rec.emit)
	type cd struct {
		d  float64
		id uint64
	}
	var all []cd
	for i := range m.census.people {
		st, _ := m.StateAt(i, simT)
		if st.Away {
			continue
		}
		if d := math.Hypot(st.Pos[0]-v.Pos[0], st.Pos[2]-v.Pos[2]); d <= v.DetailRadiusM {
			all = append(all, cd{d, uint64(m.census.people[i].ID)})
		}
	}
	slices.SortFunc(all, func(a, b cd) int {
		if a.d != b.d {
			if a.d < b.d {
				return -1
			}
			return 1
		}
		if a.id < b.id {
			return -1
		}
		return 1
	})
	b := rec.last()
	if len(all) < cap || len(b.Npcs) != cap {
		t.Fatalf("%d visible, batch of %d (cap %d)", len(all), len(b.Npcs), cap)
	}
	for k, n := range b.Npcs {
		if n.ID != all[k].id {
			t.Fatalf("batch entry %d is %d, nearest is %d", k, n.ID, all[k].id)
		}
	}
	st := p.Stats()
	if st.Active != cap || st.ActiveCap != cap || st.InRadius != len(all) || st.Residents != m.census.Residents() {
		t.Fatalf("stats %+v (visible %d)", st, len(all))
	}
}

// TestPushSequence checks the message protocol: identities and places
// before the first batch that carries a person, places only on change,
// the entered flag once, an empty batch when everybody left.
func TestPushSequence(t *testing.T) {
	m := newTestModel(7, testSky)
	p := New(m, nil, 32)
	v := busyViewer(m, 120)
	simT := simAt(m, 1, 8)
	var rec recorder
	p.Advance(simT, 0, 0.2, v, rec.emit)
	if len(rec.order) != 4 || rec.order[3] != proto.TypeVehicleBatch || rec.order[0] != proto.TypeNpcIdentity || rec.order[1] != proto.TypeNpcPlace || rec.order[2] != proto.TypeNpcBatch {
		t.Fatalf("first push order %v", rec.order)
	}
	ids := map[uint64]bool{}
	for _, q := range rec.ids[0].People {
		ids[q.ID] = true
	}
	for _, n := range rec.bats[0].Npcs {
		if !ids[n.ID] || n.Flags&2 == 0 {
			t.Fatalf("batch entry %d without identity / entered flag", n.ID)
		}
	}
	if len(rec.places[0].Places) != len(rec.bats[0].Npcs) {
		t.Fatalf("%d places for %d people", len(rec.places[0].Places), len(rec.bats[0].Npcs))
	}
	// One more push one tick later: no identities, entered flag cleared.
	rec = recorder{}
	p.Advance(simT+0.2, 0.2, 0.2, v, rec.emit)
	for _, ty := range rec.order {
		if ty == proto.TypeNpcIdentity {
			t.Fatal("identity re-sent for people already active")
		}
	}
	for _, n := range rec.last().Npcs {
		if n.Flags&2 != 0 {
			t.Fatalf("entered flag repeated for %d", n.ID)
		}
	}
	// Viewer leaves: one empty batch, then silence.
	far := v
	far.Pos[0] += 5000
	rec = recorder{}
	for k := range 10 {
		p.Advance(simT+0.4+0.2*float64(k), 0.2, 0.2, far, rec.emit)
	}
	if len(rec.bats) != 1 || len(rec.bats[0].Npcs) != 0 {
		t.Fatalf("after leaving: %d batches, first %+v", len(rec.bats), rec.bats)
	}
}

// TestDisplacedHousehold: when a home becomes uninhabitable the residents
// leave it (and nobody walks into the ruin), gather at the curb, then leave
// the map; visitors stay away; on reconstruction they come back.
func TestDisplacedHousehold(t *testing.T) {
	m := newTestModel(1234, testSky)
	fs := &fakeStructures{}
	p := New(m, fs, 64)
	// A household of at least two, all at home at 02:30.
	hi := -1
	t0 := simAt(m, 1, 2.5)
	for h := range m.census.households {
		hh := m.census.households[h]
		if hh.N < 2 {
			continue
		}
		home := true
		for i := hh.First; i < hh.First+int32(hh.N); i++ {
			st, _ := m.StateAt(int(i), t0)
			home = home && st.Building == hh.Building
		}
		if home {
			hi = h
			break
		}
	}
	if hi < 0 {
		t.Fatal("no household at home")
	}
	h := m.census.households[hi]
	bid := m.plan.Buildings()[h.Building].ID
	var rec recorder
	p.Advance(t0, 0, 0.1, sim.ViewerState{}, rec.emit)
	fs.set(bid, 0.2)
	if !p.Advance(t0+1, 1, 0.1, sim.ViewerState{}, rec.emit) {
		t.Fatal("displacement not reported as a persistent change")
	}
	if st := p.Stats(); st.Displaced != 1 {
		t.Fatalf("displaced households %d", st.Displaced)
	}
	sawCurb := false
	for k := 0; k <= 36*60; k++ { // the next 36 hours, every minute
		tt := t0 + 1 + float64(k)*60
		for i := h.First; i < h.First+int32(h.N); i++ {
			st, err := m.StateAt(int(i), tt)
			if err != nil {
				t.Fatal(err)
			}
			if st.Building == h.Building && k > 10 {
				t.Fatalf("resident %d inside the uninhabitable home %.1f min later: %+v", i, float64(k), st)
			}
			if st.Activity == ActDistressed {
				sawCurb = true
			}
			if k > 3*60 && !st.Away {
				t.Fatalf("resident %d still around %d min later: %+v", i, k, st)
			}
		}
	}
	if !sawCurb {
		t.Fatal("nobody gathered in front of the destroyed home")
	}
	// Friends do not visit a destroyed home.
	for fi := range m.census.households {
		for _, f := range m.census.households[fi].Friends {
			if f == int32(hi) {
				if _, ok := m.guestSpot(f, &m.census.people[m.census.households[fi].First], t0+3600, t0+7200); ok {
					t.Fatal("guest spot offered in an uninhabitable home")
				}
			}
		}
	}
	// Persisted and restored deviations give identical plans.
	b, err := p.MarshalState()
	if err != nil {
		t.Fatal(err)
	}
	m2 := newTestModel(1234, testSky)
	p2 := New(m2, nil, 64)
	if err := p2.RestoreState(b); err != nil {
		t.Fatal(err)
	}
	for i := h.First; i < h.First+int32(h.N); i++ {
		for _, dt := range []float64{60, 1800, 7200, 86400} {
			a, _ := m.StateAt(int(i), t0+dt)
			c, _ := m2.StateAt(int(i), t0+dt)
			if a != c {
				t.Fatalf("restored plan differs: %+v vs %+v", a, c)
			}
		}
	}
	// Reconstruction (integrity back to 1): they come home.
	t1 := t0 + 2*86400 + 10*3600
	fs.set(bid, 1)
	if !p.Advance(t1, 1, 0.1, sim.ViewerState{}, rec.emit) {
		t.Fatal("rehousing not reported")
	}
	back := false
	for k := 0; k < 4*60 && !back; k++ {
		for i := h.First; i < h.First+int32(h.N); i++ {
			st, _ := m.StateAt(int(i), t1+float64(k)*60)
			back = back || st.Building == h.Building
		}
	}
	if !back {
		t.Fatal("nobody came home after reconstruction")
	}
	if p.Stats().Displaced != 0 {
		t.Fatal("still displaced after reconstruction")
	}
}

// TestSoakBoundedMemoryNoGoroutines runs the population for a long time
// with a moving viewer: no goroutines, heap does not grow, no plan errors.
func TestSoakBoundedMemoryNoGoroutines(t *testing.T) {
	m := newTestModel(1234, testSky)
	p := New(m, nil, 64)
	g0 := runtime.NumGoroutine()
	steps := 30000
	if raceEnabled || testing.Short() {
		steps = 3000
	}
	c := m.plan.Center()
	var rec recorder
	emit := func(proto.Message) {}
	simT := simAt(m, 0, 6)
	heap := func() uint64 {
		runtime.GC()
		var ms runtime.MemStats
		runtime.ReadMemStats(&ms)
		return ms.HeapAlloc
	}
	var h0 uint64
	for k := range steps {
		a := float64(k) / 2000
		v := sim.ViewerState{Valid: true, Pos: [3]float64{c.X + 150*math.Cos(a), 0, c.Z + 150*math.Sin(a)}, DetailRadiusM: 120}
		simT += 2 // time scale 60 at 30 Hz: ~17 simulated hours over 30000 ticks
		p.Advance(simT, 2, 1.0/30, v, emit)
		if k == steps/10 {
			h0 = heap()
		}
	}
	_ = rec
	h1 := heap()
	if runtime.NumGoroutine() != g0 {
		t.Fatalf("goroutines %d -> %d", g0, runtime.NumGoroutine())
	}
	if h1 > h0+8<<20 {
		t.Fatalf("heap grew from %d to %d bytes", h0, h1)
	}
	if p.PlanErrors() != 0 {
		t.Fatalf("%d plan errors", p.PlanErrors())
	}
	t.Logf("heap %d -> %d KiB over %d ticks (%.1f sim h)", h0>>10, h1>>10, steps, float64(steps)*2/3600)
}

// TestSteadyTickDoesNotAllocate: once warm, a tick (selection, near
// update, 5 Hz pushes) allocates nothing while nobody enters the active
// set (identities of entering people allocate their name strings).
func TestSteadyTickDoesNotAllocate(t *testing.T) {
	m := newTestModel(1234, testSky)
	p := New(m, nil, 128)
	v := busyViewer(m, 200)
	simT := simAt(m, 1, 2) // night: everyone at home, nobody enters or leaves
	emit := func(proto.Message) {}
	for range 50 {
		simT += 0.05
		p.Advance(simT, 0.05, 0.05, v, emit)
	}
	if p.Stats().Active == 0 {
		t.Fatal("nobody active")
	}
	allocs := testing.AllocsPerRun(400, func() {
		simT += 0.05
		p.Advance(simT, 0.05, 0.05, v, emit)
	})
	if allocs != 0 {
		t.Fatalf("%.2f allocations per tick", allocs)
	}
}
