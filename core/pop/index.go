package pop

import (
	"math"
)

// Resident index: active-set selection must find every visible person
// within the detail radius without evaluating the whole population. Each
// resident has one entry that bounds where they can be until the entry
// expires: a centre (their plan position when the entry was made), a radius
// rho and an expiry time. A stay keeps a person at one spot until the next
// plan segment, so its entry lasts the whole stay with a tiny radius; a walk
// moves at most speed x time, so its entry lasts until the walker could have
// covered walkWindowM metres (or the segment ends). People off the map
// (away) are counted but not bucketed. Entries live in a hash grid of
// idxCell cells (by centre); a min-heap on expiry finds the entries to
// renew at each selection. Selection then evaluates exactly only the
// people whose entry can reach the query circle, so its cost follows the
// number of people around the viewer, not the world population. Clock
// jumps, weather overrides and displacement changes alter plans globally
// (epoch change): the index is rebuilt from scratch then (one full pass,
// like the old per-selection scan).
const (
	idxCell     = 32.0 // m, grid cell
	walkWindowM = 24.0 // m a walker may cover before their entry is renewed
	idxMargin   = 1.0  // m, slack for a young child's offset and rounding
	rhoMax      = walkWindowM + idxMargin
)

type idxEntry struct {
	x, z  float64 // centre (plan position when made)
	rho   float64 // the person stays within rho of the centre until `until`
	until float64 // sim time the entry expires
	cell  int64   // packed cell key (valid while inGrid)
	prev  int32   // grid chain links (resident indices), -1 none
	next  int32
	hpos  int32 // heap position
	away  bool  // off the map until `until`
	grid  bool  // linked into the grid
}

type resIndex struct {
	e     []idxEntry
	head  []int32
	mask  int64
	heap  []int32 // residents, min-heap on e[res].until
	away  int     // entries flagged away
	built bool
	epoch uint32
	due   []int32 // scratch: expired entries being renewed
}

func newResIndex(n int) resIndex {
	size := 1024
	for size < n/2 {
		size <<= 1
	}
	ix := resIndex{e: make([]idxEntry, n), head: make([]int32, size), mask: int64(size - 1),
		heap: make([]int32, n), due: make([]int32, 0, 64)}
	for i := range ix.head {
		ix.head[i] = -1
	}
	for i := range ix.e {
		ix.e[i].prev, ix.e[i].next = -1, -1
		ix.heap[i] = int32(i)
		ix.e[i].hpos = int32(i)
	}
	return ix
}

func idxCellOf(x, z float64) (int64, int64) {
	return int64(math.Floor(x / idxCell)), int64(math.Floor(z / idxCell))
}

func packCell(cx, cz int64) int64 { return cx<<32 ^ (cz & 0xffffffff) }

func (ix *resIndex) bucket(cell int64) int64 {
	return (cell*-7046029254386353131 ^ cell>>29) & ix.mask
}

func (ix *resIndex) unlink(i int32) {
	e := &ix.e[i]
	if !e.grid {
		return
	}
	if e.prev >= 0 {
		ix.e[e.prev].next = e.next
	} else {
		ix.head[ix.bucket(e.cell)] = e.next
	}
	if e.next >= 0 {
		ix.e[e.next].prev = e.prev
	}
	e.prev, e.next, e.grid = -1, -1, false
}

func (ix *resIndex) link(i int32) {
	e := &ix.e[i]
	cx, cz := idxCellOf(e.x, e.z)
	e.cell = packCell(cx, cz)
	b := ix.bucket(e.cell)
	e.prev, e.next, e.grid = -1, ix.head[b], true
	if e.next >= 0 {
		ix.e[e.next].prev = i
	}
	ix.head[b] = i
}

// set replaces resident i's entry (heap position fixed by the caller).
func (ix *resIndex) set(i int32, x, z, rho, until float64, away, visible bool) {
	ix.unlink(i)
	e := &ix.e[i]
	if e.away {
		ix.away--
	}
	e.x, e.z, e.rho, e.until, e.away = x, z, rho, until, away
	if away {
		ix.away++
	}
	if visible {
		ix.link(i)
	}
}

// ---- heap on until

func (ix *resIndex) less(a, b int) bool { return ix.e[ix.heap[a]].until < ix.e[ix.heap[b]].until }

