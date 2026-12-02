package structure

import (
	"errors"
	"math"
	"slices"
	"testing"

	"ultrareal/core/material"
)

// box builds an element from min/max corners.
func el(c Class, mat material.ID, x0, y0, z0, x1, y1, z1 float64) Element {
	e := Element{
		Class: c, Material: mat,
		Center: [3]float64{(x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2},
		Size:   [3]float64{x1 - x0, y1 - y0, z1 - z0},
	}
	e.Mass = e.Size[0] * e.Size[1] * e.Size[2] * material.MustGet(mat).Density
	return e
}

// Indices of the room fixture.
const (
	rG = iota // foundation
	rL        // left wall (x = -5)
	rR        // right wall (x = +5)
	rF        // front wall
	rB        // back wall
	rS        // floor slab spanning X (joists left-right)
	rP        // payload (wardrobe) on the slab
	rN
)

// room is a one-room box: four walls on a foundation carrying a joist floor
// that spans between the left and right walls, with a wardrobe on it.
func room() ([]Element, []Link) {
	e := make([]Element, rN)
	e[rG] = el(Ground, material.ReinforcedConcrete, -5, -0.4, -3, 5, 0, 3)
	e[rL] = el(Column, material.BrickMasonry, -5, 0, -3, -4.75, 2.6, 3)
	e[rR] = el(Column, material.BrickMasonry, 4.75, 0, -3, 5, 2.6, 3)
	e[rF] = el(Column, material.BrickMasonry, -4.75, 0, 2.75, 4.75, 2.6, 3)
	e[rB] = el(Column, material.BrickMasonry, -4.75, 0, -3, 4.75, 2.6, -2.75)
	e[rS] = el(Beam, material.Timber, -5, 2.6, -3, 5, 2.85, 3)
	e[rS].Span, e[rS].SectionFactor = SpanX, 0.2
	e[rS].Mass *= 0.5
	e[rP] = el(Payload, material.Timber, -1, 2.85, -0.5, 1, 4.85, 0.5)
	e[rP].Mass = 120
	var l []Link
	for _, w := range []int32{rL, rR, rF, rB} {
		l = append(l, Link{rG, w, Bearing}, Link{w, rS, Bearing})
	}
	l = append(l, Link{rS, rP, Bearing})
	return e, l
}

func mustModel(t testing.TB, e []Element, l []Link) *Model {
	t.Helper()
	m, err := NewModel(e, l, 9.81)
	if err != nil {
		t.Fatal(err)
	}
	return m
}

func failedSet(fs []Failure) []int {
	var out []int
	for _, f := range fs {
		out = append(out, int(f.Index))
	}
	slices.Sort(out)
	return out
}

func TestRoomScenarios(t *testing.T) {
	cases := []struct {
		name    string
		remove  []int
		mutate  func(e []Element)
		want    []int
		reasons map[int]Reason
	}{
		{name: "intact", want: nil},
		{name: "front wall removed: joists still span left-right", remove: []int{rF}, want: nil},
		{name: "back+front removed", remove: []int{rF, rB}, want: nil},
		{name: "left bearing wall removed: floor tips, wardrobe falls", remove: []int{rL},
			want: []int{rS, rP}, reasons: map[int]Reason{rS: Tipped, rP: Unsupported}},
		{name: "foundation removed: everything falls", remove: []int{rG},
			want: []int{rL, rR, rF, rB, rS, rP}},
		{name: "huge payload breaks the floor", mutate: func(e []Element) { e[rP].Mass = 2e5 },
			want: []int{rS, rP}, reasons: map[int]Reason{rS: Bending}},
		{name: "two-way slab survives losing one bearing wall", remove: []int{rL},
			mutate: func(e []Element) { e[rS].Span = TwoWay }, want: nil},
		{name: "slender wall crushed", mutate: func(e []Element) { e[rP].Mass = 5e6; e[rS].Material = material.Steel },
			want: []int{rL, rR, rF, rB, rS, rP}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			e, l := room()
			if tc.mutate != nil {
				tc.mutate(e)
			}
			m := mustModel(t, e, l)
			s := m.NewState()
			for _, i := range tc.remove {
				s.Remove(i)
			}
			var sv Solver
			fs := sv.Solve(m, s)
			if got := failedSet(fs); !slices.Equal(got, tc.want) {
				t.Fatalf("failed %v, want %v (%+v)", got, tc.want, fs)
			}
			for _, f := range fs {
				if r, ok := tc.reasons[int(f.Index)]; ok && r != f.Reason {
					t.Errorf("element %d failed by %d, want %d", f.Index, f.Reason, r)
				}
				if s.Status[f.Index] != Detached {
					t.Errorf("element %d status %d", f.Index, s.Status[f.Index])
				}
			}
		})
	}
}

