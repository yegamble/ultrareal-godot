package world

import (
	"errors"
	"fmt"
	"math"
)

// Presets lists preset names in the same stable order as the game.
var Presets = []string{
	"small", "forest", "village", "town", "suburb", "small_city",
	"metropolis", "region", "continent", "planet", "custom", "highland_crossing",
}

// CrossingSizeM is the extent of the valley and its two watersheds.
const CrossingSizeM = 8192

// IsCrossing reports whether regional terrain and districts are enabled.
func (c Config) IsCrossing() bool {
	return c.Preset == "highland_crossing" && c.SizeM == CrossingSizeM
}

// EarthRadiusM is the planet radius used by the "planet" preset.
const EarthRadiusM = 6_371_000.0

// StandardGravity is the default gravitational acceleration in m/s^2.
const StandardGravity = 9.80665

// MaxActiveNPCsLimit is the largest accepted Config.MaxActiveNPCs.
const MaxActiveNPCsLimit = 4096

// DefaultConfig returns a complete, valid configuration for a preset.
// Unknown preset names yield the "custom" defaults (a 2 km mixed world) with
// Preset set to "custom". The result always carries the current GenVersion.
func DefaultConfig(preset string, seed uint64) Config {
	c := Config{
		Seed:                  seed,
		GenVersion:            GenVersion,
		Preset:                preset,
		Gravity:               StandardGravity,
		PopulationDensity:     0.3,
		UrbanDensity:          0.3,
		BuildingDensity:       0.3,
		WaterCoverage:         0.15,
		TerrainElevation:      0.4,
		Climate:               0.5,
		GeologicalAge:         0.5,
		VegetationDensity:     0.5,
		InfrastructureDensity: 0.3,
		ConnectedRooms:        true,
		ArchStyle:             "contemporary",
		TechEra:               "modern",
		EnvComplexity:         2,
		PhysicsComplexity:     2,
		DestructionFidelity:   2,
		Persistence:           PersistPersistent,
	}
	switch preset {
	case "small":
		// A plot-sized sandbox: one house, a garden, a bit of slope.
		c.SizeM = 128
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.1, 0.1, 0.2
		c.WaterCoverage, c.TerrainElevation = 0.0, 0.15
		c.InfrastructureDensity = 0.1
	case "forest":
		c.SizeM = 2000
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.0, 0.0, 0.0
		c.WaterCoverage, c.TerrainElevation, c.GeologicalAge = 0.08, 0.5, 0.6
		c.VegetationDensity, c.InfrastructureDensity = 0.95, 0.05
	case "village":
		c.SizeM = 800
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.15, 0.1, 0.2
		c.WaterCoverage, c.TerrainElevation = 0.1, 0.35
		c.VegetationDensity, c.InfrastructureDensity = 0.7, 0.2
		c.ArchStyle = "vernacular"
	case "town":
		c.SizeM = 2000
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.35, 0.35, 0.4
		c.WaterCoverage, c.TerrainElevation = 0.12, 0.3
		c.VegetationDensity, c.InfrastructureDensity = 0.5, 0.45
	case "suburb":
		c.SizeM = 1000
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.45, 0.35, 0.55
		c.WaterCoverage, c.TerrainElevation = 0.05, 0.2
		c.VegetationDensity, c.InfrastructureDensity = 0.55, 0.6
	case "small_city":
		c.SizeM = 4000
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.6, 0.6, 0.65
		c.WaterCoverage, c.TerrainElevation = 0.12, 0.25
		c.VegetationDensity, c.InfrastructureDensity = 0.35, 0.7
	case "metropolis":
		c.SizeM = 16000
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.9, 0.9, 0.85
		c.WaterCoverage, c.TerrainElevation = 0.2, 0.2
		c.VegetationDensity, c.InfrastructureDensity = 0.2, 0.95
		c.EnvComplexity = 1
	case "region":
		c.SizeM = 32000
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.2, 0.15, 0.2
		c.WaterCoverage, c.TerrainElevation, c.GeologicalAge = 0.18, 0.6, 0.5
		c.VegetationDensity, c.InfrastructureDensity = 0.6, 0.25
		c.EnvComplexity, c.PhysicsComplexity, c.DestructionFidelity = 1, 1, 1
	case "continent":
		// Unbounded flat-local world; planet curvature arrives with the
		// cube-sphere phase.
		c.SizeM = 0
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.1, 0.1, 0.1
		c.WaterCoverage, c.TerrainElevation, c.GeologicalAge = 0.35, 0.7, 0.5
		c.VegetationDensity, c.InfrastructureDensity = 0.55, 0.15
		c.EnvComplexity, c.PhysicsComplexity, c.DestructionFidelity = 1, 1, 1
		c.Persistence = PersistSeedOnly
	case "planet":
		c.SizeM = 0
		c.PlanetRadiusM = EarthRadiusM
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.05, 0.05, 0.05
		c.WaterCoverage, c.TerrainElevation, c.GeologicalAge = 0.7, 0.7, 0.5
		c.VegetationDensity, c.InfrastructureDensity = 0.5, 0.1
		c.EnvComplexity, c.PhysicsComplexity, c.DestructionFidelity = 1, 1, 0
		c.Persistence = PersistSeedOnly
	case "custom":
		c.SizeM = 2000
	case "highland_crossing":
		c.SizeM = CrossingSizeM
		c.PopulationDensity, c.UrbanDensity, c.BuildingDensity = 0.55, 0.5, 0.65
		c.WaterCoverage, c.TerrainElevation, c.GeologicalAge = 0, 0.65, 0.45
		c.Climate, c.VegetationDensity, c.InfrastructureDensity = 0.55, 0.75, 0.7
	default:
		c.Preset = "custom"
		c.SizeM = 2000
	}
	return c
}

