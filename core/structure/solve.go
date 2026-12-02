package structure

import (
	"math"

	"ultrareal/core/material"
)

// Status is the per-element state. The numeric values equal the component
// state byte of docs/PROTOCOL.md (BUILDINGS section).
type Status uint8

const (
	Intact   Status = iota // 0
	Damaged                // 1: carries load, but damaged or highly utilised
	Detached               // 2: failed; falls as debris
	Removed                // 3: destroyed / deleted by an event
)

// Alive reports whether an element in this status is still part of the structure.
func (s Status) Alive() bool { return s <= Damaged }

// State is the mutable structural state of one building. Create it with
// Model.NewState. It is not safe for concurrent mutation.
type State struct {
	Status []Status
	Damage []float64 // accumulated damage 0..1 (1 = destroyed)
}

// NewState returns an all-intact state for m.
func (m *Model) NewState() *State {
	return &State{Status: make([]Status, len(m.elems)), Damage: make([]float64, len(m.elems))}
}

// Clone returns a deep copy of s.
func (s *State) Clone() *State {
	return &State{Status: append([]Status(nil), s.Status...), Damage: append([]float64(nil), s.Damage...)}
}

// Remove marks element i destroyed (e.g. a ComponentDestroyed event); a
// detached element (debris) can be destroyed too. It reports whether the
// state changed.
func (s *State) Remove(i int) bool {
	if s.Status[i] == Removed {
		return false
	}
	s.Status[i] = Removed
	s.Damage[i] = 1
	return true
}

// AddDamage adds d (0..1) to element i's accumulated damage. Damage reduces
// capacity linearly; at 1 the element is detached. It reports whether the
// element is now destroyed. It does not know the element's class: use
// Model.AddDamage, which keeps Ground elements in place.
func (s *State) AddDamage(i int, d float64) bool {
	if !s.Status[i].Alive() || !(d > 0) {
		return !s.Status[i].Alive()
	}
	s.Damage[i] = math.Min(1, s.Damage[i]+d)
	if s.Damage[i] >= 1 {
		s.Status[i] = Detached
		return true
	}
	s.Status[i] = Damaged
	return false
}

// AddDamage is State.AddDamage for element i of m, except that a Ground
// element (a foundation resting on the soil) never falls: at damage 1 it is
// wrecked in place (Damaged, damage 1) and still carries what stands on it,
// since the soil under it does. It reports whether the element is now
// destroyed (never for Ground).
func (m *Model) AddDamage(s *State, i int, d float64) bool {
	if m.elems[i].Class != Ground {
		return s.AddDamage(i, d)
	}
	if !s.Status[i].Alive() || !(d > 0) {
		return !s.Status[i].Alive()
	}
	s.Damage[i] = math.Min(1, s.Damage[i]+d)
	s.Status[i] = Damaged
	return false
}

// Reason explains a failure.
type Reason uint8

const (
	Unsupported Reason = iota + 1 // no load path to the ground
	Tipped                        // resting on supports that cannot hold it in equilibrium
	Crushed                       // compression capacity exceeded (incl. buckling)
	Bending                       // bending capacity exceeded over its span
	Shear                         // shear capacity exceeded
	Broken                        // accumulated damage reached 1
)

// Failure is one element that failed during a solve.
type Failure struct {
	Index       int32
	Reason      Reason
	Utilization float64 // demand / capacity at failure (0 for Unsupported/Tipped)
}

// Solver holds reusable scratch buffers. A Solver is not safe for
// concurrent use; use one per goroutine. The zero value is ready.
type Solver struct {
	reached  []bool
	queue    []int32
	pending  []int32
	load     []float64
	util     []float64
	failures []Failure
	sup      []support
	clus     []support
	rails    []support
	iv       []support
	gsup     []support // group supports, lines and rails (groupLines)
	glines   []support
	grails   []support
}

type support struct {
	c, lo, hi, cov float64
	wlo, whi       float64 // extent across the span (width direction)
	first, n       int     // clusters: the run of sorted supports they merge
}

// Utilization returns element i's demand/capacity ratio from the last Solve
// (0 for elements that are not checked).
func (sv *Solver) Utilization(i int) float64 { return sv.util[i] }

// Load returns the total vertical load in newtons carried by element i in the
// last Solve (own weight plus everything it supports).
func (sv *Solver) Load(i int) float64 { return sv.load[i] }

func (sv *Solver) ensure(n int) {
	if cap(sv.reached) < n {
		sv.reached = make([]bool, n)
		sv.load = make([]float64, n)
		sv.util = make([]float64, n)
		sv.pending = make([]int32, n)
		sv.queue = make([]int32, 0, n)
	}
	sv.reached = sv.reached[:n]
	sv.load = sv.load[:n]
	sv.util = sv.util[:n]
	sv.pending = sv.pending[:n]
}

