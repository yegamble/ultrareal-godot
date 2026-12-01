package pop

import "math"

// vec3 is a world position (meters, Y up).
type vec3 [3]float64

func (a vec3) sub(b vec3) vec3      { return vec3{a[0] - b[0], a[1] - b[1], a[2] - b[2]} }
func (a vec3) add(b vec3) vec3      { return vec3{a[0] + b[0], a[1] + b[1], a[2] + b[2]} }
func (a vec3) scale(k float64) vec3 { return vec3{a[0] * k, a[1] * k, a[2] * k} }

func (a vec3) lerp(b vec3, t float64) vec3 {
	return vec3{a[0] + (b[0]-a[0])*t, a[1] + (b[1]-a[1])*t, a[2] + (b[2]-a[2])*t}
}

// dist is the 3D distance.
func (a vec3) dist(b vec3) float64 {
	d := a.sub(b)
	return math.Sqrt(d[0]*d[0] + d[1]*d[1] + d[2]*d[2])
}

// distXZ is the horizontal distance.
func (a vec3) distXZ(b vec3) float64 { return math.Hypot(a[0]-b[0], a[2]-b[2]) }

// heading returns the yaw (Godot Basis(UP, yaw)) whose local +Z points
// along the horizontal direction from a to b, and false for a vertical or
// zero-length step.
func heading(a, b vec3) (float64, bool) {
	dx, dz := b[0]-a[0], b[2]-a[2]
	if dx*dx+dz*dz < 1e-10 {
		return 0, false
	}
	return math.Atan2(dx, dz), true
}

// localToWorld maps a building-local point to world space for a building
// at origin with yaw (Godot Basis(UP, yaw): local +X -> (cos, -sin),
// local +Z -> (sin, cos)).
func localToWorld(origin [3]float64, yaw float64, lx, ly, lz float64) vec3 {
	s, c := math.Sincos(yaw)
	return vec3{origin[0] + lx*c + lz*s, origin[1] + ly, origin[2] - lx*s + lz*c}
}

// worldToLocal is the horizontal inverse of localToWorld.
func worldToLocal(origin [3]float64, yaw float64, x, z float64) (lx, lz float64) {
	s, c := math.Sincos(yaw)
	dx, dz := x-origin[0], z-origin[2]
	return dx*c - dz*s, dx*s + dz*c
}

// polyline is a world-space path with cumulative lengths.
type polyline struct {
	pts []vec3
	cum []float64 // cum[0] = 0, cum[i] = length up to pts[i]
}

func newPolyline(pts []vec3) polyline {
	cum := make([]float64, len(pts))
	for i := 1; i < len(pts); i++ {
		cum[i] = cum[i-1] + pts[i].dist(pts[i-1])
	}
	return polyline{pts: pts, cum: cum}
}

func (p *polyline) length() float64 {
	if len(p.cum) == 0 {
		return 0
	}
	return p.cum[len(p.cum)-1]
}

// at returns the point at arc length s (clamped) and the index i of the
// segment end (pts[i-1]..pts[i]) it lies on (0 for a single point).
func (p *polyline) at(s float64) (vec3, int) {
	n := len(p.pts)
	if n == 1 || s <= 0 {
		return p.pts[0], min(1, n-1)
	}
	if s >= p.cum[n-1] {
		return p.pts[n-1], n - 1
	}
	lo, hi := 1, n-1
	for lo < hi { // first i with cum[i] >= s
		m := (lo + hi) / 2
		if p.cum[m] < s {
			lo = m + 1
		} else {
			hi = m
		}
	}
	i := lo
	seg := p.cum[i] - p.cum[i-1]
	if seg <= 0 {
		return p.pts[i], i
	}
	return p.pts[i-1].lerp(p.pts[i], (s-p.cum[i-1])/seg), i
}

// headingAt returns the walking direction at arc length s (forward or,
// with rev, backward along the polyline), skipping vertical segments.
func (p *polyline) headingAt(i int, rev bool) (float64, bool) {
	n := len(p.pts)
	if n < 2 {
		return 0, false
	}
	// Search outward from segment i for a segment with horizontal extent.
	for k := 0; k < n; k++ {
		for _, j := range [2]int{i + k, i - k} {
			if j >= 1 && j < n {
				a, b := p.pts[j-1], p.pts[j]
				if rev {
					a, b = b, a
				}
				if h, ok := heading(a, b); ok {
					return h, true
				}
			}
		}
	}
	return 0, false
}
