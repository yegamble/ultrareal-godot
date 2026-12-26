package pop

import (
	"cmp"
	"math"
	"slices"

	"ultrareal/core/settle"
)

const (
	cruise    = 9.0 // m/s, residential streets
	boardTime = 2.4 // seconds each to enter and leave
)

// Each developed lot has a paved driveway. Its access path starts at
// the same outside door node as the rest of the pedestrian network.
type bay struct {
	kind   uint8 // household car, 0 for venue
	node   int32
	pos    vec3
	yaw    float64
	access polyline // front door -> driver's door
}

type roads struct {
	graph Graph
	bays  []bay // by building
	curb  []settle.OBB
	plan  *settle.Plan
}

func xz(v vec3) settle.Vec2                  { return settle.Vec2{X: v[0], Z: v[2]} }
func atHeight(v settle.Vec2, y float64) vec3 { return vec3{v.X, y, v.Z} }

// A separate A* graph follows carriageways, with exact splits at both
// ends of through streets, branch mouths and driveways.
func (r *roads) build(m *Model, ground func(float64, float64) float64) {
	r.plan = m.plan
	lines := m.plan.Roads()
	r.bays = make([]bay, len(m.census.blds))
	b := gbuilder{edges: make(map[[2]int32]EdgeKind)}
	type join struct {
		s  float64
		id int32
	}
	knots := make([][]join, len(lines))
	add := func(ri int, s float64) int32 {
		p, _, y := lines[ri].At(s)
		id := int32(len(b.pos))
		b.pos = append(b.pos, atHeight(p, y))
		knots[ri] = append(knots[ri], join{s, id})
		return id
	}
	for _, f := range m.plan.PointFeatures() {
		if f.Kind >= settle.FeatureSedan {
			r.curb = append(r.curb, carBox(f.Pos, f.Yaw))
		}
	}
	for i, l := range lines {
		for j, s := range l.S {
			id := add(i, s)
			link := l.Start
			if j == len(l.S)-1 {
				link = l.End
			} else if j != 0 {
				continue
			}
			if link.Road >= 0 {
				b.edge(id, add(link.Road, link.S), 0)
			}
		}
	}
	for bi, house := range m.census.blds {
		kerb, end, s, ok := m.plan.Driveway(house.Lot)
		if !ok || m.graph.door[bi] < 0 || kerb.Dist(end) < 7.25 {
			continue
		}
		ri := m.plan.Lots()[house.Lot].Road
		if s < 9 || s > lines[ri].Length()-9 {
			continue
		}
		in := end.Sub(kerb).Norm()
		door := m.graph.pos[m.graph.door[bi]]
		centre, access := house.ParkingAccess(kerb, end, xz(door))
		if len(access) < 2 {
			continue
		}
		lift := func(q settle.Vec2) vec3 { return atHeight(q, ground(q.X, q.Z)) }
		// Check the complete pedestrian network too, including adjacent lots.
		path := []vec3{door}
		valid := true
		for _, q := range access[1:] {
			next := lift(q)
			if clear, _ := segmentWalkable(m.plan, m.bix, path[len(path)-1], next, false); !clear {
				valid = false
				break
			}
			path = append(path, next)
		}
		if !valid {
			continue
		}
		// A driveway apron can cross a pad blend. Follow the ground
		// between waypoints rather than walking on a chord above it.
		graded := []vec3{path[0]}
		for j := 1; j < len(path); j++ {
			p, q := path[j-1], path[j]
			steps := int(math.Ceil(p.distXZ(q) / 0.85))
			for k := 1; k < steps; k++ {
				graded = append(graded, lift(xz(p.lerp(q, float64(k)/float64(steps)))))
			}
			graded = append(graded, q)
		}
		r.bays[bi] = bay{node: add(ri, s), pos: lift(centre), yaw: math.Atan2(in.X, in.Z), access: newPolyline(graded)}
	}
	for _, list := range knots {
		slices.SortFunc(list, func(a, b join) int { return cmp.Or(cmp.Compare(a.s, b.s), cmp.Compare(a.id, b.id)) })
		for i := 1; i < len(list); i++ {
			b.edge(list[i-1].id, list[i].id, 0)
		}
	}
	r.graph.portal = -1
	r.graph.finish(&b)
}