// Solve propagates support loss and overload in s until nothing else fails
// and returns the elements that failed in this call, in failure order. The
// returned slice is reused by the next call. Failed elements become Detached;
// highly utilised survivors (≥ 85 %) become Damaged. Elements already
// detached or removed never come back, so applying more destruction can only
// grow the failed set.
func (sv *Solver) Solve(m *Model, s *State) []Failure {
	n := len(m.elems)
	sv.ensure(n)
	sv.failures = sv.failures[:0]
	for i := range n {
		if s.Status[i].Alive() && s.Damage[i] >= 1 && m.elems[i].Class != Ground {
			sv.fail(s, i, Broken, 1)
		}
	}
	for {
		if !sv.connect(m, s) {
			continue
		}
		sv.accumulate(m, s)
		if !sv.check(m, s) {
			break
		}
	}
	return sv.failures
}

func (sv *Solver) fail(s *State, i int, r Reason, u float64) {
	s.Status[i] = Detached
	sv.failures = append(sv.failures, Failure{Index: int32(i), Reason: r, Utilization: u})
}

// connect fails every alive element without a path to a Ground element.
// It returns true when nothing new failed.
func (sv *Solver) connect(m *Model, s *State) bool {
	q := sv.queue[:0]
	for i := range m.elems {
		sv.reached[i] = false
		if m.elems[i].Class == Ground && s.Status[i].Alive() {
			sv.reached[i] = true
			q = append(q, int32(i))
		}
	}
	for h := 0; h < len(q); h++ {
		i := q[h]
		for _, li := range m.upIdx[m.upStart[i]:m.upStart[i+1]] {
			j := m.links[li].Supported
			if m.carries[li] && !sv.reached[j] && s.Status[j].Alive() {
				sv.reached[j] = true
				q = append(q, j)
			}
		}
	}
	sv.queue = q
	ok := true
	for i := range m.elems {
		if s.Status[i].Alive() && !sv.reached[i] {
			sv.fail(s, i, Unsupported, 0)
			ok = false
		}
	}
	return ok
}

// accumulate computes the gravity load of every alive element, top down:
// an element passes its load to its alive supporters once every element it
// carries has passed its own (Kahn order on the support DAG). Elements on a
// cycle (malformed input) pass their load in index order afterwards.
func (sv *Solver) accumulate(m *Model, s *State) {
	q := sv.queue[:0]
	for i := range m.elems {
		sv.load[i] = 0
		sv.pending[i] = 0
		if !s.Status[i].Alive() {
			continue
		}
		sv.load[i] = m.elems[i].Mass * m.gravity
		for _, li := range m.upIdx[m.upStart[i]:m.upStart[i+1]] {
			if m.carries[li] && s.Status[m.links[li].Supported].Alive() {
				sv.pending[i]++
			}
		}
		if sv.pending[i] == 0 {
			q = append(q, int32(i))
		}
	}
	pass := func(i int32) {
		var wsum float64
		down := m.downIdx[m.downStart[i]:m.downStart[i+1]]
		for _, li := range down {
			if m.carries[li] && s.Status[m.links[li].Supporter].Alive() {
				wsum += m.weight[li]
			}
		}
		for _, li := range down {
			k := m.links[li].Supporter
			if !m.carries[li] || !s.Status[k].Alive() {
				continue
			}
			sv.load[k] += sv.load[i] * m.weight[li] / wsum
			sv.pending[k]--
			if sv.pending[k] == 0 {
				q = append(q, k)
			}
		}
	}
	h := 0
	drain := func() {
		for ; h < len(q); h++ {
			pass(q[h])
		}
	}
	drain()
	for i := range m.elems { // cycles: should not happen with well-formed input
		if s.Status[i].Alive() && sv.pending[i] > 0 {
			sv.pending[i] = -1 << 30
			pass(int32(i))
			drain()
		}
	}
	sv.queue = q
}

// check evaluates capacity. It returns true when something new failed.
func (sv *Solver) check(m *Model, s *State) bool {
	failed := false
	for i := range m.elems {
		sv.util[i] = 0
		if !s.Status[i].Alive() {
			continue
		}
		e := &m.elems[i]
		if m.braces[i] && !sv.braced(m, s, i) {
			sv.fail(s, i, Tipped, 0)
			failed = true
			continue
		}
		var u float64
		r := Reason(0)
		switch e.Class {
		case Column:
			u, r = sv.columnUtil(m, i), Crushed
		case Beam:
			u, r = sv.beamUtil(m, s, i)
		}
		sv.util[i] = u
		if u >= 1 || math.IsInf(u, 1) {
			sv.fail(s, i, r, u)
			failed = true
			continue
		}
		if u >= 0.85 && s.Status[i] == Intact {
			s.Status[i] = Damaged
		}
	}
	return failed
}

