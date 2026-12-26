//go:build regiontrial

package pop

import (
	"context"
	"errors"
	"fmt"
	"math"

	"ultrareal/core/region"
	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/world"
)

type trialSite struct {
	ID     world.EntityID `json:"id,string"`
	Name   string         `json:"name"`
	Role   string         `json:"role"`
	Center [2]int64       `json:"center_xz_m"`
	Walk   [2]float64     `json:"walk_xz_m"`
	Radius int64          `json:"radius_m"`
	Homes  int            `json:"homes"`
}

type trialLink struct {
	From world.EntityID `json:"from,string"`
	To   world.EntityID `json:"to,string"`
}

type trialRegion struct {
	Version int            `json:"version"`
	ID      world.EntityID `json:"id,string"`
	Sites   [3]trialSite   `json:"sites"`
	Links   [2]trialLink   `json:"links"`
}

type trialPopulation struct {
	*Population
	region trialRegion
	spawn  [3]float64
}

// RegionTrialFactory verifies access against the actual resident graph before
// publishing the region. A road centreline alone does not imply a walkable route.
func RegionTrialFactory(ctx context.Context, w sim.WorldContext) (sim.Population, error) {
	pop, err := Factory(ctx, w)
	if err != nil {
		return nil, err
	}
	p := &trialPopulation{Population: pop.(*Population)}
	if err := p.prepare(); err != nil {
		return nil, err
	}
	return p, nil
}

func (p *trialPopulation) prepare() error {
	m := p.m
	if m == nil || m.plan.Region() == nil {
		return errors.New("regiontrial requires a populated regional plan")
	}
	g := m.graph
	if g.portal < 0 || !g.main[g.portal] {
		return errors.New("regiontrial has no connected outside portal")
	}
	info := m.plan.Region()
	p.region = trialRegion{Version: 1, ID: info.ID}
	for i, site := range info.Sites {
		out := &p.region.Sites[i]
		out.ID, out.Center, out.Radius = site.ID, [2]int64{site.XM, site.ZM}, site.RadiusM
		out.Name = [...]string{"Ternwick", "Merefield", "Highfold"}[i]
		out.Role = [...]string{"coast", "fields", "hills"}[i]
		node := int32(-1)
		for _, l := range m.plan.Lots() {
			if l.Building < 0 || l.Zone != settle.ZoneResidential {
				continue
			}
			at := m.plan.Buildings()[l.Building].Origin
			if math.Hypot(at[0]-float64(site.XM), at[2]-float64(site.ZM)) > float64(site.RadiusM) {
				continue
			}
			out.Homes++
			if g.door[l.Building] < 0 || m.census.byBuilding[l.Building] < 0 {
				return fmt.Errorf("regiontrial %s: unreachable home %d", out.Name, l.Building)
			}
			if node < 0 {
				node = frontageNode(g, m.plan.Roads()[l.Road], l.S0)
			}
		}
		if node < 0 {
			return fmt.Errorf("regiontrial %s: no connected residential sidewalk", out.Name)
		}
		at := g.pos[node]
		out.Walk = [2]float64{at[0], at[2]}
		if site.Role == region.Coast {
			p.spawn = at
		}
	}
	for i, roles := range info.Links {
		p.region.Links[i] = trialLink{From: info.Sites[roles[0]-1].ID, To: info.Sites[roles[1]-1].ID}
	}
	return nil
}

// Pick an actual sidewalk sample before the driveway, past the junction.
// The two targets are the centres of the sidewalk on each side of the street.
func frontageNode(g *Graph, r *settle.Road, start float64) int32 {
	q, t, _ := r.At(start - 6)
	for _, side := range [...]float64{1, -1} {
		target := q.Add(t.Perp().Scale(side * sidewalkOffset(r)))
		best, dist := int32(-1), nodeSpacing
		for i, p := range g.pos[:g.sidewalkNodes] {
			if g.main[i] {
				if d := math.Hypot(p[0]-target.X, p[2]-target.Z); d < dist {
					best, dist = int32(i), d
				}
			}
		}
		if best >= 0 {
			return best
		}
	}
	return -1
}

// Info adds trial landmarks and keeps both spawn fields on the same node.
func (p *trialPopulation) Info(info map[string]any) {
	p.Population.Info(info)
	info["region"] = p.region
	info["spawn"] = p.spawn
	if s, ok := info["settlement"].(settle.Summary); ok {
		s.Spawn = p.spawn
		s.Population = p.m.census.Residents()
		info["settlement"] = s
	}
}
