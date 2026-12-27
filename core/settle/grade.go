package settle

import (
	"math"
	"slices"
)

// SurfaceKind is the terrain surface class (TERRAIN aux bits 0-1).
type SurfaceKind uint8

const (
	SurfaceNatural  SurfaceKind = 0
	SurfaceAsphalt  SurfaceKind = 1
	SurfaceSidewalk SurfaceKind = 2 // concrete: sidewalks, driveways
	SurfaceYard     SurfaceKind = 3 // mown lawn: yards, verges, parks
)

// Grading parameters (metres).
const (
	padMargin   = 2.0  // level apron around a building footprint
	padBlend    = 7.0  // cut/fill slope from the pad into natural ground
	roadBlend   = 7.0  // cut/fill slope beyond the road reserve
	driveBlend  = 1.5  // shoulders of a driveway
	kerbHeight  = 0.12 // sidewalk / verge above the carriageway
	kerbRamp    = 0.3  // width over which the terrain rises at the kerb
	bulbOuterRF = 0.3
)

// maxCellPads bounds the building pads heightIn considers per grading cell
// (footprints are >= 3 m apart, so a 16 m cell never holds this many).
const maxCellPads = 16

type padFeature struct {
	core OBB
	h    float64
}

// gradeCell lists the features influencing one cell, in application order.
type gradeCell struct {
	pads   []int32
	drives []int32
	lots   []int32
	segs   []segRef // sorted by (road, seg)
	bulbs  []int32  // road indices
}

type gradeIndex struct {
	x0, z0, cell float64
	n, nz        int
	cells        []gradeCell
	pads         []padFeature
	footprints   []OBB
	// Sparse vegetation-only entries. Legacy plans leave this nil.
	sightlines map[*gradeCell][]Vec2
}

func (pl *planner) buildGradeIndex() {
	// The index is centred on the origin. A regional plan swaps pl.tg for
	// a small lot-fitting window, but its roads span the whole world.
	x0, z0 := pl.tg.x0, pl.tg.z0
	if pl.region != nil {
		x0, z0 = -pl.p.half, -pl.p.half
	}
	g := &gradeIndex{x0: x0, z0: z0, cell: 16}
	g.n = int(math.Ceil(-2*g.x0/g.cell)) + 1
	g.nz = int(math.Ceil(-2*g.z0/g.cell)) + 1
	g.cells = make([]gradeCell, g.n*g.nz)
	each := func(mn, mx Vec2, fn func(c *gradeCell)) {
		i0 := max(0, int(math.Floor((mn.X-g.x0)/g.cell)))
		j0 := max(0, int(math.Floor((mn.Z-g.z0)/g.cell)))
		i1 := min(g.n-1, int(math.Floor((mx.X-g.x0)/g.cell)))
		j1 := min(g.nz-1, int(math.Floor((mx.Z-g.z0)/g.cell)))
		for j := j0; j <= j1; j++ {
			for i := i0; i <= i1; i++ {
				fn(&g.cells[j*g.n+i])
			}
		}
	}
	if pl.region != nil {
		pl.indexSightlines(g, each)
	}
	for _, b := range pl.buildings {
		fp := b.footprint()
		g.footprints = append(g.footprints, fp)
		core := fp.Grow(padMargin)
		id := int32(len(g.pads))
		g.pads = append(g.pads, padFeature{core: core, h: b.Origin[1]})
		mn, mx := core.Grow(padBlend).Bounds()
		each(mn, mx, func(c *gradeCell) { c.pads = append(c.pads, id) })
	}
	for i, d := range pl.drives {
		mn, mx := d.box.Grow(driveBlend + 0.5).Bounds()
		each(mn, mx, func(c *gradeCell) { c.drives = append(c.drives, int32(i)) })
	}
	for i, l := range pl.lots {
		mn, mx := l.Box.Bounds()
		each(mn, mx, func(c *gradeCell) { c.lots = append(c.lots, int32(i)) })
	}
	for _, r := range pl.roads {
		reach := r.HalfCorridor() + roadBlend + segBlend + 0.5
		for s := 1; s < len(r.Pts); s++ {
			a, b := r.Pts[s-1], r.Pts[s]
			mn := Vec2{math.Min(a.X, b.X) - reach, math.Min(a.Z, b.Z) - reach}
			mx := Vec2{math.Max(a.X, b.X) + reach, math.Max(a.Z, b.Z) + reach}
			ref := segRef{int32(r.Index), int32(s - 1)}
			each(mn, mx, func(c *gradeCell) { c.segs = append(c.segs, ref) })
		}
		if r.CulDeSac {
			e := r.Pts[len(r.Pts)-1]
			rr := r.bulbOuter() + roadBlend + 0.5
			each(Vec2{e.X - rr, e.Z - rr}, Vec2{e.X + rr, e.Z + rr}, func(c *gradeCell) { c.bulbs = append(c.bulbs, int32(r.Index)) })
		}
	}
	for i := range g.cells {
		c := &g.cells[i]
		c.segs = slices.Compact(c.segs) // already grouped by road, then segment
	}
	pl.grade = g
}

