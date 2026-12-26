package landscape

import (
	"math"
	"testing"
)

func TestTransect(t *testing.T) {
	for _, s := range []uint64{0, 7, 42, math.MaxUint64} {
		f := New(s)
		if f.At(-3050, 0).Forest != 1 || f.At(-2150, 500).Valley != 1 || f.At(850, -500).Valley != 1 ||
			f.At(1900, 0).Ridge > .28 || f.At(1900, 700).Ridge < .9 || f.At(3300, 0).Aridity != 1 || f.At(3500, 0).Dune != 1 {
			t.Fatalf("lost a district, pass or habitat for seed %d", s)
		}
		for z := -4096.; z <= 4096; z += 64 {
			for x := -4096.; x <= 4096; x += 64 {
				a, b := f.At(x, z), f.At(x+1, z+1)
				if a != New(s).At(x, z) {
					t.Fatal("unstable sample")
				}
				for _, v := range [][2]float64{{a.Ridge, b.Ridge}, {a.Forest, b.Forest}, {a.Aridity, b.Aridity}, {a.Valley, b.Valley}, {a.Dune, b.Dune}} {
					if v[0] < 0 || v[0] > 1 || math.Abs(v[0]-v[1]) > .01 {
						t.Fatalf("abrupt boundary at %.1f %.1f: %v", x, z, v)
					}
				}
			}
		}
	}
}

func BenchmarkCrossing(b *testing.B) {
	f := New(7)
	b.ReportAllocs()
	for b.Loop() {
		f.At(1732, 327)
	}
}
