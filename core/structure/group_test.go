package structure

import (
	"slices"
	"testing"

	"ultrareal/core/material"
)

// sectionedCeiling builds a 9 m x 6 m timber ceiling cut into three 3 m
// strips across its joists (one-way, spanning Z between a front and a back
// wall), each wall made of three 3 m pieces on a footing. group selects
// whether the strips form a Group. Indices: 0 footing, 1-3 front pieces,
// 4-6 back pieces, 7-9 strips (x 0-3, 3-6, 6-9).
func sectionedCeiling(group bool) ([]Element, []Link) {
	e := []Element{el(Ground, material.ReinforcedConcrete, 0, -0.5, -0.2, 9, 0, 6.2)}
	var l []Link
	for k := range 3 {
		x := float64(k) * 3
		e = append(e, el(Column, material.Timber, x, 0, 5.8, x+3, 2.5, 6.0))
		e[len(e)-1].SectionFactor = 0.15
	}
	for k := range 3 {
		x := float64(k) * 3
		e = append(e, el(Column, material.Timber, x, 0, 0, x+3, 2.5, 0.2))
		e[len(e)-1].SectionFactor = 0.15
	}
	for w := int32(1); w <= 6; w++ {
		l = append(l, Link{0, w, Bearing})
	}
	for k := range 3 {
		x := float64(k) * 3
		s := el(Beam, material.Timber, x, 2.5, 0, x+3, 2.7, 6)
		s.Span, s.SectionFactor, s.Mass = SpanZ, 0.15, 3*6*35 // ~35 kg/m² ceiling
		if group {
			s.Group = 1
		}
		e = append(e, s)
		si := int32(7 + k)
		l = append(l, Link{int32(1 + k), si, Bearing}, Link{int32(4 + k), si, Bearing})
	}
	return e, l
}

// TestSectionedCeilingFailsProgressively: the strips of a grouped ceiling
// bridge a short hole in a wall together (losing the 3 m wall piece under
// one strip stays local, as for a whole ceiling: MaxBearingGap), while a
// hole longer than MaxBearingGap drops only the strips over it; ungrouped
// strips have no such bridging and the one over a lost piece falls.
func TestSectionedCeilingFailsProgressively(t *testing.T) {
	solve := func(group bool, remove ...int) []int {
		e, l := sectionedCeiling(group)
		m := mustModel(t, e, l)
		var sv Solver
		s := m.NewState()
		if fs := sv.Solve(m, s); len(fs) != 0 {
			t.Fatalf("intact (group %v): %+v", group, fs)
		}
		for _, i := range remove {
			s.Remove(i)
		}
		return failedSet(sv.Solve(m, s))
	}
	if fs := solve(true, 1); len(fs) != 0 {
		t.Fatalf("grouped: a 3 m hole under one strip dropped %v", fs)
	}
	if fs := solve(true, 2); len(fs) != 0 {
		t.Fatalf("grouped: a 3 m hole in the middle dropped %v", fs)
	}
	if fs := solve(true, 1, 2); !slices.Equal(fs, []int{7, 8}) {
		t.Fatalf("grouped: a 6 m hole under strips 0 and 1 dropped %v, want [7 8]", fs)
	}
	if fs := solve(true, 1, 2, 3); !slices.Equal(fs, []int{7, 8, 9}) {
		t.Fatalf("grouped: the whole front wall gone dropped %v, want every strip", fs)
	}
	if fs := solve(false, 1); !slices.Equal(fs, []int{7}) {
		t.Fatalf("ungrouped: a hole under strip 0 dropped %v, want [7]", fs)
	}
}

func TestGroupMustBeOneWayBeams(t *testing.T) {
	e, l := sectionedCeiling(true)
	e[1].Group = 1 // a wall in the ceiling's group
	if _, err := NewModel(e, l, 9.81); err == nil {
		t.Fatal("a column in a group accepted")
	}
}
