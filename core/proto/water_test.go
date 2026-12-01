package proto

import (
	"math"
	"testing"
)

func TestWaterValidate(t *testing.T) {
	nan := float32(math.NaN())
	cases := []struct {
		name string
		cd   ChunkData
		ok   bool
	}{
		{"valid", ChunkData{Terrain: terrainSample(2, 0), Water: &Water{N: 2, Levels: F32s{0, nan, 1, 2}, Kinds: U8s{1, 0, 2, 3}}}, true},
		{"empty", ChunkData{Terrain: terrainSample(2, 0), Water: &Water{}}, true},
		{"without terrain", ChunkData{Water: &Water{N: 2, Levels: F32s{0, 0, 0, 0}, Kinds: U8s{1, 1, 1, 1}}}, true},
		{"n differs from terrain", ChunkData{Terrain: terrainSample(3, 0), Water: &Water{N: 2, Levels: F32s{0, 0, 0, 0}, Kinds: U8s{1, 1, 1, 1}}}, false},
		{"short arrays", ChunkData{Water: &Water{N: 2, Levels: F32s{0}, Kinds: U8s{1}}}, false},
		{"n = 1", ChunkData{Water: &Water{N: 1, Levels: F32s{0}, Kinds: U8s{1}}}, false},
		{"kind without level", ChunkData{Water: &Water{N: 2, Levels: F32s{nan, 0, 0, 0}, Kinds: U8s{1, 1, 1, 1}}}, false},
		{"level without kind", ChunkData{Water: &Water{N: 2, Levels: F32s{0, 0, 0, 0}, Kinds: U8s{0, 1, 1, 1}}}, false},
		{"unknown kind", ChunkData{Water: &Water{N: 2, Levels: F32s{0, 0, 0, 0}, Kinds: U8s{4, 1, 1, 1}}}, false},
	}
	for _, c := range cases {
		if err := c.cd.Validate(); (err == nil) != c.ok {
			t.Errorf("%s: err = %v, want ok=%v", c.name, err, c.ok)
		}
	}
}

// TestWaterSectionRoundTrip: WATER is framed like every section (a decoder
// that does not know tag 8 skips it by length); the section after it decodes.
func TestWaterSectionRoundTrip(t *testing.T) {
	in := &ChunkData{CX: 1, Terrain: terrainSample(2, 0), Water: &Water{N: 2, Levels: F32s{0, 1, 2, 3}, Kinds: U8s{1, 2, 3, 3}},
		Debris: &Debris{Pieces: []DebrisPiece{{Building: 1, Component: 2, Rot: [4]float32{0, 0, 0, 1}}}}}
	var out ChunkData
	if err := out.DecodePayload(in.AppendPayload(nil)); err != nil {
		t.Fatal(err)
	}
	if out.Water == nil || out.Water.N != 2 || out.Water.Levels[3] != 3 || out.Water.Kinds[1] != 2 || out.Debris == nil {
		t.Fatalf("round trip: %+v", out)
	}
}
