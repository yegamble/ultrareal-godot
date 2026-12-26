package pop

import (
	"cmp"
	"fmt"
	"math"
	"slices"
	"sync"

	"ultrareal/core/seed"
	"ultrareal/core/settle"
	"ultrareal/core/world"
)

// Activity is a person's pose (NpcBatch.activity wire values).
type Activity uint8

const (
	ActIdle Activity = iota
	ActWalking
	ActSitting
	ActSleeping
	ActWorking
	ActTalking
	ActDistressed
	ActDriving
)

// ActivityNames lists the wire names of Activity values.
var ActivityNames = []string{"idle", "walking", "sitting", "sleeping", "working", "talking", "distressed", "driving"}

// Purpose is why a person is where they are (NpcPlace.purpose wire values).
type Purpose uint8

const (
	PurHome Purpose = iota
	PurSleep
	PurCommute
	PurWork
	PurSchool
	PurErrand
	PurLeisure
	PurVisit
	PurDisplaced
	PurAway
	PurAppointment
)

// PurposeNames lists the wire names of Purpose values.
var PurposeNames = []string{"home", "sleep", "commute", "work", "school", "errand", "leisure", "visit", "displaced", "away", "appointment"}

// Calendar constants.
const (
	daySeconds = 86400.0
	dayStartH  = 4.0 // plans run from 04:00 to 04:00: everyone is home asleep (or away) then
)

// Sky is the calendar and weather a population follows. Implementations
// must be pure functions of their arguments for a given state.
type Sky interface {
	// CalendarOffset returns calendar seconds minus sim seconds: local
	// time of day = (sim + offset) mod 86400.
	CalendarOffset() float64
	// Rain returns the precipitation intensity at sim time t, 0 (dry) .. 1
	// (10 mm/h or more liquid equivalent).
	Rain(t float64) float64
	// SunUp returns the sine of the sun's elevation at sim time t
	// (negative at night).
	SunUp(t float64) float64
}

// FixedSky is a Sky without weather: a constant calendar offset, no rain.
type FixedSky struct{ Offset float64 }

// CalendarOffset implements Sky.
func (s FixedSky) CalendarOffset() float64 { return s.Offset }

// Rain implements Sky.
func (FixedSky) Rain(float64) float64 { return 0 }

// SunUp implements Sky: a 06:00-18:00 day (equinox at the equator).
func (s FixedSky) SunUp(t float64) float64 {
	h := math.Mod(t+s.Offset, daySeconds) / 3600
	return math.Sin((h - 6) / 12 * math.Pi)
}

// Model evaluates the population of one settlement: census, walkway graph,
// interiors, plans and closed-form states. Construct with NewModel. All
// methods are safe for concurrent use; results never depend on call order,
// caches or goroutines.
type Model struct {
	cfg                   world.Config
	plan                  *settle.Plan
	graph                 *Graph
	bix                   *buildingIndex
	census                *Census
	rooms                 *interiorCache
	venues                []venue
	shops, cafes, clinics []anchor
	closed                []bool // guarded by devMu
	sky                   Sky
	dow0                  int64 // weekday of calendar day 0 (0 = Monday)

	devMu sync.RWMutex
	devs  []Displacement // sorted by (household, since)

	cars     *motorPool
	planPool sync.Pool // *Plan scratch for StateAt
}

// Displacement is a persisted deviation: household H could not live in its
// home from Since until Until (calendar seconds; Until = +Inf while open).
type Displacement struct {
	Household int32   `json:"h"`
	Since     float64 `json:"since"`
	Until     float64 `json:"until"`
}

// NewModel builds the population model of plan. ground returns the final
// ground height (graded settlement terrain) at a world position.
func NewModel(cfg world.Config, plan *settle.Plan, ground func(x, z float64) float64, sky Sky) *Model {
	return newModel(cfg, plan, ground, sky, true)
}

func newModel(cfg world.Config, plan *settle.Plan, ground func(x, z float64) float64, sky Sky, mixed bool) *Model {
	if sky == nil {
		sky = FixedSky{}
	}
	m := &Model{cfg: cfg, plan: plan, sky: sky}
	m.bix = newBuildingIndex(plan.Buildings())
	m.graph = buildGraph(plan, ground, m.bix)
	m.census = newCensus(cfg, plan, m.graph, mixed)
	m.rooms = newInteriorCache(plan.Buildings(), m.graph, func(bi int) (int, bool) {
		if h := m.census.byBuilding[bi]; h >= 0 {
			return int(m.census.households[h].N), m.census.households[h].Couple
		}
		return 0, false
	})
	m.rooms.roles = m.census.roles
	m.venues = make([]venue, len(m.census.blds))
	m.closed = make([]bool, len(m.census.blds))
	m.assignPlaces()
	m.initTraffic(ground)
	m.dow0 = int64(seed.Derive(cfg.Seed, seed.Characters, -1) % 7)
	return m
}

