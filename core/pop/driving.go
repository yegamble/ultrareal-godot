package pop

import (
	"math"
	"sync"

	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/world"
)

// Reservations are decided once per plan day, in census order. A family
// shares one vehicle. Each participating venue has one driveway bay.
// Other customers and employees keep their original walking plans.
type motorPool struct {
	net    roads
	homes  []int32
	mu     sync.Mutex
	cache  [8]*trafficDay
	routes map[[2]int32]*motorRoute
}

type trafficDay struct {
	day   int64
	trips []roundTrip
}

type roundTrip struct {
	pi          int
	home, venue int32
	purpose     Purpose
	index       int    // first walk in the unmodified day plan
	out, back   [3]seg // walk, drive, walk
}

func (m *Model) initTraffic(ground func(float64, float64) float64) {
	era, _ := world.TechEraBase(m.cfg.TechEra)
	if era == "medieval" || !m.census.mixed || len(m.shops)+len(m.clinics) == 0 {
		return
	}
	m.cars = &motorPool{routes: make(map[[2]int32]*motorRoute)}
	f := m.cars
	f.net.build(m, ground)
	// The active fleet is bounded independently of the pedestrian cap.
	// Prioritise the neighbourhood's developed lots in stable plan order.
	for _, h := range m.census.households {
		if len(f.homes) >= 128 {
			break
		}
		if len(f.net.bays[h.Building].access.pts) > 0 {
			f.homes = append(f.homes, h.Building)
			f.net.bays[h.Building].kind = uint8(settle.FeatureSedan) + uint8(seed.Derive(m.cfg.Seed, seed.Vehicles, int64(h.ID), 41)%3)
		}
	}
}

func (m *Model) resetTraffic() {
	if m == nil || m.cars == nil {
		return
	}
	m.cars.mu.Lock()
	clear(m.cars.cache[:])
	m.cars.mu.Unlock()
}

func (m *Model) traffic(day int64) *trafficDay {
	f := m.cars
	f.mu.Lock()
	defer f.mu.Unlock()
	index := uint64(day) % uint64(len(f.cache))
	if d := f.cache[index]; d != nil && d.day == day {
		return d
	}
	d := &trafficDay{day: day}
	var pl Plan
	for _, bi := range f.homes {
		h := m.census.households[m.census.byBuilding[bi]]
		for i := int(h.First); i < int(h.First)+int(h.N); i++ {
			p := &m.census.people[i]
			if p.Age < 18 || p.Carer >= 0 {
				continue
			}
			extra := 0
			if err := m.walkDay(i, day, &pl); err != nil {
				continue
			}
			for k := 1; k+3 < pl.n; k++ {
				a, visit, b := pl.segs[k], pl.segs[k+1], pl.segs[k+2]
				if !a.walk || visit.walk || !b.walk || a.a.kind != anSpot || a.a.bld != bi || visit.a.kind != anSpot || b.b.kind != anSpot || b.b.bld != bi || a.b != visit.a || b.a != visit.a {
					continue
				}
				if pl.segs[k-1].walk || pl.segs[k+3].walk || visit.a.bld == bi {
					continue
				}
				role := m.census.roles[visit.a.bld]
				if !(visit.purpose == PurWork && (role == office || role == school) || visit.purpose == PurErrand && role == shop || visit.purpose == PurAppointment && role == clinic || visit.purpose == PurLeisure && role == cafe) {
					continue
				}
				// Reserve time for both connections without moving the shift
				// or appointment, or cutting short a previous activity.
				if a.length < 68 || len(f.net.bays[visit.a.bld].access.pts) == 0 {
					continue
				}
				t := roundTrip{pi: i, home: bi, venue: visit.a.bld, index: k, purpose: visit.purpose}

				if !t.build(m, a, b) || t.out[0].t0 < pl.segs[k-1].t0+5 || t.back[2].t1 > pl.segs[k+3].t1-5 {
					continue
				}
				if pl.n+extra+4 <= len(pl.segs) && !d.conflicts(&t) {
					extra += 4
					d.trips = append(d.trips, t)
				}
			}
		}
	}
	f.cache[index] = d
	return d
}

