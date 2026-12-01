package settle

import (
	"math"
	"testing"

	"ultrareal/core/settle/internal/detrand"
	"ultrareal/core/structure"
)

func solveRemoving(t testing.TB, b *Building, detail bool, remove []int) ([]Component, *structure.State, []structure.Failure) {
	t.Helper()
	comps, _ := b.AllComponents(detail)
	m, err := b.StructureModel(detail, 9.81)
	if err != nil {
		t.Fatal(err)
	}
	s := m.NewState()
	for _, i := range remove {
		s.Remove(i)
	}
	var sv structure.Solver
	fs := append([]structure.Failure(nil), sv.Solve(m, s)...)
	return comps, s, fs
}

func TestIntactHousesStandUnderSelfWeight(t *testing.T) {
	for _, b := range allBuildings(t) {
		for _, detail := range []bool{false, true} {
			comps, _, fs := solveRemoving(t, b, detail, nil)
			for _, f := range fs {
				c := comps[f.Index]
				t.Errorf("building %x (%s, %v) detail=%v: kind %d failed (reason %d, util %.2f)", b.ID, b.Archetype, b.style.ext, detail, c.Kind, f.Reason, f.Utilization)
			}
		}
	}
}

// Removing one pier of an exterior wall must not bring down floors, roofs
// or other walls: at most the lintels/frames/doors it held fall.
func TestSinglePierRemovalIsLocal(t *testing.T) {
	n := 0
	for _, b := range allBuildings(t) {
		for i, c := range b.Components {
			// a pier between openings (not a whole unbroken wall line)
			if c.Kind != KindWall || c.Class != structure.Column || c.Storey != 0 || c.Size[1] < wallH-0.01 ||
				c.Flags&FlagLoadBearing == 0 || math.Max(c.Size[0], c.Size[2]) > 2.5 {
				continue
			}
			n++
			comps, _, fs := solveRemoving(t, b, true, []int{i})
			for _, f := range fs {
				fc := comps[f.Index]
				switch fc.Kind {
				case KindWindowFrame, KindWindowGlass, KindDoor:
					continue
				case KindWall, KindBeam:
					if fc.Class == structure.Beam { // a lintel that lost its bearing
						continue
					}
				}
				t.Fatalf("building %x: removing pier %d brought down kind %d (reason %d)", b.ID, i, fc.Kind, f.Reason)
			}
			break // one pier per building keeps the test fast
		}
	}
	if n < 50 {
		t.Fatalf("only %d piers tested", n)
	}
}

// wallLine returns the storey-k wall pieces (and their openings' fillers)
// lying in the exterior strip on side s of mass m.
func wallLineOf(b *Building, m Mass, s side, k int) []int {
	t := b.style.tExt
	var out []int
	for i, c := range b.Components {
		if c.Storey != k {
			continue
		}
		switch c.Kind {
		case KindWall, KindBeam, KindWindowFrame, KindWindowGlass, KindDoor:
		default:
			continue
		}
		mn, mx := c.Min(), c.Max()
		cx, cz := c.Pos[0], c.Pos[2]
		in := false
		switch s {
		case sideLeft:
			in = mn[0] >= m.X0-1e-6 && mx[0] <= m.X0+t+1e-6 && cz > m.Z0 && cz < m.Z1
		case sideRight:
			in = mn[0] >= m.X1-t-1e-6 && mx[0] <= m.X1+1e-6 && cz > m.Z0 && cz < m.Z1
		case sideFront:
			in = mn[2] >= m.Z1-t-1e-6 && mx[2] <= m.Z1+1e-6 && cx > m.X0 && cx < m.X1
		case sideBack:
			in = mn[2] >= m.Z0-1e-6 && mx[2] <= m.Z0+t+1e-6 && cx > m.X0 && cx < m.X1
		}
		if in {
			out = append(out, i)
		}
	}
	return out
}

// freeSide returns a side of the main block that no other mass touches.
func freeSide(b *Building, sides ...side) (side, bool) {
	main := b.Masses[0]
	for _, s := range sides {
		ok := true
		for _, o := range b.Masses[1:] {
			switch s {
			case sideLeft:
				ok = ok && math.Abs(o.X1-main.X0) > 1e-6 && math.Abs(o.X0-main.X0) > 1e-6
			case sideRight:
				ok = ok && math.Abs(o.X0-main.X1) > 1e-6 && math.Abs(o.X1-main.X1) > 1e-6
			case sideFront:
				ok = ok && math.Abs(o.Z0-main.Z1) > 1e-6 && math.Abs(o.Z1-main.Z1) > 1e-6
			case sideBack:
				ok = ok && math.Abs(o.Z1-main.Z0) > 1e-6 && math.Abs(o.Z0-main.Z0) > 1e-6
			}
		}
		if ok {
			return s, true
		}
	}
	return 0, false
}