// Census returns the resident table.
func (m *Model) Census() *Census { return m.census }

// Graph returns the walkway graph.
func (m *Model) Graph() *Graph { return m.graph }

// SetSky replaces the calendar / weather source (plans change with it).
func (m *Model) SetSky(s Sky) { m.sky = s; m.resetTraffic() }

// Weekday returns the weekday (0 Monday .. 6 Sunday) of plan day d.
func (m *Model) Weekday(day int64) int {
	w := (day + m.dow0) % 7
	if w < 0 {
		w += 7
	}
	return int(w)
}

// dayOf returns the plan day containing calendar time cal.
func dayOf(cal float64) int64 { return int64(math.Floor((cal - dayStartH*3600) / daySeconds)) }

// ---------------------------------------------------------------- anchors

type anchorKind uint8

const (
	anSpot anchorKind = iota // indoor spot (building, spot)
	anNode                   // outdoor graph node
	anPark                   // park spot (bench)
	anAway                   // off the map (at the portal)
	anBay                    // driver door at a driveway
)

// anchor is a place a person stays at.
type anchor struct {
	kind anchorKind
	bld  int32 // building index (anSpot)
	idx  int32 // spot index (anSpot), node (anNode), park spot (anPark)
}

func (m *Model) nodeOf(a anchor) int32 {
	switch a.kind {
	case anSpot, anBay:
		return m.graph.door[a.bld]
	case anNode:
		return a.idx
	case anPark:
		return m.graph.parks[a.idx].node
	}
	return m.graph.portal
}

// leg is the geometry of a walk between two anchors: an optional indoor
// leg (both in one building), else up to three parts: out of A (indoor
// route or park tail), the outdoor path, into B.
type leg struct {
	in       *indoor
	inLeg    indoorLeg
	inside   bool
	a, b     anchor
	ra, rb   *route
	tailA    [2]vec3 // park seat -> node
	tailB    [2]vec3 // node -> park seat
	hasTailA bool
	hasTailB bool
	p        *path
	rev      bool
	l1, l2   float64 // cumulative part ends
	total    float64
}

func (m *Model) makeLeg(a, b anchor) (leg, error) {
	lg := leg{a: a, b: b}
	if a.kind == anSpot && b.kind == anSpot && a.bld == b.bld {
		in := m.rooms.get(int(a.bld))
		lg.in, lg.inside = in, true
		lg.inLeg = in.leg(int16(a.idx), int16(b.idx))
		lg.total = lg.inLeg.length()
		return lg, nil
	}
	if a.kind == anSpot {
		lg.ra = &m.rooms.get(int(a.bld)).routes[a.idx]
		lg.l1 = lg.ra.pl.length()
	} else if a.kind == anBay {
		lg.l1 = m.cars.net.bays[a.bld].access.length()
	} else if a.kind == anPark {
		ps := m.graph.parks[a.idx]
		lg.tailA, lg.hasTailA = [2]vec3{ps.pos, m.graph.pos[ps.node]}, true
		lg.l1 = ps.pos.dist(m.graph.pos[ps.node])
	}
	na, nb := m.nodeOf(a), m.nodeOf(b)
	p, rev := m.graph.path(na, nb)
	if p == nil {
		return lg, fmt.Errorf("pop: no walkway path from node %d to %d", na, nb)
	}
	lg.p, lg.rev = p, rev
	lg.l2 = lg.l1 + p.length()
	lg.total = lg.l2
	if b.kind == anSpot {
		lg.rb = &m.rooms.get(int(b.bld)).routes[b.idx]
		lg.total += lg.rb.pl.length()
	} else if b.kind == anBay {
		lg.total += m.cars.net.bays[b.bld].access.length()
	} else if b.kind == anPark {
		ps := m.graph.parks[b.idx]
		lg.tailB, lg.hasTailB = [2]vec3{m.graph.pos[ps.node], ps.pos}, true
		lg.total += ps.pos.dist(m.graph.pos[ps.node])
	}
	return lg, nil
}

