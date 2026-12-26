package pop

import (
	"cmp"
	"math"
	"slices"

	"ultrareal/core/seed"
	"ultrareal/core/settle"
)

// Public uses are conversions of existing buildings. Keeping the actual doors,
// rooms and furniture lets occupants follow the same geometry the client sees.
const (
	owner     = ""
	rental    = "rental"
	vacant    = "vacant"
	abandoned = "abandoned"
	shop      = "shop"
	cafe      = "cafe"
	clinic    = "clinic"
	office    = "office"
	school    = "school"
)

func residential(role string) bool { return role == owner || role == rental }

// assignRoles puts a commercial centre along the main street, preferring
// reachable front doors. Housing tenure uses a separate seeded ordering.
// Leave tiny hamlets residential. Bound the sparse WorldInfo dictionary even
// on the densest plans (each non-default entry costs at most 34 bytes).
func (c *Census) assignRoles(plan *settle.Plan, g *Graph) {
	type candidate struct {
		bi    int
		score float64
		rank  uint64
	}
	var lots []candidate
	for bi, b := range c.blds {
		if g.door[bi] < 0 {
			continue
		}
		centre := plan.Center()
		score := math.Hypot(b.Origin[0]-centre.X, b.Origin[2]-centre.Z)
		if plan.Roads()[plan.Lots()[b.Lot].Road].Class != settle.Collector {
			score += 45
		}
		if e, ok := entranceOf(b); !ok || b.Doors[e.door].Kind != settle.DoorFront {
			score += 100
		}
		if b.Flags&settle.BuildingHasGarage != 0 {
			score += 18
		}
		r := householdRand(c.seed, b.ID, -6)
		lots = append(lots, candidate{bi, score + r.Range(0, 24), r.Uint64()})
	}
	slices.SortFunc(lots, func(a, b candidate) int { return cmp.Or(cmp.Compare(a.score, b.score), cmp.Compare(a.bi, b.bi)) })
	mix := [...]string{shop, office, clinic, cafe, school, office, shop, office, cafe, school}
	n := min(len(lots), 2000)
	commercial := n / 7
	for i, v := range lots[:commercial] {
		c.roles[v.bi] = mix[i%len(mix)]
	}
	lots = lots[commercial:]
	slices.SortFunc(lots, func(a, b candidate) int { return cmp.Or(cmp.Compare(a.rank, b.rank), cmp.Compare(a.bi, b.bi)) })
	for _, r := range []struct {
		role string
		n    int
	}{{abandoned, n / 28}, {vacant, n / 21}, {rental, n / 5}} {
		for _, v := range lots[:r.n] {
			c.roles[v.bi] = r.role
		}
		lots = lots[r.n:]
	}
}

// A place is a real seat or standing position. Reserve dedicated staff seats
// and assign a different seat to every pupil before scheduling visitors.
type venue struct {
	staff []int32 // resident indices
}

func (m *Model) assignPlaces() {
	c := m.census
	var jobs, classes []anchor
	for bi, role := range c.roles {
		if residential(role) || role == abandoned || role == vacant {
			continue
		}
		in := m.rooms.get(bi)
		if in == nil {
			continue
		}
		var desks, seats, stands []anchor
		for i, s := range in.spots {
			a := anchor{kind: anSpot, bld: int32(bi), idx: int32(i)}
			switch s.kind {
			case spotDesk:
				desks = append(desks, a)
			case spotSeat:
				seats = append(seats, a)
			case spotStand:
				if s.storey == 0 {
					stands = append(stands, a)
				}
			}
		}
		seats = append(desks, seats...)
		if len(seats) == 0 {
			continue
		}
		var visitors []anchor
		switch role {
		case office:
			jobs = append(jobs, seats[:min(6, len(seats))]...)
		case school:
			jobs = append(jobs, seats[0])
			classes = append(classes, seats[1:]...)
		case shop, cafe, clinic:
			// Retain the waiting-room seat. Move the clinician to the
			// consultation room only if the patient can enter separately.
			if role == clinic && in.consult >= 0 && len(seats) > 1 && in.spots[seats[1].idx].room != in.spots[in.consult].room {
				jobs = append(jobs, anchor{kind: anSpot, bld: int32(bi), idx: int32(in.consult)})
				visitors = seats[1:2]
				break
			}
			n := min(2, max(1, len(seats)-1))
			if role == clinic {
				n = 1
			}
			jobs = append(jobs, seats[:n]...)
			visitors = seats[n:]
			if role == shop || len(visitors) == 0 {
				visitors = stands
			}
		}
		switch role {
		case shop:
			m.shops = append(m.shops, visitors...)
		case cafe:
			m.cafes = append(m.cafes, visitors...)
		case clinic:
			if len(visitors) > 0 {
				m.clinics = append(m.clinics, visitors[0])
			}
		}
	}
	// Fill the first seat of each workplace before giving any a second
	// employee. Assign people close to their job rather than sending everyone
	// across the settlement. Off-map work and schooling absorb overflow.
	for i := range c.people {
		c.people[i].destination = anchor{kind: anAway}
	}
	for _, group := range []struct {
		occ   Occupation
		slots []anchor
	}{{OccCommuter, jobs}, {OccPupil, classes}} {
		for round := 0; len(group.slots) > 0; round++ {
			left := group.slots[:0]
			for _, a := range group.slots {
				v := &m.venues[a.bld]
				if group.occ == OccCommuter && len(v.staff) > round {
					left = append(left, a)
					continue
				}
				nearest, best := -1, math.Inf(1)
				for i := range c.people {
					p := &c.people[i]
					if p.Occ != group.occ || p.destination.kind != anAway {
						continue
					}
					x := m.graph.pos[m.graph.door[c.households[p.Household].Building]]
					if d := x.distXZ(m.graph.pos[m.graph.door[a.bld]]); d < best {
						best, nearest = d, i
					}
				}
				if nearest < 0 {
					break
				}
				c.people[nearest].destination = a
				if group.occ == OccCommuter {
					v.staff = append(v.staff, int32(nearest))
				}
			}
			group.slots = left
		}
	}
}

