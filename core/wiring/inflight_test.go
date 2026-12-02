package wiring

import (
	"bytes"
	"slices"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// knockDown destroys the ground-floor exterior walls of b and returns the
// components the core detached (StructuralUpdate state 2), sorted.
func knockDown(t *testing.T, c *simtest.Client, b proto.Building) []uint32 {
	t.Helper()
	from := len(c.Others)
	for i, cp := range b.Components {
		if cp.Kind == 1 && cp.Pos[1] < 2.8 && cp.Flags&proto.CompInterior == 0 {
			c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvComponentDestroyed, Building: b.ID, Component: uint32(i), Value: 200}}})
		}
	}
	c.Settle()
	var det []uint32
	for comp, st := range structuralSince(c, from, b.ID) {
		if st == 2 {
			det = append(det, comp)
		}
	}
	slices.Sort(det)
	if len(det) < 4 {
		t.Fatalf("only %d components detached", len(det))
	}
	return det
}

// flying is the in-flight report of the n-th detached piece (distinct, exact
// float values).
func flying(b proto.Building, comp uint32, n int) proto.Event {
	return proto.Event{Kind: proto.EvDebrisMoving, Building: b.ID, Component: comp,
		Pos:    [3]float64{b.Origin[0] + float64(n%5) + 0.25, b.Origin[1] + 2.5 + float64(n/5), b.Origin[2] - float64(n%3)},
		Rot:    [4]float32{0, 0.6, 0, 0.8},
		LinVel: [3]float32{0.5, -4 - float32(n), 0.25}, AngVel: [3]float32{0, 1.5, -0.5}}
}

// since waits until a message of type T arrived at or after index from of
// c.Others (it may already have) and returns it.
func since[T proto.Message](c *simtest.Client, from int) T {
	c.T.Helper()
	var got T
	c.Pump("message", func() bool {
		for _, m := range c.Others[from:] {
			if v, ok := m.(T); ok {
				got = v
				return true
			}
		}
		return false
	})
	return got
}

func statesIn(b *proto.Building) []uint8 {
	s := make([]uint8, len(b.Components))
	for i, cp := range b.Components {
		s[i] = cp.State
	}
	return s
}

// TestInFlightDebrisSurvivesSaveAndReload: a save taken mid-collapse. The
// client reports the pieces still moving (DebrisMoving) right before Save,
// in the same stream; the SaveResult covers that report and arrives after
// every StructuralUpdate of the collapse. A new core loading the save sends
// every in-flight piece in the MOVING section exactly as reported, the
// settled ones in DEBRIS, and the same component states - from the Save
// alone (the closing engine has nothing left to commit).
func TestInFlightDebrisSurvivesSaveAndReload(t *testing.T) {
	dir := t.TempDir()
	e := newEngine(t, store.Options{})
	c := client(t, e)
	in := parseInfo(t, c.MustOpen(proto.OpenCreate, dir, suburbCfg(world.PersistPersistent)))
	v := view{x: in.Spawn[0], z: in.Spawn[2], r: 192, detail: 160}
	v.apply(c)
	k, b, ok := firstBuilding(c)
	if !ok {
		t.Fatal("no building")
	}
	from := len(c.Others)
	det := knockDown(t, c, b)
	// One piece settled before the save, the others are in the air.
	settled := proto.Event{Kind: proto.EvDebrisSettled, Building: b.ID, Component: det[0],
		Pos: [3]float64{b.Origin[0] - 3, b.Origin[1] + 0.25, b.Origin[2] + 4}, Rot: [4]float32{0, 0, 0, 1}}
	evs := []proto.Event{settled}
	want := map[uint32]proto.Event{}
	for n, comp := range det[1:] {
		ev := flying(b, comp, n)
		evs = append(evs, ev)
		want[comp] = ev
	}
	// The in-flight report and the Save leave back to back: no barrier.
	c.Send(&proto.ReportEvents{Events: evs})
	c.Send(&proto.Save{Kind: proto.SaveManual})
	r := simtest.Await[*proto.SaveResult](c)
	if !r.OK {
		t.Fatalf("save: %s", r.Error)
	}
	at := slices.IndexFunc(c.Others, func(m proto.Message) bool { _, ok := m.(*proto.SaveResult); return ok })
	if got := structuralSince(c, from, b.ID); len(structuralSince(c, at, b.ID)) != 0 || len(got) == 0 {
		t.Fatal("a StructuralUpdate of the collapse arrived after the SaveResult")
	}
	c.Settle()
	saves := e.Stats().Saves
	want0 := statesIn(buildingIn(c.Data[k], b.ID))
	if err := e.Close(); err != nil {
		t.Fatal(err)
	}
	if e.Stats().Saves != saves {
		t.Fatal("closing committed again: the reload would not show what Save stored")
	}

	c2, _, _, closeE2 := openAt(t, store.Options{}, proto.OpenLoad, dir, 0)
	defer closeE2()
	cd := c2.Data[k]
	b2 := buildingIn(cd, b.ID)
	if b2 == nil {
		t.Fatal("building not streamed after reload")
	}
	if !slices.Equal(statesIn(b2), want0) {
		t.Fatal("component states differ after reload")
	}
	if cd.Moving == nil || len(cd.Moving.Pieces) != len(want) {
		t.Fatalf("MOVING after reload: %+v, want %d pieces", cd.Moving, len(want))
	}
	for _, p := range cd.Moving.Pieces {
		ev, ok := want[p.Component]
		if !ok || p.Building != b.ID || p.Pos != ev.Pos || p.Rot != ev.Rot || p.LinVel != ev.LinVel || p.AngVel != ev.AngVel || p.Flags != 0 {
			t.Fatalf("in-flight piece %+v, reported %+v", p, ev)
		}
	}
	if cd.Debris == nil || len(cd.Debris.Pieces) != 1 || cd.Debris.Pieces[0].Component != det[0] || cd.Debris.Pieces[0].Pos != settled.Pos {
		t.Fatalf("DEBRIS after reload: %+v", cd.Debris)
	}
}