// legAt returns position, heading (and whether defined) and the indoor
// context (building, room; -1 outdoors) at arc length s.
func (m *Model) legAt(lg *leg, s float64) (pos vec3, h float64, hok bool, bld int32, room int16) {
	s = math.Max(0, math.Min(lg.total, s))
	if lg.inside {
		p, h, ok, r := lg.inLeg.at(s)
		return p, h, ok, lg.a.bld, r
	}
	switch {
	case s < lg.l1:
		if lg.ra != nil {
			p, i := lg.ra.pl.at(s)
			h, ok := lg.ra.pl.headingAt(i, false)
			r := lg.ra.segRoom(i)
			if r < 0 {
				return p, h, ok, -1, -1
			}
			return p, h, ok, lg.a.bld, r
		}
		if lg.a.kind == anBay {
			path := &m.cars.net.bays[lg.a.bld].access
			p, i := path.at(lg.l1 - s)
			h, ok := path.headingAt(i, true)
			return p, h, ok, -1, -1
		}
		t := s / lg.l1
		h, ok := heading(lg.tailA[0], lg.tailA[1])
		return lg.tailA[0].lerp(lg.tailA[1], t), h, ok, -1, -1
	case s <= lg.l2:
		p, h, ok := m.graph.pathAt(lg.p, lg.rev, s-lg.l1)
		return p, h, ok, -1, -1
	default:
		if lg.rb != nil {
			sb := lg.rb.pl.length() - (s - lg.l2)
			p, i := lg.rb.pl.at(sb)
			h, ok := lg.rb.pl.headingAt(i, true)
			r := lg.rb.segRoom(i)
			if r < 0 {
				return p, h, ok, -1, -1
			}
			return p, h, ok, lg.b.bld, r
		}
		if lg.b.kind == anBay {
			path := &m.cars.net.bays[lg.b.bld].access
			p, i := path.at(s - lg.l2)
			h, ok := path.headingAt(i, false)
			return p, h, ok, -1, -1
		}
		l := lg.total - lg.l2
		t := 1.0
		if l > 0 {
			t = (s - lg.l2) / l
		}
		h, ok := heading(lg.tailB[0], lg.tailB[1])
		return lg.tailB[0].lerp(lg.tailB[1], t), h, ok, -1, -1
	}
}

// legLength returns the length of the walk from a to b.
func (m *Model) legLength(a, b anchor) (float64, error) {
	lg, err := m.makeLeg(a, b)
	return lg.total, err
}

// ---------------------------------------------------------------- plans

const maxSegs = 52

// seg is one interval of a day plan: a stay, a walk or a ride.
type seg struct {
	ride    *motorRoute // occupied car, nil for stays and walks
	t0, t1  float64     // calendar seconds
	walk    bool
	purpose Purpose
	act     Activity // stays
	a, b    anchor   // stay: a; walk: a -> b
	speed   float64  // walk
	length  float64  // walk
	heading float64  // stays at outdoor nodes: facing
}

// Plan is one person's plan for one day (04:00 to 04:00 local).
type Plan struct {
	day  int64
	n    int
	segs [maxSegs]seg
}

// Segments returns the number of segments.
func (p *Plan) Segments() int { return p.n }

// homeSpots returns the spots of resident p at home (nil if the house has
// no usable interior).
func (m *Model) homeSpots(p *Person) (*indoor, memberSpots, int32, bool) {
	h := &m.census.households[p.Household]
	in := m.rooms.get(int(h.Building))
	if in == nil || int(p.Member) >= len(in.members) {
		return nil, memberSpots{}, h.Building, false
	}
	return in, in.members[p.Member], h.Building, true
}

// displacementOf copies the windows of household h overlapping [t0, t1).
func (m *Model) displacementOf(h int32, t0, t1 float64, dst []Displacement) []Displacement {
	m.devMu.RLock()
	defer m.devMu.RUnlock()
	i, _ := slices.BinarySearchFunc(m.devs, h, func(d Displacement, h int32) int { return cmp.Compare(d.Household, h) })
	for ; i < len(m.devs) && m.devs[i].Household == h; i++ {
		if d := m.devs[i]; d.Since < t1 && d.Until > t0 {
			dst = append(dst, d)
		}
	}
	return dst
}

// builder assembles a day plan.
type builder struct {
	m      *Model
	p      *Person
	pl     *Plan
	in     *indoor
	ms     memberSpots
	bld    int32
	t      float64
	at     anchor
	dayEnd float64
	speed  float64
	err    error

	wake, bed, dinner float64
	weekday           bool
	remoteDay         bool
	disp              [4]Displacement
	nd                int
	r                 seed.Rand
}

func (b *builder) add(s seg) {
	if b.pl.n >= maxSegs {
		b.err = fmt.Errorf("pop: plan of %#x exceeds %d segments", uint64(b.p.ID), maxSegs)
		return
	}
	b.pl.segs[b.pl.n] = s
	b.pl.n++
}

