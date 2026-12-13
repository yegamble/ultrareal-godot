package region

import (
	"errors"
	"math"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/terrain"
)

// These unit tests use artificial grids. Production fixtures are separate.
func TestInvalidGrid(t *testing.T) {
	g := fixture(t, 7, terrain.Options{})
	samples := make([]terrain.Sample, side*side)
	if _, err := survey(t.Context(), g, samples[1:]); !errors.Is(err, ErrInvalidGrid) {
		t.Fatalf("short grid: %v", err)
	}
	for _, bad := range []float64{math.NaN(), math.Inf(-1), math.Inf(1), math.MaxFloat64} {
		for _, s := range []terrain.Sample{{Height: bad}, {Moisture: bad}} {
			samples[1] = s
			if _, err := survey(t.Context(), g, samples); !errors.Is(err, ErrInvalidGrid) {
				t.Errorf("accepted invalid sample %+v: %v", s, err)
			}
		}
	}
}

func TestMissingRoles(t *testing.T) {
	g := fixture(t, 7, terrain.Options{})
	samples := make([]terrain.Sample, side*side)
	for _, tc := range []struct {
		name   string
		sample terrain.Sample
		fields int
	}{
		{"all wet", terrain.Sample{Channel: 1}, 0},
		{"no sea", terrain.Sample{Height: 5, Moisture: 0.55, Water: math.NaN()}, 3249},
		{"under bank", terrain.Sample{Height: 5, Moisture: 0.55, WaterKind: proto.WaterSea, Water: 0}, 3249},
		{"too steep", terrain.Sample{Height: 5, Moisture: 0.55, Water: math.NaN()}, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			for i := range samples {
				samples[i] = tc.sample
				if tc.name == "too steep" {
					samples[i].Height += 2 * float64(i%side) // 125 per mille
				}
			}
			lists, err := survey(t.Context(), g, samples)
			if err != nil {
				t.Fatal(err)
			}
			if got := [3]int{len(lists[0]), len(lists[1]), len(lists[2])}; got != [3]int{0, tc.fields, 0} {
				t.Fatalf("unexpected role counts %v", got)
			}
			if tc.fields > 0 && (lists[1][0].XM != -1792 || lists[1][0].ZM != -1792 || lists[1][0].SeaDistanceSquaredM != 160000) {
				t.Errorf("bad lattice origin or sea cap %+v", lists[1][0])
			}
			sel, err := rank(t.Context(), 7, lists)
			wantFailure(t, sel, err, ErrNoTriple)
		})
	}
}

func TestWetBarrier(t *testing.T) {
	// Equal areas select the first component. Move the barrier left
	// one sample and the larger right hand side should win.
	for _, x := range []int{128, 127} {
		c := make(grid, side*side)
		for z := range side {
			c[z*side+x].wet = true
		}
		land, err := c.labelLand(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		left, right := c[side+1].component, c[side+side-2].component
		if left == 0 || right == 0 || left == right || x == 128 && land != left || x == 127 && land != right {
			t.Errorf("barrier x=%d, left %d right %d winner %d", x, left, right, land)
		}
		for _, i := range []int{1, side, side + x - 1, side + x, side + x + 1} {
			if c[i].component != 0 {
				t.Errorf("cell %d should be blocked", i)
			}
		}
	}
}

func TestDiagonalContact(t *testing.T) {
	c := make(grid, side*side)
	for i := range c {
		x, z := i%side, i/side
		// The two eroded interiors meet diagonally at (9,9)/(10,10).
		// The second is larger but does not reach the inner edge ring.
		c[i].wet = !(x <= 10 && z <= 10 || x >= 9 && z >= 9 && x <= 20 && z <= 20)
	}
	land, err := c.labelLand(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	first, second := c[9*side+9].component, c[10*side+10].component
	if first == 0 || second == 0 || first == second || land != first {
		t.Errorf("diagonal pair %d, %d, winner %d", first, second, land)
	}
}

func TestClearanceAndDisc(t *testing.T) {
	c := make(grid, side*side)
	const center = 128*side + 128
	c[center+25] = cell{wet: true, sea: true}
	c[center-6].wet = true
	if d, ok := c.clearance(128, 128); !ok || d != 400*400 {
		t.Errorf("wet at 96, sea at 400: %d, %v", d, ok)
	}
	c[center-5].wet = true
	if _, ok := c.clearance(128, 128); ok {
		t.Error("wet at 80 m")
	}
	c[center-5].wet = false
	c[center+12].slope = 100
	c[center+13].slope = 100
	c[center-12].slope = 99
	s, shallow := c.disc(128, 128, 192)
	if s.Total != 441 || s.Dry != 440 || shallow != 439 {
		t.Errorf("want 441 total, 440 dry and 439 gentle: %+v, %d", s, shallow)
	}
}

func TestRoleBoundaries(t *testing.T) {
	// Dry and gentle fractions are exactly 85% and 70% unless overridden.
	const gentle = 119
	for _, tc := range []struct {
		role                          Role
		height, grade, moisture, sea2 int64
		penalty                       int64 // -1 indicates ineligible
	}{
		{Coast, 2000, 30, 500, 192 * 192, 258},
		{Coast, 12000, 30, 500, 144 * 144, 210},
		{Coast, 2000, 30, 500, 192*192 + 1, -1},
		{Coast, 1999, 30, 500, 144 * 144, -1},
		{Coast, 12001, 30, 500, 144 * 144, -1},
		{Fields, 28000, 45, 470, 400 * 400, 365},
		{Fields, 28001, 45, 470, 400 * 400, -1},
		{Fields, 28000, 46, 470, 400 * 400, -1},
		{Fields, 28000, 45, 469, 400 * 400, -1},
		{Fields, 28000, 45, 470, 400*400 - 1, -1},
		{Hills, 36000, 45, 450, 0, 180},
		{Hills, 36000, 90, 450, 0, 210},
		{Hills, 35999, 60, 450, 0, -1},
		{Hills, 36000, 44, 450, 0, -1},
		{Hills, 36000, 91, 450, 0, -1},
	} {
		s := Site{Role: tc.role, HeightMM: tc.height, SlopePermille: tc.grade, MoisturePermille: tc.moisture, SeaDistanceSquaredM: tc.sea2, Dry: 170, Total: 200}
		if ok := score(&s, gentle); ok != (tc.penalty >= 0) || ok && s.Penalty != tc.penalty {
			t.Errorf("expected penalty %d for %+v, eligible=%v", tc.penalty, s, ok)
		}
		if score(&s, gentle-1) {
			t.Errorf("accepted too few gentle samples: %+v", s)
		}
		s.Dry--
		if score(&s, gentle) {
			t.Errorf("accepted too few dry samples: %+v", s)
		}
	}
}

// Exact half steps round away from zero. A scaled floating-point hypotenuse
// can underestimate both of these integer Pythagorean triples by one ulp.
func TestSlopeHalfSteps(t *testing.T) {
	c := make(grid, side*side)
	const center = 128*side + 128
	c[center+1].mm, c[center+side].mm = 1584, 320   // length 1616 mm
	c[center+5].mm, c[center+4+side].mm = 1728, 720 // length 1872 mm
	if _, err := c.labelLand(t.Context()); err != nil {
		t.Fatal(err)
	}
	if a, b := c[center].slope, c[center+4].slope; a != 51 || b != 59 {
		t.Errorf("at (0,0), (64,0) got %d, %d per mille, expected 51, 59", a, b)
	}
}