// TestAutosaveAsksForTheInFlightReport: an autosave due while debris may
// be moving is not committed blind: the core pushes SaveRequest and
// commits when the client's in-flight report and Save (kind auto, req 0)
// arrive. Without debris in flight it autosaves at once as before. A
// client that never answers gets the autosave after the grace period.
func TestAutosaveAsksForTheInFlightReport(t *testing.T) {
	dir := t.TempDir()
	opts := Options(sim.Options{TerrainOptions: testTerrain, Workers: 2, AutosaveInterval: time.Second, AutosaveGrace: 3 * time.Second}, store.Options{})
	e := sim.New(opts)
	defer e.Close()
	c := client(t, e)
	in := parseInfo(t, c.MustOpen(proto.OpenCreate, dir, suburbCfg(world.PersistPersistent)))
	v := view{x: in.Spawn[0], z: in.Spawn[2], r: 192, detail: 160}
	v.apply(c)
	k, b, ok := firstBuilding(c)
	if !ok {
		t.Fatal("no building")
	}
	count := func(from int) (req, res int) {
		for _, m := range c.Others[from:] {
			switch m.(type) {
			case *proto.SaveRequest:
				req++
			case *proto.SaveResult:
				res++
			}
		}
		return
	}
	det := knockDown(t, c, b)
	from := len(c.Others)
	c.Send(&proto.Tick{DT: 1.5})
	sr := since[*proto.SaveRequest](c, from)
	if sr.Kind != proto.SaveAuto {
		t.Fatalf("SaveRequest kind %d", sr.Kind)
	}
	c.Send(&proto.Tick{DT: 1}) // still within the grace period: wait, ask only once
	c.Settle()
	if req, res := count(from); req != 1 || res != 0 || e.Stats().Autosaves != 0 {
		t.Fatalf("before the answer: %d requests, %d results, %d autosaves", req, res, e.Stats().Autosaves)
	}
	// The client's answer: its in-flight report, then Save(auto) with req 0.
	var evs []proto.Event
	for n, comp := range det {
		evs = append(evs, flying(b, comp, n))
	}
	c.Send(&proto.ReportEvents{Events: evs})
	from = len(c.Others)
	c.C.Send(proto.AppendMessage(nil, 0, &proto.Save{Kind: proto.SaveAuto}))
	r := since[*proto.SaveResult](c, from)
	if !r.OK || e.Stats().Autosaves != 1 || e.Stats().SaveRequests != 1 || e.Stats().AutosaveNoAns != 0 {
		t.Fatalf("answered autosave %+v, stats %+v", r, e.Stats())
	}
	// Everything settles: the next autosave needs no report.
	var settle []proto.Event
	for n, comp := range det {
		settle = append(settle, proto.Event{Kind: proto.EvDebrisSettled, Building: b.ID, Component: comp,
			Pos: [3]float64{b.Origin[0] + float64(n), b.Origin[1] + 0.25, b.Origin[2] + 5}, Rot: [4]float32{0, 0, 0, 1}})
	}
	c.Send(&proto.ReportEvents{Events: settle})
	from = len(c.Others)
	c.Send(&proto.Tick{DT: 1.5})
	since[*proto.SaveResult](c, from)
	if req, _ := count(from); req != 0 || e.Stats().Autosaves != 2 {
		t.Fatalf("plain autosave asked for a report (%d) or did not run (%d)", req, e.Stats().Autosaves)
	}
	// Another piece falls and the client never answers: autosave after the grace.
	b2 := buildingIn(c.Data[k], b.ID)
	var wall uint32
	for i, cp := range b2.Components {
		if cp.State == 0 && cp.Kind == 1 && cp.Flags&proto.CompInterior == 0 {
			wall = uint32(i)
			break
		}
	}
	c.Send(&proto.ReportEvents{Events: []proto.Event{flying(b, wall, 0)}})
	from = len(c.Others)
	c.Send(&proto.Tick{DT: 1.5})
	since[*proto.SaveRequest](c, from)
	c.Send(&proto.Tick{DT: 2})
	c.Settle()
	if _, res := count(from); res != 0 {
		t.Fatal("autosaved within the grace period")
	}
	c.Send(&proto.Tick{DT: 1})
	since[*proto.SaveResult](c, from)
	if e.Stats().AutosaveNoAns != 1 || e.Stats().Autosaves != 3 {
		t.Fatalf("unanswered autosave: stats %+v", e.Stats())
	}
}