// stayInfo returns purpose and pose for staying at anchor a.
func (b *builder) spotPose(a anchor) Activity {
	if a.kind != anSpot {
		return ActIdle
	}
	switch b.m.rooms.get(int(a.bld)).spots[a.idx].kind {
	case spotBed:
		return ActSleeping
	case spotSeat:
		return ActSitting
	case spotDesk:
		return ActWorking
	}
	return ActIdle
}

// moveTo walks from the current anchor to dst (purpose wp) and starts a
// zero-length stay there (purpose sp, pose act); hold extends it.
func (b *builder) moveTo(dst anchor, wp, sp Purpose, act Activity) {
	if b.err != nil {
		return
	}
	if dst != b.at {
		lg, err := b.m.makeLeg(b.at, dst)
		if err != nil {
			b.err = err
			return
		}
		v := b.speed
		switch wp {
		case PurLeisure:
			v *= 0.92
		case PurCommute, PurSchool:
			v *= 1.04
		}
		dur := lg.total / v
		h := 0.0
		if lg.total > 0 {
			_, hh, ok, _, _ := b.m.legAt(&lg, lg.total)
			if ok {
				h = hh
			}
		}
		b.add(seg{t0: b.t, t1: b.t + dur, walk: true, purpose: wp, a: b.at, b: dst, speed: v, length: lg.total})
		b.t += dur
		b.at = dst
		b.add(seg{t0: b.t, t1: b.t, purpose: sp, act: act, a: dst, heading: h})
		return
	}
	// Same place: change purpose / pose in place.
	last := &b.pl.segs[b.pl.n-1]
	if last.walk || last.purpose != sp || last.act != act {
		b.add(seg{t0: b.t, t1: b.t, purpose: sp, act: act, a: dst, heading: last.heading})
	}
}

// hold extends the current stay to t.
func (b *builder) hold(t float64) {
	if b.err != nil || t <= b.t {
		return
	}
	last := &b.pl.segs[b.pl.n-1]
	if last.walk {
		b.add(seg{t0: b.t, t1: t, purpose: PurHome, act: ActIdle, a: b.at})
	} else {
		last.t1 = t
	}
	b.t = t
}

// displacedAt returns the displacement window containing t, if any.
func (b *builder) displacedAt(t float64) (Displacement, bool) {
	for _, d := range b.disp[:b.nd] {
		if t >= d.Since && t < d.Until {
			return d, true
		}
	}
	return Displacement{}, false
}

// nextDisplacement returns the start of the next window after t (or +Inf).
func (b *builder) nextDisplacement(t float64) float64 {
	next := math.Inf(1)
	for _, d := range b.disp[:b.nd] {
		if d.Since > t {
			next = math.Min(next, d.Since)
		}
	}
	return next
}

// homeSpotAt returns where the person is at home at time t and when that
// period ends.
func (b *builder) homeSpotAt(t float64) (anchor, Purpose, Activity, float64) {
	sp := func(i int16) anchor { return anchor{kind: anSpot, bld: b.bld, idx: int32(i)} }
	switch {
	case t < b.wake:
		return sp(b.ms.bed), PurSleep, ActSleeping, b.wake
	case t < b.wake+2400:
		return sp(b.ms.kitchen), PurHome, b.spotPose(sp(b.ms.kitchen)), b.wake + 2400
	case t < b.dinner:
		if b.remoteDay && b.ms.deskWork {
			return sp(b.ms.desk), PurWork, ActWorking, b.dinner
		}
		return sp(b.ms.living), PurHome, b.spotPose(sp(b.ms.living)), b.dinner
	case t < b.dinner+2700:
		return sp(b.ms.kitchen), PurHome, b.spotPose(sp(b.ms.kitchen)), b.dinner + 2700
	case t < b.bed:
		return sp(b.ms.living), PurHome, b.spotPose(sp(b.ms.living)), b.bed
	}
	return sp(b.ms.bed), PurSleep, ActSleeping, b.dayEnd
}

// home keeps the person at home (moving between spots by time of day)
// until `until`. The first walk home uses purpose wp. It returns false if
// the home became uninhabitable (the displaced routine has then taken over
// and the rest of the day is decided).
func (b *builder) home(until float64, wp Purpose) bool {
	for b.err == nil && b.t < until {
		if d, ok := b.displacedAt(b.t); ok {
			b.displaced(d)
			return false
		}
		a, sp, act, next := b.homeSpotAt(b.t)
		w := wp
		if b.at.kind == anSpot && b.at.bld == b.bld {
			w = sp // moving inside the house
		}
		b.moveTo(a, w, sp, act)
		wp = PurHome
		b.hold(math.Min(math.Min(next, until), math.Max(b.t, b.nextDisplacement(b.t))))
	}
	return b.err == nil
}

