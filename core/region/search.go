package region

import (
	"container/heap"
	"context"
	"fmt"
	"math"
	"slices"

	"ultrareal/core/terrain"
)

// Reuse the labels across searches. An indexed heap has at most one
// entry per vertex, including for the multi-source outside approach.
type routeNode struct {
	index, previous, slot int
	cost, priority        int64
	height                float64
	search                uint32
	wet, bank             bool
	checked, blocked      uint8 // direction masks for fine reserve checks
}

type frontier []*routeNode

func (q frontier) Len() int { return len(q) }
func (q frontier) Less(i, j int) bool {
	a, b := q[i], q[j]
	return a.priority < b.priority || a.priority == b.priority && a.index < b.index
}
func (q frontier) Swap(i, j int) {
	q[i], q[j] = q[j], q[i]
	q[i].slot, q[j].slot = i, j
}
func (q *frontier) Push(x any) {
	n := x.(*routeNode)
	n.slot = len(*q)
	*q = append(*q, n)
}
func (q *frontier) Pop() any {
	last := len(*q) - 1
	n := (*q)[last]
	*q = (*q)[:last]
	n.slot = -1
	return n
}

func boundary(i int) bool {
	return i < routeSide || i >= routeSide*(routeSide-1) || i%routeSide == 0 || i%routeSide == routeSide-1
}

func (r *Router) relax(i, from int, cost int64, goals []int) {
	n := &r.nodes[i]
	if n.search == r.search && n.cost <= cost {
		return
	}
	x, z := i%routeSide, i/routeSide
	near := routeSide * routeSide * 2
	for _, goal := range goals {
		dx, dz := x-goal%routeSide, z-goal/routeSide
		near = min(near, dx*dx+dz*dz)
	}
	n.previous, n.cost = from, cost
	n.priority = cost + int64(math.Sqrt(float64(near))*(routeStep*1000))
	if n.search == r.search {
		heap.Fix(&r.open, n.slot)
	} else {
		n.search = r.search
		heap.Push(&r.open, n)
	}
}

// Round each charge upward to millimetres. This keeps the floor of
// straight-line distance admissible and consistent even on diagonal runs.
func charge(a, b *routeNode, diagonal bool) (int64, bool) {
	length := float64(routeStep)
	if diagonal {
		length *= math.Sqrt2
	}
	rise := math.Abs(a.height - b.height)
	if rise > 0.12*length {
		return 0, false
	}
	grade := rise / length
	factor := 1.0
	if a.bank || b.bank {
		factor += 2
	}
	return int64(math.Ceil(length * 1000 * (factor + 40*grade*grade))), true
}

// Reverse directions are complementary (d and 7-d).
func offsets() [8]int {
	return [8]int{-routeSide - 1, -routeSide, -routeSide + 1, -1, 1, routeSide - 1, routeSide, routeSide + 1}
}

func (r *Router) expand(n *routeNode, goals []int) {
	i := n.index
	edge := boundary(i)
	for d, delta := range offsets() {
		diagonal := d == 0 || d == 2 || d == 5 || d == 7
		// Only an inward normal step may leave a boundary source.
		if edge && (diagonal || (i%routeSide == 0 && delta != 1) ||
			(i%routeSide == routeSide-1 && delta != -1) ||
			(i < routeSide && delta != routeSide) ||
			(i >= routeSide*(routeSide-1) && delta != -routeSide)) {
			continue
		}
		j := i + delta
		if boundary(j) || n.blocked&(1<<d) != 0 || r.nodes[j].wet {
			continue
		}
		if diagonal {
			dx := j%routeSide - i%routeSide
			if r.nodes[i+dx].wet || r.nodes[j-dx].wet {
				continue
			}
		}
		if cost, ok := charge(n, &r.nodes[j], diagonal); ok {
			r.relax(j, i, n.cost+cost, goals)
		}
	}
}

