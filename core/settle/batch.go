package settle

import (
	"math"
	"sync"
)

// gridBlockM is the side of the square blocks for which ModifyGrid narrows
// each grading cell's feature lists down to the features that can reach
// the block.
const gridBlockM = 4.0

// filterEps pads every reach test so rounding can never drop a feature that
// still has a (tiny) influence.
const filterEps = 0.01

type gridScratch struct {
	cells [4]struct {
		src *gradeCell
		dst gradeCell
	}
}

var gridScratchPool = sync.Pool{New: func() any { return new(gridScratch) }}

// ModifyGrid grades a regular grid of natural heights in place and writes
// the surface class of every sample: sample (i, j) lies at world
// (x0 + i*step, z0 + j*step), row-major with j outer, n samples per side.
// heights and surface must hold n*n entries.
//
// The result is bit-for-bit what Height and Surface return per point
// (TestModifyGridMatchesPointQueries), so neighbouring tiles agree exactly
// on shared samples. It is several times cheaper: features are resolved
// once per 4 m block instead of once per sample. Safe for concurrent use.
func (p *Plan) ModifyGrid(x0, z0, step float64, n int, heights []float64, surface []uint8) {
	g := p.grade
	bs := int(gridBlockM / step) // samples per block side
	if bs < 2 {
		// Coarse LODs: few samples, nothing to share.
		for j := range n {
			z := z0 + float64(j)*step
			for i := range n {
				x := x0 + float64(i)*step
				k := j*n + i
				if c := g.cellAt(x, z); c != nil {
					q := Vec2{x, z}
					h, sf := p.gradeIn(c, q, heights[k], true)
					heights[k], surface[k] = h, uint8(sf)
				} else {
					surface[k] = uint8(SurfaceNatural)
				}
			}
		}
		return
	}
	sc := gridScratchPool.Get().(*gridScratch)
	defer gridScratchPool.Put(sc)
	for bj := 0; bj < n; bj += bs {
		for bi := 0; bi < n; bi += bs {
			i1, j1 := min(bi+bs, n), min(bj+bs, n)
			// Block centre and radius (half diagonal) in world space.
			cx := x0 + float64(bi+i1-1)*step/2
			cz := z0 + float64(bj+j1-1)*step/2
			r := math.Hypot(float64(i1-1-bi)*step, float64(j1-1-bj)*step)/2 + filterEps
			used := 0
			for j := bj; j < j1; j++ {
				z := z0 + float64(j)*step
				for i := bi; i < i1; i++ {
					x := x0 + float64(i)*step
					k := j*n + i
					c := g.cellAt(x, z)
					if c == nil {
						surface[k] = uint8(SurfaceNatural)
						continue
					}
					var fc *gradeCell
					for u := range used {
						if sc.cells[u].src == c {
							fc = &sc.cells[u].dst
							break
						}
					}
					if fc == nil {
						if used == len(sc.cells) { // a block spans at most 2x2 cells (bs*step <= cell)
							h, sf := p.gradeIn(c, Vec2{x, z}, heights[k], true)
							heights[k], surface[k] = h, uint8(sf)
							continue
						}
						e := &sc.cells[used]
						used++
						e.src = c
						p.filterCell(&e.dst, c, Vec2{cx, cz}, r)
						fc = &e.dst
					}
					h, sf := p.gradeIn(fc, Vec2{x, z}, heights[k], true)
					heights[k], surface[k] = h, uint8(sf)
				}
			}
			for u := range used {
				sc.cells[u].src = nil
			}
		}
	}
}

// filterCell copies into dst the features of src that can influence any
// point within distance r of centre (all reach tests are conservative, and
// every distance function used is 1-Lipschitz), preserving their order.
// Features left out contribute exactly nothing to heightIn / surfaceIn for
// such points, so results are unchanged bit for bit.
func (p *Plan) filterCell(dst, src *gradeCell, centre Vec2, r float64) {
	g := p.grade
	dst.pads = dst.pads[:0]
	pads := src.pads
	if len(pads) > maxCellPads {
		pads = pads[:maxCellPads] // heightIn only looks at the first maxCellPads
	}
	for _, i := range pads {
		// pad weight vanishes at padBlend from the core; the lock zone at
		// 1.5 m from the footprint, which lies inside the core.
		if g.pads[i].core.SignedDist(centre)-r < padBlend {
			dst.pads = append(dst.pads, i)
		}
	}
	dst.drives = dst.drives[:0]
	for _, i := range src.drives {
		if p.drives[i].box.SignedDist(centre)-r < driveBlend {
			dst.drives = append(dst.drives, i)
		}
	}
	dst.lots = dst.lots[:0]
	for _, i := range src.lots {
		if p.lots[i].Box.SignedDist(centre)-r < 0 {
			dst.lots = append(dst.lots, i)
		}
	}
	dst.segs = dst.segs[:0]
	for _, sr := range src.segs {
		rd := p.roads[sr.Road]
		reach := rd.HalfCorridor() + roadBlend + segBlend
		if d, _ := segDist(centre, rd.Pts[sr.Seg], rd.Pts[sr.Seg+1]); d-r < reach {
			dst.segs = append(dst.segs, sr)
		}
	}
	dst.bulbs = dst.bulbs[:0]
	for _, ri := range src.bulbs {
		rd := p.roads[ri]
		if centre.Dist(rd.Pts[len(rd.Pts)-1])-r < rd.bulbOuter()+roadBlend {
			dst.bulbs = append(dst.bulbs, ri)
		}
	}
}
