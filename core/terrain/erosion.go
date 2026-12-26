package terrain

import (
	"math"
)

// Erosion regions.
//
// Region (rx, rz) is a blend node at world (rx+0.5, rz+0.5)*RegionSize. Its
// blend weight is non-zero within ±RegionSize of the node, so it computes a
// window of 2*RegionSize plus regionPadM of padding on every side (the
// padding absorbs boundary effects of the simulation, its values are never
// used). Every point is covered by 2x2 regions whose weights sum to 1.
const (
	// RegionSize is the spacing of erosion regions in meters.
	RegionSize = 2048.0
	// DefaultRegionCell is the default erosion grid resolution in meters.
	DefaultRegionCell = 16.0
	regionPadM        = 512.0
	// flowUnit is the area unit of the flow field: one 16 m cell.
	flowUnit = 256.0
)

// regionGrid is the erosion grid geometry shared by all regions of a world.
type regionGrid struct {
	cell float64 // node spacing (m)
	pad  int     // padding nodes per side
	n    int     // nodes per side
}

func newRegionGrid(cell float64) regionGrid {
	pad := int(regionPadM / cell)
	return regionGrid{cell: cell, pad: pad, n: int(2*RegionSize/cell) + 2*pad + 1}
}

// origin returns the world position of node (0,0) of region (rx, rz).
func (g regionGrid) origin(rx, rz int64) (float64, float64) {
	cx := (float64(rx) + 0.5) * RegionSize
	cz := (float64(rz) + 0.5) * RegionSize
	off := RegionSize + float64(g.pad)*g.cell
	return cx - off, cz - off
}

type region struct {
	regionGrid
	rx, rz int64
	x0, z0 float64   // world position of node (0,0)
	height []float32 // eroded ground height (base after erosion and infill)
	flow   []float32 // log2(upstream area in 16 m cells)
	fill   []float32 // depression depth: water surface - eroded ground (>= 0)
	// inland is 1 on (and one node around) ground that lies below sea level
	// but is not connected to the open sea inside the window: such basins
	// are not sea. nil when the region has none.
	inland []float32
}

// catmull-rom weights for fractional position t.
func crWeights(t float64) (w0, w1, w2, w3 float64) {
	t2 := t * t
	t3 := t2 * t
	w0 = 0.5 * (-t3 + 2*t2 - t)
	w1 = 0.5 * (3*t3 - 5*t2 + 2)
	w2 = 0.5 * (-3*t3 + 4*t2 + t)
	w3 = 0.5 * (t3 - t2)
	return
}

// interp returns bicubic (Catmull-Rom) interpolation of height, flow,
// fill (depth of standing water above the eroded ground) and the inland
// basin mask (0 where the region has none).
func (r *region) interp(x, z float64) (height, flow, fill, inland float64) {
	gx := (x - r.x0) / r.cell
	gz := (z - r.z0) / r.cell
	fx, fz := math.Floor(gx), math.Floor(gz)
	ix, iz := int(fx), int(fz)
	if ix < 1 || iz < 1 || ix > r.n-3 || iz > r.n-3 {
		// Outside the interpolable area: cannot happen for points with
		// non-zero blend weight; be safe.
		ix = max(1, min(r.n-3, ix))
		iz = max(1, min(r.n-3, iz))
	}
	ax0, ax1, ax2, ax3 := crWeights(gx - fx)
	az := [4]float64{}
	az[0], az[1], az[2], az[3] = crWeights(gz - fz)
	for j := 0; j < 4; j++ {
		row := (iz-1+j)*r.n + ix - 1
		d := r.height[row : row+4 : row+4]
		f := r.flow[row : row+4 : row+4]
		l := r.fill[row : row+4 : row+4]
		dv := ax0*float64(d[0]) + ax1*float64(d[1]) + ax2*float64(d[2]) + ax3*float64(d[3])
		fv := ax0*float64(f[0]) + ax1*float64(f[1]) + ax2*float64(f[2]) + ax3*float64(f[3])
		lv := ax0*float64(l[0]) + ax1*float64(l[1]) + ax2*float64(l[2]) + ax3*float64(l[3])
		height += az[j] * dv
		flow += az[j] * fv
		fill += az[j] * lv
		if r.inland != nil {
			m := r.inland[row : row+4 : row+4]
			inland += az[j] * (ax0*float64(m[0]) + ax1*float64(m[1]) + ax2*float64(m[2]) + ax3*float64(m[3]))
		}
	}
	return
}

// d8 neighbour offsets and distances (in cells).
var (
	d8dx   = [8]int{1, 1, 0, -1, -1, -1, 0, 1}
	d8dz   = [8]int{0, 1, 1, 1, 0, -1, -1, -1}
	d8dist = [8]float64{1, math.Sqrt2, 1, math.Sqrt2, 1, math.Sqrt2, 1, math.Sqrt2}
)

