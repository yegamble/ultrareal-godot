package terrain

import (
	"context"
	"math"
	"testing"
)

// sameSample compares two samples bit for bit (NaN lakes included).
func sameSample(a, b Sample) bool {
	return math.Float64bits(a.Height) == math.Float64bits(b.Height) &&
		math.Float64bits(a.Channel) == math.Float64bits(b.Channel) &&
		math.Float64bits(a.FlowLog2) == math.Float64bits(b.FlowLog2) &&
		math.Float64bits(a.Lake) == math.Float64bits(b.Lake) &&
		math.Float64bits(a.Moisture) == math.Float64bits(b.Moisture) &&
		math.Float64bits(a.Water) == math.Float64bits(b.Water) &&
		a.WaterKind == b.WaterKind && a.Sea == b.Sea
}

// Retain the normal 32 km footprint and 32-region cache. Only the cost of
// a miss is reduced, using test erosion. The cache key grid is unchanged.
func regionalGrid(t testing.TB, n int) (*Generator, Rect) {
	t.Helper()
	g := newGen(t, "region", 42, Options{RegionCellM: 256, ErosionIterations: 1})
	size := g.Config().SizeM
	return g, Rect{X0: -size / 2, Z0: -size / 2, Step: size / float64(n-1), NX: n, NZ: n}
}

func TestSampleRectRegional(t *testing.T) {
	n := 1024
	if raceEnabled {
		n = 128 // same region footprint, fewer samples under instrumentation
	}
	g, r := regionalGrid(t, n)
	got, err := g.SampleRect(t.Context(), r, make([]Sample, r.Len()))
	if err != nil {
		t.Fatal(err)
	}
	// 18 x 18 blend nodes, with at most two columns rebuilt at the
	// strip boundary. Row-wise traversal used to build 864 regions.
	if s := g.RegionStats(); s.Computed > 18*20 || s.Resident > 32 {
		t.Errorf("regional overview exceeded its working set: %+v", s)
	}
	// Compare scalar probes on both sides of the strip seam and at the
	// four edges. These queries happen after the cold cache measurement.
	seam := 8 * int(blockM/r.Step)
	for _, i := range []int{0, seam - 1, seam, n - 1} {
		for j := range n {
			want, err := g.Sample(t.Context(), r.X0+float64(i)*r.Step, r.Z0+float64(j)*r.Step)
			if err != nil || !sameSample(got[j*n+i], want) {
				t.Fatalf("regional overview mismatch at (%d,%d): got %+v, want %+v, err %v", i, j, got[j*n+i], want, err)
			}
		}
	}
}

func BenchmarkSampleRectRegional(b *testing.B) {
	_, r := regionalGrid(b, 1024)
	dst := make([]Sample, r.Len())
	b.ReportAllocs()
	var builds int64
	c0 := processCPU()
	for b.Loop() {
		g, _ := regionalGrid(b, 1024)
		if _, err := g.SampleRect(b.Context(), r, dst); err != nil {
			b.Fatal(err)
		}
		builds += g.RegionStats().Computed
	}
	b.ReportMetric(float64(processCPU()-c0)/float64(b.N), "cpu-ns/op")
	b.ReportMetric(float64(builds)/float64(b.N), "regions/op")
}

func TestCancelledOverviewStopsStartingRegions(t *testing.T) {
	// A cold overview can need nine erosion runs in a single block.
	// Cancel during the first. Its result must remain usable by other
	// clients, but shutdown should not wait on any further cold regions.
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	var g Generator
	g.regions = newRegionCache(16, func(rx, rz int64) *region {
		cancel()
		return &region{rx: rx, rz: rz}
	})
	var rs regionSet
	err := g.acquire(ctx, 0, 0, RegionSize, RegionSize, &rs)
	if n := g.RegionStats().Computed; n != 1 || err != context.Canceled {
		t.Fatalf("computed %d regions, err %v, want 1 and context.Canceled", n, err)
	}
	if r, err := g.regions.get(context.Background(), -1, -1); err != nil || r == nil || g.RegionStats().Computed != 1 {
		t.Fatalf("first region was lost after cancellation: %v", err)
	}
}

