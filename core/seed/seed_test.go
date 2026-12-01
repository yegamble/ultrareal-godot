package seed

import (
	"math"
	"math/bits"
	"sync"
	"testing"

	"ultrareal/core/world"
)

func TestDeriveIsPureAndOrderIndependent(t *testing.T) {
	type q struct {
		d    Domain
		keys []int64
	}
	qs := []q{
		{TerrainChunks, []int64{3, 4}}, {Vegetation, []int64{3, 4}}, {Buildings, []int64{1, 2, 3}},
		{Characters, nil}, {Rivers, []int64{-1}}, {EnvEvents, []int64{math.MaxInt64, math.MinInt64}},
	}
	first := make([]uint64, len(qs))
	for i, x := range qs {
		first[i] = Derive(42, x.d, x.keys...)
	}
	// Reverse order, interleaved with unrelated derivations, from goroutines.
	var wg sync.WaitGroup
	for g := 0; g < 8; g++ {
		wg.Add(1)
		go func(g int) {
			defer wg.Done()
			for i := len(qs) - 1; i >= 0; i-- {
				_ = Derive(uint64(g), Props, int64(i))
				if got := Derive(42, qs[i].d, qs[i].keys...); got != first[i] {
					t.Errorf("goroutine %d: Derive changed: %x vs %x", g, got, first[i])
				}
			}
		}(g)
	}
	wg.Wait()
}

func TestDeriveSeparation(t *testing.T) {
	base := Derive(7, TerrainChunks, 1, 2)
	distinct := []uint64{
		Derive(8, TerrainChunks, 1, 2),
		Derive(7, Vegetation, 1, 2),
		Derive(7, TerrainChunks, 2, 1),
		Derive(7, TerrainChunks, 1, 2, 0),
		Derive(7, TerrainChunks, 1),
		Derive(7, TerrainChunks),
	}
	for i, v := range distinct {
		if v == base {
			t.Errorf("case %d collides with base", i)
		}
	}
	if Derive2(7, TerrainChunks, 1, 2) != base {
		t.Fatal("Derive2 must equal Derive with two keys")
	}
}

// Golden values freeze the derivation: changing them changes every world.
// If this fails intentionally, bump world.GenVersion.
func TestDeriveGolden(t *testing.T) {
	cases := []struct {
		seed uint64
		d    Domain
		keys []int64
	}{
		{0, Continents, nil},
		{42, TerrainChunks, []int64{3, -4}},
		{math.MaxUint64, Vegetation, []int64{1, 2, 3}},
	}
	got := make([]uint64, len(cases))
	for i, c := range cases {
		got[i] = Derive(c.seed, c.d, c.keys...)
	}
	want := []uint64{0x2fc2d9ca80aeb31c, 0x71f5b521199edacd, 0xc4b8effc0fbc2a35}
	for i := range cases {
		if got[i] != want[i] {
			t.Errorf("golden %d: got %#x want %#x", i, got[i], want[i])
		}
	}
}

func TestAvalanche(t *testing.T) {
	// Flipping one key bit must flip ~32 output bits on average.
	total, n := 0, 0
	for k := int64(0); k < 256; k++ {
		a := Derive(1, Regions, k, 5)
		for b := 0; b < 64; b++ {
			total += bits.OnesCount64(a ^ Derive(1, Regions, k^(1<<b), 5))
			n++
		}
	}
	mean := float64(total) / float64(n)
	if mean < 31 || mean > 33 {
		t.Fatalf("mean flipped bits %.2f, want ~32", mean)
	}
}

func TestIDTopBitClearNonZero(t *testing.T) {
	for i := int64(0); i < 10000; i++ {
		id := ID(99, Buildings, i)
		if id&world.RuntimeIDBit != 0 || id == 0 {
			t.Fatalf("bad id %#x", uint64(id))
		}
		if id != ID(99, Buildings, i) {
			t.Fatal("ID not stable")
		}
	}
}

func TestRandDistribution(t *testing.T) {
	r := New(Derive(5, Props))
	const n = 200000
	var sum float64
	buckets := make([]int, 10)
	for i := 0; i < n; i++ {
		f := r.Float64()
		if f < 0 || f >= 1 {
			t.Fatalf("Float64 out of range: %v", f)
		}
		sum += f
		buckets[r.IntN(10)]++
	}
	if m := sum / n; math.Abs(m-0.5) > 0.005 {
		t.Fatalf("mean %v", m)
	}
	for i, c := range buckets {
		if math.Abs(float64(c)-n/10) > n/10*0.03 {
			t.Fatalf("bucket %d count %d", i, c)
		}
	}
	var s2 float64
	for i := 0; i < n; i++ {
		x := r.Norm()
		s2 += x * x
	}
	if v := s2 / n; math.Abs(v-1) > 0.02 {
		t.Fatalf("normal variance %v", v)
	}
}

func TestRandReproducible(t *testing.T) {
	a, b := New(123), New(123)
	for i := 0; i < 100; i++ {
		if a.Uint64() != b.Uint64() {
			t.Fatal("streams diverge")
		}
	}
	r := New(1)
	f := r.Float32()
	if f < 0 || f >= 1 {
		t.Fatal("Float32 range")
	}
}

func BenchmarkDerive(b *testing.B) {
	b.ReportAllocs()
	var acc uint64
	for i := 0; i < b.N; i++ {
		acc ^= Derive(42, Vegetation, int64(i), 7, 9)
	}
	_ = acc
}

func BenchmarkRand(b *testing.B) {
	b.ReportAllocs()
	r := New(1)
	var acc float64
	for i := 0; i < b.N; i++ {
		acc += r.Float64()
	}
	_ = acc
}
