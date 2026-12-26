package pop

import (
	"fmt"
	"math"
	"math/rand/v2"
	"reflect"
	"sync"
	"testing"

	"ultrareal/core/settle"
)

// groundOf returns the graded ground height function of a test seed.
func groundOf(m *Model, seed uint64) func(x, z float64) float64 {
	base := hills(seed)
	return func(x, z float64) float64 { return m.plan.Height(x, z, base(x, z)) }
}

// checkPosition verifies that a state's position is physically valid:
// indoors inside a room (or a doorway) of its building at floor / furniture
// level, outdoors on the ground and never inside a building footprint.
func checkPosition(m *Model, ground func(x, z float64) float64, st State) error {
	if st.Away {
		return nil
	}
	p := st.Pos
	if st.Building >= 0 {
		b := m.plan.Buildings()[st.Building]
		if st.Room < 0 || int(st.Room) >= len(b.Rooms) {
			return fmt.Errorf("indoors in building %d without a room", st.Building)
		}
		r := b.Rooms[st.Room]
		ly := p[1] - b.Origin[1]
		top := 1.2
		if st.Activity == ActWalking {
			top = 3.3 // stairs
		}
		lx, lz := worldToLocal(b.Origin, b.Yaw, p[0], p[2])
		low := r.Floor - 0.05
		if st.Activity == ActWalking && inDoorway(b, int(st.Room), lx, lz) {
			low = r.Floor - 0.4 // the step down to the ground outside the door
		}
		if ly < low || ly > r.Floor+top {
			return fmt.Errorf("indoors at height %.2f, room floor %.2f (activity %d)", ly, r.Floor, st.Activity)
		}
		const eps = 0.01
		if lx >= r.X0-eps && lx <= r.X1+eps && lz >= r.Z0-eps && lz <= r.Z1+eps {
			return nil
		}
		if st.Activity == ActWalking && inDoorway(b, int(st.Room), lx, lz) {
			return nil
		}
		if st.Activity == ActWalking && onStair(m, st.Building, lx, lz) {
			return nil
		}
		return fmt.Errorf("indoors outside room %d (%s) of building %d: local (%.2f, %.2f) room [%.2f,%.2f]x[%.2f,%.2f] activity %d",
			st.Room, r.Type, st.Building, lx, lz, r.X0, r.X1, r.Z0, r.Z1, st.Activity)
	}
	if bi := m.bix.at(p[0], p[2], 0); bi >= 0 {
		return fmt.Errorf("outdoors inside the footprint of building %d at (%.2f, %.2f) activity %d", bi, p[0], p[2], st.Activity)
	}
	g := ground(p[0], p[2])
	tol := 0.35
	if st.Activity == ActSitting {
		tol = 0.55
	}
	for _, ps := range m.graph.parks {
		if st.Activity == ActWalking && ps.sit && vec3(p).distXZ(ps.pos) < 1.2 {
			tol = 0.55 // getting up from / sitting down on a bench
		}
	}
	if math.Abs(p[1]-g) > tol {
		return fmt.Errorf("outdoors at height %.2f, ground %.2f (activity %d)", p[1], g, st.Activity)
	}
	return nil
}

// inDoorway reports whether local (x, z) lies in the opening of a door of
// room ri (including the step outside an exterior door).
func inDoorway(b *settle.Building, ri int, x, z float64) bool {
	for _, d := range b.Doors {
		if d.RoomA != ri && d.RoomB != ri {
			continue
		}
		along, across := x, z
		if d.Axis == 1 {
			along, across = z, x
		}
		if along >= d.A-0.01 && along <= d.B+0.01 && math.Abs(across-d.Line) <= 1.0 {
			return true
		}
	}
	return false
}

// onStair reports whether local (x, z) is over a stair flight.
func onStair(m *Model, bi int32, x, z float64) bool {
	interior, _ := m.plan.Buildings()[bi].Interior()
	for _, c := range interior {
		if c.Kind != settle.KindStair {
			continue
		}
		mn, mx := c.Min(), c.Max()
		if x >= mn[0]-0.05 && x <= mx[0]+0.05 && z >= mn[2]-0.5 && z <= mx[2]+0.5 {
			return true
		}
	}
	return false
}