// braced reports whether a Braced element still has a structural holder:
// an element it supports or is braced by, or a jamb it hangs on.
func (sv *Solver) braced(m *Model, s *State, i int) bool {
	for _, li := range m.upIdx[m.upStart[i]:m.upStart[i+1]] {
		j := m.links[li].Supported
		if (m.carries[li] || m.links[li].Kind == Brace) && m.elems[j].Class != Payload && s.Status[j].Alive() {
			return true
		}
	}
	for _, li := range m.downIdx[m.downStart[i]:m.downStart[i+1]] {
		k := m.links[li].Supporter
		if m.links[li].Kind == Attached && m.elems[k].Class != Payload && s.Status[k].Alive() {
			return true
		}
	}
	return false
}

func props(e *Element) (material.Properties, float64) {
	p := material.MustGet(e.Material)
	sf := e.SectionFactor
	if sf <= 0 || sf > 1 {
		sf = 1
	}
	return p, sf
}

// slendernessLimit is the slenderness h/t at which the Rankine-style buckling
// reduction halves the crushing capacity.
const slendernessLimit = 30

func (sv *Solver) columnUtil(m *Model, i int) float64 {
	e := &m.elems[i]
	p, sf := props(e)
	t := math.Min(e.Size[0], e.Size[2])
	area := e.Size[0] * e.Size[2] * sf
	lambda := e.Size[1] / t / slendernessLimit
	phi := 1 / (1 + lambda*lambda)
	capacity := p.CompressiveStrength * area * phi
	return sv.load[i] / capacity
}

// beamUtil returns the bending/shear utilisation of a Beam over its alive
// supports, or +Inf with Reason Tipped if no direction can carry it.
func (sv *Solver) beamUtil(m *Model, s *State, i int) (float64, Reason) {
	e := &m.elems[i]
	b := m.aabb[i]
	attached := false
	nsup := 0
	hull := box{x0: math.Inf(1), z0: math.Inf(1), x1: math.Inf(-1), z1: math.Inf(-1)}
	for _, li := range m.downIdx[m.downStart[i]:m.downStart[i+1]] {
		if m.carries[li] && s.Status[m.links[li].Supporter].Alive() {
			nsup++
			if m.links[li].Kind == Attached {
				attached = true
			}
			c := m.contact[li]
			hull.x0, hull.z0 = math.Min(hull.x0, c.x0), math.Min(hull.z0, c.z0)
			hull.x1, hull.z1 = math.Max(hull.x1, c.x1), math.Max(hull.z1, c.z1)
		}
	}
	if nsup == 0 {
		return math.Inf(1), Unsupported
	}
	// Equilibrium on bearing supports: the centre of mass must lie over the
	// bounding box of the contacts in both horizontal axes. (A section of a
	// group may rest on lines its siblings provide: spanUtil checks it
	// against the group's lines.)
	if !attached && m.group[i] == nil {
		cx, cz := (b.x0+b.x1)/2, (b.z0+b.z1)/2
		tx, tz := 0.05+0.02*(b.x1-b.x0), 0.05+0.02*(b.z1-b.z0)
		if cx < hull.x0-tx || cx > hull.x1+tx || cz < hull.z0-tz || cz > hull.z1+tz {
			return math.Inf(1), Tipped
		}
	}
	best, bestR := math.Inf(1), Tipped
	if m.spanX[i] {
		if u, r := sv.spanUtil(m, s, i, e, b, true, attached); u < best {
			best, bestR = u, r
		}
	}
	if m.spanZ[i] {
		if u, r := sv.spanUtil(m, s, i, e, b, false, attached); u < best {
			best, bestR = u, r
		}
	}
	return best, bestR
}

// MaxBearingGap (m) is the longest stretch of a support line under a
// one-way member (joists, rafters) that may lack bearing: the members over
// a longer hole have nothing to rest on and the deck cannot carry them
// sideways.
const MaxBearingGap = 3.6

