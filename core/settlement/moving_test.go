package settlement

import (
	"math"
	"slices"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/structure"
	"ultrareal/core/world"
)

// collapse destroys the ground-floor exterior walls of the first building
// with a pitched roof and returns it with the components that detached.
func collapse(t *testing.T, l *Layer) (*settle.Building, []uint32) {
	t.Helper()
	for bi, b := range l.plan.Buildings() {
		wc := l.wire(bi)
		for i, c := range wc.head {
			if c.Kind == uint8(settle.KindWall) && c.Pos[1] < 2.8 && c.Flags&settle.FlagInterior == 0 {
				if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: uint32(i), Value: 150}); err != nil {
					t.Fatal(err)
				}
			}
		}
		var det []uint32
		if bs := l.blds[b.ID]; bs != nil {
			for k, s := range bs.st.Status {
				if s == structure.Detached && k < len(wc.head) {
					det = append(det, uint32(k))
				}
			}
		}
		if len(det) >= 3 {
			return b, det
		}
	}
	t.Fatal("no building collapsed")
	return nil, nil
}

func movingOf(cd *proto.ChunkData, b *settle.Building) map[uint32]proto.MovingPiece {
	out := map[uint32]proto.MovingPiece{}
	if cd.Moving != nil {
		for _, p := range cd.Moving.Pieces {
			if p.Building == uint64(b.ID) {
				out[p.Component] = p
			}
		}
	}
	return out
}

func settledOf(cd *proto.ChunkData, b *settle.Building) map[uint32]proto.DebrisPiece {
	out := map[uint32]proto.DebrisPiece{}
	if cd.Debris != nil {
		for _, p := range cd.Debris.Pieces {
			if p.Building == uint64(b.ID) {
				out[p.Component] = p
			}
		}
	}
	return out
}

func statesOf(cd *proto.ChunkData, b *settle.Building) []uint8 {
	for _, bb := range cd.Buildings.Buildings {
		if bb.ID == uint64(b.ID) {
			s := make([]uint8, len(bb.Components))
			for i, c := range bb.Components {
				s[i] = c.State
			}
			return s
		}
	}
	return nil
}

// TestDebrisMovingPersists: a DebrisMoving report stores the piece's pose,
// velocity and flags (MOVING section, BUILDINGS pose), replaces a settled
// pose and is replaced by the next DebrisSettled; duplicates change
// nothing, a destroyed piece drops it; a new layer on the same store loads
// the same states and in-flight records (no repair: the record is current).
func TestDebrisMovingPersists(t *testing.T) {
	st := newMemLayer()
	l := newTestLayer(t, st, nil)
	b, det := collapse(t, l)
	c := world.ChunkOf(b.Origin[0], b.Origin[2])
	fly, rest, gone := det[0], det[1], det[2]
	mv := proto.Event{Kind: proto.EvDebrisMoving, Building: uint64(b.ID), Component: fly,
		Pos: [3]float64{b.Origin[0] + 1.5, b.Origin[1] + 4.25, b.Origin[2] - 2}, Rot: [4]float32{0, 0.6, 0, 0.8},
		LinVel: [3]float32{0.5, -6.25, 1}, AngVel: [3]float32{0, 1.5, -0.25}}
	eff, err := l.ApplyEvent(&mv)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Contains(eff.Chunks, c) || len(eff.Structural) != 0 {
		t.Fatalf("effect %+v: want the building's chunk re-issued, no structural change", eff)
	}
	if eff, _ := l.ApplyEvent(&mv); len(eff.Chunks) != 0 {
		t.Fatal("duplicate DebrisMoving changed something")
	}
	settle := proto.Event{Kind: proto.EvDebrisSettled, Building: uint64(b.ID), Component: rest,
		Pos: [3]float64{b.Origin[0] + 3, b.Origin[1] + 0.25, b.Origin[2] + 3}, Rot: [4]float32{0, 0, 0, 1}}
	if _, err := l.ApplyEvent(&settle); err != nil {
		t.Fatal(err)
	}
	// rest is woken up and moving again: the settled pose goes.
	woke := mv
	woke.Component, woke.Flags = rest, proto.MovingQuiet
	if _, err := l.ApplyEvent(&woke); err != nil {
		t.Fatal(err)
	}
	cd := fill(t, l, c)
	m := movingOf(cd, b)
	if p, ok := m[fly]; !ok || p.Pos != mv.Pos || p.Rot != mv.Rot || p.LinVel != mv.LinVel || p.AngVel != mv.AngVel || p.Flags != 0 {
		t.Fatalf("moving piece %d: %+v", fly, p)
	}
	if p, ok := m[rest]; !ok || p.Flags != proto.MovingQuiet {
		t.Fatalf("woken piece %d: %+v (in flight with its flags)", rest, p)
	}
	if _, ok := settledOf(cd, b)[rest]; ok {
		t.Fatal("woken piece still has its settled pose")
	}
	for _, bb := range cd.Buildings.Buildings {
		if bb.ID == uint64(b.ID) {
			want, wantYaw := toLocal(b, pose{mv.Pos, mv.Rot})
			if got := bb.Components[fly]; got.Pos != want || got.Yaw != wantYaw || got.State != uint8(structure.Detached) {
				t.Fatalf("BUILDINGS record of the moving piece: %+v, want pose %v %v", got, want, wantYaw)
			}
		}
	}
	// Settles again: DEBRIS, not MOVING.
	settle.Component = rest
	if _, err := l.ApplyEvent(&settle); err != nil {
		t.Fatal(err)
	}
	// Destroyed while flying: no record left.
	mv2 := mv
	mv2.Component = gone
	if _, err := l.ApplyEvent(&mv2); err != nil {
		t.Fatal(err)
	}
	if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: gone}); err != nil {
		t.Fatal(err)
	}
	if eff, err := l.ApplyEvent(&mv2); err != nil || len(eff.Chunks) != 0 {
		t.Fatalf("late DebrisMoving for a destroyed piece: %+v %v (want accepted, no change)", eff, err)
	}
	cd = fill(t, l, c)
	m = movingOf(cd, b)
	if _, ok := m[rest]; ok {
		t.Fatal("settled piece still in flight")
	}
	if _, ok := m[gone]; ok {
		t.Fatal("destroyed piece still in flight")
	}
	if _, ok := settledOf(cd, b)[rest]; !ok {
		t.Fatal("settled piece has no pose")
	}
	if !l.DebrisUnsettled() {
		t.Fatal("a piece is in flight: DebrisUnsettled must be true")
	}
	if err := l.Flush(); err != nil {
		t.Fatal(err)
	}
	if st.m[c][0] != deltaFormatMoving {
		t.Fatalf("stored format %d", st.m[c][0])
	}
	l2 := newTestLayer(t, st, func(c world.ChunkCoord, err error) { t.Fatalf("corrupt %v: %v", c, err) })
	cd2 := fill(t, l2, c)
	if !slices.Equal(statesOf(cd2, b), statesOf(cd, b)) {
		t.Fatal("component states differ after reload")
	}
	if got, want := movingOf(cd2, b), movingOf(cd, b); len(got) != len(want) || got[fly] != want[fly] {
		t.Fatalf("in-flight records after reload %v, want %v", got, want)
	}
	if l2.repaired != 0 {
		t.Fatalf("a current record was repaired (%d)", l2.repaired)
	}
}

