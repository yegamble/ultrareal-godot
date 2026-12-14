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
)

// meshPiece is a short piece of road furniture geometry owned by one chunk.
type meshPiece struct {
	chunk  world.ChunkCoord
	kind   pieceKind
	road   int
	side   float64
	s0, s1 float64 // arc length (kerbs, markings) or angle (bulb kerbs)
	drive  int
}

const (
	kerbW      = 0.18
	kerbTop    = 0.15
	kerbBottom = -0.05
	markW      = 0.12
	pieceLen   = 8.0
)

// buildRoadMeshes cuts kerbs (with gaps at junction mouths and driveways),
// centre-line dashes on collectors, stop lines at branch mouths, turning
// circle kerbs and driveway slabs into chunk-owned pieces.
func (pl *planner) buildRoadMeshes() {
	addRange := func(kind pieceKind, r *Road, side, s0, s1 float64) {
		for s := s0; s < s1-1e-6; s += pieceLen {
			e := math.Min(s+pieceLen, s1)
			p, _, _, _ := r.frame((s + e) / 2)
			pl.pieces = append(pl.pieces, meshPiece{chunk: world.ChunkOf(p.X, p.Z), kind: kind, road: r.Index, side: side, s0: s, s1: e})
		}
	}
	crossings := pl.regionalCrossings()
	for _, r := range pl.roads {
		L := r.Length()
		for _, side := range []float64{1, -1} {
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
					addRange(pieceKerb, r, side, cur, math.Min(g[0], hi))
				}
				cur = math.Max(cur, g[1])
			}
			if cur < hi {
				addRange(pieceKerb, r, side, cur, hi)
			}
		}
		if r.Class == Collector {
			for s := 6.0; s+3 < L-6; s += 9 {
				addRange(pieceMarking, r, 0, s, s+3)
			}
		}
		if r.Start.Road >= 0 {
			s := pl.roads[r.Start.Road].HalfCorridor() + 0.5
			if s+0.4 < L {
				addRange(pieceStopLine, r, -1, s, s+0.4)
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
		case pieceMarking, pieceStopLine:
			p.markStrip(mark, pc, white)
		case pieceBulbKerb:
			p.bulbKerb(kerb, pc)
		case pieceDrive:
			p.driveSlab(drive, pc.drive)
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

// kerbStrip extrudes the kerb profile (inner face, top, outer face) along
// the road edge.
func (p *Plan) kerbStrip(mb *meshBuilder, pc meshPiece) {
	r := p.roads[pc.road]
	n := max(1, int(math.Ceil((pc.s1-pc.s0)/2)))
	var prev [4][3]float64
	for k := 0; k <= n; k++ {
		s := lerp(pc.s0, pc.s1, float64(k)/float64(n))
		pt, t, h := r.At(s)
		nn := t.Perp().Scale(pc.side)
		in := pt.Add(nn.Scale(r.HalfAsphalt()))
		out := pt.Add(nn.Scale(r.HalfAsphalt() + kerbW))
		cur := [4][3]float64{
			{in.X, h + kerbBottom, in.Z}, {in.X, h + kerbTop, in.Z},
			{out.X, h + kerbTop, out.Z}, {out.X, h + kerbBottom, out.Z},
		}
		if k > 0 {
			// Along a straight road, tangent × perpendicular points
			// down. Reverse the regional strip so the kerb faces out.
			// The turning circle advances in the opposite direction.
			side := pc.side
			if p.region != nil {
				side = -side
			}
			p.extrude(mb, prev, cur, side)
		}
		prev = cur
	}
}

// extrude joins two kerb cross-sections with three quads.
func (p *Plan) extrude(mb *meshBuilder, a, b [4][3]float64, side float64) {
	for f := 0; f < 3; f++ {
		q0, q1, q2, q3 := a[f], b[f], b[f+1], a[f+1]
		if side < 0 {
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
			p.extrude(mb, prev, cur, 1)
		}
		prev = cur
	}
}

// markStrip lays a painted strip 1 cm above the carriageway: the centre
// line (side 0) or a stop line across the right-hand lane (side -1).
func (p *Plan) markStrip(mb *meshBuilder, pc meshPiece, col [4]uint8) {
	r := p.roads[pc.road]
	const lift = 0.01
	// Both legacy paint strips face down. Keep existing worlds
	// unchanged while presenting the trial paint to the camera.
	paint := func(a, b, c, d [3]float64) {
		if p.region != nil {
			b, d = d, b
		}
		mb.quad(a, b, c, d, col)
	}
	if pc.kind == pieceStopLine {
		pt, t, h := r.At((pc.s0 + pc.s1) / 2)
		nn := t.Perp().Scale(-1)
		w := (pc.s1 - pc.s0) / 2
		a := pt.Sub(t.Scale(w))
		b := pt.Add(t.Scale(w))
		c := b.Add(nn.Scale(r.HalfAsphalt() - 0.3))
		d := a.Add(nn.Scale(r.HalfAsphalt() - 0.3))
		y := h + lift
		paint([3]float64{a.X, y, a.Z}, [3]float64{d.X, y, d.Z}, [3]float64{c.X, y, c.Z}, [3]float64{b.X, y, b.Z})
		return
	}
	n := max(1, int(math.Ceil((pc.s1-pc.s0)/2)))
	for k := range n {
		s0 := lerp(pc.s0, pc.s1, float64(k)/float64(n))
		s1 := lerp(pc.s0, pc.s1, float64(k+1)/float64(n))
		p0, t0, h0 := r.At(s0)
		p1, t1, h1 := r.At(s1)
		l0, r0 := p0.Add(t0.Perp().Scale(-markW/2)), p0.Add(t0.Perp().Scale(markW/2))
		l1, r1 := p1.Add(t1.Perp().Scale(-markW/2)), p1.Add(t1.Perp().Scale(markW/2))
		paint([3]float64{l0.X, h0 + lift, l0.Z}, [3]float64{l1.X, h1 + lift, l1.Z}, [3]float64{r1.X, h1 + lift, r1.Z}, [3]float64{r0.X, h0 + lift, r0.Z})
	}
}

// driveSlab lays the driveway surface 3 cm above the graded terrain.
func (p *Plan) driveSlab(mb *meshBuilder, di int) {
	d := p.drives[di]
	L := d.a.Dist(d.b)
	u := d.b.Sub(d.a).Norm()
	v := u.Perp()
	n := max(1, int(math.Ceil(L/1.5)))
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
