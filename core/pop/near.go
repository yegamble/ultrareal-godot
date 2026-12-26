package pop

import (
	"math"

	"ultrareal/core/proto"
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

	// Client-reported obstacles (the player, large bodies).
	bodyRadius   = 0.3  // m, a walker's half width
	obstacleGap  = 0.15 // m, clearance kept beyond the touching distance
	obstacleLook = 3.5  // m ahead (from the walker's position) an obstacle is reacted to
	obstacleBand = 1.2  // m, an obstacle counts if its base is within this of the walker's feet
	maxDetour    = 1.3  // m, lateral offset allowed to step around an obstacle (off the sidewalk edge)
	maxWaitLag   = 8.0  // m a waiting walker may fall behind the plan (~6 s at walking speed)
	sideTau      = 0.35 // s, lateral relaxation while stepping around an obstacle
	minSideFade  = 0.25 // lateral fade below which a walker cannot step aside (doorways): it waits
	stopGap      = 0.5  // m between the clearance circle and where a blocked walker stops
)

// obstacleAction is what a walker does about the obstacles ahead.
type obstacleAction uint8

const (
	obsNone  obstacleAction = iota
	obsAvoid                // steps around (lateral target set)
	obsWait                 // stops until the way is clear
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
	dir     [2]float64
	walk    bool
	tr      planTransition // walking over to a changed plan
	obs     obstacleAction // reaction to client obstacles at the last tick
	stopped bool           // standing still for an obstacle (reported idle, speed 0)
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
// offsets and following lag from local avoidance (other walkers and the
// client-reported obstacles obs), positions from their plan legs.
func (p *Population) updateNear(dt float64, obs []proto.Obstacle) {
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
	sideRelax := 1 - math.Exp(-dt/sideTau)
	for i := range act {
		n := &act[i]
		if n.fresh {
			n.obs, n.stopped = obsNone, false
			continue
		}
		if !n.walk {
			n.obs, n.stopped = obsNone, false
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
		// Client obstacles (the player...) override the walker rules: step
		// around with clearance, or stop until the way is clear.
		r := relax
		oa, side, stop := obstacleResponse(n, obs)
		n.obs = oa
		if oa != obsNone {
			target, r = side, sideRelax
		}
		n.lat += (target - n.lat) * r
		// Targets stay within maxLateral except around obstacles; the
		// offset relaxes back afterwards (never clamped in one step).
		n.lat = math.Max(-maxDetour, math.Min(maxDetour, n.lat))
		n.stopped = stop && n.lag < maxWaitLag
		switch {
		case stop:
			n.lag = math.Min(math.Max(n.lag, maxWaitLag), n.lag+n.far.Speed*dt) // hold position
		case blocked:
			n.lag = math.Max(n.lag, math.Min(maxLag, n.lag+0.3*n.far.Speed*dt))
		default:
			n.lag = math.Max(0, n.lag-catchUp*n.far.Speed*dt)
		}
	}
	// 3. Positions.
	for i := range act {
		p.placeNear(&act[i])
		act[i].fresh = false
	}
}

// obstacleResponse decides how walker n reacts to the client obstacles: the
// nearest obstacle ahead (from n's last rendered position along its plan
// direction) whose clearance circle would touch n's lateral line (current
// or default keep-right) is passed on the side needing the smaller change
// (ties: right) if the offset fits on the sidewalk (maxLateral) or, failing
// that, just off it (maxDetour); otherwise, or where the walker cannot step
// aside (doorways, path ends), it walks up to stopGap short of the
// clearance circle and waits there (at most maxWaitLag behind its plan).
// It also stops while the obstacle is close and the sidestep is not
// complete yet. Pure function of n and obs (deterministic given the
// reported positions).
func obstacleResponse(n *near, obs []proto.Obstacle) (act obstacleAction, target float64, stop bool) {
	if len(obs) == 0 {
		return obsNone, 0, false
	}
	dx0, dz0 := n.dir[0], n.dir[1]
	rx, rz := -dz0, dx0 // right of the travel direction
	fade := n.outdoor
	latEff := n.lat * fade
	defEff := keepRight * fade
	best, bestAhead := -1, math.Inf(1)
	var bestOl, bestC float64
	for k := range obs {
		o := &obs[k]
		if math.Abs(o.Pos[1]-n.pos[1]) > obstacleBand {
			continue // other storey, or flying over
		}
		c := float64(o.RadiusM) + bodyRadius + obstacleGap
		ox, oz := o.Pos[0]-n.pos[0], o.Pos[2]-n.pos[2]
		ahead := ox*dx0 + oz*dz0
		if ahead < -c || ahead > obstacleLook+float64(o.RadiusM) {
			continue
		}
		ol := latEff + ox*rx + oz*rz // obstacle offset from the walker's centre line
		if math.Abs(ol-latEff) >= c && math.Abs(ol-defEff) >= c {
			continue // clear of both the current and the default line
		}
		if ahead < bestAhead {
			best, bestAhead, bestOl, bestC = k, ahead, ol, c
		}
	}
	if best < 0 {
		return obsNone, 0, false
	}
	if fade < minSideFade {
		return obsWait, n.lat, bestAhead < bestC+stopGap
	}
	left, right := (bestOl-bestC)/fade, (bestOl+bestC)/fade
	pick := func(lim float64) (float64, bool) {
		lok, rok := math.Abs(left) <= lim, math.Abs(right) <= lim
		switch {
		case lok && rok:
			if math.Abs(left-n.lat) < math.Abs(right-n.lat) {
				return left, true
			}
			return right, true
		case rok:
			return right, true
		case lok:
			return left, true
		}
		return 0, false
	}
	t, ok := pick(maxLateral)
	if !ok {
		t, ok = pick(maxDetour)
	}
	if !ok {
		return obsWait, n.lat, bestAhead < bestC+stopGap
	}
	// Close to it and not yet beside it: stop while stepping aside.
	stop = bestAhead < bestC+0.3 && math.Abs(bestOl-latEff) < bestC-0.05
	return obsAvoid, t, stop
}

// placeNear computes the rendered position of an active person from its
// plan state, lag and lateral offset.
func (p *Population) placeNear(n *near) {
	if n.tr.on {
		p.placeTransition(n)
	} else {
		p.placePlan(n)
		if n.stopped && n.act == ActWalking {
			n.act, n.speed = ActIdle, 0 // waiting for an obstacle to clear
		}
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
		if i := f.Seg; along < 0 && pl.day == f.Day && i > 0 && pl.segs[i-1].walk {
			// Lagging (waiting for an obstacle) across the start of a walk
			// that directly follows another: still on the previous one.
			s = &pl.segs[i-1]
			along = math.Max(0, s.length+along)
		}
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
		// Keep the right-hand offset continuous around corners. Rotating
		// it by an entire street angle in one tick teleports the walker.
		// Use a stride-length chord, shortening the offset in sharp bends.
		const halfStride = 0.75
		s := along - lg.l1
		a, _, _ := p.m.graph.pathAt(lg.p, lg.rev, s-halfStride)
		b, _, _ := p.m.graph.pathAt(lg.p, lg.rev, s+halfStride)
		if h, ok := heading(a, b); ok {
			n.heading = h
		}
		off := n.lat * n.outdoor / (2 * halfStride)
		pos[0] -= off * (b[2] - a[2])
		pos[2] += off * (b[0] - a[0])
	}
	n.pos = pos
}