// eroder holds the scratch buffers of one region computation.
type eroder struct {
	n      int
	cell   float64
	h      []float64 // current height
	hf     []float64 // depression-filled routing surface
	tmp    []float64
	jit    []float64 // routing jitter (m)
	recv   []int32   // receiver index, or self for outlets
	rdist  []float64
	order  []int32 // nodes in ascending hf (topological, outlets first)
	area   []float64
	parent []int32 // node that flooded this node in route
	closed []bool
	outlet []bool
	heap   nodeHeap
}

func newEroder(n int, cell float64) *eroder {
	nn := n * n
	return &eroder{
		n: n, cell: cell, h: make([]float64, nn), hf: make([]float64, nn), tmp: make([]float64, nn), jit: make([]float64, nn),
		recv: make([]int32, nn), rdist: make([]float64, nn), order: make([]int32, 0, nn),
		area: make([]float64, nn), parent: make([]int32, nn), closed: make([]bool, nn), outlet: make([]bool, nn),
		heap: nodeHeap{k: make([]float64, 0, 4*n), i: make([]int32, 0, 4*n)},
	}
}

// computeRegion runs the erosion simulation for one region. It is a pure
// function of (params, rx, rz).
func (g *Generator) computeRegion(rx, rz int64) *region {
	p := &g.p
	gr := p.grid
	n, cell := gr.n, gr.cell
	x0, z0 := gr.origin(rx, rz)
	r := &region{regionGrid: gr, rx: rx, rz: rz, x0: x0, z0: z0,
		height: make([]float32, n*n), flow: make([]float32, n*n), fill: make([]float32, n*n)}
	e := newEroder(n, cell)
	for j := 0; j < n; j++ {
		z := z0 + float64(j)*cell
		for i := 0; i < n; i++ {
			e.h[j*n+i] = p.base(x0+float64(i)*cell, z)
		}
	}

	// Outlets: the window border and the sea. Small enclosed basins below
	// sea level are not sea (see markSea): they route like any depression
	// (filled to their spill level: lakes).
	for j := 0; j < n; j++ {
		for i := 0; i < n; i++ {
			k := j*n + i
			e.outlet[k] = i == 0 || j == 0 || i == n-1 || j == n-1
		}
	}
	if p.hasSea {
		r.inland = e.markSea(gr.pad)
	}

	// Routing jitter: a small deterministic perturbation of the routing
	// surface breaks the straight, grid-aligned flow paths D8 produces on
	// smooth slopes and flats, giving meandering networks.
	for j := 0; j < n; j++ {
		z := z0 + float64(j)*cell
		for i := 0; i < n; i++ {
			x := x0 + float64(i)*cell
			e.jit[j*n+i] = 0.5*gnoise(p.sJitter, x/56, z/56) + 0.25*gnoise(p.sJitter+1, x/23, z/23)
		}
	}

	cellArea := cell * cell
	for it := 0; it < p.erodeIters; it++ {
		e.route(1e-3, 1)
		e.accumulate(cellArea * p.rain)
		e.streamPower(p.streamK, 0.5)
		e.thermal(p.talus*cell, p.thermalRate)
		e.diffuse(p.diffusion)
	}
	// Final routing without epsilon and jitter: flat lake surfaces.
	e.route(0, 0)
	e.accumulate(cellArea / flowUnit)
	for k := range e.h {
		// Sediment infill: depressions are partly filled (flat alluvial
		// floors); only the remaining depth holds standing water. The
		// spill level hf is unchanged by filling below it.
		fill := e.hf[k] - e.h[k]
		if e.outlet[k] || fill < 0 {
			fill = 0
		}
		h := e.h[k] + p.infill*fill
		if p.crossing {
			// The mountain catchments cut deep gullies. Restore the
			// alluvial floor after erosion on the same regional grid,
			// feathering the deposit into the surrounding foothills.
			x, z := x0+float64(k%n)*cell, z0+float64(k/n)*cell
			if _, low := p.profile(x, z); low > 0 {
				h += low * (p.valleyFloor(x, z) - p.seaOffset - h)
			}
		}
		r.height[k] = float32(h)
		r.flow[k] = float32(math.Log2(e.area[k]))
		r.fill[k] = float32((1 - p.infill) * fill)
	}
	return r
}

