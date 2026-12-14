package settle

import (
	"context"
	"errors"
	"fmt"
	"math"

	"ultrareal/core/proto"
	"ultrareal/core/region"
	"ultrareal/core/seed"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// RegionInfo identifies the settlement sites in coast, fields, hills order
// and the two selected pairs of roles in the regional road tree.
type RegionInfo struct {
	ID    world.EntityID
	Sites [3]region.Site
	Links [2][2]region.Role
}

// Region returns a copy of the regional metadata, or nil for a legacy plan.
func (p *Plan) Region() *RegionInfo {
	if p.region == nil {
		return nil
	}
	info := *p.region
	return &info
}

// NewRegionPlan builds one connected plan for the bounded regional trial.
// Each attempt is private until its complete geometry has passed validation.
// It never falls back to a legacy plan or changes the supplied world.
func NewRegionPlan(ctx context.Context, g *terrain.Generator) (*Plan, error) {
	return buildRegion(ctx, g, &regionStats{})
}

// These work counters are for tests and benchmarks, not part of a Plan.
type regionStats struct {
	Alternative, Attempts, Expansions int
	TreeCostMM, EntryCostMM           int64
	LinkCostMM                        [2]int64
	trace                             func(string, ...any)
}

func buildRegion(ctx context.Context, g *terrain.Generator, stats *regionStats) (*Plan, error) {
	sel, err := region.Select(ctx, g)
	if err != nil {
		return nil, fmt.Errorf("region sites: %w", err)
	}
	router, err := region.NewRouter(ctx, g)
	if err != nil {
		return nil, fmt.Errorf("regional routes: %w", err)
	}
	var last error
	for rank, alt := range sel.Alternatives[:sel.Count] {
		stats.Alternative = rank + 1
		var axes [3]Vec2
		for i, site := range alt.Sites {
			axes[i], err = siteAxis(ctx, g, site)
			if err != nil {
				return nil, fmt.Errorf("site %d axis: %w", site.ID, err)
			}
		}
		// Bit i selects a second entrance 24 m along the site alignment,
		// snapped to the router lattice. The first attempt uses all centres.
		for mask := 0; mask < 8; mask++ {
			if err := ctx.Err(); err != nil {
				return nil, fmt.Errorf("region planning: %w", err)
			}
			var gates [3]region.Point
			for i, s := range alt.Sites {
				q := region.Point{X: int(s.XM), Z: int(s.ZM)}
				if mask&(1<<i) != 0 {
					q.X += 8 * int(math.Round(3*axes[i].X))
					q.Z += 8 * int(math.Round(3*axes[i].Z))
				}
				gates[i] = q
			}
			stats.Attempts++
			net, err := router.Connect(ctx, gates)
			stats.Expansions = router.Expansions()
			if err != nil {
				if !errors.Is(err, region.ErrNoRoute) {
					return nil, fmt.Errorf("region route attempt %d: %w", stats.Attempts, err)
				}
				last = err
				if stats.trace != nil {
					stats.trace("alternative %d mask %d search: %v", rank+1, mask, err)
				}
				continue
			}
			stats.TreeCostMM, stats.EntryCostMM, stats.LinkCostMM = net.TreeCostMM, net.EntryCostMM, net.LinkCostMM
			p, err := assembleRegion(ctx, g, router, RegionInfo{ID: sel.RegionID, Sites: alt.Sites}, gates, axes, net)
			if err == nil {
				return p, nil
			}
			if stop := ctx.Err(); stop != nil {
				return nil, fmt.Errorf("regional assembly: %w", stop)
			}
			if errors.Is(err, region.ErrIDCollision) {
				return nil, fmt.Errorf("regional assembly: %w", err)
			}
			last = err
			if stats.trace != nil {
				stats.trace("alternative %d mask %d rejected after %d expansions: %v", rank+1, mask, stats.Expansions, err)
			}
		}
	}
	return nil, fmt.Errorf("regional network exhausted %d attempts: %w", stats.Attempts, last)
}

// Use the closest sampled sea for the coastal tangent and a centred
// difference over 64 m for the low-gradient field and hillside alignments.
func siteAxis(ctx context.Context, g *terrain.Generator, s region.Site) (Vec2, error) {
	c := Vec2{float64(s.XM), float64(s.ZM)}
	if s.Role == region.Coast {
		r := terrain.Rect{X0: c.X - 192, Z0: c.Z - 192, Step: 16, NX: 25, NZ: 25}
		samples, err := g.SampleRect(ctx, r, make([]terrain.Sample, r.Len()))
		if err != nil {
			return Vec2{}, err
		}
		var best Vec2
		for i, p := range samples {
			if p.WaterKind != proto.WaterSea || !(p.Water > p.Height) {
				continue
			}
			d := Vec2{float64(i%25 - 12), float64(i/25 - 12)}
			if best == (Vec2{}) || d.Dot(d) < best.Dot(best) {
				best = d
			}
		}
		if best != (Vec2{}) {
			return best.Perp().Norm(), nil
		}
		return Vec2{}, fmt.Errorf("missing surveyed sea at %v", c)
	}
	xs := [4]float64{c.X - 32, c.X + 32, c.X, c.X}
	zs := [4]float64{c.Z, c.Z, c.Z - 32, c.Z + 32}
	var v [4]terrain.Sample
	if _, err := g.SamplePoints(ctx, xs[:], zs[:], v[:]); err != nil {
		return Vec2{}, err
	}
	grad := Vec2{v[1].Height - v[0].Height, v[3].Height - v[2].Height}
	if grad == (Vec2{}) {
		return Vec2{1, 0}, nil
	}
	return grad.Perp().Norm(), nil
}

func assembleRegion(ctx context.Context, g *terrain.Generator, router *region.Router, info RegionInfo, gates [3]region.Point, axes [3]Vec2, net region.Network) (*Plan, error) {
	cfg := g.Config()
	p := &Plan{cfg: cfg, p: deriveParams(cfg), region: &info}
	// Mesh and feature queries outlive the construction context. They
	// read only finite in-bounds locations on the already surveyed terrain.
	p.base = func(x, z float64) float64 {
		h, _ := g.Height(context.Background(), x, z)
		return h
	}
	pl := &planner{Plan: p, seed: cfg.Seed, segs: newSegGrid(p.p.half, 32)}
	pl.water = func(x, z float64) bool {
		wet, err := g.IsWater(ctx, x, z)
		return err != nil || wet
	}
	if err := pl.collectors(ctx, g, gates, net); err != nil {
		return nil, err
	}
	for i, site := range info.Sites {
		if err := pl.frontage(ctx, g, router, site, pointXZ(gates[i]), axes[i]); err != nil {
			return nil, fmt.Errorf("site %d: %w", site.ID, err)
		}
	}
	// Summary.spawn finds the closest road to center. Aim it into the
	// first local sidewalk, past the crossing but short of the driveway.
	p.center, _, _ = p.roads[p.lots[0].Road].At(18)
	p.radius = 0
	for _, r := range p.roads {
		for _, q := range r.Pts {
			p.radius = math.Max(p.radius, p.center.Dist(q)+r.HalfCorridor())
		}
	}
	for _, s := range info.Sites {
		p.radius = math.Max(p.radius, p.center.Dist(Vec2{float64(s.XM), float64(s.ZM)})+float64(s.RadiusM))
	}
	pl.buildGradeIndex()
	if err := pl.checkRegion(ctx, g); err != nil {
		return nil, err
	}
	pl.placeFeatures()
	if err := pl.clearCrossings(); err != nil {
		return nil, err
	}
	// Keep the house, its interior and its props keyed to that site. Lot
	// indices here are frozen role slots 0..2, independent of road indices.
	for i, l := range pl.lots {
		local := *pl
		cp := *p
		local.Plan = &cp
		local.seed = seed.Derive(cfg.Seed, seed.Props, int64(l.ID))
		local.lots = []*Lot{l}
		local.props = nil
		local.placeProps()
		for j, prop := range local.props {
			prop.ID = seed.ID(cfg.Seed, seed.Props, int64(info.Sites[i].ID), int64(l.ID), int64(j))
			p.props = append(p.props, prop)
		}
	}
	if err := p.checkRegionalIDs(); err != nil {
		return nil, err
	}
	pl.buildRoadMeshes()
	pl.index()
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return p, nil
}

func (p *Plan) checkRegionalIDs() error {
	ids := []world.EntityID{p.region.ID}
	for _, s := range p.region.Sites {
		ids = append(ids, s.ID)
	}
	for _, r := range p.roads {
		ids = append(ids, r.ID)
	}
	for _, l := range p.lots {
		ids = append(ids, l.ID)
	}
	for _, b := range p.buildings {
		ids = append(ids, b.ID)
	}
	for _, prop := range p.props {
		ids = append(ids, prop.ID)
	}
	seen := make(map[world.EntityID]bool, len(ids))
	for _, id := range ids {
		if id == 0 || id&world.RuntimeIDBit != 0 || seen[id] {
			return fmt.Errorf("%w: %d", region.ErrIDCollision, id)
		}
		seen[id] = true
	}
	return nil
}
