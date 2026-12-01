package settle

import (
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
// on) brings down the ceiling and roof it carried: their members over the
// hole have no bearing. (Losing one pier stays local:
// TestSinglePierRemovalIsLocal.)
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
		comps, st, _ := solveRemoving(t, b, true, hole(2.5))
		if c, r := carried(st, comps); c || r {
			t.Errorf("building %x: a %.1f m hole in the eave wall left ceiling %v roof %v up", b.ID, 5.0, c, r)
		}
		tested++
	}
	if tested < 3 {
		t.Fatalf("only %d houses tested", tested)
	}
}