func TestCensusPlausibleAndDeterministic(t *testing.T) {
	for _, s := range testSeeds {
		m := testModel(t, s)
		c := m.Census()
		homes := 0
		for bi, role := range c.roles {
			if residential(role) {
				homes++
			}
			if (c.byBuilding[bi] >= 0) != residential(role) {
				t.Fatalf("seed %d: building %d (%q) occupancy mismatch", s, bi, role)
			}
		}
		if c.Residents() == 0 || c.Households() != homes {
			t.Fatalf("seed %d: %d residents in %d households for %d houses", s, c.Residents(), c.Households(), len(m.plan.Buildings()))
		}
		if c.unreached != 0 {
			t.Errorf("seed %d: %d houses without a walkable entrance", s, c.unreached)
		}
		ids := map[uint64]bool{}
		for hi := range c.households {
			h := c.households[hi]
			if h.N < 1 || h.N > 5 {
				t.Fatalf("household of %d", h.N)
			}
			members := c.people[h.First : h.First+int32(h.N)]
			var adults, kids, toddlers int
			maxAdult := 0
			for _, p := range members {
				if ids[uint64(p.ID)] {
					t.Fatalf("duplicate person id %#x", p.ID)
				}
				ids[uint64(p.ID)] = true
				switch {
				case p.Age < 5:
					toddlers++
				case p.Age < 18:
					kids++
				default:
					adults++
					maxAdult = max(maxAdult, int(p.Age))
				}
				if p.Speed < 0.8 || p.Speed > 1.65 {
					t.Errorf("walking speed %.2f", p.Speed)
				}
				if p.Wake < 5.5 || p.Wake > 8.5 || p.Bed < 19.5 || p.Bed > 25 {
					t.Errorf("wake %.1f bed %.1f", p.Wake, p.Bed)
				}
				if (p.Age < 5) != (p.Occ == OccChild) || (p.Age >= 5 && p.Age < 18) != (p.Occ == OccPupil) {
					t.Errorf("age %d occupation %s", p.Age, OccupationNames[p.Occ])
				}
			}
			if adults == 0 {
				t.Fatalf("household without adults: %+v", members)
			}
			for _, p := range members {
				if p.Age < 18 && maxAdult-int(p.Age) < 18 {
					t.Errorf("child %d with oldest adult %d", p.Age, maxAdult)
				}
				if p.Carer >= 0 {
					cr := members[p.Carer]
					if cr.Age < 18 || cr.Occ == OccCommuter || cr.Occ == OccStudent {
						t.Errorf("young child cared for by %d-year-old %s", cr.Age, OccupationNames[cr.Occ])
					}
				} else if p.Age < 5 {
					t.Errorf("young child without carer")
				}
			}
		}
		// Rebuilding from scratch gives the same people and identities.
		m2 := newTestModel(s, testSky)
		if !reflect.DeepEqual(c.roles, m2.census.roles) || !reflect.DeepEqual(c.people, m2.census.people) || !reflect.DeepEqual(c.households, m2.census.households) {
			t.Fatalf("seed %d: census differs between builds", s)
		}
		for i := range c.people {
			a, b := c.Identity(i), m2.census.Identity(i)
			if a != b {
				t.Fatalf("identity differs: %+v vs %+v", a, b)
			}
			if a.HeightM < 0.5 || a.HeightM > 2.1 || a.Name == "" || a.Home == 0 {
				t.Fatalf("implausible identity %+v", a)
			}
		}
	}
}

