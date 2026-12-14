package settle

import (
	"math"
	"slices"

	"ultrareal/core/material"
	"ultrareal/core/world"
)

// Mesh flags (MESH section).
const (
	MeshHasUV      uint16 = 1
	MeshHasColor   uint16 = 2
	MeshCollidable uint16 = 4
)

// Mesh is a triangle mesh in chunk-local float32 coordinates (MESH section).
type Mesh struct {
	Material material.ID
	Flags    uint16
	Pos      []float32 // xyz per vertex
	Nrm      []float32 // xyz per vertex
	Col      []uint8   // rgba per vertex (if MeshHasColor)
	Idx      []uint32
}

type pieceKind uint8

const (
	pieceKerb pieceKind = iota
	pieceMarking
	pieceStopLine
	pieceDrive
	pieceBulbKerb
	pieceEdgeLines
	pieceZebra
)

// meshPiece is a short piece of road furniture geometry owned by one chunk.
type meshPiece struct {
	chunk  world.ChunkCoord
	kind   pieceKind
	road   int
	side   float64
	s0, s1 float64 // arc length (kerbs, markings) or angle (bulb kerbs)
	drive  int
	edge   []kerbSection // shared by all pieces on one road side
}

const (
	kerbW      = 0.18
	kerbTop    = 0.15
	kerbBottom = -0.05
	markW      = 0.12
	pieceLen   = 8.0
)

func (pl *planner) addRange(kind pieceKind, r *Road, side, s0, s1 float64) {
	pl.addEdgeRange(kind, r, side, s0, s1, nil)
}

func (pl *planner) addEdgeRange(kind pieceKind, r *Road, side, s0, s1 float64, edge []kerbSection) {
	for s := s0; s < s1-1e-6; s += pieceLen {
		e := math.Min(s+pieceLen, s1)
		p, _, _, _ := r.frame((s + e) / 2)
		pl.pieces = append(pl.pieces, meshPiece{chunk: world.ChunkOf(p.X, p.Z), kind: kind, road: r.Index, side: side, s0: s, s1: e, edge: edge})
	}
}

// buildRoadMeshes cuts kerbs (with gaps at junction mouths and driveways),
// collector markings, stop lines at branch mouths, turning circle kerbs
// and driveway slabs into chunk-owned pieces.
func (pl *planner) buildRoadMeshes() {
	crossings := pl.regionalCrossings()
	for _, r := range pl.roads {
		L := r.Length()
		for _, side := range []float64{1, -1} {
			edge := r.kerbEdge(side)
			var gaps [][2]float64
			// A two-metre dropped kerb on both sides leaves the existing
			// graded terrain ramp as the continuous crossing surface.
			for _, cross := range crossings {
				if cross.road == r.Index {
					gaps = append(gaps, [2]float64{cross.station - 1, cross.station + 1})
				}
			}
			lo, hi := 0.0, L
			if r.Start.Road >= 0 {
				lo = pl.roads[r.Start.Road].HalfCorridor()
			}
			if r.End.Road >= 0 {
				hi = L - pl.roads[r.End.Road].HalfCorridor()
			}
			if r.CulDeSac {
				hi = L - math.Sqrt(math.Max(0, r.BulbR*r.BulbR-r.HalfAsphalt()*r.HalfAsphalt()))
			}
			for _, o := range pl.roads {
				for _, j := range []struct {
					jn  Junction
					end bool
				}{{o.Start, false}, {o.End, true}} {
					if j.jn.Road != r.Index {
						continue
					}
					// which side of r does o leave on?
					var q Vec2
					if j.end {
						q = o.Pts[max(0, len(o.Pts)-4)]
					} else {
						q = o.Pts[min(len(o.Pts)-1, 3)]
					}
					p, t, _, _ := r.frame(j.jn.S)
					if math.Signbit(q.Sub(p).Dot(t.Perp())) != math.Signbit(side) {
						continue
					}
					w := o.HalfCorridor() + 0.5
					gaps = append(gaps, [2]float64{j.jn.S - w, j.jn.S + w})
				}
			}
			for _, d := range pl.drives {
				if d.road == r.Index && float64(d.roadSide) == side {
					gaps = append(gaps, [2]float64{d.sa + 0.6, d.sb - 0.6})
				}
			}
			slices.SortFunc(gaps, func(a, b [2]float64) int { return cmpF(a[0], b[0]) })
			cur := lo
			for _, g := range gaps {
				if g[0] > cur {
					pl.addEdgeRange(pieceKerb, r, side, cur, math.Min(g[0], hi), edge)
				}
				cur = math.Max(cur, g[1])
			}
			if cur < hi {
				pl.addEdgeRange(pieceKerb, r, side, cur, hi, edge)
			}
		}
		if r.Class == Collector {
			var gaps [][2]float64
			if pl.cfg.IsCrossing() {
				gaps = pl.crossingPaint(r)
			}
			for s := 6.0; s+3 < L-6; s += 9 {
				if !overlapsPaintGap(gaps, s, s+3) {
					pl.addRange(pieceMarking, r, 0, s, s+3)
				}
			}
		}
		if r.Start.Road >= 0 {
			s := pl.roads[r.Start.Road].HalfCorridor() + 0.5
			if s+0.4 < L {
				pl.addRange(pieceStopLine, r, -1, s, s+0.4)
			}
		}
		if r.CulDeSac {
			e := r.Pts[len(r.Pts)-1]
			_, t, _, _ := r.frame(L)
			back := math.Atan2(-t.Z, -t.X)
			half := math.Asin(math.Min(1, r.HalfAsphalt()/r.BulbR))
			a0, a1 := back+half, back+2*math.Pi-half
			n := int(math.Ceil((a1 - a0) * r.BulbR / pieceLen))
			for k := range n {
				s0 := a0 + (a1-a0)*float64(k)/float64(n)
				s1 := a0 + (a1-a0)*float64(k+1)/float64(n)
				m := e.Add(Vec2{math.Cos((s0 + s1) / 2), math.Sin((s0 + s1) / 2)}.Scale(r.BulbR))
				pl.pieces = append(pl.pieces, meshPiece{chunk: world.ChunkOf(m.X, m.Z), kind: pieceBulbKerb, road: r.Index, s0: s0, s1: s1})
			}
		}
	}
	for i, d := range pl.drives {
		m := d.a.Lerp(d.b, 0.5)
		pl.pieces = append(pl.pieces, meshPiece{chunk: world.ChunkOf(m.X, m.Z), kind: pieceDrive, drive: i})
	}
}

