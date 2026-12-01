package world

import "testing"

// TestFidelityLevelsDistinctAndMonotone: every physics and destruction
// level maps to a different description, and budgets never shrink with a
// higher level.
func TestFidelityLevelsDistinctAndMonotone(t *testing.T) {
	var prev Fidelity
	seenP, seenD := map[PhysicsFidelity]bool{}, map[DestructionFidelity]bool{}
	for lv := 0; lv <= 4; lv++ {
		c := DefaultConfig("custom", 1)
		c.PhysicsComplexity, c.DestructionFidelity, c.EnvComplexity = lv, lv, lv
		f := c.Fidelity()
		if f.Physics.Level != lv || f.Destruction.Level != lv || f.Environment.Level != lv {
			t.Fatalf("level %d: %+v", lv, f)
		}
		if seenP[f.Physics] || seenD[f.Destruction] {
			t.Fatalf("level %d repeats a description: %+v", lv, f)
		}
		seenP[f.Physics], seenD[f.Destruction] = true, true
		if lv > 0 && (f.Physics.MaxActiveBodies < prev.Physics.MaxActiveBodies || f.Physics.TickHz < prev.Physics.TickHz ||
			f.Destruction.FragmentsPerComponent < prev.Destruction.FragmentsPerComponent ||
			f.Destruction.FragmentLifetimeS < prev.Destruction.FragmentLifetimeS) {
			t.Fatalf("level %d lowers a budget: %+v after %+v", lv, f, prev)
		}
		prev = f
	}
	c := DefaultConfig("custom", 1)
	c.DestructionFidelity = 0
	if f := c.Fidelity(); f.Destruction.DebrisBodies || f.Destruction.FragmentsPerComponent != 0 {
		t.Fatalf("destruction level 0 still simulates debris: %+v", f.Destruction)
	}
	c.PhysicsComplexity = 99 // out of range: clamped
	if f := c.Fidelity(); f.Physics.Level != 4 {
		t.Fatalf("clamp: %+v", f.Physics)
	}
}

// TestUnsupportedFlagsPlanet: planet radius and the planet preset are
// flagged, ordinary worlds list nothing.
func TestUnsupportedFlagsPlanet(t *testing.T) {
	if u := DefaultConfig("suburb", 1).Unsupported(); u == nil || len(u) != 0 {
		t.Fatalf("suburb: %+v", u)
	}
	u := DefaultConfig("planet", 1).Unsupported()
	if len(u) != 2 || u[0].Field != "planet_radius_m" || u[1].Field != "preset" || u[0].Reason == "" {
		t.Fatalf("planet: %+v", u)
	}
	c := DefaultConfig("custom", 1)
	c.PlanetRadiusM = 1000
	if u := c.Unsupported(); len(u) != 1 || u[0].Value != "1000" {
		t.Fatalf("custom radius: %+v", u)
	}
}
