// Package structure approximates the structural integrity of buildings as a
// support graph. It is deliberately not a finite-element solver:
//
//   - every component is an Element (oriented box) with a structural Class;
//   - Links say which element rests on / hangs from which (supporter → supported);
//   - a Solve pass finds every element's load path to the ground, accumulates
//     the gravity load each element carries (own weight + everything it
//     supports, split between its supporters by contact area), compares the
//     resulting compression / bending / shear demand with the capacity of the
//     element's cross-section and material, and fails what is over capacity or
//     no longer supported, iterating to a fixed point so collapse propagates.
//
// One Solve iteration is O(elements + links); the number of iterations is the
// depth of the collapse cascade (usually a handful). Everything is
// deterministic: element and link order fully determine the result.
package structure

import (
	"errors"
	"fmt"
	"math"

	"ultrareal/core/material"
)

// Class is the structural role of an element.
type Class uint8

const (
	// Ground elements rest on the soil (foundations, slabs on grade).
	Ground Class = iota
	// Column elements carry load in compression: walls, piers, columns,
	// chimneys. Capacity = crushing strength × section, reduced for slenderness.
	Column
	// Beam elements carry load in bending and shear between their supports:
	// beams, lintels, floor/ceiling slabs, roofs, stairs.
	Beam
	// Payload elements are carried but never checked for capacity: glass,
	// doors, furniture, fixtures. They fail only by losing their support.
	Payload
)

// SpanDir restricts in which direction a Beam can span.
type SpanDir uint8

const (
	// TwoWay members span in whichever direction is cheaper (RC slabs, roofs on area supports).
	TwoWay SpanDir = iota
	// SpanX members span along their local X axis only (joists running along X).
	SpanX
	// SpanZ members span along their local Z axis only.
	SpanZ
)

// LinkKind says how a supported element is held by its supporter.
type LinkKind uint8

const (
	// Bearing: the supported element rests on the supporter. A bearing
	// support transmits vertical force but no moment, so a beam resting on a
	// single line of supports tips if its centre of mass is outside them.
	Bearing LinkKind = iota
	// Attached: fixed connection (nailed, bolted, set in a frame) that also
	// transmits moment, so a beam may cantilever from it.
	Attached
	// Brace: Supported holds Supporter upright (the ceiling over a stud
	// partition); it transmits no load and gives no support.
	Brace
)

// Element is one structural component in building-local coordinates (metres,
// Y up). Size is the full extent of the oriented box before Yaw.
type Element struct {
	Class    Class
	Material material.ID
	Center   [3]float64
	Yaw      float64 // radians about Y
	Size     [3]float64
	Mass     float64 // kg

	// SectionFactor is the fraction of the solid box section that is
	// structurally effective (stud walls ≈ 0.15, joist floors ≈ 0.2, solid
	// masonry 1). 0 means 1.
	SectionFactor float64
	// Depth is the structural depth used for bending/shear of Beams (e.g. the
	// rafter depth of a roof whose box is the whole roof volume). 0 means Size[1].
	Depth float64
	// Span restricts the bending direction of Beams (element-local axes).
	Span SpanDir
	// Braced marks an element without lateral stability of its own: a stud
	// partition held upright by the ceiling or floor over it (Brace link or
	// support), a door leaf or window frame hung on its jambs (Attached
	// supporters). It fails once none of those structural holders remains.
	Braced bool
	// Group, when non-zero, joins one-way Beams that are sections of one
	// member cut across its span (ceiling strips, roof sections along the
	// ridge): their deck and top plates tie them along the cuts, so a
	// section's support line counts wherever the group's combined bearing
	// on that line leaves no stretch longer than MaxBearingGap over the
	// section (a short hole is bridged as it was for the whole member) and
	// covers enough of the group's width. Each section carries its own load
	// and fails on its own: losing the walls under one part drops that part.
	Group int32
}

