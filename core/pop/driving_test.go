package pop

import (
	"math"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/sim"
)

// Exercise the whole outing, including the two foot connections in each
// direction, over a full work week and weekend. No frame stepping required.
func TestDriveRoundTrips(t *testing.T) {
	seeds := testSeeds
	if raceEnabled || testing.Short() {
		seeds = seeds[:1]
	}
	counts := make(map[Purpose]int)
	var peak, accel, maxYaw float64
	for _, seed := range seeds {
		m := testModel(t, seed)
		ground := groundOf(m, seed)
		for day := int64(120); day < 127; day++ {
			d := m.traffic(day)
			for i := range d.trips {
				tr := &d.trips[i]
				counts[tr.purpose]++
				if m.census.people[tr.pi].Age < 18 {
					t.Fatal("underage driver")
				}
				for _, other := range d.trips[:i] {
					if (tr.home == other.home || tr.venue == other.venue) && tr.out[0].t0 < other.back[2].t1 && other.out[0].t0 < tr.back[2].t1 {
						t.Fatal("double booking")
					}
				}
				var pl Plan
				if err := m.planDay(tr.pi, day, &pl); err != nil {
					t.Fatal(err)
				}
				at := func(cal float64) State {
					st, err := m.stateIn(tr.pi, &pl, cal)
					if err != nil {
						t.Fatal(err)
					}
					return st
				}
				for dir, legs := range [2][3]seg{tr.out, tr.back} {
					walk, ride, enter := legs[0], legs[1], legs[2]
					if st := at(walk.t0 + 0.001); st.Building != walk.a.bld || st.Activity != ActWalking {
						t.Fatalf("departure from room %+v", st)
					}
					if st := at(enter.t1 + 0.001); st.Building != enter.b.bld || st.Room < 0 || st.InCar {
						t.Fatalf("failed arrival %+v", st)
					}
					for _, ts := range []float64{walk.t0, ride.t0, ride.t1, enter.t1} {
						if d := vec3(at(ts - 0.001).Pos).dist(at(ts + 0.001).Pos); d > 0.01 {
							t.Fatalf("jump %.3f m", d)
						}
					}
					for _, s := range []seg{walk, enter} {
						for cal := s.t0 + 0.01; cal < s.t1; cal += 0.2 {
							st := at(cal)
							if st.InCar || st.Activity != ActWalking {
								t.Fatal("missing connection")
							}
							if err := checkPosition(m, ground, st); err != nil {
								t.Fatalf("seed %d %v", seed, err)
							}
						}
					}
					rt := ride.ride
					if rt.sample(0).v != 0 || rt.sample(rt.duration()).v != 0 || rt.sample(rt.pts[rt.back].t).v != 0 {
						t.Fatal("rolling stop")
					}
					prev := rt.sample(0)
					for dt := 0.1; dt < rt.duration(); dt += 0.1 {
						cur := rt.sample(dt)
						peak = math.Max(peak, math.Abs(cur.v))
						accel = math.Max(accel, math.Abs(cur.v-prev.v)*10)
						maxYaw = math.Max(maxYaw, math.Abs(turn(prev.angle, cur.angle))*10)
						if cur.p.dist(prev.p) > 0.901 || math.Abs(cur.v-prev.v) > 0.261 || math.Abs(cur.v) > cruise+1e-6 {
							t.Fatal("unphysical movement")
						}
						if (dt < rt.pts[rt.back].t) != (cur.v < 0) {
							t.Fatal("wrong gear")
						}
						if dt > rt.pts[rt.back].t && dt < rt.pts[len(rt.pts)-17].t && m.plan.Surface(cur.p[0], cur.p[2]) != settle.SurfaceAsphalt {
							t.Fatal("off road")
						}
						cal := ride.t0 + boardTime + dt
						st := at(cal)
						car := m.vehicleAt(d, cal, tr.home)
						if car.Phase != uint8(1+2*dir) || car.Driver != uint64(m.census.people[tr.pi].ID) || car.Pos != st.Pos || !st.InCar {
							t.Fatal("driver separated from car")
						}
						prev = cur
					}
					parked := m.vehicleAt(d, enter.t1, tr.home)
					if parked.Speed != 0 || parked.Phase != uint8(2-2*dir) || parked.Pos != [3]float64(m.cars.net.bays[enter.b.bld].pos) {
						t.Fatal("wrong driveway")
					}
				}
			}
		}
	}
	for _, pur := range []Purpose{PurWork, PurErrand, PurAppointment, PurLeisure} {
		if counts[pur] == 0 {
			t.Errorf("no %s outings", PurposeNames[pur])
		}
	}
	t.Logf("work %d shop %d clinic %d cafe %d. Peak %.2f m/s, %.2f m/s², %.2f rad/s", counts[PurWork], counts[PurErrand], counts[PurAppointment], counts[PurLeisure], peak, accel, maxYaw)
}

