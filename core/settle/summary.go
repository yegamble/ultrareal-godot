package settle

// Summary is the settlement overview sent in WorldInfo.info_json.settlement.
type Summary struct {
	Center      [2]float64 `json:"center"`
	RadiusM     float64    `json:"radius_m"`
	Roads       int        `json:"roads"`
	RoadLengthM float64    `json:"road_length_m"`
	CulDeSacs   int        `json:"cul_de_sacs"`
	Junctions   int        `json:"junctions"`
	Lots        int        `json:"lots"`
	ParkLots    int        `json:"park_lots"`
	VacantLots  int        `json:"vacant_lots"`
	Buildings   int        `json:"buildings"`
	TwoStorey   int        `json:"two_storey"`
	Garages     int        `json:"garages"`
	Components  int        `json:"components"` // exterior/structural components of all buildings
	Rooms       int        `json:"rooms"`
	Props       int        `json:"props"`
	Features    [5]int     `json:"features"` // by FeatureKind
	Population  int        `json:"population"`
	Spawn       [3]float64 `json:"spawn"` // a sidewalk position near the centre
}

// Summary returns counts and key positions of the plan.
func (p *Plan) Summary() Summary {
	s := Summary{Center: [2]float64{p.center.X, p.center.Z}, RadiusM: p.radius, Roads: len(p.roads), Lots: len(p.lots),
		Buildings: len(p.buildings), Props: len(p.props)}
	for _, r := range p.roads {
		s.RoadLengthM += r.Length()
		if r.CulDeSac {
			s.CulDeSacs++
		}
		if r.Start.Road >= 0 {
			s.Junctions++
		}
		if r.End.Road >= 0 {
			s.Junctions++
		}
	}
	for _, l := range p.lots {
		switch {
		case l.Zone == ZonePark:
			s.ParkLots++
		case l.Building < 0:
			s.VacantLots++
		}
	}
	for _, b := range p.buildings {
		if b.Floors > 1 {
			s.TwoStorey++
		}
		if b.Flags&BuildingHasGarage != 0 {
			s.Garages++
		}
		s.Components += len(b.Components)
		s.Rooms += len(b.Rooms)
		// Occupancy: ~1 person per bedroom + 1, scaled by population density.
		beds := 0
		for _, r := range b.Rooms {
			if r.Type == RoomBedroom || r.Type == RoomMaster {
				beds++
			}
		}
		s.Population += int(float64(beds+1) * (0.6 + 0.6*clamp01(p.cfg.PopulationDensity)))
	}
	for _, f := range p.features {
		s.Features[f.Kind]++
	}
	s.Spawn = p.spawn()
	return s
}

// spawn returns a sidewalk position on the street closest to the centre.
func (p *Plan) spawn() [3]float64 {
	best, bd := Vec2{}, 1e18
	var bt Vec2
	var br *Road
	for _, r := range p.roads {
		s, d := r.project(p.center)
		if d < bd {
			pt, t, _, _ := r.frame(s)
			best, bd, bt, br = pt, d, t, r
		}
	}
	if br == nil {
		return [3]float64{p.center.X, p.groundY(p.center), p.center.Z}
	}
	q := best.Add(bt.Perp().Scale(br.HalfAsphalt() + br.spec.Verge + br.spec.Sidewalk/2))
	return [3]float64{q.X, p.groundY(q), q.Z}
}
