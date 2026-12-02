package structure

import (
	"math"

	"ultrareal/core/material"
)

// Impact model constants.
const (
	// flawSize is the characteristic surface flaw (m) used to turn fracture
	// toughness into a flaw-limited fracture stress σ = K_Ic / √(π a).
	flawSize = 0.001
	// contactTime is the assumed duration (s) of a hard impact; the impulse
	// J delivers a mean force J / contactTime.
	contactTime = 0.002
	// plateFactor: collapse load of a plate under a central point load is
	// ≈ 2π·m_p with m_p = σ·t²/4, i.e. ≈ 1.57·σ·t² (yield-line theory),
	// largely independent of the plate's span.
	plateFactor = math.Pi / 2
)

// CriticalImpulse returns the impulse (N·s) of a hard impact that destroys
// an intact element in one hit. The element is treated as a plate of its
// smallest dimension: the peak point load it can resist is ≈ 1.57·σ_f·t²,
// where σ_f is the bending strength limited by fracture toughness at a 1 mm
// flaw; ductile materials absorb more energy before breaking, by √ductility.
// Glass (≈ 2.7 N·s for 8 mm) breaks from a thrown stone; a 250 mm brick
// wall needs ~150 N·s (a car at walking pace); a timber stud wall several
// hundred.
func CriticalImpulse(e Element) float64 {
	p := material.MustGet(e.Material)
	sf := e.SectionFactor
	if sf <= 0 || sf > 1 {
		sf = 1
	}
	t := math.Min(e.Size[0], math.Min(e.Size[1], e.Size[2]))
	sigma := math.Min(p.FlexuralStrength, p.FractureToughness/math.Sqrt(math.Pi*flawSize))
	force := plateFactor * sigma * t * t * sf
	return force * contactTime * math.Sqrt(p.Ductility())
}

// ImpactDamage converts an impulse (N·s) on element i into damage (0..1+):
// damage = impulse / CriticalImpulse. Damage accumulates linearly.
func (m *Model) ImpactDamage(i int, impulse float64) float64 {
	if !(impulse > 0) {
		return 0
	}
	return impulse / CriticalImpulse(m.elems[i])
}

// Impact applies a hard impact of the given impulse to element i of s and
// reports whether it destroyed the element. Call Solve afterwards to
// propagate the consequences.
func (m *Model) Impact(s *State, i int, impulse float64) bool {
	return m.AddDamage(s, i, m.ImpactDamage(i, impulse))
}