// Link says Supporter carries Supported.
type Link struct {
	Supporter, Supported int32
	Kind                 LinkKind
}

// Model is the immutable, precomputed structural graph of one building. It
// is safe for concurrent use; per-building mutable data lives in State.
type Model struct {
	elems   []Element
	links   []Link
	gravity float64

	aabb []box // building-local axis-aligned bounds of each element

	// CSR adjacency. down[i] = links where i is the supported element,
	// up[i] = links where i is the supporter.
	downStart, downIdx []int32
	upStart, upIdx     []int32

	contact []box // per link: contact patch (x0,z0,x1,z1 used), area in .y0 slot via helpers
	weight  []float64
	// carries[li]: the link transmits support. A Payload supporter (window
	// frame, door leaf, furniture) holds other payload but never a
	// structural element that happens to touch it.
	carries []bool
	// braces[i]: element i is Braced and has at least one structural
	// holder (see Element.Braced).
	braces []bool
	// spanX/spanZ: for Beams, the building-axis directions they may span in.
	spanX, spanZ []bool
	// group[i]: the elements of i's Group (i included, index order); nil
	// for ungrouped elements and for groups of one.
	group [][]int32
}

type box struct{ x0, y0, z0, x1, y1, z1 float64 }

// ErrInvalid is wrapped by NewModel validation errors.
var ErrInvalid = errors.New("structure: invalid model")

// NewModel validates elements and links and precomputes the adjacency and
// contact geometry. gravity is in m/s² (9.81 when 0).
func NewModel(elems []Element, links []Link, gravity float64) (*Model, error) {
	if gravity == 0 {
		gravity = 9.81
	}
	n := len(elems)
	m := &Model{
		elems:   append([]Element(nil), elems...),
		links:   append([]Link(nil), links...),
		gravity: gravity,
		aabb:    make([]box, n),
		spanX:   make([]bool, n),
		spanZ:   make([]bool, n),
	}
	for i, e := range m.elems {
		if _, ok := material.Get(e.Material); !ok {
			return nil, fmt.Errorf("%w: element %d has unknown material %d", ErrInvalid, i, e.Material)
		}
		if e.Class > Payload {
			return nil, fmt.Errorf("%w: element %d has unknown class %d", ErrInvalid, i, e.Class)
		}
		if !(e.Mass >= 0) || math.IsInf(e.Mass, 0) {
			return nil, fmt.Errorf("%w: element %d has invalid mass %v", ErrInvalid, i, e.Mass)
		}
		for k := range 3 {
			if !(e.Size[k] > 0) || math.IsInf(e.Size[k], 0) {
				return nil, fmt.Errorf("%w: element %d has invalid size %v", ErrInvalid, i, e.Size)
			}
		}
		m.aabb[i] = aabbOf(e)
		// Element-local span axes rotated into building axes: a yaw near ±90°
		// swaps X and Z.
		swap := math.Abs(math.Sin(e.Yaw)) > math.Sqrt2/2
		sx, sz := e.Span != SpanZ, e.Span != SpanX
		if swap {
			sx, sz = sz, sx
		}
		m.spanX[i], m.spanZ[i] = sx, sz
	}
	m.downStart = make([]int32, n+1)
	m.upStart = make([]int32, n+1)
	for li, l := range m.links {
		if l.Supporter < 0 || int(l.Supporter) >= n || l.Supported < 0 || int(l.Supported) >= n {
			return nil, fmt.Errorf("%w: link %d (%d->%d) out of range", ErrInvalid, li, l.Supporter, l.Supported)
		}
		if l.Supporter == l.Supported {
			return nil, fmt.Errorf("%w: link %d is a self-link", ErrInvalid, li)
		}
		if l.Kind > Brace {
			return nil, fmt.Errorf("%w: link %d has unknown kind %d", ErrInvalid, li, l.Kind)
		}
		m.downStart[l.Supported+1]++
		m.upStart[l.Supporter+1]++
	}
	for i := range n {
		m.downStart[i+1] += m.downStart[i]
		m.upStart[i+1] += m.upStart[i]
	}
	m.downIdx = make([]int32, len(m.links))
	m.upIdx = make([]int32, len(m.links))
	dfill := append([]int32(nil), m.downStart[:n]...)
	ufill := append([]int32(nil), m.upStart[:n]...)
	m.contact = make([]box, len(m.links))
	m.weight = make([]float64, len(m.links))
	m.carries = make([]bool, len(m.links))
	m.braces = make([]bool, n)
	for li, l := range m.links {
		m.carries[li] = l.Kind != Brace && (m.elems[l.Supporter].Class != Payload || m.elems[l.Supported].Class == Payload)
		if (m.carries[li] || l.Kind == Brace) && m.elems[l.Supporter].Braced && m.elems[l.Supported].Class != Payload {
			m.braces[l.Supporter] = true
		}
		if l.Kind == Attached && m.elems[l.Supported].Braced && m.elems[l.Supporter].Class != Payload {
			m.braces[l.Supported] = true
		}
		m.downIdx[dfill[l.Supported]] = int32(li)
		dfill[l.Supported]++
		m.upIdx[ufill[l.Supporter]] = int32(li)
		ufill[l.Supporter]++
		m.contact[li] = contactPatch(m.aabb[l.Supporter], m.aabb[l.Supported])
		c := m.contact[li]
		m.weight[li] = math.Max((c.x1-c.x0)*(c.z1-c.z0), 1e-4)
	}
	members := map[int32][]int32{}
	var ids []int32
	for i, e := range m.elems {
		if e.Group == 0 {
			continue
		}
		if e.Class != Beam || e.Span == TwoWay {
			return nil, fmt.Errorf("%w: element %d in group %d is not a one-way beam", ErrInvalid, i, e.Group)
		}
		if _, ok := members[e.Group]; !ok {
			ids = append(ids, e.Group)
		}
		members[e.Group] = append(members[e.Group], int32(i))
	}
	m.group = make([][]int32, n)
	for _, g := range ids { // first-seen order: deterministic
		if ms := members[g]; len(ms) > 1 {
			for _, i := range ms {
				m.group[i] = ms
			}
		}
	}
	return m, nil
}

