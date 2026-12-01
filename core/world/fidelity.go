package world

import "fmt"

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
	return out
}
