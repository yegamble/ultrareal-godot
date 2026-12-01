package settle

import (
	"math"
	"testing"

	"ultrareal/core/structure"
)

// groundFloorWalls returns the storey-0 wall pieces of the protocol head
// (piers, sills, lintels of exterior and bearing walls), like the milestone
// demolition and the destroy tool aimed at every ground-floor wall.
func groundFloorWalls(b *Building) []int {
	var out []int
	for i, c := range b.Components {
		if c.Storey == 0 && (c.Kind == KindWall || c.Kind == KindBeam) {
			out = append(out, i)
		}
	}
	return out
}

// aboveGround reports whether c belongs to the structure over the ground
// floor: floor / ceiling slabs, roofs, gables and upper-storey walls.
func aboveGround(c *Component) bool {
	switch c.Kind {
	case KindFloorSlab, KindRoofPitched, KindRoofHip:
		return true
	case KindWall, KindBeam, KindPartition, KindWindowFrame, KindWindowGlass, KindDoor:
		return c.Storey > 0
	}
	return false
}

// Regression (verification-1 §2): with every ground-floor wall gone the
// ceiling, roof and any upper storey come down, and nothing tall that held
// only by them is left standing on the ground floor to catch the falling
// roof: stud partitions lose the ceiling that held them upright, door
// leaves and window frames their jambs. (Free-standing furniture and the
// stair may remain.)
func TestGroundFloorDemolitionBringsDownEverythingAbove(t *testing.T) {
	archetypes := map[string]bool{}
	for _, b := range allBuildings(t) {
		archetypes[b.Archetype] = true
		comps, st, _ := solveRemoving(t, b, true, groundFloorWalls(b))
		for i := range comps {
			c := &comps[i]
			if !st.Status[i].Alive() {
				continue
			}
			if aboveGround(c) {
				t.Fatalf("building %x (%s, %d floors): kind %d storey %d still up", b.ID, b.Archetype, b.Floors, c.Kind, c.Storey)
			}
			switch c.Kind {
			case KindPartition, KindDoor, KindWindowFrame, KindWindowGlass:
				t.Fatalf("building %x (%s): ground-floor kind %d left standing with nothing to hold it", b.ID, b.Archetype, c.Kind)
			}
		}
	}
	if len(archetypes) < 3 {
		t.Fatalf("only %d archetypes covered", len(archetypes))
	}
}

// Removing one interior partition piece is local: only what hangs on it
// (door leaves, the header over a door beside it) may go, never a floor,
// ceiling, roof, wall or another full-height partition.
func TestPartitionRemovalIsLocal(t *testing.T) {
	n := 0
	for _, b := range allBuildings(t)[:80] {
		comps, _ := b.AllComponents(true)
		for i := range comps {
			if comps[i].Kind != KindPartition {
				continue
			}
			_, _, fs := solveRemoving(t, b, true, []int{i})
			for _, f := range fs {
				fc := &comps[f.Index]
				header := fc.Kind == KindPartition && fc.Class == structure.Beam
				if fc.Kind != KindDoor && !header && int(f.Index) != i {
					t.Fatalf("building %x: removing partition %d brought down kind %d (reason %d)", b.ID, i, fc.Kind, f.Reason)
				}
			}
			n++
			break
		}
	}
	if n < 40 {
		t.Fatalf("only %d partitions tested", n)
	}
}

