package sim

import "ultrareal/core/world"

// editOffset returns the summed height of the terrain edits at (x, z): the
// difference between the edited and the generated (graded) ground there,
// summed in the same order as GenerateTile, so it matches the TERRAIN
// samples bit-exactly. The chunk containing (x, z) lists every edit that
// can reach it. Safe for concurrent use; allocation-free.
func (w *worldState) editOffset(x, z float64) float64 {
	c := world.ChunkOf(x, z)
	w.mu.RLock()
	defer w.mu.RUnlock()
	d, ok := w.deltas[c]
	if !ok {
		return 0
	}
	sum := 0.0
	for e := range d.edits {
		sum += d.edits[e].At(x, z)
	}
	return sum
}
