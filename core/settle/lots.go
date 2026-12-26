package settle

import (
	"math"
	"sort"

	"ultrareal/core/world"
)

// Lot is a parcel of land fronting a road.
type Lot struct {
	ID    world.EntityID `json:"id"`
	Index int            `json:"index"`
	Road  int            `json:"road"`
	Side  int            `json:"side"` // +1 left of the road direction, -1 right
	S0    float64        `json:"s0"`   // frontage interval along the road
	S1    float64        `json:"s1"`
	Zone  Zone           `json:"zone"`
	// Box: U runs along the frontage, V = U.Perp() points away from the
	// road for Side +1 (toward it for -1); use Inward.
	Box      OBB     `json:"box"`
	Inward   Vec2    `json:"inward"` // unit vector from the street into the lot
	Front    Vec2    `json:"front"`  // midpoint of the front property line
	RoadH    float64 `json:"road_h"` // graded road height at the lot front
	PadLevel float64 `json:"pad"`    // building pad level (if built)
	Building int     `json:"building"`
	Driveway int     `json:"driveway"`
}

// driveway is a paved strip from the kerb to the garage / parking spot.
type driveway struct {
	lot      int
	a, b     Vec2 // a at the kerb, b at the house
	halfW    float64
	ha, hb   float64
	box      OBB
	road     int
	sa, sb   float64 // arc-length interval of the kerb crossing on the road
	roadSide int
	walk     *frontWalk
}

const (
	frontSetbackMin = 6.0
	frontSetbackMax = 8.5
	rearSetback     = 7.0
	sideSetback     = 1.5
)

// subdivide cuts lots along every road side inside the site: rectangles of
// 15-25 m frontage and 30-40 m depth (narrower and shallower with density),
// following the road tangent, rejected where they would overlap a road
// reserve, a turning circle, another lot, water, steep ground or leave the
// site. A few lots near the centre become a park.
func (pl *planner) subdivide() {
	for _, r := range pl.roads {
		rng := newRand(derive(pl.seed, domLot, int64(r.Index)))
		L := r.Length()
		for _, side := range [2]int{1, -1} {
			s := 4.0
			if r.Start.Road >= 0 {
				s = pl.roads[r.Start.Road].HalfCorridor() + 3
			}
			end := L - 4
			if r.End.Road >= 0 {
				end = L - pl.roads[r.End.Road].HalfCorridor() - 3
			}
			if r.CulDeSac {
				end = L - r.BulbR - r.spec.Verge - r.spec.Sidewalk - 2
			}
			for s < end {
				p := &pl.p
				if len(pl.districts) > 0 {
					q, _, _, _ := r.frame(s)
					p = &pl.nearestDistrict(q).p
				}
				f := rng.Range(p.lotFrontMin, p.lotFrontMax)
				if s+f > end {
					break
				}
				depth := rng.Range(p.lotDepthMin, p.lotDepthMax)
				if lot, ok := pl.tryLot(r, side, s, f, depth); ok {
					pl.lots = append(pl.lots, lot)
					s += f
					continue
				}
				if lot, ok := pl.tryLot(r, side, s, f, p.lotDepthMin*0.85); ok {
					pl.lots = append(pl.lots, lot)
					s += f
					continue
				}
				s += 3
			}
		}
	}
	for i, l := range pl.lots {
		l.Index = i
		l.ID = world.EntityID(derive(pl.seed, domLotID, int64(i))) &^ world.RuntimeIDBit
	}
	if len(pl.districts) > 0 {
		for _, d := range pl.districts {
			pl.parkNear(d.center)
		}
	} else {
		pl.parkNear(pl.center)
	}
}

// parkNear reserves the lot closest to the centre and its frontage neighbours.
func (pl *planner) parkNear(center Vec2) {
	if len(pl.lots) >= 8 {
		best := 0
		for i, l := range pl.lots {
			if l.Box.C.Dist(center) < pl.lots[best].Box.C.Dist(center) {
				best = i
			}
		}
		pl.lots[best].Zone = ZonePark
		for _, d := range []int{-1, 1} {
			j := best + d
			if j >= 0 && j < len(pl.lots) && pl.lots[j].Road == pl.lots[best].Road && pl.lots[j].Side == pl.lots[best].Side &&
				math.Abs(pl.lots[j].S0-pl.lots[best].S1) < 0.5 || j >= 0 && j < len(pl.lots) && pl.lots[j].Road == pl.lots[best].Road &&
				pl.lots[j].Side == pl.lots[best].Side && math.Abs(pl.lots[j].S1-pl.lots[best].S0) < 0.5 {
				if len(pl.lots) >= 24 {
					pl.lots[j].Zone = ZonePark
				}
			}
		}
	}
}

