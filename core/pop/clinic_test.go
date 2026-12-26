package pop

import (
	"math"
	"testing"
)

// Check actual plans rather than the layout tags alone. Follow the
// patient from the waiting-room seat and back to it before departure.
func TestClinicConsultation(t *testing.T) {
	visits := 0
	for _, seed := range testSeeds {
		m := testModel(t, seed)
		for day := int64(120); day < 127; day++ {
			for pi, p := range m.census.people {
				if p.Carer >= 0 {
					continue
				}
				var plan Plan
				if err := m.planDay(pi, day, &plan); err != nil {
					t.Fatal(err)
				}
				for k, s := range plan.segs[:plan.n] {
					if s.purpose != PurAppointment || s.act != ActTalking {
						continue
					}
					if k < 2 || k+2 >= plan.n {
						t.Fatal("missing check-in")
					}
					wait, returnToDesk := plan.segs[k-2], plan.segs[k+2]
					if wait.a != returnToDesk.a || wait.act != ActSitting || wait.t1-wait.t0 != 180 || returnToDesk.t1-returnToDesk.t0 != 60 {
						t.Fatal("missing waiting or checkout")
					}
					in := m.rooms.get(int(s.a.bld))
					visitor := in.spots[s.a.idx]
					if visitor.room == in.spots[wait.a.idx].room {
						t.Fatal("consultation still in waiting room")
					}
					for _, walk := range []seg{plan.segs[k-1], plan.segs[k+1]} {
						if !walk.walk || walk.length <= 0 {
							t.Fatal("patient must walk between rooms")
						}
						for cal := walk.t0; cal < walk.t1; cal += 0.1 {
							st, err := m.stateIn(pi, &plan, cal)
							if err != nil || st.Activity != ActWalking || st.Building != s.a.bld {
								t.Fatalf("lost patient %+v, %v", st, err)
							}
						}
					}
					clinician := m.venues[s.a.bld].staff[0]
					onDuty, err := m.StateAt(int(clinician), (s.t0+s.t1)/2-m.sky.CalendarOffset())
					if err != nil || onDuty.Activity != ActWorking || onDuty.Room != visitor.room || onDuty.Building != s.a.bld {
						t.Fatalf("unattended consultation %+v %v", onDuty, err)
					}
					h, _ := heading(visitor.pos, onDuty.Pos)
					if math.Abs(turn(h, visitor.heading)) > 0.001 || math.Abs(turn(h+math.Pi, onDuty.Heading)) > 0.001 || math.Abs(visitor.pos.distXZ(onDuty.Pos)-1.2) > 0.001 {
						t.Fatal("misaligned consultation positions")
					}
					visits++
				}
			}
		}
	}
	if visits == 0 {
		t.Fatal("no private consultations")
	}
	t.Logf("%d separate consultations", visits)
}
