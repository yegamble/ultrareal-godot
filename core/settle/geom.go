package settle

import "math"

// Vec2 is a horizontal world position or direction (metres; X east, Z south,
// matching Godot's X/Z with Y up).
type Vec2 struct{ X, Z float64 }

func (a Vec2) Add(b Vec2) Vec2             { return Vec2{a.X + b.X, a.Z + b.Z} }
func (a Vec2) Sub(b Vec2) Vec2             { return Vec2{a.X - b.X, a.Z - b.Z} }
func (a Vec2) Scale(s float64) Vec2        { return Vec2{a.X * s, a.Z * s} }
func (a Vec2) Dot(b Vec2) float64          { return a.X*b.X + a.Z*b.Z }
func (a Vec2) Cross(b Vec2) float64        { return a.X*b.Z - a.Z*b.X }
func (a Vec2) Len() float64                { return math.Sqrt(a.X*a.X + a.Z*a.Z) }
func (a Vec2) Dist(b Vec2) float64         { return a.Sub(b).Len() }
func (a Vec2) Lerp(b Vec2, t float64) Vec2 { return a.Add(b.Sub(a).Scale(t)) }

// Perp returns a rotated by +90° (from +X toward +Z).
func (a Vec2) Perp() Vec2 { return Vec2{-a.Z, a.X} }

// Norm returns the unit vector of a (or a itself if it has zero length).
func (a Vec2) Norm() Vec2 {
	l := a.Len()
	if l == 0 {
		return a
	}
	return Vec2{a.X / l, a.Z / l}
}

// Rotate returns a rotated by angle (radians, from +X toward +Z).
func (a Vec2) Rotate(angle float64) Vec2 {
	s, c := math.Sincos(angle)
	return Vec2{a.X*c - a.Z*s, a.X*s + a.Z*c}
}

// yawLocalToWorld maps a building-local horizontal offset (lx, lz) to a world
// offset for a building with the given yaw. The convention matches Godot's
// Basis(Vector3.UP, yaw): local +X → (cos, -sin), local +Z → (sin, cos).
func yawLocalToWorld(yaw, lx, lz float64) Vec2 {
	s, c := math.Sincos(yaw)
	return Vec2{lx*c + lz*s, -lx*s + lz*c}
}

// yawWorldToLocal is the inverse of yawLocalToWorld.
func yawWorldToLocal(yaw float64, d Vec2) (lx, lz float64) {
	s, c := math.Sincos(yaw)
	return d.X*c - d.Z*s, d.X*s + d.Z*c
}

// yawFacing returns the yaw that makes local +Z point along dir.
func yawFacing(dir Vec2) float64 { return math.Atan2(dir.X, dir.Z) }

// OBB is an oriented rectangle: centre C, unit axis U, half extents HU along
// U and HV along V = U.Perp().
type OBB struct {
	C      Vec2
	U      Vec2
	HU, HV float64
}

// V returns the second axis.
func (o OBB) V() Vec2 { return o.U.Perp() }

// Corners returns the four corners counter-clockwise (from +X toward +Z).
func (o OBB) Corners() [4]Vec2 {
	u, v := o.U.Scale(o.HU), o.V().Scale(o.HV)
	return [4]Vec2{o.C.Sub(u).Sub(v), o.C.Add(u).Sub(v), o.C.Add(u).Add(v), o.C.Sub(u).Add(v)}
}

// Local returns p in the box frame (coordinates along U and V).
func (o OBB) Local(p Vec2) (u, v float64) {
	d := p.Sub(o.C)
	return d.Dot(o.U), d.Dot(o.V())
}

// Contains reports whether p is inside the box grown by margin.
func (o OBB) Contains(p Vec2, margin float64) bool {
	u, v := o.Local(p)
	return math.Abs(u) <= o.HU+margin && math.Abs(v) <= o.HV+margin
}

// Grow returns the box grown by m on every side.
func (o OBB) Grow(m float64) OBB { o.HU += m; o.HV += m; return o }

// Dist returns the distance from p to the box (0 inside).
func (o OBB) Dist(p Vec2) float64 {
	u, v := o.Local(p)
	du, dv := math.Max(math.Abs(u)-o.HU, 0), math.Max(math.Abs(v)-o.HV, 0)
	return math.Sqrt(du*du + dv*dv)
}

// SignedDist returns the signed distance from p to the box boundary
// (negative inside).
func (o OBB) SignedDist(p Vec2) float64 {
	u, v := o.Local(p)
	du, dv := math.Abs(u)-o.HU, math.Abs(v)-o.HV
	pu, pv := math.Max(du, 0), math.Max(dv, 0)
	out := math.Sqrt(pu*pu + pv*pv)
	return out + math.Min(math.Max(du, dv), 0)
}

// Overlaps reports whether two boxes intersect with more than eps
// penetration (separating axis theorem).
func (o OBB) Overlaps(p OBB, eps float64) bool {
	for _, ax := range [4]Vec2{o.U, o.V(), p.U, p.V()} {
		r1 := o.HU*math.Abs(o.U.Dot(ax)) + o.HV*math.Abs(o.V().Dot(ax))
		r2 := p.HU*math.Abs(p.U.Dot(ax)) + p.HV*math.Abs(p.V().Dot(ax))
		if math.Abs(o.C.Sub(p.C).Dot(ax)) >= r1+r2-eps {
			return false
		}
	}
	return true
}

// Bounds returns the axis-aligned bounds of the box.
func (o OBB) Bounds() (min, max Vec2) {
	ex := o.HU*math.Abs(o.U.X) + o.HV*math.Abs(o.V().X)
	ez := o.HU*math.Abs(o.U.Z) + o.HV*math.Abs(o.V().Z)
	return Vec2{o.C.X - ex, o.C.Z - ez}, Vec2{o.C.X + ex, o.C.Z + ez}
}

// segDist returns the distance from p to segment ab and the segment
// parameter t in [0, 1] of the closest point.
func segDist(p, a, b Vec2) (d, t float64) {
	ab := b.Sub(a)
	l2 := ab.Dot(ab)
	if l2 > 0 {
		t = math.Max(0, math.Min(1, p.Sub(a).Dot(ab)/l2))
	}
	return p.Dist(a.Add(ab.Scale(t))), t
}

// segIntersect returns the parameters (s on ab, t on cd) of the intersection
// of two segments, if they properly intersect.
func segIntersect(a, b, c, d Vec2) (s, t float64, ok bool) {
	r, q := b.Sub(a), d.Sub(c)
	den := r.Cross(q)
	if math.Abs(den) < 1e-12 {
		return 0, 0, false
	}
	ac := c.Sub(a)
	s = ac.Cross(q) / den
	t = ac.Cross(r) / den
	return s, t, s >= 0 && s <= 1 && t >= 0 && t <= 1
}

func clamp(x, lo, hi float64) float64 { return math.Max(lo, math.Min(hi, x)) }

// smoothstep is the C¹ Hermite step from 0 at e0 to 1 at e1.
func smoothstep(e0, e1, x float64) float64 {
	t := clamp((x-e0)/(e1-e0), 0, 1)
	return t * t * (3 - 2*t)
}

func lerp(a, b, t float64) float64 { return a + (b-a)*t }