func overlapsPaintGap(gaps [][2]float64, a, b float64) bool {
	for _, g := range gaps {
		if a < g[1] && b > g[0] {
			return true
		}
	}
	return false
}

// crossingPaint marks the Highland Crossing collector. Both shoulders break
// into short dashes on the approach to each built-up area. Districts are
// ordered along the collector from the forest to the basin.
func (pl *planner) crossingPaint(r *Road) [][2]float64 {
	start := 6.0
	for i := range pl.districts {
		d := &pl.districts[i]
		s, _ := r.project(d.center)
		lo, hi := s-d.radius-10, s+d.radius+10
		// Lots are admitted by centre, so the last drive can extend
		// beyond the nominal radius. Leave its entire frontage clear.
		for _, lot := range pl.lots {
			if lot.Road == r.Index && pl.nearestDistrict(lot.Box.C) == d {
				lo, hi = min(lo, lot.S0-3), max(hi, lot.S1+3)
			}
		}
		pl.addRange(pieceEdgeLines, r, 0, start, lo-18)
		for offset := 0.0; offset < 18; offset += 6 {
			pl.addRange(pieceEdgeLines, r, 0, lo-offset-3, lo-offset)
			pl.addRange(pieceEdgeLines, r, 0, hi+offset, hi+offset+3)
		}
		start = hi + 18
	}
	pl.addRange(pieceEdgeLines, r, 0, start, r.Length()-6)

	// Keep the centre line clear across junctions. The nominal pedestrian
	// routes in pop pass 2.5 m outside the side street's reserve. Check both
	// kerbs before painting so staggered or opposing branches never put a
	// second zebra across a mouth, driveway or existing crossing.
	var gaps, driveways [][2]float64
	var candidates []float64
	for _, branch := range pl.roads {
		for _, j := range [...]Junction{branch.Start, branch.End} {
			if j.Road == r.Index {
				w := branch.HalfCorridor()
				gaps = append(gaps, [2]float64{j.S - w - .5, j.S + w + .5})
				candidates = append(candidates, j.S-w-2.5, j.S+w+2.5)
			}
		}
	}
	for _, d := range pl.drives {
		if d.road == r.Index {
			driveways = append(driveways, [2]float64{d.sa, d.sb})
		}
	}
	for _, s := range candidates {
		if overlapsPaintGap(gaps, s-1.5, s+1.5) || overlapsPaintGap(driveways, s-1.5, s+1.5) {
			continue
		}
		pl.addRange(pieceZebra, r, 0, s-1.5, s+1.5)
		gaps = append(gaps, [2]float64{s - 2, s + 2})
	}
	return gaps
}