func TestPopulationScalesWithDensity(t *testing.T) {
	plan := testModel(t, 42).plan
	base := hills(42)
	count := func(d float64) int {
		cfg := testConfig(42)
		cfg.PopulationDensity = d
		m := NewModel(cfg, plan, func(x, z float64) float64 { return plan.Height(x, z, base(x, z)) }, testSky)
		return m.census.Residents()
	}
	lo, mid, hi := count(0), count(0.5), count(1)
	if !(lo < mid && mid < hi) || lo < len(plan.Buildings()) {
		t.Fatalf("residents for density 0 / 0.5 / 1: %d / %d / %d (%d houses)", lo, mid, hi, len(plan.Buildings()))
	}
	t.Logf("residents for density 0 / 0.5 / 1: %d / %d / %d (%d houses)", lo, mid, hi, len(plan.Buildings()))
}

// TestStatesOrderAndGoroutineIndependent evaluates every resident at many
// times sequentially on one model and concurrently, in shuffled order, on
// a fresh one (cold caches): results must be identical.
func TestStatesOrderAndGoroutineIndependent(t *testing.T) {
	s := uint64(1234)
	a := newTestModel(s, testSky)
	b := newTestModel(s, testSky)
	type q struct {
		i int
		t float64
	}
	var qs []q
	for i := range a.census.people {
		for k := range 12 {
			qs = append(qs, q{i, float64(k)*7919 + float64(i%7)*600})
		}
	}
	want := make([]State, len(qs))
	for k, x := range qs {
		st, err := a.StateAt(x.i, x.t)
		if err != nil {
			t.Fatal(err)
		}
		want[k] = st
	}
	order := rand.New(rand.NewPCG(1, 2)).Perm(len(qs))
	got := make([]State, len(qs))
	var wg sync.WaitGroup
	const workers = 8
	for w := range workers {
		wg.Go(func() {
			for j := w; j < len(order); j += workers {
				k := order[j]
				st, err := b.StateAt(qs[k].i, qs[k].t)
				if err != nil {
					t.Error(err)
					return
				}
				got[k] = st
			}
		})
	}
	wg.Wait()
	for k := range qs {
		if got[k] != want[k] {
			t.Fatalf("query %d (resident %d, t %.0f): %+v vs %+v", k, qs[k].i, qs[k].t, got[k], want[k])
		}
	}
}

