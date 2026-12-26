package settle

import (
	"math"

	"ultrareal/core/seed"
	"ultrareal/core/world"
)

// placeParking appends fixed, parallel-parked vehicles. Sample only unbroken
// kerb pieces: the road builder already cuts out driveways, junction mouths
// and turning circles. On a 6 m residential street one parked row leaves
// room for vehicles to pass in turn. Two rows would block the carriageway.
func (pl *planner) placeParking() {
	era, _ := world.TechEraBase(pl.cfg.TechEra)
	if era == "medieval" || len(pl.buildings) == 0 || pl.cfg.PopulationDensity <= 0 {
		return
	}
	parked := make([]bool, len(pl.buildings))
	for _, r := range pl.roads {
		rng := newRand(seed.Derive(pl.seed, seed.Vehicles, int64(r.ID)))
		side := 1.0
		if rng.Chance(0.5) {
			side = -1
		}
		occupancy := rng.Range(0.4, 0.8) * (0.45 + 0.8*clamp01(pl.cfg.PopulationDensity))
		for _, pc := range pl.pieces {
			if pc.road != r.Index || pc.kind != pieceKerb || pc.side != side || pc.s1-pc.s0 < 6 || !rng.Chance(occupancy) {
				continue
			}
			s := rng.Range(pc.s0+3, pc.s1-3)
			// Leave crossings clear on both sides of a junction, including
			// the parent street, where the kerb may be continuous.
			if s < 14 || s > r.Length()-14 || pl.nearJunction(r.Index, s, 14) {
				continue
			}
			pt, t, _, _ := r.frame(s)
			if !pl.inSite(pt, 1.0) {
				continue
			}
			// Perp points right on the X-east, Z-south map. Cars face the
			// direction of traffic on their side and sit 25-40 cm off the kerb.
			forward := t.Scale(side)
			center := pt.Add(forward.Perp().Scale(r.HalfAsphalt() - rng.Range(1.18, 1.33)))
			box := OBB{C: center, U: forward.Rotate(rng.Range(-0.018, 0.018)), HU: 2.4, HV: 1.08}
			if !pl.parkingClear(r, box) {
				continue
			}
			kind := FeatureSedan + FeatureKind(rng.Intn(3))
			// Budget one street space per nearby developed lot. This also
			// leaves the approach road and the crossing before its first lot
			// clear, without filling long undeveloped stretches with cars.
			home, nearest := -1, 28.0
			for _, l := range pl.lots {
				if l.Road != r.Index || l.Building < 0 || parked[l.Building] {
					continue
				}
				if d := math.Abs((l.S0+l.S1)/2 - s); d < nearest {
					home, nearest = l.Building, d
				}
			}
			if home < 0 {
				continue
			}
			parked[home] = true
			pl.features = append(pl.features, PointFeature{Kind: kind, Road: r.Index,
				Pos: [3]float64{center.X, pl.groundY(center), center.Z}, Yaw: yawFacing(box.U)})
		}
	}
}

// parkingClear checks the full vehicle envelope including mirrors. Keep the
// four wheel probes and body within the chunk that supplies their heights.
func (pl *planner) parkingClear(r *Road, car OBB) bool {
	q := car.C
	x, z := world.ChunkOf(q.X, q.Z).Origin()
	cell := pl.grade.cellAt(q.X, q.Z)
	const half = world.ChunkSizeM / 2
	if cell == nil || math.Max(math.Abs(q.X-x-half), math.Abs(q.Z-z-half)) >= half-2.75 || pl.roadWithin(q, 10, r.Index) {
		return false
	}
	for _, p := range car.Corners() {
		if _, d := r.project(p); d > r.HalfAsphalt()-0.04 {
			return false
		}
	}
	for _, ri := range cell.bulbs {
		road := pl.roads[ri]
		if car.Dist(road.Pts[len(road.Pts)-1]) < road.BulbR {
			return false
		}
	}
	for _, d := range pl.drives {
		if car.Grow(0.6).Overlaps(d.box, 0) {
			return false
		}
	}
	for _, pr := range pl.props {
		if math.Abs(pr.Pos[0]-q.X) < 4 && car.Dist(Vec2{pr.Pos[0], pr.Pos[2]}) < propRadius(pr.Kind) {
			return false
		}
	}
	for _, f := range pl.features {
		p := Vec2{f.Pos[0], f.Pos[2]}
		switch {
		case f.Kind == FeatureHydrant:
			if car.Dist(p) < 4.6 {
				return false
			}
		case f.Kind >= FeatureSedan:
			if q.Dist(p) < 5.9 {
				return false
			}
		default:
			if car.Dist(p) < 0.35 {
				return false
			}
		}
	}
	return true
}
