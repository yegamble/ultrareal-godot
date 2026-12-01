package settle

import (
	"hash/fnv"
	"math"
	"runtime"
	"testing"
)

// planFingerprint hashes every generated building of p (components,
// flags, style, archetype).
func planFingerprint(p *Plan) uint64 {
	h := fnv.New64a()
	var b [8]byte
	put := func(v uint64) {
		for i := range b {
			b[i] = byte(v >> (8 * i))
		}
		h.Write(b[:])
	}
	for _, bd := range p.Buildings() {
		put(uint64(bd.ID))
		put(uint64(bd.Flags) | uint64(bd.Style)<<8 | uint64(bd.Floors)<<24)
		h.Write([]byte(bd.Archetype))
		for _, c := range bd.Components {
			put(uint64(c.Kind) | uint64(c.Material)<<8)
			for _, v := range [...]float64{c.Pos[0], c.Pos[1], c.Pos[2], c.Size[0], c.Size[1], c.Size[2], c.Yaw, c.Mass} {
				put(math.Float64bits(v))
			}
		}
	}
	return h.Sum64()
}

func stylePlan(seed uint64, arch, era string) *Plan {
	cfg := testConfig(seed)
	cfg.ArchStyle, cfg.TechEra = arch, era
	return NewPlan(cfg, hills(seed))
}

// TestDefaultArchStylesUnchanged: the styles that map to the default
// profile (contemporary, suburban_mix, vernacular, unknown names) generate
// the same houses. Fingerprint recorded on the gen_version 4 code
// (darwin/arm64; other architectures may differ in the last bits through
// fused multiply-adds). gen_version 2 and 3 produced 0xe5d6a2bb0152936e;
// 4 cuts ceilings and gable roofs into sections and nothing else
// (TestSectionsMergeToGen3).
func TestDefaultArchStylesUnchanged(t *testing.T) {
	if runtime.GOARCH != "arm64" || runtime.GOOS != "darwin" {
		t.Skip("fingerprints recorded on darwin/arm64")
	}
	const want42 = uint64(0xd5233c2b83802bb2)
	for _, arch := range []string{"contemporary", "suburban_mix", "vernacular", "", "no_such_style"} {
		got := planFingerprint(stylePlan(42, arch, "modern"))
		t.Logf("%q: %#x", arch, got)
		if got != want42 {
			t.Errorf("arch_style %q: fingerprint %#x, want %#x (gen_version 4 output)", arch, got, want42)
		}
	}
}

// styleStats summarises the houses of a plan.
type styleStats struct {
	n                         int
	timber, brick, stone      float64 // facade shares
	hip, twoStorey, garage    float64 // shares
	meanPitchDeg, minPitchDeg float64
}

func statsOf(plans ...*Plan) styleStats {
	var s styleStats
	s.minPitchDeg = 90
	for _, p := range plans {
		for _, b := range p.Buildings() {
			s.n++
			switch b.Style & 0xff {
			case 0:
				s.timber++
			case 1:
				s.brick++
			default:
				s.stone++
			}
			if b.Flags&BuildingHipRoof != 0 {
				s.hip++
			}
			if b.Floors > 1 {
				s.twoStorey++
			}
			if b.Flags&BuildingHasGarage != 0 {
				s.garage++
			}
			pd := b.Masses[0].Pitch * 180 / math.Pi
			s.meanPitchDeg += pd
			s.minPitchDeg = math.Min(s.minPitchDeg, pd)
		}
	}
	n := float64(max(s.n, 1))
	s.timber, s.brick, s.stone, s.hip, s.twoStorey, s.garage, s.meanPitchDeg =
		s.timber/n, s.brick/n, s.stone/n, s.hip/n, s.twoStorey/n, s.garage/n, s.meanPitchDeg/n
	return s
}

// TestArchStylesAreDistinct: every one of the client's ten arch_style names
// maps to a profile, the eight non-default names to distinct ones, and the
// generated houses follow their profile (wall systems, roof form and
// pitch, storeys, garages), over three seeds.
func TestArchStylesAreDistinct(t *testing.T) {
	names := []string{"contemporary", "vernacular", "suburban_mix", "north_american_timber", "european_brick",
		"victorian_brick", "nordic_timber", "colonial", "medieval_rustic", "modernist"}
	seen := map[string]string{}
	for _, n := range names {
		prof := ArchStyleProfile(n, "modern")
		if o, dup := seen[prof]; dup && prof != "contemporary" {
			t.Errorf("%s and %s share profile %s", n, o, prof)
		}
		seen[prof] = n
	}
	if len(seen) != 8 {
		t.Fatalf("%d distinct profiles, want 8 (3 names share the default)", len(seen))
	}
	if ArchStyleProfile("contemporary", "medieval") != "medieval_rustic" {
		t.Error("medieval era does not select the medieval profile")
	}
	agg := func(arch string) styleStats {
		return statsOf(stylePlan(1, arch, "modern"), stylePlan(7, arch, "modern"), stylePlan(42, arch, "modern"))
	}
	def := agg("contemporary")
	nordic, euro, vict, modern, medieval := agg("nordic_timber"), agg("european_brick"), agg("victorian_brick"), agg("modernist"), agg("medieval_rustic")
	t.Logf("contemporary %+v", def)
	t.Logf("nordic %+v", nordic)
	t.Logf("european_brick %+v", euro)
	t.Logf("victorian %+v", vict)
	t.Logf("modernist %+v", modern)
	t.Logf("medieval %+v", medieval)
	checks := []struct {
		what string
		ok   bool
	}{
		{"nordic: mostly timber", nordic.timber > 0.85},
		{"nordic: no hip roofs", nordic.hip == 0},
		{"nordic: steeper than default", nordic.meanPitchDeg > def.meanPitchDeg+3},
		{"european_brick: mostly brick", euro.brick > 0.7},
		{"european_brick: more hip roofs than default", euro.hip > def.hip+0.05},
		{"victorian: more two-storey houses than default", vict.twoStorey > def.twoStorey+0.2},
		{"victorian: fewer garages than default", vict.garage < def.garage-0.1},
		{"modernist: no hip roofs, low pitch", modern.hip == 0 && modern.meanPitchDeg < def.meanPitchDeg-8},
		{"modernist: much stone", modern.stone > 0.3},
		{"medieval: much stone, few garages", medieval.stone > 0.4 && medieval.garage < 0.25},
		{"pitches stay buildable", modern.minPitchDeg >= 13},
	}
	for _, c := range checks {
		if !c.ok {
			t.Errorf("%s", c.what)
		}
	}
}