func (r *Road) bulbOuter() float64 { return r.BulbR + r.spec.Verge + r.spec.Sidewalk + bulbOuterRF }

// footprint returns the building footprint (bounding rectangle) in world space.
func (b *Building) footprint() OBB {
	return OBB{C: Vec2{b.Origin[0], b.Origin[2]}, U: yawLocalToWorld(b.Yaw, 1, 0), HU: b.HalfW, HV: b.HalfD}
}

// Footprint returns the building's footprint rectangle in world space.
func (b *Building) Footprint() OBB { return b.footprint() }

func (g *gradeIndex) cellAt(x, z float64) *gradeCell {
	i := int(math.Floor((x - g.x0) / g.cell))
	j := int(math.Floor((z - g.z0) / g.cell))
	if i < 0 || j < 0 || i >= g.n || j >= g.nz {
		return nil
	}
	return &g.cells[j*g.n+i]
}

// roadHit is the nearest point of one road to a query position.
type roadHit struct {
	road int
	d, s float64
	h    float64 // continuous profile height (see roadHits)
}

// segBlend is the distance band (m) over which nearby segments of one road
// share the target height, so that it stays continuous where the nearest
// segment changes (inside of bends).
const segBlend = 1.5

// roadHits calls fn for each road near q with its nearest distance, arc
// length and target height, in road order. The target height is the
// average of the segment-wise profile heights weighted by
// (1 - (d_k - d_min)/segBlend)², a partition of unity that is continuous in q.
func (p *Plan) roadHits(c *gradeCell, q Vec2, fn func(roadHit)) {
	segs := c.segs
	for i := 0; i < len(segs); {
		r := segs[i].Road
		best := roadHit{road: int(r), d: math.Inf(1)}
		rd := p.roads[r]
		var dist [64]struct{ d, t float64 }
		j := i
		for ; j < len(segs) && segs[j].Road == r; j++ {
			k := segs[j].Seg
			d, t := segDist(q, rd.Pts[k], rd.Pts[k+1])
			if j-i < len(dist) {
				dist[j-i].d, dist[j-i].t = d, t
			}
			if d < best.d {
				best.d, best.s = d, lerp(rd.S[k], rd.S[k+1], t)
			}
		}
		if rd.H != nil && best.d < rd.HalfCorridor()+roadBlend {
			var wsum, hsum float64
			for n, sr := range segs[i:j] {
				k := sr.Seg
				var d, t float64
				if n < len(dist) {
					d, t = dist[n].d, dist[n].t
				} else {
					d, t = segDist(q, rd.Pts[k], rd.Pts[k+1])
				}
				if x := 1 - (d-best.d)/segBlend; x > 0 {
					w := x * x
					wsum += w
					hsum += w * lerp(rd.H[k], rd.H[k+1], t)
				}
			}
			best.h = hsum / wsum
		}
		i = j
		fn(best)
	}
}

// Height returns the graded terrain height at (x, z) given the natural
// height base there: building pads are levelled (with a cut/fill slope
// blending into natural ground), driveways ramp from the kerb to the pad,
// road beds follow the grade-limited road profile across the full reserve
// with the verge and sidewalk raised behind the kerb. Every feature blends
// with a C¹ smoothstep, so the result is continuous in (x, z).
func (p *Plan) Height(x, z, base float64) float64 {
	c := p.grade.cellAt(x, z)
	if c == nil {
		return base
	}
	return p.heightIn(c, Vec2{x, z}, base)
}

