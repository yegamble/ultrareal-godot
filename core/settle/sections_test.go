package settle

import (
	"fmt"
	"hash/fnv"
	"math"
	"runtime"
	"testing"
)

// mergedFingerprint hashes the head components of every building of p
// with the sections of each ceiling / gable roof merged back into one
// component (extents summed along the cut, centre between the first and
// last section, masses summed), rounded to 1 um and 10 g: the gen_version 3
// layout as far as the sectioning goes.
func mergedFingerprint(p *Plan) string {
	h := fnv.New64a()
	n := 0
	for _, b := range p.Buildings() {
		cs := b.Components
		for i := 0; i < len(cs); {
			c := cs[i]
			j := i + 1
			for j < len(cs) && cs[j].Part > 0 {
				last := cs[j]
				switch {
				case c.isRoofShell():
					c.Size[0] += last.Size[0]
				case math.Abs(last.Pos[0]-cs[i].Pos[0]) > 1e-9:
					c.Size[0] += last.Size[0]
				default:
					c.Size[2] += last.Size[2]
				}
				c.Mass += last.Mass
				for k := range 3 {
					c.Pos[k] = (cs[i].Pos[k] + last.Pos[k]) / 2
				}
				j++
			}
			r := func(v, q float64) int64 { return int64(math.Round(v / q)) }
			fmt.Fprintf(h, "%x|%d|%d|%d|%d|%d|", uint64(b.ID), c.Kind, c.Material, c.Flags, c.Storey, r(c.Mass, 0.01))
			for _, v := range [...]float64{c.Pos[0], c.Pos[1], c.Pos[2], c.Size[0], c.Size[1], c.Size[2], c.Yaw} {
				fmt.Fprintf(h, "%d,", r(v, 1e-6))
			}
			n++
			i = j
		}
	}
	return fmt.Sprintf("%016x/%d", h.Sum64(), n)
}

// TestSectionsMergeToGen3: gen_version 4 only cuts top ceilings and gable
// roofs into sections. Merging the sections back gives exactly the
// gen_version 3 components (fingerprints recorded by the gen_version 3
// code with the same hashing, darwin/arm64), which is what the 3 -> 4
// migration's index remapping (Building.LegacyStarts) relies on.
func TestSectionsMergeToGen3(t *testing.T) {
	if runtime.GOARCH != "arm64" || runtime.GOOS != "darwin" {
		t.Skip("fingerprints recorded on darwin/arm64")
	}
	for _, tc := range []struct {
		seed       uint64
		arch, want string
	}{
		{42, "contemporary", gen3Merged42},
		{7, "european_brick", gen3Merged7},
		{1234, "nordic_timber", gen3Merged1234},
	} {
		p := stylePlan(tc.seed, tc.arch, "modern")
		got := mergedFingerprint(p)
		sections := 0
		for _, b := range p.Buildings() {
			for _, c := range b.Components {
				if c.Part > 0 {
					sections++
				}
			}
		}
		t.Logf("seed %d %s: %s (%d extra sections)", tc.seed, tc.arch, got, sections)
		if got != tc.want {
			t.Errorf("seed %d %s: merged fingerprint %s, gen_version 3 %s", tc.seed, tc.arch, got, tc.want)
		}
		if sections == 0 {
			t.Errorf("seed %d: nothing sectioned", tc.seed)
		}
	}
}

// Recorded with the gen_version 3 generator (main a91a500) and the hashing
// of mergedFingerprint (no sections to merge there).
const (
	gen3Merged42   = "c5b380762353f9ad/7743"
	gen3Merged7    = "2e7ef6a87d045571/8582"
	gen3Merged1234 = "bb2f045f58d55e90/8818"
)
