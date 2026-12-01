package detrand

import (
	"math"
	"testing"
)

func TestDeriveIsPureAndKeySensitive(t *testing.T) {
	a := Derive(42, 1, 3, 4)
	if a != Derive(42, 1, 3, 4) {
		t.Fatal("Derive not pure")
	}
	others := []uint64{
		Derive(43, 1, 3, 4), Derive(42, 2, 3, 4), Derive(42, 1, 4, 3),
		Derive(42, 1, 3), Derive(42, 1, 3, 4, 0),
	}
	for i, o := range others {
		if o == a {
			t.Errorf("variant %d collides with base", i)
		}
	}
}

func TestRandUniformity(t *testing.T) {
	r := New(Derive(7, 9))
	const n = 200000
	var sum, sq float64
	buckets := make([]int, 10)
	for range n {
		f := r.Float64()
		if f < 0 || f >= 1 {
			t.Fatalf("Float64 out of range: %v", f)
		}
		sum += f
		sq += f * f
		buckets[int(f*10)]++
	}
	mean := sum / n
	if math.Abs(mean-0.5) > 0.005 {
		t.Errorf("mean %v", mean)
	}
	for i, b := range buckets {
		if math.Abs(float64(b)-n/10) > 0.03*n/10 {
			t.Errorf("bucket %d count %d", i, b)
		}
	}
}

func TestRandSequenceReproducible(t *testing.T) {
	a, b := New(99), New(99)
	for i := range 100 {
		if a.Uint64() != b.Uint64() {
			t.Fatalf("diverged at %d", i)
		}
	}
}
