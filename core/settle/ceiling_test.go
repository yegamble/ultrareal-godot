package settle

import (
	"math"
	"testing"
)

// TestCeilingsCloseAgainstTheWalls pins the geometry the client's ceiling
// finish relies on (docs/reports/ceiling-gaps.md): every floor / ceiling
// slab lies inside one mass's footprint (no slab underside is ever outdoors),
// and the top ceiling sections of every mass tile its whole footprint, out
// to the outer faces of its walls, directly on the wall tops with the roof on
// top of them, so no gap is left where a ceiling meets a wall.
func TestCeilingsCloseAgainstTheWalls(t *testing.T) {
	const eps = 1e-6
	for _, b := range allBuildings(t) {
		for i := range b.Components {
			c := &b.Components[i]
			if c.Kind != KindFloorSlab {
				continue
			}
			lo, hi := c.Min(), c.Max()
			inside := false
			for _, m := range b.Masses {
				if lo[0] >= m.X0-eps && hi[0] <= m.X1+eps && lo[2] >= m.Z0-eps && hi[2] <= m.Z1+eps {
					inside = true
					break
				}
			}
			if !inside {
				t.Errorf("building %x slab %d [%v..%v] not inside a mass", uint64(b.ID), i, lo, hi)
			}
		}
		for mi, m := range b.Masses {
			top := m.Floors - 1
			cy0 := floorY(top) + wallH
			area := 0.0
			x0, z0, x1, z1 := math.Inf(1), math.Inf(1), math.Inf(-1), math.Inf(-1)
			for i := range b.Components {
				c := &b.Components[i]
				if c.Kind != KindFloorSlab || c.Storey != top {
					continue
				}
				lo, hi := c.Min(), c.Max()
				if math.Abs(lo[1]-cy0) > eps || lo[0] < m.X0-eps || hi[0] > m.X1+eps || lo[2] < m.Z0-eps || hi[2] > m.Z1+eps {
					continue // another mass's ceiling, or a floor slab
				}
				if math.Abs(hi[1]-(cy0+ceilT)) > eps {
					t.Errorf("building %x mass %d: ceiling %d is %.3f..%.3f, want %.3f..%.3f", uint64(b.ID), mi, i, lo[1], hi[1], cy0, cy0+ceilT)
				}
				area += (hi[0] - lo[0]) * (hi[2] - lo[2])
				x0, z0 = math.Min(x0, lo[0]), math.Min(z0, lo[2])
				x1, z1 = math.Max(x1, hi[0]), math.Max(z1, hi[2])
			}
			want := (m.X1 - m.X0) * (m.Z1 - m.Z0)
			if math.Abs(area-want) > 1e-4 || math.Abs(x0-m.X0) > eps || math.Abs(x1-m.X1) > eps || math.Abs(z0-m.Z0) > eps || math.Abs(z1-m.Z1) > eps {
				t.Errorf("building %x mass %d: top ceiling covers %.4f m² of %.4f, bounds [%.3f %.3f]-[%.3f %.3f] vs mass [%.3f %.3f]-[%.3f %.3f]",
					uint64(b.ID), mi, area, want, x0, z0, x1, z1, m.X0, m.Z0, m.X1, m.Z1)
			}
			// the roof (or its sections) sits on the ceiling's top
			for i := range b.Components {
				c := &b.Components[i]
				if (c.Kind == KindRoofPitched || c.Kind == KindRoofHip) && c.Storey == top && c.Material != b.style.ext {
					if p := c.Pos; m.contains(p[0], p[2]) && math.Abs(c.Min()[1]-(cy0+ceilT)) > 1e-4 {
						t.Errorf("building %x mass %d: roof %d bottom %.3f, ceiling top %.3f", uint64(b.ID), mi, i, c.Min()[1], cy0+ceilT)
					}
				}
			}
		}
	}
}
