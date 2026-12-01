package settle

import "testing"

// Plausible circulation: a garage never opens into a bedroom, bathroom or
// WC, and ground-floor wings are never reached through a bedroom.
func TestDoorTopology(t *testing.T) {
	private := map[RoomType]bool{RoomBedroom: true, RoomMaster: true, RoomBathroom: true, RoomWC: true}
	for _, b := range allBuildings(t) {
		for _, d := range b.Doors {
			if d.RoomA < 0 || d.RoomB < 0 {
				continue
			}
			a, c := b.Rooms[d.RoomA], b.Rooms[d.RoomB]
			if (a.Type == RoomGarage && private[c.Type]) || (c.Type == RoomGarage && private[a.Type]) {
				t.Errorf("building %x: garage opens into a %s", b.ID, map[bool]RoomType{true: c.Type, false: a.Type}[a.Type == RoomGarage])
			}
			if a.Mass != c.Mass && a.Storey == 0 && (private[a.Type] && a.Mass == 0 || private[c.Type] && c.Mass == 0) {
				t.Errorf("building %x: wing reached through a %s/%s", b.ID, a.Type, c.Type)
			}
		}
	}
}

// Key furniture per room type: beds in bedrooms, toilet + basin in
// bathrooms and WCs, sink/stove/fridge in kitchens, a sofa in living rooms.
func TestRoomsFurnished(t *testing.T) {
	type tally struct{ ok, n int }
	got := map[RoomType]*tally{}
	for _, b := range allBuildings(t) {
		tail, _ := b.Interior()
		has := make([]map[ComponentKind]int, len(b.Rooms))
		for i := range has {
			has[i] = map[ComponentKind]int{}
		}
		for _, c := range tail {
			if c.Room >= 0 {
				has[c.Room][c.Kind]++
			}
		}
		for i, r := range b.Rooms {
			var ok bool
			switch r.Type {
			case RoomBedroom, RoomMaster:
				ok = has[i][KindBed] > 0
			case RoomBathroom, RoomWC:
				ok = has[i][KindFixture] >= 2
			case RoomKitchen:
				ok = has[i][KindFixture] >= 3
			case RoomLiving:
				ok = has[i][KindSofa] > 0
			default:
				continue
			}
			if got[r.Type] == nil {
				got[r.Type] = &tally{}
			}
			got[r.Type].n++
			if ok {
				got[r.Type].ok++
			}
		}
	}
	for _, rt := range []RoomType{RoomBedroom, RoomMaster, RoomBathroom, RoomWC, RoomKitchen, RoomLiving} {
		c := got[rt]
		if c == nil {
			continue
		}
		t.Logf("%-15s %3d/%3d furnished", rt, c.ok, c.n)
		if float64(c.ok) < 0.97*float64(c.n) {
			t.Errorf("%s: only %d of %d furnished", rt, c.ok, c.n)
		}
	}
}