func (f *motorPool) route(a, b int32) *motorRoute {
	key := [2]int32{a, b}
	if rt, ok := f.routes[key]; ok {
		return rt
	}
	rt := f.net.route(&f.net.bays[a], &f.net.bays[b])
	if len(f.routes) >= 512 {
		clear(f.routes)
	}
	f.routes[key] = rt
	return rt
}

// The central segment includes boarding and alighting. Foot travel
// uses the normal indoor routes, including stairways, on both ends.
func (t *roundTrip) build(m *Model, out, back seg) bool {
	for k, s := range [2]seg{out, back} {
		rt := m.cars.route(s.a.bld, s.b.bld)
		if rt == nil {
			return false
		}
		start, end := anchor{kind: anBay, bld: s.a.bld}, anchor{kind: anBay, bld: s.b.bld}
		l1, e1 := m.legLength(s.a, start)
		l2, e2 := m.legLength(end, s.b)
		if e1 != nil || e2 != nil {
			return false
		}
		ride := rt.duration() + 2*boardTime
		t0, t1 := s.t0, s.t1
		if k == 0 {
			t0 = t1 - l1/s.speed - ride - l2/s.speed
		} else {
			t1 = t0 + l1/s.speed + ride + l2/s.speed
		}
		load, exit := t0+l1/s.speed, t1-l2/s.speed
		triple := [3]seg{
			{t0: t0, t1: load, walk: true, purpose: s.purpose, a: s.a, b: start, length: l1, speed: s.speed},
			{t0: load, t1: exit, purpose: PurCommute, a: start, b: end, ride: rt},
			{t0: exit, t1: t1, walk: true, purpose: s.purpose, a: end, b: s.b, length: l2, speed: s.speed},
		}
		if k == 0 {
			t.out = triple
		} else {
			t.back = triple
		}
	}
	return true
}

func (d *trafficDay) conflicts(t *roundTrip) bool {
	for i := range d.trips {
		u := &d.trips[i]
		if t.out[0].t0 >= u.back[2].t1+3 || u.out[0].t0 >= t.back[2].t1+3 {
			continue
		}
		if t.home == u.home || t.venue == u.venue {
			return true
		}
		// Check simultaneous movements at 10 Hz. Six metres exceeds
		// both circumscribed radii at the closest sample plus a margin.
		for _, a := range []*seg{&t.out[1], &t.back[1]} {
			for _, b := range []*seg{&u.out[1], &u.back[1]} {
				for now, end := math.Max(a.t0, b.t0), math.Min(a.t1, b.t1); now < end; now += 0.1 {
					if a.motorAt(now).p.distXZ(b.motorAt(now).p) < 6.2 {
						return true
					}
				}
			}
		}
	}
	return false
}

func (s *seg) motorAt(cal float64) motorPoint { return s.ride.sample(cal - s.t0 - boardTime) }

// Insert from back to front to preserve original segment indices. The
// extra time saved by driving belongs to the stays at home.
func (m *Model) travelDay(pi int, day int64, pl *Plan) error {
	p := &m.census.people[pi]
	if p.Carer >= 0 {
		pi = int(m.census.households[p.Household].First) + int(p.Carer)
	}
	if err := m.walkDay(pi, day, pl); err != nil {
		return err
	}
	if m.cars == nil || m.census.people[pi].Age < 18 {
		return nil
	}
	ts := m.traffic(day).trips
	for i := len(ts) - 1; i >= 0; i-- {
		t := &ts[i]
		if t.pi != pi {
			continue
		}
		k := t.index
		if k+3 >= pl.n || pl.segs[k+1].a.bld != t.venue {
			continue
		}
		copy(pl.segs[k+7:], pl.segs[k+3:pl.n])
		pl.segs[k+3] = pl.segs[k+1]
		copy(pl.segs[k:k+3], t.out[:])
		copy(pl.segs[k+4:k+7], t.back[:])
		pl.segs[k-1].t1 = t.out[0].t0
		pl.segs[k+7].t0 = t.back[2].t1
		pl.n += 4
	}
	return nil
}