func TestSampleRectMatchesSample(t *testing.T) {
	ctx := context.Background()
	rects := []Rect{
		{X0: -12, Z0: -12, Step: 4, NX: 23, NZ: 23},         // veg habitat lattice
		{X0: 1000.5, Z0: -2050.25, Step: 1, NX: 67, NZ: 41}, // across a region blend node
		{X0: -4000, Z0: -4000, Step: 128, NX: 63, NZ: 63},   // overview grid, many blocks
		{X0: 2047, Z0: 2047, Step: 3000, NX: 3, NZ: 2},      // step larger than a block
		{X0: 5, Z0: 7, Step: 0.25, NX: 1, NZ: 9},            // single column
		{X0: 0, Z0: 0, Step: 1, NX: 0, NZ: 0},               // empty
	}
	if raceEnabled {
		rects[2] = Rect{X0: -4000, Z0: -4000, Step: 512, NX: 16, NZ: 16}
	}
	for _, preset := range []string{"custom", "forest"} {
		g := sharedGen(t, preset, 3)
		for _, r := range rects {
			dst := make([]Sample, r.Len())
			got, err := g.SampleRect(ctx, r, dst)
			if err != nil {
				t.Fatalf("%s %+v: %v", preset, r, err)
			}
			if len(got) != r.Len() {
				t.Fatalf("%+v: %d samples", r, len(got))
			}
			for j := 0; j < r.NZ; j++ {
				for i := 0; i < r.NX; i++ {
					x, z := r.X0+float64(i)*r.Step, r.Z0+float64(j)*r.Step
					want, err := g.Sample(ctx, x, z)
					if err != nil {
						t.Fatal(err)
					}
					if s := got[j*r.NX+i]; !sameSample(s, want) {
						t.Fatalf("%s %+v (%d,%d): batched %+v, point %+v", preset, r, i, j, s, want)
					}
				}
			}
		}
	}
}

func TestSamplePointsMatchesSample(t *testing.T) {
	ctx := context.Background()
	g := sharedGen(t, "custom", 3)
	// Coherent runs plus jumps that force new blocks (and a run longer than
	// one block).
	var xs, zs []float64
	for k := 0; k < 300; k++ {
		f := float64(k)
		xs = append(xs, -500+f*13.7)
		zs = append(zs, 200-f*7.1)
	}
	xs = append(xs, 9000, -9000, 9001.5, 0.25)
	zs = append(zs, -9000, 9000, -8999, 0.75)
	dst := make([]Sample, len(xs))
	got, err := g.SamplePoints(ctx, xs, zs, dst)
	if err != nil {
		t.Fatal(err)
	}
	for k := range xs {
		want, _ := g.Sample(ctx, xs[k], zs[k])
		if !sameSample(got[k], want) {
			t.Fatalf("point %d (%v,%v): batched %+v, point %+v", k, xs[k], zs[k], got[k], want)
		}
		if w, _ := g.IsWater(ctx, xs[k], zs[k]); w != g.Wet(got[k]) {
			t.Fatalf("point %d: Wet %v, IsWater %v", k, g.Wet(got[k]), w)
		}
	}
}

