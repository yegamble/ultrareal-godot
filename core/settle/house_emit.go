package settle

import (
	"math"
	"slices"

	"ultrareal/core/material"
	"ultrareal/core/structure"
)

// emitter accumulates components and explicit links.
type emitter struct {
	comps []Component
	links []Link
}

func (e *emitter) add(c Component) int {
	e.comps = append(e.comps, c)
	return len(e.comps) - 1
}

func (e *emitter) link(a, b int, k structure.LinkKind) {
	if a >= 0 && b >= 0 {
		e.links = append(e.links, Link{A: uint32(a), B: uint32(b), Kind: k})
	}
}

// wallBox returns a wall piece box for wall w spanning [u0,u1] along it and
// [y0,y1] vertically.
func wallBox(w *wallLine, kind ComponentKind, mat material.ID, fill, u0, u1, y0, y1 float64) Component {
	if w.axis == 0 {
		return box(kind, mat, fill, u0, y0, w.c0, u1, y1, w.c1)
	}
	return box(kind, mat, fill, w.c0, y0, u0, w.c1, y1, u1)
}

// planeBox returns a thin box in the plane of wall w (centred in its
// thickness) of the given thickness.
func planeBox(w *wallLine, kind ComponentKind, mat material.ID, fill, u0, u1, y0, y1, t float64) Component {
	m := w.mid()
	if w.axis == 0 {
		return box(kind, mat, fill, u0, y0, m-t/2, u1, y1, m+t/2)
	}
	return box(kind, mat, fill, m-t/2, y0, u0, m+t/2, y1, u1)
}

// wallMaterial returns material, fill, section factor, component kind and
// flags for a wall line.
func (b *Building) wallMaterial(w *wallLine) (material.ID, float64, float64, ComponentKind, uint8) {
	st := b.style
	switch w.kind {
	case wallExterior:
		return st.ext, st.fillExt, st.sfExt, KindWall, FlagLoadBearing
	case wallBearing:
		return st.bearing, st.fillBear, st.sfBear, KindWall, FlagLoadBearing
	default:
		return material.GypsumBoard, 0.4, 0.3, KindPartition, FlagInterior
	}
}