func carBox(pos vec3, yaw float64) settle.OBB {
	s, c := math.Sincos(yaw)
	return settle.OBB{C: xz(pos), U: settle.Vec2{X: s, Z: c}, HU: 2.34, HV: 1.02}
}

type motorPoint struct {
	p           vec3
	angle, v, t float64
}
type motorRoute struct {
	pts  []motorPoint
	back int // end of reverse sweep
}

func (r *motorRoute) duration() float64 { return r.pts[len(r.pts)-1].t }
func turn(a, b float64) float64         { return math.Remainder(b-a, 2*math.Pi) }

// Sample at elapsed seconds, integrating piecewise constant acceleration
// between the speed constraints. Reverse has a negative signed speed.
func (r *motorRoute) sample(t float64) motorPoint {
	if t <= 0 {
		return r.pts[0]
	}
	if t >= r.duration() {
		return r.pts[len(r.pts)-1]
	}
	i, _ := slices.BinarySearchFunc(r.pts, t, func(q motorPoint, t float64) int { return cmp.Compare(q.t, t) })
	a, b := r.pts[i-1], r.pts[i]
	f := (t - a.t) / (b.t - a.t)
	v := a.v + (b.v-a.v)*f
	if a.v+b.v > 0 {
		f *= (a.v + v) / (a.v + b.v)
	}
	if i <= r.back {
		v = -v
	}
	return motorPoint{p: a.p.lerp(b.p, f), angle: a.angle + turn(a.angle, b.angle)*f, v: v, t: t}
}

func (r *motorRoute) add(p vec3) {
	if len(r.pts) > 0 && r.pts[len(r.pts)-1].p.distXZ(p) < 0.04 {
		return
	}
	r.pts = append(r.pts, motorPoint{p: p})
}

func (r *motorRoute) curve(a, b, c, d vec3) {
	for i := 1; i <= 16; i++ {
		u := float64(i) / 16
		x, y, z := a.lerp(b, u), b.lerp(c, u), c.lerp(d, u)
		r.add(x.lerp(y, u).lerp(y.lerp(z, u), u))
	}
}

// Shift right on open roads, easing away from the occupied kerb on
// narrow streets. A nearby parked row leaves one usable passing lane.
func (r *roads) lane(p vec3, dir settle.Vec2, bias float64) vec3 {
	right := dir.Perp()
	offset := bias
	best := 16.0
	for _, box := range r.curb {
		d := box.C.Sub(xz(p))
		if math.Abs(d.X) > 16 || math.Abs(d.Z) > 16 || math.Abs(box.U.Dot(dir)) < 0.76 {
			continue
		}
		side := d.Dot(right)
		if math.Abs(side) > 3.6 {
			continue
		}
		if gap := math.Abs(d.Dot(dir)); gap < best {
			best = gap
			u := math.Max(0, math.Min(1, (16-gap)/9))
			offset = bias + (-math.Copysign(1.12, side)-bias)*u*u*(3-2*u)
		}
	}
	return atHeight(xz(p).Add(right.Scale(offset)), p[1])
}

func stepAlong(p vec3, d settle.Vec2, s float64) vec3 {
	return atHeight(xz(p).Add(d.Scale(s)), p[1])
}

// route reverses out, stops, sets off in the direction of travel,
// rounds the junctions, then pulls nose first into the assigned bay.
func (r *roads) route(a, b *bay) *motorRoute {
	path := r.graph.astar(a.node, b.node)
	if path == nil || path.length() < 34 {
		return nil
	}
	raw := polyline{cum: path.cum}
	for _, n := range path.nodes {
		raw.pts = append(raw.pts, r.graph.pos[n])
	}
	// A bend or junction can put a parked car on the swept arc.
	// Retry closer to the centre or in the clear half of the street.
	for _, bias := range []float64{1.12, 0, -0.94} {
		if rt := r.trace(a, b, raw, bias); rt != nil {
			return rt
		}
	}
	return nil
}