func TestLoadsConserveWeight(t *testing.T) {
	e, l := room()
	m := mustModel(t, e, l)
	var sv Solver
	sv.Solve(m, m.NewState())
	var total float64
	for _, x := range e {
		total += x.Mass * 9.81
	}
	if got := sv.Load(rG); math.Abs(got-total) > 1e-6*total {
		t.Fatalf("foundation carries %.1f N, total weight %.1f N", got, total)
	}
	// The slab's load is split between its four walls by contact area, and
	// the walls carry it to the ground.
	var walls float64
	for _, w := range []int{rL, rR, rF, rB} {
		walls += sv.Load(w)
	}
	if math.Abs(walls+e[rG].Mass*9.81-total) > 1e-6*total {
		t.Fatalf("wall loads %.1f inconsistent", walls)
	}
}

// lintel: two piers on a sill carrying a header beam over an opening.
func lintel() ([]Element, []Link) {
	e := []Element{
		el(Ground, material.Concrete, -2, -0.3, -0.2, 2, 0, 0.2),
		el(Column, material.Timber, -2, 0, -0.1, -0.5, 2.6, 0.1),
		el(Column, material.Timber, 0.5, 0, -0.1, 2, 2.6, 0.1),
		el(Beam, material.Timber, -0.5, 2.1, -0.1, 0.5, 2.6, 0.1),
	}
	e[1].SectionFactor, e[2].SectionFactor = 0.15, 0.15
	l := []Link{{0, 1, Bearing}, {0, 2, Bearing}, {1, 3, Bearing}, {2, 3, Bearing}}
	return e, l
}

func TestLintelLosesPier(t *testing.T) {
	e, l := lintel()
	m := mustModel(t, e, l)
	var sv Solver
	s := m.NewState()
	if fs := sv.Solve(m, s); len(fs) != 0 {
		t.Fatalf("intact lintel failed: %+v", fs)
	}
	s.Remove(2)
	fs := sv.Solve(m, s)
	if got := failedSet(fs); !slices.Equal(got, []int{3}) || fs[0].Reason != Tipped {
		t.Fatalf("got %+v, want lintel tipped", fs)
	}
	// With a fixed (attached) connection the short header cantilevers instead.
	l[2].Kind = Attached
	m = mustModel(t, e, l)
	s = m.NewState()
	s.Remove(2)
	if fs := sv.Solve(m, s); len(fs) != 0 {
		t.Fatalf("attached cantilever failed: %+v", fs)
	}
}

func TestUnsupportedAlwaysFails(t *testing.T) {
	e, l := room()
	// A floating element with no links at all.
	e = append(e, el(Payload, material.Glass, 0, 10, 0, 1, 11, 0.01))
	m := mustModel(t, e, l)
	var sv Solver
	fs := sv.Solve(m, m.NewState())
	if got := failedSet(fs); !slices.Equal(got, []int{rN}) || fs[0].Reason != Unsupported {
		t.Fatalf("got %+v", fs)
	}
}

func TestMonotonicUnderSequentialDestruction(t *testing.T) {
	e, l := room()
	m := mustModel(t, e, l)
	for start := range rN {
		s := m.NewState()
		var sv Solver
		prev := map[int]bool{}
		for k := range rN {
			i := (start + k*3) % rN
			s.Remove(i)
			sv.Solve(m, s)
			for j := range rN {
				if prev[j] && s.Status[j].Alive() {
					t.Fatalf("element %d came back after removing %d", j, i)
				}
				if !s.Status[j].Alive() {
					prev[j] = true
				}
			}
		}
	}
}