// displaced runs the displaced routine from the current anchor: go to the
// curb in front of the home, linger, leave the map until the window ends,
// then come home.
func (b *builder) displaced(d Displacement) {
	curb := b.m.graph.curb[b.bld]
	if b.at.kind != anAway {
		if curb >= 0 {
			b.moveTo(anchor{kind: anNode, idx: curb}, PurDisplaced, PurDisplaced, ActDistressed)
			b.hold(b.t + 1200 + 1500*seed.Unit01(seed.Derive(b.m.cfg.Seed, seed.Characters, int64(b.p.ID), 5)))
		}
		b.moveTo(anchor{kind: anAway}, PurDisplaced, PurDisplaced, ActIdle)
	}
	b.hold(math.Min(d.Until, b.dayEnd))
	if d.Until < b.dayEnd {
		b.home(b.dayEnd, PurHome)
	}
}

// outing is a planned trip away from home.
type outing struct {
	depart     float64
	dst        anchor
	wp, sp     Purpose // walk and stay purpose
	act        Activity
	dur        float64 // stay duration (or until, with fixedEnd)
	fixedEnd   float64
	returnWalk Purpose
}

// walkDay builds the plan of resident pi for plan day day into pl.
func (m *Model) walkDay(pi int, day int64, pl *Plan) error {
	p := &m.census.people[pi]
	if p.Carer >= 0 { // young children go everywhere with their carer
		h := &m.census.households[p.Household]
		return m.walkDay(int(h.First)+int(p.Carer), day, pl)
	}
	*pl = Plan{day: day}
	dayStart := float64(day)*daySeconds + dayStartH*3600
	midnight := dayStart - dayStartH*3600
	b := builder{m: m, p: p, pl: pl, t: dayStart, dayEnd: dayStart + daySeconds, speed: float64(p.Speed),
		r: seed.New(seed.Derive(m.cfg.Seed, seed.Characters, int64(p.ID), day))}
	in, ms, bld, ok := m.homeSpots(p)
	b.bld = bld
	if !ok || ms.bed < 0 || ms.kitchen < 0 || ms.living < 0 {
		// No usable interior: the person lives off the map.
		pl.segs[0] = seg{t0: dayStart, t1: b.dayEnd, purpose: PurAway, a: anchor{kind: anAway}}
		pl.n = 1
		return nil
	}
	b.in, b.ms = in, ms
	var dbuf [4]Displacement
	ds := m.displacementOf(p.Household, dayStart, b.dayEnd, dbuf[:0])
	b.nd = copy(b.disp[:], ds)
	wd := m.Weekday(day)
	b.weekday = wd < 5
	weekendShift := 0.0
	if !b.weekday && p.Age >= 13 {
		weekendShift = 3600
	}
	r := &b.r
	b.wake = midnight + float64(p.Wake)*3600 + weekendShift + 900*clamp(r.Norm(), -2, 2)
	b.bed = midnight + float64(p.Bed)*3600 + 900*clamp(r.Norm(), -2, 2)
	if wd == 4 || wd == 5 {
		b.bed += 2700
	}
	b.wake = math.Max(b.wake, dayStart+1800)
	// Bedtime leaves at least ~7 h of sleep before the usual wake-up
	// (wake-ups vary by at most 30 min; weekends start an hour later).
	b.bed = math.Min(b.bed, midnight+(float64(p.Wake)+24-7)*3600+weekendShiftNext(wd, p))
	b.bed = math.Min(math.Max(b.bed, b.wake+12*3600), dayStart+22*3600)
	b.dinner = midnight + (18+0.5*r.Float64())*3600

	// Outings for the day.
	var outs [6]outing
	no := 0
	addOut := func(o outing) {
		if no < len(outs) {
			outs[no] = o
			no++
		}
	}
	away := anchor{kind: anAway}
	rainAt := func(cal float64) float64 { return m.sky.Rain(cal - m.sky.CalendarOffset()) }
	// Daylight: the sun at least ~3 degrees below the horizon (civil dusk).
	daylight := func(cal float64) bool { return m.sky.SunUp(cal-m.sky.CalendarOffset()) > -0.05 }
	hourOf := func(cal float64) float64 { return (cal - midnight) / 3600 }
	dst := p.destination
	if dst.kind == anSpot && !m.usable(dst.bld) {
		dst = away
	}
	// Appointments take precedence over optional errands. Service staff
	// cannot also be patients while responsible for opening a venue.
	appt, hasAppt := b.serviceVisit(pi, wd, midnight, PurAppointment)
	if hasAppt && (dst.kind != anSpot || m.census.roles[dst.bld] == office) {
		addOut(appt)
	} else {
		hasAppt = false
	}
	switch p.Occ {
	case OccCommuter, OccStudent:
		if hasAppt {
			break
		}
		if dst.kind == anSpot {
			if m.onShift(p, wd) {
				dep := midnight + (7.65+0.6*r.Float64())*3600
				end := midnight + (16.5+0.85*r.Float64())*3600
				b.wake = math.Min(b.wake, dep-2700)
				addOut(outing{depart: dep, dst: dst, wp: PurCommute, sp: PurWork, act: ActWorking, fixedEnd: end, returnWalk: PurCommute})
			}
			break
		}
		if b.weekday && r.Bool(0.93) {
			dep := b.wake + (0.8+0.5*r.Float64())*3600
			end := dep + (8.5+1.2*r.Float64())*3600
			if p.Occ == OccStudent {
				end = dep + (5+4*r.Float64())*3600
			}
			addOut(outing{depart: dep, dst: away, wp: PurCommute, sp: PurWork, act: ActWorking, fixedEnd: end, returnWalk: PurCommute})
		}
	case OccPupil:
		if b.weekday && r.Bool(0.96) {
			dep := midnight + (7.55+0.4*r.Float64())*3600
			end := midnight + (15+0.75*r.Float64())*3600
			b.wake = math.Min(b.wake, dep-2700)
			pose := ActIdle
			if dst.kind == anSpot {
				if m.openAt(dst.bld, wd, dep, end) {
					pose = ActSitting
				} else {
					dst = away
				}
			}
			addOut(outing{depart: dep, dst: dst, wp: PurSchool, sp: PurSchool, act: pose, fixedEnd: end, returnWalk: PurSchool})
		}
	case OccRemote:
		b.remoteDay = b.weekday
	}
	// Prefer real shops. Overflow goes to the regional centre beyond the portal.
	pe := 0.15
	switch {
	case p.Occ == OccHomemaker || p.Occ == OccRetired || p.Occ == OccNotWorking || p.Occ == OccRemote:
		pe = 0.4
	case p.Age < 12:
		pe = 0
	}
	if wd == 5 {
		pe = math.Min(1, pe+0.3)
	} else if wd == 6 {
		pe *= 0.4
	}
	{
		dep := midnight + (9.5+5.5*r.Float64())*3600
		dur := (35 + 70*r.Float64()) * 60
		f := 1.0
		if rainAt(dep) > 0.35 {
			f = 0.5
		}
		if !hasAppt && r.Bool(pe*f) {
			if visit, ok := b.serviceVisit(pi, wd, midnight, PurErrand); ok {
				addOut(visit)
			} else {
				addOut(outing{depart: dep, dst: away, wp: PurErrand, sp: PurErrand, act: ActIdle, dur: dur, returnWalk: PurErrand})
			}
		}
	}
	// Leisure walk (park or around the neighbourhood): daylight, not in heavy rain.
	{
		pl := 0.3
		switch {
		case p.Occ == OccRetired:
			pl = 0.6
		case !b.weekday:
			pl = 0.5
		}
		var dep float64
		if b.weekday && p.Occ != OccRetired && p.Occ != OccHomemaker {
			dep = midnight + (17.5+2.5*r.Float64())*3600
		} else {
			dep = midnight + (10+7.5*r.Float64())*3600
		}
		dur := (10 + 30*r.Float64()) * 60
		u := r.Float64()
		if h := hourOf(dep); u < pl && h >= 7.5 && h <= 20.5 && daylight(dep) && daylight(dep+dur+1800) && rainAt(dep) < 0.35 {
			if visit, ok := b.serviceVisit(pi, wd, midnight, PurLeisure); ok && p.Age >= 12 && r.Bool(0.55) && daylight(visit.depart) && daylight(visit.fixedEnd) && rainAt(visit.depart) < 0.35 {
				addOut(visit)
			} else if dst, ok := m.leisureTarget(p, bld, r); ok {
				act := ActIdle
				if dst.kind == anPark && m.graph.parks[dst.idx].sit {
					act = ActSitting
				}
				if dst.kind == anNode {
					dur = 30 + 90*r.Float64() // pause at the turnaround point
				}
				addOut(outing{depart: dep, dst: dst, wp: PurLeisure, sp: PurLeisure, act: act, dur: dur, returnWalk: PurLeisure})
			}
		}
	}
	// Visiting friends: evenings and weekend afternoons.
	{
		pv := 0.12
		if !b.weekday {
			pv = 0.3
		}
		var dep float64
		if b.weekday {
			dep = midnight + (18.75+1.5*r.Float64())*3600
		} else {
			dep = midnight + (13+6*r.Float64())*3600
		}
		dur := (30 + 90*r.Float64()) * 60
		if rainAt(dep) > 0.35 {
			pv *= 0.6
		}
		h := &m.census.households[p.Household]
		fr := h.Friends[r.IntN(2)]
		if r.Bool(pv) && p.Age >= 8 && fr >= 0 {
			if dst, ok := m.guestSpot(fr, p, dep, dep+dur); ok {
				addOut(outing{depart: dep, dst: dst, wp: PurVisit, sp: PurVisit, act: ActTalking, dur: dur, returnWalk: PurVisit})
			}
		}
	}
	slices.SortFunc(outs[:no], func(a, c outing) int { return cmp.Compare(a.depart, c.depart) })

	// Assemble.
	if d, disp := b.displacedAt(dayStart); disp {
		b.at = away
		b.add(seg{t0: dayStart, t1: dayStart, purpose: PurDisplaced, a: away})
		b.displaced(d)
		return b.finish()
	}
	b.at = anchor{kind: anSpot, bld: bld, idx: int32(ms.bed)}
	b.add(seg{t0: dayStart, t1: dayStart, purpose: PurSleep, act: ActSleeping, a: b.at})
	wp := PurHome
	for _, o := range outs[:no] {
		if o.depart < b.t+300 || o.depart > b.bed-3600 {
			continue
		}
		// Will the trip be back well before bedtime?
		l1, err := m.legLength(b.at, o.dst)
		if err != nil {
			return err
		}
		end := o.depart + l1/b.speed + o.dur
		if o.fixedEnd > 0 {
			end = o.fixedEnd
		}
		if end+l1/b.speed > b.bed-1800 || end <= o.depart+l1/b.speed {
			continue
		}
		if !b.home(o.depart, wp) {
			return b.finish()
		}
		b.moveTo(o.dst, o.wp, o.sp, o.act)
		b.hold(end)
		wp = o.returnWalk
	}
	b.home(b.dayEnd, wp)
	return b.finish()
}

