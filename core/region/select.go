// Package region finds candidate settlement sites on unmodified terrain.
// Recipe 1 surveys one flat 4096 m square. Connected land is a coarse
// prerequisite for roads. Their width and grades still need checking.
package region

import (
	"cmp"
	"context"
	"fmt"
	"math"
	"slices"

	"ultrareal/core/seed"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// Role identifies a site's use. The values are part of site identity.
type Role uint8

// The three roles in each alternative, in order.
const (
	Coast  Role = 1
	Fields Role = 2
	Hills  Role = 3
)

// Site describes the sampled disc around a possible settlement centre.
type Site struct {
	ID                              world.EntityID
	Role                            Role
	XM, ZM, RadiusM                 int64
	HeightMM                        int64 // at the centre
	Dry, Total                      int64 // sample counts including the disc boundary
	SlopePermille, MoisturePermille int64 // means over dry samples
	SeaDistanceSquaredM             int64 // m², capped at 400²
	Penalty                         int64 // lower is better
}

// Alternative is a coast, field and hill triple with a combined penalty.
type Alternative struct {
	Sites   [3]Site
	Penalty int64
}

// Selection holds Count ranked alternatives, best first. All data belongs
// to the caller. No terrain, planner scratch space or cache is retained.
type Selection struct {
	RegionID     world.EntityID
	Count        int
	Alternatives [8]Alternative
}

// SelectionError identifies a failure category for errors.Is.
type SelectionError string

// Failures never return a partial selection.
const (
	ErrUnsupported SelectionError = "unsupported regional terrain"
	ErrInvalidGrid SelectionError = "invalid regional sample grid"
	ErrNoTriple    SelectionError = "no feasible settlement triple"
	ErrIDCollision SelectionError = "duplicate regional identity"
)

func (e SelectionError) Error() string { return string(e) }

// Select surveys the generator's natural ground. It is safe to call
// concurrently on the same generator. Cancellation can wait for an
// in-progress erosion calculation in the shared terrain cache.
func Select(ctx context.Context, g *terrain.Generator) (Selection, error) {
	if g == nil {
		return Selection{}, fmt.Errorf("region: %w: nil generator", ErrUnsupported)
	}
	cfg := g.Config()
	if cfg.SizeM != width || cfg.PlanetRadiusM != 0 {
		return Selection{}, fmt.Errorf("region: %w: size %g m, planet radius %g m", ErrUnsupported, cfg.SizeM, cfg.PlanetRadiusM)
	}
	if err := ctx.Err(); err != nil {
		return Selection{}, fmt.Errorf("region: before survey: %w", err)
	}
	rect := terrain.Rect{X0: -width / 2, Z0: -width / 2, Step: step, NX: side, NZ: side}
	samples, err := g.SampleRect(ctx, rect, make([]terrain.Sample, rect.Len()))
	if err != nil {
		return Selection{}, fmt.Errorf("region: sample terrain: %w", err)
	}
	sites, err := survey(ctx, g, samples)
	if err != nil {
		return Selection{}, fmt.Errorf("region: survey: %w", err)
	}
	return rank(ctx, cfg.Seed, sites)
}

func distance2(a, b Site) int64 {
	dx, dz := a.XM-b.XM, a.ZM-b.ZM
	return dx*dx + dz*dz
}

func metres(square int64) int64 {
	return int64(math.Round(math.Sqrt(float64(square))))
}

// thin reuses the candidate slice. A total order makes the greedy spatial
// filter independent of the order in which the candidates were found.
func thin(list []Site) []Site {
	slices.SortFunc(list, func(a, b Site) int {
		return cmp.Or(cmp.Compare(a.Penalty, b.Penalty), cmp.Compare(a.ZM, b.ZM), cmp.Compare(a.XM, b.XM))
	})
	kept := list[:0]
next:
	for _, s := range list {
		for _, other := range kept {
			if distance2(s, other) < 256*256 {
				continue next
			}
		}
		kept = append(kept, s)
		if len(kept) == 24 {
			break
		}
	}
	return kept
}

// rank takes ownership of lists. The survey visits each (role, x, z)
// once, so any duplicate ID here would alias distinct identities.
func rank(ctx context.Context, worldSeed uint64, lists [3][]Site) (Selection, error) {
	out := Selection{RegionID: seed.ID(worldSeed, seed.Regions, 1, 0, 0)}
	ids := map[world.EntityID]struct{}{out.RegionID: {}}
	for i, list := range lists {
		if err := ctx.Err(); err != nil {
			return Selection{}, fmt.Errorf("region: rank sites: %w", err)
		}
		for j := range list {
			s := &list[j]
			s.ID = seed.ID(worldSeed, seed.Settlements, 1, int64(out.RegionID), int64(s.Role), s.XM, s.ZM)
			if _, seen := ids[s.ID]; seen {
				return Selection{}, fmt.Errorf("region: %w: %d", ErrIDCollision, s.ID)
			}
			ids[s.ID] = struct{}{}
		}
		lists[i] = thin(list)
	}
	for _, coast := range lists[0] {
		for _, fields := range lists[1] {
			if err := ctx.Err(); err != nil {
				return Selection{}, fmt.Errorf("region: enumerate triples: %w", err)
			}
			for _, hills := range lists[2] {
				if alt, ok := triple(coast, fields, hills); ok {
					out.offer(alt)
				}
			}
		}
	}
	if out.Count == 0 {
		return Selection{}, fmt.Errorf("region: %w (%d coast, %d fields, %d hills after thinning)", ErrNoTriple, len(lists[0]), len(lists[1]), len(lists[2]))
	}
	return out, nil
}

func triple(coast, fields, hills Site) (Alternative, bool) {
	if hills.HeightMM-fields.HeightMM < 16000 {
		return Alternative{}, false
	}
	d := [3]int64{distance2(coast, fields), distance2(coast, hills), distance2(fields, hills)}
	slices.Sort(d[:])
	if d[0] < 768*768 || d[2] > 3072*3072 {
		return Alternative{}, false
	}
	cost := coast.Penalty + fields.Penalty + hills.Penalty + (metres(d[0])+metres(d[1]))/32
	return Alternative{Sites: [3]Site{coast, fields, hills}, Penalty: cost}, true
}

// Keep a fixed-size sorted prefix, never a list of all 24³ combinations.
func (s *Selection) offer(a Alternative) {
	i, _ := slices.BinarySearchFunc(s.Alternatives[:s.Count], a, func(l, r Alternative) int {
		return cmp.Or(cmp.Compare(l.Penalty, r.Penalty), cmp.Compare(l.Sites[0].ID, r.Sites[0].ID),
			cmp.Compare(l.Sites[1].ID, r.Sites[1].ID), cmp.Compare(l.Sites[2].ID, r.Sites[2].ID))
	})
	if i == len(s.Alternatives) {
		return
	}
	s.Count = min(s.Count+1, len(s.Alternatives))
	copy(s.Alternatives[i+1:s.Count], s.Alternatives[i:s.Count-1])
	s.Alternatives[i] = a
}