func TestDeterministic(t *testing.T) {
	m := tower(t, 6, 6)
	run := func() []Failure {
		s := m.NewState()
		for i := 0; i < m.Len(); i += 17 {
			s.Remove(i)
		}
		var sv Solver
		return slices.Clone(sv.Solve(m, s))
	}
	a := run()
	for range 5 {
		if b := run(); !slices.Equal(a, b) {
			t.Fatal("solve not deterministic")
		}
	}
}

func TestImpact(t *testing.T) {
	glass := el(Payload, material.Glass, 0, 0, 0, 1.2, 1.2, 0.008)
	brick := el(Column, material.BrickMasonry, 0, 0, 0, 3, 2.6, 0.25)
	stud := el(Column, material.Timber, 0, 0, 0, 3, 2.6, 0.15)
	stud.SectionFactor = 0.15
	cases := []struct {
		name     string
		e        Element
		lo, hi   float64 // expected critical impulse range, N·s
		breaksAt float64
	}{
		{"8mm glass breaks from a thrown stone", glass, 1, 6, 7.5},
		{"brick wall withstands a kick, not a car", brick, 50, 500, 1500 * 3},
		{"stud wall", stud, 50, 2000, 1500 * 3},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			j := CriticalImpulse(tc.e)
			if j < tc.lo || j > tc.hi {
				t.Errorf("critical impulse %.2f N·s outside [%v, %v]", j, tc.lo, tc.hi)
			}
			m := mustModel(t, []Element{tc.e}, nil)
			s := m.NewState()
			if m.Impact(s, 0, 20) && tc.e.Material != material.Glass {
				t.Error("a 20 N·s kick destroyed a wall")
			}
			if !m.Impact(s, 0, tc.breaksAt) {
				t.Errorf("impulse %.0f did not destroy it", tc.breaksAt)
			}
			if s.Status[0] != Detached {
				t.Errorf("status %d", s.Status[0])
			}
		})
	}
	// Damage reduces capacity: a damaged floor fails under a load the intact one carries.
	e, l := room()
	e[rP].Mass = 2500
	m := mustModel(t, e, l)
	var sv Solver
	s := m.NewState()
	if fs := sv.Solve(m, s); len(fs) != 0 {
		t.Fatalf("intact floor failed under 2.5 t: %+v", fs)
	}
	u := sv.Utilization(rS)
	s.AddDamage(rS, 1-u*0.9)
	if fs := sv.Solve(m, s); !slices.Contains(failedSet(fs), rS) {
		t.Fatalf("damaged floor (util %.2f) survived", u)
	}
}

func TestNewModelValidation(t *testing.T) {
	e, _ := room()
	bad := []struct {
		name string
		e    []Element
		l    []Link
	}{
		{"link out of range", e, []Link{{0, 99, Bearing}}},
		{"self link", e, []Link{{1, 1, Bearing}}},
		{"zero size", []Element{{Material: material.Steel, Size: [3]float64{1, 0, 1}}}, nil},
		{"bad material", []Element{{Material: 99, Size: [3]float64{1, 1, 1}}}, nil},
		{"negative mass", []Element{{Material: material.Steel, Size: [3]float64{1, 1, 1}, Mass: -1}}, nil},
		{"NaN mass", []Element{{Material: material.Steel, Size: [3]float64{1, 1, 1}, Mass: math.NaN()}}, nil},
	}
	for _, b := range bad {
		if _, err := NewModel(b.e, b.l, 0); !errors.Is(err, ErrInvalid) {
			t.Errorf("%s: err = %v", b.name, err)
		}
	}
}

func TestCycleDoesNotHang(t *testing.T) {
	e, l := room()
	l = append(l, Link{rP, rS, Bearing}) // malformed: wardrobe "supports" the floor
	m := mustModel(t, e, l)
	var sv Solver
	if fs := sv.Solve(m, m.NewState()); len(fs) != 0 {
		t.Fatalf("cycle caused failures: %+v", fs)
	}
}

