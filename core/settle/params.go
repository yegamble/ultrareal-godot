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
	half       float64 // half side of the planning region
	siteRadius float64 // nominal radius of the built-up area

	lotFrontMin, lotFrontMax float64
	lotDepthMin, lotDepthMax float64
	occupancy                float64 // probability that a residential lot gets a house
	twoStorey                float64 // probability of a two-storey main block
	garage                   float64

	lightSpacing   float64 // streetlights, m along each road
	poleSpacing    float64 // 0 = buried utilities
	hydrantSpacing float64

	style styleMix
}

// styleMix gives the probability of each wall system.
type styleMix struct{ timber, brick, stone float64 }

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
	p.style = styleFor(cfg.ArchStyle, era)
	return p
}

func styleFor(arch, era string) styleMix {
	arch = strings.ToLower(arch)
	switch {
	case strings.Contains(era, "medieval") || strings.Contains(arch, "medieval") || strings.Contains(arch, "rustic"):
		return styleMix{timber: 0.45, brick: 0.1, stone: 0.45}
	case strings.Contains(arch, "brick") || strings.Contains(arch, "victorian") || strings.Contains(arch, "european") || strings.Contains(arch, "traditional"):
		return styleMix{timber: 0.2, brick: 0.75, stone: 0.05}
	case strings.Contains(arch, "timber") || strings.Contains(arch, "nordic") || strings.Contains(arch, "american") || strings.Contains(arch, "colonial"):
		return styleMix{timber: 0.85, brick: 0.15}
	default: // suburban mix
		return styleMix{timber: 0.6, brick: 0.35, stone: 0.05}
	}
}

func clamp01(x float64) float64 {
	if math.IsNaN(x) {
		return 0.5
	}
	return clamp(x, 0, 1)
}