// TestLegacySaveDebrisIsRepairedOnLoad: a save written before in-flight
// debris (settlement delta format 1) holds detached pieces without a pose.
// Loading it keeps every component state and sends those pieces in MOVING
// at their built pose, at rest, flagged quiet (their fall must not damage
// the building); WorldInfo counts them.
func TestLegacySaveDebrisIsRepairedOnLoad(t *testing.T) {
	dir := t.TempDir()
	c, _, _, closeE := openAt(t, store.Options{}, proto.OpenCreate, dir, world.PersistPersistent)
	k, b, ok := firstBuilding(c)
	if !ok {
		t.Fatal("no building")
	}
	det := knockDown(t, c, b)
	c.Send(&proto.ReportEvents{Events: []proto.Event{{Kind: proto.EvDebrisSettled, Building: b.ID, Component: det[0],
		Pos: [3]float64{b.Origin[0] - 3, b.Origin[1] + 0.25, b.Origin[2] + 4}, Rot: [4]float32{0, 0, 0, 1}}}})
	c.Settle()
	built := buildingIn(c.Data[k], b.ID)
	want := statesIn(built)
	save(t, c, proto.SaveManual, "")
	closeE()
	// Rewrite the building chunk's settlement record as format 1 (what an
	// older core wrote: the same layout without door and in-flight lists).
	st, err := OpenStore(store.Options{})(dir, false)
	if err != nil {
		t.Fatal(err)
	}
	rec, ok, err := st.Get(k, sim.LayerSettlement)
	if err != nil || !ok {
		t.Fatalf("settlement record of %v: %v %v", k, ok, err)
	}
	legacy := legacyFormat1(t, rec)
	if err := st.Put(k, sim.LayerSettlement, legacy); err != nil {
		t.Fatal(err)
	}
	if _, err := st.Commit(proto.SaveManual, ""); err != nil {
		t.Fatal(err)
	}
	if err := st.Close(); err != nil {
		t.Fatal(err)
	}

	e2 := newEngine(t, store.Options{})
	c2 := client(t, e2)
	wi := c2.MustOpen(proto.OpenLoad, dir, "")
	if !bytes.Contains([]byte(wi.InfoJSON), []byte(`"debris_repaired":`)) {
		t.Fatalf("WorldInfo does not report the repair: %s", wi.InfoJSON)
	}
	in := parseInfo(t, wi)
	view{x: in.Spawn[0], z: in.Spawn[2], r: 192, detail: 160}.apply(c2)
	cd := c2.Data[k]
	b2 := buildingIn(cd, b.ID)
	if b2 == nil || !slices.Equal(statesIn(b2), want) {
		t.Fatal("component states changed by the repair")
	}
	got := map[uint32]proto.MovingPiece{}
	if cd.Moving != nil {
		for _, p := range cd.Moving.Pieces {
			got[p.Component] = p
		}
	}
	for _, comp := range det[1:] {
		p, ok := got[comp]
		if !ok {
			t.Fatalf("piece %d without pose not repaired", comp)
		}
		if p.Flags != proto.MovingQuiet || p.LinVel != [3]float32{} || p.AngVel != [3]float32{} {
			t.Fatalf("repaired piece %+v", p)
		}
		// Built pose: the BUILDINGS record reads as generated.
		g, r := built.Components[comp], b2.Components[comp]
		for a := range 3 {
			if d := r.Pos[a] - g.Pos[a]; d > 1e-3 || d < -1e-3 {
				t.Fatalf("piece %d at %v, built at %v", comp, r.Pos, g.Pos)
			}
		}
	}
	if _, ok := got[det[0]]; ok {
		t.Fatal("a settled piece was repaired")
	}
}

// legacyFormat1 converts a format 3 settlement record without open doors
// and without in-flight pieces into format 1 (drops the two empty lists of
// every building).
func legacyFormat1(t *testing.T, rec []byte) []byte {
	t.Helper()
	if rec[0] != 3 {
		t.Fatalf("record format %d", rec[0])
	}
	le := func(b []byte) uint32 { return uint32(b[0]) | uint32(b[1])<<8 | uint32(b[2])<<16 | uint32(b[3])<<24 }
	out := []byte{1}
	p := 1
	nb := le(rec[p:])
	out = append(out, rec[p:p+4]...)
	p += 4
	for range nb {
		start := p
		p += 8
		nc := int(le(rec[p:]))
		p += 4 + nc*(4+1+8)
		nd := int(le(rec[p:]))
		p += 4 + nd*(4+24+16)
		out = append(out, rec[start:p]...)
		if le(rec[p:]) != 0 || le(rec[p+4:]) != 0 {
			t.Fatal("record has open doors or pieces in flight")
		}
		p += 8
	}
	return append(out, rec[p:]...)
}
