package settlement

import (
	"math"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
)

// OverviewFeatures implements sim.OverviewProvider: road centrelines that
// touch the square [x0, x0+size] x [z0, z0+size] and footprints of the
// buildings whose origin lies in it (positions relative to (x0, z0)).
// Generated layout: damage does not change footprints.
func (l *Layer) OverviewFeatures(x0, z0, size float64) ([]proto.OverviewRoad, []proto.OverviewBuilding) {
	roads := []proto.OverviewRoad{}
	buildings := []proto.OverviewBuilding{}
	if l.plan == nil {
		return roads, buildings
	}
	x1, z1 := x0+size, z0+size
	for _, r := range l.plan.Roads() {
		if len(r.Pts) < 2 {
			continue
		}
		m := r.CarriagewayWidth()/2 + r.BulbR
		bx0, bz0, bx1, bz1 := math.Inf(1), math.Inf(1), math.Inf(-1), math.Inf(-1)
		for _, p := range r.Pts {
			bx0, bz0, bx1, bz1 = min(bx0, p.X), min(bz0, p.Z), max(bx1, p.X), max(bz1, p.Z)
		}
		if bx1+m < x0 || bx0-m > x1 || bz1+m < z0 || bz0-m > z1 {
			continue
		}
		or := proto.OverviewRoad{WidthM: float32(r.CarriagewayWidth()), Pts: make([]float32, 0, 2*len(r.Pts))}
		if r.Class != settle.Collector {
			or.Class = 1
		}
		if r.CulDeSac {
			or.BulbR = float32(r.BulbR)
		}
		for _, p := range r.Pts {
			or.Pts = append(or.Pts, float32(p.X-x0), float32(p.Z-z0))
		}
		roads = append(roads, or)
	}
	for _, b := range l.plan.Buildings() {
		x, z := b.Origin[0], b.Origin[2]
		if x < x0 || x > x1 || z < z0 || z > z1 {
			continue
		}
		buildings = append(buildings, proto.OverviewBuilding{ID: uint64(b.ID), Pos: [2]float32{float32(x - x0), float32(z - z0)},
			Yaw: float32(b.Yaw), Half: [2]float32{float32(b.HalfW), float32(b.HalfD)}, Floors: b.Floors})
	}
	return roads, buildings
}
