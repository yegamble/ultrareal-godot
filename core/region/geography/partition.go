package geography

import (
	"context"
	"math"

	"ultrareal/core/seed"
)

// partition works entirely in row-major cell indices. Land outside the
// largest connected component has no overland route to a capital.
func partition(ctx context.Context, seedValue uint64, n int, cells []Cell) (division, error) {
	if err := ctx.Err(); err != nil {
		return division{}, err
	}
	d := division{
		countries: make([]int, len(cells)),
		provinces: make([]int, len(cells)),
		parent:    make([]int, len(cells)),
	}
	for i := range d.parent {
		d.parent[i] = -1
	}
	// Reuse component labels and the breadth-first queue in the two floods.
	scratch := make([]int, len(cells))
	mainland, area := largestLand(n, cells, d.countries, scratch)
	if area == 0 {
		return d, nil
	}
	d.seats = pickCentres(seedValue, n, cells, d.countries, mainland, area, nil)
	clear(d.countries)
	if len(d.seats) == 0 {
		return d, nil
	}
	if err := flood(ctx, n, cells, d.seats, nil, d.countries, d.parent, scratch); err != nil {
		return division{}, err
	}
	var sizes [5]int
	for _, country := range d.countries {
		sizes[country]++
	}
	// The capital always anchors the first province in its country.
	for i, seat := range d.seats {
		hubs := pickCentres(seedValue, n, cells, d.countries, i+1, sizes[i+1], []int{seat})
		d.centres = append(d.centres, hubs...)
	}
	if err := flood(ctx, n, cells, d.centres, d.countries, d.provinces, nil, scratch); err != nil {
		return division{}, err
	}
	return d, nil
}

// adjacent enumerates four-way neighbours in row-major order.
func adjacent(n, i int) ([4]int, int) {
	var next [4]int
	k := 0
	if i >= n {
		next[k], k = i-n, k+1
	}
	if i%n != 0 {
		next[k], k = i-1, k+1
	}
	if i%n != n-1 {
		next[k], k = i+1, k+1
	}
	if i+n < n*n {
		next[k], k = i+n, k+1
	}
	return next, k
}

func largestLand(n int, cells []Cell, label, queue []int) (largest, size int) {
	for i, c := range cells {
		if c.Wet || label[i] != 0 {
			continue
		}
		q := append(queue[:0], i)
		label[i] = i + 1
		for j := 0; j < len(q); j++ {
			neighbours, count := adjacent(n, q[j])
			for _, v := range neighbours[:count] {
				if !cells[v].Wet && label[v] == 0 {
					label[v] = i + 1
					q = append(q, v)
				}
			}
		}
		if len(q) > size { // equal areas prefer the first component
			largest, size = i+1, len(q)
		}
	}
	return largest, size
}

// pickCentres either selects national capitals or adds hubs around an
// existing capital. Separation scales with the square root of land area.
// Capping the distance bonus keeps remote cliffs from beating fertile sites.
func pickCentres(s uint64, n int, cells []Cell, labels []int, region, area int, chosen []int) []int {
	target, spacing2 := min(4, 2+area/1024), max(9, area/9)
	if len(chosen) > 0 {
		target, spacing2 = min(3, 1+area/24), max(4, area/10)
	}
	for len(chosen) < target {
		best, score := -1, math.MinInt
		var tie uint64
		for i, c := range cells {
			if labels[i] != region || c.SlopePermille > 180 {
				continue
			}
			dist2 := 3 * spacing2
			for _, j := range chosen {
				dx, dz := i%n-j%n, i/n-j/n
				dist2 = min(dist2, dx*dx+dz*dz)
			}
			if dist2 < spacing2 {
				continue
			}
			quality := c.Fertility - 6*c.SlopePermille + dist2*400/spacing2
			neighbours, count := adjacent(n, i)
			fresh := c.River
			for _, v := range neighbours[:count] {
				fresh = fresh || cells[v].River
				if labels[v] == region && cells[v].SlopePermille <= 180 {
					quality += 125 // potential corridors
				}
			}
			if fresh {
				quality += 200
			}
			if quality < score {
				continue
			}
			key := seed.Derive2(s, seed.Regions, 0x73656174, int64(i)) // "seat"
			if quality > score || key < tie {
				best, score, tie = i, quality, key
			}
		}
		if best < 0 {
			break
		}
		chosen = append(chosen, best)
	}
	return chosen
}

// A level step costs 100. A 25 m climb doubles it, and crossing a
// river costs four more steps. The slope term also penalises travelling
// along the steep side of a ridge. Costs are symmetric.
func stepCost(a, b Cell) int {
	cost := 100 + (a.SlopePermille+b.SlopePermille)/2 + max(a.HeightDM-b.HeightDM, b.HeightDM-a.HeightDM)*2/5
	if a.River != b.River {
		cost += 200
	}
	return cost
}

// Multi-source Dijkstra. The province pass can never cross a national
// boundary. Positive costs guarantee that every predecessor is settled
// before its child. On equal cost, keep the first settled predecessor.
func flood(ctx context.Context, n int, cells []Cell, sources, boundary, labels, parent, dist []int) error {
	for i := range dist {
		dist[i] = math.MaxInt
	}
	q := make(frontier, 0, 8*n)
	for j, i := range sources {
		dist[i], labels[i] = 0, j+1
		if parent != nil {
			parent[i] = i
		}
		q.push(arrival{0, i})
	}
	for k := 0; len(q) > 0; k++ {
		if k%512 == 0 && ctx.Err() != nil {
			return ctx.Err()
		}
		a := q.pop()
		i := a.cell
		if a.cost != dist[i] {
			continue
		}
		neighbours, count := adjacent(n, i)
		for _, v := range neighbours[:count] {
			if cells[v].Wet || (boundary != nil && boundary[i] != boundary[v]) {
				continue
			}
			cost := a.cost + stepCost(cells[i], cells[v])
			if cost < dist[v] {
				dist[v], labels[v] = cost, labels[i]
				if parent != nil {
					parent[v] = i
				}
				q.push(arrival{cost, v})
			}
		}
	}
	return ctx.Err()
}

// Typed binary heap, so relaxing a cell does not allocate.
type arrival struct{ cost, cell int }
type frontier []arrival

func (a arrival) less(b arrival) bool {
	return a.cost < b.cost || a.cost == b.cost && a.cell < b.cell
}

func (f *frontier) push(a arrival) {
	q := append(*f, a)
	i := len(q) - 1
	for i > 0 && a.less(q[(i-1)/2]) {
		q[i] = q[(i-1)/2]
		i = (i - 1) / 2
	}
	q[i] = a
	*f = q
}

func (f *frontier) pop() arrival {
	q := *f
	top, last := q[0], q[len(q)-1]
	q = q[:len(q)-1]
	if len(q) > 0 {
		i := 0
		for 2*i+1 < len(q) {
			j := 2*i + 1
			if j+1 < len(q) && q[j+1].less(q[j]) {
				j++
			}
			if !q[j].less(last) {
				break
			}
			q[i], i = q[j], j
		}
		q[i] = last
	}
	*f = q
	return top
}
