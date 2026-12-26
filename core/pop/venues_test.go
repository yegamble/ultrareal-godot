package pop

import (
	"fmt"
	"math"
	"strconv"
	"testing"

	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/terrain"
)

// Cross-check the presentation table, physical addresses and the actual day
// plans, including weekends, by following all residents over the same week.
func TestLocalLife(t *testing.T) {
	// Vary the number and capacity of schools, cafés, shops and offices.
	for _, seed := range []uint64{7, 42, 1234, 2841, 97103} {
		t.Run(strconv.FormatUint(seed, 10), func(t *testing.T) {
			checkLocalWeek(t, testModel(t, seed))
		})
	}
}

func checkLocalWeek(t *testing.T, m *Model) {
	c := m.census
	summary := c.summary(m.graph, 128)
	lots := map[string]int{}
	for bi, role := range c.roles {
		key := strconv.FormatUint(uint64(c.blds[bi].ID), 10)
		if summary.BuildingRoles[key] != role || residential(role) != (c.byBuilding[bi] >= 0) {
			t.Fatalf("building %s, role %q, household %d", key, role, c.byBuilding[bi])
		}
		lots[role]++
	}
	for _, role := range []string{owner, rental, abandoned, vacant, office, shop, cafe, school, clinic} {
		if lots[role] == 0 {
			t.Fatalf("missing %q in %v", role, lots)
		}
	}
	if lots[abandoned]+lots[vacant] != summary.VacantHouses {
		t.Fatalf("vacancy count %d, lots %v", summary.VacantHouses, lots)
	}

	var shifts, saturday int
	stops := map[Purpose]int{}
	for day := int64(120); day < 127; day++ {
		taken := map[anchor][]seg{}
		for pi, p := range c.people {
			if p.Carer >= 0 { // accompanies the adult
				continue
			}
			var plan Plan
			if err := m.planDay(pi, day, &plan); err != nil {
				t.Fatal(err)
			}
			for _, s := range plan.segs[:plan.n] {
				if s.walk || s.a.kind != anSpot || residential(c.roles[s.a.bld]) {
					continue
				}
				role := c.roles[s.a.bld]
				if role == vacant || role == abandoned {
					t.Fatalf("resident %d in %s building", pi, role)
				}
				for _, other := range taken[s.a] {
					if other.t0 < s.t1 && s.t0 < other.t1 {
						t.Fatalf("double-booked %s spot %+v", role, s.a)
					}
				}
				taken[s.a] = append(taken[s.a], s)
				if s.purpose == PurWork {
					if s.a != p.destination || s.act != ActWorking {
						t.Fatalf("worker %d at wrong seat %+v", pi, s)
					}
					shifts++
					continue
				}
				want := map[Purpose]string{PurSchool: school, PurErrand: shop, PurLeisure: cafe, PurAppointment: clinic}
				if want[s.purpose] != role {
					t.Fatalf("purpose %s in %s", PurposeNames[s.purpose], role)
				}
				mid := (s.t0+s.t1)/2 - m.sky.CalendarOffset()
				served := false
				for _, staff := range m.venues[s.a.bld].staff {
					w, err := m.StateAt(int(staff), mid)
					if err != nil {
						t.Fatal(err)
					}
					served = served || (w.Building == s.a.bld && w.Activity == ActWorking)
				}
				if !served {
					t.Fatalf("resident %d at unstaffed %s, day %d, time %.2f", pi, role, day, math.Mod(mid, daySeconds)/3600)
				}
				stops[s.purpose]++
				if m.Weekday(day) == 5 {
					saturday++
				}
			}
		}
	}
	t.Logf("%d residents, lots %v, %d shifts, %d school days, %d shop trips, %d cafe visits, %d appointments, %d Saturday visits", c.Residents(), lots, shifts, stops[PurSchool], stops[PurErrand], stops[PurLeisure], stops[PurAppointment], saturday)
	if shifts == 0 || saturday == 0 || len(stops) != 4 {
		t.Fatal("not all local activities happened this week")
	}
}

func TestDamagedVenue(t *testing.T) {
	m := newTestModel(42, testSky)
	src := &fakeStructures{}
	p := New(m, src, 128)
	bi := m.shops[0].bld
	staff := int(m.venues[bi].staff[0])
	id := m.census.blds[bi].ID
	noon := float64(126-m.dow0)*daySeconds + 12*3600 - m.sky.CalendarOffset() // Monday
	var rec recorder
	for k, integrity := range []float64{1, 0.1, 1} {
		src.set(id, integrity)
		tt := noon + float64(k)
		p.Advance(tt, 1, 0.1, sim.ViewerState{}, rec.emit)
		st, err := p.stateCached(staff, tt)
		if err != nil {
			t.Fatal(err)
		}
		if (st.Building == bi) != (integrity >= Uninhabitable) || p.Stats().Displaced != 0 {
			t.Fatalf("shop %d integrity %.1f worker %+v", bi, integrity, st)
		}
	}
}

type settledPlan struct {
	sim.Settlement
	plan *settle.Plan
}

func (s settledPlan) Plan() *settle.Plan { return s.plan }

func TestLegacyCensus(t *testing.T) {
	m := testModel(t, 42)
	id := m.census.blds[m.shops[0].bld].ID
	// Before mixed use a household lived in what would now be a shop.
	b := []byte(fmt.Sprintf(`{"v":1,"displaced":[{"building":"%d","since":100}]}`, id))
	g, err := terrain.New(m.cfg, terrain.Options{})
	if err != nil {
		t.Fatal(err)
	}
	for range 2 {
		v, err := Factory(t.Context(), sim.WorldContext{Config: m.cfg, Terrain: g, Settlement: settledPlan{plan: m.plan}, PopulationState: b})
		if err != nil {
			t.Fatal(err)
		}
		p := v.(*Population)
		if err := p.RestoreState(b); err != nil {
			t.Fatal(err)
		}
		ds := p.m.Displacements()
		c := p.m.census
		if c.mixed || len(ds) != 1 || c.blds[c.households[ds[0].Household].Building].ID != id {
			t.Fatalf("legacy household lost at %d", id)
		}
		b, err = p.MarshalState()
		if err != nil {
			t.Fatal(err)
		}
	}
}