// Shifts are weekdays for offices, schools and clinics. At shops and
// cafes two employees rotate Saturdays with a midweek day off apiece.
func (m *Model) onShift(p *Person, wd int) bool {
	a := p.destination
	if a.kind == anSpot {
		role := m.census.roles[a.bld]
		staff := m.venues[a.bld].staff
		if (role == shop || role == cafe) && len(staff) >= 2 {
			if p.ID == m.census.people[staff[0]].ID {
				return wd < 6 && wd != 1
			}
			return wd < 6 && wd != 2
		}
	}
	return wd < 5
}

func (m *Model) usable(bi int32) bool {
	m.devMu.RLock()
	defer m.devMu.RUnlock()
	return !m.closed[bi]
}

// The same worker roster drives opening and attendance. Service workers
// who are displaced cannot receive customers. A destroyed workplace closes.
func (m *Model) openAt(bi int32, wd int, t0, t1 float64) bool {
	if !m.usable(bi) {
		return false
	}
	var buf [1]Displacement
	for _, i := range m.venues[bi].staff {
		p := &m.census.people[i]
		if m.onShift(p, wd) && len(m.displacementOf(p.Household, t0, t1, buf[:0])) == 0 {
			return true
		}
	}
	return false
}

// serviceVisit reserves a distinct seat/standing position and time slot
// without a mutable booking queue. Rotation changes the customers daily.
// A clinic offers one consultation per hour on a roughly ten-week cycle.
func (b *builder) serviceVisit(pi, wd int, midnight float64, purpose Purpose) (outing, bool) {
	m := b.m
	var spots []anchor
	start, minutes, duration := 9.75, 30, 21
	switch purpose {
	case PurErrand:
		spots = m.shops
	case PurLeisure:
		spots, minutes, duration = m.cafes, 45, 32
	case PurAppointment:
		if wd >= 5 || b.p.Age < 18 {
			return outing{}, false
		}
		spots, minutes, duration = m.clinics, 60, 27
	}
	if len(spots) == 0 {
		return outing{}, false
	}
	n := len(m.census.people)
	day := b.pl.day
	ticket := (pi + int(seed.Derive(m.cfg.Seed, seed.Characters, day, -100-int64(purpose))%uint64(n))) % n
	if purpose == PurAppointment {
		// A weekday ordinal is continuous from Friday to Monday.
		d := day + m.dow0
		workday := (d-int64(wd))/7*5 + int64(wd)
		period := int64(max(50, (n+6*len(spots)-1)/(6*len(spots))))
		if (workday+int64(pi))%period != 0 {
			return outing{}, false
		}
		ticket = pi / int(period)
	}
	if ticket >= len(spots)*(6*60/minutes) {
		return outing{}, false
	}
	a := spots[ticket%len(spots)]
	if b.p.destination.kind == anSpot && b.p.destination.bld == a.bld {
		return outing{}, false
	}
	start += float64(ticket/len(spots)*minutes) / 60
	t0 := midnight + start*3600
	t1 := t0 + float64(duration)*60
	if !m.openAt(a.bld, wd, midnight+8*3600, t1) {
		return outing{}, false
	}
	origin := anchor{kind: anSpot, bld: b.bld, idx: int32(b.ms.living)}
	length, err := m.legLength(origin, a)
	if err != nil {
		return outing{}, false
	}
	speed := b.speed
	if purpose == PurLeisure {
		speed *= 0.92
	}
	depart := t0 - length/speed
	if depart < b.wake+1800 {
		return outing{}, false
	}
	return outing{depart: depart, dst: a, wp: purpose, sp: purpose, act: b.spotPose(a), fixedEnd: t1, returnWalk: purpose}, true
}
