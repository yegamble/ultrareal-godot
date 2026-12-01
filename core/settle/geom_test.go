package settle

import (
	"math"
	"testing"
)

func TestYawConventionMatchesGodot(t *testing.T) {
	// Godot Basis(Vector3.UP, yaw): local +Z → (sin, cos), local +X → (cos, -sin).
	for _, yaw := range []float64{0, 0.3, math.Pi / 2, -2.1, math.Pi} {
		z := yawLocalToWorld(yaw, 0, 1)
		x := yawLocalToWorld(yaw, 1, 0)
		if math.Abs(z.X-math.Sin(yaw)) > 1e-12 || math.Abs(z.Z-math.Cos(yaw)) > 1e-12 ||
			math.Abs(x.X-math.Cos(yaw)) > 1e-12 || math.Abs(x.Z+math.Sin(yaw)) > 1e-12 {
			t.Fatalf("yaw %v: x %v z %v", yaw, x, z)
		}
		lx, lz := yawWorldToLocal(yaw, yawLocalToWorld(yaw, 1.5, -2.5))
		if math.Abs(lx-1.5) > 1e-12 || math.Abs(lz+2.5) > 1e-12 {
			t.Fatal("round trip")
		}
		if f := yawFacing(z); math.Abs(math.Remainder(f-yaw, 2*math.Pi)) > 1e-12 {
			t.Fatalf("yawFacing %v != %v", f, yaw)
		}
	}
}

func TestOBB(t *testing.T) {
	a := OBB{C: Vec2{0, 0}, U: Vec2{1, 0}, HU: 2, HV: 1}
	b := OBB{C: Vec2{3.9, 0}, U: Vec2{1, 1}.Norm(), HU: 1, HV: 1}
	cases := []struct {
		name string
		got  bool
		want bool
	}{
		{"contains centre", a.Contains(Vec2{0, 0}, 0), true},
		{"contains edge", a.Contains(Vec2{2, 1}, 1e-9), true},
		{"outside", a.Contains(Vec2{2.1, 0}, 0), false},
		{"rotated far", a.Overlaps(b, 0), false},
		{"rotated near", a.Overlaps(OBB{C: Vec2{3.2, 0}, U: b.U, HU: 1, HV: 1}, 0), true},
		{"touching does not overlap", a.Overlaps(OBB{C: Vec2{4, 0}, U: Vec2{1, 0}, HU: 2, HV: 1}, 0), false},
	}
	for _, c := range cases {
		if c.got != c.want {
			t.Errorf("%s: got %v", c.name, c.got)
		}
	}
	if d := a.SignedDist(Vec2{0, 0}); math.Abs(d+1) > 1e-12 {
		t.Errorf("signed dist inside = %v", d)
	}
	if d := a.SignedDist(Vec2{5, 5}); math.Abs(d-5) > 1e-12 {
		t.Errorf("signed dist outside = %v", d)
	}
	if d, tt := segDist(Vec2{1, 1}, Vec2{0, 0}, Vec2{2, 0}); math.Abs(d-1) > 1e-12 || math.Abs(tt-0.5) > 1e-12 {
		t.Error("segDist")
	}
	if _, _, ok := segIntersect(Vec2{0, -1}, Vec2{0, 1}, Vec2{-1, 0}, Vec2{1, 0}); !ok {
		t.Error("segIntersect")
	}
}