// weekendShiftNext is the later wake-up on the morning after weekday wd.
func weekendShiftNext(wd int, p *Person) float64 {
	if (wd == 4 || wd == 5) && p.Age >= 13 {
		return 3600
	}
	return 0
}

// finish drops zero-length segments and checks the plan covers the day.
func (b *builder) finish() error {
	if b.err != nil {
		return b.err
	}
	pl := b.pl
	k := 0
	for i := 0; i < pl.n; i++ {
		if pl.segs[i].t1 > pl.segs[i].t0 {
			pl.segs[k] = pl.segs[i]
			k++
		}
	}
	pl.n = k
	if k == 0 || pl.segs[k-1].t1 < b.dayEnd-1e-6 {
		return fmt.Errorf("pop: plan of %#x ends at %.0f before the day ends (%.0f)", uint64(b.p.ID), pl.segs[max(k-1, 0)].t1, b.dayEnd)
	}
	pl.segs[k-1].t1 = b.dayEnd
	return nil
}

// leisureTarget picks a park bench or a turnaround point 120-400 m away.
func (m *Model) leisureTarget(p *Person, bld int32, r *seed.Rand) (anchor, bool) {
	g := m.graph
	if len(g.parks) > 0 && r.Bool(0.6) {
		return anchor{kind: anPark, idx: int32(r.IntN(len(g.parks)))}, true
	}
	if len(g.turns) == 0 {
		return anchor{}, false
	}
	home := g.pos[g.door[bld]]
	for range 12 {
		n := g.turns[r.IntN(len(g.turns))]
		if d := g.pos[n].distXZ(home); d >= 120 && d <= 400 {
			return anchor{kind: anNode, idx: n}, true
		}
	}
	return anchor{}, false
}

