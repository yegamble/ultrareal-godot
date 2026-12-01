package coords

import (
	"math"
	"testing"

	"ultrareal/core/world"
)

func TestChunkLocalRoundTrip(t *testing.T) {
	cases := []Vec3{
		{0, 0, 0}, {63.75, 10, 0.25}, {-0.5, -3, -64.25},
		{1e7 + 0.123, 812.5, -1e7 - 0.456}, // 10,000 km out
		{-123456.789, 0, 987654.321},
	}
	for _, p := range cases {
		c, l := ChunkLocal(p)
		for i, v := range []float32{l[0], l[2]} {
			if v < 0 || v >= world.ChunkSizeM {
				t.Errorf("%v: local[%d]=%v outside chunk", p, i*2, v)
			}
		}
		back := FromChunkLocal(c, l)
		// float32 local within a 64 m chunk: ulp(64) = 3.8e-6 m.
		if d := back.Sub(p); math.Abs(d.X) > 4e-6 || math.Abs(d.Z) > 4e-6 {
			t.Errorf("%v: round trip error %v", p, d)
		}
	}
}

// At 10,000 km from the world origin, origin-local float32 positions near the
// floating origin must be accurate to well below a millimetre.
func TestFloatingOriginPrecisionFarAway(t *testing.T) {
	cases := []struct {
		name  string
		focus Vec3
	}{
		{"origin", Vec3{0, 0, 0}},
		{"10000km x", Vec3{1e7, 0, 0}},
		{"10000km diag", Vec3{-7.07e6, 1200, 7.07e6}},
		{"just below int32 chunks", Vec3{1.3e11, 0, -1.3e11}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			o := NewOrigin(tc.focus, 0)
			maxErr := 0.0
			// Probe positions within the rebase threshold with sub-mm offsets.
			for i := -20; i <= 20; i++ {
				off := float64(i) * 97.0013
				p := tc.focus.Add(Vec3{off, 0.5 * off, -off + 0.0003})
				l := o.ToLocal(p)
				back := o.ToWorld(l)
				e := back.Sub(p).Len()
				maxErr = math.Max(maxErr, e)
			}
			if maxErr > 0.0005 {
				t.Fatalf("max round-trip error %.6f m, want < 0.5 mm", maxErr)
			}
			// Local magnitudes stay small (no float32 large values).
			if l := o.ToLocal(tc.focus); math.Abs(float64(l[0])) > world.ChunkSizeM || math.Abs(float64(l[2])) > world.ChunkSizeM {
				t.Fatalf("focus local %v not near origin", l)
			}
		})
	}
}

func TestNaiveFloat32IsInsufficient(t *testing.T) {
	// Documents why the floating origin exists: float32 world coordinates at
	// 10,000 km have a resolution of 1 m.
	p := 1e7 + 0.3
	if e := math.Abs(float64(float32(p)) - p); e < 0.1 {
		t.Fatalf("expected large error, got %v", e)
	}
}

func TestRebase(t *testing.T) {
	o := NewOrigin(Vec3{1e7, 0, 5e6}, 1000)
	p := Vec3{1e7 + 1500.25, 3, 5e6 - 20}
	if !o.NeedsRebase(p) {
		t.Fatal("should need rebase at 1500 m with threshold 1000")
	}
	before := o.ToLocal(p)
	shift := o.Rebase(p)
	after := o.ToLocal(p)
	for i := range 3 {
		if got := before[i] - shift[i]; math.Abs(float64(got-after[i])) > 1e-4 {
			t.Fatalf("axis %d: before-shift=%v after=%v", i, got, after[i])
		}
		if shift[i] != float32(math.Round(float64(shift[i]))) {
			t.Fatalf("shift %v not whole meters", shift)
		}
	}
	if o.NeedsRebase(p) {
		t.Fatal("still needs rebase after rebasing")
	}
	if math.Mod(o.P.X, world.ChunkSizeM) != 0 || math.Mod(o.P.Z, world.ChunkSizeM) != 0 || o.P.Y != 0 {
		t.Fatalf("origin %v not on chunk corner", o.P)
	}
}

func TestChunkOffsetExact(t *testing.T) {
	o := NewOrigin(Vec3{1e7, 0, -1e7}, 0)
	c := world.ChunkOf(1e7+640, -1e7-64)
	off := o.ChunkOffset(c)
	ox, oz := c.Origin()
	if float64(off[0]) != ox-o.P.X || float64(off[2]) != oz-o.P.Z {
		t.Fatalf("offset %v not exact", off)
	}
}

func TestVecHelpers(t *testing.T) {
	a, b := Vec3{3, 100, 0}, Vec3{0, -5, 4}
	if a.HorizDist(b) != 5 {
		t.Fatal("HorizDist")
	}
	if (Vec3{3, 4, 0}).Len() != 5 {
		t.Fatal("Len")
	}
}
