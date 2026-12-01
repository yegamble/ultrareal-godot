package settle

import (
	"hash/fnv"
	"math"
	"testing"

	"ultrareal/core/world"
)

// contentFingerprint hashes the buildings (planFingerprint), point features
// (streetlights, poles, hydrants...) and props of a plan.
func contentFingerprint(p *Plan) uint64 {
	h := fnv.New64a()
	var b [8]byte
	put := func(v uint64) {
		for i := range b {
			b[i] = byte(v >> (8 * i))
		}
		h.Write(b[:])
	}
	put(planFingerprint(p))
	for _, f := range p.PointFeatures() {
		put(uint64(f.Kind))
		for _, v := range [...]float64{f.Pos[0], f.Pos[1], f.Pos[2], f.Yaw} {
			put(math.Float64bits(v))
		}
	}
	for _, pr := range p.Props() {
		put(uint64(pr.ID) ^ uint64(pr.Kind)<<48)
		for _, v := range pr.Pos {
			put(math.Float64bits(v))
		}
	}
	return h.Sum64()
}

// TestTechEraContent: the three supported tech_era values generate
// pairwise different content (and the difference is the documented one:
// utility poles for modern and medieval, none for contemporary; medieval
// houses for medieval), while every other value - the client's postwar,
// industrial and near_future and free text - generates exactly the content
// of world.TechEraBase (which Config.Unsupported reports), so the
// unsupported report and the generator cannot drift apart.
func TestTechEraContent(t *testing.T) {
	const seed = 7
	fp := map[string]uint64{}
	poles := map[string]int{}
	for _, era := range world.TechEras {
		p := stylePlan(seed, "contemporary", era)
		fp[era] = contentFingerprint(p)
		for _, f := range p.PointFeatures() {
			if f.Kind == FeatureUtilityPole {
				poles[era]++
			}
		}
	}
	for i, a := range world.TechEras {
		for _, b := range world.TechEras[i+1:] {
			if fp[a] == fp[b] {
				t.Fatalf("tech_era %q and %q generate the same content", a, b)
			}
		}
	}
	if poles["modern"] == 0 || poles["medieval"] == 0 || poles["contemporary"] != 0 {
		t.Fatalf("utility poles: %v (want modern and medieval > 0, contemporary 0)", poles)
	}
	if planFingerprint(stylePlan(seed, "contemporary", "medieval")) != planFingerprint(stylePlan(seed, "medieval_rustic", "modern")) {
		t.Fatal("medieval houses are not the medieval_rustic profile")
	}
	for _, era := range []string{"postwar", "industrial", "near_future", "Modern", "CONTEMPORARY", "steampunk", "", "far_future"} {
		base, exact := world.TechEraBase(era)
		got := contentFingerprint(stylePlan(seed, "contemporary", era))
		if got != fp[base] {
			t.Errorf("tech_era %q: content differs from its base %q", era, base)
		}
		cfg := world.DefaultConfig("suburb", seed)
		cfg.TechEra = era
		reported := false
		for _, u := range cfg.Unsupported() {
			reported = reported || u.Field == "tech_era"
		}
		if reported == exact {
			t.Errorf("tech_era %q: exact %v but reported unsupported %v", era, exact, reported)
		}
	}
}