// emitWall splits wall w around its openings into piers (full height),
// sills (below windows) and lintels (above openings, spanning between the
// piers), adds window frames with glass and — if leaves — door leaves, and
// records door jamb piers in doorPiers.
func (b *Building) emitWall(e *emitter, w *wallLine, leaves func(d Door) bool, doorPiers [][2]int, tail bool) {
	mat, fill, sf, kind, flags := b.wallMaterial(w)
	y0 := floorY(w.storey)
	y1 := y0 + wallH
	ops := slices.Clone(w.open)
	slices.SortFunc(ops, func(p, q opening) int {
		switch {
		case p.a < q.a:
			return -1
		case p.a > q.a:
			return 1
		}
		return 0
	})
	piece := func(u0, u1, v0, v1 float64, cls structure.Class) int {
		c := wallBox(w, kind, mat, fill, u0, u1, v0, v1)
		c.Flags, c.Class, c.Section, c.Storey = flags, cls, sf, w.storey
		if cls == structure.Beam {
			// Lintels: precast reinforced concrete in masonry, a solid
			// built-up timber header in frame walls.
			switch mat {
			case material.ReinforcedConcrete:
				// Steel box lintels carry the floor edge over window bays.
				c = wallBox(w, KindBeam, material.Steel, .09, u0, u1, v0, v1)
				c.Flags, c.Class, c.Section, c.Storey = flags, cls, .09, w.storey
			case material.BrickMasonry, material.Stone:
				c = wallBox(w, KindBeam, material.ReinforcedConcrete, 1, u0, u1, v0, v1)
				c.Flags, c.Class, c.Section, c.Storey = flags, cls, 1, w.storey
			case material.Timber:
				c.Section = 0.5
			}
			c.Span = structure.SpanX
			if w.axis == 1 {
				c.Span = structure.SpanZ
			}
		}
		return e.add(c)
	}
	type pending struct {
		op            opening
		left, lintel  int
		frame, filler int
	}
	var pend []pending
	cur := w.a
	lastPier := -1
	for _, op := range ops {
		if op.a-cur > 0.005 {
			lastPier = piece(cur, op.a, y0, y1, structure.Column)
		}
		p := pending{op: op, left: lastPier, lintel: -1, frame: -1, filler: -1}
		if op.v0 > 0.005 {
			piece(op.a, op.b, y0, y0+op.v0, structure.Column)
		}
		if wallH-op.v1 > 0.005 {
			p.lintel = piece(op.a, op.b, y0+op.v1, y1, structure.Beam)
		}
		pend = append(pend, p)
		cur = op.b
		lastPier = -1
	}
	if w.b-cur > 0.005 || len(ops) == 0 {
		piece(cur, w.b, y0, y1, structure.Column)
	}
	// Right jamb of each opening = the piece that starts at op.b at floor level.
	rightOf := func(u float64) int {
		for i := len(e.comps) - 1; i >= 0; i-- {
			c := &e.comps[i]
			mn := c.Min()
			along := mn[0]
			if w.axis == 1 {
				along = mn[2]
			}
			if c.Kind == kind && math.Abs(along-u) < 1e-6 && math.Abs(mn[1]-y0) < 1e-6 && c.Size[1] > wallH-0.01 {
				return i
			}
		}
		return -1
	}
	for _, p := range pend {
		right := rightOf(p.op.b)
		e.link(p.left, p.lintel, structure.Bearing)
		e.link(right, p.lintel, structure.Bearing)
		if p.op.window >= 0 {
			f := planeBox(w, KindWindowFrame, material.Timber, 0.25, p.op.a, p.op.b, y0+p.op.v0, y0+p.op.v1, 0.1)
			f.Class, f.Storey = structure.Payload, w.storey
			if tail {
				f.Flags |= FlagInterior
			}
			fi := e.add(f)
			g := planeBox(w, KindWindowGlass, material.Glass, 1, p.op.a+0.05, p.op.b-0.05, y0+p.op.v0+0.05, y0+p.op.v1-0.05, 0.008)
			g.Class, g.Flags, g.Storey = structure.Payload, FlagOpeningParent, w.storey
			if tail {
				g.Flags |= FlagInterior
			}
			gi := e.add(g)
			e.link(p.left, fi, structure.Attached)
			e.link(right, fi, structure.Attached)
			e.link(fi, gi, structure.Attached)
		}
		if p.op.door >= 0 {
			doorPiers[p.op.door] = [2]int{p.left, right}
			d := b.Doors[p.op.door]
			if leaves(d) {
				di := e.add(doorLeaf(d, tail))
				e.link(p.left, di, structure.Attached)
				e.link(right, di, structure.Attached)
			}
		}
	}
}

// doorLeaf returns the leaf filling door d (centred on the wall line).
func doorLeaf(d Door, tail bool) Component {
	y0 := floorY(d.Storey)
	mat, fill, t := material.Timber, 0.6, 0.05
	switch d.Kind {
	case DoorGarage:
		mat, fill = material.MetalSheet, 0.06
	case DoorInterior:
		fill, t = 0.4, 0.04
	}
	var c Component
	if d.Axis == 0 {
		c = box(KindDoor, mat, fill, d.A, y0, d.Line-t/2, d.B, y0+d.Head, d.Line+t/2)
	} else {
		c = box(KindDoor, mat, fill, d.Line-t/2, y0, d.A, d.Line+t/2, y0+d.Head, d.B)
	}
	c.Class, c.Storey = structure.Payload, d.Storey
	if tail {
		c.Flags |= FlagInterior
	}
	return c
}

func isExteriorDoor(d Door) bool { return d.RoomB < 0 }

