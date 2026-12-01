package pop

import (
	"math"
)

// Near-tier tuning.
const (
	keepRight     = 0.2  // default lateral offset to the right on sidewalks, m
	passOffset    = 0.5  // lateral offset when passing oncoming people, m
	maxLateral    = 0.55 // sidewalks are 1.5-1.8 m wide
	latTau        = 0.7  // s, lateral relaxation time
	maxLag        = 2.0  // m a person may fall behind their plan
	catchUp       = 0.25 // fraction of walking speed used to make up lag
	avoidRadius   = 2.0  // m, interaction range
	blockGap      = 0.8  // m, following distance that blocks
	lateralFadeIn = 2.5  // m from either end of the outdoor part
)

// near is the individually simulated state of an active person.
type near struct {
	res      int32
	lag      float64 // meters behind the plan along the current walk
	lat      float64 // lateral offset (right positive), m
	pos      vec3
	heading  float64
	speed    float64
	act      Activity
	far      State
	outdoor  float64 // lateral fade factor (0 indoors / at stays)
	entered  bool    // not yet reported in a batch
	fresh    bool    // entered this tick: placed exactly where the plan says
	bld      int32   // building the rendered position is inside, -1 outdoors
	storey   int8
	roomTyp  uint8
	place    placeKey
	hasPlace bool
	// walk direction for avoidance (unit, XZ)
	dir  [2]float64
	walk bool
	tr   planTransition // walking over to a changed plan
}

type placeKey struct {
	building int32
	purpose  Purpose
	storey   int8
	room     uint8
}

// spatial is a fixed-capacity spatial hash over active walkers (no
// allocation per tick).
type spatial struct {
	head []int32
	next []int32
	cell []int64
	mask int64
}

func newSpatial(capacity int) spatial {
	n := 1
	for n < 2*capacity+16 {
		n <<= 1
	}
	return spatial{head: make([]int32, n), next: make([]int32, capacity), cell: make([]int64, capacity), mask: int64(n - 1)}
}

func cellKey(x, z float64) (int64, int64) {
	return int64(math.Floor(x / avoidRadius)), int64(math.Floor(z / avoidRadius))
}

func hashCell(cx, cz int64) int64 { return (cx*73856093 ^ cz*19349663) & 0x7fffffffffffffff }

func (s *spatial) reset() {
	for i := range s.head {
		s.head[i] = -1
	}
}

func (s *spatial) insert(i int, x, z float64) {
	cx, cz := cellKey(x, z)
	h := hashCell(cx, cz) & s.mask
	s.cell[i] = cx<<32 ^ (cz & 0xffffffff)
	s.next[i] = s.head[h]
	s.head[h] = int32(i)
}