// Removing a whole load-bearing wall line brings down what it carried: on
// two-storey houses the joist floor above (joists span side wall to hall
// wall) and the upper wall standing on it; on single-storey houses with a
// ridge along X, the front eave wall carries ceiling joists and rafters.
func TestWallLineRemovalCollapsesWhatItCarries(t *testing.T) {
	var twoTested, oneTested int
	for _, b := range allBuildings(t) {
		main := b.Masses[0]
		if main.Floors == 2 {
			s, ok := freeSide(b, sideLeft, sideRight)
			if !ok {
				continue
			}
			line := wallLineOf(b, main, s, 0)
			comps, st, fs := solveRemoving(t, b, true, line)
			if len(fs) == 0 {
				t.Fatalf("building %x: removing wall line (%d pieces) failed nothing", b.ID, len(line))
			}
			slabDown, upperDown := false, true
			for i, c := range comps[:len(b.Components)] {
				if c.Kind == KindFloorSlab && c.Storey == 1 && (s == sideLeft && math.Abs(c.Min()[0]-main.X0) < 1e-6 || s == sideRight && math.Abs(c.Max()[0]-main.X1) < 1e-6) && c.Pos[1] < floorY(1) {
					slabDown = slabDown || !st.Status[i].Alive()
				}
			}
			for _, i := range wallLineOf(b, main, s, 1) {
				if comps[i].Kind == KindWall && st.Status[i].Alive() {
					upperDown = false
				}
			}
			if !slabDown || !upperDown {
				t.Errorf("building %x (%s): wall line %d removed: floor above down %v, upper wall down %v", b.ID, b.Archetype, s, slabDown, upperDown)
			}
			twoTested++
		} else if main.RidgeX {
			s, ok := freeSide(b, sideFront, sideBack)
			if !ok {
				continue
			}
			comps, st, _ := solveRemoving(t, b, true, wallLineOf(b, main, s, 0))
			for i, c := range comps[:len(b.Components)] {
				if (c.Kind == KindRoofPitched || c.Kind == KindRoofHip) && c.Class == structure.Beam && c.Pos[0] > main.X0 && c.Pos[0] < main.X1 && c.Pos[2] > main.Z0 && c.Pos[2] < main.Z1 && st.Status[i].Alive() {
					t.Errorf("building %x: main roof survived losing its eave wall", b.ID)
				}
			}
			oneTested++
		}
	}
	if twoTested < 5 || oneTested < 3 {
		t.Fatalf("too few cases: two-storey %d, single-storey %d", twoTested, oneTested)
	}
}

func TestUnsupportedComponentsAlwaysFall(t *testing.T) {
	for _, b := range allBuildings(t)[:20] {
		var found []int
		for i, c := range b.Components {
			if c.Class == structure.Ground {
				found = append(found, i)
			}
		}
		_, st, _ := solveRemoving(t, b, true, found)
		for i, s := range st.Status {
			if s.Alive() {
				t.Fatalf("building %x: component %d still standing without foundations", b.ID, i)
			}
		}
	}
}

func TestDestructionIsMonotonic(t *testing.T) {
	r := detrand.New(17)
	for _, b := range allBuildings(t)[:25] {
		m, err := b.StructureModel(true, 9.81)
		if err != nil {
			t.Fatal(err)
		}
		s := m.NewState()
		var sv structure.Solver
		down := make([]bool, m.Len())
		for range 12 {
			s.Remove(r.Intn(m.Len()))
			sv.Solve(m, s)
			for i := range down {
				if down[i] && s.Status[i].Alive() {
					t.Fatalf("building %x: component %d stood up again", b.ID, i)
				}
				down[i] = !s.Status[i].Alive()
			}
		}
	}
}

func TestGlassBreaksEasilyWallsDoNot(t *testing.T) {
	b := testPlan(t, 7).Buildings()[0]
	m, err := b.StructureModel(false, 9.81)
	if err != nil {
		t.Fatal(err)
	}
	glass, pier := -1, -1
	for i, c := range b.Components {
		if c.Kind == KindWindowGlass && glass < 0 {
			glass = i
		}
		if c.Kind == KindWall && c.Class == structure.Column && pier < 0 {
			pier = i
		}
	}
	s := m.NewState()
	if !m.Impact(s, glass, 6) { // a thrown stone: 0.5 kg at 12 m/s
		t.Error("glass survived a thrown stone")
	}
	if m.Impact(s, pier, 6) {
		t.Error("a wall broke from a thrown stone")
	}
	var sv structure.Solver
	for _, f := range sv.Solve(m, s) {
		if int(f.Index) != glass {
			t.Errorf("breaking a pane brought down component %d", f.Index)
		}
	}
}

func BenchmarkHouseStructureSolve(b *testing.B) {
	var big *Building
	for _, x := range testPlan(b, 7).Buildings() {
		if big == nil || len(x.Components) > len(big.Components) {
			big = x
		}
	}
	m, err := big.StructureModel(true, 9.81)
	if err != nil {
		b.Fatal(err)
	}
	// knock out a wall line so the solve cascades
	var line []int
	if s, ok := freeSide(big, sideLeft, sideRight, sideFront, sideBack); ok {
		line = wallLineOf(big, big.Masses[0], s, 0)
	}
	s := m.NewState()
	var sv structure.Solver
	b.ReportMetric(float64(m.Len()), "components")
	b.ReportAllocs()
	for b.Loop() {
		for i := range s.Status {
			s.Status[i], s.Damage[i] = structure.Intact, 0
		}
		for _, i := range line {
			s.Remove(i)
		}
		sv.Solve(m, s)
	}
}
