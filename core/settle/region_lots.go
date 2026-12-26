package settle

import (
	"context"
	"fmt"
	"math"

	"ultrareal/core/region"
	"ultrareal/core/seed"
	"ultrareal/core/terrain"
)

// frontage tries the natural alignment first, then fans out toward a
// cross street. A trial is committed only with a usable lot and house.
func (pl *planner) frontage(ctx context.Context, g *terrain.Generator, router *region.Router, site region.Site, gate, axis Vec2) error {
	parent := -1
	for _, r := range pl.roads {
		if r.Pts[len(r.Pts)-1] == gate {
			parent = r.Index
			break
		}
	}
	if parent < 0 {
		return fmt.Errorf("no collector at %v", gate)
	}
	pl.center = Vec2{float64(site.XM), float64(site.ZM)}
	pl.radius = float64(site.RadiusM)
	// Existing lot fitting needs a height grid. Use a window on the
	// shared terrain survey rather than sampling another whole world.
	const n = 33
	tg := &terrainGrid{x0: gate.X - 128, z0: gate.Z - 128, cell: 8, n: n, nz: n, h: make([]float64, n*n)}
	for i := range tg.h {
		q := region.Point{X: int(tg.x0) + 8*(i%n), Z: int(tg.z0) + 8*(i/n)}
		h, _, ok := router.Raw(q)
		if !ok {
			return fmt.Errorf("missing lot terrain at %v", q)
		}
		tg.h[i] = h
	}
	pl.tg = tg
	for _, turn := range []int{0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6} {
		for _, sign := range [2]float64{1, -1} {
			if err := ctx.Err(); err != nil {
				return err
			}
			dir := axis.Rotate(float64(turn) * math.Pi / 12).Scale(sign)
			end := gate.Add(dir.Scale(72))
			spec := specOf(Local)
			r := &Road{Class: Local, spec: spec, Index: len(pl.roads), Parent: parent, Level: pl.roads[parent].Level + 1,
				Start: Junction{Road: parent, S: pl.roads[parent].Length()}, End: Junction{Road: -1}, CulDeSac: true, BulbR: 9,
				Pts: resample([]Vec2{gate, end}, 3)}
			r.S = cumulative(r.Pts)
			if pl.roadWithin(end, r.bulbOuter()+8, -1) || pl.roadWithin(gate.Add(dir.Scale(18)), 15, -1) {
				continue
			}
			if err := pl.regionProfile(ctx, g, r); err != nil {
				continue
			}
			if err := pl.clearRoad(r); err != nil {
				continue
			}
			r.ID = seed.ID(pl.seed, seed.Roads, int64(site.ID), int64(Local), 0)
			r.Name = streetName(uint64(r.ID), 0, r.Class)
			for _, side := range [2]int{1, -1} {
				l, ok := pl.tryLot(r, side, 24, 22, 32)
				if !ok || !pl.dryLot(l) {
					continue
				}
				l.Index = len(pl.lots)
				l.ID = seed.ID(pl.seed, seed.Settlements, int64(site.ID), int64(r.ID), int64(side), 0)
				b := pl.regionalHouse(l)
				if b == nil {
					continue
				}
				pl.addRoad(r)
				pl.lots = append(pl.lots, l)
				l.Building = len(pl.buildings)
				pl.buildings = append(pl.buildings, b)
				pl.addDriveway(l, b)
				return nil
			}
		}
	}
	return fmt.Errorf("no clear residential frontage at %v", gate)
}

func (pl *planner) dryLot(l *Lot) bool {
	for u := -l.Box.HU; u <= l.Box.HU; u++ {
		for v := -l.Box.HV; v <= l.Box.HV; v++ {
			q := l.Box.C.Add(l.Box.U.Scale(u)).Add(l.Box.V().Scale(v))
			if q.Dist(pl.center) > pl.radius || pl.isWater(q) {
				return false
			}
		}
	}
	return true
}

func (pl *planner) regionalHouse(l *Lot) *Building {
	// Shallow envelopes put the front door on the street-facing edge of
	// the bounding rectangle used for pedestrian clearance.
	fit := houseFit{maxW: 2*l.Box.HU - 2*sideSetback, maxD: 10.5}
	b := newHouse(seed.Derive(pl.seed, seed.Buildings, int64(l.ID)), l.Index, pl.p, fit)
	if b == nil || 2*b.HalfW > fit.maxW || 2*b.HalfD > fit.maxD {
		return nil
	}
	for _, door := range b.Doors {
		if door.Kind == DoorFront && door.Axis == 0 && door.Line+0.7 > b.HalfD+0.3 {
			q := l.Front.Add(l.Inward.Scale(7 + b.HalfD))
			pad := clamp(pl.tg.at(q), l.RoadH-0.5, l.RoadH+0.5)
			b.Origin = [3]float64{q.X, pad, q.Z}
			b.Yaw = yawFacing(l.Inward.Scale(-1))
			b.ID = seed.ID(pl.seed, seed.Buildings, int64(l.ID), 0)
			l.PadLevel = pad
			return b
		}
	}
	return nil
}