// tryLot builds and validates the lot on road r, side, frontage [s, s+f].
func (pl *planner) tryLot(r *Road, side int, s, f, depth float64) (*Lot, bool) {
	pm, t, _, _ := r.frame(s + f/2)
	n := t.Perp().Scale(float64(side)) // into the lot
	front := pm.Add(n.Scale(r.HalfCorridor()))
	box := OBB{C: front.Add(n.Scale(depth / 2)), U: t, HU: f / 2, HV: depth / 2}
	if !pl.inSite(box.C, 1.05) {
		return nil, false
	}
	for _, c := range box.Corners() {
		if !pl.buildable(c, 30) {
			return nil, false
		}
	}
	// Terrain: the house pad region must be reasonably flat.
	lo, hi := math.Inf(1), math.Inf(-1)
	for i := 0; i <= 4; i++ {
		for j := 0; j <= 4; j++ {
			q := box.C.Add(box.U.Scale(box.HU * (float64(i)/2 - 1))).Add(n.Scale(box.HV * (float64(j)/2 - 1)))
			h := pl.tg.at(q)
			lo, hi = math.Min(lo, h), math.Max(hi, h)
		}
	}
	if hi-lo > 6 {
		return nil, false
	}
	shrunk := box.Grow(-0.05)
	for _, o := range pl.lots {
		if o.Box.C.Dist(box.C) < 60 && box.Overlaps(o.Box, 0.05) { // 5 cm tolerance, exact on every axis (shrinking the box is not, for rotated pairs)
			return nil, false
		}
	}
	mn, mx := shrunk.Bounds()
	bad := false
	pl.segs.query(Vec2{mn.X - 12, mn.Z - 12}, Vec2{mx.X + 12, mx.Z + 12}, func(sr segRef) {
		if bad {
			return
		}
		o := pl.roads[sr.Road]
		a, b := o.Pts[sr.Seg], o.Pts[sr.Seg+1]
		seg := OBB{C: a.Lerp(b, 0.5), U: b.Sub(a).Norm(), HU: a.Dist(b) / 2, HV: o.HalfCorridor()}
		if seg.U == (Vec2{}) {
			return
		}
		if shrunk.Overlaps(seg, 0.02) {
			bad = true
		}
	})
	if bad {
		return nil, false
	}
	for _, o := range pl.roads {
		if !o.CulDeSac {
			continue
		}
		c := o.Pts[len(o.Pts)-1]
		if shrunk.Dist(c) < o.BulbR+o.spec.Verge+o.spec.Sidewalk+0.3 {
			return nil, false
		}
	}
	_, _, rh := r.At(s + f/2)
	return &Lot{Road: r.Index, Side: side, S0: s, S1: s + f, Zone: ZoneResidential, Box: box, Inward: n,
		Front: front, RoadH: rh, Building: -1, Driveway: -1}, true
}