// bearingGap returns the longest stretch of [w0, w1] that one support line
// (supports sup, spanning [lo, hi] along the span) leaves without bearing,
// counting rails (supports running along the span) that cross the line.
func (sv *Solver) bearingGap(sup, rails []support, lo, hi, w0, w1 float64) float64 {
	iv := append(sv.iv[:0], sup...)
	for _, r := range rails {
		if r.lo <= hi && r.hi >= lo {
			iv = append(iv, r)
		}
	}
	for k := 1; k < len(iv); k++ { // insertion sort: lines have few supports
		for j := k; j > 0 && iv[j-1].wlo > iv[j].wlo; j-- {
			iv[j-1], iv[j] = iv[j], iv[j-1]
		}
	}
	sv.iv = iv
	at := w0
	gap := 0.0
	for _, sp := range iv {
		gap = math.Max(gap, sp.wlo-at)
		at = math.Max(at, sp.whi)
	}
	return math.Max(gap, w1-at)
}

// groupLines returns the support lines of section i of a Group for
// bending along X (alongX) or Z: the group's alive supports running across
// the span, clustered like spanUtil's, that cover oneWayCoverage of the
// group's width and leave no stretch without bearing longer than
// MaxBearingGap over the section's width [w0, w1] (bearing gaps are
// measured along the whole group, rails included). Supports under fallen
// sections still count: the walls are there.
func (sv *Solver) groupLines(m *Model, s *State, i int, alongX bool, w0, w1 float64) []support {
	gs, gr := sv.gsup[:0], sv.grails[:0]
	gw0, gw1 := math.Inf(1), math.Inf(-1)
	for _, j := range m.group[i] {
		b := m.aabb[j]
		if alongX {
			gw0, gw1 = math.Min(gw0, b.z0), math.Max(gw1, b.z1)
		} else {
			gw0, gw1 = math.Min(gw0, b.x0), math.Max(gw1, b.x1)
		}
		for _, li := range m.downIdx[m.downStart[j]:m.downStart[j+1]] {
			if !m.carries[li] || !s.Status[m.links[li].Supporter].Alive() {
				continue
			}
			c := m.contact[li]
			lo, hi, clo, chi := c.x0, c.x1, c.z0, c.z1
			if !alongX {
				lo, hi, clo, chi = c.z0, c.z1, c.x0, c.x1
			}
			if hi-lo > math.Max(compactSupport, chi-clo) {
				gr = append(gr, support{lo: lo, hi: hi, wlo: clo, whi: chi})
				continue
			}
			sp := support{c: (lo + hi) / 2, lo: lo, hi: hi, cov: chi - clo, wlo: clo, whi: chi}
			k := len(gs)
			gs = append(gs, sp)
			for k > 0 && (gs[k-1].c > sp.c || (gs[k-1].c == sp.c && gs[k-1].wlo > sp.wlo)) {
				gs[k] = gs[k-1]
				k--
			}
			gs[k] = sp
		}
	}
	sv.gsup, sv.grails = gs, gr
	lines := sv.glines[:0]
	const merge = 0.35
	for k, sp := range gs {
		if n := len(lines); n > 0 && sp.lo <= lines[n-1].hi+merge {
			c := &lines[n-1]
			c.hi = math.Max(c.hi, sp.hi)
			c.cov += sp.cov
			c.n++
			continue
		}
		sp.first, sp.n = k, 1
		lines = append(lines, sp)
	}
	out := lines[:0]
	for _, c := range lines {
		if c.cov >= oneWayCoverage*(gw1-gw0) && sv.gapOver(gs[c.first:c.first+c.n], gr, c.lo, c.hi, gw0, gw1, w0, w1) <= MaxBearingGap {
			out = append(out, c)
		}
	}
	sv.glines = lines
	return out
}

// gapOver is bearingGap over the group width [gw0, gw1] restricted to the
// stretches without bearing that reach into [w0, w1]: their full length.
func (sv *Solver) gapOver(sup, rails []support, lo, hi, gw0, gw1, w0, w1 float64) float64 {
	iv := append(sv.iv[:0], sup...)
	for _, r := range rails {
		if r.lo <= hi && r.hi >= lo {
			iv = append(iv, r)
		}
	}
	for k := 1; k < len(iv); k++ {
		for j := k; j > 0 && iv[j-1].wlo > iv[j].wlo; j-- {
			iv[j-1], iv[j] = iv[j], iv[j-1]
		}
	}
	sv.iv = iv
	at, gap := gw0, 0.0
	over := func(g0, g1 float64) {
		if g1 > g0 && g1 > w0 && g0 < w1 {
			gap = math.Max(gap, g1-g0)
		}
	}
	for _, sp := range iv {
		over(at, sp.wlo)
		at = math.Max(at, sp.whi)
	}
	over(at, gw1)
	return gap
}

// compactSupport (m): contacts no longer than this along the span count as
// point supports in both directions.
const compactSupport = 0.3