func TestSampleBatchErrors(t *testing.T) {
	ctx := context.Background()
	g := sharedGen(t, "custom", 3)
	small := make([]Sample, 3)
	if _, err := g.SampleRect(ctx, Rect{Step: 1, NX: 2, NZ: 2}, small); err == nil {
		t.Error("short buffer accepted")
	}
	for _, r := range []Rect{{Step: 0, NX: 1, NZ: 1}, {Step: -1, NX: 1, NZ: 1}, {Step: math.NaN(), NX: 1, NZ: 1},
		{X0: math.Inf(1), Step: 1, NX: 1, NZ: 1}, {Step: 1, NX: -1, NZ: 1}} {
		if _, err := g.SampleRect(ctx, r, make([]Sample, 4)); err == nil {
			t.Errorf("rect %+v accepted", r)
		}
	}
	if _, err := g.SamplePoints(ctx, []float64{1, 2}, []float64{1}, small); err == nil {
		t.Error("length mismatch accepted")
	}
	if _, err := g.SamplePoints(ctx, []float64{math.NaN()}, []float64{1}, small); err == nil {
		t.Error("NaN point accepted")
	}
	cctx, cancel := context.WithCancel(ctx)
	cancel()
	if _, err := g.SampleRect(cctx, Rect{Step: 1, NX: 2, NZ: 2}, make([]Sample, 4)); err == nil {
		t.Error("cancelled context ignored")
	}
}

func TestSampleRectAllocationFree(t *testing.T) {
	ctx := context.Background()
	g := sharedGen(t, "custom", 3)
	r := Rect{X0: -12, Z0: -12, Step: 4, NX: 23, NZ: 23}
	dst := make([]Sample, r.Len())
	g.SampleRect(ctx, r, dst) // warm the region cache
	if a := testing.AllocsPerRun(20, func() { g.SampleRect(ctx, r, dst) }); a != 0 {
		t.Errorf("SampleRect allocates %v per call", a)
	}
	xs, zs := make([]float64, 64), make([]float64, 64)
	for k := range xs {
		xs[k], zs[k] = float64(k), float64(-k)
	}
	if a := testing.AllocsPerRun(20, func() { g.SamplePoints(ctx, xs, zs, dst) }); a != 0 {
		t.Errorf("SamplePoints allocates %v per call", a)
	}
}

func TestWaterLevelOfSample(t *testing.T) {
	g := sharedGen(t, "custom", 3)
	cases := []struct {
		s    Sample
		want float64
	}{
		{Sample{Height: -2, Water: 0}, 0},
		{Sample{Height: 3, Water: 5}, 5},
		{Sample{Height: 6, Water: 5}, math.NaN()},
		{Sample{Height: 1, Water: math.NaN()}, math.NaN()},
	}
	for _, c := range cases {
		got := g.WaterLevel(c.s)
		if !(got == c.want || (math.IsNaN(got) && math.IsNaN(c.want))) {
			t.Errorf("WaterLevel(%+v) = %v, want %v", c.s, got, c.want)
		}
	}
}

// BenchmarkSampleLatticePoint / BenchmarkSampleLatticeRect: the 23x23
// vegetation habitat lattice (4 m) sampled point by point vs batched.
func BenchmarkSampleLatticePoint(b *testing.B) {
	g := sharedGen(b, "custom", 3)
	ctx := context.Background()
	r := Rect{X0: -12, Z0: -12, Step: 4, NX: 23, NZ: 23}
	dst := make([]Sample, r.Len())
	g.SampleRect(ctx, r, dst) // warm the region cache
	b.ReportAllocs()
	for b.Loop() {
		for j := 0; j < r.NZ; j++ {
			for i := 0; i < r.NX; i++ {
				dst[j*r.NX+i], _ = g.Sample(ctx, r.X0+float64(i)*r.Step, r.Z0+float64(j)*r.Step)
			}
		}
	}
}

func BenchmarkSampleLatticeRect(b *testing.B) {
	g := sharedGen(b, "custom", 3)
	ctx := context.Background()
	r := Rect{X0: -12, Z0: -12, Step: 4, NX: 23, NZ: 23}
	dst := make([]Sample, r.Len())
	g.SampleRect(ctx, r, dst) // warm the region cache
	b.ReportAllocs()
	for b.Loop() {
		if _, err := g.SampleRect(ctx, r, dst); err != nil {
			b.Fatal(err)
		}
	}
}