func cmpF(a, b float64) int {
	switch {
	case a < b:
		return -1
	case a > b:
		return 1
	}
	return 0
}

// meshBuilder accumulates one mesh.
type meshBuilder struct {
	m      Mesh
	ox, oz float64
}

func (mb *meshBuilder) vert(x, y, z float64, n [3]float64, col [4]uint8) uint32 {
	i := uint32(len(mb.m.Pos) / 3)
	mb.m.Pos = append(mb.m.Pos, float32(x-mb.ox), float32(y), float32(z-mb.oz))
	mb.m.Nrm = append(mb.m.Nrm, float32(n[0]), float32(n[1]), float32(n[2]))
	if mb.m.Flags&MeshHasColor != 0 {
		mb.m.Col = append(mb.m.Col, col[:]...)
	}
	return i
}

// quad adds two triangles a-b-c, a-c-d with a flat normal (counter-clockwise
// seen from the normal side, as Godot expects front faces clockwise from
// the camera: we emit (a, c, b) order accordingly).
func (mb *meshBuilder) quad(a, b, c, d [3]float64, col [4]uint8) {
	u := [3]float64{b[0] - a[0], b[1] - a[1], b[2] - a[2]}
	v := [3]float64{d[0] - a[0], d[1] - a[1], d[2] - a[2]}
	n := [3]float64{u[1]*v[2] - u[2]*v[1], u[2]*v[0] - u[0]*v[2], u[0]*v[1] - u[1]*v[0]}
	l := math.Sqrt(n[0]*n[0] + n[1]*n[1] + n[2]*n[2])
	if l == 0 {
		return
	}
	n = [3]float64{n[0] / l, n[1] / l, n[2] / l}
	ia := mb.vert(a[0], a[1], a[2], n, col)
	ib := mb.vert(b[0], b[1], b[2], n, col)
	ic := mb.vert(c[0], c[1], c[2], n, col)
	id := mb.vert(d[0], d[1], d[2], n, col)
	mb.m.Idx = append(mb.m.Idx, ia, ic, ib, ia, id, ic)
}

// RoadMeshesIn returns the road furniture meshes owned by chunk c: kerbs
// (concrete, collidable), lane markings (painted, vertex colour) and
// driveways (concrete, collidable), in chunk-local coordinates.
func (p *Plan) RoadMeshesIn(c world.ChunkCoord) []Mesh {
	idx := p.chunkPiece[c]
	if len(idx) == 0 {
		return nil
	}
	ox, oz := c.Origin()
	kerb := &meshBuilder{m: Mesh{Material: material.Concrete, Flags: MeshCollidable}, ox: ox, oz: oz}
	mark := &meshBuilder{m: Mesh{Material: material.PlasterPainted, Flags: MeshHasColor}, ox: ox, oz: oz}
	drive := &meshBuilder{m: Mesh{Material: material.Concrete, Flags: MeshCollidable}, ox: ox, oz: oz}
	white := [4]uint8{235, 235, 230, 255}
	for _, i := range idx {
		pc := p.pieces[i]
		switch pc.kind {
		case pieceKerb:
			p.kerbStrip(kerb, pc)
		case pieceMarking, pieceStopLine, pieceEdgeLines, pieceZebra:
			p.markStrip(mark, pc, white)
		case pieceBulbKerb:
			p.bulbKerb(kerb, pc)
		case pieceDrive:
			p.driveSlab(drive, pc.drive)
			p.walkSlab(drive, &p.drives[pc.drive])
		}
	}
	var out []Mesh
	for _, mb := range []*meshBuilder{kerb, mark, drive} {
		if len(mb.m.Idx) > 0 {
			out = append(out, mb.m)
		}
	}
	return out
}

type kerbSection struct{ in, out Vec2 }

