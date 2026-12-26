package settle

import (
	"math"
	"strings"

	"ultrareal/core/world"
)

// Derivation domains for derive (sub-domains of seed.Settlements). Values are part of the generated
// content: changing one changes the world (bump world.GenVersion).
const (
	domSite uint32 = 0x5e771e00 + iota
	domRoad
	domRoadID
	domLot
	domLotID
	domBuilding
	domBuildingID
	domInterior
	domProp
	domPropID
	domFeature
	domNoise
)

// RoadClass is the level of a road in the hierarchy. Towns and cities add
// arterials above Collector; the planner treats classes generically through
// roadSpec.
type RoadClass uint8

const (
	Collector RoadClass = iota // connects the neighbourhood to the outside
	Local                      // residential street
)

// roadSpec holds cross-section dimensions (metres) of a road class:
// carriageway, grass verge with street furniture, sidewalk.
type roadSpec struct {
	Lanes    int
	LaneW    float64
	Verge    float64
	Sidewalk float64
	MaxGrade float64 // rise/run
}

func specOf(c RoadClass) roadSpec {
	switch c {
	case Collector:
		return roadSpec{Lanes: 2, LaneW: 3.5, Verge: 1.5, Sidewalk: 1.8, MaxGrade: 0.08}
	default:
		return roadSpec{Lanes: 2, LaneW: 3.0, Verge: 1.0, Sidewalk: 1.5, MaxGrade: 0.10}
	}
}

// HalfAsphalt is the half width of the carriageway.
func (s roadSpec) HalfAsphalt() float64 { return float64(s.Lanes) * s.LaneW / 2 }

// HalfCorridor is the half width up to the property line.
func (s roadSpec) HalfCorridor() float64 { return s.HalfAsphalt() + s.Verge + s.Sidewalk + 0.3 }

// Zone is the land use of a lot. Only residential and park exist in the
// first deliverable; commercial / civic zones slot in here for towns.
type Zone uint8

const (
	ZoneResidential Zone = iota
	ZonePark
)

// params are the planning knobs derived from world.Config.
type params struct {
	connected  bool
	half       float64 // half side of the planning region
	siteRadius float64 // nominal radius of the built-up area

	lotFrontMin, lotFrontMax float64
	lotDepthMin, lotDepthMax float64
	occupancy                float64 // probability that a residential lot gets a house
	twoStorey                float64 // probability of a two-storey main block
	midRise                  int     // explicit floor count in dense blocks, zero for ordinary houses
	garage                   float64

	lightSpacing   float64 // streetlights, m along each road
	poleSpacing    float64 // 0 = buried utilities
	hydrantSpacing float64

	style styleMix
}

// styleMix gives the probability of each wall system and the house form
// of an architecture style.
type styleMix struct {
	timber, brick, stone float64
	hip                  float64 // probability of a hipped main roof
	pitchDeg             float64 // added to the roof pitch range (tiles 35-45, shingles 26-38 degrees)
	twoStorey            float64 // added to the two-storey probability
	garage               float64 // multiplies the garage probability
	name                 string  // canonical profile name (WorldInfo, tests)
}

// archProfiles are the architecture styles of Config.ArchStyle. The
// default profile reproduces the gen_version 2 houses exactly; the others
// differ in wall systems, roof form and pitch, storeys and garages.
var archProfiles = []styleMix{
	{name: "contemporary", timber: 0.6, brick: 0.35, stone: 0.05, hip: 0.3, garage: 1},
	{name: "north_american_timber", timber: 0.85, brick: 0.15, hip: 0.15, pitchDeg: -3, twoStorey: 0.15, garage: 1.3},
	{name: "colonial", timber: 0.6, brick: 0.4, hip: 0.1, pitchDeg: 3, twoStorey: 0.35, garage: 0.8},
	{name: "nordic_timber", timber: 0.95, stone: 0.05, hip: 0, pitchDeg: 8, twoStorey: -0.1, garage: 0.7},
	{name: "european_brick", timber: 0.1, brick: 0.8, stone: 0.1, hip: 0.45, pitchDeg: 4, twoStorey: 0.1, garage: 0.6},
	{name: "victorian_brick", timber: 0.05, brick: 0.85, stone: 0.1, hip: 0.25, pitchDeg: 9, twoStorey: 0.4, garage: 0.4},
	{name: "medieval_rustic", timber: 0.45, brick: 0.05, stone: 0.5, hip: 0.2, pitchDeg: 10, twoStorey: -0.1, garage: 0.2},
	{name: "modernist", timber: 0.3, brick: 0.3, stone: 0.4, hip: 0, pitchDeg: -12, twoStorey: 0.2, garage: 1},
}

