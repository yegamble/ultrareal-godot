package pop

import (
	"slices"
	"testing"

	"ultrareal/core/settle"
	"ultrareal/core/settlement"
	"ultrareal/core/sim"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// Reproduce the field sample in docs/reports/street-life.md, using the
// actual terrain and population factory rather than the synthetic hills.
// Log population and trip counts because the exact census can evolve.
func TestSuburbStreetLife(t *testing.T) {
	cfg := world.DefaultConfig("suburb", 7)
	g, err := terrain.New(cfg, terrain.Options{})
	if err != nil {
		t.Fatal(err)
	}
	w := sim.WorldContext{Config: cfg, Terrain: g}
	w.Settlement, err = settlement.New(t.Context(), w)
	if err != nil {
		t.Fatal(err)
	}
	v, err := Factory(t.Context(), w)
	if err != nil {
		t.Fatal(err)
	}
	m := v.(*Population).m

	homes, bedrooms, single, livingEntry := 0, 0, 0, 0
	for i, b := range m.census.blds {
		if !residential(m.census.roles[i]) {
			continue
		}
		homes++
		if b.Floors == 1 {
			single++
		}
		joined := false
		for _, d := range b.Doors {
			if d.Kind == settle.DoorFront && b.Floors == 1 && b.Rooms[d.RoomA].Type == settle.RoomLiving {
				livingEntry++
			}
			if d.RoomA < 0 || d.RoomB < 0 {
				continue
			}
			a, z := b.Rooms[d.RoomA].Type, b.Rooms[d.RoomB].Type
			if a == settle.RoomLiving && z == settle.RoomKitchen || z == settle.RoomLiving && a == settle.RoomKitchen {
				joined = true
			}
		}
		if !joined {
			t.Errorf("home %d has no direct kitchen door from the living room", i)
		}
		for k, r := range b.Rooms {
			switch r.Type {
			case settle.RoomBedroom, settle.RoomMaster:
				bedrooms++
			case settle.RoomKitchen:
			default:
				continue
			}
			if !slices.ContainsFunc(b.Windows, func(a settle.Window) bool { return a.Room == k }) {
				t.Errorf("home %d has no window in room %d", i, k)
			}
		}
	}
	if livingEntry == 0 || bedrooms == 0 {
		t.Error("missing residential layouts")
	}
	t.Logf("%d residents, %d homes, %d bedrooms, %d of %d single-storey entries open into the living room", len(m.census.people), homes, bedrooms, livingEntry, single)

	trips := map[Purpose]int{}
	visits := 0
	for day := int64(120); day < 127; day++ {
		for _, tr := range m.traffic(day).trips {
			trips[tr.purpose]++
		}
		for i, p := range m.census.people {
			if p.Carer >= 0 {
				continue
			}
			var plan Plan
			if err := m.planDay(i, day, &plan); err != nil {
				t.Fatal(err)
			}
			for _, s := range plan.segs[:plan.n] {
				if s.purpose == PurAppointment && s.act == ActTalking {
					visits++
				}
			}
		}
	}
	for _, purpose := range []Purpose{PurWork, PurErrand, PurLeisure, PurAppointment} {
		t.Logf("%s driving round trips %d", PurposeNames[purpose], trips[purpose])
		if trips[purpose] == 0 {
			t.Errorf("no drives for %s", PurposeNames[purpose])
		}
	}
	t.Logf("%d private consultations", visits)
	if visits < trips[PurAppointment] {
		t.Error("missing private visit after parking")
	}
	for _, a := range m.clinics {
		in := m.rooms.get(int(a.bld))
		if in.consult < 0 {
			t.Fatal("no separate room at the sample clinic")
		}
		viaHall := *in
		viaHall.adjacent = nil
		before := viaHall.leg(int16(a.idx), in.consult+1)
		after := in.leg(int16(a.idx), in.consult+1)
		t.Logf("clinic %d, waiting to consultation %.2f m via hall, %.2f m through shared door", a.bld, before.length(), after.length())
		if after.length() >= before.length() {
			t.Error("patient still detours through hall")
		}
	}
}
