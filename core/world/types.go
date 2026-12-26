// Package world holds the shared, Godot-independent vocabulary of the
// simulation core: generation config, chunk coordinates and entity ids.
// Every other core package may import it; it imports nothing but stdlib.
package world

import "math"

// GenVersion identifies the generation algorithms. Bump it whenever a change
// would alter the content produced for an existing (seed, config) pair; saves
// record the version they were created with.
//
// History: 1 = first wave; 2 = settlement planner randomness moved from its
// stand-in PRNG to core/seed (different streams, so different settlements),
// plus planner robustness fixes (spine heading retries, junction-safe
// cul-de-sac trimming, span-sized floor joists); 3 = water surfaces: small
// enclosed basins below sea level are no longer sea (they fill to their
// spill level like other depressions), and the wet bit / IsWater follow the
// per-sample water surface (shallow lake fringes and river margins are wet);
// Config.ArchStyle selects one of eight house profiles (wall systems, roof
// form and pitch, storeys, garages; rafters deepened above the version 2
// pitch range); 4 = the top ceiling of every house block and its gable roof
// are emitted in sections of about 3.2 m (ceiling strips across the
// joists, roof prisms along the ridge) so they fail progressively; every
// other component and all randomness are unchanged, so component indices
// of version 3 map onto version 4 (settle.Building.LegacyStarts).
const GenVersion uint32 = 4

// ChunkSizeM is the edge length of a streaming chunk in meters.
// One world unit is one meter; Y is up.
const ChunkSizeM = 64.0

// ChunkCoord addresses a chunk on the horizontal integer grid.
// Chunk (X,Z) covers world x in [X*64, (X+1)*64) and z in [Z*64, (Z+1)*64).
type ChunkCoord struct{ X, Z int32 }

// ChunkOf returns the chunk containing world position (x, z).
func ChunkOf(x, z float64) ChunkCoord {
	return ChunkCoord{int32(math.Floor(x / ChunkSizeM)), int32(math.Floor(z / ChunkSizeM))}
}

// Origin returns the world position of the chunk's minimum corner.
func (c ChunkCoord) Origin() (x, z float64) {
	return float64(c.X) * ChunkSizeM, float64(c.Z) * ChunkSizeM
}

// EntityID is a persistent deterministic identifier of a generated or
// player-created entity. Generated ids are derived from the world seed (see
// package seed); ids of runtime-created entities have the top bit set.
type EntityID uint64

// RuntimeIDBit marks ids allocated at runtime rather than derived from the seed.
const RuntimeIDBit EntityID = 1 << 63

// PersistenceMode selects how much of the running world is saved.
type PersistenceMode uint8

const (
	PersistDisabled   PersistenceMode = iota // nothing written, in-memory store
	PersistSeedOnly                          // config + seed only
	PersistPersistent                        // sparse deltas relative to generation
	PersistHistorical                        // deltas + timestamped events and snapshots
)

// Config is the complete input of world generation. Together with GenVersion
// it fully determines the original (unmodified) world. It crosses the
// integration boundary as JSON; Seed is a decimal string there because JSON
// numbers cannot carry 64 bits.
type Config struct {
	Seed       uint64 `json:"seed,string"`
	GenVersion uint32 `json:"gen_version"`
	Preset     string `json:"preset"` // see Presets

	SizeM         float64 `json:"size_m"`          // side of the square playable area centered on the origin; 0 = unbounded
	PlanetRadiusM float64 `json:"planet_radius_m"` // 0 = flat local world
	Gravity       float64 `json:"gravity"`         // m/s^2

	// Normalized 0..1 knobs.
	PopulationDensity     float64 `json:"population_density"`
	UrbanDensity          float64 `json:"urban_density"`
	BuildingDensity       float64 `json:"building_density"`
	WaterCoverage         float64 `json:"water_coverage"`
	TerrainElevation      float64 `json:"terrain_elevation"`
	Climate               float64 `json:"climate"` // 0 polar .. 1 tropical
	GeologicalAge         float64 `json:"geological_age"`
	VegetationDensity     float64 `json:"vegetation_density"`
	InfrastructureDensity float64 `json:"infrastructure_density"`

	// ConnectedRooms opts into varied entrances and kitchen circulation.
	// Old saves omit this field and keep their original component indices.
	ConnectedRooms bool   `json:"connected_rooms,omitempty"`
	ArchStyle      string `json:"arch_style"`
	TechEra        string `json:"tech_era"`

	// Fidelity levels 0 (low) .. 4 (experimental).
	EnvComplexity       int `json:"env_complexity"`
	PhysicsComplexity   int `json:"physics_complexity"`
	DestructionFidelity int `json:"destruction_fidelity"`

	Persistence PersistenceMode `json:"persistence"`

	// MaxActiveNPCs bounds the people simulated individually near the
	// viewer (NpcBatch size); 0 selects the core's default for the preset.
	MaxActiveNPCs int `json:"max_active_npcs,omitempty"`
}
