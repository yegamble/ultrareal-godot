package settle

import (
	"math"

	"ultrareal/core/material"
	"ultrareal/core/structure"
)

// ComponentKind is the wire enum of building components (docs/PROTOCOL.md).
type ComponentKind uint8

// Component kinds; values fixed by the protocol.
const (
	KindFoundation ComponentKind = iota
	KindWall
	KindColumn
	KindBeam
	KindFloorSlab
	KindRoofPanel
	KindWindowGlass
	KindDoor
	KindPartition
	KindStair
	KindFurnitureGeneric
	KindBed
	KindTable
	KindChair
	KindSofa
	KindRoofPitched
	KindCabinet
	KindFixture
	KindChimney
	KindFence
	KindWindowFrame
	KindElevatorCar
	KindRoofHip
)

// Component flags (wire bits).
const (
	FlagLoadBearing   uint8 = 1
	FlagInterior      uint8 = 2
	FlagOpeningParent uint8 = 4 // sits inside an opening of its parent (glass in a frame)
)

// Component is one physical part of a building: an oriented box in
// building-local coordinates (metres, Y up, origin at the ground-floor
// centre on the pad, local +Z facing the street).
type Component struct {
	Kind     ComponentKind `json:"kind"`
	Material material.ID   `json:"material"`
	Flags    uint8         `json:"flags"`
	Pos      [3]float64    `json:"pos"`  // centre
	Yaw      float64       `json:"yaw"`  // about local Y
	Size     [3]float64    `json:"size"` // full extents before yaw
	Mass     float64       `json:"mass"` // kg

	Storey int `json:"storey"`
	Room   int `json:"room"` // index into Building.Rooms, -1 if none

	// Structural metadata (not on the wire): see package structure.
	Class   structure.Class   `json:"-"`
	Span    structure.SpanDir `json:"-"`
	Section float64           `json:"-"` // effective fraction of the solid section
	Depth   float64           `json:"-"` // structural depth for bending, 0 = Size[1]
	// Part is the index of this component among the sections one ceiling
	// or roof is emitted in (gen_version 4); 0 for the first section and
	// for every component that is not sectioned. A component with Part 0
	// starts what gen_version 3 emitted as one component (LegacyIndex).
	Part int `json:"-"`
}

// Link is a structural support relation: component A carries component B.
type Link struct {
	A, B uint32
	Kind structure.LinkKind
}

// Min and Max return the axis-aligned bounds in building-local space.
func (c *Component) Min() [3]float64 {
	hx, hz := c.halfXZ()
	return [3]float64{c.Pos[0] - hx, c.Pos[1] - c.Size[1]/2, c.Pos[2] - hz}
}

// Max returns the upper bounds (see Min).
func (c *Component) Max() [3]float64 {
	hx, hz := c.halfXZ()
	return [3]float64{c.Pos[0] + hx, c.Pos[1] + c.Size[1]/2, c.Pos[2] + hz}
}

func (c *Component) halfXZ() (float64, float64) {
	co, si := math.Abs(math.Cos(c.Yaw)), math.Abs(math.Sin(c.Yaw))
	return (co*c.Size[0] + si*c.Size[2]) / 2, (si*c.Size[0] + co*c.Size[2]) / 2
}

// box returns an axis-aligned component spanning the given bounds, with mass
// = volume × density × fill.
func box(kind ComponentKind, mat material.ID, fill float64, x0, y0, z0, x1, y1, z1 float64) Component {
	c := Component{
		Kind: kind, Material: mat, Room: -1,
		Pos:  [3]float64{(x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2},
		Size: [3]float64{x1 - x0, y1 - y0, z1 - z0},
	}
	c.Mass = c.Size[0] * c.Size[1] * c.Size[2] * material.MustGet(mat).Density * fill
	return c
}

// isRoofShell reports whether c is a roof volume (as opposed to a solid
// gable wall prism, which is a Column).
func (c *Component) isRoofShell() bool {
	return c.Kind == KindRoofHip || (c.Kind == KindRoofPitched && c.Class == structure.Beam)
}

// overlapXZ returns the horizontal overlap area of two components' bounds.
func overlapXZ(a, b *Component) float64 {
	amin, amax, bmin, bmax := a.Min(), a.Max(), b.Min(), b.Max()
	dx := math.Min(amax[0], bmax[0]) - math.Max(amin[0], bmin[0])
	dz := math.Min(amax[2], bmax[2]) - math.Max(amin[2], bmin[2])
	if dx <= 0 || dz <= 0 {
		return 0
	}
	return dx * dz
}

// stackLinks adds a Bearing link a→b for every pair where b's bottom face
// lies on a's top face with a positive horizontal overlap. Only pairs with
// b ≥ from are considered (to link a new tail against everything).
func stackLinks(comps []Component, from int, links []Link) []Link {
	key := func(y float64) int64 { return int64(math.Round(y * 1000)) }
	bottoms := map[int64][]int{}
	for i := from; i < len(comps); i++ {
		if comps[i].Class == structure.Ground || comps[i].Kind == KindRoofPitched || comps[i].Kind == KindRoofHip {
			continue // roofs and gables bear on the walls below through explicit links
		}
		k := key(comps[i].Min()[1])
		bottoms[k] = append(bottoms[k], i)
	}
	for a := range comps {
		for _, b := range bottoms[key(comps[a].Max()[1])] {
			if a != b && overlapXZ(&comps[a], &comps[b]) > 1e-4 {
				links = append(links, Link{A: uint32(a), B: uint32(b), Kind: structure.Bearing})
			}
		}
	}
	return links
}