// TestDebrisMovingValidation: bad in-flight reports are rejected without a
// trace; a report for an intact component detaches it (the client
// simulates it as debris), like DebrisSettled.
func TestDebrisMovingValidation(t *testing.T) {
	l := newTestLayer(t, newMemLayer(), nil)
	b := l.plan.Buildings()[0]
	p := [3]float64{b.Origin[0], b.Origin[1] + 3, b.Origin[2]}
	q := [4]float32{0, 0, 0, 1}
	nan := float32(math.NaN())
	for name, mod := range map[string]func(e *proto.Event){
		"nan velocity":  func(e *proto.Event) { e.LinVel[0] = nan },
		"inf spin":      func(e *proto.Event) { e.AngVel[1] = float32(math.Inf(1)) },
		"too fast":      func(e *proto.Event) { e.LinVel[1] = -1500 },
		"unknown flag":  func(e *proto.Event) { e.Flags = 2 },
		"zero rotation": func(e *proto.Event) { e.Rot = [4]float32{} },
		"nan position":  func(e *proto.Event) { e.Pos[0] = math.NaN() },
		"no such piece": func(e *proto.Event) { e.Component = 1 << 20 },
		"no such house": func(e *proto.Event) { e.Building = 4242 },
	} {
		e := proto.Event{Kind: proto.EvDebrisMoving, Building: uint64(b.ID), Component: 3, Pos: p, Rot: q}
		mod(&e)
		if _, err := l.ApplyEvent(&e); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
	if bs := l.blds[b.ID]; bs != nil && !bs.trivial() {
		t.Fatal("rejected events left state behind")
	}
	eff, err := l.ApplyEvent(&proto.Event{Kind: proto.EvDebrisMoving, Building: uint64(b.ID), Component: 3, Pos: p, Rot: q})
	if err != nil {
		t.Fatal(err)
	}
	if bs := l.blds[b.ID]; bs.st.Status[3] != structure.Detached || len(eff.Structural) == 0 {
		t.Fatalf("an intact component reported in flight is detached: status %v, effect %+v", bs.st.Status[3], eff)
	}
}

// TestLegacyDebrisRepaired: a record written before in-flight debris
// (format 1) holds detached pieces without a pose (they were moving when it
// was saved). Load keeps every component state and gives each of those a
// quiet in-flight record at its built pose with no velocity; pieces with a
// settled pose keep it. The same in a current record (format 3) means
// "never moved": no repair.
func TestLegacyDebrisRepaired(t *testing.T) {
	src := newTestLayer(t, newMemLayer(), nil)
	b, det := collapse(t, src)
	c := world.ChunkOf(b.Origin[0], b.Origin[2])
	rest := det[0]
	sp := pose{[3]float64{b.Origin[0] + 3, b.Origin[1] + 0.25, b.Origin[2] + 3}, [4]float32{0, 0, 0, 1}}
	if _, err := src.ApplyEvent(&proto.Event{Kind: proto.EvDebrisSettled, Building: uint64(b.ID), Component: rest, Pos: sp.Pos, Rot: sp.Rot}); err != nil {
		t.Fatal(err)
	}
	rec := src.recLocked(c)
	want := statesOf(fill(t, src, c), b)

	for _, format := range []uint8{deltaFormat, deltaFormatMoving} {
		st := newMemLayer()
		r := rec
		r.format = format
		if format == deltaFormatMoving {
			r.format = 0
		}
		st.m[c] = r.encode(nil)
		if st.m[c][0] != format {
			t.Fatalf("encoded format %d, want %d", st.m[c][0], format)
		}
		l := newTestLayer(t, st, func(c world.ChunkCoord, err error) { t.Fatalf("corrupt %v: %v", c, err) })
		cd := fill(t, l, c)
		if got := statesOf(cd, b); !slices.Equal(got, want) {
			t.Fatalf("format %d: component states changed by load", format)
		}
		if p, ok := settledOf(cd, b)[rest]; !ok || p.Pos != sp.Pos {
			t.Fatalf("format %d: settled piece lost its pose", format)
		}
		m := movingOf(cd, b)
		if format == deltaFormatMoving {
			if len(m) != 0 || l.repaired != 0 || l.DebrisUnsettled() != true {
				t.Fatalf("current record repaired: %d in flight, %d repaired", len(m), l.repaired)
			}
			continue
		}
		wc := l.wire(l.bldIdx[b.ID])
		n := 0
		for _, k := range det {
			if k == rest {
				continue
			}
			p, ok := m[k]
			if !ok {
				t.Fatalf("detached piece %d without pose not repaired", k)
			}
			if p.Flags != proto.MovingQuiet || p.LinVel != [3]float32{} || p.AngVel != [3]float32{} {
				t.Fatalf("repair of %d: %+v (want quiet, at rest)", k, p)
			}
			// At its built pose: the BUILDINGS record still reads as generated.
			lp, yaw := toLocal(b, pose{p.Pos, p.Rot})
			g := wc.all[k]
			for a := range 3 {
				if math.Abs(float64(lp[a]-g.Pos[a])) > 1e-4 {
					t.Fatalf("repair of %d at %v, built at %v", k, lp, g.Pos)
				}
			}
			if d := math.Remainder(float64(yaw-g.Yaw), 2*math.Pi); math.Abs(d) > 1e-4 {
				t.Fatalf("repair of %d yaw %v, built %v", k, yaw, g.Yaw)
			}
			n++
		}
		if l.repaired < n || n == 0 {
			t.Fatalf("repaired %d, checked %d", l.repaired, n)
		}
		info := map[string]any{}
		l.Info(info)
		if info["debris_repaired"] != l.repaired {
			t.Fatalf("WorldInfo debris_repaired %v, want %d", info["debris_repaired"], l.repaired)
		}
		// Written back in the current format, the repair is plain data.
		l.dirty[c] = struct{}{}
		if err := l.Flush(); err != nil {
			t.Fatal(err)
		}
		l3 := newTestLayer(t, st, nil)
		if l3.repaired != 0 || len(movingOf(fill(t, l3, c), b)) != len(m) {
			t.Fatal("repaired record did not round-trip as format 3")
		}
	}
}

// TestBuiltPoseInvertsToLocal: the repair pose of every component of a
// building reads back (toLocal) as its generated position and yaw.
func TestBuiltPoseInvertsToLocal(t *testing.T) {
	l := newTestLayer(t, newMemLayer(), nil)
	for bi, b := range l.plan.Buildings()[:8] {
		for k, c := range l.wire(bi).all {
			p := builtPose(b, &c)
			lp, yaw := toLocal(b, p)
			for a := range 3 {
				if math.Abs(float64(lp[a]-c.Pos[a])) > 1e-3 {
					t.Fatalf("building %d component %d: %v != %v", bi, k, lp, c.Pos)
				}
			}
			if d := math.Remainder(float64(yaw-c.Yaw), 2*math.Pi); math.Abs(d) > 1e-4 {
				t.Fatalf("building %d component %d: yaw %v != %v", bi, k, yaw, c.Yaw)
			}
		}
	}
}
