package geography

import (
	"context"
	"errors"
	"reflect"
	"slices"
	"testing"

	"ultrareal/core/seed"
)

func TestPartitionLand(t *testing.T) {
	const n = 8
	cells := make([]Cell, n*n)
	for i := range cells {
		cells[i].Wet = true
	}
	check := func(seats, area int) division {
		t.Helper()
		d, err := partition(t.Context(), 7, n, cells)
		if err != nil {
			t.Fatal(err)
		}
		got := 0
		for i, c := range d.countries {
			if c != 0 {
				got++
			} else if d.provinces[i] != 0 || d.parent[i] != -1 {
				t.Fatalf("stray province or parent at %d", i)
			}
		}
		if len(d.seats) != seats || got != area {
			t.Fatalf("got %d capitals covering %d cells, want %d covering %d", len(d.seats), got, seats, area)
		}
		return d
	}
	check(0, 0)
	// A diagonal contact gives the one-cell island no overland access.
	cells[0].Wet = false
	for i := n + 1; i < 2*n; i++ {
		cells[i] = Cell{SlopePermille: 181}
	}
	check(0, 0)
	cells[n+1].SlopePermille = 180
	if d := check(1, 7); d.seats[0] != n+1 || d.countries[0] != 0 {
		t.Fatalf("wrong land mass or seat: %+v", d)
	}
	cells[2*n-1].SlopePermille = 0
	check(2, 7)
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if _, err := partition(ctx, 7, n, cells); !errors.Is(err, context.Canceled) {
		t.Fatalf("cancelled partition: %v", err)
	}
}

// A single east-west corridor with a cell one step closer to the western
// capital. A ridge or river to its west should reverse its allegiance.
func TestPartitionTerrainCost(t *testing.T) {
	const n = 8
	for _, barrier := range []Cell{{}, {River: true}, {HeightDM: 600}, {SlopePermille: 350}} {
		cells := make([]Cell, n*n)
		for i := n; i < len(cells); i++ {
			cells[i].Wet = true
		}
		cells[2] = barrier
		d := make([]int, n*n)
		if err := flood(t.Context(), n, cells, []int{0, n - 1}, nil, d, nil, make([]int, n*n)); err != nil {
			t.Fatal(err)
		}
		want := 2
		if barrier == (Cell{}) {
			want = 1
		}
		if d[3] != want {
			t.Errorf("barrier %+v: got %v, want country %d at 3", barrier, d[:n], want)
		}
	}
}

func testLandscape(s uint64, n int) []Cell {
	r := seed.New(seed.Derive(s, seed.Regions, 42))
	cells := make([]Cell, n*n)
	for i := range cells {
		cells[i] = Cell{
			HeightDM: r.IntN(2000) - 200, SlopePermille: r.IntN(260), Fertility: r.IntN(1001),
			Wet: r.IntN(8) == 0, River: r.IntN(20) == 0,
		}
	}
	return cells
}

func TestPartitionProperties(t *testing.T) {
	const n = 40
	for s := range uint64(32) {
		cells := testLandscape(s, n)
		original := slices.Clone(cells)
		d, err := partition(t.Context(), s, n, cells)
		if err != nil {
			t.Fatal(err)
		}
		replay, err := partition(t.Context(), s, n, cells)
		if err != nil || !reflect.DeepEqual(d, replay) || !slices.Equal(cells, original) {
			t.Fatalf("seed %d: replay changed geography or input, err %v", s, err)
		}
		if len(d.seats) != 3 || len(d.centres) != 9 {
			t.Fatalf("seed %d: got %d seats and %d centres", s, len(d.seats), len(d.centres))
		}
		// Reconstruct four-way province connectivity independently of the
		// solver and check that each province stays inside one country.
		seen := make([]bool, n*n)
		for j, centre := range d.centres {
			if d.provinces[centre] != j+1 || cells[centre].Wet || cells[centre].SlopePermille > 180 {
				t.Fatalf("seed %d: invalid centre %d", s, centre)
			}
			q := []int{centre}
			seen[centre] = true
			for k := 0; k < len(q); k++ {
				i := q[k]
				for _, v := range [...]int{i - 1, i + 1, i - n, i + n} {
					if v < 0 || v >= n*n || (i/n != v/n && i%n != v%n) || seen[v] || d.provinces[v] != j+1 {
						continue
					}
					if d.countries[v] != d.countries[centre] {
						t.Fatalf("seed %d: province %d crosses border at %d", s, j+1, v)
					}
					seen[v] = true
					q = append(q, v)
				}
			}
		}
		cost := make([]int, n*n)
		for i, country := range d.countries {
			if seen[i] != (country != 0) || (cells[i].Wet && seen[i]) {
				t.Fatalf("seed %d: invalid coverage or disconnected province at %d", s, i)
			}
			if country == 0 {
				continue
			}
			seat := d.seats[country-1]
			if d.parent[seat] != seat || !slices.Contains(d.centres, seat) {
				t.Fatalf("seed %d: capital %d is not a province centre and root", s, seat)
			}
			v := i
			for steps := 0; v != seat; steps++ {
				p := d.parent[v]
				dx, dz := v%n-p%n, v/n-p/n
				if steps >= n*n || p < 0 || dx*dx+dz*dz != 1 || d.countries[p] != country {
					t.Fatalf("seed %d: invalid path to capital from %d via %d -> %d", s, i, v, p)
				}
				cost[i] += stepCost(cells[v], cells[p])
				v = p
			}
		}
		// A path to a seat from every claimed cell plus no improving edge
		// proves multi-source optimality without using the solver's heap.
		for i, c := range cells {
			for _, v := range [...]int{i + 1, i + n} {
				if v >= n*n || (v == i+1 && v%n == 0) || c.Wet || cells[v].Wet {
					continue
				}
				diff := cost[i] - cost[v]
				if seen[i] != seen[v] || max(diff, -diff) > stepCost(c, cells[v]) {
					t.Fatalf("seed %d: missed expansion across %d -> %d", s, i, v)
				}
			}
		}
	}
}

func BenchmarkPartition(b *testing.B) {
	const n = 128
	cells := testLandscape(7, n)
	b.ReportAllocs()
	for b.Loop() {
		d, err := partition(b.Context(), 7, n, cells)
		if err != nil || len(d.seats) != 4 || len(d.centres) != 12 {
			b.Fatalf("seats %d, centres %d, err %v", len(d.seats), len(d.centres), err)
		}
	}
}