// updateNear advances the active people by dt sim seconds: lateral
// offsets and following lag from local avoidance, positions from their
// plan legs.
func (p *Population) updateNear(dt float64) {
	act := p.active
	// 1. Plan state and base direction of every active person.
	p.grid.reset()
	for i := range act {
		n := &act[i]
		n.walk = n.far.Seg >= 0 && !n.far.Away && !n.tr.on
		n.dir = [2]float64{math.Sin(n.far.Heading), math.Cos(n.far.Heading)}
		if n.walk {
			p.grid.insert(i, n.far.Pos[0], n.far.Pos[2])
		}
	}
	// 2. Avoidance among walkers.
	relax := 1 - math.Exp(-dt/latTau)
	for i := range act {
		n := &act[i]
		if n.fresh {
			continue
		}
		if !n.walk {
			n.lat -= n.lat * relax
			n.lag = math.Max(0, n.lag-catchUp*1.4*dt)
			continue
		}
		target := keepRight
		blocked := false
		cx, cz := cellKey(n.far.Pos[0], n.far.Pos[2])
		for dx := int64(-1); dx <= 1; dx++ {
			for dz := int64(-1); dz <= 1; dz++ {
				h := hashCell(cx+dx, cz+dz) & p.grid.mask
				want := (cx+dx)<<32 ^ ((cz + dz) & 0xffffffff)
				for j := p.grid.head[h]; j >= 0; j = p.grid.next[j] {
					if int(j) == i || p.grid.cell[j] != want {
						continue
					}
					o := &act[j]
					rx, rz := o.far.Pos[0]-n.far.Pos[0], o.far.Pos[2]-n.far.Pos[2]
					d := math.Hypot(rx, rz)
					if d > avoidRadius || d < 1e-9 {
						continue
					}
					ahead := rx*n.dir[0] + rz*n.dir[1]
					if ahead <= 0 {
						continue
					}
					align := n.dir[0]*o.dir[0] + n.dir[1]*o.dir[1]
					switch {
					case align < -0.5: // oncoming: both keep further right
						target = passOffset
					case align > 0.7 && ahead < blockGap+0.4:
						side := math.Abs((n.lat) - (o.lat))
						if n.far.Speed > o.far.Speed+0.05 && d > 0.3 {
							target = -0.35 // overtake on the left
						} else if side < 0.45 && ahead < blockGap {
							blocked = true
						}
					}
				}
			}
		}
		n.lat += (target - n.lat) * relax
		n.lat = math.Max(-maxLateral, math.Min(maxLateral, n.lat))
		if blocked {
			n.lag = math.Min(maxLag, n.lag+0.3*n.far.Speed*dt)
		} else {
			n.lag = math.Max(0, n.lag-catchUp*n.far.Speed*dt)
		}
	}
	// 3. Positions.
	for i := range act {
		p.placeNear(&act[i])
		act[i].fresh = false
	}
}

// placeNear computes the rendered position of an active person from its
// plan state, lag and lateral offset.
func (p *Population) placeNear(n *near) {
	if n.tr.on {
		p.placeTransition(n)
	} else {
		p.placePlan(n)
	}
	if p.editOff != nil && n.bld < 0 && !n.far.Away {
		n.pos[1] += p.editOff(n.pos[0], n.pos[2])
	}
}

// placePlan places n on its plan (lag and lateral offset applied).
func (p *Population) placePlan(n *near) {
	f := &n.far
	n.pos, n.heading, n.speed, n.act = f.Pos, f.Heading, f.Speed, f.Activity
	n.bld, n.storey, n.roomTyp = f.Building, f.Storey, f.RoomType
	n.outdoor = 0
	if f.Away {
		return
	}
	pl := p.planOf(int(n.res))
	var s *seg
	var along float64
	switch {
	case f.Seg >= 0:
		s, along = &pl.segs[f.Seg], f.S-n.lag
	case n.lag > 0:
		// Just arrived: still finishing the last metres of the previous walk.
		if i := f.Index; pl.day == f.Day && i > 0 && pl.segs[i-1].walk {
			s = &pl.segs[i-1]
			along = s.length - n.lag
		}
	}
	if s == nil {
		return
	}
	lg, err := p.m.makeLeg(s.a, s.b)
	if err != nil {
		return
	}
	p.placeOnLeg(n, &lg, along, s.speed)
}

// placeOnLeg places n walking at arc length along of lg.
func (p *Population) placeOnLeg(n *near, lg *leg, along, speed float64) {
	pos, h, hok, bld, room := p.m.legAt(lg, along)
	if hok {
		n.heading = h
	}
	n.bld, n.storey, n.roomTyp = bld, 0, 255
	if bld >= 0 {
		r := p.m.plan.Buildings()[bld].Rooms[room]
		n.storey, n.roomTyp = int8(r.Storey), uint8(r.Type)
	}
	n.act, n.speed = ActWalking, speed
	if bld < 0 && !lg.inside {
		// Fade the lateral offset in and out over the outdoor part.
		fade := math.Min(along-lg.l1, lg.l2-along) / lateralFadeIn
		n.outdoor = math.Max(0, math.Min(1, fade))
	}
	if p.m.census.people[n.res].Carer >= 0 {
		pos = pos.add(childShift.scale(childFade(lg, along)))
	}
	if n.outdoor > 0 {
		sn, cs := math.Sincos(n.heading)
		off := n.lat * n.outdoor
		pos[0] -= off * cs // right = -X local = (-cos, sin)
		pos[2] += off * sn
	}
	n.pos = pos
}