// heightIn is Height with the grading features of c (the cell containing
// q, or a subset of it holding every feature that can influence q).
func (p *Plan) heightIn(c *gradeCell, q Vec2, base float64) float64 {
	h, _ := p.gradeIn(c, q, base, false)
	return h
}

// gradeIn computes heightIn and, if withSurface, surfaceIn in one walk over
// the cell's features (one roadHits pass instead of two). The height is
// computed by exactly the same operations either way.
func (p *Plan) gradeIn(c *gradeCell, q Vec2, base float64, withSurface bool) (float64, SurfaceKind) {
	var sa surfAcc
	h := base
	// lock_i is 1 within 0.5 m of building i's footprint and fades to 0 at
	// 1.5 m: there no other grading feature may disturb the pad. Footprints
	// are ≥ 3 m apart, so lock zones never overlap.
	var lock [maxCellPads]float64
	pads := c.pads
	if len(pads) > len(lock) {
		pads = pads[:len(lock)]
	}
	keep := 0.0
	for k, i := range pads {
		lock[k] = 1 - smoothstep(0.5, 1.5, p.grade.footprints[i].SignedDist(q))
		keep = math.Max(keep, lock[k])
	}
	for k, i := range pads {
		f := &p.grade.pads[i]
		w := 1 - smoothstep(0, padBlend, f.core.SignedDist(q))
		for m := range pads {
			if m != k {
				w *= 1 - lock[m]
			}
		}
		if w > 0 {
			h += (f.h - h) * w
		}
	}
	driveW := 0.0
	for _, i := range c.drives {
		d := &p.drives[i]
		u, _ := d.box.Local(q)
		t := clamp((u+d.box.HU)/(2*d.box.HU), 0, 1)
		target := lerp(d.ha, d.hb, t)
		sd := d.box.SignedDist(q)
		if w := (1 - smoothstep(0, driveBlend, sd)) * (1 - keep); w > 0 {
			h += (target - h) * w
		}
		driveW = math.Max(driveW, 1-smoothstep(-0.2, 0.3, sd))
	}
	bi := 0
	p.roadHits(c, q, func(hit roadHit) {
		r := p.roads[hit.road]
		if withSurface {
			sa.consider(hit.d, r.HalfAsphalt(), r)
		}
		// cul-de-sac bulbs of earlier roads apply in road order too
		for ; bi < len(c.bulbs) && int(c.bulbs[bi]) < hit.road; bi++ {
			h = p.applyBulb(h, q, int(c.bulbs[bi]), driveW, keep)
		}
		w := (1 - smoothstep(r.HalfCorridor(), r.HalfCorridor()+roadBlend, hit.d)) * (1 - keep)
		if w <= 0 {
			return
		}
		target := hit.h + kerbHeight*smoothstep(r.HalfAsphalt(), r.HalfAsphalt()+kerbRamp, hit.d)*(1-driveW)
		h += (target - h) * w
	})
	for ; bi < len(c.bulbs); bi++ {
		h = p.applyBulb(h, q, int(c.bulbs[bi]), driveW, keep)
	}
	if !withSurface {
		return h, SurfaceNatural
	}
	return h, p.finishSurface(c, q, &sa)
}

func (p *Plan) applyBulb(h float64, q Vec2, ri int, driveW, keep float64) float64 {
	r := p.roads[ri]
	n := len(r.Pts)
	d := q.Dist(r.Pts[n-1])
	w := (1 - smoothstep(r.bulbOuter(), r.bulbOuter()+roadBlend, d)) * (1 - keep)
	if w <= 0 {
		return h
	}
	target := r.H[n-1] + kerbHeight*smoothstep(r.BulbR, r.BulbR+kerbRamp, d)*(1-driveW)
	return h + (target-h)*w
}

// Surface returns the surface class at (x, z).
func (p *Plan) Surface(x, z float64) SurfaceKind {
	c := p.grade.cellAt(x, z)
	if c == nil {
		return SurfaceNatural
	}
	return p.surfaceIn(c, Vec2{x, z})
}

// surfaceIn is Surface with the features of c (see heightIn).
func (p *Plan) surfaceIn(c *gradeCell, q Vec2) SurfaceKind {
	var sa surfAcc
	p.roadHits(c, q, func(hit roadHit) {
		r := p.roads[hit.road]
		sa.consider(hit.d, r.HalfAsphalt(), r)
	})
	return p.finishSurface(c, q, &sa)
}

