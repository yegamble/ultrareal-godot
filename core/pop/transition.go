package pop

import "math"

// Transitions: when plans change under visible people (EnvControl clock
// jump or weather override, a home becoming uninhabitable or habitable
// again) the new plan may put a person somewhere else at once. Active
// people never jump: a person who was walking finishes the walk they were
// on, then walks (on the walkway graph and indoor routes) to where the new
// plan has them - the anchor of its current stay, or the destination of its
// current walk - and rejoins the plan there: at once when the plan stays
// at that anchor, by waiting when the plan is still walking toward it, or
// following a few metres behind (near-tier lag, made up at 25 % extra
// speed) when the plan has just left it. People who were staying start
// walking from their spot. At most maxTransitionLegs legs; if no walkway
// path exists the person switches directly.
const maxTransitionLegs = 8

// planTransition is an active person's walk over to a changed plan.
type planTransition struct {
	on     bool
	moving bool    // walking lg; else standing at cur
	lg     leg     // current leg (moving)
	t0     float64 // sim time at arc length along0
	along0 float64
	speed  float64
	cur    anchor // where the person stands, or the end of lg
	legs   int
}

// beginTransitions starts a transition for every active person whose cached
// plan predates the current epoch (their state of the previous tick, n.far,
// comes from that plan). simDT is the sim time since that tick.
func (p *Population) beginTransitions(simDT float64) {
	for i := range p.active {
		n := &p.active[i]
		if n.fresh || n.tr.on || n.far.Away || n.far.InCar {
			continue
		}
		c := p.cachedOf(int(n.res))
		if c == nil || !c.ok || c.epoch == p.epoch || c.day != n.far.Day {
			continue
		}
		pl := &c.plan
		f := &n.far
		tr := planTransition{on: true}
		switch {
		case f.Seg >= 0:
			s := &pl.segs[f.Seg]
			lg, err := p.m.makeLeg(s.a, s.b)
			if err != nil {
				continue
			}
			tr.moving, tr.lg, tr.speed, tr.cur = true, lg, s.speed, s.b
			tr.along0 = math.Max(0, f.S-n.lag) + s.speed*simDT
		case n.lag > 0 && f.Index > 0 && pl.segs[f.Index-1].walk:
			s := &pl.segs[f.Index-1]
			lg, err := p.m.makeLeg(s.a, s.b)
			if err != nil {
				continue
			}
			tr.moving, tr.lg, tr.speed, tr.cur = true, lg, s.speed, s.b
			tr.along0 = math.Max(0, lg.total-n.lag) + s.speed*simDT
		default:
			tr.cur = pl.segs[f.Index].a
		}
		// The start time is the current tick: t0 = (previous tick + simDT).
		// stepTransition receives that time; mark t0 unset with NaN.
		tr.t0 = math.NaN()
		n.tr = tr
		n.lag = 0
	}
}

// stepTransition advances n's transition to sim time t (n.far already holds
// the new plan's state at t).
func (p *Population) stepTransition(n *near, t float64) {
	tr := &n.tr
	if math.IsNaN(tr.t0) {
		tr.t0 = t
		if tr.moving && p.sameWalk(n, tr) {
			// The new plan continues the walk the person is on: no detour.
			n.lag = n.far.S - tr.along0
			tr.on = false
			return
		}
	}
	if tr.moving {
		if tr.along0+(t-tr.t0)*tr.speed < tr.lg.total {
			return
		}
		tr.moving = false // arrived at tr.cur
	}
	pl := p.planOf(int(n.res))
	f := &n.far
	for range maxTransitionLegs {
		s := &pl.segs[f.Index]
		var target anchor
		switch {
		case f.Away:
			if tr.cur.kind == anAway {
				tr.on = false
				return
			}
			target = anchor{kind: anAway}
		case f.Seg < 0: // the plan stays somewhere
			if s.a == tr.cur {
				tr.on = false
				return
			}
			target = s.a
		default: // the plan walks s.a -> s.b
			if s.a == tr.cur && f.S <= 1.5 {
				n.lag = f.S // follow just behind, catch up
				tr.on = false
				return
			}
			if s.b == tr.cur {
				return // wait here for the plan to arrive
			}
			target = s.b
		}
		if tr.legs >= maxTransitionLegs {
			tr.on = false
			return
		}
		lg, err := p.m.makeLeg(tr.cur, target)
		if err != nil {
			tr.on = false
			return
		}
		tr.legs++
		tr.cur = target
		if lg.total < 1e-6 {
			continue
		}
		tr.moving, tr.lg, tr.t0, tr.along0 = true, lg, t, 0
		tr.speed = float64(p.m.census.people[n.res].Speed)
		if tr.speed <= 0 {
			tr.speed = 1.3
		}
		return
	}
	tr.on = false
}

// sameWalk reports whether the new plan state walks the leg tr is on, at
// or slightly ahead of the person.
func (p *Population) sameWalk(n *near, tr *planTransition) bool {
	f := &n.far
	if f.Seg < 0 || f.Away {
		return false
	}
	s := &p.planOf(int(n.res)).segs[f.Seg]
	d := f.S - tr.along0
	return s.a == tr.lg.a && s.b == tr.lg.b && d >= -1e-6 && d <= maxLag
}

// placeTransition places a person in transition: on its leg, or standing
// at its anchor.
func (p *Population) placeTransition(n *near) {
	tr := &n.tr
	n.outdoor = 0
	if tr.moving {
		// t0 is set by stepTransition before any placement.
		along := tr.along0 + (p.now-tr.t0)*tr.speed
		p.placeOnLeg(n, &tr.lg, along, tr.speed)
		return
	}
	st := p.m.anchorState(int(n.res), tr.cur)
	n.pos, n.heading, n.speed, n.act = st.Pos, st.Heading, 0, ActIdle
	n.bld, n.storey, n.roomTyp = st.Building, st.Storey, st.RoomType
}

// anchorState is resident pi standing at anchor a (position, facing,
// building context), like a stay there.
func (m *Model) anchorState(pi int, a anchor) State {
	var pl Plan
	pl.n = 1
	pl.segs[0] = seg{a: a, t1: math.Inf(1)}
	st, _ := m.stateIn(pi, &pl, 0)
	return st
}