// Len returns the number of elements.
func (m *Model) Len() int { return len(m.elems) }

// Element returns element i.
func (m *Model) Element(i int) Element { return m.elems[i] }

// Links returns a copy of the links.
func (m *Model) Links() []Link { return append([]Link(nil), m.links...) }

func aabbOf(e Element) box {
	c, s := math.Abs(math.Cos(e.Yaw)), math.Abs(math.Sin(e.Yaw))
	hx := (c*e.Size[0] + s*e.Size[2]) / 2
	hz := (s*e.Size[0] + c*e.Size[2]) / 2
	hy := e.Size[1] / 2
	return box{e.Center[0] - hx, e.Center[1] - hy, e.Center[2] - hz, e.Center[0] + hx, e.Center[1] + hy, e.Center[2] + hz}
}

// contactPatch is the horizontal overlap of the two boxes, grown by a small
// tolerance so that side-by-side contacts (a lintel between two piers) give a
// thin patch at the shared face instead of nothing.
func contactPatch(a, b box) box {
	const eps = 0.02
	x0, x1 := math.Max(a.x0-eps, b.x0), math.Min(a.x1+eps, b.x1)
	z0, z1 := math.Max(a.z0-eps, b.z0), math.Min(a.z1+eps, b.z1)
	if x1 < x0 { // no horizontal overlap at all: use the closest strip of b
		mid := (x0 + x1) / 2
		x0, x1 = mid, mid
	}
	if z1 < z0 {
		mid := (z0 + z1) / 2
		z0, z1 = mid, mid
	}
	return box{x0: x0, z0: z0, x1: x1, z1: z1}
}
