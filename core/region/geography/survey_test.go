package geography

import (
	"context"
	"errors"
	"math"
	"testing"

	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

func TestSupported(t *testing.T) {
	for _, tc := range []struct {
		preset string
		size   float64
		want   bool
	}{
		{"suburb", 4096, false}, {"region", 0, false}, {"region", 32769, false},
		{"region", 32768, true}, {"metropolis", 16000, true}, {"small_city", 2048, true},
		{"small_city", 2047, false},
	} {
		c := world.DefaultConfig(tc.preset, 42)
		c.SizeM = tc.size
		if Supported(c) != tc.want {
			t.Errorf("Supported(%q, %g) should be %v", tc.preset, tc.size, tc.want)
		}
	}
}

func TestSurveyNaturalGround(t *testing.T) {
	cfg := world.DefaultConfig("small_city", 42)
	cfg.SizeM = 2048
	g, err := terrain.New(cfg, terrain.Options{})
	if err != nil {
		t.Fatal(err)
	}
	s := make([]terrain.Sample, OverviewN*OverviewN)
	for i := range s {
		s[i] = terrain.Sample{Height: 20.25, Moisture: 0.6, Water: math.NaN()}
	}
	// Cell 0 has a river in one quadrant and a high opposite corner.
	s[32*OverviewN+32].Channel = 1
	s[96*OverviewN+96].Height += 20
	// Cell 1 is dry at the centre but half of its quadrants are flooded.
	s[32*OverviewN+160].Water = 21
	s[96*OverviewN+160].Water = 21
	// The exact last centre is (959,959), rounded on the inclusive grid.
	s[959*OverviewN+959].Water = 21
	n, cells, err := survey(t.Context(), g, s)
	if err != nil || n != 8 || len(cells) != 64 {
		t.Fatalf("survey: %d, %d, %v", n, len(cells), err)
	}
	if c := cells[0]; c.Wet || !c.River || c.HeightDM != 203 || c.SlopePermille != 221 || c.Fertility != 600 {
		t.Errorf("riverbank: %+v", c)
	}
	for i, c := range cells {
		if c.Wet != (i == 1 || i == 63) {
			t.Errorf("wet[%d] = %v", i, c.Wet)
		}
	}
	if _, _, err := survey(t.Context(), g, s[:100]); err == nil {
		t.Error("accepted an incomplete grid")
	}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if _, cells, err := survey(ctx, g, s); !errors.Is(err, context.Canceled) || cells != nil {
		t.Error("cancelled survey must not expose a partial result")
	}
}