func (ix *resIndex) swap(a, b int) {
	ix.heap[a], ix.heap[b] = ix.heap[b], ix.heap[a]
	ix.e[ix.heap[a]].hpos = int32(a)
	ix.e[ix.heap[b]].hpos = int32(b)
}

func (ix *resIndex) up(j int) {
	for j > 0 {
		p := (j - 1) / 2
		if !ix.less(j, p) {
			return
		}
		ix.swap(j, p)
		j = p
	}
}

func (ix *resIndex) down(j int) {
	n := len(ix.heap)
	for {
		l := 2*j + 1
		if l >= n {
			return
		}
		m := l
		if r := l + 1; r < n && ix.less(r, l) {
			m = r
		}
		if !ix.less(m, j) {
			return
		}
		ix.swap(j, m)
		j = m
	}
}

func (ix *resIndex) fix(i int32) {
	j := int(ix.e[i].hpos)
	ix.up(j)
	ix.down(int(ix.e[i].hpos))
}

func (ix *resIndex) heapify() {
	for j := len(ix.heap)/2 - 1; j >= 0; j-- {
		ix.down(j)
	}
}

// ---- population side

// indexResident renews resident i's entry at sim time t. It reuses the
// resident's cached plan when it has one and plans into scratch otherwise.
func (p *Population) indexResident(i int, t float64) {
	ix := &p.idx
	off := p.m.sky.CalendarOffset()
	cal := t + off
	day := dayOf(cal)
	var pl *Plan
	if k := p.pidx[i]; k >= 0 && p.pc[k].ok && p.pc[k].day == day && p.pc[k].epoch == p.epoch {
		pl = &p.pc[k].plan
	} else {
		pl = &p.scratch
		if err := p.m.planDay(i, day, pl); err != nil {
			p.planErrs++
			ix.set(int32(i), 0, 0, 0, t, false, false) // retried at the next selection
			return
		}
	}
	st, err := p.m.stateIn(i, pl, cal)
	if err != nil {
		p.planErrs++
		ix.set(int32(i), 0, 0, 0, t, false, false)
		return
	}
	end := float64(day+1)*daySeconds + dayStartH*3600 // the plan day ends
	if st.Index+1 < pl.n {
		end = math.Min(end, pl.segs[st.Index+1].t0)
	}
	rho := idxMargin
	if st.Seg >= 0 && st.Speed > 0 {
		end = math.Min(end, cal+walkWindowM/st.Speed)
		rho += st.Speed * math.Max(0, end-cal)
	}
	ix.set(int32(i), st.Pos[0], st.Pos[2], rho, end-off, st.Away, !st.Away)
}

// refreshIndex brings every entry up to date for sim time t: a full
// rebuild after an epoch change, else only the expired entries.
func (p *Population) refreshIndex(t float64) {
	ix := &p.idx
	if !ix.built || ix.epoch != p.epoch {
		for i := range ix.e {
			p.indexResident(i, t)
		}
		ix.heapify()
		ix.built, ix.epoch = true, p.epoch
		return
	}
	ix.due = ix.due[:0]
	for len(ix.heap) > 0 && ix.e[ix.heap[0]].until <= t {
		i := ix.heap[0]
		ix.due = append(ix.due, i)
		// Park it at +Inf so the next root surfaces; renewed below.
		ix.e[i].until = math.Inf(1)
		ix.down(0)
	}
	for _, i := range ix.due {
		p.indexResident(int(i), t)
		ix.fix(i)
	}
}

// selectNear evaluates (consider) every resident whose entry can be
// within reach metres of the viewer.
func (p *Population) selectNear(simTime float64, v viewerPos, reach float64) {
	ix := &p.idx
	x, z := v.x, v.z
	R := reach + rhoMax
	cx0, cz0 := idxCellOf(x-R, z-R)
	cx1, cz1 := idxCellOf(x+R, z+R)
	for cz := cz0; cz <= cz1; cz++ {
		for cx := cx0; cx <= cx1; cx++ {
			want := packCell(cx, cz)
			for j := ix.head[ix.bucket(want)]; j >= 0; j = ix.e[j].next {
				e := &ix.e[j]
				if e.cell != want || math.Hypot(e.x-x, e.z-z) > reach+e.rho {
					continue
				}
				p.consider(int(j), simTime, v)
			}
		}
	}
}
