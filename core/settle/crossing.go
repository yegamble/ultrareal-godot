package settle

import "math"

// A district controls the local street and lot dimensions, but shares the
// road network, grade index and entity ID space of the surrounding valley.
type district struct {
	center             Vec2
	radius             float64
	p                  params
	frontMin, frontMax float64
}

func (pl *planner) nearestDistrict(q Vec2) *district {
	best := &pl.districts[0]
	for i := 1; i < len(pl.districts); i++ {
		d := &pl.districts[i]
		if q.Dist(d.center) < q.Dist(best.center) {
			best = d
		}
	}
	return best
}

func (d *district) housing(l *Lot, seed uint64) (params, float64, float64) {
	p := d.p
	if p.midRise > 0 {
		// Step the skyline down to two-storey houses on the outskirts.
		// Vary adjacent heights independently of occupancy and orientation.
		f := l.Box.C.Dist(d.center) / d.radius
		jitter := hash01(derive(seed, domBuilding, int64(l.Index), 2))
		p.midRise = int(math.Round(2 + float64(p.midRise-2)*(1-f) + 2*jitter - 1))
		if p.midRise < 3 {
			p.midRise = 0
		}
	}
	return p, d.frontMin, d.frontMax
}

// layoutCrossing lays one collector along the pass from the western forest
// to the dry basin in the east. Keep the rural stretches free of plots so
// that trees, meadow and bare ground can come right up to the verge.
func (pl *planner) layoutCrossing() {
	rng := newRand(derive(pl.seed, domRoad, 0))
	main := &Road{Class: Collector, Parent: -1, Start: Junction{Road: -1}, End: Junction{Road: -1}, spec: specOf(Collector)}
	for x := -2800; x <= 3150; x += 175 {
		z := rng.Range(-15, 15)
		if x >= -175 && x <= 700 {
			z = 0 // straight avenue through the city blocks
		}
		main.Pts = append(main.Pts, Vec2{float64(x), z})
	}
	main.Pts = catmullRom(main.Pts, 12)
	pl.addRoad(main)

	// The town grew around a short main street, the suburb has longer
	// garden lots, and the urban core sits closer to wider pavements.
	density := clamp01(pl.cfg.UrbanDensity)
	town := district{center: Vec2{X: -1550}, radius: 145 + 25*density, p: pl.p, frontMin: 4, frontMax: 6}
	suburb := district{center: Vec2{X: -600}, radius: 205 + 40*density, p: pl.p, frontMin: 7, frontMax: 10}
	city := district{center: Vec2{X: 250}, radius: 200 + 40*density, p: pl.p, frontMin: 3, frontMax: 4.5}
	town.p.lotFrontMin, town.p.lotFrontMax = 15, 20
	town.p.lotDepthMin, town.p.lotDepthMax = 29, 32
	town.p.garage *= .3
	town.p.twoStorey = min(1, town.p.twoStorey+.25)
	suburb.p.lotFrontMin, suburb.p.lotFrontMax = 20, 26
	suburb.p.lotDepthMin, suburb.p.lotDepthMax = 34, 40
	city.p.lotFrontMin, city.p.lotFrontMax = 17, 21
	city.p.lotDepthMin, city.p.lotDepthMax = 29, 32
	city.p.garage, city.p.twoStorey = 0, 1
	city.p.midRise = 5 + int(math.Round(3*density))
	if pl.p.style.name == "contemporary" {
		town.p.style = styleFor("european_brick", pl.cfg.TechEra)
		suburb.p.style = styleFor("north_american_timber", pl.cfg.TechEra)
		city.p.style = styleFor("modernist", pl.cfg.TechEra)
	}
	pl.districts = []district{town, suburb, city}
	for i := range pl.districts {
		d := &pl.districts[i]
		s, _ := main.project(d.center)
		d.center, _, _, _ = main.frame(s)
	}
	pl.center = pl.districts[1].center
	pl.radius = max(pl.center.Dist(town.center)+town.radius, pl.center.Dist(city.center)+city.radius)
	pl.crossStreets(0, 3, 86, 125, 7)
	pl.crossStreets(1, 4, 98, 187, 15)
	pl.crossStreets(2, 5, 80, 160, 0)
}

// crossStreets cuts streets across the main road. Curving residential
// branches end in turning circles. Short links close blocks between the
// branches, with fewer through streets in the suburb than in the city.
func (pl *planner) crossStreets(index, count int, spacing, depth, bend float64) {
	d := &pl.districts[index]
	main := pl.roads[0]
	mid, _ := main.project(d.center)
	rng := newRand(derive(pl.seed, domRoad, int64(index)+1))
	spec := specOf(Local)
	urban := d.p.midRise > 0
	if urban {
		spec.Sidewalk = 2.4
	}
	for _, side := range []float64{1, -1} {
		var prev *Road
		for i := range count {
			offset := (float64(i)-float64(count-1)/2)*spacing + side*bend + rng.Range(-.4, .4)*bend
			s := mid + offset
			start, tangent, _, _ := main.frame(s)
			length := depth + rng.Range(-1, 1)*bend - .15*math.Abs(offset)
			if urban {
				length = depth
			}
			end := start.Add(tangent.Perp().Scale(side * length))
			curve := tangent.Scale(rng.Range(-bend, bend))
			r := &Road{Class: Local, Level: 1, Parent: 0, Start: Junction{Road: 0, S: s}, End: Junction{Road: -1}, spec: spec,
				Pts: []Vec2{start, start.Lerp(end, .5).Add(curve), end}, CulDeSac: !urban}
			pl.addRoad(r)
			if prev != nil && (index != 1 || i%2 == 1) {
				// In town the junction is short of the turnarounds. In the
				// city the last cross street connects the block ends.
				for at := spacing; at <= depth; at += spacing {
					a, _, _, _ := prev.frame(at)
					b, _, _, _ := r.frame(at)
					link := a.Lerp(b, .5).Add(tangent.Perp().Scale(rng.Range(-bend, bend) * .4))
					pl.addRoad(&Road{Class: Local, Level: 2, Parent: prev.Index, Start: Junction{Road: prev.Index, S: at},
						End: Junction{Road: r.Index, S: at}, spec: spec, Pts: []Vec2{a, link, b}})
				}
			}
			prev = r
		}
	}
}