// emit generates the exterior and structural components (protocol head).
func (h *house) emit() {
	b := h.b
	b.walls = nil
	b.doorPiers = make([][2]int, len(b.Doors))
	for i := range b.doorPiers {
		b.doorPiers[i] = [2]int{-1, -1}
	}
	e := &emitter{}
	// Foundations.
	for _, m := range b.Masses {
		c := box(KindFoundation, material.ReinforcedConcrete, 1, m.X0, groundFloor-foundDepth, m.Z0, m.X1, groundFloor, m.Z1)
		c.Class, c.Flags = structure.Ground, FlagLoadBearing
		e.add(c)
	}
	maxF := int(b.Floors)
	for _, m := range b.Masses {
		maxF = max(maxF, m.Floors)
	}
	for k := range maxF {
		for i := range h.walls {
			w := &h.walls[i]
			if w.storey != k {
				continue
			}
			if w.kind == wallPartition {
				b.walls = append(b.walls, *w)
				continue
			}
			b.emitWall(e, w, isExteriorDoor, b.doorPiers, false)
		}
		if k+1 < maxF {
			h.floors(e, k+1)
		}
	}
	if b.Floors > 2 {
		h.floors(e, maxF) // continuous flat roof above the last landing
	} else {
		h.roofs(e)
	}
	b.Components = e.comps
	b.Links = stackLinks(e.comps, 0, e.links)
}

// floors spans bearing lines with timber joists or a mid-rise composite deck.
// Each slab has an opening over the incoming flight except the flat roof.
func (h *house) floors(e *emitter, k int) {
	b := h.b
	y1 := floorY(k)
	y0 := y1 - slabT
	add := func(x0, z0, x1, z1 float64, span structure.SpanDir) int {
		if b.Floors > 2 {
			// A ribbed steel deck with a composite topping. Use equivalent
			// steel weight (about 235 kg/m²) and an open section.
			c := box(KindFloorSlab, material.Steel, .12, x0, y0, z0, x1, y1, z1)
			c.Class, c.Span, c.Section, c.Flags, c.Storey = structure.Beam, span, .08, FlagLoadBearing, k
			return e.add(c)
		}
		c := box(KindFloorSlab, material.Timber, 0.45, x0, y0, z0, x1, y1, z1)
		c.Class, c.Span, c.Section, c.Flags, c.Storey = structure.Beam, span, 0.2, FlagLoadBearing, k
		// Joists are sized to their span (rule of thumb depth = span/20,
		// e.g. engineered I-joists over long spans); the drawn slab keeps
		// its thickness, the extra depth hides in the ceiling void.
		l := math.Min(x1-x0, z1-z0)
		switch span {
		case structure.SpanX:
			l = x1 - x0
		case structure.SpanZ:
			l = z1 - z0
		}
		if d := l / 20; d > slabT {
			c.Depth = d
		}
		return e.add(c)
	}
	for mi, m := range b.Masses {
		roof := b.Floors > 2 && k == m.Floors
		if m.Floors <= k && !roof {
			continue
		}
		if mi != 0 {
			add(m.X0, m.Z0, m.X1, m.Z1, h.secondarySpan(mi))
			continue
		}
		cuts := []float64{m.X0}
		cuts = append(cuts, h.hall[0].wallX...)
		cuts = append(cuts, m.X1)
		st := b.flight(k - 1)
		for z := 1; z < len(cuts); z++ {
			x0, x1 := cuts[z-1], cuts[z]
			if roof || st.x1 <= x0+1e-9 || st.x0 >= x1-1e-9 {
				add(x0, m.Z0, x1, m.Z1, structure.SpanX)
				continue
			}
			front := add(x0, st.z1, x1, m.Z1, structure.SpanX)
			back := add(x0, m.Z0, x1, st.z0, structure.SpanX)
			for _, r := range [][2]float64{{x0, st.x0}, {st.x1, x1}} {
				if r[1]-r[0] > 0.05 {
					s := add(r[0], st.z0, r[1], st.z1, structure.TwoWay)
					e.link(front, s, structure.Attached)
					e.link(back, s, structure.Attached)
				}
			}
		}
	}
}