// placeBuildings puts a house on each occupied residential lot, levels its
// pad and lays its driveway.
func (pl *planner) placeBuildings() {
	for _, l := range pl.lots {
		if l.Zone != ZoneResidential {
			continue
		}
		rng := newRand(derive(pl.seed, domLot, int64(l.Index), 1))
		p := pl.p
		frontMin, frontMax := frontSetbackMin, frontSetbackMax
		if len(pl.districts) > 0 {
			p, frontMin, frontMax = pl.nearestDistrict(l.Box.C).housing(l, pl.seed)
		}
		if !rng.Chance(p.occupancy) {
			continue
		}
		front := rng.Range(frontMin, frontMax)
		fit := houseFit{maxW: 2*l.Box.HU - 2*sideSetback, maxD: 2*l.Box.HV - front - rearSetback}
		b := newHouse(pl.seed, l.Index, p, fit)
		if b == nil {
			continue
		}
		// Local +Z faces the street; local +X runs along -U for side +1.
		yaw := yawFacing(l.Inward.Scale(-1))
		slack := l.Box.HU - sideSetback - b.HalfW
		off := rng.Range(-slack, slack) * 0.5
		origin := l.Front.Add(l.Inward.Scale(front + b.HalfD)).Add(l.Box.U.Scale(off))
		// Pad: mean terrain under the footprint, kept within reach of the street.
		var sum float64
		n := 0
		for i := -2; i <= 2; i++ {
			for j := -2; j <= 2; j++ {
				q := origin.Add(yawLocalToWorld(yaw, b.HalfW*float64(i)/2, b.HalfD*float64(j)/2))
				sum += pl.tg.at(q)
				n++
			}
		}
		pad := clamp(sum/float64(n), l.RoadH-0.6, l.RoadH+2.2)
		b.ID = world.EntityID(derive(pl.seed, domBuildingID, int64(l.Index))) &^ world.RuntimeIDBit
		b.Origin = [3]float64{origin.X, pad, origin.Z}
		b.Yaw = yaw
		l.PadLevel = pad
		l.Building = len(pl.buildings)
		pl.buildings = append(pl.buildings, b)
		pl.addDriveway(l, b)
	}
}

// addDriveway lays a straight driveway from the house's driveway point
// (garage door or parking spot) to the kerb.
func (pl *planner) addDriveway(l *Lot, b *Building) {
	r := pl.roads[l.Road]
	hb := yawLocalToWorld(b.Yaw, b.Driveway[0], b.Driveway[1])
	end := Vec2{b.Origin[0], b.Origin[2]}.Add(hb)
	// distance from the house point to the property line, then on to the kerb
	// Walk from the house toward the street until the carriageway edge.
	toLine := end.Sub(l.Front).Dot(l.Inward)
	kerb := end.Sub(l.Inward.Scale(toLine + r.HalfCorridor() - r.HalfAsphalt()))
	// The pass road goes east without doubling back for almost 6 km.
	// Test the frontage and its immediate neighbours instead of scanning
	// the whole pass for every 5 cm step across the verge. Keep the
	// original S values so the kerb opening still lands on the full road.
	if len(pl.districts) > 0 && r.Class == Collector {
		i := max(0, sort.SearchFloat64s(r.S, l.S0-16)-1)
		j := min(len(r.S), sort.SearchFloat64s(r.S, l.S1+16)+1)
		section := *r
		section.Pts, section.S, section.H = r.Pts[i:j], r.S[i:j], r.H[i:j]
		r = &section
	}
	for t := math.Max(0, toLine-2); t < toLine+r.HalfCorridor()+4; t += 0.05 {
		q := end.Sub(l.Inward.Scale(t))
		if _, d := r.project(q); d <= r.HalfAsphalt() {
			kerb = q
			break
		}
	}
	halfW := 1.6
	if b.Flags&BuildingHasGarage != 0 && b.Masses[len(b.Masses)-1].X1-b.Masses[len(b.Masses)-1].X0 > 5 {
		halfW = 2.8
	}
	sKerb, _ := r.project(kerb)
	_, _, hk := r.At(sKerb)
	d := driveway{lot: l.Index, a: kerb, b: end, halfW: halfW, ha: hk, hb: l.PadLevel + groundFloor - 0.05, road: r.Index,
		sa: sKerb - halfW - 1, sb: sKerb + halfW + 1, roadSide: l.Side}
	d.box = OBB{C: kerb.Lerp(end, 0.5), U: end.Sub(kerb).Norm(), HU: kerb.Dist(end) / 2, HV: halfW}
	if era, _ := world.TechEraBase(pl.cfg.TechEra); pl.cfg.ConnectedRooms && era != "medieval" {
		d.walk = d.frontWalk(l, b)
	}
	l.Driveway = len(pl.drives)
	pl.drives = append(pl.drives, d)
}

// Driveway returns the kerb, the parking end and the road arc length
// at the entrance to a developed lot's paved driveway.
func (p *Plan) Driveway(lot int) (kerb, end Vec2, s float64, ok bool) {
	if lot < 0 || lot >= len(p.lots) || p.lots[lot].Driveway < 0 {
		return
	}
	d := &p.drives[p.lots[lot].Driveway]
	return d.a, d.b, (d.sa + d.sb) / 2, true
}