// markSea decides which nodes below sea level are sea (outlets) and
// returns the inland mask (enclosed basins, dilated by one node), or nil if
// there are none.
//
// A connected component (8-neighbourhood) of nodes below sea level is an
// inland basin when it does not touch the window border and its bounding
// box is narrower than maxSpan nodes on both axes; every other component is
// sea. Every region whose blend weight reaches a node of such a basin holds
// the whole basin inside its window (the window extends maxSpan = padding
// beyond the weighted area), so all regions agree on it and the blended
// result has no seams. Larger enclosed basins stay sea (this cannot be
// decided consistently within one window). Flood fills in index order:
// deterministic.
func (e *eroder) markSea(maxSpan int) []float32 {
	n := e.n
	var inland []float32
	queue := e.order[:0]
	for seed := range e.h {
		if e.closed[seed] || e.h[seed] >= 0 {
			continue
		}
		queue = append(queue[:0], int32(seed))
		e.closed[seed] = true
		i0, j0, i1, j1 := n, n, -1, -1
		for q := 0; q < len(queue); q++ {
			c := int(queue[q])
			ci, cj := c%n, c/n
			i0, i1, j0, j1 = min(i0, ci), max(i1, ci), min(j0, cj), max(j1, cj)
			for d := 0; d < 8; d++ {
				i, j := ci+d8dx[d], cj+d8dz[d]
				if i < 0 || j < 0 || i >= n || j >= n {
					continue
				}
				k := j*n + i
				if !e.closed[k] && e.h[k] < 0 {
					e.closed[k] = true
					queue = append(queue, int32(k))
				}
			}
		}
		enclosed := i0 > 0 && j0 > 0 && i1 < n-1 && j1 < n-1 && i1-i0 < maxSpan && j1-j0 < maxSpan
		if !enclosed {
			for _, c := range queue {
				e.outlet[c] = true
			}
			continue
		}
		if inland == nil {
			inland = make([]float32, n*n)
		}
		for _, c := range queue {
			ci, cj := int(c)%n, int(c)/n
			for dj := -1; dj <= 1; dj++ {
				for di := -1; di <= 1; di++ {
					inland[(cj+dj)*n+ci+di] = 1 // enclosed: never on the border
				}
			}
		}
	}
	e.order = queue[:0]
	clear(e.closed)
	return inland
}

// route computes the depression-filled surface hf (priority flood with
// epsilon gradient), D8 steepest-descent receivers on hf and the node order
// (ascending hf: every receiver precedes its donors).
func (e *eroder) route(eps, jitter float64) {
	n := e.n
	clear(e.closed)
	e.order = e.order[:0]
	e.heap.reset()
	hj := e.tmp
	for k := range e.h {
		hj[k] = e.h[k] + jitter*e.jit[k]
	}
	for k := range e.h {
		if e.outlet[k] {
			e.hf[k] = hj[k]
			e.closed[k] = true
			e.heap.push(e.hf[k], int32(k))
		}
	}
	for e.heap.len() > 0 {
		c := e.heap.pop()
		e.order = append(e.order, c)
		ci, cj := int(c)%n, int(c)/n
		hc := e.hf[c]
		for d := 0; d < 8; d++ {
			i, j := ci+d8dx[d], cj+d8dz[d]
			if i < 0 || j < 0 || i >= n || j >= n {
				continue
			}
			k := j*n + i
			if e.closed[k] {
				continue
			}
			e.closed[k] = true
			e.parent[k] = c
			e.hf[k] = math.Max(hj[k], hc+eps*d8dist[d])
			e.heap.push(e.hf[k], int32(k))
		}
	}
	// Receivers: steepest descent on hf.
	for k := range e.h {
		if e.outlet[k] {
			e.recv[k] = int32(k)
			e.rdist[k] = 1
			continue
		}
		ci, cj := k%n, k/n
		best, bestS, bestD := int32(k), 0.0, 1.0
		for d := 0; d < 8; d++ {
			i, j := ci+d8dx[d], cj+d8dz[d]
			if i < 0 || j < 0 || i >= n || j >= n {
				continue
			}
			kk := j*n + i
			s := (e.hf[k] - e.hf[kk]) / d8dist[d]
			if s > bestS {
				best, bestS, bestD = int32(kk), s, d8dist[d]
			}
		}
		if best == int32(k) {
			// Flat surface (eps == 0 inside a filled lake): drain to the
			// node that flooded us; it precedes us in order, so the
			// receiver graph stays acyclic.
			pk := e.parent[k]
			best = pk
			dx, dz := int(pk)%n-ci, int(pk)/n-cj
			bestD = math.Sqrt(float64(dx*dx + dz*dz))
		}
		e.recv[k] = best
		e.rdist[k] = bestD * e.cell
	}
}

