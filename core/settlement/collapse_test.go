package settlement

import (
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
)

// Regression (verification-1 §2, milestone run): the client destroys every
// ground-floor exterior wall piece (kind wall, centre below 2.8 m, not
// interior), one ComponentDestroyed each. Every house loses its ceiling,
// roof and upper storeys, and no stud partition, door leaf or window frame
// is left on the ground floor for the falling roof to rest on.
func TestMilestoneDemolitionThroughLayer(t *testing.T) {
	l := newTestLayer(t, newMemLayer(), nil)
	n := 0
	for bi, b := range l.plan.Buildings() {
		if bi%3 != 0 {
			continue // a third of the neighbourhood keeps the test quick
		}
		wc := l.wire(bi)
		for i, c := range wc.head {
			if c.Kind == uint8(settle.KindWall) && c.Pos[1] < 2.8 && c.Flags&settle.FlagInterior == 0 {
				if _, err := l.ApplyEvent(&proto.Event{Kind: proto.EvComponentDestroyed, Building: uint64(b.ID), Component: uint32(i), Value: 150}); err != nil {
					t.Fatal(err)
				}
			}
		}
		st := l.blds[b.ID].st
		for i, c := range wc.all {
			if !st.Status[i].Alive() {
				continue
			}
			switch settle.ComponentKind(c.Kind) {
			case settle.KindFloorSlab, settle.KindRoofPitched, settle.KindRoofHip, settle.KindPartition, settle.KindDoor, settle.KindWindowFrame, settle.KindWindowGlass:
				t.Fatalf("building %x (%s): kind %d at y %.2f still standing", b.ID, b.Archetype, c.Kind, c.Pos[1])
			case settle.KindWall:
				if c.Pos[1] > 2.8 {
					t.Fatalf("building %x: upper wall still standing", b.ID)
				}
			}
		}
		n++
	}
	if n < 10 {
		t.Fatalf("only %d buildings", n)
	}
}