// guestSpot returns a spot in friend household fr's home for visitor p,
// unless that home is uninhabitable during the visit.
func (m *Model) guestSpot(fr int32, p *Person, t0, t1 float64) (anchor, bool) {
	h := &m.census.households[fr]
	var buf [2]Displacement
	if len(m.displacementOf(fr, t0, t1, buf[:0])) > 0 {
		return anchor{}, false
	}
	in := m.rooms.get(int(h.Building))
	if in == nil || len(in.guests) == 0 {
		return anchor{}, false
	}
	return anchor{kind: anSpot, bld: h.Building, idx: int32(in.guests[(int(p.Member)+1)%len(in.guests)])}, true
}

// ---------------------------------------------------------------- states

// State is what a person is doing at one instant.
type State struct {
	InCar    bool // visible as a vehicle, excluded from pedestrian batches
	Activity Activity
	Purpose  Purpose
	Away     bool // off the map (not visible)
	Building int32
	Room     int16 // room index in the building, -1 outdoors
	RoomType uint8 // settle.RoomType, 255 outdoors
	Storey   int8
	Pos      [3]float64
	Heading  float64
	Speed    float64 // m/s while walking

	// Walk context (near tier): segment index in the day plan, arc length
	// along it and its length; Seg = -1 when not walking.
	Seg    int
	S, Len float64
	Index  int // plan segment index (walking or not)
	Day    int64
}

