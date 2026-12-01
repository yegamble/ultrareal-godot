package structure

import (
	"slices"
	"testing"

	"ultrareal/core/material"
)

// A window frame (Payload) under a lintel: the frame is set into the
// opening and touches the lintel, but a frame carries no structure. With
// both piers gone the lintel must fall even though the frame still stands
// on the sill.
func TestPayloadCarriesNoStructure(t *testing.T) {
	e, l := lintel()
	frame := el(Payload, material.Timber, -0.5, 0.9, -0.05, 0.5, 2.1, 0.05)
	frame.Mass = 25
	sill := el(Column, material.Timber, -0.5, 0, -0.1, 0.5, 0.9, 0.1)
	sill.SectionFactor = 0.15
	e = append(e, sill, frame) // 4 sill, 5 frame
	l = append(l, Link{0, 4, Bearing}, Link{4, 5, Bearing}, Link{1, 5, Attached}, Link{2, 5, Attached}, Link{5, 3, Bearing})
	m := mustModel(t, e, l)
	var sv Solver
	s := m.NewState()
	if fs := sv.Solve(m, s); len(fs) != 0 {
		t.Fatalf("intact: %+v", fs)
	}
	if sv.Load(5) > frame.Mass*9.81*1.0001 {
		t.Fatalf("the frame carries %.0f N, more than its own weight", sv.Load(5))
	}
	s.Remove(1)
	s.Remove(2)
	fs := sv.Solve(m, s)
	if !slices.Contains(failedSet(fs), 3) {
		t.Fatalf("lintel kept up by a window frame: %+v", fs)
	}
	if !s.Status[5].Alive() {
		t.Fatal("the frame on its sill fell")
	}
}

// A braced element (a stud partition held at the top by the ceiling it
// touches) has no stability of its own: once nothing structural above it
// remains it falls; an unbraced one stays.
func TestBracedElementNeedsWhatBracesIt(t *testing.T) {
	for _, tc := range []struct {
		braced bool
		kind   LinkKind
	}{{false, Bearing}, {true, Bearing}, {false, Brace}, {true, Brace}} {
		braced := tc.braced
		e, l := room()
		part := el(Column, material.GypsumBoard, -0.05, 0, -2.75, 0.05, 2.6, 2.75)
		part.SectionFactor, part.Braced = 0.3, braced
		e = append(e, part) // rN
		l = append(l, Link{rG, rN, Bearing}, Link{rN, rS, tc.kind})
		m := mustModel(t, e, l)
		var sv Solver
		s := m.NewState()
		if fs := sv.Solve(m, s); len(fs) != 0 {
			t.Fatalf("intact: %+v", fs)
		}
		s.Remove(rS)
		fs := sv.Solve(m, s)
		if fell := slices.Contains(failedSet(fs), rN); fell != braced {
			t.Fatalf("braced=%v link %d: partition fell=%v (%+v)", braced, tc.kind, fell, fs)
		}
	}
}

// A one-way member (joists) cannot bear on a support line with a long hole:
// the joists over the hole have no bearing. Two short piers at the ends of
// the right wall cover 27 % of the width (enough for the coverage rule) but
// leave 4.4 m without bearing.
func TestOneWaySupportLineWithHoleFails(t *testing.T) {
	for _, gap := range []float64{1.0, 4.4} {
		e, l := room()
		half := (6 - gap) / 2
		e[rR] = el(Column, material.BrickMasonry, 4.75, 0, -3, 5, 2.6, -3+half)
		e = append(e, el(Column, material.BrickMasonry, 4.75, 0, 3-half, 5, 2.6, 3))
		l = append(l, Link{rG, rN, Bearing}, Link{rN, rS, Bearing})
		m := mustModel(t, e, l)
		var sv Solver
		s := m.NewState()
		fs := sv.Solve(m, s)
		if fell := slices.Contains(failedSet(fs), rS); fell != (gap > MaxBearingGap) {
			t.Fatalf("gap %.1f m: slab fell=%v (%+v)", gap, fell, fs)
		}
	}
}

// Brace links carry no load: the slab's weight goes to the walls only.
func TestBraceLinkCarriesNoLoad(t *testing.T) {
	e, l := room()
	part := el(Column, material.GypsumBoard, -0.05, 0, -2.75, 0.05, 2.6, 2.75)
	part.Braced = true
	e = append(e, part)
	l = append(l, Link{rG, rN, Bearing}, Link{rN, rS, Brace})
	m := mustModel(t, e, l)
	var sv Solver
	s := m.NewState()
	sv.Solve(m, s)
	if got, want := sv.Load(rN), part.Mass*9.81; got > want*1.0001 {
		t.Fatalf("partition load %.0f N, own weight %.0f N", got, want)
	}
	if _, err := NewModel(e, append(l, Link{rG, rN, Brace + 1}), 0); err == nil {
		t.Fatal("unknown link kind accepted")
	}
}
