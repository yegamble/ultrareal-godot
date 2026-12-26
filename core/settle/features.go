package settle

import (
	"math"

	"ultrareal/core/world"
)

// FeatureKind is the wire enum of point features (STREETLIGHTS section).
type FeatureKind uint16

const (
	FeatureStreetlight FeatureKind = iota
	FeatureUtilityPole
	FeatureHydrant
	FeatureMailbox
	FeatureSign
	FeatureSedan
	FeatureHatchback
	FeatureCrossover
)

// PointFeature represents street furniture or a parked car. Pos is the world
// position of its base on the graded terrain; Yaw makes local +Z face the
// road for street furniture and forward for parked vehicles.
type PointFeature struct {
	Kind FeatureKind `json:"kind"`
	Pos  [3]float64  `json:"pos"`
	Yaw  float64     `json:"yaw"`
	Road int         `json:"road"`
}

// groundY returns the graded height at p.
func (p *Plan) groundY(q Vec2) float64 { return p.Height(q.X, q.Z, p.base(q.X, q.Z)) }

// clearOfAccess reports whether q keeps 1.5 m from driveways and is not on
// another road's carriageway or at a junction mouth.
func (pl *planner) clearOfAccess(q Vec2, own int) bool {
	c := pl.grade.cellAt(q.X, q.Z)
	if c == nil || pl.Surface(q.X, q.Z) == SurfaceAsphalt {
		return false
	}
	for _, i := range c.drives {
		if pl.drives[i].box.Contains(q, 1.5) {
			return false
		}
	}
	ok := true
	pl.roadHits(c, q, func(h roadHit) {
		if h.road != own && h.d < pl.roads[h.road].HalfAsphalt()+pl.roads[h.road].spec.Verge+1 {
			ok = false
		}
	})
	return ok
}

// placeFeatures puts streetlights, utility poles, hydrants, mailboxes and
// street signs along the roads, in the verge between kerb and sidewalk.
func (pl *planner) placeFeatures() {
	add := func(k FeatureKind, q Vec2, face Vec2, road int) {
		pl.features = append(pl.features, PointFeature{Kind: k, Pos: [3]float64{q.X, pl.groundY(q), q.Z}, Yaw: yawFacing(face), Road: road})
	}
	// spot returns the verge position at arc length s on the given side,
	// nudged along the road to keep clear of driveways and junctions.
	spot := func(r *Road, s float64, side float64, frac float64) (Vec2, Vec2, bool) {
		for try := 0; try < 4; try++ {
			ss := s + float64(try)*3.5
			if ss > r.Length()-3 {
				break
			}
			p, t, _, _ := r.frame(ss)
			n := t.Perp().Scale(side)
			q := p.Add(n.Scale(r.HalfAsphalt() + r.spec.Verge*frac))
			if pl.clearOfAccess(q, r.Index) {
				return q, n.Scale(-1), true
			}
		}
		return Vec2{}, Vec2{}, false
	}
	for _, r := range pl.roads {
		L := r.Length()
		start := 8.0
		if r.Start.Road >= 0 {
			start = pl.roads[r.Start.Road].HalfCorridor() + 4
		}
		// Streetlights: within the settlement only; both sides alternately on the collector.
		k := 0
		for s := start; s < L-4; s += pl.p.lightSpacing {
			p, _, _, _ := r.frame(s)
			if !pl.inSite(p, 1.15) {
				continue
			}
			side := 1.0
			if r.Class == Collector && k%2 == 1 {
				side = -1
			}
			k++
			if q, face, ok := spot(r, s, side, 0.5); ok {
				add(FeatureStreetlight, q, face, r.Index)
			}
		}
		if pl.p.poleSpacing > 0 {
			for s := start + pl.p.poleSpacing/2; s < L-4; s += pl.p.poleSpacing {
				if q, face, ok := spot(r, s, -1, 0.5); ok {
					add(FeatureUtilityPole, q, face, r.Index)
				}
			}
		}
		if pl.p.hydrantSpacing > 0 {
			for s := start + pl.p.hydrantSpacing/3; s < L-4; s += pl.p.hydrantSpacing {
				p, _, _, _ := r.frame(s)
				if !pl.inSite(p, 1.1) {
					continue
				}
				if q, face, ok := spot(r, s, 1, 0.8); ok {
					add(FeatureHydrant, q, face, r.Index)
				}
			}
		}
		// Street-name sign at the mouth of every branch; a second sign
		// ("no through road") at cul-de-sacs; one at the collector entry.
		if r.Start.Road >= 0 {
			if q, face, ok := spot(r, start-1, 1, 0.5); ok {
				add(FeatureSign, q, face, r.Index)
			}
			if r.CulDeSac {
				if q, face, ok := spot(r, start-1, -1, 0.5); ok {
					add(FeatureSign, q, face, r.Index)
				}
			}
		} else if q, face, ok := spot(r, 15, 1, 0.5); ok {
			add(FeatureSign, q, face, r.Index)
		}
	}
	// Mailboxes beside each driveway, at the kerb.
	for _, l := range pl.lots {
		if l.Driveway < 0 {
			continue
		}
		d := pl.drives[l.Driveway]
		r := pl.roads[l.Road]
		s := d.sb + 0.2
		if l.Side < 0 {
			s = d.sa - 0.2
		}
		p, t, _, _ := r.frame(s)
		n := t.Perp().Scale(float64(l.Side))
		q := p.Add(n.Scale(r.HalfAsphalt() + r.spec.Verge*0.6))
		if pl.grade.cellAt(q.X, q.Z) != nil && pl.Surface(q.X, q.Z) != SurfaceAsphalt {
			add(FeatureMailbox, q, n.Scale(-1), r.Index)
		}
	}
	_ = math.Pi
	_ = world.ChunkSizeM
}