// StateAt returns resident pi's state at sim time t in closed form.
func (m *Model) StateAt(pi int, t float64) (State, error) {
	pl, _ := m.planPool.Get().(*Plan)
	if pl == nil {
		pl = new(Plan)
	}
	defer m.planPool.Put(pl)
	cal := t + m.sky.CalendarOffset()
	if err := m.planDay(pi, dayOf(cal), pl); err != nil {
		return State{}, err
	}
	return m.stateIn(pi, pl, cal)
}

// PlanFor computes resident pi's plan for the plan day containing sim time t.
func (m *Model) PlanFor(pi int, t float64, pl *Plan) error {
	return m.planDay(pi, dayOf(t+m.sky.CalendarOffset()), pl)
}

// stateIn evaluates plan pl at calendar time cal.
func (m *Model) stateIn(pi int, pl *Plan, cal float64) (State, error) {
	i := segAt(pl, cal)
	s := &pl.segs[i]
	st := State{Purpose: s.purpose, Building: -1, Room: -1, RoomType: 255, Seg: -1, Index: i, Day: pl.day}
	if s.ride != nil {
		return m.seated(s, cal, st), nil
	}
	if !s.walk {
		st.Activity = s.act
		switch s.a.kind {
		case anAway:
			st.Away = true
			st.Pos = m.graph.pos[max(m.graph.portal, 0)]
			if st.Purpose != PurDisplaced {
				if st.Purpose == PurHome {
					st.Purpose = PurAway
				}
			}
		case anSpot:
			sp := &m.rooms.get(int(s.a.bld)).spots[s.a.idx]
			st.Pos, st.Heading = sp.pos, sp.heading
			st.Building, st.Room, st.Storey, st.RoomType = s.a.bld, sp.room, sp.storey, uint8(sp.roomTyp)
		case anPark:
			ps := &m.graph.parks[s.a.idx]
			st.Pos, st.Heading = ps.pos, ps.heading
		case anBay:
			path := m.cars.net.bays[s.a.bld].access
			st.Pos = path.pts[len(path.pts)-1]
		case anNode:
			st.Pos, st.Heading = m.graph.pos[s.a.idx], s.heading
		}
		if m.census.people[pi].Carer >= 0 && s.a.kind != anSpot {
			st.Pos = vec3(st.Pos).add(childShift)
		}
		return st, nil
	}
	lg, err := m.makeLeg(s.a, s.b)
	if err != nil {
		return State{}, err
	}
	d := (cal - s.t0) * s.speed
	pos, h, hok, bld, room := m.legAt(&lg, d)
	st.Activity, st.Speed = ActWalking, s.speed
	st.Pos = pos
	if hok {
		st.Heading = h
	}
	st.Seg, st.S, st.Len = i, math.Min(d, lg.total), lg.total
	if bld >= 0 {
		st.Building, st.Room = bld, room
		r := m.plan.Buildings()[bld].Rooms[room]
		st.Storey, st.RoomType = int8(r.Storey), uint8(r.Type)
	}
	if m.census.people[pi].Carer >= 0 {
		st.Pos = vec3(st.Pos).add(childShift.scale(childFade(&lg, d)))
	}
	return st, nil
}

// childShift is where a young child walks or stands relative to their
// carer outdoors (a fixed world offset of half a metre, so it never jumps
// when the carer turns). Indoors the child shares the carer's spot.
var childShift = vec3{0.42, 0, 0.27}

// childFade is 0 indoors, 1 outdoors, ramping over lateralFadeIn metres
// after leaving and before entering a building, so the child's offset is
// continuous.
func childFade(lg *leg, s float64) float64 {
	if lg.inside {
		return 0
	}
	fa, fb := 1.0, 1.0
	if lg.ra != nil || lg.a.kind == anBay {
		fa = math.Max(0, math.Min(1, (s-lg.l1)/lateralFadeIn))
	}
	if lg.rb != nil || lg.b.kind == anBay {
		fb = math.Max(0, math.Min(1, (lg.l2-s)/lateralFadeIn))
	}
	return math.Min(fa, fb)
}

// segAt returns the index of the segment containing cal (clamped).
func segAt(pl *Plan, cal float64) int {
	lo, hi := 0, pl.n-1
	for lo < hi {
		mid := (lo + hi + 1) / 2
		if pl.segs[mid].t0 <= cal {
			lo = mid
		} else {
			hi = mid - 1
		}
	}
	return lo
}