func (r *roads) trace(a, b *bay, raw polyline, bias float64) *motorRoute {
	laneAt := func(s float64) vec3 {
		u, _ := raw.at(s - 3)
		v, _ := raw.at(s + 3)
		p, _ := raw.at(s)
		return r.lane(p, xz(v).Sub(xz(u)).Norm(), bias)
	}
	start, end := laneAt(0), laneAt(raw.length())
	drive := func(b *bay) settle.Vec2 { return settle.Vec2{X: math.Sin(b.yaw), Z: math.Cos(b.yaw)} }
	dir := xz(laneAt(5)).Sub(xz(start)).Norm()
	stop := stepAlong(start, dir, -4.8)
	// Give the turn a physical start and finish tangent. With the
	// rear leaving the drive first, the final tangent is opposite dir.
	rt := &motorRoute{}
	rt.add(a.pos)
	rt.curve(a.pos, stepAlong(a.pos, drive(a), -a.pos.distXZ(start)*0.72), stepAlong(stop, dir, 3.9), stop)
	rt.back = len(rt.pts) - 1
	rt.add(stepAlong(stop, dir, 1.6))
	rt.add(stepAlong(stop, dir, 3.2))
	// Round the centreline at approximately constant arc intervals.
	last := raw.length() - 4.8
	for s := 0.0; s < last-0.74; s += 1.45 {
		p := laneAt(s)
		if s > 3 && s < last-3 {
			p = p.lerp(laneAt(s-2.8).lerp(laneAt(s+2.8), 0.5), 0.48)
		}
		rt.add(p)
	}
	lead := laneAt(last)
	rt.add(lead)
	in := xz(end).Sub(xz(lead)).Norm()
	rt.curve(lead, stepAlong(lead, in, 3.9), stepAlong(b.pos, drive(b), -b.pos.distXZ(end)*0.72), b.pos)
	if !rt.profile(r, a, b) {
		return nil
	}
	return rt
}

func (r *motorRoute) profile(net *roads, a, b *bay) bool {
	pts := r.pts
	last := len(pts) - 1
	for i := range pts {
		q := &pts[i]
		// Junction blends and driveway grades differ from the raw road lines.
		if i > 0 && i < last {
			q.p[1] = net.plan.Height(q.p[0], q.p[2], q.p[1])
		}
		left, right := max(i-1, 0), min(i+1, last)
		if i <= r.back {
			left, right = min(i+1, r.back), left
		}
		q.angle, _ = heading(pts[left].p, pts[right].p)
		if i == 0 {
			q.angle = a.yaw
		}
		if i == last {
			q.angle = b.yaw
		}
		q.v = cruise
		if i <= r.back {
			q.v = 2.25
		}
		if i > last-18 {
			q.v = math.Min(q.v, 3.2)
		}
		if i == 0 || i == last || i == r.back {
			q.v = 0
		}
		if i >= r.back && i <= last-16 && net.plan.Surface(q.p[0], q.p[2]) != settle.SurfaceAsphalt {
			return false
		}
		box := carBox(q.p, q.angle)
		for _, standing := range net.curb {
			if math.Abs(standing.C.X-box.C.X) < 5.5 && math.Abs(standing.C.Z-box.C.Z) < 5.5 && box.Overlaps(standing, 0.025) {
				return false
			}
		}
	}
	for i := 1; i <= last; i++ {
		a, b := &pts[i-1], &pts[i]
		ds := a.p.dist(b.p)
		dh := math.Abs(turn(a.angle, b.angle))
		if dh > 0.67 {
			return false
		}
		// Lateral acceleration under 2 m/s² through bends.
		if dh > 1e-4 {
			cap := math.Min(math.Sqrt(1.95*ds/dh), 0.72*ds/dh)
			a.v, b.v = math.Min(a.v, cap), math.Min(b.v, cap)
		}
	}
	for i := last - 1; i >= 0; i-- {
		a, b := &pts[i], &pts[i+1]
		a.v = math.Min(a.v, math.Sqrt(b.v*b.v+2*2.6*a.p.dist(b.p)))
	}
	for i := 1; i <= last; i++ {
		a, b := &pts[i-1], &pts[i]
		ds := a.p.dist(b.p)
		b.v = math.Min(b.v, math.Sqrt(a.v*a.v+2*1.8*ds))
		if a.v+b.v <= 0 {
			return false
		}
		b.t = a.t + 2*ds/(a.v+b.v)
	}
	return true
}
