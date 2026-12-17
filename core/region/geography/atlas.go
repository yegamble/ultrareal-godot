package geography

import (
	"context"
	"fmt"
	"strconv"

	"ultrareal/core/seed"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// Atlas is a planning layer. Cells holds one-based province labels, zero for
// unclaimed land or water. The same raster defines both sides of each border.
// Places are proposed sites, independent of existing settlement geometry.
type Atlas struct {
	N         int        `json:"n"`
	SizeM     float64    `json:"size_m"`
	Cells     []byte     `json:"cells"`
	Countries []Country  `json:"countries"`
	Provinces []Province `json:"provinces"`
	Places    []Place    `json:"places"`
	Reason    string     `json:"reason,omitempty"`
}

// Country identifies a seat and proposed public works and border policy.
type Country struct {
	ID      world.EntityID `json:"id,string"`
	Name    string         `json:"name"`
	Capital string         `json:"capital"`
	Works   string         `json:"works"`
	DelayS  int            `json:"delay_s"`
}

// Province belongs to one country, addressed by its one-based map label.
type Province struct {
	ID      world.EntityID `json:"id,string"`
	Name    string         `json:"name"`
	Country int            `json:"country"`
}

// Place marks a dry capital, town or village site by row-major cell index.
type Place struct {
	ID       world.EntityID `json:"id,string"`
	Name     string         `json:"name"`
	Kind     string         `json:"kind"`
	Cell     int            `json:"cell"`
	Province int            `json:"province"`
}

// FromOverview plans a whole bounded world using the original, ungraded
// OverviewN² samples. Neither the input nor the working graph is retained.
func FromOverview(ctx context.Context, g *terrain.Generator, samples []terrain.Sample) (*Atlas, error) {
	n, cells, err := survey(ctx, g, samples)
	if err != nil {
		return nil, err
	}
	return plan(ctx, g.Config(), n, cells)
}

func plan(ctx context.Context, cfg world.Config, n int, cells []Cell) (*Atlas, error) {
	a := &Atlas{N: n, SizeM: cfg.SizeM, Cells: make([]byte, len(cells)),
		Countries: []Country{}, Provinces: []Province{}, Places: []Place{}}
	if cfg.PopulationDensity == 0 || cfg.BuildingDensity == 0 {
		a.Reason = "Settlement planning is disabled at zero population or building density."
		return a, nil
	}
	d, err := partition(ctx, cfg.Seed, n, cells)
	if err != nil {
		return nil, err
	}
	if len(d.seats) == 0 {
		a.Reason = "No suitable capital site on connected dry land."
		return a, nil
	}
	var areas [13]int
	for i, p := range d.provinces {
		a.Cells[i] = byte(p)
		areas[p]++
	}

	// Domain keys include the survey width and location, never a place's
	// position in the final list. Names have a separate stream from geometry.
	ids := make(map[world.EntityID]bool)
	id := func(domain int64, cell int) world.EntityID {
		v := seed.ID(cfg.Seed, seed.Regions, domain, int64(n), int64(cell))
		ids[v] = true
		return v
	}
	namer := names{used: make(map[string]bool)}
	patterns := [4]int{0, 1, 2, 3}
	rng := seed.New(seed.Derive(cfg.Seed, seed.Regions, 0x7374796c65))
	for i, seat := range d.seats {
		j := i + rng.IntN(len(patterns)-i)
		patterns[i], patterns[j] = patterns[j], patterns[i]
		style := patterns[i]
		key := id(0x636f756e747279, seat) // country
		works := [...]string{"Brick paving", "Stone kerbs", "Gravel shoulders", "Covered walks"}
		a.Countries = append(a.Countries, Country{
			ID: key, Name: namer.make(key, style, true), Works: works[style],
			DelayS: 30 * (1 + int(seed.Derive(cfg.Seed, seed.Regions, 0x64656c6179, int64(key))%12)),
		})
	}
	addPlace := func(cell int, kind string) string {
		key := id(0x706c616365, cell) // place
		name := namer.make(key, patterns[d.countries[cell]-1], false)
		a.Places = append(a.Places, Place{key, name, kind, cell, d.provinces[cell]})
		return name
	}
	for _, centre := range d.centres {
		country := d.countries[centre]
		kind := "town"
		if d.seats[country-1] == centre {
			kind = "capital"
		}
		name := addPlace(centre, kind)
		if kind == "capital" {
			a.Countries[country-1].Capital = name
		}
		a.Provinces = append(a.Provinces, Province{id(0x70726f76, centre), name + " Province", country})
	}
	// Prefer fertile, gentle ground for outlying villages. Leave space
	// between sites even across a frontier. At most four per province.
	for j := range d.centres {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		for range min(4, areas[j+1]/12) {
			best := a.village(cells, j+1)
			if best == -1 {
				break
			}
			addPlace(best, "village")
		}
	}
	if len(ids) != len(a.Countries)+len(a.Provinces)+len(a.Places) {
		return nil, fmt.Errorf("geography: identity collision for seed %d", cfg.Seed)
	}
	return a, nil
}

func (a *Atlas) village(cells []Cell, province int) int {
	best, score := -1, -1
	for i, c := range cells {
		if int(a.Cells[i]) != province || c.SlopePermille > 120 {
			continue
		}
		dist2 := max(9, a.N*a.N/100)
		for _, p := range a.Places {
			x, z := p.Cell%a.N-i%a.N, p.Cell/a.N-i/a.N
			dist2 = min(dist2, x*x+z*z)
		}
		if dist2 < 4 {
			continue
		}
		quality := c.Fertility + 4*(120-c.SlopePermille) + 4*dist2
		if quality > score {
			best, score = i, quality
		}
	}
	return best
}

// Each naming tradition has a different place ending. Repeated names gain
// a stable local suffix without consuming the next site's random stream.
type names struct{ used map[string]bool }

func (m names) make(key world.EntityID, style int, country bool) string {
	roots := [...]string{"Ald", "Bel", "Cor", "Dol", "El", "Fal", "Gar", "Hal", "Istr", "Kel", "Lin", "Mer", "Nor", "Or", "Pen", "Riv", "Sel", "Tal", "Val", "Wen"}
	ends := [...][4]string{
		{"ford", "wick", "mere", "haven"},
		{"ara", "essa", "ano", "ona"},
		{"vik", "dal", "holm", "by"},
		{"ina", "ovo", "ava", "ice"},
	}
	r := seed.New(seed.Derive(uint64(key), seed.Regions, 0x6e616d65))
	root := roots[r.IntN(len(roots))]
	suffix := ends[style][r.IntN(4)]
	if country {
		suffix = [...]string{"land", "eria", "mark", "ovia"}[style]
	}
	base := root + suffix
	name := base
	for k := 2; m.used[name]; k++ {
		name = base + " " + strconv.Itoa(k)
	}
	m.used[name] = true
	return name
}
