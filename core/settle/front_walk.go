package settle

import "math"

// ParkingAccess places a parked car and finds the walk from an exterior
// entrance to its driver's side. The first leg determines where the front
// walk meets the driveway. The rest runs on the driveway slab itself.
func (b *Building) ParkingAccess(kerb, end, door Vec2) (Vec2, []Vec2) {
	in := end.Sub(kerb).Norm()
	centre := end.Sub(in.Scale(3.42))
	left := in.Perp().Scale(-1)
	foot := centre.Add(left.Scale(1.36)).Add(in.Scale(0.36))
	box := OBB{C: centre, U: in, HU: 2.34, HV: 1.02}
	// Try the direct route, then around the bonnet, then around the
	// rear of the vehicle where a projecting garage blocks the first two.
	for _, offset := range []float64{0, 2.86, -2.86} {
		path := []Vec2{door}
		if offset != 0 {
			q := centre.Add(in.Scale(offset))
			if door.Sub(centre).Dot(left) < 1.2 {
				path = append(path, q.Sub(left.Scale(1.36)))
			}
			path = append(path, q.Add(left.Scale(1.36)))
		}
		path = append(path, foot)
		clear := true
		for j := 1; j < len(path) && clear; j++ {
			a, c := path[j-1], path[j]
			steps := max(1, int(math.Ceil(a.Dist(c)*5)))
			for k := 0; k <= steps && clear; k++ {
				p := a.Lerp(c, float64(k)/float64(steps))
				if box.Dist(p) < 0.28 {
					clear = false
					break
				}
				x, z := yawWorldToLocal(b.Yaw, p.Sub(Vec2{b.Origin[0], b.Origin[2]}))
				for _, m := range b.Masses {
					if x > m.X0-0.3 && x < m.X1+0.3 && z > m.Z0-0.3 && z < m.Z1+0.3 {
						clear = false
						break
					}
				}
			}
		}
		if clear {
			return centre, path
		}
	}
	return centre, nil
}

// A front walk is mitred at the landing and trimmed against the near
// driveway edge. The three cross-sections cover two adjoining trapezoids.
type frontWalk [3][2]Vec2

func (w *frontWalk) contains(p Vec2, margin float64) bool {
	if w == nil {
		return false
	}
	for i := 1; i < len(w); i++ {
		a, b := w[i-1], w[i]
		quad := [4]Vec2{a[0], a[1], b[1], b[0]}
		inside := true
		for k, q := range quad {
			axis := quad[(k+1)%4].Sub(q)
			if axis.Cross(p.Sub(q)) > margin*axis.Len() {
				inside = false
				break
			}
		}
		if inside {
			return true
		}
	}
	return false
}

func (d *driveway) frontWalk(l *Lot, b *Building) *frontWalk {
	for _, e := range b.Doors {
		if e.Kind != DoorFront || e.Axis != 0 || e.Storey != 0 {
			continue
		}
		origin := Vec2{b.Origin[0], b.Origin[2]}
		at := func(z float64) Vec2 { return origin.Add(yawLocalToWorld(b.Yaw, (e.A+e.B)/2, e.Line+z)) }
		door := at(0.95) // same exterior entrance node as the pedestrian graph
		_, path := b.ParkingAccess(d.a, d.b, door)
		if len(path) < 2 || d.box.Contains(door, 0.6) {
			return nil
		}
		u := l.Inward.Scale(-1)
		v := path[1].Sub(door).Norm()
		n := d.box.V()
		edge := math.Copysign(d.halfW, door.Sub(d.b).Dot(n))
		if math.Abs(v.Dot(n)) < 0.1 || u.Dot(v) < -0.4 {
			return nil
		}
		miter := u.Perp().Add(v.Perp()).Scale(1 / (1 + u.Dot(v)))
		var w frontWalk
		for j, side := range []float64{-0.56, 0.56} {
			w[0][j] = at(b.style.tExt / 2).Add(u.Perp().Scale(side))
			w[1][j] = door.Add(miter.Scale(side))
			dist := (edge - w[1][j].Sub(d.b).Dot(n)) / v.Dot(n)
			w[2][j] = w[1][j].Add(v.Scale(dist))
			if dist < 0.1 || w[1][j].Sub(w[0][j]).Dot(u) < 0.1 || !d.box.Contains(w[2][j], 0.001) {
				return nil
			}
			for _, pair := range w {
				if !l.Box.Contains(pair[j], 0) {
					return nil
				}
			}
		}
		return &w
	}
	return nil
}

// Interpolate along the actual drive edge. The sampled terrain below
// sometimes differs by several cm from the chord of a driveway slab.
func (p *Plan) driveEdgeHeight(d *driveway, q Vec2) float64 {
	u, v := d.box.Local(q)
	n := d.slabCount()
	t := clamp((u+d.box.HU)/(2*d.box.HU), 0, 1) * float64(n)
	i := min(n-1, int(t))
	edge := func(k int) float64 {
		r := d.a.Lerp(d.b, float64(k)/float64(n)).Add(d.box.V().Scale(v))
		return p.groundY(r) + 0.03
	}
	return lerp(edge(i), edge(i+1), t-float64(i))
}

// walkSlab shares the driveway's mesh surface, material and collision body.
func (p *Plan) walkSlab(mb *meshBuilder, d *driveway) {
	if d.walk == nil {
		return
	}
	for k := 1; k < len(d.walk); k++ {
		a, b := d.walk[k-1], d.walk[k]
		n := int(math.Ceil(math.Max(a[0].Dist(b[0]), a[1].Dist(b[1])) / 0.8))
		var prev [3][3]float64
		for i := 0; i <= n; i++ {
			var cur [3][3]float64
			atDrive := k == 2 && i == n
			// Sample the centre too. Near a crown the shoulders alone can
			// leave a chord below ground, especially at a splayed join.
			r := a[0].Lerp(b[0], float64(i)/float64(n))
			s := a[1].Lerp(b[1], float64(i)/float64(n))
			for j := range cur {
				q := r.Lerp(s, float64(j)/2)
				ground := p.roadY(q, p.base(q.X, q.Z))
				y := ground + 0.035
				if atDrive {
					// At a buried driveway edge, meet the exposed surface.
					y = math.Max(p.driveEdgeHeight(d, q), ground+0.018)
				}
				cur[j] = [3]float64{q.X, y, q.Z}
			}
			if i > 0 {
				down := func(v [3]float64) [3]float64 { v[1] -= 0.12; return v }
				for j := range 2 {
					mb.quad(prev[j], prev[j+1], cur[j+1], cur[j], [4]uint8{})
				}
				// Bury the exposed sides of the pour in the lawn.
				mb.quad(prev[0], cur[0], down(cur[0]), down(prev[0]), [4]uint8{})
				mb.quad(cur[2], prev[2], down(prev[2]), down(cur[2]), [4]uint8{})
				if atDrive {
					for j := range 2 {
						mb.quad(cur[j], cur[j+1], down(cur[j+1]), down(cur[j]), [4]uint8{})
					}
				}
			}
			prev = cur
		}
	}
}