// accumulate computes upstream area (in units of a per cell) with multiple
// flow directions: each node passes its area to all lower neighbours on the
// routing surface, weighted by slope^1.5 (Freeman-style MFD). Processing in
// descending order guarantees donors are finished before receivers.
func (e *eroder) accumulate(a float64) {
	n := e.n
	for k := range e.area {
		e.area[k] = a
	}
	var w [8]float64
	for q := len(e.order) - 1; q >= 0; q-- {
		k := int(e.order[q])
		if e.outlet[k] {
			continue
		}
		ci, cj := k%n, k/n
		total := 0.0
		for d := 0; d < 8; d++ {
			w[d] = 0
			i, j := ci+d8dx[d], cj+d8dz[d]
			if i < 0 || j < 0 || i >= n || j >= n {
				continue
			}
			kk := j*n + i
			if dh := e.hf[k] - e.hf[kk]; dh > 0 {
				s := dh / d8dist[d]
				w[d] = s * math.Sqrt(s)
				total += w[d]
			}
		}
		ak := e.area[k]
		if total == 0 {
			if r := int(e.recv[k]); r != k {
				e.area[r] += ak
			}
			continue
		}
		inv := ak / total
		for d := 0; d < 8; d++ {
			if w[d] > 0 {
				e.area[(cj+d8dz[d])*n+ci+d8dx[d]] += w[d] * inv
			}
		}
	}
}

// streamPower applies one implicit step of dh/dt = -K A^m S (n = 1)
// (Braun & Willett 2013). Nodes inside depressions (below their receiver)
// are not eroded.
func (e *eroder) streamPower(k, m float64) {
	for _, c := range e.order {
		r := e.recv[c]
		if r == c {
			continue
		}
		hr := e.h[r]
		if e.h[c] <= hr {
			continue
		}
		f := k * math.Pow(e.area[c], m) / e.rdist[c]
		e.h[c] = (e.h[c] + f*hr) / (1 + f)
	}
}

// thermal moves material down slopes steeper than the talus angle
// (maxDiff = talus height difference per cell). Jacobi update: deterministic
// and independent of traversal order.
func (e *eroder) thermal(maxDiff, rate float64) {
	n := e.n
	t := e.tmp
	copy(t, e.h)
	for j := 1; j < n-1; j++ {
		for i := 1; i < n-1; i++ {
			k := j*n + i
			if e.outlet[k] {
				continue
			}
			hk := e.h[k]
			for _, kk := range [4]int{k + 1, k - 1, k + n, k - n} {
				d := hk - e.h[kk]
				if d > maxDiff {
					mv := (d - maxDiff) * rate * 0.25
					t[k] -= mv
					if !e.outlet[kk] {
						t[kk] += mv
					}
				}
			}
		}
	}
	copy(e.h, t)
}

// diffuse applies explicit linear hillslope diffusion (soil creep).
func (e *eroder) diffuse(kd float64) {
	if kd <= 0 {
		return
	}
	n := e.n
	t := e.tmp
	copy(t, e.h)
	for j := 1; j < n-1; j++ {
		for i := 1; i < n-1; i++ {
			k := j*n + i
			if e.outlet[k] {
				continue
			}
			lap := e.h[k+1] + e.h[k-1] + e.h[k+n] + e.h[k-n] - 4*e.h[k]
			t[k] = e.h[k] + kd*lap
		}
	}
	copy(e.h, t)
}

// nodeHeap is a binary min-heap of (key, index) with index tie-break, so the
// pop order is fully deterministic.
type nodeHeap struct {
	k []float64
	i []int32
}

func (h *nodeHeap) reset()   { h.k, h.i = h.k[:0], h.i[:0] }
func (h *nodeHeap) len() int { return len(h.k) }

func (h *nodeHeap) less(a, b int) bool {
	if h.k[a] != h.k[b] {
		return h.k[a] < h.k[b]
	}
	return h.i[a] < h.i[b]
}

func (h *nodeHeap) swap(a, b int) {
	h.k[a], h.k[b] = h.k[b], h.k[a]
	h.i[a], h.i[b] = h.i[b], h.i[a]
}

func (h *nodeHeap) push(k float64, i int32) {
	h.k = append(h.k, k)
	h.i = append(h.i, i)
	c := len(h.k) - 1
	for c > 0 {
		p := (c - 1) / 2
		if !h.less(c, p) {
			break
		}
		h.swap(c, p)
		c = p
	}
}

func (h *nodeHeap) pop() int32 {
	top := h.i[0]
	last := len(h.k) - 1
	h.swap(0, last)
	h.k, h.i = h.k[:last], h.i[:last]
	c := 0
	for {
		l := 2*c + 1
		if l >= last {
			break
		}
		m := l
		if r := l + 1; r < last && h.less(r, l) {
			m = r
		}
		if !h.less(m, c) {
			break
		}
		h.swap(c, m)
		c = m
	}
	return top
}