// secondarySpan returns the joist direction of a wing/garage: between its
// own two walls parallel to the party wall.
func (h *house) secondarySpan(mi int) structure.SpanDir {
	m, main := h.b.Masses[mi], h.b.Masses[0]
	if math.Abs(m.Z1-main.Z0) < 1e-6 || math.Abs(m.Z0-main.Z1) < 1e-6 {
		return structure.SpanX
	}
	return structure.SpanZ
}

// rafterDepth is the structural depth of a roof: 0.25 m up to the
// steepest pitch of the gen_version 2 range of its covering (shingles 38,
// tiles 45 degrees); steeper roofs (some architecture styles) have longer,
// more heavily loaded rafters and are deepened in proportion to the slope
// length.
func rafterDepth(pitch float64, roof material.ID) float64 {
	maxStd := 45 * math.Pi / 180
	if roof == material.RoofShingle {
		maxStd = 38 * math.Pi / 180
	}
	if pitch <= maxStd {
		return 0.25
	}
	return 0.25 * math.Cos(maxStd) / math.Cos(pitch)
}

// roofs emits ceilings, roofs, gable walls and the chimney.
func (h *house) roofs(e *emitter) {
	b := h.b
	st := h.st
	cov := material.MustGet(st.roof).Density*st.roofT + 420*0.018 + 420*0.15*0.047/0.6 // kg/m² of slope
	for mi, m := range b.Masses {
		top := m.Floors - 1
		cy0 := floorY(top) + wallH
		cy1 := cy0 + ceilT
		span := structure.SpanZ
		if !m.RidgeX {
			span = structure.SpanX
		}
		if mi != 0 {
			span = h.secondarySpan(mi)
		}
		// The ceiling is emitted in strips side by side across its joists
		// (each strip spans like the whole ceiling), so losing the walls
		// under one part drops that part only (gen_version 4).
		alongX := span != structure.SpanX // strips follow the axis the joists do not span
		for k, n := 0, sections(m.X1-m.X0, m.Z1-m.Z0, alongX); k < n; k++ {
			x0, z0, x1, z1 := strip(m.X0, m.Z0, m.X1, m.Z1, alongX, k, n)
			c := box(KindFloorSlab, material.Timber, 0.35, x0, cy0, z0, x1, cy1, z1)
			c.Class, c.Span, c.Section, c.Flags, c.Storey, c.Part = structure.Beam, span, 0.15, FlagLoadBearing, top, k
			e.add(c)
		}
		// Overhangs on free sides only.
		free := func(s side) bool {
			var x, z float64
			switch s {
			case sideBack:
				x, z = (m.X0+m.X1)/2, m.Z0-0.1
			case sideFront:
				x, z = (m.X0+m.X1)/2, m.Z1+0.1
			case sideLeft:
				x, z = m.X0-0.1, (m.Z0+m.Z1)/2
			default:
				x, z = m.X1+0.1, (m.Z0+m.Z1)/2
			}
			o := b.storeyOwner(top, x, z)
			return o < 0 || b.Masses[o].Floors < m.Floors
		}
		eave, gable := 0.45, 0.3
		ov := func(s side, isEave bool) float64 {
			if !free(s) {
				return 0
			}
			if isEave {
				return eave
			}
			return gable
		}
		x0 := m.X0 - ov(sideLeft, !m.RidgeX)
		x1 := m.X1 + ov(sideRight, !m.RidgeX)
		z0 := m.Z0 - ov(sideBack, m.RidgeX)
		z1 := m.Z1 + ov(sideFront, m.RidgeX)
		var rise float64
		r := Component{Kind: KindRoofPitched, Material: st.roof, Room: -1, Storey: top}
		if m.Hip {
			r.Kind = KindRoofHip
			b.Flags |= BuildingHipRoof
		}
		if m.RidgeX {
			rise = (z1 - z0) / 2 * math.Tan(m.Pitch)
			r.Size = [3]float64{x1 - x0, rise, z1 - z0}
		} else {
			rise = (x1 - x0) / 2 * math.Tan(m.Pitch)
			r.Yaw = math.Pi / 2
			r.Size = [3]float64{z1 - z0, rise, x1 - x0}
		}
		r.Pos = [3]float64{(x0 + x1) / 2, cy1 + rise/2, (z0 + z1) / 2}
		r.Mass = (x1 - x0) * (z1 - z0) / math.Cos(m.Pitch) * cov
		// Rafters bear on the eave walls (not on the ceiling joists) and act
		// with the ceiling ties as a truss: structural depth ~0.25 m at
		// ~15 % solid section, spanning across the ridge (hip roofs too:
		// their common rafters carry most of the roof between the eaves).
		r.Class, r.Section, r.Depth, r.Span = structure.Beam, 0.15, rafterDepth(m.Pitch, st.roof), structure.SpanZ
		// Gable roofs are emitted in sections along the ridge (prisms with
		// the full cross-section, each bearing on the eave walls under it),
		// so a section whose walls are gone falls and the rest stays. Hip
		// roofs stay one piece: their sloped ends are no prism.
		n := 1
		if !m.Hip {
			n = sections(r.Size[0], r.Size[2], true)
		}
		whole := r
		for k := range n {
			s := whole
			s.Part = k
			s.Size[0] = whole.Size[0] / float64(n)
			s.Mass = whole.Mass / float64(n)
			off := (float64(k)+0.5)*s.Size[0] - whole.Size[0]/2 // along the ridge (local X)
			if m.RidgeX {
				s.Pos[0] = whole.Pos[0] + off
			} else {
				s.Pos[2] = whole.Pos[2] + off // ridge along building Z
			}
			h.bearOnWalls(e, e.add(s), top, cy0, m)
		}
		// Gable end walls (solid triangular prisms in the wall material).
		if !m.Hip {
			mat, fill, sf := st.ext, st.fillExt, st.sfExt
			t := st.tExt
			if m.RidgeX {
				gh := (m.Z1 - m.Z0) / 2 * math.Tan(m.Pitch)
				for _, end := range [][2]float64{{m.X0, m.X0 + t}, {m.X1 - t, m.X1}} {
					s := sideLeft
					if end[0] > m.X0 {
						s = sideRight
					}
					if !free(s) {
						continue
					}
					g := Component{Kind: KindRoofPitched, Material: mat, Room: -1, Storey: top, Flags: FlagLoadBearing,
						Pos:  [3]float64{(end[0] + end[1]) / 2, cy1 + gh/2, (m.Z0 + m.Z1) / 2},
						Size: [3]float64{t, gh, m.Z1 - m.Z0}, Class: structure.Column, Section: sf}
					g.Mass = t * gh * (m.Z1 - m.Z0) / 2 * material.MustGet(mat).Density * fill
					h.bearOnWalls(e, e.add(g), top, cy0, m)
				}
			} else {
				gh := (m.X1 - m.X0) / 2 * math.Tan(m.Pitch)
				for _, end := range [][2]float64{{m.Z0, m.Z0 + t}, {m.Z1 - t, m.Z1}} {
					s := sideBack
					if end[0] > m.Z0 {
						s = sideFront
					}
					if !free(s) {
						continue
					}
					g := Component{Kind: KindRoofPitched, Material: mat, Room: -1, Storey: top, Flags: FlagLoadBearing, Yaw: math.Pi / 2,
						Pos:  [3]float64{(m.X0 + m.X1) / 2, cy1 + gh/2, (end[0] + end[1]) / 2},
						Size: [3]float64{t, gh, m.X1 - m.X0}, Class: structure.Column, Section: sf}
					g.Mass = t * gh * (m.X1 - m.X0) / 2 * material.MustGet(mat).Density * fill
					h.bearOnWalls(e, e.add(g), top, cy0, m)
				}
			}
		}
		if mi == 0 {
			h.chimney(e, m, cy1+rise)
		}
	}
}