// TestWeekPlausibility samples every resident through a simulated week.
func TestWeekPlausibility(t *testing.T) {
	seeds, days, step := testSeeds, 7, 60.0
	if raceEnabled || testing.Short() {
		seeds, days, step = testSeeds[:1], 2, 300.0
	}
	for _, s := range seeds {
		t.Run(fmt.Sprint(s), func(t *testing.T) {
			m := testModel(t, s)
			ground := groundOf(m, s)
			off := m.sky.CalendarOffset()
			c := m.census
			var weekdayCommuterDays, commuterWorkDays, pupilDays, pupilSchoolDays, visits, leisure, errands int
			for i := range c.people {
				p := c.people[i]
				sleepByNight := map[int]float64{}
				for d := range days {
					day := dayOf(off) + int64(d)
					t0 := float64(day)*daySeconds + dayStartH*3600 - off // sim time of the day start
					var plan Plan
					if err := m.planDay(i, day, &plan); err != nil {
						t.Fatal(err)
					}
					var attending float64
					var prev State
					for k := 0; float64(k)*step < daySeconds; k++ {
						tt := t0 + float64(k)*step
						st, err := m.StateAt(i, tt)
						if err != nil {
							t.Fatal(err)
						}
						if err := checkPosition(m, ground, st); err != nil {
							t.Fatalf("resident %d (age %d %s) day %d %.2f h: %v", i, p.Age, OccupationNames[p.Occ], d, dayStartH+float64(k)*step/3600, err)
						}
						if st.Away && st.Purpose != PurWork && st.Purpose != PurSchool && st.Purpose != PurErrand && st.Purpose != PurDisplaced && st.Purpose != PurAway {
							t.Fatalf("away flag with purpose %s", PurposeNames[st.Purpose])
						}
						if !st.Away && st.Activity != ActWalking {
							switch st.Purpose {
							case PurSchool, PurErrand, PurAppointment:
								want := school
								if st.Purpose == PurErrand {
									want = shop
								}
								if st.Purpose == PurAppointment {
									want = clinic
								}
								if st.Building < 0 || c.roles[st.Building] != want {
									t.Fatalf("purpose %s outside %s", PurposeNames[st.Purpose], want)
								}
							case PurAway:
								t.Fatal("away purpose on the map")
							}
						}
						if st.Activity == ActSleeping {
							night := int(math.Floor((tt + off - 16*3600) / daySeconds))
							sleepByNight[night] += step
							if st.Building != c.households[p.Household].Building {
								t.Fatalf("sleeping outside home")
							}
						}
						h := dayStartH + float64(k)*step/3600
						// Local desks and classrooms now count toward attendance.
						if (st.Away || (st.Building >= 0 && st.Building == p.destination.bld && p.destination.kind == anSpot)) && (st.Purpose == PurSchool || st.Purpose == PurWork) && h >= 9 && h < 15 {
							attending += step
						}
						if k > 0 {
							lim := 1.75*step + 0.6
							// Only seconds actually spent in a moving car have a higher limit.
							for j := prev.Index; j <= st.Index; j++ {
								s := &plan.segs[j]
								if s.ride != nil {
									seconds := math.Min(tt+off, s.t1-boardTime) - math.Max(tt+off-step, s.t0+boardTime)
									lim += math.Max(0, seconds) * (cruise - 1.75)
								}
							}
							if d := vec3(st.Pos).dist(vec3(prev.Pos)); d > lim {
								t.Fatalf("resident %d moved %.1f m in %.0f s (%+v -> %+v)", i, d, step, prev, st)
							}
						}
						if k > 0 && st.Purpose != prev.Purpose {
							switch st.Purpose {
							case PurVisit:
								visits++
							case PurLeisure:
								leisure++
							case PurErrand:
								errands++
							}
						}
						prev = st
					}
					if m.Weekday(day) < 5 {
						switch p.Occ {
						case OccCommuter:
							weekdayCommuterDays++
							if attending >= 5*3600 {
								commuterWorkDays++
							}
						case OccPupil:
							pupilDays++
							if attending >= 5*3600 {
								pupilSchoolDays++
							}
						}
					}
				}
				// Full nights only (the first and last are cut by the window).
				first := int(math.Floor((float64(dayOf(off))*daySeconds+dayStartH*3600-16*3600)/daySeconds)) + 1
				for n := first; n < first+days-1; n++ {
					if sl := sleepByNight[n]; sl < 6*3600 {
						t.Errorf("resident %d (age %d %s) slept %.1f h in night %d", i, p.Age, OccupationNames[p.Occ], sl/3600, n-first)
					}
				}
			}
			t.Logf("commuters working on %d/%d weekdays, pupils at school on %d/%d; visits %d leisure %d errands %d",
				commuterWorkDays, weekdayCommuterDays, pupilSchoolDays, pupilDays, visits, leisure, errands)
			if weekdayCommuterDays > 0 && float64(commuterWorkDays) < 0.8*float64(weekdayCommuterDays) {
				t.Errorf("only %d of %d commuter weekdays spent at work", commuterWorkDays, weekdayCommuterDays)
			}
			if pupilDays > 0 && float64(pupilSchoolDays) < 0.85*float64(pupilDays) {
				t.Errorf("only %d of %d pupil weekdays spent at school", pupilSchoolDays, pupilDays)
			}
			if days == 7 && (visits == 0 || leisure == 0 || errands == 0) {
				t.Errorf("no variety: visits %d leisure %d errands %d", visits, leisure, errands)
			}
		})
	}
}