// ArchStyleProfile returns the canonical profile name a Config.ArchStyle /
// TechEra pair maps to ("contemporary" for contemporary, suburban_mix,
// vernacular and unknown names).
func ArchStyleProfile(arch, era string) string { return styleFor(arch, strings.ToLower(era)).name }

func deriveParams(cfg world.Config) params {
	size := cfg.SizeM
	if size <= 0 {
		size = 2000 // unbounded worlds: plan the 2 km region around the origin
	}
	size = math.Min(size, 6000)
	bd := clamp01(cfg.BuildingDensity)
	ud := clamp01(cfg.UrbanDensity)
	pd := clamp01(cfg.PopulationDensity)
	inf := clamp01(cfg.InfrastructureDensity)
	p := params{half: size / 2}
	// A neighbourhood covers ~10-35 % of a 1 km² world; bigger worlds get a
	// proportionally smaller share (towns are a later deliverable).
	p.siteRadius = clamp(size*(0.16+0.16*ud), 120, 900)
	// Denser → narrower, shallower lots (suburban 15-25 m × 30-40 m).
	p.lotFrontMax = 25 - 6*bd
	p.lotFrontMin = 15 + 2*(1-bd)
	p.lotDepthMax = 40 - 6*bd
	p.lotDepthMin = 31 - 2*bd
	p.occupancy = 0.75 + 0.25*bd
	p.twoStorey = 0.25 + 0.5*pd
	p.garage = 0.45 + 0.3*(1-ud)
	p.lightSpacing = 70 - 40*inf
	if inf >= 0.2 {
		p.hydrantSpacing = 150 - 60*inf
	}
	era := strings.ToLower(cfg.TechEra)
	if !strings.Contains(era, "future") && !strings.Contains(era, "contemporary") {
		p.poleSpacing = 45
	}
	p.connected = cfg.ConnectedRooms
	p.style = styleFor(cfg.ArchStyle, era)
	if p.style.name != archProfiles[0].name { // the default profile keeps gen_version 2 values bit for bit
		p.twoStorey = clamp(p.twoStorey+p.style.twoStorey, 0, 1)
		p.garage = clamp(p.garage*p.style.garage, 0, 1)
	}
	return p
}

func styleFor(arch, era string) styleMix {
	arch = strings.ToLower(arch)
	prof := func(name string) styleMix {
		for _, p := range archProfiles {
			if p.name == name {
				return p
			}
		}
		return archProfiles[0]
	}
	switch {
	case strings.Contains(era, "medieval") || strings.Contains(arch, "medieval") || strings.Contains(arch, "rustic"):
		return prof("medieval_rustic")
	case strings.Contains(arch, "victorian"):
		return prof("victorian_brick")
	case strings.Contains(arch, "brick") || strings.Contains(arch, "european") || strings.Contains(arch, "traditional"):
		return prof("european_brick")
	case strings.Contains(arch, "nordic"):
		return prof("nordic_timber")
	case strings.Contains(arch, "colonial"):
		return prof("colonial")
	case strings.Contains(arch, "timber") || strings.Contains(arch, "american"):
		return prof("north_american_timber")
	case strings.Contains(arch, "modernist"):
		return prof("modernist")
	default: // contemporary, suburban_mix, vernacular, unknown
		return archProfiles[0]
	}
}

func clamp01(x float64) float64 {
	if math.IsNaN(x) {
		return 0.5
	}
	return clamp(x, 0, 1)
}
