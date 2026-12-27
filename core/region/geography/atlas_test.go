package geography

import (
	"bytes"
	"encoding/json"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

func TestAtlasSites(t *testing.T) {
	const n = 128
	cfg := world.DefaultConfig("region", 7)
	cfg.SizeM = n * 256
	cells := testLandscape(cfg.Seed, n)
	a, err := plan(t.Context(), cfg, n, cells)
	if err != nil {
		t.Fatal(err)
	}
	if a.Reason != "" || len(a.Countries) != 4 || len(a.Provinces) != 12 || len(a.Places) != 60 {
		t.Fatalf("countries=%d provinces=%d places=%d reason=%q", len(a.Countries), len(a.Provinces), len(a.Places), a.Reason)
	}
	seen := make(map[string]bool)
	works := make(map[string]bool)
	hubs := make([]int, len(a.Provinces))
	capitals := make([]int, len(a.Countries))
	for _, c := range a.Countries {
		if works[c.Works] || c.DelayS <= 0 {
			t.Errorf("invalid or duplicate profile: %+v", c)
		}
		works[c.Works] = true
	}
	for _, p := range a.Places {
		if seen[p.Name] || p.ID == 0 || p.ID&world.RuntimeIDBit != 0 || cells[p.Cell].Wet || cells[p.Cell].SlopePermille > 180 || int(a.Cells[p.Cell]) != p.Province {
			t.Errorf("invalid site: %+v", p)
		}
		seen[p.Name] = true
		c := a.Provinces[p.Province-1].Country - 1
		switch p.Kind {
		case "capital":
			if p.Name != a.Countries[c].Capital {
				t.Errorf("capital %+v assigned to the wrong country", p)
			}
			capitals[c]++
			hubs[p.Province-1]++
		case "town":
			hubs[p.Province-1]++
		case "village":
			if cells[p.Cell].SlopePermille > 120 {
				t.Errorf("village on steep land: %+v", p)
			}
		default:
			t.Errorf("unknown place kind %q", p.Kind)
		}
	}
	for _, count := range append(hubs, capitals...) {
		if count != 1 {
			t.Errorf("expected exactly one seat per territory, got %d", count)
		}
	}
	data, err := json.Marshal(a)
	if err != nil || !proto.FitsStr(string(data)) {
		t.Fatalf("cannot encode %d bytes: %v", len(data), err)
	}
	t.Logf("largest grid, %d places, %d JSON bytes", len(a.Places), len(data))
	for _, workers := range []int{1, 2, 8} {
		results := make(chan []byte, workers)
		for range workers {
			go func() {
				replay, err := plan(t.Context(), cfg, n, cells)
				if err != nil {
					t.Error(err)
				}
				got, err := json.Marshal(replay)
				if err != nil {
					t.Error(err)
				}
				results <- got
			}()
		}
		for range workers {
			if !bytes.Equal(data, <-results) {
				t.Errorf("replay changed at %d workers", workers)
			}
		}
	}
}

func TestEmptyAtlas(t *testing.T) {
	for _, cause := range []string{"wet", "steep", "no residents", "no buildings"} {
		cfg := world.DefaultConfig("small_city", 7)
		cells := make([]Cell, 16*16)
		switch cause {
		case "no residents":
			cfg.PopulationDensity = 0
		case "no buildings":
			cfg.BuildingDensity = 0
		case "wet", "steep":
			for i := range cells {
				cells[i] = Cell{Wet: cause == "wet", SlopePermille: 181}
			}
		}
		a, err := plan(t.Context(), cfg, 16, cells)
		if err != nil || a.Reason == "" || len(a.Places)+len(a.Countries)+len(a.Provinces) != 0 || !bytes.Equal(a.Cells, make([]byte, 16*16)) {
			t.Errorf("%s: unexpected plan %+v, err=%v", cause, a, err)
		}
	}
}

func BenchmarkAtlas(b *testing.B) {
	cfg := world.DefaultConfig("region", 7)
	cfg.SizeM = 32768
	cells := testLandscape(cfg.Seed, 128)
	b.ReportAllocs()
	for b.Loop() {
		a, err := plan(b.Context(), cfg, 128, cells)
		if err != nil {
			b.Fatal(err)
		}
		if _, err := json.Marshal(a); err != nil {
			b.Fatal(err)
		}
	}
}

func TestPlaceNameCollisions(t *testing.T) {
	// Force identical initial choices. Even the maximum possible number of
	// places per country must have unique names without sequence numbers.
	for s := range uint64(32) {
		names := names{used: make(map[string]bool)}
		for style := range 4 {
			for range 15 {
				name := names.make(world.EntityID(s+1), style, false)
				for _, r := range name {
					if r < 'A' || r > 'Z' && r < 'a' || r > 'z' {
						t.Fatalf("unexpected place name %q", name)
					}
				}
			}
		}
		if len(names.used) != 60 {
			t.Fatalf("only %d distinct places", len(names.used))
		}
	}
}