// surfAcc accumulates the highest-ranked road surface at a point.
type surfAcc struct{ best SurfaceKind }

var surfRank = [4]int{0, 3, 2, 1}

func (sa *surfAcc) consider(d, asphalt float64, r *Road) {
	var s SurfaceKind
	switch {
	case d <= asphalt:
		s = SurfaceAsphalt
	case d <= asphalt+r.spec.Verge:
		s = SurfaceYard
	case d <= asphalt+r.spec.Verge+r.spec.Sidewalk:
		s = SurfaceSidewalk
	default:
		return
	}
	if surfRank[s] > surfRank[sa.best] {
		sa.best = s
	}
}

// finishSurface adds turning circles, driveways and lots to the road
// surface accumulated in sa.
func (p *Plan) finishSurface(c *gradeCell, q Vec2, sa *surfAcc) SurfaceKind {
	for _, ri := range c.bulbs {
		r := p.roads[ri]
		sa.consider(q.Dist(r.Pts[len(r.Pts)-1]), r.BulbR, r)
	}
	best := sa.best
	if best == SurfaceAsphalt {
		return best
	}
	for _, i := range c.drives {
		if p.drives[i].box.Contains(q, 0) {
			return SurfaceSidewalk
		}
	}
	// In the rain shadow, leave the verge to the terrain's gradual
	// grass-to-sand blend. It is still graded and cleared as road reserve.
	// Check occupied lots and parks below so their lawns remain explicit.
	if best == SurfaceYard && p.cfg.IsCrossing() && p.field.At(q.X, q.Z).Aridity > 0 {
		best = SurfaceNatural
	}
	if best != SurfaceNatural {
		return best
	}
	for _, i := range c.lots {
		l := p.lots[i]
		if l.Box.Contains(q, 0) && (l.Building >= 0 || l.Zone == ZonePark) {
			return SurfaceYard
		}
	}
	return SurfaceNatural
}

// Cleared reports whether vegetation must not grow at (x, z): road
// reserves, turning circles, driveways and building footprints (+1.5 m).
// Regional plans also clear shoulders, sightlines and extra pad space.
func (p *Plan) Cleared(x, z float64) bool {
	if p.region != nil {
		return p.regionVegetationFactor(x, z) == 0
	}
	c := p.grade.cellAt(x, z)
	if c == nil {
		return false
	}
	q := Vec2{x, z}
	cleared := false
	p.roadHits(c, q, func(hit roadHit) {
		if hit.d <= p.roads[hit.road].HalfCorridor()+0.5 {
			cleared = true
		}
	})
	if cleared {
		return true
	}
	for _, ri := range c.bulbs {
		r := p.roads[ri]
		if q.Dist(r.Pts[len(r.Pts)-1]) <= r.bulbOuter()+0.5 {
			return true
		}
	}
	for _, i := range c.drives {
		if p.drives[i].box.Contains(q, 0.5) {
			return true
		}
	}
	for _, i := range c.lots {
		if di := p.lots[i].Driveway; di >= 0 && p.drives[di].walk.contains(q, 0.22) {
			return true
		}
	}
	for _, i := range c.pads {
		if p.grade.footprints[i].Contains(q, 1.5) {
			return true
		}
	}
	return false
}

// VegetationFactor scales natural vegetation density at (x, z): 0 where
// cleared, sparse garden trees in built yards (0.12), parkland (0.3),
// overgrown vacant lots (0.8), natural ground 1. Regional trials also
// keep shoulders, junction sightlines and mature crowns clear of homes.
func (p *Plan) VegetationFactor(x, z float64) float64 {
	if p.region != nil {
		return p.regionVegetationFactor(x, z)
	}
	if p.Cleared(x, z) {
		return 0
	}
	c := p.grade.cellAt(x, z)
	if c == nil {
		return 1
	}
	q := Vec2{x, z}
	if s := p.Surface(x, z); s == SurfaceYard {
		for _, i := range c.lots {
			l := p.lots[i]
			if l.Box.Contains(q, 0) {
				if l.Zone == ZonePark {
					return 0.3
				}
				return 0.12
			}
		}
		return 0 // verge
	}
	for _, i := range c.lots {
		if p.lots[i].Box.Contains(q, 0) {
			return 0.8
		}
	}
	return 1
}