// oneWayCoverage is the share of a one-way member's width a support line
// must cover to count.
const oneWayCoverage = 0.25

// spanUtil analyses bending along building axis X (alongX) or Z: alive
// contacts that run across the span (or are compact) are clustered into
// support lines. The member is a
// continuous strip over those lines: clear gaps act as simply supported
// spans (wL²/8), free ends as cantilevers (wL²/2), which is only possible
// with an Attached support or with the centre of mass between the lines.
func (sv *Solver) spanUtil(m *Model, s *State, i int, e *Element, b box, alongX, attached bool) (float64, Reason) {
	a0, a1, w0, w1 := b.x0, b.x1, b.z0, b.z1
	if !alongX {
		a0, a1, w0, w1 = b.z0, b.z1, b.x0, b.x1
	}
	L, W := a1-a0, w1-w0
	sup := sv.sup[:0]
	rails := sv.rails[:0]
	for _, li := range m.downIdx[m.downStart[i]:m.downStart[i+1]] {
		if !m.carries[li] || !s.Status[m.links[li].Supporter].Alive() {
			continue
		}
		c := m.contact[li]
		lo, hi, clo, chi := c.x0, c.x1, c.z0, c.z1
		if !alongX {
			lo, hi, clo, chi = c.z0, c.z1, c.x0, c.x1
		}
		// A contact supports spanning in this direction only if it runs
		// across the span (a wall under the member's end) or is compact (a
		// column); a wall running along the span under one edge only
		// carries that edge.
		if hi-lo > math.Max(compactSupport, chi-clo) {
			// It still bears the members lying over it (an edge joist on
			// a side wall): it closes bearing gaps of the lines it crosses.
			rails = append(rails, support{lo: lo, hi: hi, wlo: clo, whi: chi})
			continue
		}
		sp := support{c: (lo + hi) / 2, lo: lo, hi: hi, cov: chi - clo, wlo: clo, whi: chi}
		// insertion sort by centre: supports per element are few
		k := len(sup)
		sup = append(sup, sp)
		for k > 0 && sup[k-1].c > sp.c {
			sup[k] = sup[k-1]
			k--
		}
		sup[k] = sp
	}
	sv.sup, sv.rails = sup, rails
	clus := sv.clus[:0]
	const merge = 0.35
	for k, sp := range sup {
		if n := len(clus); n > 0 && sp.lo <= clus[n-1].hi+merge {
			c := &clus[n-1]
			c.hi = math.Max(c.hi, sp.hi)
			c.cov += sp.cov
			c.n++
			continue
		}
		sp.first, sp.n = k, 1
		clus = append(clus, sp)
	}
	lines := clus
	switch {
	case e.Span != TwoWay && m.group[i] != nil:
		lines = sv.groupLines(m, s, i, alongX, w0, w1)
	case e.Span != TwoWay:
		// One-way systems (joists, rafters) only bear on lines that catch a
		// real share of their members (a corner pier under one joist end
		// cannot hold the floor) and leave no long stretch of members
		// without bearing.
		lines = clus[:0]
		for _, c := range clus {
			if c.cov >= oneWayCoverage*W && sv.bearingGap(sup[c.first:c.first+c.n], rails, c.lo, c.hi, w0, w1) <= MaxBearingGap {
				lines = append(lines, c)
			}
		}
	}
	sv.clus = clus
	if len(lines) == 0 {
		return math.Inf(1), Tipped
	}
	if !attached {
		com := (a0 + a1) / 2
		tol := 0.05 + 0.02*L
		if com < lines[0].lo-tol || com > lines[len(lines)-1].hi+tol {
			return math.Inf(1), Tipped
		}
	}
	gap := 0.0
	for k := 1; k < len(lines); k++ {
		gap = math.Max(gap, lines[k].lo-lines[k-1].hi)
	}
	cant := math.Max(lines[0].lo-a0, a1-lines[len(lines)-1].hi)
	cant = math.Max(cant, 0)
	p, sf := props(e)
	t := e.Depth
	if t <= 0 {
		t = e.Size[1]
	}
	q := sv.load[i] / (L * W) // N/m²
	moment := q * math.Max(gap*gap/8, cant*cant/2)
	shear := q * math.Max(gap/2, cant)
	dmg := 1 - s.Damage[i]
	mCap := p.FlexuralStrength * sf * t * t / 6 * dmg
	vCap := p.ShearStrength * sf * t * 2 / 3 * dmg
	um, uv := moment/mCap, shear/vCap
	if uv > um {
		return uv, Shear
	}
	return um, Bending
}