// kerbEdge intersects the offset straights at each centreline knot. Offsetting
// the tangent at each sample instead makes a kerb jump across the road where
// the tangent changes abruptly. All chunks sample the same continuous edge.
func (r *Road) kerbEdge(side float64) []kerbSection {
	edge := make([]kerbSection, len(r.Pts))
	w := r.HalfAsphalt()
	for i, pt := range r.Pts {
		a := pt.Sub(r.Pts[max(0, i-1)]).Norm()
		b := r.Pts[min(i+1, len(r.Pts)-1)].Sub(pt).Norm()
		n := a.Add(b).Perp().Norm().Scale(side)
		if i > 0 && i < len(r.Pts)-1 {
			// Mitre scale is secant of half the turn. Limit at hairpins.
			n = n.Scale(1 / math.Max(2.0/3, math.Sqrt((1+a.Dot(b))/2)))
		}
		cur := kerbSection{pt.Add(n.Scale(w)), pt.Add(n.Scale(w + kerbW))}
		// Inside a very tight bend neighbouring mitres can pass each
		// other. Collapse reversed spans before extruding the strip.
		if i > 0 {
			prev := edge[i-1]
			if cur.in.Sub(prev.in).Cross(prev.out.Sub(prev.in))*side <= 0 || cur.out.Sub(prev.out).Cross(cur.out.Sub(cur.in))*side <= 0 {
				cur = kerbSection{prev.in.Lerp(cur.in, 0.5), prev.out.Lerp(cur.out, 0.5)}
				for j := i - 1; j >= 0 && edge[j] == prev; j-- {
					edge[j] = cur
				}
			}
		}
		edge[i] = cur
	}
	return edge
}

// roadY samples the same one-metre grade triangles as the close terrain
// surface. Inside the road reserve grading fully replaces the base height.
func (p *Plan) roadY(q Vec2, fallback float64) float64 {
	x, z := math.Floor(q.X), math.Floor(q.Z)
	u, v := q.X-x, q.Z-z
	if u+v <= 1 {
		return (1-u-v)*p.Height(x, z, fallback) + u*p.Height(x+1, z, fallback) + v*p.Height(x, z+1, fallback)
	}
	return (u+v-1)*p.Height(x+1, z+1, fallback) + (1-u)*p.Height(x, z+1, fallback) + (1-v)*p.Height(x+1, z, fallback)
}

// kerbStrip extrudes the kerb profile (inner face, top, outer face) along
// the road edge.
func (p *Plan) kerbStrip(mb *meshBuilder, pc meshPiece) {
	r := p.roads[pc.road]
	n := max(1, int(math.Ceil((pc.s1-pc.s0)/2)))
	var prev [4][3]float64
	for k := 0; k <= n; k++ {
		s := lerp(pc.s0, pc.s1, float64(k)/float64(n))
		_, _, i, f := r.frame(s)
		a, b := pc.edge[i-1], pc.edge[i]
		in, out := a.in.Lerp(b.in, f), a.out.Lerp(b.out, f)
		h := lerp(r.H[i-1], r.H[i], f)
		// Take the blended grade just inside the asphalt, keeping the foot
		// buried and the lip exposed on the sampled terrain.
		y := p.roadY(in, h)
		road := in.Lerp(out, -1)
		h = clamp(p.Height(road.X, road.Z, h), y-0.09, y-0.03)
		cur := [4][3]float64{
			{in.X, h + kerbBottom, in.Z}, {in.X, h + kerbTop, in.Z},
			{out.X, h + kerbTop, out.Z}, {out.X, h + kerbBottom, out.Z},
		}
		if k > 0 && prev != cur {
			p.extrude(mb, prev, cur, pc.side)
		}
		prev = cur
	}
}

// extrude joins two kerb cross-sections with three quads. Along the road
// tangent, crossing toward +Perp gives -Y, so reverse that side.
func (p *Plan) extrude(mb *meshBuilder, a, b [4][3]float64, side float64) {
	for f := 0; f < 3; f++ {
		q0, q1, q2, q3 := a[f], b[f], b[f+1], a[f+1]
		if side > 0 {
			q0, q1, q2, q3 = q3, q2, q1, q0
		}
		mb.quad(q0, q1, q2, q3, [4]uint8{})
	}
}

