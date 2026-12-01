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
// exactly what gen_version 2 generated. Fingerprints recorded on the
// gen_version 2 code (darwin/arm64; other architectures may differ in the
// last bits through fused multiply-adds).
func TestDefaultArchStylesUnchanged(t *testing.T) {
	if runtime.GOARCH != "arm64" || runtime.GOOS != "darwin" {
		t.Skip("fingerprints recorded on darwin/arm64")
	}
	const want42 = uint64(0xe5d6a2bb0152936e)
	for _, arch := range []string{"contemporary", "suburban_mix", "vernacular", "", "no_such_style"} {
		got := planFingerprint(stylePlan(42, arch, "modern"))
		t.Logf("%q: %#x", arch, got)
		if got != want42 {
			t.Errorf("arch_style %q: fingerprint %#x, want %#x (gen_version 2 output)", arch, got, want42)
		}
	}
}