// A long hole in an eave wall (the wall the ceiling joists and rafters bear
// on) brings down the part of the ceiling and roof over it, progressively:
// every ceiling strip and roof section whose width lies over the hole
// falls (its members there have no bearing), the ones over intact wall
// stay (gen_version 4 sections; before, ceilings and roofs fell whole).
// Hip roofs are one piece and fall whole. (Losing one pier stays local:
// TestSinglePierRemovalIsLocal.)
func TestLongHoleInEaveWallDropsOnlyThePartOverIt(t *testing.T) {
	tested, kept, fell := 0, 0, 0
	for _, b := range allBuildings(t) {
		main := b.Masses[0]
		if main.Floors != 1 || !main.RidgeX || main.X1-main.X0 < 9 {
			continue
		}
		s, ok := freeSide(b, sideFront, sideBack)
		if !ok {
			continue
		}
		const holeW, nearHole = 4.2, 2.0 // a hole from one corner, longer than MaxBearingGap
		x0 := main.X0
		var hole []int
		for _, i := range wallLineOf(b, main, s, 0) {
			mn, mx := b.Components[i].Min(), b.Components[i].Max()
			if mx[0] > x0 && mn[0] < x0+holeW {
				hole = append(hole, i)
			}
		}
		comps, st, _ := solveRemoving(t, b, true, hole)
		// The hole really spans the wall pieces removed (plus openings).
		h0, h1 := math.Inf(1), math.Inf(-1)
		for _, i := range hole {
			h0, h1 = math.Min(h0, b.Components[i].Min()[0]), math.Max(h1, b.Components[i].Max()[0])
		}
		for i, c := range comps[:len(b.Components)] {
			in := c.Pos[0] > main.X0 && c.Pos[0] < main.X1 && c.Pos[2] > main.Z0 && c.Pos[2] < main.Z1
			if !in || (c.Kind != KindFloorSlab && !c.isRoofShell()) || c.Storey != 0 {
				continue
			}
			mn, mx := c.Min(), c.Max()
			up := st.Status[i].Alive()
			switch {
			case mn[0] >= h0-1e-6 && mx[0] <= h1+1e-6: // entirely over the hole
				if up {
					t.Errorf("building %x: kind %d over the %.1f m hole [%.1f, %.1f] still up", b.ID, c.Kind, h1-h0, mn[0], mx[0])
				}
				fell++
			case (mx[0] <= h0-nearHole || mn[0] >= h1+nearHole) && c.Kind != KindRoofHip:
				// Over intact wall, clear of the hole by more than a window
				// (the lintel of an opening beside the hole loses its
				// bearing and widens the hole by that opening).
				if !up {
					t.Errorf("building %x: kind %d over intact wall [%.1f, %.1f] fell (hole [%.1f, %.1f])", b.ID, c.Kind, mn[0], mx[0], h0, h1)
				}
				kept++
			}
		}
		tested++
	}
	if tested < 3 || kept == 0 || fell == 0 {
		t.Fatalf("only %d houses tested, %d parts over the hole, %d beside it", tested, fell, kept)
	}
	t.Logf("%d houses: %d ceiling / roof parts over the hole fell, %d beside it stayed up", tested, fell, kept)
}

// TestLongHoleInEaveWallBringsDownCeilingAndRoof keeps the old
// all-or-nothing expectation for one case that must still hold: a hole
// across the whole eave wall line brings everything over it down.
func TestLongHoleInEaveWallBringsDownCeilingAndRoof(t *testing.T) {
	tested := 0
	for _, b := range allBuildings(t) {
		main := b.Masses[0]
		if main.Floors != 1 || !main.RidgeX || main.X1-main.X0 < 9 {
			continue
		}
		s, ok := freeSide(b, sideFront, sideBack)
		if !ok {
			continue
		}
		mid := (main.X0 + main.X1) / 2
		hole := func(half float64) []int {
			var out []int
			for _, i := range wallLineOf(b, main, s, 0) {
				mn, mx := b.Components[i].Min(), b.Components[i].Max()
				if mx[0] > mid-half && mn[0] < mid+half {
					out = append(out, i)
				}
			}
			return out
		}
		carried := func(st *structure.State, comps []Component) (ceiling, roof bool) {
			for i, c := range comps[:len(b.Components)] {
				in := c.Pos[0] > main.X0 && c.Pos[0] < main.X1 && c.Pos[2] > main.Z0 && c.Pos[2] < main.Z1
				if !in || !st.Status[i].Alive() {
					continue
				}
				if c.Kind == KindFloorSlab {
					ceiling = true
				}
				if c.isRoofShell() {
					roof = true
				}
			}
			return
		}
		comps, st, _ := solveRemoving(t, b, true, hole(main.X1-main.X0))
		if c, r := carried(st, comps); c || r {
			t.Errorf("building %x: losing the whole eave wall left ceiling %v roof %v up", b.ID, c, r)
		}
		tested++
	}
	if tested < 3 {
		t.Fatalf("only %d houses tested", tested)
	}
}