// Validate reports the first problem that makes c unusable for generation.
// It does not modify c; see Normalized for clamping knobs into range.
func (c Config) Validate() error {
	var errs []error
	if c.GenVersion != GenVersion {
		errs = append(errs, fmt.Errorf("gen_version %d not supported (core generates version %d)", c.GenVersion, GenVersion))
	}
	finite := func(name string, v float64) {
		if math.IsNaN(v) || math.IsInf(v, 0) {
			errs = append(errs, fmt.Errorf("%s must be finite", name))
		}
	}
	finite("size_m", c.SizeM)
	finite("planet_radius_m", c.PlanetRadiusM)
	finite("gravity", c.Gravity)
	if c.SizeM < 0 {
		errs = append(errs, errors.New("size_m must be >= 0"))
	}
	if c.SizeM > 0 && c.SizeM < ChunkSizeM {
		errs = append(errs, fmt.Errorf("size_m must be 0 (unbounded) or >= %g", ChunkSizeM))
	}
	if c.PlanetRadiusM < 0 {
		errs = append(errs, errors.New("planet_radius_m must be >= 0"))
	}
	if c.Gravity < 0 {
		errs = append(errs, errors.New("gravity must be >= 0"))
	}
	for _, k := range c.knobs() {
		finite(k.name, *k.v)
		if *k.v < 0 || *k.v > 1 {
			errs = append(errs, fmt.Errorf("%s must be in [0,1], got %g", k.name, *k.v))
		}
	}
	for _, f := range []struct {
		name string
		v    int
	}{{"env_complexity", c.EnvComplexity}, {"physics_complexity", c.PhysicsComplexity}, {"destruction_fidelity", c.DestructionFidelity}} {
		if f.v < 0 || f.v > 4 {
			errs = append(errs, fmt.Errorf("%s must be in [0,4], got %d", f.name, f.v))
		}
	}
	if c.MaxActiveNPCs < 0 || c.MaxActiveNPCs > MaxActiveNPCsLimit {
		errs = append(errs, fmt.Errorf("max_active_npcs must be in [0,%d], got %d", MaxActiveNPCsLimit, c.MaxActiveNPCs))
	}
	if c.Persistence > PersistHistorical {
		errs = append(errs, fmt.Errorf("persistence %d unknown", c.Persistence))
	}
	return errors.Join(errs...)
}

type knob struct {
	name string
	v    *float64
}

func (c *Config) knobs() []knob {
	return []knob{
		{"population_density", &c.PopulationDensity},
		{"urban_density", &c.UrbanDensity},
		{"building_density", &c.BuildingDensity},
		{"water_coverage", &c.WaterCoverage},
		{"terrain_elevation", &c.TerrainElevation},
		{"climate", &c.Climate},
		{"geological_age", &c.GeologicalAge},
		{"vegetation_density", &c.VegetationDensity},
		{"infrastructure_density", &c.InfrastructureDensity},
	}
}

// Normalized returns a copy of c with the 0..1 knobs and fidelity levels
// clamped into range and NaNs replaced by the preset default. It never
// changes Seed, Preset, SizeM or GenVersion.
func (c Config) Normalized() Config {
	def := DefaultConfig(c.Preset, c.Seed)
	dk := def.knobs()
	for i, k := range c.knobs() {
		switch {
		case math.IsNaN(*k.v):
			*k.v = *dk[i].v
		case *k.v < 0:
			*k.v = 0
		case *k.v > 1:
			*k.v = 1
		}
	}
	clampI := func(v *int) { *v = max(0, min(4, *v)) }
	clampI(&c.EnvComplexity)
	clampI(&c.PhysicsComplexity)
	clampI(&c.DestructionFidelity)
	if c.Gravity <= 0 || math.IsNaN(c.Gravity) || math.IsInf(c.Gravity, 0) {
		c.Gravity = StandardGravity
	}
	return c
}

// InBounds reports whether chunk c intersects the playable square of a
// world of side sizeM centred on the origin. sizeM == 0 means unbounded.
func (c ChunkCoord) InBounds(sizeM float64) bool {
	if sizeM <= 0 {
		return true
	}
	half := sizeM / 2
	x0, z0 := c.Origin()
	return x0 < half && x0+ChunkSizeM > -half && z0 < half && z0+ChunkSizeM > -half
}
