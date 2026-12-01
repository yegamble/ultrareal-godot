package pop

import (
	"fmt"
	"runtime"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/world"
)

// replicate multiplies the census of m by k (k-1 extra copies of every
// household in the same houses, with their own ids and therefore their own
// day plans). It is a synthetic way to reach city-scale resident counts on
// the one neighbourhood a world has (settle plans one per world): the
// density is unrealistic, but the spatial distribution (and so the share of
// people near any viewer) is that of the real town. Call before New.
func replicate(m *Model, k int) {
	c := m.census
	nh := len(c.households)
	for cp := 1; cp < k; cp++ {
		for hi := 0; hi < nh; hi++ {
			h := c.households[hi]
			b := c.blds[h.Building]
			h.ID = seed.ID(m.cfg.Seed, seed.Characters, int64(b.ID), -2, int64(cp))
			first := int32(len(c.people))
			for mi := int32(0); mi < int32(h.N); mi++ {
				p := c.people[h.First+mi]
				p.ID = seed.ID(m.cfg.Seed, seed.Characters, int64(b.ID), int64(mi), int64(cp))
				p.Household = int32(len(c.households))
				c.byID[p.ID] = int32(len(c.people))
				c.people = append(c.people, p)
			}
			h.First = first
			for f := range h.Friends {
				if h.Friends[f] >= 0 {
					h.Friends[f] += int32(cp * nh)
				}
			}
			c.households = append(c.households, h)
		}
	}
}

// largeModel is the dense town replicated to at least n residents.
func largeModel(n int) *Model {
	m := townModel(testSky)
	base := m.census.Residents()
	replicate(m, (n+base-1)/base)
	return m
}

func TestReplicateIDsUnique(t *testing.T) {
	m := largeModel(5000)
	seen := map[world.EntityID]bool{}
	for _, p := range m.census.people {
		if seen[p.ID] {
			t.Fatalf("duplicate id %v", p.ID)
		}
		seen[p.ID] = true
	}
}

// BenchmarkTickLarge is BenchmarkTick with 10^5 residents (replicated
// town, see replicate): up to 128 active near a busy viewer, detail radius
// 150 m, 60 Hz ticks including the amortised 2 Hz selection.
func BenchmarkTickLarge(b *testing.B) {
	m := largeModel(100_000)
	p := New(m, nil, 128)
	v := busyViewer(m, 150)
	simT := simAt(m, 1, 7.75)
	emit := func(proto.Message) {}
	for range 60 {
		simT += 1.0 / 60
		p.Advance(simT, 1.0/60, 1.0/60, v, emit)
	}
	runtime.GC()
	var ms runtime.MemStats
	runtime.ReadMemStats(&ms)
	b.ReportAllocs()
	b.ResetTimer()
	cpu0 := processCPU()
	for range b.N {
		simT += 1.0 / 60
		p.Advance(simT, 1.0/60, 1.0/60, v, emit)
	}
	b.ReportMetric(float64(ms.HeapAlloc)/(1<<20), "heap_MiB")
	b.ReportMetric(float64(processCPU()-cpu0)/float64(b.N), "cpu-ns/op")
	b.ReportMetric(float64(m.census.Residents()), "residents")
	b.ReportMetric(float64(p.Stats().Active), "active")
}

// BenchmarkSelectLarge measures one active-set selection over 10^5
// residents, advancing sim time 0.5 s per op like the 2 Hz selection, for
// a large and a small detail radius around the town centre.
func BenchmarkSelectLarge(b *testing.B) {
	m := largeModel(100_000)
	for _, r := range []float64{150, 40} {
		b.Run(fmt.Sprintf("r=%.0f", r), func(b *testing.B) {
			p := New(m, nil, 128)
			v := busyViewer(m, r)
			simT := simAt(m, 1, 7.75)
			p.Advance(simT, 0, 0, v, func(proto.Message) {})
			for range 4 { // warm: path cache, plan cache around the viewer
				simT += 0.5
				p.selectActive(simT, v)
			}
			b.ReportAllocs()
			b.ResetTimer()
			cpu0 := processCPU()
			for range b.N {
				simT += 0.5
				p.selectActive(simT, v)
			}
			b.ReportMetric(float64(processCPU()-cpu0)/float64(b.N), "cpu-ns/op")
			b.ReportMetric(float64(m.census.Residents()), "residents")
			b.ReportMetric(float64(p.Stats().InRadius), "in_radius")
		})
	}
}

// BenchmarkReplanLarge measures the selection right after an EnvControl
// (clock jump / weather override): every plan is stale, so all 10^5
// residents are re-planned.
func BenchmarkReplanLarge(b *testing.B) {
	m := largeModel(100_000)
	p := New(m, nil, 128)
	v := busyViewer(m, 150)
	simT := simAt(m, 1, 7.75)
	p.Advance(simT, 0, 0, v, func(proto.Message) {})
	b.ReportAllocs()
	b.ResetTimer()
	cpu0 := processCPU()
	for range b.N {
		simT += 0.5
		p.EnvChanged()
		p.selectActive(simT, v)
	}
	b.ReportMetric(float64(processCPU()-cpu0)/float64(b.N), "cpu-ns/op")
}