// TestPlansContinuous checks every day plan: segments tile the day, every
// walk starts where the previous stay was and ends where the next begins,
// and each day ends where the next one starts (nobody teleports, also not
// between samples).
func TestPlansContinuous(t *testing.T) {
	days := 7
	if raceEnabled || testing.Short() {
		days = 2
	}
	most := 0
	defer func() {
		t.Logf("longest plan: %d segments (capacity %d)", most, maxSegs)
		if most > maxSegs-10 {
			t.Errorf("plans use %d of %d segments: raise maxSegs", most, maxSegs)
		}
	}()
	for _, s := range testSeeds {
		m := testModel(t, s)
		off := m.sky.CalendarOffset()
		for i := range m.census.people {
			var pl Plan
			var lastEnd State
			for d := range days + 1 {
				day := dayOf(off) + int64(d)
				if err := m.planDay(i, day, &pl); err != nil {
					t.Fatal(err)
				}
				most = max(most, pl.n)
				start := float64(day)*daySeconds + dayStartH*3600
				if pl.segs[0].t0 != start || pl.segs[pl.n-1].t1 != start+daySeconds {
					t.Fatalf("plan of day %d covers [%.0f, %.0f), want [%.0f, %.0f)", d, pl.segs[0].t0, pl.segs[pl.n-1].t1, start, start+daySeconds)
				}
				for k := 0; k < pl.n; k++ {
					sg := pl.segs[k]
					if k > 0 && sg.t0 != pl.segs[k-1].t1 {
						t.Fatalf("gap between segments %d and %d", k-1, k)
					}
					if sg.walk && (sg.speed < 0.7 || sg.speed > 1.75) {
						t.Fatalf("walking speed %.2f", sg.speed)
					}
					before, err := m.stateIn(i, &pl, sg.t0-1e-6)
					if err != nil {
						t.Fatal(err)
					}
					after, err := m.stateIn(i, &pl, sg.t0+1e-6)
					if err != nil {
						t.Fatal(err)
					}
					if k > 0 && vec3(before.Pos).dist(vec3(after.Pos)) > 0.01+0.6*boolF(m.census.people[i].Carer >= 0) {
						t.Fatalf("resident %d jumps %.2f m at segment %d (%+v -> %+v)", i, vec3(before.Pos).dist(vec3(after.Pos)), k, before, after)
					}
				}
				first, err := m.stateIn(i, &pl, start+1e-6)
				if err != nil {
					t.Fatal(err)
				}
				if d > 0 && vec3(first.Pos).dist(vec3(lastEnd.Pos)) > 0.01 {
					t.Fatalf("resident %d jumps %.2f m at midnight+4h of day %d", i, vec3(first.Pos).dist(vec3(lastEnd.Pos)), d)
				}
				if lastEnd, err = m.stateIn(i, &pl, start+daySeconds-1e-6); err != nil {
					t.Fatal(err)
				}
			}
		}
	}
}

// rainySky rains heavily all the time.
type rainySky struct{ FixedSky }

func (rainySky) Rain(float64) float64 { return 1 }

// TestWeatherAndDaylight: in heavy rain nobody goes for a leisure walk
// and fewer people run errands; leisure walks only happen in daylight
// (FixedSky: sun up 06:00-18:00).
func TestWeatherAndDaylight(t *testing.T) {
	count := func(m *Model) (leisure, errands int) {
		off := m.sky.CalendarOffset()
		var pl Plan
		for i := range m.census.people {
			for d := range 7 {
				day := dayOf(off) + int64(d)
				if err := m.planDay(i, day, &pl); err != nil {
					t.Fatal(err)
				}
				midnight := float64(day) * daySeconds
				for k := 0; k < pl.n; k++ {
					sg := pl.segs[k]
					if !sg.walk || sg.a.kind != anSpot {
						continue // count departures from home
					}
					switch sg.purpose {
					case PurLeisure:
						leisure++
						if h := (sg.t0 - midnight) / 3600; h < 7.5 || h > 18.3 {
							t.Errorf("leisure walk at %.1f h", h)
						}
					case PurErrand:
						errands++
					}
				}
			}
		}
		return leisure, errands
	}
	dl, de := count(newTestModel(42, testSky))
	wl, we := count(newTestModel(42, rainySky{testSky}))
	t.Logf("dry week: %d leisure walks, %d errands; rainy week: %d, %d", dl, de, wl, we)
	if dl == 0 || wl != 0 || float64(we) > 0.75*float64(de) {
		t.Fatalf("dry: %d leisure / %d errands, rain: %d / %d", dl, de, wl, we)
	}
}

func boolF(b bool) float64 {
	if b {
		return 1
	}
	return 0
}
