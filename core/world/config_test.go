package world

import (
	"encoding/json"
	"math"
	"testing"
)

func TestDefaultConfigPresets(t *testing.T) {
	sizes := map[string]float64{
		"highland_crossing": 8192,
		"small":             128, "forest": 2000, "village": 800, "town": 2000, "suburb": 1000,
		"small_city": 4000, "metropolis": 16000, "region": 32000, "continent": 0, "planet": 0, "custom": 2000,
	}
	for _, p := range Presets {
		t.Run(p, func(t *testing.T) {
			c := DefaultConfig(p, 42)
			if err := c.Validate(); err != nil {
				t.Fatalf("default config invalid: %v", err)
			}
			if c.Preset != p || c.Seed != 42 || c.GenVersion != GenVersion {
				t.Fatalf("identity fields wrong: %+v", c)
			}
			want, ok := sizes[p]
			if !ok {
				t.Fatalf("no expected size for preset %q", p)
			}
			if c.SizeM != want {
				t.Fatalf("SizeM = %g, want %g", c.SizeM, want)
			}
		})
	}
	if c := DefaultConfig("planet", 1); c.PlanetRadiusM != EarthRadiusM {
		t.Fatalf("planet radius %g", c.PlanetRadiusM)
	}
	if c := DefaultConfig("nonsense", 1); c.Preset != "custom" {
		t.Fatalf("unknown preset should map to custom, got %q", c.Preset)
	}
}

func TestCrossingIsOptIn(t *testing.T) {
	c := DefaultConfig("highland_crossing", 42)
	if !c.IsCrossing() {
		t.Fatal("missing crossing")
	}
	c.SizeM /= 2
	if c.IsCrossing() {
		t.Fatal("resized world would clip a district")
	}
	c.SizeM, c.Preset = 8192, "custom"
	if c.IsCrossing() {
		t.Fatal("unexpected crossing in custom world")
	}
}

func TestConfigJSONSeedIsString(t *testing.T) {
	c := DefaultConfig("suburb", math.MaxUint64)
	b, err := json.Marshal(c)
	if err != nil {
		t.Fatal(err)
	}
	var m map[string]any
	if err := json.Unmarshal(b, &m); err != nil {
		t.Fatal(err)
	}
	if m["seed"] != "18446744073709551615" {
		t.Fatalf("seed encoded as %#v", m["seed"])
	}
	var back Config
	if err := json.Unmarshal(b, &back); err != nil {
		t.Fatal(err)
	}
	if back != c {
		t.Fatalf("round trip mismatch:\n%+v\n%+v", back, c)
	}
}

func TestValidateRejects(t *testing.T) {
	base := DefaultConfig("suburb", 1)
	cases := []struct {
		name string
		mut  func(*Config)
	}{
		{"knob above 1", func(c *Config) { c.Climate = 1.5 }},
		{"knob NaN", func(c *Config) { c.WaterCoverage = math.NaN() }},
		{"negative size", func(c *Config) { c.SizeM = -1 }},
		{"size below chunk", func(c *Config) { c.SizeM = 10 }},
		{"inf size", func(c *Config) { c.SizeM = math.Inf(1) }},
		{"fidelity", func(c *Config) { c.PhysicsComplexity = 9 }},
		{"gen version", func(c *Config) { c.GenVersion = GenVersion + 1 }},
		{"persistence", func(c *Config) { c.Persistence = 7 }},
		{"max_active_npcs", func(c *Config) { c.MaxActiveNPCs = -1 }},
		{"max_active_npcs big", func(c *Config) { c.MaxActiveNPCs = MaxActiveNPCsLimit + 1 }},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := base
			tc.mut(&c)
			if err := c.Validate(); err == nil {
				t.Fatal("expected error")
			}
		})
	}
}

func TestNormalized(t *testing.T) {
	c := DefaultConfig("town", 3)
	c.Climate, c.WaterCoverage, c.TerrainElevation = -2, math.NaN(), 7
	c.EnvComplexity, c.Gravity = 99, 0
	n := c.Normalized()
	if n.Climate != 0 || n.TerrainElevation != 1 || n.WaterCoverage != DefaultConfig("town", 3).WaterCoverage {
		t.Fatalf("knobs not clamped: %+v", n)
	}
	if n.EnvComplexity != 4 || n.Gravity != StandardGravity {
		t.Fatalf("levels not clamped: %+v", n)
	}
	if err := n.Validate(); err != nil {
		t.Fatal(err)
	}
}

func TestChunkInBounds(t *testing.T) {
	cases := []struct {
		c    ChunkCoord
		size float64
		want bool
	}{
		{ChunkCoord{0, 0}, 1000, true},
		{ChunkCoord{-1, -1}, 1000, true},
		{ChunkCoord{7, 7}, 1000, true},   // covers [448,512) -> intersects up to 500
		{ChunkCoord{-8, -8}, 1000, true}, // covers [-512,-448)
		{ChunkCoord{8, 0}, 1000, false},  // starts at 512 > 500
		{ChunkCoord{-9, 0}, 1000, false},
		{ChunkCoord{0, 0}, 128, true},
		{ChunkCoord{1, 0}, 128, false}, // starts at 64 == half: excluded
		{ChunkCoord{1 << 20, 5}, 0, true},
	}
	for _, tc := range cases {
		if got := tc.c.InBounds(tc.size); got != tc.want {
			t.Errorf("%v.InBounds(%g) = %v, want %v", tc.c, tc.size, got, tc.want)
		}
	}
}

func TestChunkOfOrigin(t *testing.T) {
	cases := []struct {
		x, z float64
		want ChunkCoord
	}{
		{0, 0, ChunkCoord{0, 0}},
		{63.999, 64, ChunkCoord{0, 1}},
		{-0.001, -64, ChunkCoord{-1, -1}},
		{-64.001, 1e7, ChunkCoord{-2, 156250}},
	}
	for _, tc := range cases {
		got := ChunkOf(tc.x, tc.z)
		if got != tc.want {
			t.Errorf("ChunkOf(%g,%g) = %v want %v", tc.x, tc.z, got, tc.want)
		}
		ox, oz := got.Origin()
		if tc.x < ox || tc.x >= ox+ChunkSizeM || tc.z < oz || tc.z >= oz+ChunkSizeM {
			t.Errorf("origin %g,%g does not contain %g,%g", ox, oz, tc.x, tc.z)
		}
	}
}
