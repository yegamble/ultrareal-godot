//go:build !race

package region

import (
	"crypto/sha256"
	"encoding/binary"
	"fmt"
	"os"
	"slices"
	"strings"
	"testing"

	"ultrareal/core/seed"
	"ultrareal/core/terrain"
)

// selectionDigest writes little-endian 64-bit words, starting with
// region ID and count. Only populated alternatives participate, each
// as penalty followed by its three sites in declaration order.
func selectionDigest(sel Selection) string {
	h := sha256.New()
	word := func(v int64) {
		var buf [8]byte
		binary.LittleEndian.PutUint64(buf[:], uint64(v))
		h.Write(buf[:])
	}
	word(int64(sel.RegionID))
	word(int64(sel.Count))
	for _, a := range sel.Alternatives[:sel.Count] {
		word(a.Penalty)
		for _, s := range a.Sites {
			for _, n := range [...]int64{int64(s.ID), int64(s.Role), s.XM, s.ZM, s.RadiusM, s.HeightMM, s.Dry, s.Total, s.SlopePermille, s.MoisturePermille, s.SeaDistanceSquaredM, s.Penalty} {
				word(n)
			}
		}
	}
	return fmt.Sprintf("%x", h.Sum(nil))
}

func record(value uint64, sel Selection) string {
	var out strings.Builder
	fmt.Fprintf(&out, "seed %d, region %d, alternatives %d\nsha256 %s\n", value, sel.RegionID, sel.Count, selectionDigest(sel))
	out.WriteString("penalty | coast ID (x,z) | fields ID (x,z) | hills ID (x,z)\n")
	for _, a := range sel.Alternatives[:sel.Count] {
		fmt.Fprint(&out, a.Penalty)
		for _, s := range a.Sites {
			fmt.Fprintf(&out, " | %d (%d,%d)", s.ID, s.XM, s.ZM)
		}
		out.WriteByte('\n')
	}
	return out.String()
}

// The full production erosion runs here. TestConcurrentSelect exercises a
// cheaper shared generator under the race detector.
func TestProductionSites(t *testing.T) {
	var first [3]Site
	for _, tc := range []struct {
		value    uint64
		eligible [3]int
	}{
		{7, [3]int{55, 244, 499}},
		{42, [3]int{89, 190, 559}},
		{73, [3]int{91, 127, 135}},
		{2026, [3]int{152, 97, 27}},
	} {
		t.Run(fmt.Sprint(tc.value), func(t *testing.T) {
			ctx := t.Context()
			g := fixture(t, tc.value, terrain.Options{})
			sel, err := Select(ctx, g)
			if err != nil {
				t.Fatal(err)
			}
			stats := g.RegionStats()
			if stats.Computed > 16 || stats.Evicted != 0 {
				t.Fatalf("unexpected cache stats: %+v", stats)
			}
			warm, err := Select(ctx, g)
			if err != nil || warm != sel {
				t.Fatalf("cold and warm disagree: %v", err)
			}
			samples, err := g.SampleRect(ctx, terrain.Rect{X0: -2048, Z0: -2048, Step: 16, NX: 257, NZ: 257}, make([]terrain.Sample, 257*257))
			if err != nil {
				t.Fatal(err)
			}
			checkWinners(t, tc.value, g, samples, sel)
			lists, err := survey(ctx, g, samples)
			if err != nil {
				t.Fatal(err)
			}
			for i, list := range lists {
				t.Logf("role %d: eligible %d, rejected %d of 3249", i+1, len(list), 3249-len(list))
				if len(list) != tc.eligible[i] {
					t.Errorf("role %d: want %d eligible", i+1, tc.eligible[i])
				}
			}
			for _, order := range []string{"reversed", "shuffled"} {
				rng := seed.New(seed.Derive(tc.value, seed.Regions, 2))
				var input [3][]Site
				for i, list := range lists {
					input[i] = slices.Clone(list)
					if order == "reversed" {
						slices.Reverse(input[i])
						continue
					}
					for j := len(list) - 1; j > 0; j-- {
						k := rng.IntN(j + 1)
						input[i][j], input[i][k] = input[i][k], input[i][j]
					}
				}
				again, err := rank(ctx, tc.value, input)
				if err != nil || again != sel {
					t.Errorf("%s candidates changed selection: %v", order, err)
				}
			}
			actual := record(tc.value, sel)
			t.Log("\n" + actual)
			if dir := os.Getenv("ULTRAREAL_REGION_EVIDENCE"); dir != "" {
				writeEvidence(t, dir, g, samples, sel, lists)
			}
			switch tc.value {
			case 7:
				first = sel.Alternatives[0].Sites
				golden, err := os.ReadFile("testdata/7.txt")
				if err != nil {
					t.Fatal(err)
				}
				if actual != string(golden) {
					t.Errorf("seed 7 selection changed, expected\n%s", golden)
				}
				if len(oracleLand(g, samples)) != 49654 {
					t.Error("different land area from surveyed seed 7")
				}
			case 42:
				same := true
				for i, s := range sel.Alternatives[0].Sites {
					if s.XM != first[i].XM || s.ZM != first[i].ZM {
						same = false
					}
				}
				if same {
					t.Error("seeds 7 and 42 chose identical sites")
				}
			}
		})
	}
}