// sectionM is the target length of a ceiling strip or roof section (m).
const sectionM = 3.2

// sections returns how many equal parts a ceiling or roof of extents
// (sx, sz) is cut into along X (alongX) or Z: about one per sectionM.
func sections(sx, sz float64, alongX bool) int {
	l := sz
	if alongX {
		l = sx
	}
	return max(1, int(math.Ceil(l/sectionM-1e-9)))
}

// strip returns part k of n of the rectangle [x0, x1] x [z0, z1], cut
// along X (alongX) or Z.
func strip(x0, z0, x1, z1 float64, alongX bool, k, n int) (float64, float64, float64, float64) {
	if alongX {
		w := (x1 - x0) / float64(n)
		return x0 + float64(k)*w, z0, x0 + float64(k+1)*w, z1
	}
	w := (z1 - z0) / float64(n)
	return x0, z0 + float64(k)*w, x1, z0 + float64(k+1)*w
}

// bearOnWalls links component ci (a roof or gable above the ceiling of
// mass m) to every wall piece / lintel of m's storey top whose top is at y
// (under the ceiling), whose centre lies in m and whose footprint overlaps
// ci's footprint.
func (h *house) bearOnWalls(e *emitter, ci, top int, y float64, m Mass) {
	c := e.comps[ci]
	cmn, cmx := c.Min(), c.Max()
	for wi := range e.comps[:ci] {
		w := &e.comps[wi]
		if w.Storey != top || (w.Kind != KindWall && w.Kind != KindBeam) || math.Abs(w.Max()[1]-y) > 1e-6 {
			continue
		}
		mn, mx := w.Min(), w.Max()
		// at least half a metre of the wall must lie in this block (not just
		// another block's wall corner reaching under the eaves)
		ox := math.Min(mx[0], m.X1) - math.Max(mn[0], m.X0)
		oz := math.Min(mx[2], m.Z1) - math.Max(mn[2], m.Z0)
		if ox <= 0 || oz <= 0 || ox*oz < 0.5*math.Min(w.Size[0], w.Size[2]) {
			continue
		}
		if mx[0] > cmn[0]+1e-6 && mn[0] < cmx[0]-1e-6 && mx[2] > cmn[2]+1e-6 && mn[2] < cmx[2]-1e-6 {
			e.link(wi, ci, structure.Bearing)
		}
	}
}