func (p *Plan) bulbKerb(mb *meshBuilder, pc meshPiece) {
	r := p.roads[pc.road]
	e := r.Pts[len(r.Pts)-1]
	h := r.H[len(r.H)-1]
	n := max(1, int(math.Ceil((pc.s1-pc.s0)*r.BulbR/2)))
	var prev [4][3]float64
	for k := 0; k <= n; k++ {
		a := lerp(pc.s0, pc.s1, float64(k)/float64(n))
		d := Vec2{math.Cos(a), math.Sin(a)}
		in, out := e.Add(d.Scale(r.BulbR)), e.Add(d.Scale(r.BulbR+kerbW))
		cur := [4][3]float64{
			{in.X, h + kerbBottom, in.Z}, {in.X, h + kerbTop, in.Z},
			{out.X, h + kerbTop, out.Z}, {out.X, h + kerbBottom, out.Z},
		}
		if k > 0 {
			// Increasing angle puts the outer edge on the -Perp side.
			p.extrude(mb, prev, cur, -1)
		}
		prev = cur
	}
}

// markStrip lays the painted bands in a piece 1 cm above the carriageway.
func (p *Plan) markStrip(mb *meshBuilder, pc meshPiece, col [4]uint8) {
	r := p.roads[pc.road]
	switch pc.kind {
	case pieceEdgeLines:
		// Leave room for the 1 m ground mesh to interpolate up to the
		// raised verge, even where the shoulder cuts diagonally across it.
		off := r.HalfAsphalt() - .9
		for _, x := range [...]float64{-off, off} {
			p.paintBand(mb, pc, x-markW/2, x+markW/2, [4]uint8{210, 209, 201, 255})
		}
	case pieceZebra:
		// Seven parallel bars. Tyres wear the paint either side of each
		// lane centre, leaving the middle and lane dividers brighter.
		for i := -3; i <= 3; i++ {
			x := float64(i) * r.HalfAsphalt() / 4
			tone := col
			if i%2 != 0 {
				tone = [4]uint8{200, 199, 192, 255}
			}
			p.paintBand(mb, pc, x-.23, x+.23, tone)
		}
	case pieceStopLine:
		p.paintBand(mb, pc, .3-r.HalfAsphalt(), 0, col)
	default:
		p.paintBand(mb, pc, -markW/2, markW/2, col)
	}
}

func (p *Plan) paintBand(mb *meshBuilder, pc meshPiece, lo, hi float64, col [4]uint8) {
	r := p.roads[pc.road]
	const lift = 0.01
	vertex := func(q Vec2, h float64) [3]float64 {
		// Crossing surfaces blend grades at bends and side streets. On
		// asphalt the road fully replaces the underlying terrain sample.
		if p.cfg.IsCrossing() {
			h = p.Height(q.X, q.Z, h)
		} else {
			h = p.roadY(q, h)
		}
		return [3]float64{q.X, h + lift, q.Z}
	}
	n := max(1, int(math.Ceil((pc.s1-pc.s0)/2)))
	for k := range n {
		s0 := lerp(pc.s0, pc.s1, float64(k)/float64(n))
		s1 := lerp(pc.s0, pc.s1, float64(k+1)/float64(n))
		p0, t0, h0 := r.At(s0)
		p1, t1, h1 := r.At(s1)
		l0, r0 := p0.Add(t0.Perp().Scale(lo)), p0.Add(t0.Perp().Scale(hi))
		l1, r1 := p1.Add(t1.Perp().Scale(lo)), p1.Add(t1.Perp().Scale(hi))
		// Across the road then along it gives +Y. Both edges follow grade.
		mb.quad(vertex(l0, h0), vertex(r0, h0), vertex(r1, h1), vertex(l1, h1), col)
	}
}

func (d *driveway) slabCount() int { return max(1, int(math.Ceil(d.a.Dist(d.b)/1.5))) }

// driveSlab lays the driveway surface 3 cm above the graded terrain.
func (p *Plan) driveSlab(mb *meshBuilder, di int) {
	d := p.drives[di]
	L := d.a.Dist(d.b)
	u := d.b.Sub(d.a).Norm()
	v := u.Perp()
	n := d.slabCount()
	pt := func(i, j int) [3]float64 {
		q := d.a.Add(u.Scale(L * float64(i) / float64(n))).Add(v.Scale(d.halfW * float64(j-1)))
		return [3]float64{q.X, p.groundY(q) + 0.03, q.Z}
	}
	for i := range n {
		for j := range 2 {
			mb.quad(pt(i, j), pt(i, j+1), pt(i+1, j+1), pt(i+1, j), [4]uint8{})
		}
	}
}