// The person is inside the car for this interval. The outside endpoint
// at each boundary is exactly the end of that lot's walk to the door.
func (m *Model) seated(s *seg, cal float64, st State) State {
	q := s.motorAt(cal)
	st.InCar = true
	st.Activity = ActDriving
	st.Pos = q.p
	st.Heading = q.angle
	st.Speed = math.Abs(q.v)
	// At boarding and alighting move laterally between the seat and door.
	for _, a := range [2]anchor{s.a, s.b} {
		dt := cal - s.t0
		if a == s.b {
			dt = s.t1 - cal
		}
		if dt < boardTime {
			path := m.cars.net.bays[a.bld].access
			st.Pos = path.pts[len(path.pts)-1].lerp(q.p, math.Max(0, dt/boardTime))
		}
	}
	return st
}

func (p *Population) clearVehicles(emit func(proto.Message)) {
	if len(p.vehicles.Vehicles) > 0 {
		p.vehicles.Vehicles = p.vehicles.Vehicles[:0]
		emit(&p.vehicles)
	}
}

// Send no traffic while the same cars stand still. A batch is a full
// replacement, so leaving the radius also retires the client's collider.
func (p *Population) pushVehicles(simTime float64, v sim.ViewerState, emit func(proto.Message)) {
	m := p.m
	if m.cars == nil {
		return
	}
	cal := simTime + m.sky.CalendarOffset()
	d := m.traffic(dayOf(cal))
	radius := math.Min(240, v.DetailRadiusM+36)
	previous := p.vehicles.Vehicles
	next := previous[:0]
	changed := false
	for _, bi := range m.cars.homes {
		car := m.vehicleAt(d, cal, bi)
		x, z := car.Pos[0]-v.Pos[0], car.Pos[2]-v.Pos[2]
		if x*x+z*z > radius*radius {
			continue
		}
		if p.editOff != nil {
			car.Pos[1] += p.editOff(car.Pos[0], car.Pos[2])
		}
		if len(next) >= len(previous) || previous[len(next)] != car {
			changed = true
		}
		next = append(next, car)
	}
	if changed || len(next) != len(previous) {
		p.vehicles.Calendar = cal
		p.vehicles.Vehicles = next
		emit(&p.vehicles)
	}
}

func (m *Model) vehicleAt(d *trafficDay, cal float64, home int32) proto.Vehicle {
	h := &m.census.households[m.census.byBuilding[home]]
	a := &m.cars.net.bays[home]
	car := proto.Vehicle{ID: uint64(h.ID), Kind: a.kind, Pos: a.pos, Heading: float32(a.yaw)}
	for k := range d.trips {
		t := &d.trips[k]
		if t.home != home || cal < t.out[1].t0 || cal >= t.back[1].t1 {
			continue
		}
		car.Driver = uint64(m.census.people[t.pi].ID)
		car.Building = uint64(m.census.blds[t.venue].ID)
		car.Purpose = uint8(t.purpose)
		if cal >= t.out[1].t1 && cal < t.back[1].t0 {
			b := &m.cars.net.bays[t.venue]
			car.Phase, car.Pos, car.Heading = 2, b.pos, float32(b.yaw)
		} else {
			s := &t.out[1]
			car.Phase = 1
			if cal >= t.back[1].t0 {
				s = &t.back[1]
				car.Phase = 3
			}
			q := s.motorAt(cal)
			car.Pos, car.Heading, car.Speed = q.p, float32(q.angle), float32(q.v)
		}
		break
	}
	return car
}