// tower builds a floors-storey building with an nx×nx grid of columns per
// storey and a slab per bay: a scalable synthetic structure for benchmarks.
func tower(tb testing.TB, floors, nx int) *Model {
	var e []Element
	var l []Link
	const bay, h = 5.0, 3.0
	w := float64(nx-1) * bay
	e = append(e, el(Ground, material.ReinforcedConcrete, -0.5, -0.5, -0.5, w+0.5, 0, w+0.5))
	below := map[[2]int]int32{}
	for f := range floors {
		y0 := float64(f) * h
		cols := map[[2]int]int32{}
		for i := range nx {
			for k := range nx {
				x, z := float64(i)*bay, float64(k)*bay
				c := el(Column, material.ReinforcedConcrete, x-0.2, y0, z-0.2, x+0.2, y0+h-0.25, z+0.2)
				idx := int32(len(e))
				e = append(e, c)
				if f == 0 {
					l = append(l, Link{0, idx, Bearing})
				} else {
					l = append(l, Link{below[[2]int{i, k}], idx, Bearing})
				}
				cols[[2]int{i, k}] = idx
			}
		}
		slabs := map[[2]int]int32{}
		for i := range nx - 1 {
			for k := range nx - 1 {
				x, z := float64(i)*bay, float64(k)*bay
				s := el(Beam, material.ReinforcedConcrete, x, y0+h-0.25, z, x+bay, y0+h, z+bay)
				idx := int32(len(e))
				e = append(e, s)
				for _, d := range [][2]int{{0, 0}, {1, 0}, {0, 1}, {1, 1}} {
					l = append(l, Link{cols[[2]int{i + d[0], k + d[1]}], idx, Bearing})
				}
				slabs[[2]int{i, k}] = idx
			}
		}
		// next storey's columns rest on the slabs' corners; for simplicity on the columns
		below = cols
		_ = slabs
	}
	return mustModel(tb, e, l)
}

func TestTowerStable(t *testing.T) {
	m := tower(t, 10, 5)
	var sv Solver
	if fs := sv.Solve(m, m.NewState()); len(fs) != 0 {
		t.Fatalf("tower failed intact: %+v", fs[:min(5, len(fs))])
	}
	// Removing a ground-floor column brings down the whole stack above it
	// and nothing else breaks: slabs stay up on their remaining three columns.
	s := m.NewState()
	s.Remove(1)
	fs := sv.Solve(m, s)
	if len(fs) != 9 {
		t.Fatalf("expected the 9 columns above to fall, got %d: %+v", len(fs), fs)
	}
}

func BenchmarkSolve(b *testing.B) {
	for _, sz := range []struct {
		name      string
		floors, n int
	}{{"house_300", 3, 7}, {"block_2600", 20, 9}} {
		m := tower(b, sz.floors, sz.n)
		b.Run(sz.name, func(b *testing.B) {
			b.ReportMetric(float64(m.Len()), "elements")
			var sv Solver
			s := m.NewState()
			b.ReportAllocs()
			for b.Loop() {
				for i := range s.Status {
					s.Status[i], s.Damage[i] = Intact, 0
				}
				s.Remove(1)
				sv.Solve(m, s)
			}
		})
	}
}

// A foundation rests on the soil: impacts can wreck it (damage 1, health 0)
// but it never becomes falling debris and keeps carrying what stands on it.
// Before, damage 1 detached it: the client simulated the 50 t slab as a
// rigid body embedded in the terrain, and everything it carried lost support
// (docs/reports/reload-flake.md).
func TestGroundElementNeverFalls(t *testing.T) {
	e, l := room()
	m := mustModel(t, e, l)
	var sv Solver
	s := m.NewState()
	if m.Impact(s, rG, 1e9) {
		t.Error("an impact destroyed the foundation")
	}
	if m.AddDamage(s, rG, 1) {
		t.Error("damage destroyed the foundation")
	}
	if s.Status[rG] != Damaged || s.Damage[rG] != 1 {
		t.Fatalf("foundation status %d damage %v, want damaged with damage 1", s.Status[rG], s.Damage[rG])
	}
	if fs := sv.Solve(m, s); len(fs) != 0 {
		t.Fatalf("wrecked foundation failed or brought down %v", failedSet(fs))
	}
	for i, st := range s.Status {
		if i != rG && st != Intact {
			t.Errorf("element %d status %d", i, st)
		}
	}
	// A wall on it still breaks from damage as before.
	if !m.AddDamage(s, rL, 1) {
		t.Error("damage 1 did not destroy a wall")
	}
	if fs := sv.Solve(m, s); !slices.Contains(failedSet(fs), rL) && s.Status[rL] != Detached {
		t.Errorf("wall status %d", s.Status[rL])
	}
}