// chimney adds an external masonry chimney on a free gable end of the main block.
func (h *house) chimney(e *emitter, m Mass, ridge float64) {
	b := h.b
	p := 0.25
	if h.st.ext != material.Timber {
		p = 0.5
	}
	if !m.RidgeX || !h.rng.Chance(p) {
		return
	}
	const cw, cd = 0.6, 0.7
	zc := snap((m.Z0 + m.Z1) / 2)
	for _, left := range []bool{h.rng.Chance(0.5), !h.rng.Chance(0.5)} {
		x0, x1 := m.X1, m.X1+cw
		if left {
			x0, x1 = m.X0-cw, m.X0
		}
		clear := true
		for _, o := range b.Masses[1:] {
			if o.X0 < x1+0.3 && o.X1 > x0-0.3 && o.Z0 < zc+cd/2+0.3 && o.Z1 > zc-cd/2-0.3 {
				clear = false
			}
		}
		if !clear || math.Max(math.Abs(x0), math.Abs(x1))+0.05 > h.fitW/2 {
			continue
		}
		fx0, fx1 := x0, x1+0.05
		if left {
			fx0, fx1 = x0-0.05, x1
		}
		f := box(KindFoundation, material.ReinforcedConcrete, 1, fx0, groundFloor-foundDepth, zc-cd/2-0.05, fx1, groundFloor, zc+cd/2+0.05)
		f.Class, f.Flags = structure.Ground, FlagLoadBearing
		e.add(f)
		c := box(KindChimney, material.BrickMasonry, 0.7, x0, groundFloor, zc-cd/2, x1, ridge+0.7, zc+cd/2)
		c.Class, c.Section, c.Flags = structure.Column, 0.7, FlagLoadBearing
		e.add(c)
		b.Flags |= BuildingHasChimney
		b.HalfW = math.Max(b.HalfW, math.Max(math.Abs(x0), math.Abs(x1))+0.05)
		return
	}
}
