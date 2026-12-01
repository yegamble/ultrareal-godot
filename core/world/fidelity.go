package world

import (
	"fmt"
	"strings"
)

// Fidelity is what the fidelity levels of a Config mean for the client's
// local simulation. The core sends it in WorldInfo.info_json "fidelity";
// the client sizes its Jolt simulation and destruction effects by it (the
// core never simulates rigid bodies itself). EnvComplexity acts in the
// core (core/env weather tiers) and is echoed here for completeness.
type Fidelity struct {
	Physics     PhysicsFidelity     `json:"physics"`
	Destruction DestructionFidelity `json:"destruction"`
	Environment EnvFidelity         `json:"environment"`
}

// PhysicsFidelity is derived from Config.PhysicsComplexity.
type PhysicsFidelity struct {
	Level           int  `json:"level"`
	TickHz          int  `json:"tick_hz"`           // physics ticks per second
	MaxActiveBodies int  `json:"max_active_bodies"` // simultaneously simulated (awake) debris and fragment bodies
	CCDDebris       bool `json:"ccd_debris"`        // continuous collision detection for fast debris
}

// DestructionFidelity is derived from Config.DestructionFidelity.
type DestructionFidelity struct {
	Level                 int     `json:"level"`
	DebrisBodies          bool    `json:"debris_bodies"`           // detached components become rigid bodies (false: they vanish)
	FragmentsPerComponent int     `json:"fragments_per_component"` // pieces a destroyed component breaks into (0: it vanishes)
	FragmentLifetimeS     float64 `json:"fragment_lifetime_s"`     // fragments are removed this long after resting
	DamagedVisuals        bool    `json:"damaged_visuals"`         // render damaged (state 1) components differently
}

// EnvFidelity is derived from Config.EnvComplexity (core/env tiers).
type EnvFidelity struct {
	Level int    `json:"level"`
	Model string `json:"model"` // "calm", "synoptic", "full", "full_fine_gusts"
}

// Fidelity returns the fidelity description of c (levels clamped to 0..4).
func (c Config) Fidelity() Fidelity {
	lv := func(v int) int { return max(0, min(4, v)) }
	p, d, e := lv(c.PhysicsComplexity), lv(c.DestructionFidelity), lv(c.EnvComplexity)
	return Fidelity{
		Physics: PhysicsFidelity{Level: p, TickHz: [5]int{30, 60, 60, 120, 120}[p],
			MaxActiveBodies: [5]int{32, 64, 128, 256, 512}[p], CCDDebris: p >= 2},
		Destruction: DestructionFidelity{Level: d, DebrisBodies: d >= 1,
			FragmentsPerComponent: [5]int{0, 2, 4, 8, 16}[d], FragmentLifetimeS: [5]float64{0, 4, 8, 15, 30}[d],
			DamagedVisuals: d >= 1},
		Environment: EnvFidelity{Level: e, Model: [5]string{"calm", "synoptic", "full", "full_fine_gusts", "full_fine_gusts"}[e]},
	}
}

// Unsupported is a configuration value the core accepts but does not
// implement (WorldInfo.info_json "unsupported").
type Unsupported struct {
	Field  string `json:"field"`
	Value  string `json:"value"`
	Reason string `json:"reason"`
}

// Unsupported lists the values of c that have no effect yet, so a client
// can say so instead of pretending. Never nil.
func (c Config) Unsupported() []Unsupported {
	out := []Unsupported{}
	if c.PlanetRadiusM > 0 {
		out = append(out, Unsupported{Field: "planet_radius_m", Value: fmt.Sprint(c.PlanetRadiusM),
			Reason: "no planet curvature (cube-sphere) yet: the world is flat and unbounded; the radius is ignored"})
	}
	if c.Preset == "planet" {
		out = append(out, Unsupported{Field: "preset", Value: "planet",
			Reason: "the planet preset is a flat unbounded world with planet-scale knobs; no curvature, no global climate bands"})
	}
	if base, ok := TechEraBase(c.TechEra); !ok {
		out = append(out, Unsupported{Field: "tech_era", Value: c.TechEra,
			Reason: fmt.Sprintf("no content specific to this era yet: generated exactly like tech_era %q (%s)", base, techEraEffect(base))})
	}
	return out
}

// TechEras are the tech_era values with their own generated content
// (core/settle): "modern" (overhead utility poles), "contemporary" (buried
// utilities, no poles) and "medieval" (medieval_rustic houses whatever the
// arch_style; utility poles as modern).
var TechEras = []string{"modern", "contemporary", "medieval"}

// TechEraBase returns the supported era whose content tech_era era
// generates, and whether era is that value itself (case-insensitive). It
// mirrors the keyword rules of core/settle (params.go): "medieval" selects
// medieval houses, "future" or "contemporary" removes the utility poles
// (settle.TestTechEraContent ties both together). Values matching none of
// them generate like "modern".
func TechEraBase(era string) (base string, exact bool) {
	e := strings.ToLower(era)
	medieval := strings.Contains(e, "medieval")
	buried := strings.Contains(e, "future") || strings.Contains(e, "contemporary")
	switch {
	case medieval && !buried:
		base = "medieval"
	case buried && !medieval:
		base = "contemporary"
	case !medieval && !buried:
		base = "modern"
	default: // medieval houses with buried utilities: no supported value says that
		return "medieval", false
	}
	return base, e == base
}

func techEraEffect(base string) string {
	switch base {
	case "contemporary":
		return "buried utilities, no utility poles"
	case "medieval":
		return "medieval_rustic houses, overhead utility poles"
	}
	return "overhead utility poles, houses from arch_style"
}