// Cost of sampling the entire local fleet while one driver approaches
// a venue. Exercise the change detector and emit path on every sample.
func BenchmarkDriveStream(b *testing.B) {
	m := newTestModel(7, testSky)
	tr := m.traffic(120).trips[0]
	t := tr.out[1].t1 - boardTime - 5 - m.sky.CalendarOffset()
	p := New(m, nil, 200)
	v := sim.ViewerState{Valid: true, DetailRadiusM: 240, Pos: m.cars.net.bays[tr.venue].pos}
	emitted := 0
	emit := func(msg proto.Message) { emitted++ }
	p.pushVehicles(t-0.2, v, emit)
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		p.pushVehicles(t+float64(i%2)*0.2, v, emit)
	}
	b.StopTimer()
	if emitted != b.N+1 {
		b.Fatal("missing moving car updates")
	}
	b.ReportMetric(float64(len(p.vehicles.Vehicles)), "cars/sample")
}

func TestDriveStream(t *testing.T) {
	m := newTestModel(7, testSky)
	d := m.traffic(120)
	tr := d.trips[0]
	driver := uint64(m.census.people[tr.pi].ID)
	p := New(m, nil, 200)
	v := sim.ViewerState{Valid: true, DetailRadiusM: 240, Pos: m.cars.net.bays[tr.venue].pos}
	var stream proto.VehicleBatch
	var batch proto.NpcBatch
	pushes := 0
	emit := func(msg proto.Message) {
		switch data := msg.(type) {
		case *proto.VehicleBatch:
			stream = *data
			pushes++
		case *proto.NpcBatch:
			batch = *data
		}
	}
	for i, cal := range []float64{tr.out[1].t1 - 4, tr.out[1].t1 + 0.75, tr.out[2].t1 + 1} {
		p.Advance(cal-m.sky.CalendarOffset(), 0.6, 0.6, v, emit)
		found, person := false, false
		for _, c := range stream.Vehicles {
			if c.Driver == driver {
				found = true
				if i == 0 && c.Phase != 1 || i > 0 && c.Phase != 2 {
					t.Fatal("bad phase")
				}
			}
		}
		for _, n := range batch.Npcs {
			if n.ID == driver {
				person = true
			}
		}
		if !found || person != (i > 0) {
			t.Fatalf("sample %d car=%t pedestrian=%t", i, found, person)
		}
	}
	n := pushes
	p.Advance(p.now, 0, 0.6, v, emit)
	if pushes != n {
		t.Fatal("redundant vehicle upload while paused")
	}
	p.Advance(p.now, 0, 0.6, sim.ViewerState{}, emit)
	if len(stream.Vehicles) != 0 || pushes != n+1 {
		t.Fatal("client retains ghost cars")
	}
	m.SetDisplacements([]Displacement{{Household: m.census.people[tr.pi].Household, Since: tr.out[0].t0 - 86400, Until: math.Inf(1)}})
	for _, u := range m.traffic(120).trips {
		if u.home == tr.home {
			t.Fatal("stale reservation for displaced household")
		}
	}
}