// A negative start seeds one frontier with all dry, non-corner boundary
// sources. The first popped goal therefore minimizes over both endpoints.
func (r *Router) shortest(ctx context.Context, start int, goals []int) ([]Point, int64, error) {
	if err := ctx.Err(); err != nil {
		return nil, 0, err
	}
	r.search++
	r.open = r.open[:0]
	if start >= 0 {
		r.relax(start, -1, 0, goals)
	} else {
		for i := 1; i < routeSide-1; i++ {
			for _, k := range [...]int{i, i * routeSide, (i+1)*routeSide - 1, routeSide*(routeSide-1) + i} {
				if !r.nodes[k].wet {
					r.relax(k, -1, 0, goals)
				}
			}
		}
	}
	for len(r.open) > 0 {
		if r.used%256 == 0 {
			if err := ctx.Err(); err != nil {
				return nil, 0, err
			}
		}
		if r.used >= routeCap {
			return nil, 0, ErrBudget
		}
		n := heap.Pop(&r.open).(*routeNode)
		r.used++
		if slices.Contains(goals, n.index) {
			var path []Point
			for k := n.index; k >= 0; k = r.nodes[k].previous {
				path = append(path, vertex(k))
			}
			slices.Reverse(path)
			return path, n.cost, nil
		}
		r.expand(n, goals)
	}
	return nil, 0, ErrNoRoute
}

// Validate only candidate paths at metre resolution. Removing all failed
// undirected edges and retrying still finds the shortest feasible route.
// Successful checks are shared across retries as well.
func (r *Router) corridor(ctx context.Context, start int, goals []int) ([]Point, int64, error) {
	for {
		path, cost, err := r.shortest(ctx, start, goals)
		if err != nil {
			return nil, 0, err
		}
		valid := true
		for i, b := range path[1:] {
			if err := ctx.Err(); err != nil {
				return nil, 0, err
			}
			a := path[i]
			u, v := a.index(), b.index()
			offset := offsets()
			d := slices.Index(offset[:], v-u)
			fwd, back := uint8(1<<d), uint8(1<<(7-d))
			if r.nodes[u].checked&fwd != 0 {
				continue
			}
			dry, err := r.dryReserve(ctx, a, b)
			if err != nil {
				return nil, 0, fmt.Errorf("reserve %+v to %+v: %w", a, b, err)
			}
			r.nodes[u].checked |= fwd
			r.nodes[v].checked |= back
			if !dry {
				r.nodes[u].blocked |= fwd
				r.nodes[v].blocked |= back
				valid = false
			}
		}
		if valid {
			return path, cost, nil
		}
	}
}

// Across the 14.2 m collector reserve use 16 intervals, including both
// outer edges and the centreline. A diagonal step needs 12 intervals.
const reserveMax = 17 * 13

type reserveSamples struct {
	x, z [reserveMax]float64
	data [reserveMax]terrain.Sample
}

func (r *Router) dryReserve(ctx context.Context, a, b Point) (bool, error) {
	// The same sample positions must result whichever direction is tested first.
	if a.index() > b.index() {
		a, b = b, a
	}
	dx, dz := float64(b.X-a.X), float64(b.Z-a.Z)
	length := math.Sqrt(dx*dx + dz*dz)
	n := int(math.Ceil(length))
	buf := &r.reserve
	k := 0
	for i := 0; i <= n; i++ {
		t := float64(i) / float64(n)
		for j := -8; j <= 8; j++ {
			s := 7.1 * float64(j) / (8 * length)
			buf.x[k] = float64(a.X) + t*dx - s*dz
			buf.z[k] = float64(a.Z) + t*dz + s*dx
			k++
		}
	}
	strip, err := r.g.SamplePoints(ctx, buf.x[:k], buf.z[:k], buf.data[:k])
	if err != nil {
		return false, err
	}
	for _, s := range strip {
		if r.g.Wet(s) {
			return false, nil
		}
	}
	return true, nil
}
